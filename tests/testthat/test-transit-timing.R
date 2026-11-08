# plans/0024-transit-timing.md: per-transit mid-times, a linear ephemeris, a hold-out.
# Synthetic light curves with known injected mid-times; no network and no BLS search.

tcfg <- stage_cfg(CONFIG, CONFIG_STAGES$timing)

# A binned light curve of `days` days at 10-minute bins with box transits at the given mid-times.
syn_lc <- function(start, days, mids, depth = 1.5e-3, dur = 0.08, sd = 4e-4, seed = 1,
                   drop = NULL) {
  width <- 10 / 1440
  time <- seq(start, start + days, by = width)
  if (!is.null(drop)) time <- time[!(time >= drop[1] & time <= drop[2])]
  flux <- withr::with_seed(seed, 1 + stats::rnorm(length(time), 0, sd))
  for (m in mids) {
    flux <- flux * (1 - depth * timing_box_overlap(time, width, m, dur)[, 1L])
  }
  list(sector = 1L, time = time, flux = flux, width = width, sigma = sd)
}
syn_seed <- function(t0, period = 3.18, dur = 0.08, depth = 1.5e-3) {
  list(t0 = t0, period = period, duration = dur, depth = depth)
}

test_that("the union length and the cover count each stretch of time once", {
  expect_equal(timing_union_length(c(0, 1, 5), c(2, 3, 6)), 4)
  expect_equal(timing_union_length(numeric(), numeric()), 0)
  # four points 0.1 d apart, each covering 0.1 d: [0,0.4] is covered fully, [0,0.8] by half
  tt <- c(0.05, 0.15, 0.25, 0.35)
  expect_equal(timing_cover(tt, 0.1, 0, 0.4), 1)
  expect_equal(timing_cover(tt, 0.1, 0, 0.8), 0.5)
  # overlapping points do not count twice
  expect_equal(timing_cover(c(0.1, 0.12), 0.1, 0, 0.2), 0.12 / 0.2) # [0.05, 0.17] once, not 0.2 twice
  expect_error(timing_cover(tt, 0.1, 1, 1), "finite")
})

test_that("the box overlap is the share of a point's interval inside the box", {
  o <- timing_box_overlap(time = c(0, 1), width = 0.1, mids = c(0, 1), dur = 0.04)
  expect_equal(o[1, 1], 0.4)
  expect_equal(o[2, 1], 0)
  expect_equal(o[2, 2], 0.4)
  # a box wider than the point: the whole point is inside
  expect_equal(timing_box_overlap(0, 0.1, 0, 0.5)[1, 1], 1)
})

test_that("the chance of at least m matches by luck is computed exactly", {
  expect_equal(timing_pb_tail(c(0.5, 0.5), 1), 0.75)
  expect_equal(timing_pb_tail(c(0.5, 0.5), 2), 0.25)
  expect_equal(timing_pb_tail(c(0.5, 0.5), 0), 1)
  expect_equal(timing_pb_tail(c(0.5, 0.5), 3), 0)
  expect_equal(timing_pb_tail(c(0.1, 0.2, 0.3), 3), 0.1 * 0.2 * 0.3)
  expect_equal(timing_pb_tail(c(0, 0), 1), 0)
})

test_that("a box injected at a known time is recovered within three calibrated uncertainties", {
  centre <- 10
  w <- tcfg$timing_window_d
  offsets <- seq(-0.15, 0.15, length.out = 12)
  errs <- vapply(seq_along(offsets), function(i) {
    lc <- syn_lc(start = 8, days = 4, mids = c(centre + offsets[i]), seed = i)
    f <- timing_fit_window(lc$time, lc$flux, lc$width, centre, 1.5e-3, 0.08, lc$sigma, tcfg)
    expect_equal(f$status, "ok")
    f$mid - (centre + offsets[i])
  }, numeric(1))
  # the uncertainty by injection, on the same kind of data (no other transit within the window)
  lc <- syn_lc(start = 4, days = 12, mids = c(centre), seed = 99)
  cal <- timing_calibrate(lc$time, lc$flux, lc$width, centre, centre, 1.5e-3, 0.08, lc$sigma,
                          period = 3.18, cfg = tcfg, seed = 7)
  expect_gte(cal$n_accept, tcfg$timing_min_inject_accept)
  expect_true(is.finite(cal$sigma))
  expect_gte(cal$sigma, tcfg$timing_sigma_min_d)
  expect_true(all(abs(errs) <= 3 * cal$sigma))
  # and the calibration is reproducible from its seed
  cal2 <- timing_calibrate(lc$time, lc$flux, lc$width, centre, centre, 1.5e-3, 0.08, lc$sigma,
                           period = 3.18, cfg = tcfg, seed = 7)
  expect_identical(cal, cal2)
})

