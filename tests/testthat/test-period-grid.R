testthat::local_edition(3)

test_that("q1 is the fractional duration of a central transit at P = 1 d, by Kepler's law", {
  # independent route: a/R from Kepler's third law, then duration = P / (pi a/R)
  p_s <- 86400
  a_over_r <- (GM_SUN_M3_S2 * p_s^2 / (4 * pi^2))^(1 / 3) / R_SUN_M
  expect_equal(ofir_q1(1), 1 / (pi * a_over_r))
  expect_equal(ofir_q1(1), 0.0757, tolerance = 2e-3) # about 1.8 h of a 24 h period
  # duration goes as density^(-1/3): eight times the density, half the duration
  expect_equal(ofir_q1(8), ofir_q1(1) / 2)
})

test_that("hand case: q1 0.1, baseline 10 d, os 1, periods 0.125 to 27 d give 501 periods", {
  # f^(1/3) runs from 27^(-1/3) = 1/3 to 0.125^(-1/3) = 2: span 5/3.
  # A = 0.1 / (10 * 1) = 0.01; N = ceiling(3 * (5/3) / 0.01) + 1 = 501;
  # 500 equal steps of (5/3) / 500 = 1/300 in f^(1/3).
  expect_identical(ofir_grid_size(10, 0.125, 27, 1, 0.1), 501L)
  p <- ofir_period_grid(10, 0.125, 27, 1, 0.1)
  expect_length(p, 501L)
  expect_equal(p[1], 0.125)
  expect_equal(p[501], 27)
  cube <- rev(1 / p)^(1 / 3)
  expect_equal(diff(cube), rep(1 / 300, 500))
  # one value by hand: the 301st frequency has f^(1/3) = 1/3 + 300/300 = 4/3
  expect_equal(rev(1 / p)[301]^(1 / 3), 4 / 3)
  expect_equal(1 / rev(1 / p)[301], 27 / 64)
})

test_that("the grid is ascending, inside its bounds, and as long as the count formula says", {
  for (args in list(c(56, 0.5, 28, 3, 0.0757), c(27, 0.5, 28, 1, 0.0757),
                    c(5, 1, 3, 10, 0.2), c(57.4, 0.5, 20, 0.3, 0.05))) {
    p <- ofir_period_grid(args[1], args[2], args[3], args[4], args[5])
    expect_length(p, ofir_grid_size(args[1], args[2], args[3], args[4], args[5]))
    expect_false(is.unsorted(p, strictly = TRUE))
    expect_equal(p[1], args[2])
    expect_equal(p[length(p)], args[3])
  }
  # the count grows with the baseline and with the oversampling
  expect_gt(ofir_grid_size(56, 0.5, 28, 3, 0.0757), ofir_grid_size(28, 0.5, 28, 3, 0.0757))
  expect_gt(ofir_grid_size(56, 0.5, 28, 6, 0.0757), ofir_grid_size(56, 0.5, 28, 3, 0.0757))
})

test_that("no step is coarser than the shift rule df <= q1 f^(2/3) / (T os)", {
  t_base <- 56
  os <- 3
  q1 <- ofir_q1(1)
  f <- rev(1 / ofir_period_grid(t_base, 0.5, 28, os, q1))
  df <- diff(f)
  allowed <- q1 * f[-1]^(2 / 3) / (t_base * os) # at the step's upper end
  expect_true(all(df <= allowed * (1 + 1e-9)))
  # and it is not wastefully fine: the largest step reaches 90 % of the rule
  expect_gt(max(df / allowed), 0.9)
})

test_that("the Ofir grid is far smaller than astropy's for a 56-day baseline", {
  n_ofir <- ofir_grid_size(56, 0.5, 28, 3, ofir_q1(1))
  n_auto <- floor((2 - 1 / 28) * 56^2 / 0.03)
  expect_lt(n_ofir, 8000L)
  expect_gt(n_auto / n_ofir, 20)
})

test_that("bad inputs are refused with a message", {
  expect_error(ofir_period_grid(-1, 0.5, 28), "baseline")
  expect_error(ofir_period_grid(56, 28, 0.5), "below")
  expect_error(ofir_period_grid(56, 0.5, 28, oversample = 0), "oversample")
  expect_error(ofir_q1(NA_real_), "density_solar")
  expect_error(ofir_period_grid(56, 0.5, NA_real_), "max_period")
})

