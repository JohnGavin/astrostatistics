testthat::local_edition(3)

# PNG signature (8 bytes)
png_magic <- as.raw(c(0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a))

# The thresholds of the checks, from their one home (config.R).
th <- function() inspect_thresholds(stage_cfg(CONFIG, CONFIG_STAGES$inspect))

# ---- geometry ----------------------------------------------------------------

test_that("nearest_distance is the distance to the closest value, either side", {
  expect_equal(nearest_distance(c(0, 5, 11), c(1, 10)), c(1, 4, 1))
  expect_equal(nearest_distance(c(1, 10), c(1, 10)), c(0, 0))
  # beyond both ends and with no feature at all
  expect_equal(nearest_distance(c(-3, 20), c(1, 10)), c(4, 10))
  expect_equal(nearest_distance(1, numeric()), Inf)
})

test_that("gap_boundaries returns both sides of each gap above the minimum", {
  t <- c(0, 0.01, 0.02, 0.5, 0.51, 0.52, 0.55, 1.5)
  expect_equal(gap_boundaries(t, 0.1), c(0.02, 0.5, 0.55, 1.5))
  expect_equal(gap_boundaries(t, 2), numeric())
  expect_equal(gap_boundaries(1, 0.1), numeric())
})

test_that("segment_bounds drops short segments and expected_edge_share counts edge time", {
  # two segments of 100 and 40 cadences (dt 0.01); the second is dropped
  t <- c(seq(0, 0.99, by = 0.01), seq(5, 5.39, by = 0.01))
  b <- segment_bounds(t, gap_days = 0.5, min_points = 50)
  expect_equal(nrow(b), 1L)
  expect_equal(c(b$start, b$end), c(0, 0.99))
  # a 10-day segment, window 1 d: 2 d of 10 are within the window
  expect_equal(expected_edge_share(tibble::tibble(start = 0, end = 10), 1), 0.2)
  # a segment shorter than twice the window is all near an edge
  expect_equal(expected_edge_share(tibble::tibble(start = 0, end = 1.5), 1), 1)
  expect_true(is.na(expected_edge_share(tibble::tibble(start = 1, end = 1), 1)))
})

test_that("the near-feature test flags excess and not chance, and can say NA", {
  # 6 of 6 events within the window when 20% is expected: p = 0.2^6
  hit <- near_feature_test(rep(0.1, 6), 1, 0.2, 0.05, 2L)
  expect_true(hit$flag)
  expect_equal(hit$p, 0.2^6)
  expect_equal(hit$share, 1)
  # 1 of 6 near is what 20% predicts: no flag
  miss <- near_feature_test(c(0.1, rep(5, 5)), 1, 0.2, 0.05, 2L)
  expect_false(miss$flag)
  # near by chance: 2 of 3 events at an expected 60% is not below 0.05
  chance <- near_feature_test(c(0.1, 0.2, 5), 1, 0.6, 0.05, 2L)
  expect_false(chance$flag)
  # fewer than min_near events near, however small the expectation
  one <- near_feature_test(c(0.1, 5, 5, 5), 1, 0.001, 0.05, 2L)
  expect_false(one$flag)
  # no event with data, or no expectation: NA, never FALSE
  expect_true(is.na(near_feature_test(numeric(), 1, 0.2, 0.05, 2L)$flag))
  expect_true(is.na(near_feature_test(c(0.1, 0.2), 1, NA_real_, 0.05, 2L)$flag))
})

# ---- the folded curve ---------------------------------------------------------

# A flat series with a dip: U (flat bottom) or V (linear to the centre).
fold_fixture <- function(shape = c("U", "V"), duration = 0.12, period = 2) {
  shape <- match.arg(shape)
  time <- seq(0, 40, by = 10 / 1440)
  ph <- fold_phase(time, period, 0)
  flux <- rep(1, length(time))
  inside <- abs(ph) < duration / 2
  flux[inside] <- if (shape == "U") 0.99 else 1 - 0.01 * (1 - abs(ph[inside]) / (duration / 2)) * 2
  list(time = time, flux = flux, period = period, duration = duration)
}