test_that("a transit in a gap or at the edge of the data is not covered; a flat curve has no dip", {
  mids <- 3 + 3.18 * 0:3
  lc <- syn_lc(start = 1.5, days = 12, mids = mids, drop = c(5.8, 6.7))
  st <- timing_sector_times(lc, syn_seed(3), tcfg)
  expect_equal(st$status[st$k == 1L], "not_covered") # centre 6.18, inside the gap
  expect_equal(st$status[st$k == 0L], "timed") # centre 3, well covered
  # the first predicted transit whose window crosses the start of the data
  lc2 <- syn_lc(start = 2.9, days = 8, mids = mids)
  expect_equal(timing_sector_times(lc2, syn_seed(3), tcfg)$status[1], "not_covered")
  # a flat, noiseless light curve: chi-squared cannot improve on no dip
  flat <- syn_lc(start = 1.5, days = 12, mids = numeric(), sd = 0)
  flat$flux <- rep(1, length(flat$time))
  flat$sigma <- 4e-4
  sf <- timing_sector_times(flat, syn_seed(3), tcfg)
  expect_true(all(sf$status == "no_dip"))
  expect_true(all(sf$dchi2 <= 0))
})

test_that("timed transits carry the injected mid-times within their stated uncertainty", {
  true_mid <- 3 + 3.1815 * 0:4 + c(0.02, -0.03, 0.05, 0, -0.04)
  lc <- syn_lc(start = 1.5, days = 14, mids = true_mid, seed = 5)
  st <- timing_sector_times(lc, syn_seed(3, period = 3.1815), tcfg)
  timed <- st[st$status == "timed", ]
  expect_gte(nrow(timed), 3L)
  err <- timed$mid - true_mid[timed$k + 1L]
  expect_true(all(abs(err) <= 3 * timed$sigma_d))
  expect_true(all(timed$sigma_d >= tcfg$timing_sigma_min_d & timed$sigma_d <= tcfg$timing_sigma_max_d))
})

# Three synthetic sectors of timed transits on an exactly linear ephemeris. Seeds sit at the
# first true transit of each sector; k counts from there with the seed period.
syn_times <- function(p_true = 3.1815, t0 = 1470.3, sigma = 0.005, shift_sector = NULL, shift = 0,
                      seed = 3) {
  spans <- list(`6` = c(1468, 1490), `32` = c(2174, 2200), `98` = c(3995, 4046))
  rows <- lapply(names(spans), function(s) {
    sp <- spans[[s]]
    n <- ceiling((sp[1] - t0) / p_true):floor((sp[2] - t0) / p_true)
    true <- t0 + n * p_true
    s0 <- true[1]
    k <- seq_along(true) - 1L
    obs <- withr::with_seed(seed + as.integer(s), true + stats::rnorm(length(true), 0, sigma))
    if (!is.null(shift_sector) && s == shift_sector) obs <- obs + shift
    tibble::tibble(sector = as.integer(s), k = k, centre = s0 + k * 3.1815, status = "timed",
                   mid = obs, sigma_d = sigma)
  })
  times <- dplyr::bind_rows(rows)
  seeds <- tibble::tibble(sector = c(6L, 32L, 98L),
                          t0 = vapply(split(times, times$sector), function(d) d$centre[1], numeric(1)),
                          period = 3.1815)
  list(times = times, seeds = seeds, p_true = p_true)
}