test_that("search_periods picks the grid by name and refuses anything else", {
  seen <- NULL
  fake <- list(autoperiod = function(durations, minimum_period, maximum_period,
                                     frequency_factor) {
    seen <<- list(durations, minimum_period, maximum_period, frequency_factor)
    c(1, 2, 3)
  })
  cfg <- CONFIG
  cfg$bls_period_grid <- "autoperiod"
  expect_identical(search_periods(fake, c(0, 56), cfg), c(1, 2, 3))
  expect_identical(seen, list(cfg$bls_durations, cfg$bls_min_period,
                              cfg$bls_max_period, cfg$bls_frequency_factor))
  cfg$bls_period_grid <- "ofir"
  expect_equal(search_periods(fake, c(0, 56), cfg),
               ofir_period_grid(56, cfg$bls_min_period, cfg$bls_max_period,
                                cfg$bls_grid_oversample, ofir_q1(cfg$bls_grid_density)))
  cfg$bls_period_grid <- "fourier"
  expect_error(search_periods(fake, c(0, 56), cfg), "autoperiod")
  cfg$bls_period_grid <- NULL
  expect_error(search_periods(fake, c(0, 56), cfg), "autoperiod")
})

test_that("twopass_union adds the autoperiod periods within 5 % of p, p/2 and 2p, and no others", {
  p1 <- c(2, 4, 8, 16, 32)
  pw <- c(1, 2, 9, 3, 1) # the best pass-1 peak is p = 8
  auto <- c(3.9, 4.0, 4.1, 4.5, 7.7, 8.0, 8.3, 8.5, 12, 15.3, 16.7, 17, 24)
  u <- twopass_union(p1, pw, auto)
  # windows: p 7.6-8.4, p/2 3.8-4.2, 2p 15.2-16.8
  expect_equal(u, sort(unique(c(p1, 3.9, 4.0, 4.1, 7.7, 8.0, 8.3, 15.3, 16.7))))
  expect_false(any(c(4.5, 8.5, 12, 17, 24) %in% u))
  # p only: the post hoc control variant keeps just the window around p
  expect_equal(twopass_union(p1, pw, auto, harmonics = FALSE),
               sort(unique(c(p1, 7.7, 8.0, 8.3))))
  # a non-finite power is not a peak
  expect_equal(twopass_union(p1, c(1, 2, NA, 3, Inf), auto, harmonics = FALSE),
               sort(unique(c(p1, 15.3, 16.7)))) # best finite power is 3, at p = 16
  expect_error(twopass_union(p1, pw[-1], auto), "same length")
  expect_error(twopass_union(p1, rep(NA_real_, 5), auto), "finite power")
  expect_identical(TWOPASS_WINDOW, 0.05)
})

test_that("search_periods 'twopass' runs pass 1 on the Ofir grid and returns the union", {
  cfg <- CONFIG
  cfg$bls_period_grid <- "twopass"
  ofir <- ofir_period_grid(56, cfg$bls_min_period, cfg$bls_max_period,
                           cfg$bls_grid_oversample, ofir_q1(cfg$bls_grid_density))
  target <- ofir[which.min(abs(ofir - 7))] # make this Ofir period the best peak
  seen <- NULL
  fake <- list(
    power = function(periods, durations, objective, method) {
      seen <<- list(periods = periods, objective = objective, method = method)
      list(power = as.numeric(periods == target))
    },
    autoperiod = function(durations, minimum_period, maximum_period, frequency_factor) {
      c(0.6, target * 0.97, target * 1.02, target * 1.2, target * 2.01, target * 0.49)
    }
  )
  got <- search_periods(fake, c(0, 56), cfg)
  expect_equal(seen$periods, ofir)
  expect_identical(c(seen$objective, seen$method), c(cfg$bls_objective, "fast"))
  expect_equal(got, sort(unique(c(ofir, target * 0.97, target * 1.02, target * 2.01, target * 0.49))))
  expect_false(is.unsorted(got, strictly = TRUE))
  expect_false((target * 1.2) %in% got)
  expect_gt(length(got), length(ofir))
})

test_that("the two-pass grid keeps what a hand-made P / 2P tie needs: both fine grids", {
  skip_if_not(reticulate::py_module_available("astropy"), "astropy is not available here")
  lc <- synthetic_lc(period = 3.18, depth = 4e-3, seed = 3)
  cfg <- stage_cfg(CONFIG, CONFIG_STAGES$calibrate)
  ap <- reticulate::import("astropy.timeseries", convert = TRUE)
  bls <- ap$BoxLeastSquares(lc$time, lc$flux, dy = lc$err)
  cfg$bls_period_grid <- "ofir"
  n_ofir <- length(search_periods(bls, lc$time, cfg))
  cfg$bls_period_grid <- "twopass"
  tp <- search_periods(bls, lc$time, cfg)
  expect_gt(length(tp), n_ofir)
  expect_lt(length(tp), 0.2 * length(bls$autoperiod(cfg$bls_durations, minimum_period = cfg$bls_min_period,
                                                    maximum_period = cfg$bls_max_period,
                                                    frequency_factor = cfg$bls_frequency_factor)))
  res <- bls_search(lc$time, lc$flux, lc$err, cfg, top_n = 3)
  expect_true(recovered(res$period[1], 3.18, tol = 0.01))
  # the same answer as the post hoc two_pass_search of amendment 1b (V1) it was specified from
  cfg$bls_period_grid <- "ofir"
  v1 <- two_pass_search(lc$time, lc$flux, lc$err, cfg, harmonics = TRUE)
  expect_equal(res$period[1], v1$period)
  expect_equal(res$snr[1], v1$snr)
})

