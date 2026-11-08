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