test_that("an exactly linear ephemeris is recovered, with the right cycle count, and the hold-out PASSes", {
  s <- syn_times()
  e <- timing_fit_ephemeris(s$times, s$seeds, c(6L, 32L, 98L), 3.18, tcfg$inj_tolerance, tcfg)
  expect_true(e$ok)
  expect_equal(e$period, s$p_true, tolerance = 1e-4)
  expect_equal(e$n_alias, 1L)
  for (held in c(6L, 32L, 98L)) {
    h <- timing_holdout(s$times, s$seeds, held, setdiff(c(6L, 32L, 98L), held), 3.18,
                        tcfg$inj_tolerance, tcfg)
    expect_equal(h$row$outcome, "PASS", info = paste("held", held))
    expect_gte(mean(h$matches$matched), 0.75) # a 3-sigma noise outlier is allowed, not a miss
    expect_lte(h$row$chance_p, tcfg$timing_chance_alpha)
  }
})

test_that("a hold-out with a known period error does not PASS: it FAILs when the fit is unique", {
  # the held-out sector is shifted by 0.3 d, as a wrong period would shift it
  s <- syn_times(shift_sector = "98", shift = 0.3)
  h <- timing_holdout(s$times, s$seeds, 98L, c(6L, 32L), 3.18, tcfg$inj_tolerance, tcfg)
  expect_false(h$row$outcome == "PASS")
  expect_equal(h$row$n_alias, 1L)
  expect_equal(h$row$outcome, "FAIL")
  expect_false(any(h$matches$matched))
})

test_that("weak data that cannot fix the cycle count is INDETERMINATE, not a FAIL", {
  s <- syn_times(sigma = 0.1) # 20 times the uncertainty of the sharp case
  h <- timing_holdout(s$times, s$seeds, 98L, c(6L, 32L), 3.18, tcfg$inj_tolerance, tcfg)
  expect_gt(h$row$n_alias, 1L)
  expect_false(h$row$outcome == "FAIL")
})

test_that("too few timed transits in a sector make the fit INDETERMINATE with the reason", {
  s <- syn_times()
  thin <- s$times[!(s$times$sector == 32L & s$times$k > 1L), ]
  h <- timing_holdout(thin, s$seeds, 98L, c(6L, 32L), 3.18, tcfg$inj_tolerance, tcfg)
  expect_equal(h$row$outcome, "INDETERMINATE")
  expect_match(h$row$reason, "fewer than 3 timed transits in sector 32")
  # a transit that was not timed is not used: change a status and the count drops
  s2 <- syn_times()
  s2$times$status[s2$times$sector == 98L] <- "no_dip"
  h2 <- timing_holdout(s2$times, s2$seeds, 98L, c(6L, 32L), 3.18, tcfg$inj_tolerance, tcfg)
  expect_equal(h2$row$outcome, "INDETERMINATE")
  expect_match(h2$row$reason, "held-out sector")
})

test_that("a match with chance not excluded is INDETERMINATE", {
  s <- syn_times()
  # keep two timed transits in the held-out sector, both matched: chance_p is above alpha
  s$times <- s$times[!(s$times$sector == 98L & s$times$k > 1L), ]
  # make the windows wide so a match is likely by luck
  cfg2 <- tcfg
  cfg2$timing_window_d <- 0.05
  h <- timing_holdout(s$times, s$seeds, 98L, c(6L, 32L), 3.18, tcfg$inj_tolerance, cfg2)
  expect_equal(h$row$n_held_times, 2L)
  expect_equal(h$row$outcome, "INDETERMINATE")
  expect_match(h$row$reason, "chance is not excluded")
})

test_that("the negative control verdict reads the flipped and shifted variants only", {
  ho <- tibble::tibble(variant = c("real", "real", "flipped", "shifted"),
                       outcome = c("PASS", "PASS", "INDETERMINATE", "FAIL"))
  expect_true(timing_negative_control_ok(ho))
  ho$outcome[3] <- "PASS"
  expect_false(timing_negative_control_ok(ho))
  expect_true(is.na(timing_negative_control_ok(ho[ho$variant == "real", ])))
})

