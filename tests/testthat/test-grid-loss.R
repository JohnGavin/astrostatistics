testthat::local_edition(3)

row_base <- function(...) {
  # a lost row that none of C1 to C5 explains, then changed field by field
  r <- list(inj_period = 5, grid_min = 0.5, grid_max = 28, sig_snr_auto = 8, sig_snr_ofir = 7.9,
            auto_runner_snr = 5, ofir_best_period = 3.3, baseline_days = 50, baseline_p10 = 30)
  utils::modifyList(r, list(...))
}

test_that("row_status names lost, gained, both and neither, and refuses NA", {
  a <- c(TRUE, TRUE, FALSE, FALSE)
  b <- c(TRUE, FALSE, TRUE, FALSE)
  expect_identical(row_status(a, b), c("both", "lost", "gained", "neither"))
  expect_error(row_status(c(TRUE, NA), c(TRUE, TRUE)), "without NA")
  expect_error(row_status(TRUE, c(TRUE, FALSE)), "equal-length")
})

test_that("window_peak takes the highest SNR within the tolerance and errors on an empty window", {
  p <- c(4.9, 4.96, 5.0, 5.04, 5.2)
  s <- c(9, 3, 6, 7, 9)
  w <- window_peak(p, s, 5, 0.01) # 4.95 to 5.05: 4.96, 5.0, 5.04
  expect_equal(w$snr, 7)
  expect_equal(w$period, 5.04)
  expect_equal(w$n_trials, 3L)
  expect_error(window_peak(p, s, 7, 0.01), "No trial period")
  # a non-finite SNR is not a candidate
  expect_equal(window_peak(c(5, 5.01), c(NA, 2), 5, 0.01)$snr, 2)
})

test_that("each category is named by its own evidence, in the plan's order", {
  expect_identical(classify_lost(row_base(inj_period = 0.4)), "C1") # outside the grid
  expect_identical(classify_lost(row_base(inj_period = 30)), "C1")
  expect_identical(classify_lost(row_base(sig_snr_ofir = 6.3)), "C2") # 21 % lower
  expect_identical(classify_lost(row_base(sig_snr_ofir = 7.3, auto_runner_snr = 7.5)), "C4") # 8.75 % lower: kept, thin margin
  # exactly 10 % lower is NOT more than 10 % lower
  expect_identical(classify_lost(row_base(sig_snr_auto = 8, sig_snr_ofir = 7.2, auto_runner_snr = 5)), "C6")
  expect_identical(classify_lost(row_base(ofir_best_period = 10)), "C3") # 2 x the injection
  expect_identical(classify_lost(row_base(ofir_best_period = 2.5)), "C3") # 1/2
  expect_identical(classify_lost(row_base(ofir_best_period = 15)), "C3") # 3 x
  expect_identical(classify_lost(row_base(ofir_best_period = 10.04)), "C3") # within 1 % of 2 x
  expect_identical(classify_lost(row_base(auto_runner_snr = 7.5)), "C4") # margin 8 / 7.5 < 1.1
  expect_identical(classify_lost(row_base(auto_runner_snr = 7.5, baseline_days = 20)), "C4") # C4 before C5
  expect_identical(classify_lost(row_base(baseline_days = 20)), "C5")
  expect_identical(classify_lost(row_base()), "C6") # nothing holds
})

test_that("order: C1 beats C2, C2 beats C3, C3 beats C4", {
  expect_identical(classify_lost(row_base(inj_period = 0.4, sig_snr_ofir = 1)), "C1")
  expect_identical(classify_lost(row_base(sig_snr_ofir = 1, ofir_best_period = 10)), "C2")
  expect_identical(classify_lost(row_base(ofir_best_period = 10, auto_runner_snr = 7.5)), "C3")
})

test_that("a missing number is INDETERMINATE or falls through, never an invented category", {
  expect_identical(classify_lost(row_base(sig_snr_ofir = NA_real_)), "INDETERMINATE")
  expect_identical(classify_lost(row_base(ofir_best_period = NA_real_)), "INDETERMINATE")
  # a missing runner-up or baseline cannot support C4 or C5, so C6
  expect_identical(classify_lost(row_base(auto_runner_snr = NA_real_)), "C6")
  expect_identical(classify_lost(row_base(baseline_p10 = NA_real_, baseline_days = 1)), "C6")
  expect_error(classify_lost(list(inj_period = 5)), "needs")
})

test_that("hand-built C3 and C4 and C6 rows are named by the classifier (the plan's falsification)", {
  c3 <- row_base(ofir_best_period = 10, sig_snr_ofir = 8)
  c4 <- row_base(auto_runner_snr = 7.6)
  c6 <- row_base()
  expect_identical(vapply(list(c3, c4, c6), classify_lost, character(1)), c("C3", "C4", "C6"))
})

