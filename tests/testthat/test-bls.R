testthat::local_edition(3)

test_that("BLS recovers an injected 3.18-day transit (positive control)", {
  lc <- synthetic_lc(depth = 2e-3)
  res <- bls_search(lc$time, lc$flux, lc$err, CONFIG, top_n = 3)
  expect_equal(nrow(res), 3)
  expect_true(recovered(res$period[1], 3.18, tol = 0.01))
  expect_gt(res$snr[1], 10)
  expect_snapshot(names(res)) # schema drift
})

test_that("BLS on pure noise does not find 3.18 days (negative control)", {
  lc <- synthetic_lc(depth = 0)
  res <- bls_search(lc$time, lc$flux, lc$err, CONFIG, top_n = 1)
  expect_false(recovered(res$period[1], 3.18, tol = 0.01))
})

test_that("recovered() applies the tolerance both ways", {
  expect_true(recovered(3.18 * 1.005, 3.18, 0.01))
  expect_false(recovered(3.18 * 1.02, 3.18, 0.01))
  expect_false(recovered(NA_real_, 3.18, 0.01))
  expect_snapshot(args(recovered)) # API signature
})

test_that("pick_peaks masks harmonics so peaks are distinct signals", {
  periods <- seq(0.5, 20, length.out = 4000)
  power <- rep(0, 4000)
  at <- function(p) which.min(abs(periods - p))
  power[at(3.0)] <- 10
  power[at(6.0)] <- 9 # harmonic of the first, must be masked
  power[at(7.3)] <- 5
  j <- pick_peaks(periods, power, top_n = 2, mask_frac = 0.02)
  expect_equal(periods[j[1]], periods[at(3.0)])
  expect_equal(periods[j[2]], periods[at(7.3)])
})

test_that("transit_events counts transits and points in each", {
  lc <- synthetic_lc(depth = 5e-3)
  ev <- transit_events(lc$time, lc$flux, period = 3.18, t0 = 3989.0,
                       duration = 0.08)
  span <- diff(range(lc$time))
  expect_true(nrow(ev) %in% c(floor(span / 3.18), floor(span / 3.18) + 1))
  expect_true(all(ev$n_in > 0))
  expect_true(all(ev$depth > 0))
  expect_gt(stats::median(ev$snr), 3)
  expect_snapshot(names(ev)) # schema drift
})

# plan 0034, finding 7: the tests above look at the period and the SNR only. depth, duration and t0 are
# returned (R/bls.R) and were never asserted.
test_that("the top BLS signal of an injected transit has the injected depth, duration and epoch, not only the period", {
  lc <- synthetic_lc(depth = 2e-3)
  res <- bls_search(lc$time, lc$flux, lc$err, CONFIG, top_n = 3)
  expect_injected_signal(res[1, ])
})
