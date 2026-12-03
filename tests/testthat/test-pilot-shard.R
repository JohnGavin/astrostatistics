# One shard as one job of the GitHub Actions pilot (plans/0038-actions-shard-pilot.md): detector choice, the compute
# phase, the upload phase with its retries and 429 counts, the command that carries the token only by environment.
# Offline: fakes for the fetch, the search, the upload, the Hub listing and the read back.
testthat::local_edition(3)

selection <- function() utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_selection_csv))
counts_like <- function(sel) {
  data.frame(label = sel$label, camera = sel$camera, ccd = sel$ccd, n_stars = sel$n_stars, stringsAsFactors = FALSE)
}
src_opts <- function() list(source_tries = 2L, source_wait_s = 0, source_timeout_s = 10)

test_that("the pilot detector is the rank-th row of the committed table, and the live counts must reproduce it", {
  sel <- selection()
  want <- sel$label[order(-sel$n_stars, sel$camera, sel$ccd)][CONFIG_PILOT$pilot_detector_rank]
  d <- pilot_detector(counts_like(sel), sel, CONFIG_PILOT$pilot_detector_rank)
  expect_identical(d$label, want)
  expect_equal(d$n_stars, sel$n_stars[sel$label == want])
  expect_identical(d$camera, sel$camera[sel$label == want])
  # the first rank is the production detector, the second is not
  expect_false(identical(d$label, pilot_detector(counts_like(sel), sel, 1L)$label))
  # a live star count that differs from the committed one stops the run
  bad <- counts_like(sel)
  bad$n_stars[bad$label == want] <- bad$n_stars[bad$label == want] + 1
  expect_error(pilot_detector(bad, sel, CONFIG_PILOT$pilot_detector_rank), "differs from the committed table")
  # a live table that ranks another detector there stops it too
  swapped <- counts_like(sel)
  swapped$n_stars[swapped$label == want] <- 1
  expect_error(pilot_detector(swapped, sel, CONFIG_PILOT$pilot_detector_rank), "different detector")
  expect_error(pilot_detector(counts_like(sel), sel, 0L), "rank")
  expect_error(pilot_detector(counts_like(sel), sel, nrow(sel) + 1L), "rank")
  expect_error(pilot_detector(counts_like(sel)[, "label", drop = FALSE], sel, 2L), "columns")
})

test_that("the shard of a detector is cut as make_shard_jobs cuts it, from the target list and the live labels", {
  tl <- data.frame(tic_id = c(50, 10, 40, 20, 30, 60, 70), ra = 1:7, dec = -(1:7))
  classes <- data.frame(label = c("4-4", "4-4", "1-3", "4-4", "4-4", "4-4", "1-3"), stringsAsFactors = FALSE)
  det <- list(label = "4-4", camera = 4L, ccd = 4L, n_stars = 5)
  s <- pilot_select_job(tl, classes, det, shard_size = 2L, shard = 2L)
  expect_identical(s$n_shards, 3L)
  expect_identical(s$job$shard, 2L)
  expect_identical(s$job$tic_ids, c(30, 50)) # the detector's ids 10, 20, 30, 50, 60 cut in twos
  expect_setequal(s$positions$tic_id, c(10, 20, 30, 50, 60))
  expect_error(pilot_select_job(tl, classes, det, 2L, 4L), "not one of the detector's 3 shards")
  expect_error(pilot_select_job(tl, classes, det, 2L, 0L), "not one of")
  expect_error(pilot_select_job(tl, classes[-1, , drop = FALSE], det, 2L, 1L), "labels for")
})

