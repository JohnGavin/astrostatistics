testthat::local_edition(3)

# ---- one GET with retries ---------------------------------------------------------------

mock_curl_sequence <- function(statuses, env = parent.frame()) {
  calls <- new.env()
  calls$n <- 0L
  testthat::local_mocked_bindings(
    curl_fetch_disk = function(url, path, handle) {
      calls$n <- calls$n + 1L
      s <- statuses[[min(calls$n, length(statuses))]]
      if (is.character(s)) stop(s)
      if (s == 200L) writeBin(as.raw(1:10), path)
      list(status_code = s, url = url)
    },
    .package = "curl", .env = env
  )
  calls
}

test_that("a rate limit or server error is retried with a doubling wait, then the file arrives", {
  calls <- mock_curl_sequence(list(429L, 503L, 200L))
  waits <- numeric()
  dest <- withr::local_tempfile()
  r <- ccd_search_get("https://example.org/a.parquet", dest, tries = 5L, wait_s = 10, timeout_s = 5,
                      sleep = function(s) waits <<- c(waits, s))
  expect_equal(r$attempts, 3L)
  expect_equal(calls$n, 3L)
  expect_equal(waits, c(10, 20))
  expect_equal(unname(file.size(dest)), 10)
  expect_false(file.exists(paste0(dest, ".part")))
})

test_that("a network error is retried; a 404 is not", {
  calls <- mock_curl_sequence(list("Could not resolve host", 200L))
  dest <- withr::local_tempfile()
  r <- ccd_search_get("https://example.org/a.parquet", dest, tries = 3L, wait_s = 0, timeout_s = 5,
                      sleep = function(s) NULL)
  expect_equal(r$attempts, 2L)
  calls404 <- mock_curl_sequence(list(404L, 200L))
  err <- expect_error(
    ccd_search_get("https://example.org/b.parquet", withr::local_tempfile(), tries = 5L, wait_s = 0,
                   timeout_s = 5, sleep = function(s) NULL),
    class = "ccd_search_http")
  expect_equal(err$status, 404L)
  expect_equal(calls404$n, 1L)
})

test_that("a rate limit that never lifts fails after the tries, with the last status", {
  calls <- mock_curl_sequence(list(429L))
  err <- expect_error(
    ccd_search_get("https://example.org/c.parquet", withr::local_tempfile(), tries = 4L, wait_s = 0,
                   timeout_s = 5, sleep = function(s) NULL),
    "4 attempts", class = "ccd_search_http")
  expect_equal(err$status, 429L)
  expect_equal(calls$n, 4L)
})

test_that("a local path is copied, and a missing one fails as a 404", {
  src <- withr::local_tempfile()
  writeLines("x", src)
  dest <- withr::local_tempfile()
  expect_equal(ccd_search_get(src, dest, 1L, 0, 1)$status, 200L)
  expect_true(file.exists(dest))
  err <- expect_error(ccd_search_get(paste0(src, "-none"), dest, 1L, 0, 1), class = "ccd_search_http")
  expect_equal(err$status, 404L)
})

# ---- jobs ------------------------------------------------------------------------------------

fixture_three <- function(env = parent.frame()) {
  make_ccd_search_fixture(list(
    list(fixture_star(11), fixture_star(12, 500L)),
    list(),                                        # a shard with no usable star: no file
    list(fixture_star(31), fixture_star(32, 450L), fixture_star(33))
  ), dir = withr::local_tempdir(.local_envir = env))
}

test_that("jobs: one per shard with usable stars, in order; max_shards keeps the first", {
  fx <- fixture_three()
  jobs <- make_search_jobs(fx$shards)
  expect_equal(vapply(jobs, `[[`, integer(1), "shard"), c(1L, 3L))
  expect_equal(vapply(jobs, `[[`, integer(1), "n_usable"), c(2L, 3L))
  expect_equal(shards_without_stars(fx$shards), 2L)
  expect_length(make_search_jobs(fx$shards, max_shards = 1L), 1L)
  expect_equal(make_search_jobs(fx$shards, max_shards = 5L)[[2]]$shard, 3L)
})