test_that("shape_ratio separates a flat-bottomed dip from a pointed one", {
  u <- fold_fixture("U")
  v <- fold_fixture("V")
  ru <- shape_ratio(u$time, u$flux, 2, 0, 0.12, 0.08)
  rv <- shape_ratio(v$time, v$flux, 2, 0, 0.12, 0.08)
  expect_equal(ru, 1)
  expect_gt(rv, th()$v_ratio)
  # a box narrower than the minimum cannot be judged
  expect_true(is.na(shape_ratio(u$time, u$flux, 2, 0, 0.05, 0.08)))
  # a dip only in the inner half: infinite ratio, not NA
  f <- rep(1, length(u$time))
  f[abs(fold_phase(u$time, 2, 0)) < 0.03] <- 0.99
  expect_equal(shape_ratio(u$time, f, 2, 0, 0.12, 0.08), Inf)
})

test_that("fold_depths finds a secondary only when there is one", {
  u <- fold_fixture("U")
  d <- fold_depths(u$time, u$flux, 2, 0, 0.12)
  expect_equal(d$primary$depth, 0.01)
  expect_equal(d$secondary$depth, 0)
  # add the same dip at phase 0.5: depth equal, windows no longer in the reference
  f <- u$flux
  f[abs(fold_phase(u$time, 2, 1)) < 0.06] <- 0.99
  d2 <- fold_depths(u$time, f, 2, 0, 0.12)
  expect_equal(d2$secondary$depth, 0.01)
  expect_equal(d2$primary$depth, 0.01)
})

# ---- physical plausibility ------------------------------------------------------

test_that("the central transit duration and implied radius follow their formulas", {
  # R = 1, M = 1, P = one year: 13 hours
  expect_equal(central_duration_d(365.25, 1), 13 / 24)
  # eight times the period doubles it
  expect_equal(central_duration_d(8 * 365.25, 1), 2 * 13 / 24)
  expect_true(is.na(central_duration_d(1, NA_real_)))
  expect_true(is.na(central_duration_d(-1, 1)))
  # a 1% dip on a solar-radius star is 0.1 R_sun, about one Jupiter radius
  expect_equal(implied_radius_rjup(1, 0.01), 0.1 / RJUP_IN_RSUN)
  expect_gt(implied_radius_rjup(1, 0.01), 0.95)
  expect_lt(implied_radius_rjup(1, 0.01), 1.0)
  expect_true(is.na(implied_radius_rjup(NA_real_, 0.01)))
  expect_true(is.na(implied_radius_rjup(1, -0.01)))
})

# ---- the events ---------------------------------------------------------------------

ev_fixture <- function(depth, snr, n_in = 10L, time = seq(0, by = 2, length.out = length(depth))) {
  tibble::tibble(time = time, depth = depth, n_in = as.integer(n_in), snr = snr)
}

test_that("event_consistency: equal depths agree, one missing dip does not", {
  ok <- event_consistency(ev_fixture(rep(0.01, 5), rep(10, 5)))
  expect_equal(ok$n, 5L)
  expect_gt(ok$chisq_p, 0.99)
  expect_equal(ok$top_share, 0.2)
  # the same, with one event that shows no dip (negative depth): rejected
  bad <- event_consistency(ev_fixture(c(rep(0.01, 4), -0.01), rep(10, 5)))
  expect_lt(bad$chisq_p, 1e-6)
  # one event carrying almost all the SNR is reported
  dom <- event_consistency(ev_fixture(c(0.01, 0.01, 0.01), c(30, 3, 3)))
  expect_gt(dom$top_share, 0.9)
  # events without data are ignored; one usable event gives no p-value
  one <- event_consistency(ev_fixture(c(0.01, NA), c(10, NA), n_in = c(10, 0)))
  expect_equal(one$n, 1L)
  expect_true(is.na(one$chisq_p))
  expect_equal(event_consistency(ev_fixture(NA_real_, NA_real_, n_in = 0L))$n, 0L)
})

test_that("odd_even_from_events: equal parities give about zero, unequal a large value", {
  t <- seq(0, by = 2, length.out = 8) # t0 = 0, period 2: k = 0..7
  same <- odd_even_from_events(ev_fixture(rep(0.01, 8), rep(10, 8), time = t), 2, 0)
  expect_equal(same, 0)
  d <- rep(0.01, 8)
  d[c(2, 4, 6, 8)] <- 0.02 # k odd
  diff <- odd_even_from_events(ev_fixture(d, rep(10, 8), time = t), 2, 0)
  expect_gt(abs(diff), 5)
  # only one parity has data: NA
  expect_true(is.na(odd_even_from_events(ev_fixture(rep(0.01, 3), rep(10, 3),
                                                    time = c(0, 4, 8)), 2, 0)))
})

# ---- other stars and the flipped search ---------------------------------------------------