test_that("peak memory is VmHWM in bytes, and NA where there is no such file or line", {
  f <- withr::local_tempfile()
  writeLines(c("Name:\tR", "VmPeak:\t  900000 kB", "VmHWM:\t  123456 kB", "VmRSS:\t   100 kB"), f)
  expect_identical(pilot_peak_rss_bytes(f), 123456 * 1024)
  expect_true(is.na(pilot_peak_rss_bytes(file.path(dirname(f), "no-such-file"))))
  writeLines("Name:\tR", f)
  expect_true(is.na(pilot_peak_rss_bytes(f)))
  # a line that is not "VmHWM: <digits> kB" is NA, without a warning (the digits are checked, then converted)
  for (bad in list("VmHWM:\t  lots kB", "VmHWM:\t  12 34 kB", "VmHWM:\t  1e5 kB", "VmHWM:\t  12 MB", "VmHWM:\t   kB")) {
    writeLines(bad, f)
    expect_no_warning(got <- pilot_peak_rss_bytes(f))
    expect_true(is.na(got), info = bad)
  }
  writeLines(c("VmHWM:\t  5 kB", "VmHWM:\t  6 kB"), f) # two lines: not one answer
  expect_true(is.na(pilot_peak_rss_bytes(f)))
  # on this machine it is a number or NA, never an error
  expect_true(is.numeric(pilot_peak_rss_bytes()))
})

test_that("429 is counted as a whole status, and only a final download failure on 429 counts as a failed star", {
  expect_identical(pilot_count_429(c("HTTP 429 Too Many Requests", "retry after 429", "size 14290 bytes", "4290")), 2L)
  expect_identical(pilot_count_429(character()), 0L)
  m <- data.frame(status = c("ok", "download_failed", "download_failed", "download_failed"),
                  message = c(NA, "HTTP 429", "HTTP 404", NA), stringsAsFactors = FALSE)
  expect_identical(pilot_final_429(m), 1L)
  expect_identical(pilot_final_429(m[0, ]), 0L)
  expect_identical(pilot_final_429(NULL), 0L)
})

test_that("a log line is the tag and one JSON object; NA is null", {
  l <- pilot_json_line(list(phase = "compute", shard = 2L, fetch_seconds = 12.5, peak_rss_bytes = NA_real_, flag = TRUE))
  expect_match(l, "^PILOT_TIMING \\{")
  x <- jsonlite::fromJSON(sub("^PILOT_TIMING ", "", l))
  expect_identical(x$phase, "compute")
  expect_equal(x$fetch_seconds, 12.5)
  expect_null(x$peak_rss_bytes)
})

test_that("a whole number from the command line is digits only, and anything else is NA without a warning", {
  expect_identical(pilot_whole_number("12"), 12L)
  expect_identical(pilot_whole_number("007"), 7L)
  for (bad in c("", "x", "2.5", "-1", "+1", "1e3", " 1", "1 ", "99999999999", NA_character_)) {
    expect_no_warning(got <- pilot_whole_number(bad))
    expect_true(is.na(got), info = bad)
  }
  expect_true(is.na(pilot_whole_number(c("1", "2"))))
})

test_that("one function orders detectors and builds the run folder; the detector check and the scripts use it", {
  sel <- selection()
  o <- pilot_order_by_stars(sel)
  expect_identical(o$label, sel$label[order(-sel$n_stars, sel$camera, sel$ccd)])
  t <- pilot_run_target(CONFIG_PILOT, "p1", sel)
  expect_identical(t$row$label, o$label[CONFIG_PILOT$pilot_detector_rank])
  expect_identical(t$prefix, pilot_prefix_for(CONFIG_PILOT$sector, t$row$camera, t$row$ccd, "p1", CONFIG_PILOT$pilot_prefix_root))
  expect_identical(t$prefix, pilot_run_target(CONFIG_PILOT, "p1", sel[rev(seq_len(nrow(sel))), ])$prefix) # input order is irrelevant
  expect_error(pilot_run_target(CONFIG_PILOT, "Bad Label", sel), "label")
  expect_error(pilot_run_target(modifyList(CONFIG_PILOT, list(pilot_detector_rank = nrow(sel) + 1L)), "p1", sel), "rank")
  # pilot_detector() takes the same ordering (a source check: no second copy of the sort)
  src <- paste(deparse(body(pilot_detector)), collapse = " ")
  expect_match(src, "pilot_order_by_stars", fixed = TRUE)
  expect_false(grepl("order(-", src, fixed = TRUE))
})

# ---- compute ------------------------------------------------------------------------------------------