test_that("the config default keeps today's behaviour and the settings reach the search stages", {
  # adopted 2026-11-03: the fresh-set confirmation passed the plan's rule (amendment 2)
  expect_identical(CONFIG$bls_period_grid, "twopass")
  keys <- c("bls_period_grid", "bls_grid_oversample", "bls_grid_density")
  expect_true(all(keys %in% CONFIG_STAGES$search))
  expect_true(all(keys %in% CONFIG_STAGES$calibrate))
  expect_length(intersect(keys, CONFIG_STAGES$fetch), 0)
  expect_length(intersect(keys, CONFIG_STAGES$sample), 0)
})

test_that("the default grid is exactly astropy's autoperiod call it replaced", {
  skip_if_not(reticulate::py_module_available("astropy"), "astropy is not available here")
  lc <- synthetic_lc()
  ap <- reticulate::import("astropy.timeseries", convert = TRUE)
  bls <- ap$BoxLeastSquares(lc$time, lc$flux, dy = lc$err)
  old <- bls$autoperiod(CONFIG$bls_durations, minimum_period = CONFIG$bls_min_period,
                        maximum_period = CONFIG$bls_max_period,
                        frequency_factor = CONFIG$bls_frequency_factor)
  cfg <- CONFIG
  cfg$bls_period_grid <- "autoperiod"
  expect_identical(search_periods(bls, lc$time, cfg), old)
})

test_that("BLS with the Ofir grid still recovers an injected 3.18-day transit", {
  skip_if_not(reticulate::py_module_available("astropy"), "astropy is not available here")
  lc <- synthetic_lc(depth = 2e-3)
  cfg <- CONFIG
  cfg$bls_period_grid <- "ofir"
  res <- bls_search(lc$time, lc$flux, lc$err, cfg, top_n = 3)
  expect_true(recovered(res$period[1], 3.18, tol = 0.01))
  expect_gt(res$snr[1], 10)
})

test_that("the decision rule ADOPTs only when every rule passes, and can fail each one", {
  auto <- c(39L, 84L, 92L)
  ok <- function(...) {
    a <- list(rec_auto = auto, rec_ofir = c(39L, 83L, 91L), rec_coarse = c(10L, 40L, 60L),
              auto_rank = 2L, ofir_rank = 2L, time_ratio = 20, harness_ok = TRUE)
    a[names(list(...))] <- list(...)
    do.call(period_grid_decision, a)
  }
  expect_identical(ok()$outcome, "ADOPT")
  expect_identical(ok()$rules$state, rep("PASS", 5))
  # R1: 4 fewer in total, or 3 fewer at one depth
  expect_identical(ok(rec_ofir = c(38L, 82L, 91L))$outcome, "DO NOT ADOPT")
  expect_identical(ok(rec_ofir = c(39L, 81L, 92L))$rules$state[2], "FAIL")
  expect_identical(ok(rec_ofir = c(39L, 83L, 92L))$outcome, "ADOPT") # 1 fewer: fine
  # R2: control lost, or ranked lower
  expect_identical(ok(ofir_rank = NA_integer_)$rules$state[3], "FAIL")
  expect_identical(ok(ofir_rank = 3L)$outcome, "DO NOT ADOPT")
  expect_identical(ok(ofir_rank = 1L)$outcome, "ADOPT")
  # R3: too little speed gain (4.9 fails, 5 passes)
  expect_identical(ok(time_ratio = 4.9)$rules$state[4], "FAIL")
  expect_identical(ok(time_ratio = 5)$outcome, "ADOPT")
  # R0 and R4 make the whole thing INDETERMINATE, not a pass and not a fail
  expect_identical(ok(harness_ok = FALSE)$outcome, "INDETERMINATE")
  expect_identical(ok(rec_coarse = c(39L, 84L, 92L))$outcome, "INDETERMINATE")
  # a missing input is INDETERMINATE for its own rule
  expect_identical(ok(time_ratio = NA_real_)$outcome, "INDETERMINATE")
  expect_identical(ok(rec_ofir = c(39L, NA, 92L))$rules$state[2], "INDETERMINATE")
  expect_identical(ok(auto_rank = NA_integer_)$rules$state[3], "INDETERMINATE")
})

test_that("the recovery check can fail: a far too coarse Ofir grid loses the signal", {
  skip_if_not(reticulate::py_module_available("astropy"), "astropy is not available here")
  lc <- synthetic_lc(depth = 2e-3)
  cfg <- CONFIG
  cfg$bls_period_grid <- "ofir"
  cfg$bls_grid_oversample <- 0.005 # about 12 periods in 0.5 to 28 d
  res <- bls_search(lc$time, lc$flux, lc$err, cfg, top_n = 1)
  expect_false(recovered(res$period[1], 3.18, tol = 0.01))
})