test_that("jobs refuse a table that lacks a column, repeats a shard, or has no size for a shard with stars", {
  fx <- fixture_three()
  expect_error(make_search_jobs(fx$shards[, setdiff(names(fx$shards), "sha256_cadences")]), "sha256_cadences")
  dup <- rbind(fx$shards, fx$shards[1, ])
  expect_error(make_search_jobs(dup), "each shard once")
  bad <- fx$shards
  bad$bytes_cadences[1] <- NA_real_
  expect_error(make_search_jobs(bad), "no recorded size")
})

# ---- the hosted file is the recorded file ----------------------------------------------------

test_that("check_shard_file passes the recorded file and fails a changed byte or a wrong size", {
  fx <- fixture_three()
  job <- make_search_jobs(fx$shards)[[1]]
  f <- file.path(fx$base, shard_file_path("cadences", 1L))
  expect_true(check_shard_file(f, job))
  # made to fail: one byte changed, same size
  work <- withr::local_tempfile()
  file.copy(f, work)
  con <- file(work, "r+b")
  seek(con, 100)
  b <- readBin(con, "raw", 1)
  seek(con, 100)
  writeBin(as.raw(bitwXor(as.integer(b), 1L)), con)
  close(con)
  expect_equal(file.size(work), file.size(f))
  expect_error(check_shard_file(work, job), "SHA-256")
  # made to fail: a truncated file
  short <- withr::local_tempfile()
  writeBin(readBin(f, "raw", 50), short)
  expect_error(check_shard_file(short, job), "bytes")
})

# ---- one shard -------------------------------------------------------------------------------

test_that("a shard gives one row per usable star, a shard row, and leaves no local file", {
  fx <- fixture_three()
  job <- make_search_jobs(fx$shards)[[2]]
  work <- file.path(withr::local_tempdir(), "work")
  r <- search_shard(job, list(), fixture_cfg_source(fx$base), work, search_fn = fake_search_fn)
  expect_equal(sort(r$stars$tic_id), c(31, 32, 33))
  expect_true(all(r$stars$shard == 3L))
  expect_true(all(r$stars$search_status == "ok"))
  # the strongest of the three peaks (rank 2 has the largest SNR in the fake search)
  expect_equal(r$stars$best_snr, c(5, 9, 7)[2] + r$stars$tic_id %% 5)
  expect_equal(r$stars$period, 3 + r$stars$tic_id %% 3)
  expect_equal(r$stars$n_signals, rep(3L, 3))
  expect_equal(r$stars$n_binned, c(400L, 450L, 400L))
  expect_equal(r$summary$n_stars, 3L)
  expect_equal(r$summary$n_rows, job$n_rows)
  expect_equal(r$summary$n_ok, 3L)
  expect_equal(r$summary$attempts, 1L)
  expect_equal(list.files(work), character(0))
})

test_that("a shard whose file differs from the recorded one stops before any search, and leaves no file", {
  fx <- fixture_three()
  job <- make_search_jobs(fx$shards)[[1]]
  searched <- 0L
  counting <- function(item, cfg) {
    searched <<- searched + 1L
    fake_search_fn(item, cfg)
  }
  work <- file.path(withr::local_tempdir(), "work")
  bad_job <- job
  bad_job$sha256 <- strrep("0", 64)
  expect_error(search_shard(bad_job, list(), fixture_cfg_source(fx$base), work, search_fn = counting), "SHA-256")
  expect_equal(searched, 0L)
  expect_equal(list.files(work), character(0))
  # row and star counts of the file are checked against the table as well
  rows_job <- job
  rows_job$n_rows <- job$n_rows + 1
  expect_error(search_shard(rows_job, list(), fixture_cfg_source(fx$base), work, search_fn = counting), "rows")
  stars_job <- job
  stars_job$n_usable <- 5L
  expect_error(search_shard(stars_job, list(), fixture_cfg_source(fx$base), work, search_fn = counting), "stars")
  expect_equal(searched, 0L)
  expect_equal(list.files(work), character(0))
})