compute_one <- function(shard = 1L, fetch_fn = fake_fetch(), rss = 4.2e8, search_fn = fake_search_fn, frame = parent.frame(),
                        setup_rss = 3.1e8) {
  ids <- fake_ids()
  dirs <- shard_dirs(withr::local_tempdir(.local_envir = frame))
  job <- make_shard_jobs(ids, 10L)[[shard]]
  out <- pilot_compute(job, fetch_fn, fake_positions(ids), dirs, row_group = 1000L, star_columns = c("time", "flux", "flux_err"),
                       cfg_search = list(), source_opts = src_opts(), search_fn = search_fn, setup_seconds = 33,
                       setup_rss_bytes = setup_rss, rss_fn = function() rss)
  list(out = out, dirs = dirs, job = job)
}

test_that("the compute phase records the shard's counts, its seconds, memory and the 429 failures, and stages its files", {
  r <- compute_one()
  o <- r$out
  expect_identical(o$phase, "compute")
  expect_identical(o$shard, 1L)
  expect_identical(o$n_stars, 10L)
  failed <- sum(r$job$tic_ids %% 7 == 0)
  expect_identical(o$n_download_failed, as.integer(failed))
  expect_identical(o$n_ok, 10L - as.integer(failed))
  usable <- sum(r$job$tic_ids %% 7 != 0 & r$job$tic_ids %% 5 != 0)
  expect_identical(o$n_usable, as.integer(usable))
  expect_identical(o$n_search_ok, as.integer(usable)) # the fake search says ok for every usable star
  expect_identical(o$n_search_error, 0L)
  expect_equal(o$setup_seconds, 33)
  expect_equal(o$peak_rss_bytes, 4.2e8)
  expect_equal(o$setup_rss_bytes, 3.1e8) # the peak after the setup, before the shard's work, is its own field
  expect_true(all(c("fetch_seconds", "write_seconds", "download_seconds", "search_seconds", "rows_kept", "bytes") %in% names(o)))
  expect_gt(o$rows_kept, 0)
  expect_match(o$started_utc, "^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$")
  expect_identical(o$n_failed_429, 0L)
  expect_true(shard_is_done(r$dirs, 1L))
  expect_true(file.exists(file.path(r$dirs$stage, shard_file_path("cadences", 1L))))
})

test_that("a star that failed on HTTP 429 is counted in the compute record", {
  f429 <- function(tic) {
    if (tic %% 7 == 0) {
      return(list(manifest = manifest_row(tic, "download_failed", seconds = 0.1, download_seconds = 0.1, message = "HTTP 429"),
                  cadences = NULL, quality_bits = NULL, quality_cadences = NULL))
    }
    fake_fetch()(tic)
  }
  r <- compute_one(fetch_fn = f429)
  expect_identical(r$out$n_failed_429, r$out$n_download_failed)
  expect_gt(r$out$n_failed_429, 0L)
})

test_that("a search error of one star is counted, not hidden", {
  boom <- function(item, cfg) {
    if (item$manifest$tic_id %% 2 == 0) stop("search broke") else fake_search_fn(item, cfg)
  }
  r <- compute_one(search_fn = boom)
  expect_gt(r$out$n_search_error, 0L)
  expect_identical(r$out$n_search_ok + r$out$n_search_error, r$out$n_usable)
})

test_that("a shard with no usable star is searched as nothing, with zero seconds", {
  none <- function(tic) {
    list(manifest = manifest_row(tic, "download_failed", seconds = 0.1, download_seconds = 0.1, message = "HTTP 404"),
         cadences = NULL, quality_bits = NULL, quality_cadences = NULL)
  }
  r <- compute_one(fetch_fn = none)
  expect_identical(r$out$n_usable, 0L)
  expect_identical(r$out$search_seconds, 0)
  expect_identical(r$out$n_ok, 0L)
})

# ---- upload ---------------------------------------------------------------------------------------------