test_that("shared_signal_stars needs the period AND the event times, and the null shows chance", {
  ours <- c(10, 12.5, 15, 17.5)
  P <- 2.5
  signals <- tibble::tibble(tic_id = c(1, 2, 3, 4), rank = 1L,
                            period = c(2.5, 2.51, 5, 2.5))
  events <- tibble::tibble(
    tic_id = c(1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 4),
    rank = 1L,
    time = c(10, 12.5, 15, 17.5, 10.05, 12.55, 15.05, 17.55, 10, 15, 11)
  )
  got <- shared_signal_stars(ours, P, 0.08, signals, events, self_tic = 9,
                             period_tol = 0.01, share_min = 0.5, share_min_events = 2L)
  # star 1 and 2 match (2 within 0.1 d and 0.4% in period); 3 has another
  # period; 4 has the period but its event is 1 d from ours (no match)
  expect_equal(sort(got), c(1, 2))
  # shifted by half a period nothing is shared
  none <- shared_signal_stars(ours + P / 2, P, 0.08, signals, events, self_tic = 9,
                              period_tol = 0.01, share_min = 0.5, share_min_events = 2L)
  expect_length(none, 0L)
  # a star never shares with itself
  self <- shared_signal_stars(ours, P, 0.08, signals, events, self_tic = 1,
                              period_tol = 0.01, share_min = 0.5, share_min_events = 2L)
  expect_equal(self, 2)
  expect_length(shared_signal_stars(numeric(), P, 0.08, signals, events, 9,
                                    0.01, 0.5, 2L), 0L)
})

test_that("flipped_match_snr matches the period or its half or double, else NA", {
  fl <- tibble::tibble(period = c(3.0, 6.02, 1.0), snr = c(10, 20, 30))
  expect_equal(flipped_match_snr(fl, 3.0, 0.01), 20) # 3.0 itself (10) and 2x (20): max
  expect_equal(flipped_match_snr(fl, 20.0, 0.01), NA_real_)
  expect_equal(flipped_match_snr(fl, 2.0, 0.01), 30) # 1.0 is half of 2.0
  expect_true(is.na(flipped_match_snr(fl[0, ], 3.0, 0.01)))
})

# ---- the verdict rule --------------------------------------------------------------------

rule_row <- function(...) {
  base <- list(S1_edge = FALSE, S2_gap = FALSE, S3_other_stars = FALSE,
               S4_flipped = FALSE, E1_odd_even = FALSE, E2_secondary = FALSE,
               E3_v_shape = FALSE, E4_too_large = FALSE, P1_repeats = TRUE,
               P2_depths_agree = TRUE, P3_not_v = TRUE, P4_duration = TRUE,
               P5_size = TRUE)
  over <- list(...)
  base[names(over)] <- over
  tibble::as_tibble(base)
}

test_that("the rule applies its classes in the order of the plan", {
  expect_equal(inspect_rule_verdict(rule_row()), "planet-like")
  for (s in c("S1_edge", "S2_gap", "S3_other_stars", "S4_flipped")) {
    expect_equal(inspect_rule_verdict(do.call(rule_row, setNames(list(TRUE), s))),
                 "systematic")
  }
  for (e in c("E1_odd_even", "E2_secondary", "E3_v_shape", "E4_too_large")) {
    expect_equal(inspect_rule_verdict(do.call(rule_row, setNames(list(TRUE), e))),
                 "eclipsing-binary-like")
  }
  # systematic outranks eclipsing-binary-like
  expect_equal(inspect_rule_verdict(rule_row(S4_flipped = TRUE, E1_odd_even = TRUE)),
               "systematic")
  # any failed planet requirement is inconclusive, and so is an NA one
  for (p in c("P1_repeats", "P2_depths_agree", "P3_not_v", "P4_duration", "P5_size")) {
    expect_equal(inspect_rule_verdict(do.call(rule_row, setNames(list(FALSE), p))),
                 "inconclusive")
    expect_equal(inspect_rule_verdict(do.call(rule_row, setNames(list(NA), p))),
                 "inconclusive")
  }
  # NA in a flag never counts as TRUE
  expect_equal(inspect_rule_verdict(rule_row(S1_edge = NA, E1_odd_even = NA)),
               "planet-like")
})

