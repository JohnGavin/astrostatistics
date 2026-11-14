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
  r1 <- forecast_freeze(f$table, csv, sha, f$cfg, today)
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

test_that("one changed byte in the frozen file stops the run (the hash check goes red)", {
  f <- frozen_fixture()
  d <- withr::local_tempdir()
  csv <- file.path(d, "f.csv")
  sha <- file.path(d, "f.sha256")
  forecast_freeze(f$table, csv, sha, f$cfg, as.Date("2026-11-09"))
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
  forecast_freeze(f$table, csv, sha, f$cfg, as.Date("2026-11-09"))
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
  forecast_freeze(f$table, csv, sha, f$cfg, as.Date("2026-11-09"))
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

test_that("the frozen file read back gives the forecast of record with its hash", {
  f <- frozen_fixture()
  d <- withr::local_tempdir()
  csv <- file.path(d, "f.csv")
  sha <- file.path(d, "f.sha256")
  fr <- forecast_freeze(f$table, csv, sha, f$cfg, as.Date("2026-11-09"))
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
  fr <- forecast_freeze(f$table, file.path(d, "f.csv"), file.path(d, "f.sha256"), f$cfg, as.Date("2026-11-09"))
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
