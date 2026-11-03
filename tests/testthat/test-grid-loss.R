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
