testthat::local_edition(3)

claims_path <- file.path(project_root, "controls", "article_claims.csv")

# A claims file in a temp dir, from a data frame (plus the MANUAL marker).
write_claims <- function(df, marker = TRUE) {
  p <- withr::local_tempfile(fileext = ".csv", .local_envir = parent.frame())
  head <- if (marker) "# MANUAL: no source. test file" else character()
  con <- textConnection("body", "w", local = TRUE)
  utils::write.csv(df, con, row.names = FALSE, quote = FALSE)
  close(con)
  writeLines(c(head, body), p)
  p
}

good_claims_df <- function() {
  data.frame(tic_id = 111, sector = 98, claimed_period_days = 5, claimed_radius_earth = 2,
             other_years = "2018;2020", n_tests = 10, prediction_start = "2026-01-01",
             prediction_end = "2026-01-31", source_url = "https://example.org/a",
             date_read = "2026-01-02")
}

# ---- claims file reader ------------------------------------------------------------------
test_that("the shipped claims file reads: one row per control star, typed columns", {
  cl <- read_control_claims(claims_path)
  expect_s3_class(cl, "tbl_df")
  expect_identical(names(cl), CONTROL_CLAIM_COLUMNS)
  expect_gte(nrow(cl), 1L)
  expect_type(cl$tic_id, "double")
  expect_true(all(cl$claimed_period_days > 0))
  expect_s3_class(cl$date_read, "Date")
  expect_true(all(startsWith(cl$source_url, "https://")))
  # the claim is the article's: its source is the one recorded in the charter
  issues <- paste(readLines(file.path(project_root, "ISSUES.md")), collapse = "\n")
  expect_true(all(vapply(cl$source_url, grepl, logical(1), x = issues, fixed = TRUE)))
})

test_that("a claims file without the MANUAL marker, or with a bad value, is refused", {
  expect_error(read_control_claims(write_claims(good_claims_df(), marker = FALSE)), "MANUAL")
  bad <- good_claims_df()
  bad$claimed_period_days <- -1
  expect_error(read_control_claims(write_claims(bad)), "claimed_period_days")
  dup <- rbind(good_claims_df(), good_claims_df())
  expect_error(read_control_claims(write_claims(dup)), "duplicated")
  nourl <- good_claims_df()
  nourl$source_url <- "gizmo"
  expect_error(read_control_claims(write_claims(nourl)), "source_url")
  missing <- good_claims_df()[, setdiff(names(good_claims_df()), "date_read")]
  expect_error(read_control_claims(write_claims(missing)), "date_read")
  ok <- read_control_claims(write_claims(good_claims_df()))
  expect_equal(ok$tic_id, 111)
})

# ---- period-match rule -------------------------------------------------------------------
sig <- function(period, rank = seq_along(period)) {
  tibble::tibble(tic_id = 1, rank = rank, period = period, t0 = 1, duration = 0.1,
                 depth = 1e-3, depth_err = 1e-4, snr = 10 - rank, power = 1,
                 depth_odd = 1e-3, depth_even = 1e-3, odd_even_sigma = 0)
}

test_that("period_match: exact within tolerance, the half and double aliases, and a miss", {
  f <- c(1, 0.5, 2)
  expect_equal(period_match(5.02, 5, 0.01, f)$factor, 1)
  expect_true(period_match(5.02, 5, 0.01, f)$match)
  expect_equal(period_match(2.51, 5, 0.01, f)$factor, 0.5)
  expect_equal(period_match(9.95, 5, 0.01, f)$factor, 2)
  miss <- period_match(7.3, 5, 0.01, f)
  expect_false(miss$match)
  expect_true(is.na(miss$factor))
  # the tolerance is strict, as in recovered(): exactly at the tolerance is not
  # a match (0.5 / 8 = 0.0625 is exact in binary floating point)
  expect_false(period_match(8.5, 8, 0.0625, 1)$match)
  expect_true(period_match(8.49, 8, 0.0625, 1)$match)
  expect_false(period_match(NA_real_, 5, 0.01, f)$match)
})

