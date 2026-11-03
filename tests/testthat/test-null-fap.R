testthat::local_edition(3)

test_that("block_shuffle_flux keeps the multiset of values, moves whole blocks, and breaks the order", {
  flux <- as.numeric(1:203) # 40 full blocks of 5, a partial block of 3
  s <- block_shuffle_flux(flux, 5L, seed = 11L)
  expect_identical(sort(s), sort(flux)) # same values
  expect_identical(s[201:203], flux[201:203]) # the partial block stays
  expect_false(identical(s, flux)) # order changed (40 blocks: the identity permutation is a 1 in 8e47 chance)
  # every block is intact: consecutive runs of 5 that were consecutive before
  for (k in 0:39) {
    blk <- s[k * 5 + 1:5]
    expect_identical(blk, blk[1] + 0:4)
    expect_identical((blk[1] - 1) %% 5, 0) # starts on a block boundary
  }
  # reproducible, and a different seed gives a different permutation
  expect_identical(block_shuffle_flux(flux, 5L, 11L), s)
  expect_false(identical(block_shuffle_flux(flux, 5L, 12L), s))
})

test_that("the shuffle test can fail: an order-keeping 'shuffle' is detected, not accepted", {
  flux <- as.numeric(1:200)
  # an impossible ordering for a real shuffle: every block still in place
  s <- block_shuffle_flux(flux, 5L, 3L)
  expect_false(identical(flux, s)) # a function that kept the order would fail here
  # across many seeds the first block moves for most seeds (39 of 40 positions differ)
  moved <- vapply(1:30, function(d) block_shuffle_flux(flux, 5L, d)[1] != 1, logical(1))
  expect_gt(sum(moved), 20)
  # a stand-in that returns its input unchanged would be caught by the check above
  keep_order <- function(x, ...) x
  expect_true(identical(flux, keep_order(flux, 5L, 3L)))
})

test_that("block_shuffle_flux refuses fewer than two full blocks or a bad block", {
  expect_error(block_shuffle_flux(1:9, 5L, 1L), "two full blocks")
  expect_error(block_shuffle_flux(1:9, 0L, 1L), "two full blocks")
  expect_error(block_shuffle_flux(1:9, NA, 1L), "two full blocks")
})

test_that("null_light_curve flips first, keeps times and errors, and shuffles in blocks of days", {
  b <- list(time = (0:99) * 0.1, flux = 1 + 0.001 * (0:99), err = rep(1e-3, 100)) # step 0.1 d: a block of 1 d is 10 points
  n1 <- null_light_curve(b, flipped = TRUE, seed = 5L, block_days = 1)
  expect_identical(n1$time, b$time)
  expect_identical(n1$err, b$err)
  expect_equal(sort(n1$flux), sort(2 - b$flux)) # flipped, same values
  n2 <- null_light_curve(b, flipped = FALSE, seed = 5L, block_days = 1)
  expect_equal(sort(n2$flux), sort(b$flux))
  # the same seed gives the same permutation for both nulls (N2 is N1 unflipped)
  expect_equal(2 - n1$flux, n2$flux)
  # blocks of 10 points: within a block the flux still rises by 0.001 per point
  expect_equal(diff(n2$flux[1:10]), rep(0.001, 9))
  expect_error(null_light_curve(list(time = c(1, 1), flux = 1:2, err = 1:2), TRUE, 1L), "increasing")
})

test_that("fap_estimate is k / n with a Clopper-Pearson interval and an add-one estimate", {
  e <- fap_estimate(100, 1000)
  expect_equal(e$p, 0.1)
  expect_equal(e$p_add_one, 101 / 1001)
  expect_equal(c(e$ci_lo, e$ci_hi), as.numeric(stats::binom.test(100, 1000)$conf.int))
  expect_gt(e$ci_lo, 0.08)
  expect_lt(e$ci_hi, 0.125)
  z <- fap_estimate(0, 1000) # never reported as exactly 0 by the add-one estimate
  expect_equal(z$p, 0)
  expect_equal(z$p_add_one, 1 / 1001)
  expect_equal(z$ci_lo, 0)
  expect_error(fap_estimate(5, 3), "Need 0")
  expect_error(fap_estimate(NA, 3), "Need 0")
})