test_that("the recommendation follows the counts written in the plan", {
  four_real <- c(rep("planet-like", 2), rep("eclipsing-binary-like", 2),
                 "systematic", "inconclusive")
  r <- inspect_recommendation(four_real)
  expect_equal(r$recommended_min_events, 2L)
  expect_equal(r$n_astrophysical, 4L)
  five_sys <- c(rep("systematic", 5), "inconclusive")
  r2 <- inspect_recommendation(five_sys)
  expect_equal(r2$recommended_min_events, 1L)
  expect_match(r2$reason, "systematic")
  # three of each kind settle nothing
  r3 <- inspect_recommendation(c(rep("planet-like", 3), rep("systematic", 3)))
  expect_equal(r3$recommended_min_events, 1L)
  expect_match(r3$reason, "do not settle")
})

# ---- the list of stars ------------------------------------------------------------------------

test_that("candidates are the best PASSING signal per star inside the cutoff band", {
  vs <- tibble::tibble(
    tic_id = c(1, 1, 2, 2, 3, 4, 5),
    rank = c(1L, 2L, 1L, 2L, 1L, 1L, 1L),
    period = 1, t0 = 0, duration = 0.1,
    snr = c(48, 45, 60, 42, 41, 39, 51),
    n_events_data = c(1L, 5L, 9L, 4L, 3L, 9L, 9L)
  )
  # star 1: rank 1 fails (1 event), rank 2 passes at 45; star 2: best passing is
  # 60 (above the baseline 52, so out); star 3: 41 in the band; star 4: 39 is
  # below the vetted cutoff 40; star 5: 51 in the band
  got <- inspect_candidates(vs, 2L, vetted_cutoff = 40, baseline_cutoff = 52)
  expect_equal(got$tic_id, c(5, 1, 3))
  expect_equal(got$rank, c(1L, 2L, 1L))
  # the band is open at the bottom and closed at the top
  edge <- tibble::tibble(tic_id = 1:2, rank = 1L, period = 1, t0 = 0,
                         duration = 0.1, snr = c(40, 52), n_events_data = 5L)
  expect_equal(inspect_candidates(edge, 2L, 40, 52)$tic_id, 2L)
  # ties on SNR: the lowest rank
  tie <- tibble::tibble(tic_id = 1, rank = 1:2, period = 1, t0 = 0, duration = 0.1,
                        snr = 45, n_events_data = 5L)
  expect_equal(inspect_passing_signal(tie, 2L)$rank, 1L)
})

# ---- one star, end to end -------------------------------------------------------------------------

# A synthetic star: 3.18-d box dips of 2000 ppm in white noise (the shared
# helper), one segment, a solar-radius star, no other stars, no flipped peaks.
synthetic_inp <- function(depth = 2e-3, radius = 1, camera = 1L) {
  lc <- synthetic_lc(period = 3.18, depth = depth, seed = 7, sd = 1e-3,
                     t0 = 3989.0, duration = 0.08)
  ev <- transit_events(lc$time, lc$flux, 3.18, 3989.0, 0.08)
  list(
    star = data.frame(tic_id = 99, camera = camera, ccd = 2L, tessmag = 10,
                      radius = radius, teff = 5800),
    signal = data.frame(tic_id = 99, rank = 1L, period = 3.18, t0 = 3989.0,
                        duration = 0.08, snr = 20, depth = depth,
                        odd_even_sigma = NA_real_, n_events_data = sum(ev$n_in > 0)),
    events = ev,
    binned = tibble::tibble(time = lc$time, flux = lc$flux, err = lc$err),
    cad_time = lc$time,
    bounds = tibble::tibble(segment = 1L, start = min(lc$time), end = max(lc$time)),
    flipped = tibble::tibble(tic_id = numeric(), rank = integer(),
                             period = numeric(), snr = numeric()),
    stars = data.frame(tic_id = 99, camera = camera, ccd = 2L),
    signals = tibble::tibble(tic_id = numeric(), rank = integer(), period = numeric()),
    events_all = tibble::tibble(tic_id = numeric(), rank = integer(), time = numeric())
  )
}

test_that("a clean periodic box dip on a solar-radius star comes out planet-like", {
  row <- inspect_star_checks(synthetic_inp(), th())
  expect_equal(row$rule_verdict, "planet-like")
  expect_true(row$P1_repeats && row$P2_depths_agree && row$P3_not_v &&
                row$P4_duration && row$P5_size)
  expect_false(isTRUE(row$S1_edge) || isTRUE(row$S3_other_stars) ||
                 isTRUE(row$S4_flipped) || isTRUE(row$E4_too_large))
  expect_snapshot(print(data.frame(
    check = names(row),
    value = vapply(row, function(x) {
      if (is.numeric(x)) format(signif(x, 3)) else format(x)
    }, character(1)),
    row.names = NULL
  )))
})

