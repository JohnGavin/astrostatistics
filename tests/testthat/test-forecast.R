testthat::local_edition(3)

# plans/0026-s110-forecast.md: the alias mixture, its scoring by CDF at the observed time, the freeze, the database.
cfg_f <- stage_cfg(CONFIG, CONFIG_STAGES$forecast)

# A fit shaped like timing_fit_ephemeris()'s result, with a hypotheses table. Offsets of two fitted sectors (10 and 20).
fake_eph <- function(hyp, chi2_red = 1, t0_err = 1e-3, period_err = 1e-5, cov = 0) {
  list(ok = TRUE, reason = NA_character_, t0 = hyp$t0[1], period = hyp$period[1], t0_err = t0_err, period_err = period_err,
       cov = cov, chi2 = min(hyp$chi2), chi2_red = chi2_red, dof = 4L, hypotheses = hyp)
}
hyp_tbl <- function(t0 = 1000, period = 3, chi2 = 5, off_20 = 100, var_t0 = 1e-6, var_p = 1e-10, cov = 0) {
  tibble::tibble(hyp = seq_along(t0), t0 = t0, period = period, var_t0 = var_t0, var_p = var_p, cov = cov, chi2 = chi2,
                 off_10 = 0, off_20 = off_20)
}

test_that("a mixture's CDF and quantile: one normal gives the normal's, two apart give a median between", {
  expect_equal(forecast_mixture_quantile(c(0.025, 0.5, 0.975), 10, 2, 1, 1e-10), 10 + 2 * stats::qnorm(c(0.025, 0.5, 0.975)),
               tolerance = 1e-7)
  expect_equal(forecast_mixture_cdf(10, c(10, 20), c(1, 1), c(0.5, 0.5)), 0.25)
  med <- forecast_mixture_quantile(0.5, c(10, 20), c(1, 1), c(0.5, 0.5), 1e-10)
  expect_gt(med, 10)
  expect_lt(med, 20)
  expect_equal(forecast_mixture_cdf(med, c(10, 20), c(1, 1), c(0.5, 0.5)), 0.5, tolerance = 1e-8)
  q <- forecast_mixture_quantile(c(0.1, 0.5, 0.9), c(10, 20), c(1, 3), c(0.3, 0.7), 1e-10)
  expect_true(all(diff(q) > 0))
})

test_that("the scale is max(1, reduced chi-squared); weights follow exp(-dchi2 / (2 s^2)); light aliases are cut", {
  h <- hyp_tbl(t0 = c(1000, 1000.5, 1001), period = c(3, 2.99, 2.98), chi2 = c(10, 10 + 2 * 4, 10 + 2 * 4 * 1000),
               off_20 = c(100, 101, 102), var_t0 = 1e-6, var_p = 1e-10, cov = 0)
  al <- forecast_aliases(fake_eph(h, chi2_red = 4), cfg_f)
  expect_true(al$ok)
  expect_equal(al$s, 2)                                   # sqrt(4)
  expect_equal(nrow(al$hyp), 2L)                          # the third has weight exp(-1000) < the cut
  expect_equal(sum(al$hyp$w), 1)
  expect_equal(al$hyp$w[2] / al$hyp$w[1], exp(-8 / (2 * 4)))
  # a fit with a reduced chi-squared under 1 is not tightened: s = 1
  expect_equal(forecast_aliases(fake_eph(h, chi2_red = 0.3), cfg_f)$s, 1)
})

test_that("every component forecasts the same physical transit: cycles shift with the last sector's offset", {
  # hypothesis 2 counts one more cycle up to sector 20; it matches hypothesis 1 there (t = 1300 at offset 100 / 101)
  h <- hyp_tbl(t0 = c(1000, 1300 - 101 * 2.97), period = c(3, 2.97), chi2 = c(5, 6), off_20 = c(100, 101))
  al <- forecast_aliases(fake_eph(h), cfg_f)
  comp <- forecast_components(al, 130, cfg_f)
  m2 <- comp$mean[comp$hyp == 2]
  expect_equal(comp$mean[comp$hyp == 1], 1000 + 130 * 3)
  expect_equal(m2, 1300 - 101 * 2.97 + 131 * 2.97)         # n + 1, not 130
  expect_gt(abs(m2 - (1300 - 101 * 2.97 + 130 * 2.97)), 2.9) # the raw index would be a cycle away
  expect_equal(comp$alias, 1:2)
  expect_true(all(diff(comp$weight) <= 0))
})

test_that("far from the fitted sectors every component still targets the SAME physical transit (GitHub #30 finding 3, #31 finding 1)", {
  # Two hypotheses agree on the last fitted sector (t = 1318: cycle 100 of the best, 101 of the other) but their periods differ
  # by 0.03 d, so after 800 cycles the old index (n + 1) lands 21 d, about 6.6 periods, from the best one's transit.
  h <- hyp_tbl(t0 = c(1000, 1318 - 101 * 3.15), period = c(3.18, 3.15), chi2 = c(5, 6), off_20 = c(100, 101))
  al <- forecast_aliases(fake_eph(h), cfg_f)
  n <- 800
  comp <- forecast_components(al, n, cfg_f)
  best <- comp[comp$hyp == 1, ]
  other <- comp[comp$hyp == 2, ]
  expect_equal(best$mean, 1000 + n * 3.18)
  expect_equal(best$n_hyp_cycle, n)
  expect_lte(abs(other$mean - best$mean), 3.15 / 2)         # within half a period of the best one's transit
  expect_equal(other$n_hyp_cycle, round((best$mean - h$t0[2]) / 3.15))   # the cycle is recorded
  # the spread of all components is under one period for every target cycle, near and far
  for (k in c(0, 5, 100, 400, 800, 1200)) {
    cm <- forecast_components(al, k, cfg_f)
    expect_lte(max(abs(cm$mean - cm$mean[cm$hyp == 1])), max(h$period) / 2 + 1e-9)
  }
  # the variance is that of the cycle the hypothesis really uses
  expect_equal(other$sd^2, al$s^2 * (h$var_t0[2] + other$n_hyp_cycle^2 * h$var_p[2] + 2 * other$n_hyp_cycle * h$cov[2]))
})

test_that("component variance is s^2 (var_t0 + n^2 var_p + 2 n cov); the naive forecast keeps the quoted errors", {
  h <- hyp_tbl(var_t0 = 4e-6, var_p = 9e-10, cov = -1e-8)
  al <- forecast_aliases(fake_eph(h, chi2_red = 9), cfg_f)
  n <- 50
  comp <- forecast_components(al, n, cfg_f)
  expect_equal(comp$sd^2, 9 * (4e-6 + n^2 * 9e-10 + 2 * n * -1e-8))
  e <- fake_eph(h, t0_err = 0.01, period_err = 0.001, cov = -2e-6)
  nv <- forecast_naive_components(e, n)
  expect_equal(nv$sd^2, 0.01^2 + n^2 * 0.001^2 + 2 * n * -2e-6)
  expect_equal(nv$weight, 1)
  expect_equal(nv$mean, 1000 + 3 * n)
})