# A fake Hub: a folder that upload_fn copies the batch into and list_fn reads. `script` is a list of the exit
# statuses the next upload calls return (the last repeats); `stderr` is what a failing call prints.
fake_pilot_hub <- function(statuses = 0L, stderr = "", lie_size = FALSE, list_error = NULL) {
  hub <- withr::local_tempdir(.local_envir = parent.frame())
  st <- new.env()
  st$calls <- 0L
  st$appended <- logical()
  upload_fn <- function(dir, message, append) {
    st$calls <- st$calls + 1L
    st$appended <- c(st$appended, append)
    s <- statuses[[min(st$calls, length(statuses))]]
    if (s != 0L) return(list(status = as.integer(s), stdout = "", stderr = stderr))
    for (f in setdiff(list.files(dir, recursive = TRUE), "MANIFEST.csv")) {
      dir.create(file.path(hub, "p", dirname(f)), showWarnings = FALSE, recursive = TRUE)
      file.copy(file.path(dir, f), file.path(hub, "p", f), overwrite = TRUE)
    }
    list(status = 0L, stdout = "", stderr = stderr)
  }
  list_fn <- function(path) {
    if (!is.null(list_error)) stop(list_error)
    f <- list.files(file.path(hub, path), full.names = TRUE)
    data.frame(path = if (length(f)) file.path(path, basename(f)) else character(),
               size = as.numeric(file.size(f)) + (if (lie_size) 1 else 0),
               sha256 = vapply(f, file_sha256, character(1), USE.NAMES = FALSE), stringsAsFactors = FALSE)
  }
  list(st = st, upload_fn = upload_fn, list_fn = list_fn)
}

upload_one <- function(h, tries = 3L, dirs = NULL, apply = TRUE) {
  if (is.null(dirs)) dirs <- compute_one(frame = parent.frame())$dirs
  waits <- numeric()
  out <- pilot_upload(dirs, 1L, "p", h$upload_fn, h$list_fn, tries = tries, wait_s = 10, apply = apply,
                      sleep = function(s) waits <<- c(waits, s), rss_fn = function() 5e8)
  list(out = out, waits = waits, dirs = dirs)
}

test_that("an upload that works first time is checked against the listing and counted; it reads nothing back (own step)", {
  h <- fake_pilot_hub()
  u <- upload_one(h)
  expect_identical(u$out$upload_status, "uploaded")
  expect_identical(u$out$upload_attempts, 1L)
  expect_identical(u$out$n_files, 4L)
  expect_identical(u$out$n_429_hf, 0L)
  expect_equal(u$out$peak_rss_bytes, 5e8)
  expect_false(any(c("readback_state", "readback_seconds") %in% names(u$out)))
  expect_true(file.exists(pilot_local_row_path(u$dirs, 1L))) # the local row the read back step compares with
  expect_identical(h$st$appended, TRUE) # always append mode: the prefix may already hold another shard
  expect_true(shard_is_uploaded(u$dirs, 1L))
})

test_that("a failed upload is retried with a doubling wait and the 429s in its output are counted", {
  h <- fake_pilot_hub(statuses = c(1L, 1L, 0L), stderr = "HTTP Error 429: too many requests (429)")
  u <- upload_one(h, tries = 3L)
  expect_identical(u$out$upload_status, "uploaded")
  expect_identical(u$out$upload_attempts, 3L)
  expect_equal(u$waits, c(10, 20))
  expect_identical(u$out$n_429_hf, 6L) # two per call, three calls (the successful call printed them too)
})

test_that("when every try fails with the Hub readable, the shard is upload_failed and its files stay", {
  h <- fake_pilot_hub(statuses = 1L, stderr = "boom")
  u <- upload_one(h, tries = 2L)
  expect_identical(u$out$upload_status, "upload_failed")
  expect_identical(u$out$upload_attempts, 2L)
  expect_identical(h$st$calls, 2L)
  expect_false(shard_is_uploaded(u$dirs, 1L))
  expect_true(file.exists(file.path(u$dirs$stage, shard_file_path("cadences", 1L))))
})

test_that("exit 3 (no token, no hf program, Hub unreadable) is INDETERMINATE and is not retried", {
  h <- fake_pilot_hub(statuses = 3L, stderr = "INDETERMINATE: hf auth whoami failed")
  u <- upload_one(h, tries = 3L)
  expect_identical(u$out$upload_status, "indeterminate")
  expect_identical(u$out$upload_attempts, 1L)
  expect_identical(h$st$calls, 1L)
  expect_length(u$waits, 0L)
})