test_that("control_verdict: RECOVERED (exact or alias), NOT RECOVERED, INDETERMINATE", {
  f <- c(1, 0.5, 2)
  exact <- control_verdict(sig(c(5.01, 1.7, 8.4)), "ok", 5, 0.01, f)
  expect_identical(exact$verdict, "RECOVERED")
  expect_equal(exact$matched_rank, 1L)
  expect_equal(exact$match_factor, 1)

  alias <- control_verdict(sig(c(1.7, 10.03, 8.4)), "ok", 5, 0.01, f)
  expect_identical(alias$verdict, "RECOVERED")
  expect_equal(alias$matched_rank, 2L)
  expect_equal(alias$match_factor, 2)

  # a lower rank matches; the first matching rank is reported
  both <- control_verdict(sig(c(1.7, 5.0, 2.5)), "ok", 5, 0.01, f)
  expect_equal(both$matched_rank, 2L)

  miss <- control_verdict(sig(c(1.7, 7.3, 8.4)), "ok", 5, 0.01, f)
  expect_identical(miss$verdict, "NOT RECOVERED")
  expect_true(is.na(miss$matched_rank))
  expect_match(miss$reason, "no top signal")

  nodata <- control_verdict(NULL, "no_data", 5, 0.01, f)
  expect_identical(nodata$verdict, "INDETERMINATE")
  expect_match(nodata$reason, "no_data")
  nosig <- control_verdict(sig(numeric()), "ok", 5, 0.01, f)
  expect_identical(nosig$verdict, "INDETERMINATE")
  noclaim <- control_verdict(sig(5), "ok", NA_real_, 0.01, f)
  expect_identical(noclaim$verdict, "INDETERMINATE")
  expect_match(noclaim$reason, "claimed period")
})

# ---- radius -------------------------------------------------------------------------------
test_that("implied radius from depth and stellar radius; INDETERMINATE without a stellar radius", {
  # a Sun-sized star and a depth of (1 / SOLAR_TO_EARTH_RADII)^2 is one Earth radius
  d <- (1 / SOLAR_TO_EARTH_RADII)^2
  r <- implied_radius(d, d / 10, 1, 0.1)
  expect_equal(r$radius_earth, 1, tolerance = 1e-12)
  # relative error: half the depth's plus the star's, in quadrature
  expect_equal(r$radius_err, sqrt(0.1^2 + 0.05^2), tolerance = 1e-12)
  expect_true(is.na(implied_radius(d, d / 10, NA_real_, NA_real_)$radius_earth))

  expect_identical(radius_verdict(1, 0.1, 1.15, 2)$verdict, "CONSISTENT")
  expect_identical(radius_verdict(1, 0.1, 1.3, 2)$verdict, "INCONSISTENT")
  nr <- radius_verdict(NA_real_, NA_real_, 1.3, 2, reason = "no stellar radius")
  expect_identical(nr$verdict, "INDETERMINATE")
  expect_match(nr$reason, "no stellar radius")
})

test_that("the TIC response parser reads the radius, and reports a bad reply instead of failing", {
  txt <- '{"status":"COMPLETE","data":[{"ID":111,"version":"20190415","rad":0.5,"e_rad":0.05,"Teff":4000,"Tmag":9.5,"contratio":0.01}]}'
  p <- parse_tic_response(txt, 111)
  expect_identical(p$tic_status, "ok")
  expect_equal(p$tic_rad, 0.5)
  expect_equal(p$tic_e_rad, 0.05)
  none <- parse_tic_response('{"status":"COMPLETE","data":[]}', 111)
  expect_identical(none$tic_status, "not_found")
  expect_true(is.na(none$tic_rad))
  nullrad <- parse_tic_response('{"status":"COMPLETE","data":[{"ID":111,"version":"x","rad":null,"e_rad":null,"Teff":null,"Tmag":9,"contratio":null}]}', 111)
  expect_identical(nullrad$tic_status, "ok")
  expect_true(is.na(nullrad$tic_rad))
  junk <- parse_tic_response("<html>error</html>", 111)
  expect_identical(junk$tic_status, "bad_reply")
  expect_true(nzchar(junk$tic_message))
  # the request names exactly the star asked for
  expect_match(tic_request_json(4206066), '"values":["4206066"]', fixed = TRUE)
})

# ---- edge proximity -----------------------------------------------------------------------
test_that("edge distance: days from each event to its segment's nearest edge; NA in a gap", {
  time <- c(seq(0, 10, by = 0.01), seq(15, 20, by = 0.01))
  seg <- segment_ids(time, 0.5)
  d <- edge_distance(c(1, 9.5, 12, 19.9), time, seg)
  expect_equal(d, c(1, 0.5, NA, 0.1), tolerance = 1e-9)
  expect_length(edge_distance(numeric(), time, seg), 0)
})

# ---- the control tables -------------------------------------------------------------------
fake_item <- function(tic, period = 5, depth = 2e-3, status = "ok") {
  lc <- synthetic_lc(period = period, depth = depth, seed = 3)
  cad <- if (status == "ok") {
    tibble::tibble(tic_id = tic, time = lc$time, flux = 1000 * lc$flux,
                   flux_err = 1000 * lc$err, quality = 0L)
  }
  list(manifest = manifest_row(tic, status), cadences = cad)
}