test_that("an unusable fit gives no forecast and says why: INDETERMINATE downstream, never a made-up mixture", {
  bad <- forecast_aliases(list(ok = FALSE, reason = "fewer entry times than needed in sector 6"), cfg_f)
  expect_false(bad$ok)
  expect_match(bad$reason, "ephemeris not fitted")
  none <- forecast_aliases(fake_eph(hyp_tbl(), chi2_red = NA_real_), cfg_f)
  expect_false(none$ok)
  expect_match(none$reason, "degrees of freedom")
  fc <- forecast_cycles(NULL, bad, 1:3, cfg_f)
  expect_false(fc$ok)
  expect_equal(nrow(fc$forecasts), 0L)
})

test_that("the CDF at the observed time is 0.5 at a symmetric mixture's centre, widens with the observation's error, and is uniform for draws", {
  comp <- tibble::tibble(weight = c(0.5, 0.5), mean = c(-1, 1), sd = c(0.3, 0.3))
  expect_equal(forecast_cdf_at_obs(0, 0.1, comp), 0.5)
  expect_lt(forecast_cdf_at_obs(5, 0.1, comp), 1 + 1e-12)
  expect_equal(forecast_cdf_at_obs(5, 0.1, comp), 1)
  wide <- forecast_cdf_at_obs(1.4, 5, comp)
  narrow <- forecast_cdf_at_obs(1.4, 0.001, comp)
  expect_lt(abs(wide - 0.5), abs(narrow - 0.5))            # a large observation error pulls the CDF at the observed time to the middle
  set.seed(1)
  n <- 4000
  k <- sample(1:2, n, TRUE, prob = comp$weight)
  y <- stats::rnorm(n, comp$mean[k], sqrt(comp$sd[k]^2 + 0.05^2))
  p <- vapply(y, forecast_cdf_at_obs, numeric(1), sigma_obs = 0.05, comp = comp)
  expect_gt(stats::ks.test(p, "punif")$p.value, 0.001)
  # the log score is the log of the widened mixture density
  expect_equal(forecast_logscore(0.2, 0.05, comp),
               log(sum(comp$weight * stats::dnorm(0.2, comp$mean, sqrt(comp$sd^2 + 0.05^2)))))
})

test_that("the outcome: PASS inside [lo, hi], FAIL outside, INDETERMINATE with a reason when there is no CDF at the observed time", {
  oc <- function(cdf_at_obs, ...) forecast_outcome(cdf_at_obs, cfg_f, width_d = 0.1, period_d = 3, ...)
  expect_equal(oc(0.5)$outcome, "PASS")
  expect_equal(oc(cfg_f$forecast_cdf_at_obs_lo)$outcome, "PASS")
  expect_equal(oc(cfg_f$forecast_cdf_at_obs_lo - 1e-6)$outcome, "FAIL")
  expect_equal(oc(cfg_f$forecast_cdf_at_obs_hi + 1e-6)$outcome, "FAIL")
  na <- oc(NA_real_, why_missing = "the mixture has no components")
  expect_equal(na$outcome, "INDETERMINATE")
  expect_equal(na$reason, "the mixture has no components")
})

test_that("a forecast whose central 95% interval is wider than half the period is INDETERMINATE (too wide), however good its CDF at the observed time", {
  period <- 3
  limit <- cfg_f$forecast_wide_period_share * period
  expect_equal(cfg_f$forecast_wide_period_share, 0.5)
  sharp <- forecast_outcome(0.5, cfg_f, width_d = limit - 0.01, period_d = period)
  expect_equal(sharp$outcome, "PASS")
  wide <- forecast_outcome(0.5, cfg_f, width_d = limit + 0.01, period_d = period)
  expect_equal(wide$outcome, "INDETERMINATE")
  expect_match(wide$reason, "too wide")
  expect_equal(forecast_outcome(0.9999, cfg_f, width_d = limit + 0.01, period_d = period)$outcome, "INDETERMINATE")
  # a width or period that is not known cannot be passed
  expect_equal(forecast_outcome(0.5, cfg_f, width_d = NA_real_, period_d = period)$outcome, "INDETERMINATE")
  expect_equal(forecast_outcome(0.5, cfg_f, width_d = 0.1)$outcome, "INDETERMINATE")
})

test_that("a sharp synthetic forecast scores PASS in range and FAIL outside; a wide one INDETERMINATE (too wide); post_hoc is recorded", {
  ep <- tibble::tibble(example = "x", kind = "epoch", sector = 1L, t_obs = 10, sigma_obs = 0.01)
  mk <- function(sd) {
    lo <- 10 - stats::qnorm(0.975) * sd
    hi <- 10 + stats::qnorm(0.975) * sd
    tibble::tibble(source = "ours", cycle = 1L, median = 10, lo68 = 10 - sd, hi68 = 10 + sd, lo95 = lo, hi95 = hi)
  }
  comp <- function(mu, sd) tibble::tibble(weight = 1, mean = mu, sd = sd)
  pass <- forecast_score_row(mk(0.05), comp(10, 0.05), ep, cfg_f, period_d = 3)
  expect_equal(pass$outcome, "PASS")
  expect_false(pass$post_hoc)
  fail <- forecast_score_row(mk(0.05), comp(10.5, 0.05), ep, cfg_f, period_d = 3)   # observed 10 is 10 sd below the mean
  expect_equal(fail$outcome, "FAIL")
  wide <- forecast_score_row(mk(1), comp(10, 1), ep, cfg_f, period_d = 3, post_hoc = TRUE)   # 95% width 3.92 d > 1.5 d
  expect_equal(wide$outcome, "INDETERMINATE")
  expect_match(wide$reason, "too wide")
  expect_true(is.finite(wide$log_score))                      # still scored by the log score
  expect_true(wide$post_hoc)
  # a row with no outcome (a transit) is not post hoc, whatever the flag
  tr <- ep
  tr$kind <- "transit"
  expect_false(forecast_score_row(mk(0.05), comp(10, 0.05), tr, cfg_f, period_d = 3, post_hoc = TRUE)$post_hoc)
})