test_that("a listing that cannot be read is INDETERMINATE, a listing that disagrees is a mismatch", {
  u1 <- upload_one(fake_pilot_hub(list_error = "The Hub answered HTTP 503 for the listing"))
  expect_identical(u1$out$upload_status, "indeterminate")
  expect_match(u1$out$detail, "503") # the listing's own message reaches the record
  u2 <- upload_one(fake_pilot_hub(lie_size = TRUE))
  expect_identical(u2$out$upload_status, "listing_mismatch")
})

test_that("a shard that is not finished is not uploaded", {
  dirs <- shard_dirs(withr::local_tempdir())
  h <- fake_pilot_hub()
  expect_error(pilot_upload(dirs, 1L, "p", h$upload_fn, h$list_fn, tries = 1L, wait_s = 0), "not finished")
  expect_identical(h$st$calls, 0L)
})

test_that("a shard with no usable star has its own status: nothing is uploaded, and it is not read as already on the Hub", {
  none <- function(tic) {
    list(manifest = manifest_row(tic, "download_failed", seconds = 0.1, download_seconds = 0.1, message = "HTTP 404"),
         cadences = NULL, quality_bits = NULL, quality_cadences = NULL)
  }
  r <- compute_one(fetch_fn = none)
  h <- fake_pilot_hub()
  u <- upload_one(h, dirs = r$dirs)
  expect_identical(u$out$upload_status, "no_usable_star")
  expect_identical(u$out$n_files, 0L)
  expect_identical(h$st$calls, 0L)
  expect_identical(u$out$upload_attempts, 0L)
  expect_equal(u$out$peak_rss_bytes, 5e8)
  expect_false(shard_is_uploaded(u$dirs, 1L))
})

test_that("a dry run uploads nothing and marks nothing", {
  h <- fake_pilot_hub()
  u <- upload_one(h, apply = FALSE)
  expect_identical(u$out$upload_status, "dry_run")
  expect_false(shard_is_uploaded(u$dirs, 1L))
})

# ---- the read back: its own phase, no token ---------------------------------------------------------------

readback_one <- function(dirs, readback = list(state = "PASS", detail = "", seconds = 0.5), shard = 1L) {
  seen <- new.env()
  out <- pilot_readback_phase(dirs, shard, "hf://datasets/x/y/p",
                              readback_fn = function(base, row) {
                                seen$row <- row
                                seen$base <- base
                                readback
                              },
                              rss_fn = function() 4e8)
  list(out = out, seen = seen)
}

test_that("the read back phase compares the hosted cadences file with the local one and reports state, seconds and memory", {
  u <- upload_one(fake_pilot_hub())
  r <- readback_one(u$dirs)
  expect_identical(r$out$phase, "readback")
  expect_identical(r$out$shard, 1L)
  expect_identical(r$out$readback_state, "PASS")
  expect_equal(r$out$readback_seconds, 0.5)
  expect_equal(r$out$peak_rss_bytes, 4e8)
  expect_match(r$out$finished_utc, "^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$")
  expect_identical(r$seen$base, "hf://datasets/x/y/p")
  expect_identical(r$seen$row$file, shard_file_path("cadences", 1L))
  expect_true(all(c("rows", "row_groups", "col_sums") %in% names(r$seen$row)))
  expect_gt(r$seen$row$rows, 0)
  # the staged files are gone after the upload; the row came from before it
  expect_false(file.exists(file.path(u$dirs$stage, shard_file_path("cadences", 1L))))
})

test_that("the row the read back compares with is the local file's row as it was before the upload", {
  dirs <- compute_one()$dirs
  cad <- shard_file_path("cadences", 1L)
  expected <- pilot_local_row(file.path(dirs$stage, cad), cad)
  u <- upload_one(fake_pilot_hub(), dirs = dirs)
  expect_equal(readback_one(u$dirs)$seen$row, expected)
})

test_that("the read back phase needs the row the upload phase saved", {
  u <- upload_one(fake_pilot_hub())
  unlink(pilot_local_row_path(u$dirs, 1L))
  expect_error(readback_one(u$dirs), "no saved local row")
})