test_that("leading_cause needs two thirds of the lost rows, else INDETERMINATE", {
  r <- leading_cause(c(rep("C4", 8), "C6", "C2", "C3")) # 8 of 11 = 0.727
  expect_identical(r$verdict, "C4")
  expect_equal(r$largest_share, 8 / 11)
  r2 <- leading_cause(c(rep("C4", 7), rep("C6", 4))) # 7 of 11 = 0.636 < 2/3
  expect_identical(r2$verdict, "INDETERMINATE")
  expect_identical(r2$largest, "C4")
  expect_identical(leading_cause(rep("C2", 3))$verdict, "C2") # exactly all
  expect_identical(leading_cause(c("C4", "C4", "C6"))$verdict, "C4") # 2 of 3 is exactly 2/3
  # rows that could not be classified never make a leading cause
  expect_identical(leading_cause(rep("INDETERMINATE", 3))$verdict, "INDETERMINATE")
  expect_error(leading_cause(character()), "No lost rows")
})

test_that("local_rel_step is the median relative spacing, NA with fewer than two trials", {
  p <- 5 * (1 + 0.001 * (-10:10))
  expect_equal(local_rel_step(p, 5), 0.001 * 5 / 5, tolerance = 1e-9)
  expect_true(is.na(local_rel_step(c(1, 9), 5)))
})

test_that("peaks_and_runner skips the peak at the injected period", {
  # a spectrum with a signal at 5 (SNR 9) and two unrelated peaks, 3.3 (7) and 7.7 (6)
  period <- seq(1, 12, by = 0.01)
  snr <- 1 + 8 * exp(-((period - 5) / 0.02)^2) + 6 * exp(-((period - 3.3) / 0.02)^2) +
    5 * exp(-((period - 7.7) / 0.02)^2)
  spec <- data.frame(period = period, power = snr, snr = snr)
  r <- peaks_and_runner(spec, 5, 3, 0.05)
  expect_equal(r$peaks$period[1], 5)
  expect_equal(r$runner_period, 3.3)
  expect_equal(r$runner_snr, 7, tolerance = 1e-3)
  # when the signal is the only peak taken, there is no runner
  expect_true(is.na(peaks_and_runner(spec, 5, 1, 0.05)$runner_snr))
})

test_that("injected_binned is what inject_and_search searches: same flux, a box where injected", {
  cad <- data.frame(tic_id = 1, time = 3988.5 + (seq_len(2880) - 1) * (10 / 1440),
                    flux = withr::with_seed(2, 1 + stats::rnorm(2880, 0, 1e-3)), flux_err = 1e-3)
  cfg <- stage_cfg(CONFIG, CONFIG_STAGES$calibrate)
  cfg$seg_min_points <- 100L
  deep <- injected_binned(cad, 3, 0.02, cfg)
  none <- injected_binned(cad, 3, 0, cfg)
  expect_equal(deep$time, none$time)
  expect_gt(sum(none$flux - deep$flux > 0.01), 0L) # some points sit in the box
  expect_lt(sum(none$flux - deep$flux > 0.01), 0.1 * length(deep$time))
})

test_that("harmonic_ratio is s2 / s1 from the windows around P and 2P", {
  spec <- data.frame(period = c(4.99, 5, 5.01, 9.99, 10, 10.01), snr = c(1, 8, 2, 3, 6, 4))
  r <- harmonic_ratio(spec, 5, 0.01)
  expect_equal(unname(r), c(8, 6, 0.75))
  expect_equal(names(r), c("s1", "s2", "ratio"))
  expect_error(harmonic_ratio(spec, 7, 0.01), "No trial period")
})

mk_rows <- function(...) {
  d <- data.frame(status = c("lost", "lost", "lost", "both", "both", "neither"),
                  cause = c("C3", "C3", "C3", NA, NA, NA),
                  r_auto = c(0.95, 0.92, 0.5, 0.4, 0.99, 0.3),
                  s1_auto = 10, s2_auto = 9, s1_ofir = 9.5, s2_ofir = 9)
  utils::modifyList(d, list(...))
}