test_that("an empty mixture is INDETERMINATE, not a pass (the check can come out indeterminate)", {
  empty <- tibble::tibble(weight = numeric(), mean = numeric(), sd = numeric())
  expect_true(is.na(forecast_cdf_at_obs(1, 0.1, empty)))
  fc <- tibble::tibble(source = "ours", cycle = 1L, median = 1, lo68 = 0, hi68 = 2, lo95 = -1, hi95 = 3)
  obs <- tibble::tibble(example = "x", kind = "epoch", sector = 1L, t_obs = 1, sigma_obs = 0.1)
  sc <- forecast_score_row(fc, empty, obs, cfg_f, period_d = 100)
  expect_equal(sc$outcome, "INDETERMINATE")
  expect_match(sc$reason, "no components")
  # the control: the same score with a mixture is a PASS, so the outcome does vary with the mixture
  ok <- forecast_score_row(fc, tibble::tibble(weight = 1, mean = 1, sd = 0.5), obs, cfg_f, period_d = 100)
  expect_equal(ok$outcome, "PASS")
})

test_that("the naive forecast and a transit (not the epoch) carry no outcome; a point forecast has no CDF at the observed time", {
  comp <- tibble::tibble(weight = 1, mean = 1, sd = 0.5)
  fc <- tibble::tibble(source = "ours_naive", cycle = 1L, median = 1, lo68 = 0.5, hi68 = 1.5, lo95 = 0, hi95 = 2)
  ep <- tibble::tibble(example = "x", kind = "epoch", sector = 1L, t_obs = 1, sigma_obs = 0.1)
  expect_true(is.na(forecast_score_row(fc, comp, ep, cfg_f)$outcome))
  tr <- ep
  tr$kind <- "transit"
  fo <- fc
  fo$source <- "ours"
  expect_true(is.na(forecast_score_row(fo, comp, tr, cfg_f)$outcome))
  pt <- tibble::tibble(source = "prereg", cycle = 1L, median = 1.2, lo68 = NA_real_, hi68 = NA_real_, lo95 = NA_real_, hi95 = NA_real_)
  s <- forecast_score_row(pt, comp[0, ], ep, cfg_f)
  expect_true(is.na(s$cdf_at_obs))
  expect_equal(s$abs_error, 0.2)
  expect_true(is.na(s$inside_68))
})

# a backtest on a fit with a tight ephemeris: held-out transits at cycles 200..204, observed on the line
bt_fixture <- function() {
  h <- hyp_tbl(t0 = 1000, period = 3, chi2 = 4)
  eph <- fake_eph(h, t0_err = 1e-3, period_err = 1e-5)
  n <- 200:204
  times <- tibble::tibble(variant = "real", sector = 30L, k = n - 200L, status = "timed", mid = 1000 + 3 * n,
                          sigma_d = 0.01)
  epoch <- tibble::tibble(status = "stacked", mid = 1000 + 3 * 202, sigma_d = 0.01)
  list(eph = eph, times = times, epoch = epoch)
}

test_that("the backtest scores the observed transits and the epoch, which PASSes on the line", {
  b <- bt_fixture()
  bt <- forecast_backtest(b$eph, b$times, b$epoch, 30L, 1, "A", cfg_f)
  expect_true(bt$ok)
  expect_equal(sort(unique(bt$forecasts$cycle)), 200:204)
  ep <- bt$scores[bt$scores$kind == "epoch" & bt$scores$source == "ours", ]
  expect_equal(ep$outcome, "PASS")
  expect_true(ep$post_hoc)
  expect_equal(ep$cdf_at_obs, 0.5, tolerance = 1e-6)
  expect_equal(nrow(bt$scores), 2L * 6L)                   # six observations, two sources
})

test_that("the backtest's epoch is INDETERMINATE (too wide, post hoc) when its forecast is wider than half the period, and still scored by log score", {
  b <- bt_fixture()
  b$eph$hypotheses$var_t0 <- 4
  b$eph$t0_err <- 2
  bt <- forecast_backtest(b$eph, b$times, b$epoch, 30L, 1, "A", cfg_f)
  e <- bt$scores[bt$scores$kind == "epoch" & bt$scores$source == "ours", ]
  expect_equal(e$outcome, "INDETERMINATE")
  expect_match(e$reason, "too wide")
  expect_true(e$post_hoc)
  expect_true(is.finite(e$log_score))
  expect_false(any(bt$scores$post_hoc[is.na(bt$scores$outcome)]))
})

test_that("the committed Sector 98 backtest is INDETERMINATE (too wide), post hoc, and the rule reproduces that from its own forecast", {
  rd <- function(f) utils::read.csv(file.path(project_root, "plans", f), stringsAsFactors = FALSE)
  sc <- rd("forecast_backtest_scores.csv")
  fc <- rd("forecast_backtest_forecasts.csv")
  ob <- rd("forecast_backtest_observations.csv")
  e <- sc[sc$source == "ours" & sc$kind == "epoch", ]
  expect_equal(nrow(e), 1L)
  expect_equal(e$outcome, "INDETERMINATE")
  expect_match(e$reason, "too wide")
  expect_true(e$post_hoc)
  expect_true(is.finite(e$log_score))
  # recomputed from the committed forecast of the epoch's cycle and the period read off the observed transits
  tr <- ob[ob$kind == "transit", ]
  period <- stats::median(diff(tr$t_obs) / diff(tr$cycle))
  f <- fc[fc$source == "ours" & fc$cycle == e$cycle, ]
  expect_equal(forecast_outcome(e$cdf_at_obs, cfg_f, width_d = f$hi95 - f$lo95, period_d = period)$outcome, "INDETERMINATE")
})

test_that("in the committed tables the components of one target lie within one period of each other (the backtest's and the amended forecast's)", {
  rd <- function(f) utils::read.csv(file.path(project_root, "plans", f), stringsAsFactors = FALSE)
  ob <- rd("forecast_backtest_observations.csv")
  tr <- ob[ob$kind == "transit", ]
  period <- stats::median(diff(tr$t_obs) / diff(tr$cycle))
  bt <- rd("forecast_backtest_components.csv")
  bt <- bt[bt$source == "ours", ]
  spread <- tapply(bt$mean, bt$cycle, function(x) diff(range(x)))
  expect_gt(length(spread), 0L)
  expect_true(all(spread < period), info = paste("spread (d):", paste(round(spread, 2), collapse = " ")))   # the old index gave 15.8 d at cycle 798
  am <- rd(paste0(cfg_f$forecast_amended_stem, ".csv"))
  am <- am[am$row_type == "component" & am$source == "ours", ]
  spread_a <- tapply(am$mean_btjd, am$cycle, function(x) diff(range(x)))
  expect_gt(length(spread_a), 0L)
  expect_true(all(spread_a < period))
  # the amended file is its own hash's file, and the original is still the one it was
  expect_equal(forecast_read_hash(file.path(project_root, "plans", paste0(cfg_f$forecast_amended_stem, ".sha256"))),
               file_sha256(file.path(project_root, "plans", paste0(cfg_f$forecast_amended_stem, ".csv"))))
  expect_equal(forecast_read_hash(file.path(project_root, "plans", paste0(cfg_f$forecast_frozen_stem, ".sha256"))),
               file_sha256(file.path(project_root, "plans", paste0(cfg_f$forecast_frozen_stem, ".csv"))))
  # the committed checks name both freezes and both shift checks
  ck <- rd("forecast_checks.csv")
  expect_equal(ck$check, c("freeze", "freeze_amended", "shift_by_half_period", "shift_by_predictive_sd"))
})