test_that("the timing settings have one home: config.R, in the stage `timing`", {
  # (the timing_pred_* thresholds of the plan's predictions are the stage `timing_prediction`; test-plan-render.R)
  keys <- grep("^timing_(?!pred_)", names(CONFIG), value = TRUE, perl = TRUE)
  expect_gt(length(keys), 10L)
  expect_setequal(c(keys, "inj_tolerance"), CONFIG_STAGES$timing)
  # every setting the functions read from `cfg` is one of those keys (a typo or a literal would not be)
  src <- readLines(file.path(project_root, "R", "transit_timing.R"))
  used <- unique(unlist(regmatches(src, gregexpr("cfg\\$timing_[a-z0-9_]+", src))))
  expect_gt(length(used), 15L)
  expect_true(all(sub("^cfg\\$", "", used) %in% keys))
  # and every key is read somewhere
  expect_true(all(keys %in% sub("^cfg\\$", "", used)))
})

test_that("display precision follows the uncertainty, and the alias spacing when the cycle count is unsettled", {
  # an unambiguous fit keeps its formal precision
  d <- timing_period_display(3.17726028, 6.88e-05, 0.0046, FALSE)
  expect_equal(d$period, "3.17726")
  expect_equal(d$err, "0.00007")
  expect_false(d$alias_limited)
  # the real-shaped ambiguous fit: P 3.17726, formal error 0.00007, span about 2200 d
  sp <- timing_alias_spacing(3.17726028, c(2175, 2175 + 2200))
  expect_equal(sp, 3.17726028^2 / 2200)
  a <- timing_period_display(3.17726028, 6.88e-05, sp, TRUE)
  expect_equal(a$period, "3.177")
  expect_equal(a$err, "0.005")
  expect_true(a$alias_limited)
  # an alias spacing below the formal error never shrinks the uncertainty
  expect_equal(timing_period_display(3.17726, 0.01, 0.001, TRUE)$err, "0.01")
  # NA stays NA
  expect_true(is.na(timing_period_display(NA_real_, NA_real_, NA_real_, NA)$period))
  # ambiguity uses the stage's threshold from config, on the scaled value
  expect_equal(timing_cycle_ambiguous(c(13.16, 13.16, NA), c(38.3, 2, 5), CONFIG),
               c(TRUE, FALSE, FALSE))
  # significant figures and rounding up to the next power of ten
  expect_equal(timing_sig(c(38.2588, 0.34, 1234.6), 2L), c("38", "0.34", "1235"))
  expect_equal(timing_sig(0.096, 1L), "0.1")
  expect_equal(timing_at_err(1473.73698, 0.0161), "1473.74")
})

test_that("a value that rounds to zero is shown without a minus sign", {
  expect_equal(timing_at_err(-0.0004, 0.01), "0.00")
})

# ---- plan 0025: a sector epoch, a settled cycle count, a scored negative control --------------------------------
ecfg <- c(tcfg, stage_cfg(CONFIG, CONFIG_STAGES$timing_epoch))

# A weak train: about 6.5 delta chi-squared per transit, so a stack of six clears the stack gate.
syn_weak <- function(shift, seed, n = 6L, ...) {
  mids <- 3 + 3.18 * (seq_len(n) - 1L) + shift
  syn_lc(start = 1.5, days = 3.18 * n + 0.4, mids = mids, depth = 6e-4, sd = 8e-4, seed = seed, ...)
}
syn_weak_seed <- function() syn_seed(3, period = 3.18, dur = 0.08, depth = 6e-4)

test_that("the stacked fit recovers a known common shift within three calibrated uncertainties", {
  for (i in 1:3) {
    shift <- c(-0.06, 0.02, 0.07)[i]
    lc <- syn_weak(shift, seed = 40 + i)
    ep <- timing_sector_epoch(lc, syn_weak_seed(), ecfg)
    expect_equal(ep$status, "stacked", info = paste("shift", shift))
    expect_gte(ep$n_windows, ecfg$epoch_min_windows)
    truth <- 3 + 3.18 * ep$k_ref + shift
    expect_lte(abs(ep$mid - truth), 3 * ep$sigma_d)
    expect_gte(ep$dchi2, ecfg$epoch_min_dchi2)
  }
  # the reference transit is the round of the mean transit number of the covered ones (0..5: 2.5 rounds to 2)
  expect_equal(ep$k_ref, 2L)
})