test_that("a download that fails stops the branch with the HTTP error, and leaves no file", {
  fx <- fixture_three()
  job <- make_search_jobs(fx$shards)[[1]]
  fail_get <- function(url, dest, tries, wait_s, timeout_s) {
    cli::cli_abort("GET failed: HTTP 429", class = "ccd_search_http", status = 429L)
  }
  work <- file.path(withr::local_tempdir(), "work")
  expect_error(search_shard(job, list(), fixture_cfg_source(fx$base), work, search_fn = fake_search_fn,
                            get_fn = fail_get), "HTTP 429")
  expect_equal(list.files(work), character(0))
})

test_that("a star whose search fails is a search_error row with its message; the others are searched", {
  fx <- fixture_three()
  job <- make_search_jobs(fx$shards)[[2]]
  flaky <- function(item, cfg) {
    if (item$manifest$tic_id == 32) stop("python exploded: bad value")
    fake_search_fn(item, cfg)
  }
  work <- file.path(withr::local_tempdir(), "work")
  r <- search_shard(job, list(), fixture_cfg_source(fx$base), work, search_fn = flaky)
  expect_equal(r$stars$search_status[r$stars$tic_id == 32], "search_error")
  expect_match(r$stars$message[r$stars$tic_id == 32], "python exploded")
  expect_true(is.na(r$stars$best_snr[r$stars$tic_id == 32]))
  expect_equal(sum(r$stars$search_status == "ok"), 2L)
  expect_equal(r$summary$n_error, 1L)
  # an error text that holds a local path is withheld from the published table
  leaky <- function(item, cfg) stop(paste0("cannot open ", "/Use", "rs/someone/file.py"))
  r2 <- search_shard(job, list(), fixture_cfg_source(fx$base), work, search_fn = leaky)
  expect_false(any(is_private_text(r2$stars$message)))
  expect_match(r2$stars$message[1], "withheld")
})

test_that("the real search on hosted-layout light curves finds a planted transit and not its absence", {
  lc1 <- synthetic_lc(depth = 4e-3, seed = 3)
  lc0 <- synthetic_lc(depth = 0, seed = 4)
  star <- function(tic, lc) data.frame(tic_id = as.integer(tic), time = lc$time, flux = lc$flux,
                                       flux_err = lc$err, quality = 0L)
  fx <- make_ccd_search_fixture(list(list(star(7, lc1), star(8, lc0))))
  job <- make_search_jobs(fx$shards)[[1]]
  cfg <- stage_cfg(CONFIG_CCD_SEARCH, CONFIG_STAGES_CCD_SEARCH$search)
  work <- file.path(withr::local_tempdir(), "work")
  r <- search_shard(job, cfg, fixture_cfg_source(fx$base), work)
  s7 <- r$stars[r$stars$tic_id == 7, ]
  s8 <- r$stars[r$stars$tic_id == 8, ]
  expect_equal(s7$search_status, "ok")
  expect_true(recovered(s7$period, 3.18, CONFIG$inj_tolerance))
  expect_gt(s7$best_snr, 3 * s8$best_snr)
  expect_gt(s7$best_snr, s7$flipped_best_snr)
  # the row is what search_one() itself reports for the star
  one <- search_one(list(manifest = tibble::tibble(tic_id = 7),
                         cadences = tibble::tibble(tic_id = 7, time = lc1$time, flux = lc1$flux, flux_err = lc1$err)),
                    cfg)
  expect_equal(s7$best_snr, max(one$signals$snr))
  expect_equal(s7$flipped_best_snr, one$summary$flipped_best_snr)
})

# ---- the results are complete ---------------------------------------------------------------