test_that("build_control_tables: verdict, cutoff, events and edges from the search output", {
  cfg_s <- stage_cfg(CONFIG, CONFIG_STAGES$search)
  cfg_c <- stage_cfg(CONFIG, CONFIG_STAGES$control)
  claims <- read_control_claims(write_claims(good_claims_df()))
  item <- fake_item(111)
  # the real search is slow; a stub returns what search_one would
  searched <- list(list(
    summary = tibble::tibble(tic_id = 111, search_status = "ok", n_binned = 100L, noise_ppm = 900,
                             bin_seconds = 0, bls_seconds = 0, flipped_best_snr = 4,
                             flipped_best_period = 2, flipped_seconds = 0),
    signals = sig(c(5.01, 1.7, 8.4)) |> dplyr::mutate(tic_id = 111),
    events = tibble::tibble(tic_id = 111, rank = 1L, time = c(3989, 3994.01), depth = 1e-3,
                            n_in = c(12L, 0L), snr = c(5, NA))
  ))
  stellar <- tibble::tibble(tic_id = 111, tic_status = "ok", tic_version = "v", tic_rad = 1,
                            tic_e_rad = 0.1, tic_teff = 5000, tic_tmag = 9, tic_contratio = 0,
                            tic_message = NA_character_)
  threshold <- tibble::tibble(metric = c("flipped_q99", "n_flipped"), value = c(8, 10))
  out <- build_control_tables(claims, list(item), searched, stellar, threshold,
                              sampled_tic = c(1, 2), cfg_s, cfg_c)
  ct <- out$controls
  expect_equal(nrow(ct), 1L)
  expect_identical(ct$verdict, "RECOVERED")
  expect_equal(ct$cutoff_snr, 8)
  expect_identical(ct$cutoff_metric, cfg_c$control_cutoff_metric)
  expect_true(ct$above_cutoff)       # matched signal SNR 9 > 8
  expect_false(ct$in_random_sample)
  expect_equal(ct$n_events_with_data, 1L)
  expect_true(is.finite(ct$min_edge_distance_days))
  expect_identical(ct$radius_verdict %in% c("CONSISTENT", "INCONSISTENT"), TRUE)
  expect_identical(names(ct), CONTROL_COLUMNS)
  # the claim of the number of tests is DROPPED, with the one reason (R/control.R)
  expect_identical(ct$n_tests_verdict, N_TESTS_VERDICT)
  expect_identical(ct$n_tests_reason, N_TESTS_REASON)
  expect_setequal(names(out), c("controls", "control_signals", "control_events", "control_cadences"))
  expect_true(all(out$control_events$tic_id == 111))
  expect_true(all(c("edge_distance_days", "near_edge") %in% names(out$control_events)))
  # the cadences are the search's own preparation (per-segment normalised, edge-trimmed)
  expect_lt(abs(stats::median(out$control_cadences$flux) - 1), 1e-3)

  # a failed download: INDETERMINATE, still one row
  out2 <- build_control_tables(claims, list(fake_item(111, status = "download_failed")),
                               list(empty_search(111, "no_data")), stellar, threshold,
                               sampled_tic = 1, cfg_s, cfg_c)
  expect_identical(out2$controls$verdict, "INDETERMINATE")
  expect_identical(out2$controls$radius_verdict, "INDETERMINATE")
  expect_identical(out2$controls$n_tests_verdict, "DROPPED")
  expect_equal(nrow(out2$control_cadences), 0L)
})

# ---- isolation ----------------------------------------------------------------------------
test_that("no sample, calibration or threshold target depends on a control target", {
  if (!expect_tracked(file.path(project_root, "_targets.R"))) return(invisible())
  net <- withr::with_dir(project_root, targets::tar_network(targets_only = TRUE, outdated = FALSE))
  ed <- net$edges
  upstream <- function(node) {
    seen <- character()
    todo <- node
    while (length(todo) > 0) {
      parents <- setdiff(ed$from[ed$to %in% todo], seen)
      seen <- c(seen, parents)
      todo <- parents
    }
    seen
  }
  sample_outputs <- c("signals", "stars", "events", "threshold", "calibration", "inj_results",
                      "signals_file", "stars_file", "events_file", "threshold_file",
                      "calibration_file", "integrity")
  expect_true(all(sample_outputs %in% net$vertices$name))
  for (o in sample_outputs) {
    expect_identical(grep("^(control|cfg_control)", upstream(o), value = TRUE), character(0), info = o)
  }
  # the falsification: the control table itself does depend on control targets
  expect_true(any(grepl("^control_", upstream("controls"))))
})

