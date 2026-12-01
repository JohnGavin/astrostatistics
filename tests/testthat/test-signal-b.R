testthat::local_edition(3)

# plans/0026-s110-forecast.md section "Signal B": the search with A masked, the detection gate, a forecast in its own
# frozen file only when the gate passes, its rows in the database, and the pre-registered record's B entry.
cfg_b <- stage_cfg(CONFIG, CONFIG_STAGES$signal_b)
cfg_fc <- stage_cfg(CONFIG, CONFIG_STAGES$forecast)
cfg_s <- stage_cfg(CONFIG, CONFIG_STAGES$search)

# A fit shaped like timing_fit_ephemeris()'s result (as in test-forecast.R), and its hypotheses table.
fake_eph_b <- function(hyp, chi2_red = 1) {
  list(ok = TRUE, reason = NA_character_, t0 = hyp$t0[1], period = hyp$period[1], t0_err = 1e-3, period_err = 1e-5,
       cov = 0, chi2 = min(hyp$chi2), chi2_red = chi2_red, dof = 4L, hypotheses = hyp)
}
hyp_b <- function(t0, period, chi2, off_20 = 100) {
  tibble::tibble(hyp = seq_along(t0), t0 = t0, period = period, var_t0 = 1e-6, var_p = 1e-10, cov = 0, chi2 = chi2,
                 off_10 = 0, off_20 = off_20)
}

# ---- settings -----------------------------------------------------------------------------------------------------------

test_that("every signal B setting lives in config.R and is read through cfg_signal_b; 11.13 is typed once", {
  expect_setequal(CONFIG_STAGES$signal_b, names(CONFIG)[startsWith(names(CONFIG), "signal_b_")])
  read_all <- function(f) paste(readLines(file.path(project_root, f), warn = FALSE), collapse = "\n")
  keys <- function(txt, prefix) sub(paste0("^", prefix), "", regmatches(txt, gregexpr(paste0(prefix, "signal_b_[a-z_]+"), txt))[[1]])
  used <- unique(c(keys(read_all("R/signal_b.R"), "cfg_b\\$"), keys(read_all("R/forecast.R"), "cfg_b\\$"),
                   keys(read_all("_targets.R"), "cfg_signal_b\\$")))
  expect_true(all(used %in% CONFIG_STAGES$signal_b))
  # the period of B is typed in config.R only (and the plan, which is the record), never in code
  no_comments <- function(f) paste(sub("#.*$", "", readLines(file.path(project_root, f), warn = FALSE)), collapse = "\n")
  code <- vapply(c("R/signal_b.R", "R/forecast.R", "R/prereg_b.R", "_targets.R"), no_comments, character(1))
  expect_false(any(grepl("11\\.13", code)))
})

# ---- masking A ----------------------------------------------------------------------------------------------------------

test_that("the A mask removes the injected A transits at every alias and leaves the rest", {
  # two kept aliases of A with different lines
  al <- forecast_aliases(fake_eph_b(hyp_b(t0 = c(1000, 1000.4), period = c(3, 3.001), chi2 = c(5, 5.5), off_20 = c(100, 101))), cfg_fc)
  expect_true(al$ok)
  expect_equal(nrow(al$hyp), 2L)
  time <- seq(990, 1030, by = 0.01)
  half <- cfg_b$signal_b_mask_half_width_durations * 0.05
  centres <- signal_b_a_centres(al, min(time) - half, max(time) + half)
  expect_true(all(c(1000, 1003, 1000.4, 1003.401) %in% round(centres, 3)))
  keep <- signal_b_keep(time, centres, half)
  # nothing kept lies within half a window of any alias' A transit, and everything outside every window is kept
  dist <- vapply(time, function(t) min(abs(t - centres)), numeric(1))
  expect_true(all(dist[keep] > half))
  expect_true(all(keep[dist > half]))
  expect_lt(sum(keep), length(time))
  # a point between two A transits of both aliases (1001.5 is 1.5 d from 1000 and from 1003) is kept
  expect_true(keep[which.min(abs(time - 1001.5))])
  # no alias, no mask: refused rather than left unmasked
  expect_error(signal_b_a_centres(list(ok = FALSE, reason = "none"), 0, 1), "cannot be masked")
})

