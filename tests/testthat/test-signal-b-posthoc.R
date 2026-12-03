testthat::local_edition(3)

# plans/0036-b-forecast-posthoc.md: a post hoc Sector 110 forecast of signal B (ours, the pre-registered record's, ExoFOP's),
# frozen once, labelled post hoc everywhere, leaving every earlier frozen file and plan 0026's outcome untouched.
cfg_p <- stage_cfg(CONFIG, CONFIG_STAGES$b_posthoc)
cfg_b <- stage_cfg(CONFIG, CONFIG_STAGES$signal_b)
cfg_fc <- stage_cfg(CONFIG, CONFIG_STAGES$forecast)
cfg_x <- stage_cfg(CONFIG, CONFIG_STAGES$b110)

plans_dir <- file.path(project_root, "plans")
exofop_csv <- file.path(plans_dir, paste0(cfg_p$b_posthoc_exofop_stem, ".csv"))
prereg_csv <- file.path(plans_dir, paste0(cfg_p$b_posthoc_prereg_stem, ".csv"))
window_btjd <- c(forecast_utc_to_btjd(cfg_fc$forecast_s110_start_utc, cfg_fc), forecast_utc_to_btjd(cfg_fc$forecast_s110_end_utc, cfg_fc))
TIC <- 4206066

# A fit shaped like timing_fit_ephemeris()'s result, with hypotheses (as in test-signal-b.R).
ph_eph <- function(t0 = 4034.3, period = 11.1327, chi2 = 4) {
  hyp <- tibble::tibble(hyp = 1L, t0 = t0, period = period, var_t0 = 1e-6, var_p = 1e-10, cov = 0, chi2 = chi2, off_10 = 0, off_20 = 100)
  list(ok = TRUE, reason = NA_character_, t0 = t0, period = period, t0_err = 1e-3, period_err = 1e-5, cov = 0, chi2 = chi2,
       chi2_red = 1, dof = 4L, hypotheses = hyp)
}

# Replace the timing and fit stages by stand-ins (they have their own tests), for the calling test.
stub_stages <- function(frame = parent.frame()) {
  local_override("timing_run", function(...) list(times = tibble::tibble()), frame = frame)
  local_override("timing_epoch_run", function(...) list(stacks = tibble::tibble()), frame = frame)
  local_override("forecast_inputs", function(...) list(seeds = tibble::tibble(sector = c(10L, 20L))), frame = frame)
  local_override("forecast_fit", function(...) ph_eph(), frame = frame)
}

failed_gate <- list(outcome = "no B forecast", reason = "0 of 3 sectors have a peak with SNR at least 52.04", prepared = list())

ours_of <- function() b_posthoc_ours(failed_gate, TIC, cfg_b$signal_b_period_d, 0.01, list(), list(), cfg_fc, cfg_b)
prereg_of <- function(csv = prereg_csv) b_posthoc_prereg_forward(csv, TIC, cfg_fc, cfg_b)
exofop_of <- function(csv = exofop_csv) b_posthoc_exofop_forward(csv, TIC, cfg_x, cfg_fc, cfg_b)
parts_of <- function(ours = ours_of()) list(ours = ours, prereg = prereg_of(), exofop = exofop_of())
table_of <- function(parts = parts_of()) b_posthoc_frozen_table(parts, TIC, cfg_b$signal_b_signal, cfg_fc, cfg_b, cfg_p)

# ---- settings ---------------------------------------------------------------------------------------------------------------

test_that("every post hoc setting lives in config.R and is read through cfg_b_posthoc; the code types none", {
  expect_setequal(CONFIG_STAGES$b_posthoc, names(CONFIG)[startsWith(names(CONFIG), "b_posthoc_")])
  txt <- paste(readLines(file.path(project_root, "R/signal_b_posthoc.R"), warn = FALSE), collapse = "\n")
  used <- unique(sub("^cfg_p\\$", "", regmatches(txt, gregexpr("cfg_p\\$b_posthoc_[a-z_]+", txt))[[1]]))
  expect_true(all(used %in% CONFIG_STAGES$b_posthoc))
  expect_match(cfg_p$b_posthoc_stem, "posthoc")
  expect_match(cfg_p$b_posthoc_label, "post hoc")
  expect_false(grepl("_forward$", cfg_p$b_posthoc_example))          # the Predictions page charts only "..._forward" examples
  expect_false(cfg_p$b_posthoc_stem %in% c(cfg_fc$forecast_frozen_stem, cfg_fc$forecast_amended_stem, cfg_b$signal_b_frozen_stem,
                                           CONFIG$exofop_frozen_stem))
})