test_that("the read back state is passed on whatever it is, a FAIL and an INDETERMINATE included", {
  u <- upload_one(fake_pilot_hub())
  for (state in c("FAIL", "INDETERMINATE")) {
    r <- readback_one(u$dirs, readback = list(state = state, detail = "rows 5, manifest 6", seconds = 1))
    expect_identical(r$out$readback_state, state)
    expect_match(r$out$detail, "rows 5")
  }
})

test_that("the read back phase refuses a shard that was not uploaded, and one with no cadences file", {
  r <- compute_one()
  expect_error(readback_one(r$dirs), "not uploaded")
  none <- function(tic) {
    list(manifest = manifest_row(tic, "download_failed", seconds = 0.1, download_seconds = 0.1, message = "HTTP 404"),
         cadences = NULL, quality_bits = NULL, quality_cadences = NULL)
  }
  rn <- compute_one(fetch_fn = none)
  expect_error(readback_one(rn$dirs), "no cadences file")
})

test_that("the read back function times the comparison and returns its state", {
  r <- pilot_readback("b", list(file = "f"), compare_fn = function(base, row) list(state = "PASS", detail = ""),
                      now = local({
                        t <- c(elapsed = 1)
                        function() {
                          t <<- t + 2
                          t
                        }
                      }))
  expect_identical(r$state, "PASS")
  expect_equal(r$seconds, 2)
})

# ---- the command: the token travels by environment only ----------------------------------------------------

test_that("the upload command names the nix shell, the script and the directory, and never the token", {
  withr::local_envvar(HF_TOKEN = "hf_this-value-must-not-be-seen")
  cmd <- pilot_hf_command("/w/scripts/upload_hf.sh", "/w/batch", "Add shard 1", "nix/pilot-hf.nix")
  expect_identical(cmd$command, "nix-shell")
  expect_identical(cmd$args[1:2], c("nix/pilot-hf.nix", "--run"))
  expect_match(cmd$args[3], "upload_hf.sh", fixed = TRUE)
  expect_match(cmd$args[3], "/w/batch", fixed = TRUE)
  expect_false(any(grepl("hf_this-value", c(cmd$command, cmd$args), fixed = TRUE)))
  expect_false(any(grepl("HF_TOKEN", c(cmd$command, cmd$args), fixed = TRUE)))
  # a message with quotes, a command substitution and a backtick comes through a real shell as plain text
  msg <- "it's; $(echo injected) `id` \"x\""
  cmd2 <- pilot_hf_command("s.sh", "d", msg, "n.nix")
  inner <- sub("^bash 's.sh' 'd' ", "", cmd2$args[3])
  out <- system2("bash", c("-c", shQuote(paste("printf %s", inner))), stdout = TRUE)
  expect_identical(out, msg)
})

test_that("the upload environment sets the prefix, the dataset and the modes, and not the token", {
  e <- pilot_hf_env("pilot/x", "o/pilot", append = TRUE, apply = TRUE)
  expect_identical(e[["ASTRO_HF_PREFIX"]], "pilot/x")
  expect_identical(e[["ASTRO_HF_REPO"]], "o/pilot")
  expect_identical(e[["APPLY"]], "1")
  expect_identical(e[["ASTRO_HF_APPEND"]], "1")
  expect_identical(e[["ASTRO_HF_EXCLUDE_MANIFEST"]], "1")
  expect_false("HF_TOKEN" %in% names(e))
  e2 <- pilot_hf_env("pilot/x", "o/pilot", append = FALSE, apply = FALSE)
  expect_false(any(c("APPLY", "ASTRO_HF_APPEND") %in% names(e2)))
})

test_that("the upload function runs the command through the runner and returns status and output", {
  seen <- new.env()
  runner <- function(command, args, env, error_on_status, timeout) {
    seen$command <- command
    seen$args <- args
    seen$env <- env
    list(status = 0L, stdout = "ok", stderr = "")
  }
  f <- pilot_make_upload_fn("s.sh", "o/pilot", "pilot/x", "n.nix", runner = runner)
  r <- f("/d", "msg", append = TRUE)
  expect_identical(r, list(status = 0L, stdout = "ok", stderr = ""))
  expect_identical(seen$command, "nix-shell")
  expect_identical(seen$env[[1]], "current")
  expect_identical(seen$env[["ASTRO_HF_PREFIX"]], "pilot/x")
})