test_that("each class can be provoked on the synthetic star", {
  # a giant: the same dip implies a larger body (E4) and a longer expected duration
  big <- inspect_star_checks(synthetic_inp(depth = 0.2, radius = 3), th())
  expect_true(big$E4_too_large)
  expect_equal(big$rule_verdict, "eclipsing-binary-like")
  # no stellar radius: cannot be planet-like
  noradius <- inspect_star_checks(synthetic_inp(radius = NA_real_), th())
  expect_true(is.na(noradius$P4_duration))
  expect_equal(noradius$rule_verdict, "inconclusive")
  # the flipped search finds the same period with a similar SNR: systematic
  inp <- synthetic_inp()
  inp$flipped <- tibble::tibble(tic_id = 99, rank = 1L, period = 3.181, snr = 15)
  flipped <- inspect_star_checks(inp, th())
  expect_true(flipped$S4_flipped)
  expect_equal(flipped$rule_verdict, "systematic")
  # ... and a weak flipped peak at that period does not
  inp$flipped$snr <- 2
  expect_false(inspect_star_checks(inp, th())$S4_flipped)
  # three other stars on the same camera with the same period and event times
  inp3 <- synthetic_inp()
  ev <- inp3$events[inp3$events$n_in > 0, ]
  inp3$signals <- tibble::tibble(tic_id = 101:103, rank = 1L, period = 3.18)
  inp3$events_all <- tibble::tibble(tic_id = rep(101:103, each = nrow(ev)),
                                    rank = 1L, time = rep(ev$time, 3))
  inp3$stars <- data.frame(tic_id = c(99, 101:103), camera = 1L, ccd = 1:4)
  shared <- inspect_star_checks(inp3, th())
  expect_equal(shared$shared_same_camera, 3L)
  expect_equal(shared$shared_null_same_camera, 0L)
  expect_true(shared$S3_other_stars)
  # the same three stars on another camera: not counted
  inp3$stars$camera <- c(1L, 2L, 2L, 2L)
  expect_false(inspect_star_checks(inp3, th())$S3_other_stars)
})

test_that("events piled at a segment edge are flagged and spread ones are not", {
  inp <- synthetic_inp()
  # when every segment is shorter than twice the window the expectation is 1:
  # near an edge is then no evidence
  expect_equal(near_feature_test(rep(0.1, 4), 1, 1, 0.05, 2L)$p, 1)
  expect_false(near_feature_test(rep(0.1, 4), 1, 1, 0.05, 2L)$flag)
  # segments that start and end on events (three periods long): 2 of 4 events
  # sit on an edge against about 20% expected
  tt <- inp$events$time
  starts <- tt[seq(1, 17, by = 4)]
  edgy <- inp
  edgy$bounds <- tibble::tibble(segment = 1:5, start = starts, end = starts + 3 * 3.18)
  r <- inspect_star_checks(edgy, th())
  expect_true(r$S1_edge)
  expect_gte(r$near_edge_share, 0.5)
  expect_lt(r$near_edge_expected, 0.3)
  # the unedged star is not flagged (one segment, the events spread over it)
  expect_false(isTRUE(inspect_star_checks(inp, th())$S1_edge))
})

# ---- preparation and figures ------------------------------------------------------------------

prep_cfg <- list(bin_minutes = 10, seg_gap_days = 0.5, seg_min_points = 720L,
                 seg_edge_trim_days = 0.35)

test_that("inspect_prepare keeps what the search kept and reports what it removed", {
  dt <- 200 / 86400
  t1 <- seq(0, 3, by = dt) # one long segment
  t2 <- 4 + seq(0, 0.5, by = dt) # a short segment after a 1-day gap: dropped
  cad <- data.frame(time = c(t1, t2), flux = 1, flux_err = 1e-3)
  p <- inspect_prepare(cad, prep_cfg)
  expect_equal(nrow(p$bounds), 1L)
  expect_equal(c(p$bounds$start, p$bounds$end), c(0, 3))
  expect_equal(length(p$dropped), length(t2))
  expect_equal(nrow(p$raw), length(t1))
  # the trim removes the cadences closer than 0.35 d to either end
  expect_equal(sum(p$raw$trimmed), sum(t1 < 0.35 | t1 > 3 - 0.35))
  expect_gte(min(p$binned$time), 0.35 - 10 / 1440)
  expect_lte(max(p$binned$time), 3 - 0.35 + 10 / 1440)
  # it is the very light curve the search prepares
  expect_equal(p$binned, prepare_binned(cad, 10, 0.5, 720L, 0.35))
})