test_that("near_tie_tests: T1 and T2 can each fail, and a missing number is INDETERMINATE", {
  # two of three C3 lost rows have r >= 0.9 (2/3, enough), but a lost row has r_auto 0.5
  # < 0.8 among the recovered rows: T2 fails
  r <- near_tie_tests(mk_rows())
  expect_equal(r$t1_share, 2 / 3)
  expect_true(r$t1)
  expect_equal(r$t2_low_rows, 2L) # the lost 0.5 row and the "both" 0.4 row
  expect_equal(r$t2_lost_among_low, 1L)
  expect_false(r$t2)
  expect_identical(r$verdict, "NOT SUPPORTED")
  # all lost rows tied and no low-ratio row lost: SUPPORTED
  ok <- near_tie_tests(mk_rows(r_auto = c(0.95, 0.92, 0.9, 0.99, 0.99, 0.3)))
  expect_identical(ok$verdict, "SUPPORTED")
  # T1 fails: only one of three C3 rows is tied
  expect_identical(near_tie_tests(mk_rows(r_auto = c(0.95, 0.85, 0.85, 0.99, 0.99, 0.3)))$verdict,
                   "NOT SUPPORTED")
  # a missing ratio among the recovered rows
  expect_identical(near_tie_tests(mk_rows(r_auto = c(0.95, 0.92, 0.9, NA, 0.99, 0.3)))$verdict,
                   "INDETERMINATE")
  expect_equal(ok$t3_s1, 0.95)
  expect_equal(ok$t3_s2, 1)
  expect_error(near_tie_tests(data.frame(status = "lost")), "needs")
})

test_that("parity_summary: one parity empty when alternate events are in gaps", {
  r <- parity_summary(c(12L, 0L, 11L, 0L, 12L, 0L, 12L)) # the injected row 255 of plans/harmonic_tie
  expect_equal(r$events, 7L)
  expect_equal(r$with_data, 4L)
  expect_equal(r$odd_with_data, 4L)
  expect_equal(r$even_with_data, 0L)
  expect_true(r$one_parity_empty)
  expect_false(parity_summary(c(5L, 4L, 5L, 0L, 5L))$one_parity_empty) # a few even events have data
  expect_true(parity_summary(c(0L, 3L, 0L, 3L))$one_parity_empty) # the odd ones are empty instead
  expect_false(parity_summary(c(0L, 0L, 0L))$one_parity_empty) # no data at all is not "one parity"
  expect_error(parity_summary(5L), "at least two")
  expect_error(parity_summary(c(1L, NA)), "at least two")
})

test_that("refine_periods: the harmonic windows add periods the p-only window cannot", {
  auto <- c(7.9, 8.0, 8.1, 15.0, 16.0, 17.0, 31.5, 32.0, 40)
  only_p <- refine_periods(auto, 16, 0.05) # 15.2 to 16.8
  expect_equal(only_p, 16)
  both <- refine_periods(auto, c(16, 8, 32), 0.05)
  expect_equal(both, c(7.9, 8.0, 8.1, 16, 31.5, 32)) # 7.6-8.4; 15.2-16.8; 30.4-33.6
  expect_error(refine_periods(auto, numeric(), 0.05), "non-empty")
  expect_error(refine_periods(auto, NA_real_, 0.05), "non-empty")
})

test_that("two_pass_search finds a clean injected signal and searches more periods than pass 1", {
  skip_on_cran()
  lc <- synthetic_lc(period = 3.18, depth = 4e-3, seed = 3)
  cfg <- stage_cfg(CONFIG, CONFIG_STAGES$calibrate)
  cfg$bls_period_grid <- "ofir"
  v1 <- two_pass_search(lc$time, lc$flux, lc$err, cfg, harmonics = TRUE)
  v1a <- two_pass_search(lc$time, lc$flux, lc$err, cfg, harmonics = FALSE)
  one <- bls_search(lc$time, lc$flux, lc$err, cfg, top_n = 1L)
  expect_lt(abs(v1$period - 3.18) / 3.18, 0.01)
  expect_gte(v1$power, one$power[1])
  expect_gte(v1a$power, one$power[1])
  expect_gt(v1$n_periods, v1a$n_periods) # the harmonic windows add periods
  bls <- reticulate::import("astropy.timeseries", convert = TRUE)$BoxLeastSquares(lc$time, lc$flux, dy = lc$err)
  expect_gt(v1a$n_periods, length(search_periods(bls, lc$time, cfg)))
})

test_that("non_inferior_r1 is the plan's R1: 3 in all and 2 per depth", {
  auto <- c(39L, 84L, 92L)
  expect_true(non_inferior_r1(c(37L, 83L, 92L), auto)) # 212 in all, none more than 2 down
  expect_false(non_inferior_r1(c(37L, 82L, 92L), auto)) # 211 in all
  expect_false(non_inferior_r1(c(40L, 84L, 89L), auto)) # 213 in all, but 3 down at one depth
  expect_true(is.na(non_inferior_r1(c(1L, NA, 3L), auto)))
  expect_true(is.na(non_inferior_r1(1:2, auto)))
})