complete_results <- function(fx) {
  jobs <- make_search_jobs(fx$shards)
  work <- file.path(withr::local_tempdir(.local_envir = parent.frame()), "work")
  list(jobs = jobs,
       res = search_bind(lapply(jobs, search_shard, cfg_search = list(), cfg_source = fixture_cfg_source(fx$base),
                                work_dir = work, search_fn = fake_search_fn)))
}

test_that("complete results pass; a missing, repeated, extra or misplaced star each fails", {
  fx <- fixture_three()
  cr <- complete_results(fx)
  res <- cr$res$stars
  expect_equal(nrow(res), 5L)
  expect_true(check_search_results(res, fx$index, cr$jobs))
  expect_identical(verified_search_results(res, fx$index, cr$jobs), res)
  # made to fail, once each
  expect_error(check_search_results(res[-2, ], fx$index, cr$jobs), "no row")
  expect_error(check_search_results(rbind(res, res[1, ]), fx$index, cr$jobs), "repeated")
  extra <- res[1, ]
  extra$tic_id <- 99
  expect_error(check_search_results(rbind(res, extra), fx$index, cr$jobs), "not usable")
  moved <- res
  moved$shard[1] <- 3L
  expect_error(check_search_results(moved, fx$index, cr$jobs), "different shard")
  nostatus <- res
  nostatus$search_status[1] <- NA
  expect_error(check_search_results(nostatus, fx$index, cr$jobs), "no search status")
  # and verified_search_results() does not hand the table on when the check fails
  expect_error(verified_search_results(res[-2, ], fx$index, cr$jobs), "do not match")
})

test_that("with max_shards only the searched shards' stars are expected", {
  fx <- fixture_three()
  jobs <- make_search_jobs(fx$shards, max_shards = 1L)
  work <- file.path(withr::local_tempdir(), "work")
  res <- search_bind(lapply(jobs, search_shard, cfg_search = list(), cfg_source = fixture_cfg_source(fx$base),
                            work_dir = work, search_fn = fake_search_fn))$stars
  expect_true(check_search_results(res, fx$index, jobs))
})

test_that("the status table counts every row", {
  s <- search_status_table(tibble::tibble(search_status = c("ok", "ok", "too_few_points", "ok")))
  expect_equal(s$n[s$status == "ok"], 3L)
  expect_equal(sum(s$share), 1)
})

# ---- the cutoff and its comparison with main's -----------------------------------------------

test_that("the cutoff is main's threshold_table() on the per-star table", {
  n <- 200L
  res <- tibble::tibble(tic_id = seq_len(n) * 3, search_status = "ok",
                        flipped_best_snr = seq_len(n) / 10, best_snr = seq_len(n) / 10 + 0.05)
  th <- threshold_table(res, res, stage_cfg(CONFIG_CCD_SEARCH, CONFIG_STAGES_CCD_SEARCH$threshold))
  v <- function(m) th$value[th$metric == m]
  expect_equal(v("n_flipped"), 200)
  expect_equal(v("flipped_q99"), unname(stats::quantile(res$flipped_best_snr, 0.99)))
  expect_equal(v("n_real_above_flipped_q99"), sum(res$best_snr > v("flipped_q99")))
  # made to fail: no flipped value at all
  empty <- res
  empty$flipped_best_snr <- NA_real_
  expect_error(threshold_table(empty, empty, stage_cfg(CONFIG_CCD_SEARCH, CONFIG_STAGES_CCD_SEARCH$threshold)),
               "No flipped")
  # stars that were not searched do not enter the cutoff
  res2 <- res
  res2$search_status[1:100] <- "too_few_points"
  th2 <- threshold_table(res2, res2, stage_cfg(CONFIG_CCD_SEARCH, CONFIG_STAGES_CCD_SEARCH$threshold))
  expect_equal(th2$value[th2$metric == "n_flipped"], 100)
})