test_that("shifting the observed times by half a period must be scored FAIL, and the unshifted ones PASS", {
  b <- bt_fixture()
  shifted <- forecast_backtest(b$eph, b$times, b$epoch, 30L, 1, "A", cfg_f, shift = cfg_f$forecast_shift_period_fraction * b$eph$period)
  e <- shifted$scores[shifted$scores$kind == "epoch" & shifted$scores$source == "ours", ]
  expect_equal(e$outcome, "FAIL")
  expect_true(e$cdf_at_obs < cfg_f$forecast_cdf_at_obs_lo || e$cdf_at_obs > cfg_f$forecast_cdf_at_obs_hi)
  chk <- forecast_shift_check(b$eph, b$times, b$epoch, 30L, 1, "A", cfg_f)
  expect_equal(chk$status, "PASS")
  # the control: with no shift the check's own backtest passes, so a FAIL above is caused by the shift
  none <- forecast_backtest(b$eph, b$times, b$epoch, 30L, 1, "A", cfg_f, shift = 0)
  expect_equal(none$scores$outcome[none$scores$kind == "epoch" & none$scores$source == "ours"], "PASS")
})

test_that("a forecast too wide to be contradicted by the shift makes the shift check FAIL, with its CDF at the observed time", {
  b <- bt_fixture()
  b$eph$hypotheses$var_t0 <- 4                              # a 2 day sd: half a period (1.5 d) stays inside
  b$eph$t0_err <- 2
  chk <- forecast_shift_check(b$eph, b$times, b$epoch, 30L, 1, "A", cfg_f)
  expect_equal(chk$status, "FAIL")
  expect_match(chk$reason, "cannot be contradicted")
})

test_that("the shift check names itself, and the sd-sized shift check goes red on a tight forecast and cannot be passed by shifting nothing (#30 finding 4)", {
  b <- bt_fixture()
  half <- forecast_shift_check(b$eph, b$times, b$epoch, 30L, 1, "A", cfg_f)
  expect_equal(half$check, "shift_by_half_period")
  expect_equal(cfg_f$forecast_shift_sd_multiple, 4)
  chk <- forecast_shift_check_sd(b$eph, b$times, b$epoch, 30L, 1, "A", cfg_f)
  expect_equal(chk$check, "shift_by_predictive_sd")
  expect_equal(chk$status, "PASS")
  expect_match(chk$reason, "4 predictive sd")
  # the shift is a multiple of the backtest's own predictive sd (mixture sd widened by the observation's sigma), not a fixed time:
  # a tight forecast is moved by a small shift that still takes the CDF at the observed time outside the band
  bt0 <- forecast_backtest(b$eph, b$times, b$epoch, 30L, 1, "A", cfg_f)
  sd_pred <- forecast_predictive_sd(bt0$components[bt0$components$source == "ours" & bt0$components$cycle == 202L, ], b$epoch$sigma_d)
  expect_equal(chk$shift_d, cfg_f$forecast_shift_sd_multiple * sd_pred)
  expect_lt(chk$shift_d, 0.1)
  moved <- forecast_backtest(b$eph, b$times, b$epoch, 30L, 1, "A", cfg_f, shift = chk$shift_d)
  cdf <- moved$scores$cdf_at_obs[moved$scores$kind == "epoch" & moved$scores$source == "ours"]
  expect_true(cdf < cfg_f$forecast_cdf_at_obs_lo || cdf > cfg_f$forecast_cdf_at_obs_hi)
  # the control: a shift of nothing leaves the CDF at the observed time at 0.5, so the check reports it cannot be contradicted (FAIL)
  cfg0 <- cfg_f
  cfg0$forecast_shift_sd_multiple <- 0
  zero <- forecast_shift_check_sd(b$eph, b$times, b$epoch, 30L, 1, "A", cfg0)
  expect_equal(zero$status, "FAIL")
  expect_match(zero$reason, "cannot be contradicted")
})

test_that("an sd shift as large as half a period cannot be judged (the transit it lands on is another cycle): INDETERMINATE, with the reason", {
  b <- bt_fixture()
  b$eph$hypotheses$var_t0 <- 4                              # 2 d sd: 4 sd is 8 d, far over half of the 3 d period
  b$eph$t0_err <- 2
  chk <- forecast_shift_check_sd(b$eph, b$times, b$epoch, 30L, 1, "A", cfg_f)
  expect_equal(chk$status, "INDETERMINATE")
  expect_match(chk$reason, "half a period")
  # no epoch time: INDETERMINATE too
  b <- bt_fixture()
  b$epoch <- tibble::tibble(status = "no_dip", mid = 1, sigma_d = NA_real_)
  expect_equal(forecast_shift_check_sd(b$eph, b$times, b$epoch, 30L, 1, "A", cfg_f)$status, "INDETERMINATE")
})

test_that("a shift check that is FAIL or INDETERMINATE withdraws a backtest PASS (INDETERMINATE, naming the check); other outcomes stay (#31 finding 2)", {
  b <- bt_fixture()
  bt <- forecast_backtest(b$eph, b$times, b$epoch, 30L, 1, "A", cfg_f)
  ep <- function(x) x$scores[x$scores$kind == "epoch" & x$scores$source == "ours", ]
  expect_equal(ep(bt)$outcome, "PASS")
  ok <- tibble::tibble(check = c("shift_by_half_period", "shift_by_predictive_sd"), status = "PASS", reason = "went red as it must")
  expect_equal(ep(forecast_backtest_gate(bt, ok))$outcome, "PASS")
  for (st in c("FAIL", "INDETERMINATE")) {
    bad <- ok
    bad$status[1] <- st
    bad$reason[1] <- "shifted by half a period and still inside"
    g <- forecast_backtest_gate(bt, bad)
    expect_equal(ep(g)$outcome, "INDETERMINATE")
    expect_match(ep(g)$reason, "shift_by_half_period")
    expect_match(ep(g)$reason, st)
    expect_match(ep(g)$reason, "CDF at the observed time 0.500")   # the withdrawn PASS's own reason is kept
    expect_true(ep(g)$post_hoc)                                    # a row that still carries an outcome stays post hoc
    expect_equal(nrow(g$scores), nrow(bt$scores))
    expect_equal(g$components, bt$components)
  }
  # the second check alone does it too
  bad2 <- ok
  bad2$status[2] <- "FAIL"
  expect_match(ep(forecast_backtest_gate(bt, bad2))$reason, "shift_by_predictive_sd")
  # only the sector epoch of ours carries an outcome to withdraw: the transits and the naive rows are untouched
  g <- forecast_backtest_gate(bt, bad)
  expect_equal(g$scores[g$scores$kind != "epoch" | g$scores$source != "ours", ], bt$scores[bt$scores$kind != "epoch" | bt$scores$source != "ours", ])
  # a FAIL outcome stays FAIL (the check withdraws a PASS, it does not soften a failure), and so does INDETERMINATE
  bt_fail <- bt
  bt_fail$scores$outcome[bt_fail$scores$kind == "epoch" & bt_fail$scores$source == "ours"] <- "FAIL"
  expect_equal(ep(forecast_backtest_gate(bt_fail, bad))$outcome, "FAIL")
  bt_ind <- bt
  bt_ind$scores$outcome[bt_ind$scores$kind == "epoch" & bt_ind$scores$source == "ours"] <- "INDETERMINATE"
  expect_equal(ep(forecast_backtest_gate(bt_ind, bad))$reason, ep(bt_ind)$reason)
  # a missing or unreadable list of checks cannot be read as all clear
  expect_error(forecast_backtest_gate(bt, ok[0, ]), "no shift check")
})