test_that("a flat curve has no dip, a stack of one covered window is not covered, the calibration is seeded", {
  flat <- syn_weak(0, seed = 1)
  flat$flux <- rep(1, length(flat$time))
  expect_equal(timing_sector_epoch(flat, syn_weak_seed(), ecfg)$status, "no_dip")
  # a gap over all but one predicted transit leaves one covered window: fewer than epoch_min_windows
  gap <- syn_weak(0, seed = 2, drop = c(5.5, 20))
  expect_equal(timing_sector_epoch(gap, syn_weak_seed(), ecfg)$status, "not_covered")
  lc <- syn_weak(0.03, seed = 5)
  ks <- 0:5
  cen <- 3 + 3.18 * ks
  a <- timing_stack_calibrate(lc$time, lc$flux, lc$width, cen, ks, 6e-4, 0.08, lc$sigma, 3.18, ecfg, seed = 11)
  b <- timing_stack_calibrate(lc$time, lc$flux, lc$width, cen, ks, 6e-4, 0.08, lc$sigma, 3.18, ecfg, seed = 11)
  expect_identical(a, b)
  expect_gte(a$n_accept, ecfg$timing_min_inject_accept)
})

test_that("a sector enters per transit, stacked, or not at all (Rule 1)", {
  nt <- c(`6` = 1L, `32` = 5L, `98` = 7L)
  e <- timing_epoch_entries(nt, tibble::tibble(sector = 6L, status = "stacked"), ecfg)
  expect_equal(e$entry, c("stacked", "per_transit", "per_transit"))
  e2 <- timing_epoch_entries(nt, tibble::tibble(sector = 6L, status = "no_dip"), ecfg)
  expect_equal(e2$entry[1], "none")
  expect_equal(e2$reason[1], "no_dip")
  e3 <- timing_epoch_entries(nt, tibble::tibble(sector = integer(), status = character()), ecfg)
  expect_equal(e3$reason[1], "no_stack")
  # a sector with enough timed transits needs no stack, whatever its stack says
  expect_equal(timing_epoch_entries(c(`1` = 3L), tibble::tibble(sector = 1L, status = "no_dip"), ecfg)$entry, "per_transit")
})

# Entries of the synthetic three sectors: all per_transit, or Sector 6 reduced to one stacked epoch.
syn_entries <- function(s, stacked6 = FALSE) {
  et <- s$times
  kinds <- c("per_transit", "per_transit", "per_transit")
  if (stacked6) {
    keep <- which(et$sector == 6L)
    et <- et[-keep[-3L], ] # one time of sector 6, its third, stands for the stack
    kinds[1] <- "stacked"
  }
  list(times = et, entries = tibble::tibble(sector = c(6L, 32L, 98L), entry = kinds, reason = "timed"))
}

test_that("an ephemeris with a stacked sector is fitted and recovers the period of an exactly linear set", {
  s <- syn_times()
  z <- syn_entries(s, stacked6 = TRUE)
  e <- timing_epoch_fit(z$times, z$entries, s$seeds, c(6L, 32L, 98L), 3.18, tcfg$inj_tolerance, ecfg)
  expect_true(e$ok)
  expect_equal(e$period, s$p_true, tolerance = 1e-3)
  expect_true(timing_cycle_settled(e$dchi2_second, e$chi2_red, ecfg))
  # a per_transit sector needs timing_min_sector_times times (2 of 3 here), and says so
  z2 <- syn_entries(s)
  z2$times <- z2$times[!(z2$times$sector == 32L & z2$times$k > 1L), ]
  e2 <- timing_epoch_fit(z2$times, z2$entries, s$seeds, c(6L, 32L, 98L), 3.18, tcfg$inj_tolerance, ecfg)
  expect_false(e2$ok)
  expect_match(e2$reason, "sector 32 \\(2 of 3\\)")
  # a sector with no entry cannot be fitted, and says why
  z3 <- z
  z3$entries$entry[2] <- "none"
  z3$entries$reason[2] <- "no_dip"
  e3 <- timing_epoch_fit(z3$times, z3$entries, s$seeds, c(6L, 32L, 98L), 3.18, tcfg$inj_tolerance, ecfg)
  expect_false(e3$ok)
  expect_match(e3$reason, "no entry in sector 32 \\(no_dip\\)")
})