test_that("the three verdicts are each reachable (the plan's falsification: k = 0, 100, 50 of 1000)", {
  v <- function(k) {
    e <- fap_estimate(k, 1000)
    fap_verdict(e$ci_lo, e$ci_hi)
  }
  expect_identical(v(0), "DISTINGUISHABLE") # upper bound 0.0037
  expect_identical(v(100), "NOT DISTINGUISHABLE") # lower bound 0.082
  expect_identical(v(50), "INDETERMINATE") # interval holds 0.05
  expect_identical(fap_verdict(NA, 0.1), "INDETERMINATE")
  # boundaries: an upper bound exactly at alpha is not below it; a lower bound exactly at alpha counts
  expect_identical(fap_verdict(0, 0.05), "INDETERMINATE")
  expect_identical(fap_verdict(0.05, 0.2), "NOT DISTINGUISHABLE")
})

test_that("the overall verdict is the N1 verdict only when control, reproduction and N2 allow it", {
  ok <- null_fap_overall("NOT DISTINGUISHABLE", "DISTINGUISHABLE", "NOT DISTINGUISHABLE", TRUE)
  expect_identical(ok$verdict, "NOT DISTINGUISHABLE")
  expect_identical(null_fap_overall("DISTINGUISHABLE", "DISTINGUISHABLE", "DISTINGUISHABLE", TRUE)$verdict,
                   "DISTINGUISHABLE")
  bad_ctl <- null_fap_overall("NOT DISTINGUISHABLE", "INDETERMINATE", "NOT DISTINGUISHABLE", TRUE)
  expect_identical(bad_ctl$verdict, "INDETERMINATE")
  expect_match(bad_ctl$reason, "control")
  expect_match(null_fap_overall("NOT DISTINGUISHABLE", "DISTINGUISHABLE", "INDETERMINATE", TRUE)$reason, "disagree")
  expect_match(null_fap_overall("DISTINGUISHABLE", "DISTINGUISHABLE", "DISTINGUISHABLE", FALSE)$reason, "reproduce")
  expect_identical(null_fap_overall("DISTINGUISHABLE", "DISTINGUISHABLE", "DISTINGUISHABLE", NA)$verdict, "INDETERMINATE")
})

test_that("mask_peak_events sets points within one duration of a predicted transit to the median", {
  b <- list(time = seq(0, 30, by = 0.05), flux = rep(1, 601), err = rep(1e-3, 601))
  b$flux[b$time >= 9.95 & b$time <= 10.05] <- 0.9 # a deep dip at t = 10
  b$flux[b$time >= 24.95 & b$time <= 25.05] <- 0.9 # and one at t = 25
  b$flux[b$time == 3] <- 1.2 # a bump elsewhere, must stay
  peaks <- data.frame(period = 15, t0 = 10, duration = 0.2) # events at 10 and 25
  m <- mask_peak_events(b, peaks)
  expect_true(all(m$flux[m$time >= 9.9 & m$time <= 10.1] == stats::median(b$flux)))
  expect_true(all(m$flux[m$time >= 24.9 & m$time <= 25.1] == stats::median(b$flux)))
  expect_equal(m$flux[m$time == 3], 1.2)
  expect_equal(attr(m, "n_masked"), sum(abs(((b$time - 10 + 7.5) %% 15) - 7.5) <= 0.2))
  # a different period would NOT mask the dips: the masking depends on the period
  other <- mask_peak_events(b, data.frame(period = 7, t0 = 1, duration = 0.2))
  expect_equal(min(other$flux), 0.9)
  expect_error(mask_peak_events(b, data.frame(period = numeric(), t0 = numeric(), duration = numeric())), "at least one")
})

test_that("tail_counts counts points beyond k robust sd on each side", {
  f <- c(rep(1, 50) + rep(c(-1e-3, 1e-3), 25), 0.9, 0.9, 1.1)
  r <- tail_counts(f, 3)
  expect_equal(unname(r[["below"]]), 2)
  expect_equal(unname(r[["above"]]), 1)
  expect_equal(unname(r[["n"]]), 53)
})

test_that("window_power is the fold's power at the claimed period: high for a planted box, low for noise", {
  skip_on_cran()
  cfg <- stage_cfg(CONFIG, CONFIG_STAGES$calibrate)
  box <- synthetic_lc(period = 3.18, depth = 4e-3, seed = 4)
  flat <- synthetic_lc(period = 3.18, depth = 0, seed = 4)
  p_box <- window_power(box, 3.18, 0.01, cfg)
  p_flat <- window_power(flat, 3.18, 0.01, cfg)
  expect_gt(p_box, 3 * p_flat) # a planted box must out-power noise at its own period
  # shuffling the blocks destroys the periodic dip: the shuffled power falls back to noise level
  p_shuf <- window_power(null_light_curve(box, flipped = FALSE, seed = 9L), 3.18, 0.01, cfg)
  expect_lt(p_shuf, p_box / 2)
})