# ---- the gate -----------------------------------------------------------------------------------------------------------

peaks_fixture <- function(period, snr, sector = seq_along(period)) tibble::tibble(sector = sector, period = period, snr = snr)

test_that("the gate gives 'no B forecast' on a sector set that fails it and a forecast on one that passes", {
  P <- cfg_b$signal_b_period_d
  tol <- cfg_b$signal_b_match_tol_d
  cut <- 20
  pass2 <- signal_b_gate(peaks_fixture(c(P + 0.01, P - 0.02, P + 0.4), c(25, 30, 5)), cut, cfg_b)
  expect_equal(pass2$outcome, "B forecast")
  expect_equal(pass2$peaks$pass, c(TRUE, TRUE, FALSE))
  one <- signal_b_gate(peaks_fixture(c(P + 0.01, P + 0.4, P + 0.4), c(25, 30, 5)), cut, cfg_b)
  expect_equal(one$outcome, "no B forecast")                          # the strong peak of sector 2 is at the wrong period
  weak <- signal_b_gate(peaks_fixture(c(P, P, P), c(19.9, 19.9, 19.9)), cut, cfg_b)
  expect_equal(weak$outcome, "no B forecast")                         # right period, under the cutoff
  # the edges: SNR equal to the cutoff counts; a period just inside the tolerance counts, just outside does not
  edge <- signal_b_gate(peaks_fixture(c(P + 0.999 * tol, P - 0.999 * tol, P), c(cut, cut, cut)), cut, cfg_b)
  expect_equal(signal_b_gate(peaks_fixture(P + 1.001 * tol, cut), cut, cfg_b)$outcome, "no B forecast")
  expect_equal(edge$outcome, "B forecast")
  expect_equal(sum(edge$peaks$pass), 3L)
  expect_match(weak$reason, "0 of 3 sectors")
})

test_that("the gate says INDETERMINATE, with the reason, when there is no cutoff or no sector, never 'no B forecast'", {
  P <- cfg_b$signal_b_period_d
  expect_equal(signal_b_gate(peaks_fixture(c(P, P, P), c(50, 50, 50)), NA_real_, cfg_b)$outcome, "INDETERMINATE")
  expect_match(signal_b_gate(peaks_fixture(c(P, P, P), c(50, 50, 50)), NA_real_, cfg_b)$reason, "no finite cutoff")
  empty <- signal_b_gate(peaks_fixture(numeric(), numeric()), 10, cfg_b)
  expect_equal(empty$outcome, "INDETERMINATE")
  expect_match(empty$reason, "no sector")
  # a sector with no peak (NA) does not count, and does not make the others fail
  na <- signal_b_gate(peaks_fixture(c(P, P, NA), c(30, 30, NA)), 20, cfg_b)
  expect_equal(na$outcome, "B forecast")
})

test_that("the cutoff is the controls' metric of the threshold table, and NA when it is absent or not one value", {
  th <- tibble::tibble(metric = c("flipped_q95", "flipped_q99"), value = c(14, 52))
  expect_equal(signal_b_cutoff(th, "flipped_q99"), 52)
  expect_true(is.na(signal_b_cutoff(th, "flipped_q50")))
  expect_true(is.na(signal_b_cutoff(rbind(th, th), "flipped_q99")))
  expect_true(is.na(signal_b_cutoff(tibble::tibble(metric = "flipped_q99", value = NA_real_), "flipped_q99")))
})

# ---- the search on synthetic sectors --------------------------------------------------------------------------------------

A_LINE <- c(t0 = 1000.5, period = 3.18, duration = 0.08, depth = 2e-3)
B_LINE <- c(t0 = 1002, period = 11.13, duration = 0.1, depth = 4e-3)