test_that("the checks table lists both freezes and both shift checks, each with the name the check gave itself", {
  fr <- list(status = "verified", sha256 = strrep("a", 64))
  am <- list(status = "written", sha256 = strrep("b", 64))
  sh1 <- list(check = "shift_by_half_period", status = "FAIL", reason = "r1")
  sh2 <- list(check = "shift_by_predictive_sd", status = "PASS", reason = "r2")
  tab <- forecast_checks_table(fr, am, list(sh1, sh2))
  expect_equal(tab$check, c("freeze", "freeze_amended", "shift_by_half_period", "shift_by_predictive_sd"))
  expect_equal(tab$status, c("verified", "written", "FAIL", "PASS"))
  expect_match(tab$reason[2], strrep("b", 64))
})

test_that("a held-out sector with no stacked epoch has an INDETERMINATE epoch outcome with the status as the reason", {
  b <- bt_fixture()
  b$epoch <- tibble::tibble(status = "no_dip", mid = 1, sigma_d = NA_real_)
  bt <- forecast_backtest(b$eph, b$times, b$epoch, 30L, 1, "A", cfg_f)
  e <- bt$scores[bt$scores$kind == "epoch", ]
  expect_equal(e$outcome, "INDETERMINATE")
  expect_match(e$reason, "no sector epoch: no_dip")
  # an unusable fit gives INDETERMINATE for the epoch too
  bad <- forecast_backtest(list(ok = FALSE, reason = "too few times"), b$times, b$epoch, 30L, 1, "A", cfg_f)
  expect_false(bad$ok)
  expect_equal(bad$scores$outcome[bad$scores$kind == "epoch"], "INDETERMINATE")
})

test_that("timing_fit_ephemeris() also returns its hypotheses, and its other results are those of the best one", {
  sd <- 0.01
  mk <- function(sector, n) tibble::tibble(sector = sector, k = seq_along(n) - 1L, status = "timed",
                                           mid = 100 + 3.18 * n + c(0.004, -0.003, 0.002)[seq_along(n)], sigma_d = sd)
  times <- dplyr::bind_rows(mk(1L, 0:2), mk(2L, 100:102), mk(3L, 300:302))
  seeds <- tibble::tibble(sector = 1:3, t0 = c(100, 100 + 3.18 * 100, 100 + 3.18 * 300), period = 3.18)
  cfg <- c(CONFIG[grep("^timing_", names(CONFIG))], CONFIG["inj_tolerance"])
  e <- timing_fit_ephemeris(times, seeds, 1:3, 3.18, cfg$inj_tolerance, cfg)
  expect_true(e$ok)
  expect_equal(nrow(e$hypotheses), e$n_hyp)
  expect_equal(min(e$hypotheses$chi2), e$chi2)
  best <- e$hypotheses[which.min(e$hypotheses$chi2), ]
  expect_equal(best$t0, e$t0)
  expect_equal(best$period, e$period)
  expect_equal(e$cov, best$cov * e$scale^2)                # the quoted covariance is the best one, scaled
  expect_true(all(c("off_1", "off_2", "off_3") %in% names(e$hypotheses)))
  expect_equal(unname(e$cycles), unlist(best[c("off_1", "off_2", "off_3")], use.names = FALSE))
})

test_that("BTJD and UTC convert both ways, and the window's first instant is the 31 October of the plan", {
  b <- forecast_utc_to_btjd("2026-10-31 00:00:00", cfg_f)
  expect_equal(format(forecast_btjd_to_utc(b, cfg_f), "%Y-%m-%d %H:%M:%S", tz = "UTC"), "2026-10-31 00:00:00")
  expect_equal(forecast_utc_text(b + 0.5, cfg_f), "2026-10-31 12:00")
  expect_true(is.na(forecast_utc_text(NA_real_, cfg_f)))
  expect_error(forecast_utc_to_btjd("31/10/2026", cfg_f), "YYYY-MM-DD")
  # the reading is the one the pre-registered record uses: 2026-11-26 14:52:31.327 is BTJD 4371.1198... (to a second)
  expect_lt(abs(as.numeric(forecast_utc_to_btjd("2026-11-26 14:52:31", cfg_f)) - 4371.12), 0.01)
})

test_that("the pre-registered times become point forecasts labelled by the nearest cycle; an unread source gives none", {
  pre <- list(status = "ok", epochs_a = tibble::tibble(epoch = 1:2, tc_btjd = c(1000.4, 1003.6), tc_utc_calendar = c("a", "b")))
  e <- fake_eph(hyp_tbl())
  r <- forecast_prereg_rows(pre, e)
  expect_equal(r$cycle, c(0L, 1L))
  expect_equal(r$median, pre$epochs_a$tc_btjd)
  expect_true(all(is.na(r$lo68)))
  expect_equal(nrow(forecast_prereg_rows(list(status = "request_failed"), e)), 0L)
})

test_that("the forward forecast keeps the cycles whose median is in the window, and freezes components and forecasts", {
  e <- fake_eph(hyp_tbl(t0 = 1000, period = 3, chi2 = 4, off_20 = 100))
  cfg <- cfg_f
  cfg$forecast_s110_start_utc <- format(forecast_btjd_to_utc(1300, cfg), "%Y-%m-%d %H:%M:%S")
  cfg$forecast_s110_end_utc <- format(forecast_btjd_to_utc(1310, cfg), "%Y-%m-%d %H:%M:%S")
  fw <- forecast_forward(e, list(status = "request_failed"), 4206066, "A", cfg)
  expect_true(fw$ok)
  ours <- fw$forecasts[fw$forecasts$source == "ours", ]
  expect_equal(ours$cycle, 100:103)                         # 1300, 1303, 1306, 1309
  expect_equal(unique(fw$forecasts$sector), 110L)
  fz <- forecast_frozen_table(fw, 4206066, "A", cfg)
  expect_equal(sum(fz$row_type == "forecast"), nrow(fw$forecasts))
  expect_equal(sum(fz$row_type == "component"), nrow(fw$components))
  back <- forecast_unfreeze(fz)
  expect_equal(back$forecasts$median, fw$forecasts$median[order(fw$forecasts$source, fw$forecasts$cycle)], tolerance = 1e-12)
  expect_equal(nrow(back$components), nrow(fw$components))
})