# ---- the three sources, against a hand computation -----------------------------------------------------------------------------

test_that("exofop's B forecast is t0 + n P with sd sqrt(t0_err^2 + n^2 P_err^2), one unscaled component per transit in the window", {
  x <- utils::read.csv(exofop_csv, stringsAsFactors = FALSE)
  b <- x[x$id == cfg_x$b110_exofop_id_b, ]
  n <- seq(ceiling((window_btjd[1] - b$epoch_btjd) / b$period_d), floor((window_btjd[2] - b$epoch_btjd) / b$period_d))
  ex <- exofop_of()
  expect_true(ex$ok)
  expect_equal(nrow(ex$forecasts), length(n))
  expect_equal(ex$forecasts$cycle, as.integer(n))
  expect_equal(ex$forecasts$median, b$epoch_btjd + n * b$period_d, tolerance = 1e-8)
  sd <- sqrt(b$epoch_err_d^2 + n^2 * b$period_err_d^2)
  expect_equal(ex$components$sd, sd)
  expect_equal(ex$components$weight, rep(1, length(n)))
  # a normal's central 95% interval: median -/+ 1.959964 sd
  expect_equal(ex$forecasts$hi95 - ex$forecasts$median, 1.959964 * sd, tolerance = 1e-5)
  expect_true(all(ex$forecasts$median >= window_btjd[1] & ex$forecasts$median <= window_btjd[2]))
})

test_that("the pre-registered B times enter with their stated sigma, used as given, and only those inside the window", {
  x <- utils::read.csv(prereg_csv, stringsAsFactors = FALSE)
  b <- x[x$signal == cfg_b$signal_b_signal & x$tc_btjd >= window_btjd[1] & x$tc_btjd <= window_btjd[2], ]
  pr <- prereg_of()
  expect_true(pr$ok)
  expect_equal(pr$forecasts$median, b$tc_btjd)
  expect_equal(pr$forecasts$cycle, as.integer(b$epoch))
  expect_equal(pr$components$sd, b$sigma_d)
  expect_equal(pr$components$mean, b$tc_btjd)
  # a time outside the window is dropped; a missing sigma makes the source INDETERMINATE, never a made-up bar
  d <- withr::local_tempdir()
  y <- x[x$signal == "B", ]
  y$tc_btjd[1] <- window_btjd[1] - 5
  utils::write.csv(y, file.path(d, "p.csv"), row.names = FALSE)
  expect_equal(nrow(prereg_of(file.path(d, "p.csv"))$forecasts), nrow(y) - 1L)
  y$sigma_d[2] <- NA
  utils::write.csv(y, file.path(d, "q.csv"), row.names = FALSE)
  q <- prereg_of(file.path(d, "q.csv"))
  expect_false(q$ok)
  expect_match(q$reason, "sigma")
})

test_that("a missing or unusable input file makes that source INDETERMINATE with its reason, not an error", {
  gone <- file.path(withr::local_tempdir(), "nope.csv")
  expect_false(prereg_of(gone)$ok)
  expect_match(prereg_of(gone)$reason, "missing")
  expect_false(exofop_of(gone)$ok)
  expect_match(exofop_of(gone)$reason, "missing")
  d <- withr::local_tempdir()
  utils::write.csv(data.frame(id = "TOI 1.01", tic_id = 1), file.path(d, "e.csv"), row.names = FALSE)
  e <- exofop_of(file.path(d, "e.csv"))
  expect_false(e$ok)
  expect_match(e$reason, "lacks")
})

# ---- ours: the gate's verdict is ignored and recorded, INDETERMINATE when B cannot be timed -----------------------------------

test_that("ours is computed with the gate ignored: a failed gate still gives a forecast when the stages give an ephemeris", {
  stub_stages()
  cfg_w <- cfg_fc
  cfg_w$forecast_s110_start_utc <- format(forecast_btjd_to_utc(4340, cfg_fc), "%Y-%m-%d %H:%M:%S")
  cfg_w$forecast_s110_end_utc <- format(forecast_btjd_to_utc(4375, cfg_fc), "%Y-%m-%d %H:%M:%S")
  o <- b_posthoc_ours(failed_gate, TIC, cfg_b$signal_b_period_d, 0.01, list(), list(), cfg_w, cfg_b)
  expect_true(o$ok)
  expect_true(all(c("ours", "ours_naive") %in% o$forecasts$source))
  expect_true(all(o$forecasts$signal == "B"))
  # the same call through the protected function, with the gate failed, refuses: the post hoc path is what ignores it
  direct <- signal_b_forecast(failed_gate, TIC, cfg_b$signal_b_period_d, 0.01, list(), list(), cfg_w, cfg_b)
  expect_equal(direct$outcome, "no B forecast")
})