# A prepared sector (what timing_prepare_sector() returns) of 27 days at 30 minutes, with A injected on a line shared by all
# sectors (the line of the alias mixture) and B when `with_b`.
syn_sector <- function(sector, start, with_b, seed) {
  n <- 1296L
  time <- start + (seq_len(n) - 1) * (30 / 1440)
  flux <- withr::with_seed(seed, 1 + stats::rnorm(n, 0, 5e-4))
  flux <- inject_box(time, flux, A_LINE[["period"]], A_LINE[["t0"]], A_LINE[["duration"]], A_LINE[["depth"]])
  if (with_b) {
    flux <- inject_box(time, flux, B_LINE[["period"]], B_LINE[["t0"]], B_LINE[["duration"]], B_LINE[["depth"]])
  }
  err <- rep(5e-4, n)
  list(sector = as.integer(sector), exptime_s = 1800, time = time, flux = flux, err = err, width = 30 / 1440,
       sigma = robust_sd(flux), spec = bls_spectrum(time, flux, err, cfg_s))
}
syn_prepared <- function(with_b) Map(function(s, st, sd) syn_sector(s, st, with_b, sd), c(6L, 32L, 98L), c(1000, 1100, 1200), c(1, 2, 3))
al_syn <- function() forecast_aliases(fake_eph_b(hyp_b(t0 = A_LINE[["t0"]], period = A_LINE[["period"]], chi2 = 5)), cfg_fc)

test_that("on synthetic sectors with B injected the search finds it with A masked and the gate passes; without B it fails", {
  skip_if_not(reticulate::py_module_available("astropy"), "astropy is not available")
  withB <- syn_prepared(TRUE)
  noB <- syn_prepared(FALSE)
  s1 <- signal_b_search(withB, al_syn(), A_LINE[["period"]], 0.01, cutoff = 10, cfg_s, cfg_b)
  expect_equal(s1$outcome, "B forecast")
  expect_true(all(s1$table$n_masked > 0))
  expect_true(all(abs(s1$table$delta_period_d) <= cfg_b$signal_b_match_tol_d))
  expect_true(all(s1$table$period >= cfg_b$signal_b_period_min_d & s1$table$period <= cfg_b$signal_b_period_max_d))
  # the masked sectors carry no point within the mask of an A transit, and a B spectrum on the restricted periods
  for (p in s1$prepared) {
    half <- cfg_b$signal_b_mask_half_width_durations * A_LINE[["duration"]]
    ph <- abs(((p$time - A_LINE[["t0"]] + A_LINE[["period"]] / 2) %% A_LINE[["period"]]) - A_LINE[["period"]] / 2)
    expect_true(all(ph > half - 1e-9))
    expect_true(all(p$spec$period >= cfg_b$signal_b_period_min_d - 1e-9 & p$spec$period <= cfg_b$signal_b_period_max_d + 1e-9))
  }
  s0 <- signal_b_search(noB, al_syn(), A_LINE[["period"]], 0.01, cutoff = 10, cfg_s, cfg_b)
  expect_equal(s0$outcome, "no B forecast")
  expect_equal(sum(s0$table$pass), 0L)
  # the set with B and a cutoff above its peaks fails: the gate reads the cutoff, not only the period
  hi <- signal_b_search(withB, al_syn(), A_LINE[["period"]], 0.01, cutoff = 1e3, cfg_s, cfg_b)
  expect_equal(hi$outcome, "no B forecast")
  expect_equal(sum(hi$table$pass), 0L)
})

# ---- the forecast and its freeze ---------------------------------------------------------------------------------------------

window_cfg <- function(lo, hi) {
  cfg <- cfg_fc
  cfg$forecast_s110_start_utc <- format(forecast_btjd_to_utc(lo, cfg), "%Y-%m-%d %H:%M:%S")
  cfg$forecast_s110_end_utc <- format(forecast_btjd_to_utc(hi, cfg), "%Y-%m-%d %H:%M:%S")
  cfg
}