# ---- the freeze ------------------------------------------------------------------------------------------------------

frozen_fixture <- function() {
  e <- fake_eph(hyp_tbl(t0 = 1000, period = 3, chi2 = 4, off_20 = 100))
  cfg <- cfg_f
  cfg$forecast_s110_start_utc <- format(forecast_btjd_to_utc(1300, cfg), "%Y-%m-%d %H:%M:%S")
  cfg$forecast_s110_end_utc <- format(forecast_btjd_to_utc(1310, cfg), "%Y-%m-%d %H:%M:%S")
  fw <- forecast_forward(e, list(status = "request_failed"), 1, "A", cfg)
  list(table = forecast_frozen_table(fw, 1, "A", cfg), cfg = cfg)
}

test_that("freezing writes the file and its hash once; a second run only verifies and never rewrites", {
  f <- frozen_fixture()
  d <- withr::local_tempdir()
  csv <- file.path(d, "f.csv")
  sha <- file.path(d, "f.sha256")
  today <- as.Date("2026-11-09")
  r1 <- forecast_freeze(f$table, csv, sha, f$cfg, today, s110_cached = FALSE)
  expect_equal(r1$status, "written")
  expect_equal(r1$sha256, file_sha256(csv))
  expect_equal(forecast_read_hash(sha), r1$sha256)
  before <- file.info(csv)$mtime
  Sys.sleep(1.1)
  r2 <- forecast_freeze(f$table, csv, sha, f$cfg, today)
  expect_equal(r2$status, "verified")
  expect_equal(file.info(csv)$mtime, before)
  expect_equal(nrow(r2$drift), 0L)
})

test_that("a first write is refused when Sector 110 data is already cached, and when that cannot be decided; nothing is written (#30 finding 5)", {
  f <- frozen_fixture()
  d <- withr::local_tempdir()
  csv <- file.path(d, "f.csv")
  sha <- file.path(d, "f.sha256")
  today <- as.Date("2026-11-09")
  expect_error(forecast_freeze(f$table, csv, sha, f$cfg, today, s110_cached = TRUE), "Sector 110 data is already cached")
  expect_false(file.exists(csv))
  expect_false(file.exists(sha))
  expect_error(forecast_freeze(f$table, csv, sha, f$cfg, today, s110_cached = NA), "cannot be decided")
  expect_false(file.exists(csv))
  # the default is "cannot be decided": a caller that brings no evidence writes nothing
  expect_error(forecast_freeze(f$table, csv, sha, f$cfg, today), "cannot be decided")
  expect_false(file.exists(csv))
  # the control: with evidence that nothing is cached the same call writes
  expect_equal(forecast_freeze(f$table, csv, sha, f$cfg, today, s110_cached = FALSE)$status, "written")
  # a present file is only verified: the guard concerns a first write, so cached data then changes nothing
  expect_equal(forecast_freeze(f$table, csv, sha, f$cfg, today, s110_cached = TRUE)$status, "verified")
  # the evidence is not looked at when the file is already there (lazy), so a failing probe cannot break a verification
  expect_equal(forecast_freeze(f$table, csv, sha, f$cfg, today, s110_cached = stop("not evaluated"))$status, "verified")
})

test_that("the cache probe: TRUE when a Sector 110 file or folder is under data_dir or the fetch is set to 110, FALSE when none is, NA when it cannot look", {
  d <- withr::local_tempdir()
  dir.create(file.path(d, "ccd", "s0098-cam1-ccd3-full"), recursive = TRUE)
  file.create(file.path(d, "s0098.csv"), file.path(d, "tic4206066_S110_prereg_final.zip"))   # the pre-registered record is not data
  expect_false(forecast_s110_cached(d, 98L, cfg_f))
  expect_true(forecast_s110_cached(d, 110L, cfg_f))                            # the fetch stage is pointed at Sector 110
  file.create(file.path(d, "s0110.csv"))
  expect_true(forecast_s110_cached(d, 98L, cfg_f))
  unlink(file.path(d, "s0110.csv"))
  dir.create(file.path(d, "ccd", "s0110-cam1-ccd3-1k"))
  expect_true(forecast_s110_cached(d, 98L, cfg_f))
  dir.create(file.path(d, "ccd", "s0110-cam1-ccd3-1k", "x"))
  file.create(file.path(d, "ccd", "hlsp_qlp_tess_ffi_s0110-0000000004206066_tess_v01_llc.fits"))
  expect_true(forecast_s110_cached(d, 98L, cfg_f))
  expect_true(is.na(forecast_s110_cached(file.path(d, "nope"), 98L, cfg_f)))   # no folder to look in: cannot decide
  expect_true(is.na(forecast_s110_cached(d, NA_integer_, cfg_f)))              # the fetch sector is not known
})

test_that("one changed byte in the frozen file stops the run (the hash check goes red)", {
  f <- frozen_fixture()
  d <- withr::local_tempdir()
  csv <- file.path(d, "f.csv")
  sha <- file.path(d, "f.sha256")
  forecast_freeze(f$table, csv, sha, f$cfg, as.Date("2026-11-09"), s110_cached = FALSE)
  bytes <- readBin(csv, "raw", file.size(csv))
  i <- which(bytes == charToRaw("1"))[3]
  bytes[i] <- charToRaw("2")
  writeBin(bytes, csv)
  expect_error(forecast_freeze(f$table, csv, sha, f$cfg, as.Date("2026-11-09")), "does not match its hash")
  # restored, it verifies again: the stop is caused by the byte
  bytes[i] <- charToRaw("1")
  writeBin(bytes, csv)
  expect_equal(forecast_freeze(f$table, csv, sha, f$cfg, as.Date("2026-11-09"))$status, "verified")
})

test_that("a frozen file without a readable hash, and a freeze after the deadline, are refused", {
  f <- frozen_fixture()
  d <- withr::local_tempdir()
  csv <- file.path(d, "f.csv")
  sha <- file.path(d, "f.sha256")
  expect_error(forecast_freeze(f$table, csv, sha, f$cfg, as.Date(f$cfg$forecast_freeze_deadline)), "deadline")
  expect_false(file.exists(csv))
  forecast_freeze(f$table, csv, sha, f$cfg, as.Date("2026-11-09"), s110_cached = FALSE)
  writeLines("not a hash", sha)
  expect_error(forecast_freeze(f$table, csv, sha, f$cfg, as.Date("2026-11-09")), "hash file")
  file.remove(sha)
  expect_error(forecast_freeze(f$table, csv, sha, f$cfg, as.Date("2026-11-09")), "hash file")
  expect_error(forecast_freeze(f$table[0, ], file.path(d, "g.csv"), file.path(d, "g.sha256"), f$cfg, as.Date("2026-11-09")), "empty")
})