test_that("the settled rule divides by the times' own scatter, by hand", {
  # 13.16 over chi2_red 38.3 is 0.34 (not settled); over 2 it is 6.6 (not); 40 over 2 is 20 (settled); no second count settles
  expect_equal(timing_cycle_settled(c(13.16, 13.16, 40, NA), c(38.3, 2, 2, 5), ecfg), c(FALSE, FALSE, TRUE, TRUE))
  # a chi2_red below 1 is not used to inflate the margin
  expect_equal(timing_cycle_settled(10, 0.2, ecfg), TRUE)
  expect_equal(timing_cycle_settled(8, 0.2, ecfg), FALSE)
  expect_equal(timing_cycle_settled(9.5, NA_real_, ecfg), TRUE)
})

test_that("a hold-out that misses is FAIL when the cycle count is settled, INDETERMINATE when it is not", {
  s <- syn_times(shift_sector = "98", shift = 0.3)
  z <- syn_entries(s)
  h <- timing_epoch_holdout(z$times, z$entries, s$seeds, 98L, c(6L, 32L), 3.18, tcfg$inj_tolerance, ecfg)
  expect_true(h$row$settled)
  expect_equal(h$row$outcome, "FAIL")
  expect_false(any(h$matches$matched))
  # the same miss with times 20 times weaker: the cycle count cannot be settled, so no FAIL
  w <- syn_times(sigma = 0.1, shift_sector = "98", shift = 0.3)
  zw <- syn_entries(w)
  hw <- timing_epoch_holdout(zw$times, zw$entries, w$seeds, 98L, c(6L, 32L), 3.18, tcfg$inj_tolerance, ecfg)
  expect_false(hw$row$settled)
  expect_equal(hw$row$outcome, "INDETERMINATE")
})

test_that("a stacked held-out sector PASSes only on a prediction sharper than the window, else chance is not excluded", {
  s <- syn_times(sigma = 0.0005)
  z <- syn_entries(s, stacked6 = TRUE)
  h <- timing_epoch_holdout(z$times, z$entries, s$seeds, 6L, c(32L, 98L), 3.18, tcfg$inj_tolerance, ecfg)
  expect_equal(h$row$held_entry, "stacked")
  expect_equal(h$row$n_held_times, 1L)
  expect_equal(h$row$outcome, "PASS") # sigma_comb well under 0.001 d: 6 sigma_comb / 0.8 d is under the chance bar
  expect_lte(h$row$chance_p, ecfg$timing_chance_alpha)
  # weak times: the prediction is no sharper than the window, the one epoch matches by chance
  w <- syn_times(sigma = 0.02)
  zw <- syn_entries(w, stacked6 = TRUE)
  hw <- timing_epoch_holdout(zw$times, zw$entries, w$seeds, 6L, c(32L, 98L), 3.18, tcfg$inj_tolerance, ecfg)
  expect_false(hw$row$outcome == "PASS")
  # a held stacked sector with no epoch is INDETERMINATE with the count
  z0 <- z
  z0$times <- z0$times[z0$times$sector != 6L, ]
  h0 <- timing_epoch_holdout(z0$times, z0$entries, s$seeds, 6L, c(32L, 98L), 3.18, tcfg$inj_tolerance, ecfg)
  expect_equal(h0$row$outcome, "INDETERMINATE")
  expect_match(h0$row$reason, "0 entry times in the held-out sector; at least 1 needed")
})

# Placebo times: `n` mid-times drawn uniformly in the windows of sector `sec` of syn_times().
syn_placebo <- function(s, sec, n, seed = 9) {
  d <- s$times[s$times$sector == sec, ][seq_len(n), ]
  withr::with_seed(seed, tibble::tibble(k = d$k, centre = d$centre,
                                        mid = d$centre + stats::runif(n, -tcfg$timing_window_d, tcfg$timing_window_d)))
}