test_that("the figures are written, with and without data in the events", {
  dt <- 200 / 86400
  t <- c(seq(0, 6, by = dt), seq(7, 9, by = dt)) # a 1-day gap swallows events
  set.seed(3)
  cad <- data.frame(time = t, flux = 1 + rnorm(length(t), 0, 1e-3), flux_err = 1e-3)
  prep <- inspect_prepare(cad, prep_cfg)
  b <- prep$binned
  ev <- transit_events(b$time, b$flux, 1.4, 0.7, 0.08)
  inp <- list(
    star = data.frame(tic_id = 1, camera = 1L, ccd = 1L, tessmag = 10, radius = 1, teff = 5800),
    signal = data.frame(tic_id = 1, rank = 1L, period = 1.4, t0 = 0.7, duration = 0.08,
                        snr = 10, depth = 1e-3, odd_even_sigma = 0.5, n_events_data = 3L),
    events = ev, binned = b,
    flipped = tibble::tibble(tic_id = 1, rank = 1L, period = 1.4, snr = 5)
  )
  a <- tempfile(fileext = ".png")
  e <- tempfile(fileext = ".png")
  withr::defer(unlink(c(a, e)))
  inspect_plot_overview(inp, prep, flagged = c(2.1, 2.2), file = a)
  inspect_plot_events(inp, prep, flagged = c(2.1, 2.2), file = e)
  expect_gt(file.size(a), 5000)
  expect_gt(file.size(e), 5000)
  expect_equal(readBin(a, "raw", 8), png_magic)
  expect_equal(readBin(e, "raw", 8), png_magic)
  # an event panel with no data at all does not break the axis limits
  expect_equal(inspect_ylim(numeric(), c(0.9, 1)), c(0.9 - 0.008, 1 + 0.008))
})

test_that("the figure device writes a valid PNG of the requested size", {
  png <- tempfile(fileext = ".png")
  withr::defer(unlink(png))
  inspect_png_open(png, width = 4, height = 3)
  graphics::plot(1:3)
  grDevices::dev.off()
  hdr <- readBin(png, "raw", 24)
  expect_equal(hdr[1:8], png_magic)
  # IHDR width and height are big-endian 32-bit integers at bytes 17-24
  dims <- readBin(hdr[17:24], "integer", n = 2, size = 4, endian = "big")
  expect_equal(dims, c(4L, 3L) * as.integer(INSPECT_PNG_DPI))
  # the check can fail: a PDF is not a PNG
  pdf <- tempfile(fileext = ".pdf")
  withr::defer(unlink(pdf))
  grDevices::pdf(pdf, width = 4, height = 3)
  graphics::plot(1:3)
  grDevices::dev.off()
  expect_false(identical(readBin(pdf, "raw", 8), png_magic))
})

# ---- the recorded results -----------------------------------------------------------------

test_that("the verdict sentence counts every class", {
  v <- c("systematic", "systematic", "planet-like", "inconclusive")
  expect_equal(inspect_verdict_sentence(v),
               "Of 4 stars: 2 systematic, 0 eclipsing-binary-like, 1 planet-like, 1 inconclusive.")
})

test_that("the recorded verdicts are the rule's and each reason cites a check and a panel", {
  checks <- utils::read.csv(file.path(project_root, "plans", "inspect_six_checks.csv"))
  verdicts <- utils::read.csv(file.path(project_root, "plans", "inspect_six_verdicts.csv"),
                              stringsAsFactors = FALSE)
  expect_setequal(verdicts$tic_id, checks$tic_id)
  expect_true(all(verdicts$verdict %in% INSPECT_VERDICTS))
  # the rule applied again to the stored flags gives the stored rule verdict ...
  expect_equal(inspect_rule_verdict(checks), checks$rule_verdict)
  # ... and the recorded verdict is that one, star by star
  expect_equal(verdicts$verdict[match(checks$tic_id, verdicts$tic_id)], checks$rule_verdict)
  expect_true(all(grepl("\\b[SEP][1-5]_[a-z_]+", verdicts$reasons)))
  expect_true(all(grepl("[Pp]anel|figure", verdicts$reasons)))
  # the recommendation is computed from them, never typed
  expect_equal(inspect_recommendation(verdicts$verdict)$n_stars, nrow(verdicts))
})