test_that("ours is INDETERMINATE with the reason when B cannot be timed: too few times, no ephemeris, an error, no transit in the window", {
  stub_stages()
  local_override("forecast_fit", function(...) list(ok = FALSE, reason = "fewer entry times than needed in sector 32 (2 of 3)"))
  few <- ours_of()
  expect_false(few$ok)
  expect_match(few$reason, "fewer entry times than needed in sector 32")
  expect_match(few$reason, "failed gate's verdict set aside")
  expect_false(grepl("gate passed", few$reason, fixed = TRUE))     # the gate failed: no reason may say it passed
  expect_equal(nrow(few$forecasts), 0L)
  local_override("timing_run", function(...) stop("no usable light curve in sector 6"))
  err <- ours_of()
  expect_false(err$ok)
  expect_match(err$reason, "no usable light curve in sector 6")
  expect_match(err$reason, "stopped")
  stub_stages()
  # a window with no B transit of ours
  nowhere <- cfg_fc
  nowhere$forecast_s110_start_utc <- "2030-01-01 00:00:00"
  nowhere$forecast_s110_end_utc <- "2030-01-02 00:00:00"
  none <- b_posthoc_ours(failed_gate, TIC, cfg_b$signal_b_period_d, 0.01, list(), list(), nowhere, cfg_b)
  expect_false(none$ok)
  expect_match(none$reason, "no transit falls")
})

test_that("with ours INDETERMINATE the other two are still frozen and ours has a status row with its reason: never silently dropped", {
  parts <- parts_of(list(ok = FALSE, reason = "fewer entry times than needed in sector 32 (2 of 3)",
                         forecasts = tibble::tibble(), components = tibble::tibble()))
  tab <- table_of(parts)
  expect_setequal(unique(tab$source[tab$row_type == "forecast"]), c("prereg", "exofop"))
  st <- tab[tab$row_type == "status", ]
  expect_setequal(st$source, c("ours", "prereg", "exofop"))
  expect_equal(st$outcome[st$source == "ours"], "INDETERMINATE")
  expect_match(st$reason[st$source == "ours"], "fewer entry times")
  expect_equal(st$outcome[st$source == "exofop"], "FROZEN")
})

# ---- the table: labels, transits ---------------------------------------------------------------------------------------------

test_that("every row of the frozen table says post hoc, and the transits are numbered by ExoFOP's times", {
  stub_stages()
  tab <- table_of()
  expect_gt(nrow(tab), 0L)
  expect_true(all(tab$label == cfg_p$b_posthoc_label))
  expect_false(anyNA(tab$label))
  expect_true(all(tab$signal == "B"))
  fc <- tab[tab$row_type == "forecast", ]
  ref <- fc[fc$source == "exofop", ]
  expect_equal(ref$transit[order(ref$median_btjd)], seq_len(nrow(ref)))
  # prereg's times are minutes from ExoFOP's, so they are the same transits
  pr <- fc[fc$source == "prereg", ]
  expect_equal(pr$transit[order(pr$median_btjd)], seq_len(nrow(pr)))
  # a time farther than the match share of the period from every reference time is not matched
  far <- parts_of()
  far$prereg$forecasts$median[1] <- far$prereg$forecasts$median[1] + 5 * cfg_b$signal_b_period_d
  far$prereg$components$mean[1] <- far$prereg$components$mean[1] + 5 * cfg_b$signal_b_period_d
  tf <- table_of(far)
  expect_true(is.na(tf$transit[tf$row_type == "forecast" & tf$source == "prereg"][1]))
  # components carry the transit of their forecast
  comp <- tab[tab$row_type == "component", ]
  expect_false(anyNA(comp$transit[comp$source %in% c("exofop", "prereg")]))
})

test_that("the table is deterministic: two builds from the same inputs are identical", {
  stub_stages()
  expect_identical(table_of(), table_of())
})

# ---- freezing ----------------------------------------------------------------------------------------------------------------

