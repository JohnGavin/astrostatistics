testthat::local_edition(3)

# Fold-at-a-period measures (plans/0011 amendment of 2026-11-03). The synthetic
# light curve has a 3.18 d box of known depth; the period asked for is passed in,
# as the script passes the claimed one.
fold_fixture <- function(depth, seed = 1) {
  lc <- synthetic_lc(depth = depth, seed = seed)
  b <- data.frame(time = lc$time, flux = lc$flux, err = lc$err)
  spec <- bls_spectrum(b$time, b$flux, b$err, CONFIG)
  peaks <- spectrum_peaks(spec, 3L, CONFIG$peak_mask_frac)
  list(b = b, spec = spec, peaks = peaks)
}

test_that("an injected dip is measured at its period: depth, SNR, events and rank", {
  fx <- fold_fixture(2e-3)
  row <- fold_row("inj", fx$b, fx$spec, fx$peaks, 3.18, 3.18, CONFIG$inj_tolerance)
  expect_equal(row$depth_ppm, 2000, tolerance = 0.25)
  expect_gt(row$snr_bls, 10)
  expect_gt(row$fold_snr, 10)
  expect_equal(row$fold_depth_ppm, row$depth_ppm, tolerance = 0.25)
  expect_true(row$in_top3)
  expect_gte(row$power_ratio_third, 1)
  expect_gt(row$power_percentile, 0.99)
  expect_gte(row$n_events_with_data, 17L)
  expect_lte(row$n_events_with_data, row$n_events_predicted)
  expect_lt(abs(row$period_used - 3.18) / 3.18, CONFIG$inj_tolerance)
  expect_identical(fold_outcome(row, ref_depth_ppm = 2000), "none")
})

test_that("the fold is able to fail: noise, or the wrong period, shows no such dip", {
  noise <- fold_fixture(0)
  row0 <- fold_row("noise", noise$b, noise$spec, noise$peaks, 3.18, 3.18, CONFIG$inj_tolerance)
  expect_false(row0$in_top3)
  expect_lt(row0$snr_bls, 6)
  expect_lt(row0$power_ratio_third, 1)
  fx <- fold_fixture(2e-3)
  wrong <- fold_row("wrong", fx$b, fx$spec, fx$peaks, 2.3, 3.18, CONFIG$inj_tolerance)
  expect_lt(wrong$snr_bls, 0.5 * fold_row("inj", fx$b, fx$spec, fx$peaks, 3.18, 3.18,
                                           CONFIG$inj_tolerance)$snr_bls)
})

test_that("spectrum_at takes the strongest trial period near the period, and fails loudly", {
  spec <- tibble::tibble(period = c(2.9, 3.17, 3.18, 3.19, 6), power = c(1, 2, 5, 3, 9),
                         t0 = 0, duration = 0.1, depth = 1e-3, depth_err = 1e-4, snr = 10)
  expect_equal(spectrum_at(spec, 3.18, 0.01)$power, 5)
  expect_equal(spectrum_at(spec, 3.18, 0.1)$power, 5) # 6 d is outside 10%
  expect_error(spectrum_at(spec, 4.5, 0.01), "no trial period")
  expect_error(spectrum_at(spec, NA_real_, 0.01), "positive number")
  expect_error(spectrum_at(spec, -1, 0.01), "positive number")
  spec$power[3] <- NA_real_
  expect_equal(spectrum_at(spec, 3.18, 0.01)$power, 3) # an NA power is not a power
})

test_that("fold_outcome gives each row of the plan's table, by the fixed rules", {
  mk <- function(depth, snr, ratio, pct) {
    data.frame(depth_ppm = depth, snr_bls = snr, power_ratio_third = ratio, power_percentile = pct)
  }
  ref <- 400
  expect_identical(fold_outcome(mk(300, 3.5, 0.8, 0.95), ref), "H1")
  expect_identical(fold_outcome(mk(150, 3.5, 0.8, 0.95), ref), "H2") # depth under half
  expect_identical(fold_outcome(mk(300, 1.5, 0.8, 0.95), ref), "H2") # SNR under 2
  expect_identical(fold_outcome(mk(300, 3.5, 0.8, 0.5), ref), "H2") # inside the noise of the grid
  expect_identical(fold_outcome(mk(300, 6, 0.8, 0.99), ref), "H3")
  expect_identical(fold_outcome(mk(900, 6, 0.8, 0.99), ref), "H4")
  expect_identical(fold_outcome(mk(300, 6, 1.2, 0.99), ref), "none") # already in the top three
  expect_error(fold_outcome(mk(NA_real_, 3, 0.8, 0.95), ref), "finite")
  expect_error(fold_outcome(mk(300, 3, 0.8, 0.95), 0), "positive reference")
  expect_error(fold_outcome(rbind(mk(300, 3, 0.8, 0.95), mk(300, 3, 0.8, 0.95)), ref), "one row")
})

test_that("the figure is written as a PNG", {
  skip_if_not_installed("ragg")
  fx <- fold_fixture(2e-3)
  row <- fold_row("inj", fx$b, fx$spec, fx$peaks, 3.18, 3.18, CONFIG$inj_tolerance)
  f <- withr::local_tempfile(fileext = ".png")
  plot_fold_sector(list(list(row = row, b = fx$b, spec = fx$spec, peaks = fx$peaks)), f)
  expect_true(file.exists(f))
  expect_gt(file.size(f), 5000)
  expect_identical(readBin(f, "raw", 4L), as.raw(c(0x89, 0x50, 0x4e, 0x47)))
})