test_that("the negative control is scored when its placebo has enough times, and a noise placebo does not PASS", {
  s <- syn_times()
  z <- syn_entries(s)
  neg <- timing_epoch_negative("flipped", z$times, z$entries, s$seeds, 98L, c(6L, 32L), syn_placebo(s, 98L, 8), 0.005,
                               3.18, tcfg$inj_tolerance, ecfg)
  expect_true(neg$real_ephemeris)
  expect_true(neg$reached)
  expect_false(neg$outcome == "PASS")
  # the control can go red: placebo times that ARE the signal PASS, so the no-PASS result is not vacuous
  sig <- s$times[s$times$sector == 98L, c("k", "centre", "mid")]
  pos <- timing_epoch_negative("flipped", z$times, z$entries, s$seeds, 98L, c(6L, 32L), sig, 0.005,
                               3.18, tcfg$inj_tolerance, ecfg)
  expect_equal(pos$outcome, "PASS")
})

test_that("the check on the negative control PASSes, FAILs or is INDETERMINATE, and the pipeline target stops on FAIL", {
  s <- syn_times()
  z <- syn_entries(s)
  ok <- timing_epoch_negative("flipped", z$times, z$entries, s$seeds, 98L, c(6L, 32L), syn_placebo(s, 98L, 8), 0.005,
                              3.18, tcfg$inj_tolerance, ecfg)
  # too few placebo times (1 for a per_transit sector that needs 2): the real ephemeris exists, the placebo was not scored
  short <- timing_epoch_negative("shifted", z$times, z$entries, s$seeds, 98L, c(6L, 32L), syn_placebo(s, 98L, 1), 0.005,
                                 3.18, tcfg$inj_tolerance, ecfg)
  expect_false(short$reached)
  expect_true(short$real_ephemeris)
  # no real ephemeris (a fitted sector has no entry): nothing to score against
  zn <- z
  zn$entries$entry[1] <- "none"
  none <- timing_epoch_negative("shifted", zn$times, zn$entries, s$seeds, 98L, c(6L, 32L), syn_placebo(s, 98L, 8), 0.005,
                                3.18, tcfg$inj_tolerance, ecfg)
  expect_false(none$real_ephemeris)
  expect_false(none$reached)
  expect_equal(timing_epoch_negative_check(ok)$status, "PASS")
  expect_equal(timing_epoch_negative_check(dplyr::bind_rows(ok, short))$status, "FAIL")
  expect_equal(timing_epoch_negative_check(dplyr::bind_rows(ok, none))$status, "INDETERMINATE")
  expect_equal(timing_epoch_negative_check(dplyr::bind_rows(ok, none, short))$status, "FAIL") # a FAIL is not hidden
  expect_equal(timing_epoch_negative_check(ok[0, ])$status, "INDETERMINATE")
  expect_equal(timing_epoch_negative_check(dplyr::bind_rows(ok, short))$n_reached, 1L)
  expect_error(timing_epoch_assert_negative(dplyr::bind_rows(ok, short)), "not scored")
  expect_equal(timing_epoch_assert_negative(ok), "PASS")
  expect_equal(timing_epoch_assert_negative(dplyr::bind_rows(ok, none)), "INDETERMINATE")
})

test_that("the epoch settings have one home: config.R, in the stages timing_epoch and timing_epoch_prediction", {
  keys <- grep("^epoch_(?!pred_)", names(CONFIG), value = TRUE, perl = TRUE)
  expect_gt(length(keys), 3L)
  expect_setequal(keys, CONFIG_STAGES$timing_epoch)
  expect_setequal(grep("^epoch_pred_", names(CONFIG), value = TRUE), CONFIG_STAGES$timing_epoch_prediction)
  src <- readLines(file.path(project_root, "R", "transit_timing.R"))
  used <- unique(unlist(regmatches(src, gregexpr("cfg\\$epoch_[a-z0-9_]+", src))))
  expect_true(all(sub("^cfg\\$", "", used) %in% keys))
  expect_true(all(keys %in% sub("^cfg\\$", "", used)))
})