test_that("the comparison lines the two tables up and adds the share above the cutoff", {
  a <- tibble::tibble(metric = c("n_real", "flipped_q99", "n_real_above_flipped_q99"), value = c(1000, 50, 12))
  b <- tibble::tibble(metric = c("n_real", "flipped_q99", "n_real_above_flipped_q99", "only_main"),
                      value = c(800, 52, 9, 1))
  cmp <- ccd_search_comparison(a, b)
  expect_setequal(cmp$metric, c("n_real", "flipped_q99", "n_real_above_flipped_q99", "share_real_above_flipped_q99"))
  expect_equal(cmp$ccd[cmp$metric == "share_real_above_flipped_q99"], 0.012)
  expect_equal(cmp$main[cmp$metric == "share_real_above_flipped_q99"], 9 / 800)
  expect_equal(cmp$ratio[cmp$metric == "flipped_q99"], 50 / 52)
})

# ---- controls, determinism, fidelity ----------------------------------------------------------

test_that("the control verdict passes only a recovered positive and an unrecovered negative", {
  row <- function(kind, rec, alias = FALSE) {
    tibble::tibble(kind = kind, tic_id = 5, inj_period = 3.18, inj_depth = 1e-3, best_period = 3.18,
                   best_snr = 20, recovered = rec, recovered_alias = alias, seconds = 1)
  }
  v <- ccd_search_control_verdict(row("positive_control", TRUE), row("negative_control", FALSE))
  expect_equal(v$pass, c(TRUE, TRUE))
  # made to fail: a positive that is missed, a negative that is "recovered"
  expect_equal(ccd_search_control_verdict(row("positive_control", FALSE), row("negative_control", FALSE))$pass,
               c(FALSE, TRUE))
  expect_equal(ccd_search_control_verdict(row("positive_control", TRUE), row("negative_control", TRUE))$pass,
               c(TRUE, FALSE))
  # an alias is not a recovery
  expect_equal(ccd_search_control_verdict(row("positive_control", FALSE, TRUE), row("negative_control", FALSE))$pass[1],
               FALSE)
})

test_that("the real injection control recovers a planted box and does not recover its absence", {
  lc <- synthetic_lc(depth = 0, seed = 11)
  cad <- tibble::tibble(tic_id = 9, time = lc$time, flux = lc$flux, flux_err = lc$err)
  cfg <- stage_cfg(CONFIG_CCD_SEARCH, CONFIG_STAGES$calibrate)
  v <- ccd_search_injection_controls(cad, utils::modifyList(cfg, list(inj_depth_sigma = 8)))
  expect_equal(v$pass, c(TRUE, TRUE))
  # made to fail: a box far below the noise cannot be recovered, so the positive control fails
  weak <- ccd_search_injection_controls(cad, utils::modifyList(cfg, list(inj_depth_sigma = 0.01)))
  expect_false(weak$pass[1])
})

test_that("determinism: the same search twice is identical; a search that differs run to run is caught", {
  items <- lapply(c(1, 2, 3), function(t) {
    list(manifest = tibble::tibble(tic_id = t), cadences = tibble::as_tibble(fixture_star(t)[, 1:4]))
  })
  d <- ccd_search_determinism(items, list(), 1L, fake_search_fn)
  expect_true(all(d$identical))
  expect_equal(d$tic_id, c(1, 2, 3))
  noisy <- function(item, cfg) {
    r <- fake_search_fn(item, cfg)
    r$summary$flipped_best_snr <- stats::runif(1)
    r
  }
  expect_false(any(ccd_search_determinism(items, list(), 1L, noisy)$identical))
})