# ---- reporting and the isolation comparison ------------------------------------------------
test_that("compare_sample_outputs: SAME, DIFFERENT, and INDETERMINATE for a missing table", {
  a <- withr::local_tempdir()
  b <- withr::local_tempdir()
  df <- data.frame(tic_id = c(1, 2), snr = c(3.5, 4.5))
  nanoparquet::write_parquet(df, file.path(a, "signals.parquet"))
  nanoparquet::write_parquet(df, file.path(b, "signals.parquet"))
  nanoparquet::write_parquet(df, file.path(a, "stars.parquet"))
  df2 <- df
  df2$snr[2] <- 4.6
  nanoparquet::write_parquet(df2, file.path(b, "stars.parquet"))
  out <- compare_sample_outputs(a, b, c("signals", "stars", "threshold"))
  expect_identical(out$state, c("SAME", "DIFFERENT", "INDETERMINATE"))
  expect_identical(out$same_sha256[1:2], c(TRUE, FALSE))
})

test_that("the report table and sentence are derived from the controls row", {
  ct <- tibble::as_tibble(stats::setNames(as.list(rep(NA, length(CONTROL_COLUMNS))), CONTROL_COLUMNS))
  ct$tic_id <- 111; ct$verdict <- "RECOVERED"; ct$verdict_reason <- "top signal 1 is at the claimed period"
  ct$search_status <- "ok"; ct$period <- 5.01; ct$claimed_period_days <- 5; ct$reported_rank <- 1L
  ct$snr <- 9.25; ct$cutoff_snr <- 52; ct$cutoff_metric <- "flipped_q99"; ct$above_cutoff <- FALSE
  ct$depth <- 4e-4; ct$depth_err <- 5e-5; ct$duration <- 0.08
  ct$n_events_predicted <- 18L; ct$n_events_with_data <- 14L; ct$n_events_near_edge <- 1L
  ct$min_edge_distance_days <- 0.05; ct$implied_radius_earth <- 1.3; ct$implied_radius_err <- 0.15
  ct$claimed_radius_earth <- 1.4; ct$radius_verdict <- "CONSISTENT"; ct$radius_reason <- "ok"
  long <- control_result_long(ct)
  expect_setequal(long$quantity, CONTROL_REPORT)
  expect_identical(long$value[long$quantity == "depth_ppm"], "400")
  s <- control_sentence(long)
  expect_match(s, "RECOVERED")
  expect_match(s, "below the cutoff 52.0")
  expect_match(s, "14 of 18 predicted transits")
  expect_snapshot(cat(s))
})

test_that("control run-log rows use the shared columns", {
  man <- manifest_row(111, "ok", bytes = 1e6, seconds = 2, download_seconds = 1.5, reduce_seconds = 0.5)
  summ <- tibble::tibble(tic_id = 111, search_status = "ok", bin_seconds = 0.1, bls_seconds = 3,
                         flipped_seconds = 3)
  meta <- data.frame(name = c("control_stellar_abc", "x"), parent = c("control_stellar", NA),
                     seconds = c(0.7, 9), type = c("branch", "stem"))
  p <- withr::local_tempfile(fileext = ".parquet")
  writeBin(raw(10), p)
  rows <- control_run_log_rows("1c-control", "n1", 8L, man, summ, meta, c(controls = p), 60, "abc", "t")
  expect_identical(names(rows), RUN_LOG_COLUMNS)
  expect_equal(rows$seconds_sum[rows$step == "control:tic_query"], 0.7)
  expect_equal(rows$bytes_out[rows$step == paste0("parquet:", basename(p))], 10)
  expect_true(all(rows$stage == "1c-control"))
})

test_that("the prediction check is computed from the result, item by item", {
  long <- tibble::tibble(tic_id = 1, quantity = CONTROL_REPORT, value = NA_character_)
  set <- function(q, v) long$value[long$quantity == q] <<- v
  set("verdict", "RECOVERED"); set("match_factor", "1"); set("reported_rank", "2")
  set("above_cutoff", "FALSE"); set("n_events_with_data", "10"); set("n_events_predicted", "16")
  set("n_events_near_edge", "1"); set("radius_verdict", "CONSISTENT")
  p <- control_prediction_table(long)
  expect_identical(p$held, c(TRUE, TRUE, FALSE, TRUE, TRUE, NA, TRUE))
  set("verdict", "NOT RECOVERED")
  expect_false(control_prediction_table(long)$held[1])
})