test_that("the freeze refuses when Sector 110 data is cached (TRUE) or undecidable (NA), and after the deadline; written once; verified after", {
  stub_stages()
  tab <- table_of()
  d <- withr::local_tempdir()
  csv <- file.path(d, "ph.csv")
  sha <- file.path(d, "ph.sha256")
  before <- as.Date("2026-11-25")
  expect_error(b_posthoc_freeze(tab, csv, sha, cfg_fc, before, s110_cached = TRUE), "already cached")
  expect_false(file.exists(csv))
  expect_error(b_posthoc_freeze(tab, csv, sha, cfg_fc, before, s110_cached = NA), "cannot be decided")
  expect_error(b_posthoc_freeze(tab, csv, sha, cfg_fc, before), "cannot be decided")      # the default is NA, not FALSE
  expect_false(file.exists(csv))
  expect_error(b_posthoc_freeze(tab, csv, sha, cfg_fc, as.Date(cfg_fc$forecast_freeze_deadline), s110_cached = FALSE), "deadline")
  expect_false(file.exists(csv))
  w <- b_posthoc_freeze(tab, csv, sha, cfg_fc, before, s110_cached = FALSE)
  expect_equal(w$status, "written")
  expect_equal(w$sha256, file_sha256(csv))
  expect_equal(forecast_read_hash(sha), w$sha256)
  v <- b_posthoc_freeze(tab, csv, sha, cfg_fc, before)             # verifying never runs the probe: a file is present
  expect_equal(v$status, "verified")
  expect_equal(nrow(v$drift), 0L)
  bytes <- readBin(csv, "raw", file.size(csv))
  bytes[length(bytes) - 3L] <- as.raw(bitwXor(as.integer(bytes[length(bytes) - 3L]), 1L))
  writeBin(bytes, csv)
  expect_error(b_posthoc_freeze(tab, csv, sha, cfg_fc, before), "does not match its hash")
})

test_that("with no forecast of any source there is nothing to freeze: status none, no file", {
  nothing <- function(why) list(ok = FALSE, reason = why, forecasts = tibble::tibble(), components = tibble::tibble())
  tab <- table_of(list(ours = nothing("a"), prereg = nothing("b"), exofop = nothing("c")))
  expect_equal(sum(tab$row_type == "forecast"), 0L)
  expect_equal(sum(tab$row_type == "status"), 3L)
  d <- withr::local_tempdir()
  r <- b_posthoc_freeze(tab, file.path(d, "x.csv"), file.path(d, "x.sha256"), cfg_fc, as.Date("2026-11-25"), s110_cached = FALSE)
  expect_equal(r$status, "none")
  expect_length(r$files, 0L)
  expect_false(file.exists(file.path(d, "x.csv")))
})

test_that("the frozen file reads back with its labels and transits, and its hash", {
  stub_stages()
  tab <- table_of()
  d <- withr::local_tempdir()
  b_posthoc_freeze(tab, file.path(d, "a.csv"), file.path(d, "a.sha256"), cfg_fc, as.Date("2026-11-25"), s110_cached = FALSE)
  ph <- b_posthoc_read_frozen(file.path(d, "a.csv"), file.path(d, "a.sha256"), cfg_p)
  expect_equal(ph$sha256, file_sha256(file.path(d, "a.csv")))
  expect_true(all(ph$forecasts$example == cfg_p$b_posthoc_example))
  expect_true(all(ph$forecasts$label == cfg_p$b_posthoc_label))
  expect_equal(nrow(ph$forecasts), sum(tab$row_type == "forecast"))
  expect_equal(nrow(ph$components), sum(tab$row_type == "component"))
  expect_equal(ph$forecasts$median, tab$median_btjd[tab$row_type == "forecast"])
})

# ---- earlier records untouched -------------------------------------------------------------------------------------------------

test_that("the original, amended and exofop A freezes still match their hashes; the post hoc file is a different one", {
  for (stem in c(cfg_fc$forecast_frozen_stem, cfg_fc$forecast_amended_stem, CONFIG$exofop_frozen_stem)) {
    csv <- file.path(plans_dir, paste0(stem, ".csv"))
    expect_true(file.exists(csv), info = stem)
    expect_equal(file_sha256(csv), forecast_read_hash(file.path(plans_dir, paste0(stem, ".sha256"))), info = stem)
  }
  expect_false(cfg_p$b_posthoc_stem %in% c(cfg_fc$forecast_frozen_stem, cfg_fc$forecast_amended_stem, CONFIG$exofop_frozen_stem,
                                           cfg_b$signal_b_frozen_stem))
})