test_that("fidelity: the same cadences agree; a changed value, a missing row or no rows do not", {
  h <- fixture_star(5)[, c("time", "flux", "flux_err")]
  expect_true(ccd_search_fidelity(h, h, 5)$same)
  changed <- h
  changed$flux[10] <- changed$flux[10] + 1e-6
  f <- ccd_search_fidelity(h, changed, 5)
  expect_false(f$same)
  expect_equal(f$max_diff_flux, 1e-6, tolerance = 1e-3)
  expect_true(ccd_search_fidelity(h, changed, 5, tol = 1e-5)$same)
  short <- ccd_search_fidelity(h, h[-1, ], 5)
  expect_false(short$same)
  expect_true(is.na(short$max_diff_flux))
  expect_false(ccd_search_fidelity(h[0, ], h[0, ], 5)$same)
})

# ---- staging and the hosted copy ---------------------------------------------------------------

stage_fixture <- function(env = parent.frame()) {
  n <- 60L
  res <- tibble::tibble(
    tic_id = as.numeric(seq_len(n) * 7), shard = rep(1:3, length.out = n), search_status = "ok", message = NA_character_,
    n_binned = 4000L, noise_ppm = 300, n_signals = 3L, period = 3, t0 = 3100, duration = 0.05, depth = 1e-3,
    best_snr = seq_len(n) / 4, flipped_best_snr = seq_len(n) / 5, flipped_best_period = 1.2,
    bin_seconds = 0.01, bls_seconds = 1.5, flipped_seconds = 0.8, seconds = 2.4)
  res$search_status[1] <- "too_few_points"
  th <- threshold_table(res, res, stage_cfg(CONFIG_CCD_SEARCH, CONFIG_STAGES_CCD_SEARCH$threshold))
  out <- file.path(withr::local_tempdir(.local_envir = env), "final")
  cfg <- stage_cfg(CONFIG_CCD_SEARCH, CONFIG_STAGES_CCD_SEARCH$search)
  meta <- list(sector = 98L, camera = 1L, ccd = 3L, source_prefix = "ccd/example-prefix", n_shards = 3L,
               n_unusable = 11L)
  list(res = res, th = th, out = out, cfg = cfg, meta = meta,
       manifest = ccd_search_stage(res, th, out, cfg, meta, row_group = 20L))
}

test_that("staging writes the four files, a manifest that matches them, and a card whose numbers come from the tables", {
  s <- stage_fixture()
  expect_setequal(list.files(s$out), c("results.parquet", "threshold.parquet", "README.md", "MANIFEST.csv"))
  m <- read_hf_manifest(file.path(s$out, "MANIFEST.csv"))
  expect_setequal(m$file, c("results.parquet", "threshold.parquet", "README.md"))
  for (i in seq_len(nrow(m))) {
    expect_equal(m$sha256[i], file_sha256(file.path(s$out, m$file[i])))
    expect_equal(m$bytes[i], as.numeric(file.size(file.path(s$out, m$file[i]))))
  }
  back <- as.data.frame(nanoparquet::read_parquet(file.path(s$out, "results.parquet")))
  expect_equal(nrow(back), 60L)
  expect_equal(back$tic_id, sort(s$res$tic_id))
  expect_type(back$tic_id, "integer")
  card <- paste(readLines(file.path(s$out, "README.md")), collapse = "\n")
  q99 <- s$th$value[s$th$metric == "flipped_q99"]
  expect_match(card, format(signif(q99, 6)), fixed = TRUE)
  expect_match(card, "60 stars were searched in 3 shards (59 with status ok)", fixed = TRUE)
  expect_match(card, "Stars of the detector without a usable row (11)", fixed = TRUE)
  expect_match(card, "bls_max_period", fixed = TRUE)
  expect_match(card, "ccd/example-prefix", fixed = TRUE)
  # every column has its meaning in the card
  for (col in names(s$res)) expect_match(card, paste0("`", col, "`"), fixed = TRUE)
  expect_match(card, "## Data origin and citation", fixed = TRUE)
})

