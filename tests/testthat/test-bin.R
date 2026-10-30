testthat::local_edition(3)

test_that("binning averages points inside each 10-minute bin", {
  # 200 s cadence: 3 points per 10 min (600 s) bin exactly
  time <- (0:8) * (200 / 86400)
  flux <- c(1, 2, 3, 10, 11, 12, 100, 101, 102)
  err <- rep(3, 9)
  b <- bin_lightcurve(time, flux, err, width = 10 / 1440)
  expect_equal(nrow(b), 3)
  expect_equal(b$flux, c(2, 11, 101))
  expect_equal(b$n, c(3L, 3L, 3L))
  expect_equal(b$err, rep(sqrt(3 * 9) / 3, 3))
  expect_equal(b$time[1], mean(time[1:3]))
  expect_snapshot(print(b)) # whole binned table, formatting and values
})

test_that("binning handles gaps and empty input", {
  time <- c(0, 0.001, 5, 5.001)
  b <- bin_lightcurve(time, c(1, 3, 5, 7), rep(1, 4), width = 10 / 1440)
  expect_equal(b$flux, c(2, 6))
  expect_equal(nrow(bin_lightcurve(numeric(), numeric(), numeric(), width = 10 / 1440)), 0)
})

test_that("normalise_lc rejects non-positive medians", {
  # gap_days = Inf: one segment, the old global normalisation
  expect_error(normalise_lc(1:3, c(-1, -2, -3), c(1, 1, 1),
                            gap_days = Inf, min_points = 1L))
  expect_snapshot(error = TRUE, normalise_lc(1:3, c(-1, -2, -3), c(1, 1, 1),
                                             gap_days = Inf, min_points = 1L))
  nl <- normalise_lc(1:3, c(2, 4, 6), c(0.2, 0.2, 0.2),
                     gap_days = Inf, min_points = 1L)
  expect_equal(nl$flux, c(0.5, 1, 1.5))
  expect_equal(nl$err, rep(0.05, 3))
})

test_that("inject_box lowers flux only in transit", {
  time <- seq(0, 10, by = 0.01)
  f <- inject_box(time, rep(1, length(time)), period = 3, t0 = 1,
                  duration = 0.2, depth = 0.1)
  expect_true(all(f[abs(time - 1) < 0.09] == 0.9))
  expect_true(all(f[abs(time - 2) < 0.5] == 1))
})