test_that("plan 0026's outcome of record and B's search are byte-identical to origin/main, and no B file of the gate exists", {
  ref <- suppressWarnings(system2("git", c("-C", project_root, "rev-parse", "--verify", "--quiet", "origin/main"), stdout = TRUE, stderr = FALSE))
  skip_if(length(ref) == 0L, "no origin/main in this checkout")
  d <- system2("git", c("-C", project_root, "diff", "--no-ext-diff", "origin/main", "--", "plans/signal_b_outcome.csv",
                        "plans/signal_b_search.csv", "plans/forecast_s110.csv", "plans/forecast_s110.sha256",
                        "plans/forecast_s110_amended.csv", "plans/forecast_s110_amended.sha256", "plans/forecast_s110_exofop.csv",
                        "plans/forecast_s110_exofop.sha256", "plans/0027-exofop-request.md", "plans/0032-b-s110-test.md"), stdout = TRUE)
  expect_length(d, 0L)
  oc <- utils::read.csv(file.path(plans_dir, "signal_b_outcome.csv"), stringsAsFactors = FALSE)
  expect_equal(oc$outcome, "no B forecast")
  expect_false(file.exists(file.path(plans_dir, paste0(cfg_b$signal_b_frozen_stem, ".csv"))))
})

# ---- the database -------------------------------------------------------------------------------------------------------------

test_that("the database rows of the post hoc forecast are labelled post hoc under their own example; nothing else changes", {
  stub_stages()
  tab <- table_of()
  d <- withr::local_tempdir()
  b_posthoc_freeze(tab, file.path(d, "a.csv"), file.path(d, "a.sha256"), cfg_fc, as.Date("2026-11-25"), s110_cached = FALSE)
  ph <- b_posthoc_read_frozen(file.path(d, "a.csv"), file.path(d, "a.sha256"), cfg_p)
  fa <- list(forecasts = tibble::tibble(example = "s110_forward", star = TIC, signal = "A", source = "ours", sector = 110L, cycle = 1L,
                                        median = 4345, lo68 = 4344, hi68 = 4346, lo95 = 4343, hi95 = 4347, scale_s = 1, n_alias = 1L),
             components = tibble::tibble(source = "ours", cycle = 1L, alias = 1L, weight = 1, mean = 4345, sd = 1), sha256 = strrep("a", 64))
  bt <- list(forecasts = tibble::tibble(), components = tibble::tibble(), observations = tibble::tibble(), scores = tibble::tibble())
  base <- forecast_tables(fa, bt, TIC, "A", cfg_fc)
  withp <- b_posthoc_add_tables(base, ph, cfg_fc, cfg_p)
  added <- withp$forecasts[withp$forecasts$example == cfg_p$b_posthoc_example, ]
  expect_equal(nrow(added), nrow(ph$forecasts))
  expect_equal(nrow(withp$forecasts), nrow(base$forecasts) + nrow(ph$forecasts))
  expect_true(all(added$record_status == cfg_p$b_posthoc_label))
  expect_true(all(grepl("POST HOC", added$note, fixed = TRUE)))
  expect_true(all(added$frozen_sha256 == ph$sha256))
  expect_true(all(added$signal == "B"))
  expect_named(withp$forecasts, names(base$forecasts))
  expect_named(withp$forecast_components, names(base$forecast_components))
  expect_equal(sum(withp$forecast_components$example == cfg_p$b_posthoc_example), nrow(ph$components))
  # the rows that were there are unchanged
  expect_equal(withp$forecasts[withp$forecasts$example == "s110_forward", ], base$forecasts[base$forecasts$example == "s110_forward", ])
  # no frozen post hoc forecast: the tables come back as they were
  expect_identical(b_posthoc_add_tables(base, list(), cfg_fc, cfg_p), base)
})