test_that("staging fails on a column without a written meaning and on private text, and empties the folder first", {
  s <- stage_fixture()
  extra <- s$res
  extra$mystery <- 1
  expect_error(ccd_search_stage(extra, s$th, s$out, s$cfg, s$meta), "mystery")
  leaky <- s$res
  leaky$message <- paste0("see ", "/Use", "rs/someone/x")
  expect_error(ccd_search_stage(leaky, s$th, s$out, s$cfg, s$meta), "local path")
  writeLines("stale", file.path(s$out, "old.txt"))
  m2 <- ccd_search_stage(s$res, s$th, s$out, s$cfg, s$meta)
  expect_false(file.exists(file.path(s$out, "old.txt")))
  expect_setequal(m2$file, c("results.parquet", "threshold.parquet", "README.md"))
})

test_that("the hosted copy check passes the staged files, fails a changed or missing file, and cannot decide when a read fails", {
  s <- stage_fixture()
  files <- data.frame(file = c(s$manifest$file, "MANIFEST.csv"),
                      bytes = c(s$manifest$bytes, as.numeric(file.size(file.path(s$out, "MANIFEST.csv")))),
                      sha256 = c(s$manifest$sha256, file_sha256(file.path(s$out, "MANIFEST.csv"))),
                      stringsAsFactors = FALSE)
  cfg <- fixture_cfg_source(s$out)
  work <- withr::local_tempdir()
  ok <- verify_search_hosted(s$out, files, cfg, work)
  expect_equal(ok$state, rep("PASS", 4))
  expect_equal(ok$http, rep(200L, 4))
  expect_equal(list.files(work), character(0))
  # made to fail: a changed manifest sha256 (as if the hosted file were not the staged one)
  tampered <- files
  tampered$sha256[2] <- strrep("a", 64)
  expect_equal(verify_search_hosted(s$out, tampered, cfg, work)$state, c("PASS", "FAIL", "PASS", "PASS"))
  # made to fail: a wrong size
  sized <- files
  sized$bytes[1] <- sized$bytes[1] + 1
  expect_match(verify_search_hosted(s$out, sized, cfg, work)$detail[1], "size")
  # made to fail: a file that is not hosted at all
  gone <- rbind(files, data.frame(file = "absent.parquet", bytes = 1, sha256 = "x"))
  expect_equal(verify_search_hosted(s$out, gone, cfg, work)$state[5], "FAIL")
  # a read that fails for another reason is INDETERMINATE, never PASS
  down <- function(url, dest, tries, wait_s, timeout_s) {
    cli::cli_abort("GET failed after 6 attempts: HTTP 429", class = "ccd_search_http", status = 429L)
  }
  dn <- verify_search_hosted(s$out, files, cfg, work, get_fn = down)
  expect_equal(dn$state, rep("INDETERMINATE", 4))
  expect_equal(dn$http, rep(429L, 4))
  expect_equal(verify_search_hosted(s$out, gone, cfg, work)$http[5], 404L)
})

# ---- the project: settings, script, registration ------------------------------------------------

test_that("the search settings of the detector search are main's, and follow a change in main's", {
  expect_identical(stage_cfg(CONFIG_CCD_SEARCH, CONFIG_STAGES_CCD_SEARCH$search),
                   stage_cfg(CONFIG, CONFIG_STAGES$search))
  expect_identical(CONFIG_STAGES_CCD_SEARCH$search, CONFIG_STAGES$search)
  expect_identical(stage_cfg(CONFIG_CCD_SEARCH, CONFIG_STAGES_CCD_SEARCH$threshold),
                   stage_cfg(CONFIG, CONFIG_STAGES$threshold))
  # made to fail: change a search setting in config.R and read it again; the project sees it
  txt <- readLines(file.path(project_root, "config.R"))
  expect_true(any(grepl("bls_max_period = 28,", txt, fixed = TRUE)))
  env <- new.env()
  eval(parse(text = sub("bls_max_period = 28,", "bls_max_period = 27,", txt, fixed = TRUE)), env)
  expect_equal(env$CONFIG_CCD_SEARCH$bls_max_period, 27)
  expect_equal(env$CONFIG_CCD_SEARCH_SMOKE$bls_max_period, 27)
  expect_false(identical(stage_cfg(env$CONFIG_CCD_SEARCH, env$CONFIG_STAGES_CCD_SEARCH$search),
                         stage_cfg(CONFIG, CONFIG_STAGES$search)))
})