test_that("drift is reported, not applied: a recomputed table that differs leaves the frozen file as the record", {
  f <- frozen_fixture()
  d <- withr::local_tempdir()
  csv <- file.path(d, "f.csv")
  sha <- file.path(d, "f.sha256")
  forecast_freeze(f$table, csv, sha, f$cfg, as.Date("2026-11-09"), s110_cached = FALSE)
  moved <- f$table
  i <- which(moved$row_type == "forecast")[1]
  moved$median_btjd[i] <- moved$median_btjd[i] + 10 * f$cfg$forecast_drift_tol_d + 0.01
  r <- forecast_freeze(moved, csv, sha, f$cfg, as.Date("2026-11-09"))
  expect_equal(r$status, "verified")
  expect_equal(nrow(r$drift), 1L)
  expect_equal(r$drift$column, "median_btjd")
  expect_equal(r$drift$recomputed - r$drift$frozen, 10 * f$cfg$forecast_drift_tol_d + 0.01, tolerance = 1e-6)
  expect_equal(file_sha256(csv), forecast_read_hash(sha))   # the file is untouched
  # a row only on one side is drift too
  fewer <- f$table[-nrow(f$table), ]
  expect_equal(forecast_freeze(fewer, csv, sha, f$cfg, as.Date("2026-11-09"))$drift$note, "only in the frozen file")
})

test_that("the drift table names the frozen file each row is compared with, and includes the amended forecast (GitHub #42 finding 3)", {
  f <- frozen_fixture()
  d <- withr::local_tempdir()
  orig <- forecast_freeze(f$table, file.path(d, "orig.csv"), file.path(d, "orig.sha256"), f$cfg, as.Date("2026-11-09"), s110_cached = FALSE)
  amend <- forecast_freeze(f$table, file.path(d, "amend.csv"), file.path(d, "amend.sha256"), f$cfg, as.Date("2026-11-09"), s110_cached = FALSE)
  moved <- f$table
  i <- which(moved$row_type == "forecast")[1]
  moved$median_btjd[i] <- moved$median_btjd[i] + 10 * f$cfg$forecast_drift_tol_d + 0.01
  orig_v <- forecast_freeze(f$table, orig$files[1], orig$files[2], f$cfg, as.Date("2026-11-09"))        # no drift against the original
  amend_v <- forecast_freeze(moved, amend$files[1], amend$files[2], f$cfg, as.Date("2026-11-09"))       # drift against the amended file only
  tab <- forecast_drift_table(list(orig_v, amend_v))
  expect_named(tab, c("frozen_file", "key", "column", "frozen", "recomputed", "note"))
  expect_equal(tab$frozen_file, "amend.csv")
  expect_equal(tab$column, "median_btjd")
  both <- forecast_drift_table(list(forecast_freeze(moved, orig$files[1], orig$files[2], f$cfg, as.Date("2026-11-09")), amend_v))
  expect_equal(both$frozen_file, c("orig.csv", "amend.csv"))
  # no drift anywhere: an empty table of the same shape
  none <- forecast_drift_table(list(orig_v))
  expect_equal(nrow(none), 0L)
  expect_named(none, names(tab))
  # the pipeline's report target passes both statuses
  targets_txt <- paste(readLines(file.path(project_root, "_targets.R"), warn = FALSE), collapse = "\n")
  expect_match(targets_txt, "forecast_drift_table\\(list\\(forecast_freeze_status, forecast_amended_status\\)\\)")
})

test_that("the frozen file read back gives the forecast of record with its hash", {
  f <- frozen_fixture()
  d <- withr::local_tempdir()
  csv <- file.path(d, "f.csv")
  sha <- file.path(d, "f.sha256")
  fr <- forecast_freeze(f$table, csv, sha, f$cfg, as.Date("2026-11-09"), s110_cached = FALSE)
  back <- forecast_read_frozen(csv, sha)
  expect_equal(back$sha256, fr$sha256)
  expect_true(all(c("median", "lo68", "hi95", "scale_s") %in% names(back$forecasts)))
  expect_true(all(c("alias", "weight", "mean", "sd") %in% names(back$components)))
})

test_that("the rebuilt fit is checked against plan 0025's table: a different period stops the pipeline", {
  e <- fake_eph(hyp_tbl())
  e$chi2 <- 5
  tbl <- tibble::tibble(fit = "all", t0 = 1000, period = 3, chi2 = 5)
  expect_true(forecast_assert_fit_matches(e, tbl, "all"))
  tbl$period <- 3.0001
  expect_error(forecast_assert_fit_matches(e, tbl, "all"), "differs")
  expect_error(forecast_assert_fit_matches(e, tbl, "no_such_fit"), "cannot be compared")
})

# ---- the database --------------------------------------------------------------------------------------------------