test_that("ours INDETERMINATE reaches the database as a post hoc score row with its reason", {
  parts <- parts_of(list(ok = FALSE, reason = "fewer entry times than needed in sector 32 (2 of 3)", forecasts = tibble::tibble(),
                         components = tibble::tibble()))
  tab <- table_of(parts)
  d <- withr::local_tempdir()
  b_posthoc_freeze(tab, file.path(d, "a.csv"), file.path(d, "a.sha256"), cfg_fc, as.Date("2026-11-25"), s110_cached = FALSE)
  ph <- b_posthoc_read_frozen(file.path(d, "a.csv"), file.path(d, "a.sha256"), cfg_p)
  base <- list(forecasts = tibble::tibble(example = "s110_forward", star = TIC, signal = "A", source = "ours", sector = 110L, cycle = 1L,
                                          median = 4345, lo68 = 4344, hi68 = 4346, lo95 = 4343, hi95 = 4347, scale_s = 1, n_alias = 1L,
                                          frozen_sha256 = "x", record_status = "of record", note = NA_character_, ours_label = NA_character_,
                                          median_utc = "x", source_label = NA_character_, inner = 0.68, outer = 0.95),
               forecast_components = tibble::tibble(example = "s110_forward", source = "ours", cycle = 1L, alias = 1L, weight = 1, mean = 4345,
                                                    sd = 1, mean_utc = "x", weight_cut = 0.001),
               observations = tibble::tibble(), scores = tibble::tibble())
  withp <- b_posthoc_add_tables(base, ph, cfg_fc, cfg_p)
  sc <- withp$scores[withp$scores$example == cfg_p$b_posthoc_example, ]
  expect_equal(nrow(sc), 1L)
  expect_equal(sc$outcome, "INDETERMINATE")
  expect_match(sc$reason, "fewer entry times")
  expect_true(sc$post_hoc)
  expect_equal(sc$source, "ours")
})

# ---- the report -----------------------------------------------------------------------------------------------------------------

test_that("the report says post hoc, records the failed gate beside each outcome, and compares the sources per transit", {
  stub_stages()
  parts <- parts_of()
  tab <- table_of(parts)
  d <- withr::local_tempdir()
  fr <- b_posthoc_freeze(tab, file.path(d, "a.csv"), file.path(d, "a.sha256"), cfg_fc, as.Date("2026-11-25"), s110_cached = FALSE)
  ph <- b_posthoc_read_frozen(file.path(d, "a.csv"), file.path(d, "a.sha256"), cfg_p)
  rp <- b_posthoc_report_tables(parts, failed_gate, ph, fr, cfg_fc, cfg_p)
  expect_named(rp, c("outcome", "comparison", "components"))
  expect_true(all(rp$outcome$gate_outcome == "no B forecast"))
  expect_true(all(rp$outcome$label == cfg_p$b_posthoc_label))
  expect_setequal(rp$outcome$source, c("ours", "prereg", "exofop"))
  expect_true(all(rp$outcome$sha256 == fr$sha256))
  expect_true(all(rp$comparison$label == cfg_p$b_posthoc_label))
  ex <- rp$comparison[rp$comparison$source == "exofop", ]
  expect_equal(ex$dt_vs_exofop_min, rep(0, nrow(ex)))
  pr <- rp$comparison[rp$comparison$source == "prereg", ]
  expect_true(all(abs(pr$dt_vs_exofop_min) < 60))                      # the record and ExoFOP agree to within an hour
  expect_true(all(rp$components$label == cfg_p$b_posthoc_label))
})

# ---- the pipeline wiring ----------------------------------------------------------------------------------------------------------

test_that("_targets.R parses, freezes through forecast_freeze with the cached probe (never a typed FALSE), and the database carries the rows", {
  expect_no_error(parse(file.path(project_root, "_targets.R")))
  txt <- paste(readLines(file.path(project_root, "_targets.R"), warn = FALSE), collapse = "\n")
  code <- paste(sub("#.*$", "", strsplit(txt, "\n")[[1]]), collapse = "\n")
  expect_true(grepl("b_posthoc_freeze\\(bph_table[^;]*s110_cached = forecast_s110_cached\\(", code))
  expect_false(grepl("s110_cached = FALSE", code, fixed = TRUE))
  # the Sector 110 rows (plan 0037) wrap the post hoc B rows: both wrappers, in this order
  expect_true(grepl("forecast_db_write\\(s110_add_tables\\(b_posthoc_add_tables\\(forecast_tables\\(", code))
  expect_equal(lengths(regmatches(code, gregexpr("forecast_db_write\\(", code))), 1L)
  # the stem comes from the setting and the report is written under plans/ as signal_b_posthoc_*.csv
  expect_true(grepl("cfg_b_posthoc\\$b_posthoc_stem", code))
  expect_true(grepl('rec_out_targets\\("bph_report", "signal_b_posthoc"', code))
})