test_that("every setting of the stages exists; the folders, stores and prefixes never collide with another project", {
  expect_identical(setdiff(unlist(CONFIG_STAGES_CCD_SEARCH, use.names = FALSE), names(CONFIG_CCD_SEARCH)),
                   character(0))
  for (cfg in list(CONFIG_CCD_SEARCH, CONFIG_CCD_SEARCH_SMOKE)) {
    expect_false(cfg$data_dir %in% c(CONFIG$data_dir, CONFIG_CCD$data_dir, CONFIG_CCD_FULL$data_dir,
                                     CONFIG_CCD_SMOKE$data_dir, CONFIG_CCD_RESUME$data_dir))
    expect_false(cfg$hf_prefix %in% c(CONFIG_CCD_FULL$hf_prefix, CONFIG_CCD_SMOKE$hf_prefix, CONFIG_CCD_RESUME$hf_prefix))
    # the folder that is read is the plan 0020 one, and it is never the folder written
    expect_identical(cfg$hf_source_prefix, CONFIG_CCD_FULL$hf_prefix)
    expect_false(identical(cfg$hf_prefix, cfg$hf_source_prefix))
    expect_identical(cfg$hf_repo, CONFIG$hf_repo)
  }
  expect_false(identical(CONFIG_CCD_SEARCH$hf_prefix, CONFIG_CCD_SEARCH_SMOKE$hf_prefix))
  expect_identical(CONFIG_CCD_SEARCH$hf_prefix, "ccd/s0098-cam1-ccd3-full-search")
  expect_equal(CONFIG_CCD_SEARCH_SMOKE$max_shards, 2L)
  expect_true(is.na(CONFIG_CCD_SEARCH$max_shards))
  # the disk guard projects the branches of the shard targets
  expect_identical(CONFIG_CCD_SEARCH$disk_per_star_parents, "shard_search")
  expect_false(identical(PIPELINE_PROJECTS$ccd_search$store, PIPELINE_PROJECTS$ccd_search_smoke$store))
  ign <- readLines(file.path(project_root, ".gitignore"))
  expect_true(all(paste0(c(PIPELINE_PROJECTS$ccd_search$store, PIPELINE_PROJECTS$ccd_search_smoke$store), "/") %in% ign))
})

test_that("_targets_ccd_search.R parses and builds the shard search, one branch per hosted shard", {
  skip_if_not_installed("targets")
  expect_no_error(parse(file.path(project_root, "_targets_ccd_search.R")))
  m <- withr::with_dir(project_root, targets::tar_manifest(script = "_targets_ccd_search.R"))
  expect_true(all(c("hosted_shards", "hosted_index", "search_jobs", "shard_search", "search_results",
                    "threshold", "search_results_file", "search_threshold_file") %in% m$name))
  expect_match(m$pattern[m$name == "shard_search"], "map(search_jobs)", fixed = TRUE)
  # the cutoff and the per-star table are built from the verified table only
  expect_match(m$command[m$name == "threshold"], "search_results", fixed = TRUE)
  expect_match(m$command[m$name == "search_results"], "verified_search_results", fixed = TRUE)
  # no cfg_* target reads CONFIG itself
  cmds <- m$command[startsWith(m$name, "cfg_")]
  expect_true(all(grepl("^CFG_", cmds)))
  # the search is the main pipeline's own search_one(), not a copy
  expect_true("search_one" %in% codetools::findGlobals(search_shard))
  mm <- withr::with_dir(project_root, targets::tar_manifest(script = "_targets.R"))
  expect_false(any(grepl("shard_search|hosted_", mm$name)))
})