test_that("the null share counts how often the gate is cleared with no box injected, at phases off the prediction", {
  lc <- syn_weak(0, seed = 7)
  ks <- 0:5
  cen <- 3 + 3.18 * ks
  # white noise: a stack of weak noise rarely reaches 16 at a free phase
  a <- timing_stack_null_share(lc$time, lc$flux, lc$width, cen, ks, 6e-4, 0.08, lc$sigma, 3.18, ecfg, seed = 3)
  expect_gte(a$null_n, 30L)
  expect_lte(a$null_share, 0.25)
  # the same light curve with a train of dips at another phase (1.5 d after each predicted centre) clears it often there
  other <- syn_lc(start = 1.5, days = 3.18 * 6 + 0.4, mids = cen + 1.5, depth = 2e-3, sd = 8e-4, seed = 7)
  b <- timing_stack_null_share(other$time, other$flux, other$width, cen, ks, 6e-4, 0.08, other$sigma, 3.18, ecfg, seed = 3)
  expect_gt(b$null_share, 0.1)
  expect_gt(b$null_share, a$null_share)
  expect_identical(b, timing_stack_null_share(other$time, other$flux, other$width, cen, ks, 6e-4, 0.08, other$sigma,
                                              3.18, ecfg, seed = 3))
})

test_that("the whole stage runs on synthetic sectors and writes five tables with the settled rule and the placebo scored", {
  s <- syn_times()
  mk <- function(sector, start, days, mids, depth, sd) {
    lc <- syn_lc(start = start, days = days, mids = mids, depth = depth, sd = sd, seed = sector)
    t0 <- s$seeds$t0[s$seeds$sector == sector]
    list(sector = as.integer(sector), time = lc$time, flux = lc$flux, width = lc$width, sigma = lc$sigma,
         spec = tibble::tibble(period = 3.18, power = 1, t0 = t0, duration = 0.08, depth = depth, snr = 5))
  }
  p_true <- s$p_true
  prepared <- list(
    mk(6L, 1468, 22, 1470.3 + p_true * 0:6, 6e-4, 8e-4),
    mk(32L, 2174, 26, numeric(), 6e-4, 8e-4),
    mk(98L, 3995, 51, numeric(), 6e-4, 8e-4)
  )
  # plan 0024's times: Sector 6 with one timed transit, the others with all, in every variant
  base <- s$times
  base$status <- "timed"
  one <- base[!(base$sector == 6L & base$k != 1L), ]
  times <- dplyr::bind_rows(lapply(c("real", "flipped", "shifted"), function(v) {
    d <- if (v == "real") one else base
    # the negative variants hold noise times, uniform in the window (not the signal's)
    if (v != "real") d$mid <- withr::with_seed(77, d$centre + stats::runif(nrow(d), -0.4, 0.4))
    d$variant <- v
    d[, c("variant", "sector", "k", "centre", "status", "mid", "sigma_d")]
  }))
  res <- timing_epoch_run(prepared, times, 3.18, tcfg$inj_tolerance, tcfg,
                          stage_cfg(CONFIG, CONFIG_STAGES$timing_epoch))
  expect_named(res, c("stacks", "ephemeris", "holdout", "matches", "negative"))
  expect_equal(nrow(res$stacks), 9L)
  expect_equal(res$stacks$entry[res$stacks$variant == "real"], c("stacked", "per_transit", "per_transit"))
  expect_equal(res$stacks$stack_status[res$stacks$variant == "real" & res$stacks$sector == 6L], "stacked")
  expect_equal(nrow(res$holdout), 3L)
  expect_equal(nrow(res$negative), 6L)
  expect_true(all(res$negative$real_ephemeris))
  expect_true(all(res$negative$reached))
  expect_equal(timing_epoch_assert_negative(res$negative), "PASS")
  expect_false(any(res$negative$outcome == "PASS"))
  all_fit <- res$ephemeris[res$ephemeris$fit == "all", ]
  expect_true(all_fit$settled)
  # the span of the fitted mid-times is the real one, not the empty range a masked argument gives
  s6 <- res$stacks$mid[res$stacks$variant == "real" & res$stacks$sector == 6L]
  other <- times$mid[times$variant == "real" & times$sector != 6L]
  expect_equal(all_fit$span_d, diff(range(c(s6, other))))
  expect_equal(all_fit$period, p_true, tolerance = 1e-3)
})