test_that("a failed gate gives no forecast and says why; a passed gate gives a forecast table labelled B", {
  failed <- list(outcome = "no B forecast", reason = "0 of 3 sectors", prepared = list())
  fc0 <- signal_b_forecast(failed, 1, 11.13, 0.01, cfg_timing = list(), cfg_epoch = list(), cfg_fc, cfg_b)
  expect_equal(fc0$outcome, "no B forecast")
  expect_equal(nrow(fc0$table), 0L)
  expect_match(fc0$reason, "detection gate")
  # a passed gate, with the timing and the fit replaced by a fit of known hypotheses (the stages have their own tests)
  local_override("timing_run", function(...) list(times = tibble::tibble()))
  local_override("timing_epoch_run", function(...) list(stacks = tibble::tibble()))
  local_override("forecast_inputs", function(...) list(seeds = tibble::tibble(sector = c(10L, 20L))))
  local_override("forecast_fit", function(...) fake_eph_b(hyp_b(t0 = 1000, period = 3, chi2 = 4, off_20 = 100)))
  passed <- list(outcome = "B forecast", reason = "2 of 3", prepared = list())
  fc1 <- signal_b_forecast(passed, 4206066, 11.13, 0.01, list(), list(), window_cfg(1300, 1310), cfg_b)
  expect_equal(fc1$outcome, "frozen forecast")
  expect_true(all(fc1$table$signal == "B"))
  expect_true(all(c("ours", "ours_naive") %in% fc1$table$source))
  expect_false("prereg" %in% fc1$table$source)                       # their B times are not read here
  # a gate that passed with no transit in the window is "no B forecast" with that reason, never an empty frozen file
  fc2 <- signal_b_forecast(passed, 4206066, 11.13, 0.01, list(), list(), window_cfg(5000, 5001), cfg_b)
  expect_equal(fc2$outcome, "no B forecast")
  expect_match(fc2$reason, "no transit falls")
})

test_that("B's own freeze: nothing to freeze is 'none'; written once; one changed byte stops the run; A's file is not B's", {
  local_override("timing_run", function(...) list(times = tibble::tibble()))
  local_override("timing_epoch_run", function(...) list(stacks = tibble::tibble()))
  local_override("forecast_inputs", function(...) list(seeds = tibble::tibble(sector = c(10L, 20L))))
  local_override("forecast_fit", function(...) fake_eph_b(hyp_b(t0 = 1000, period = 3, chi2 = 4, off_20 = 100)))
  fc <- signal_b_forecast(list(outcome = "B forecast", reason = "x", prepared = list()), 1, 11.13, 0.01, list(), list(),
                          window_cfg(1300, 1310), cfg_b)
  d <- withr::local_tempdir()
  csv <- file.path(d, "b.csv")
  sha <- file.path(d, "b.sha256")
  today <- as.Date("2026-11-10")
  none <- signal_b_freeze(tibble::tibble(), csv, sha, cfg_fc, today)
  expect_equal(none$status, "none")
  expect_length(none$files, 0L)
  expect_false(file.exists(csv))
  # signal_b_freeze() takes the evidence about cached Sector 110 data (GitHub #42 finding 2) and passes it to
  # forecast_freeze(): undecidable (NA, the default) and cached (TRUE) refuse the first write and write nothing (GitHub #30
  # finding 5); FALSE writes the file, and a later call verifies it
  expect_error(signal_b_freeze(fc$table, csv, sha, cfg_fc, today), "cannot be decided")
  expect_error(signal_b_freeze(fc$table, csv, sha, cfg_fc, today, s110_cached = NA), "cannot be decided")
  expect_error(signal_b_freeze(fc$table, csv, sha, cfg_fc, today, s110_cached = TRUE), "already cached")
  expect_false(file.exists(csv))
  w <- signal_b_freeze(fc$table, csv, sha, cfg_fc, today, s110_cached = FALSE)
  expect_equal(w$status, "written")
  expect_equal(w$files, c(csv, sha))
  expect_equal(w$sha256, file_sha256(csv))
  expect_equal(signal_b_freeze(fc$table, csv, sha, cfg_fc, today)$status, "verified")
  # a later run that finds no forecast still checks the frozen file, it does not forget it
  expect_equal(signal_b_freeze(tibble::tibble(), csv, sha, cfg_fc, today)$status, "verified")
  bytes <- readBin(csv, "raw", file.size(csv))
  i <- which(bytes == charToRaw("1"))[2]
  bytes[i] <- charToRaw("2")
  writeBin(bytes, csv)
  expect_error(signal_b_freeze(fc$table, csv, sha, cfg_fc, today), "does not match its hash")
  bytes[i] <- charToRaw("1")
  writeBin(bytes, csv)
  expect_equal(signal_b_freeze(fc$table, csv, sha, cfg_fc, today)$status, "verified")
  # B has its own stem: A's frozen file is never the target of B's freeze
  expect_false(identical(cfg_b$signal_b_frozen_stem, cfg_fc$forecast_frozen_stem))
  targets_txt <- paste(readLines(file.path(project_root, "_targets.R"), warn = FALSE), collapse = "\n")
  expect_match(targets_txt, "signal_b_stem, file.path\\(cfg_plans\\$plans_dir, cfg_signal_b\\$signal_b_frozen_stem\\)")
  expect_match(targets_txt, "signal_b_freeze\\(signal_b_fc\\$table, paste0\\(signal_b_stem")
  # the target that writes B's file passes the probe, like the other freeze targets (GitHub #42 finding 2)
  expect_true(grepl("signal_b_freeze_files,\\s*signal_b_freeze\\([^;]*s110_cached = forecast_s110_cached\\(", targets_txt))
})