test_that("the four tables are written to the database and read back; the writer replaces them each run", {
  skip_if_not_installed("duckdb")
  b <- bt_fixture()
  bt <- forecast_backtest(b$eph, b$times, b$epoch, 30L, 1, "A", cfg_f)
  f <- frozen_fixture()
  d <- withr::local_tempdir()
  fr <- forecast_freeze(f$table, file.path(d, "f.csv"), file.path(d, "f.sha256"), f$cfg, as.Date("2026-11-09"), s110_cached = FALSE)
  frozen <- forecast_read_frozen(file.path(d, "f.csv"), file.path(d, "f.sha256"))
  tabs <- forecast_tables(frozen, bt, 1, "A", cfg_f)
  expect_setequal(names(tabs), c("forecasts", "forecast_components", "observations", "scores", "forecast_history",
                                 "forecast_history_sources"))
  expect_equal(nrow(tabs$forecast_history), 0L)       # no history given: empty tables of the same schema
  # with a history (plan 0029): its rows travel as the table forecast_history, with `changed` derived
  writeLines("env", file.path(d, "default.nix"))
  hp <- c(file.path(d, "h.csv"), file.path(d, "hs.csv"))
  forecast_history_append(f$table, tibble::tibble(source = character(), cycle = integer(), alias = integer(), hyp = integer()),
                          "code", list(cfg = list(a = 1)), tibble::tibble(input = "claims", part = "file", source = "c.csv", content_hash = "h"),
                          file.path(d, "default.nix"), fr$sha256, 1e-6, hp[1], hp[2], now = as.POSIXct("2026-11-14", tz = "UTC"),
                          git = list(git_sha = NA_character_, git_dirty = NA))
  tabs_h <- forecast_tables(frozen, bt, 1, "A", cfg_f, history = forecast_history_read(hp))
  expect_equal(nrow(tabs_h$forecast_history), nrow(f$table))
  expect_equal(unique(tabs_h$forecast_history$changed), "first record")
  expect_equal(nrow(tabs_h$forecast_history_sources), 1L)
  # the naive forecast's label comes from config.R (plan 0026 note 2026-11-11 item 4) and travels with its rows
  expect_equal(cfg_f$forecast_naive_label, "best alias, scaled errors")
  expect_true(all(tabs$forecasts$source_label[tabs$forecasts$source == "ours_naive"] == cfg_f$forecast_naive_label))
  expect_true(all(is.na(tabs$forecasts$source_label[tabs$forecasts$source != "ours_naive"])))
  expect_true("post_hoc" %in% names(tabs$scores))
  expect_true(all(tabs$forecasts$frozen_sha256[tabs$forecasts$example == "s110_forward"] == fr$sha256))
  expect_true(all(is.na(tabs$forecasts$frozen_sha256[tabs$forecasts$example == "s98_backtest"])))
  path <- file.path(d, "sub", "astro.duckdb")
  expect_equal(forecast_db_write(tabs, path), path)
  back <- forecast_db_read(path)
  expect_equal(nrow(back$forecasts), nrow(tabs$forecasts))
  expect_equal(back$forecasts$median, tabs$forecasts$median)
  expect_equal(nrow(back$scores), nrow(tabs$scores))
  path_h <- file.path(d, "sub", "astro_h.duckdb")
  forecast_db_write(tabs_h, path_h)
  hb <- forecast_db_read(path_h, c("forecast_history", "forecast_history_sources"))
  expect_equal(nrow(hb$forecast_history), nrow(tabs_h$forecast_history))
  expect_equal(hb$forecast_history$median_btjd, tabs_h$forecast_history$median_btjd)
  expect_equal(hb$forecast_history$run_key, tabs_h$forecast_history$run_key)
  expect_equal(nrow(hb$forecast_history_sources), 1L)
  expect_true(all(grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}$", back$forecasts$median_utc)))
  # a second write replaces, not appends
  forecast_db_write(tabs, path)
  expect_equal(nrow(forecast_db_read(path)$forecasts), nrow(tabs$forecasts))
  expect_error(forecast_db_read(file.path(d, "none.duckdb")), "does not exist")
})

test_that("the database carries both frozen forecasts, each row with its own file's hash; the amended one is of record, the original superseded, by a column", {
  b <- bt_fixture()
  bt <- forecast_backtest(b$eph, b$times, b$epoch, 30L, 1, "A", cfg_f)
  f <- frozen_fixture()
  d <- withr::local_tempdir()
  today <- as.Date("2026-11-09")
  orig <- forecast_freeze(f$table, file.path(d, "o.csv"), file.path(d, "o.sha256"), f$cfg, today, s110_cached = FALSE)
  moved <- f$table
  moved$median_btjd <- moved$median_btjd + 0.25
  amend <- forecast_freeze(moved, file.path(d, "a.csv"), file.path(d, "a.sha256"), f$cfg, today, s110_cached = FALSE)
  expect_false(identical(orig$sha256, amend$sha256))
  fo <- forecast_read_frozen(file.path(d, "o.csv"), file.path(d, "o.sha256"))
  fa <- forecast_read_frozen(file.path(d, "a.csv"), file.path(d, "a.sha256"))
  tabs <- forecast_tables(fa, bt, 1, "A", cfg_f, superseded = fo)
  fc <- tabs$forecasts
  rec <- fc[fc$example == "s110_forward", ]
  old <- fc[fc$example == cfg_f$forecast_superseded_example, ]
  expect_gt(nrow(old), 0L)
  expect_equal(nrow(old), nrow(fo$forecasts))
  expect_true(all(rec$frozen_sha256 == amend$sha256))
  expect_true(all(old$frozen_sha256 == orig$sha256))
  expect_true(all(rec$record_status == cfg_f$forecast_record_status))
  expect_true(all(old$record_status == cfg_f$forecast_superseded_status))
  expect_true(all(is.na(fc$record_status[fc$example == "s98_backtest"])))
  expect_equal(old$median, fo$forecasts$median)                # the original's numbers are carried as frozen, not recomputed
  expect_equal(rec$median[rec$source == "ours"], fa$forecasts$median[fa$forecasts$source == "ours"])
  # the components of both are in the table, each under its own example, and the dashboard's `_forward` example is the amended one only
  cm <- tabs$forecast_components
  expect_equal(sum(cm$example == cfg_f$forecast_superseded_example), nrow(fo$components))
  expect_equal(sum(cm$example == "s110_forward"), nrow(fa$components))
  expect_false(any(endsWith(unique(fc$example[fc$record_status %in% cfg_f$forecast_superseded_status]), "_forward")))
  # with nothing superseded the table is as before, and the column says "of record" for the frozen forward rows
  one <- forecast_tables(fa, bt, 1, "A", cfg_f)
  expect_false(any(one$forecasts$example == cfg_f$forecast_superseded_example))
  expect_true(all(one$forecasts$record_status[one$forecasts$example == "s110_forward"] == cfg_f$forecast_record_status))
})

test_that("the database has one writer: only the forecast_db target calls the writer and nothing else writes a duckdb file", {
  targets_txt <- paste(readLines(file.path(project_root, "_targets.R"), warn = FALSE), collapse = "\n")
  expect_equal(lengths(regmatches(targets_txt, gregexpr("forecast_db_write\\(", targets_txt))), 1L)
  expect_match(targets_txt, "tar_target\\(\\s*forecast_db,\\s*forecast_db_write\\(")
  fn <- list.files(file.path(project_root, "R"), pattern = "\\.R$", full.names = TRUE)
  writes <- vapply(fn, function(f) any(grepl("astro\\.duckdb", readLines(f, warn = FALSE))), logical(1))
  expect_identical(unname(writes), rep(FALSE, length(fn)))    # the file name lives in config.R only
})

test_that("every forecast setting is read from cfg_forecast: the stage lists exactly the forecast_ keys that code uses", {
  expect_setequal(CONFIG_STAGES$forecast, names(CONFIG)[startsWith(names(CONFIG), "forecast_")])
  read_all <- function(f) paste(readLines(file.path(project_root, f), warn = FALSE), collapse = "\n")
  keys <- function(txt, prefix) sub(paste0("^", prefix), "", regmatches(txt, gregexpr(paste0(prefix, "forecast_[a-z0-9_]+"), txt))[[1]])
  used <- unique(c(keys(read_all("R/forecast.R"), "cfg\\$"), keys(read_all("_targets.R"), "cfg_forecast\\$")))
  expect_setequal(used, CONFIG_STAGES$forecast)
})