# ---- the database --------------------------------------------------------------------------------------------------------

test_that("B's rows join the database labelled signal B under their own example; without a B forecast nothing is added", {
  skip_if_not_installed("duckdb")
  e <- fake_eph_b(hyp_b(t0 = 1000, period = 3, chi2 = 4, off_20 = 100))
  cfgw <- window_cfg(1300, 1310)
  fw <- forecast_forward(e, list(status = "x"), 1, "A", cfgw)
  fb <- forecast_forward(e, list(status = "x"), 1, "B", cfgw)
  d <- withr::local_tempdir()
  freeze <- function(fwd, sig, stem) {
    tab <- forecast_frozen_table(fwd, 1, sig, cfgw)
    forecast_freeze(tab, file.path(d, paste0(stem, ".csv")), file.path(d, paste0(stem, ".sha256")), cfgw, as.Date("2026-11-10"), s110_cached = FALSE)
    forecast_read_frozen(file.path(d, paste0(stem, ".csv")), file.path(d, paste0(stem, ".sha256")))
  }
  fa <- freeze(fw, "A", "a")
  frb <- freeze(fb, "B", "b")
  bt <- list(forecasts = tibble::tibble(), components = tibble::tibble(), observations = tibble::tibble(), scores = tibble::tibble())
  base <- forecast_tables(fa, bt, 1, "A", cfgw)
  with_b <- forecast_tables(fa, bt, 1, "A", cfgw, frb, cfg_b)
  expect_equal(nrow(with_b$forecasts), nrow(base$forecasts) + nrow(frb$forecasts))
  b_rows <- with_b$forecasts[with_b$forecasts$example == cfg_b$signal_b_example, ]
  expect_equal(nrow(b_rows), nrow(frb$forecasts))
  expect_true(all(b_rows$signal == "B"))
  expect_true(all(b_rows$frozen_sha256 == frb$sha256))
  expect_true(all(with_b$forecasts$signal[with_b$forecasts$example == "s110_forward"] == "A"))
  expect_true(all(with_b$forecast_components$example[with_b$forecast_components$example == cfg_b$signal_b_example] == cfg_b$signal_b_example))
  expect_equal(sum(with_b$forecast_components$example == cfg_b$signal_b_example), nrow(frb$components))
  # the page reads "..._forward" as signal A's: B's example must not end in it
  expect_false(grepl("_forward$", cfg_b$signal_b_example))
  expect_equal(nrow(forecast_tables(fa, bt, 1, "A", cfgw, NULL, cfg_b)$forecasts), nrow(base$forecasts))
})

# ---- the pre-registered record's B entry ------------------------------------------------------------------------------------

b_json <- function(epochs = list(list(epoch = 5L, tc_btjd = 4300.5, tc_utc_calendar = "2026-11-05 12:00:00.000"),
                                 list(epoch = 6L, tc_btjd = 4311.6, tc_utc_calendar = "2026-11-16 14:24:00.000"))) {
  as.character(jsonlite::toJSON(list(A = list(P = 3.18, T0 = 3998.7, epochs = list(list(epoch = 1L, tc_btjd = 4300, tc_utc_calendar = "x"))),
                                     B = list(P = 11.1, T0 = 4000.8, epochs = epochs)), auto_unbox = TRUE))
}

test_that("signal B's entry of the record is parsed; a B without transits or without an entry is said, not an error", {
  e <- parse_prereg_ephemeris_b(b_json())
  expect_true(e$present)
  expect_equal(e$period_b, 11.1)
  expect_equal(e$epochs_b$epoch, 5:6)
  expect_equal(e$epochs_b$tc_btjd, c(4300.5, 4311.6))
  none <- parse_prereg_ephemeris_b(b_json(epochs = list()))
  expect_true(none$present)
  expect_equal(nrow(none$epochs_b), 0L)
  absent <- parse_prereg_ephemeris_b('{"A": {"P": 3, "T0": 1, "epochs": []}}')
  expect_false(absent$present)
  expect_true(is.na(absent$period_b))
})

test_that("fetch_prereg_ephemeris_b reads B from a local record after the md5 check and reports failures as a status", {
  skip_if(!nzchar(Sys.which("zip")), "no zip program")
  mk <- function(md5 = NULL, member_text = b_json()) {
    dir <- withr::local_tempdir(.local_envir = parent.frame())
    dir.create(file.path(dir, "pkg"))
    writeLines(member_text, file.path(dir, "pkg/ephemeris_final.json"))
    withr::with_dir(dir, utils::zip("rec.zip", "pkg/ephemeris_final.json", extras = "-q", zip = Sys.which("zip")))
    zp <- file.path(dir, "rec.zip")
    rec <- list(metadata = list(title = "Test, TIC 4206066"),
                files = list(list(key = "rec.zip", checksum = paste0("md5:", if (is.null(md5)) unname(tools::md5sum(zp)) else md5),
                                  links = list(self = paste0("file://", zp)))))
    writeLines(as.character(jsonlite::toJSON(rec, auto_unbox = TRUE)), file.path(dir, "record.json"))
    list(prereg_record_url = paste0("file://", file.path(dir, "record.json")), prereg_file_key = "rec.zip",
         prereg_member = "pkg/ephemeris_final.json", download_tries = 1L, download_timeout_s = 20)
  }
  r <- fetch_prereg_ephemeris_b(mk())
  expect_equal(r$status, "ok")
  expect_equal(nrow(r$epochs_b), 2L)
  expect_match(r$title, "TIC 4206066")
  bad <- fetch_prereg_ephemeris_b(mk(md5 = strrep("0", 32)))
  expect_equal(bad$status, "checksum_mismatch")
  expect_equal(nrow(bad$epochs_b), 0L)
  expect_equal(fetch_prereg_ephemeris_b(mk(member_text = "not json"))$status, "bad_reply")
  # the A parser and fetch are untouched: they still read the same record
  expect_equal(fetch_prereg_ephemeris(mk())$status, "ok")
})
