# By-eye check of the stars that `min_events = 2` would add
# (plans/0014-inspect-six.md, EXPLORATORY). Pure functions over data frames:
# the criteria below are the ones written in the plan before any plot was made.
# scripts/inspect_stars.R reads the stored tables and writes the CSVs and PNGs.

# The thresholds of the plan are in config.R (the `inspect_*` keys, stage group
# `inspect`), their one home; the checks take them as an argument `cfg`:
# inspect_thresholds(stage_cfg(CONFIG, CONFIG_STAGES$inspect)), or in a targets
# stage the cfg_inspect target through the same function. Not CONFIG here: no
# function in R/ may read it (tests/testthat/test-config-deps.R).
INSPECT_THRESHOLD_NAMES <- c(
  "edge_window_d", "gap_window_d", "gap_min_d", "binom_alpha", "min_near",
  "period_tol", "share_min", "share_min_events", "same_camera_min",
  "null_excess_min", "flipped_snr_frac", "odd_even_sigma", "secondary_sigma",
  "secondary_frac", "secondary_min_bins", "shape_min_duration_d", "v_ratio",
  "u_ratio", "rjup_max", "chisq_alpha", "top_share_max", "duration_factor",
  "min_events_planet"
)

# The `inspect_*` settings of a config list with the prefix removed, in the
# names the checks use. Fails when a threshold is missing (a missing one would
# otherwise be NULL and turn a check into an NA without a word).
inspect_thresholds <- function(cfg) {
  keys <- names(cfg)[startsWith(names(cfg), "inspect_")]
  out <- stats::setNames(cfg[keys], sub("^inspect_", "", keys))
  absent <- setdiff(INSPECT_THRESHOLD_NAMES, names(out))
  if (length(absent) > 0L) {
    cli::cli_abort(c(
      "x" = "Missing inspect threshold{?s}: {absent}.",
      "i" = "They live in config.R as inspect_* (stage group `inspect`)."
    ))
  }
  out
}

# R/followup.R and R/glossary.R read the planet-size limit and the duration
# factor as INSPECT$rjup_max and INSPECT$duration_factor. They are the same
# two values as inspect_rjup_max and inspect_duration_factor, derived here, not
# a second home; only those two, so that editing any other threshold does not
# outdate the follow-up targets.
INSPECT <- list(
  rjup_max = CONFIG$inspect_rjup_max,
  duration_factor = CONFIG$inspect_duration_factor
)

# RJUP_IN_RSUN (Jupiter radii in solar radii) is derived from the IAU 2015
# nominal radii in R/followup.R, where the other solar constants live.

# ---- the list of stars ----------------------------------------------------

# Per star, the signal (rank 1 to 3) with at least `min_events` events with
# data and the largest SNR (ties: lowest rank). `vet_signals`: tic_id, rank,
# period, t0, duration, snr, n_events_data.
inspect_passing_signal <- function(vet_signals, min_events) {
  pass <- vet_signals[!is.na(vet_signals$n_events_data) &
                        vet_signals$n_events_data >= min_events &
                        is.finite(vet_signals$snr), , drop = FALSE]
  pass <- pass[order(pass$tic_id, -pass$snr, pass$rank), , drop = FALSE]
  tibble::as_tibble(pass[!duplicated(pass$tic_id), , drop = FALSE])
}

# The stars whose best passing SNR is in (vetted_cutoff, baseline_cutoff]:
# above the cutoff that the rule would set, not above the one in force.
inspect_candidates <- function(vet_signals, min_events, vetted_cutoff,
                               baseline_cutoff) {
  best <- inspect_passing_signal(vet_signals, min_events)
  best <- best[best$snr > vetted_cutoff & best$snr <= baseline_cutoff, ,
               drop = FALSE]
  best[order(-best$snr), ]
}

# ---- geometry helpers -----------------------------------------------------

# Start and end of each kept segment BEFORE the edge trim: segments of the
# sorted `time` split at gaps longer than `gap_days`, those with fewer than
# `min_points` cadences dropped (as normalise_lc() does).
segment_bounds <- function(time, gap_days, min_points) {
  seg <- segment_ids(time, gap_days)
  n <- tabulate(seg)
  keep <- which(n >= min_points)
  tibble::tibble(
    segment = keep,
    start = as.numeric(tapply(time, seg, min))[keep],
    end = as.numeric(tapply(time, seg, max))[keep]
  )
}

# Distance from each x to the nearest value of `y` (Inf when y is empty).
nearest_distance <- function(x, y) {
  if (length(y) == 0L) {
    return(rep(Inf, length(x)))
  }
  y <- sort(y)
  i <- findInterval(x, y)
  lo <- ifelse(i >= 1L, abs(x - y[pmax(i, 1L)]), Inf)
  hi <- ifelse(i < length(y), abs(y[pmin(i + 1L, length(y))] - x), Inf)
  pmin(lo, hi)
}

# Boundaries (both sides) of every gap in the sorted kept cadence times that is
# longer than `min_gap_d`.
gap_boundaries <- function(time, min_gap_d) {
  if (length(time) < 2L) {
    return(numeric())
  }
  d <- diff(time)
  i <- which(d > min_gap_d)
  sort(unique(c(time[i], time[i + 1L])))
}

# Share of the segment time that lies within `window` of a segment edge: the
# share of near-edge events expected at random phase.
expected_edge_share <- function(bounds, window) {
  len <- bounds$end - bounds$start
  if (length(len) == 0L || sum(len) <= 0) {
    return(NA_real_)
  }
  sum(pmin(len, 2 * window)) / sum(len)
}

# One-sided binomial probability of `x` or more successes in `n` trials at
# probability `p`. NA when it cannot be computed.
binom_tail <- function(x, n, p) {
  if (is.na(p) || n < 1L || x < 1L) {
    return(NA_real_)
  }
  stats::pbinom(x - 1L, n, p, lower.tail = FALSE)
}

# Near-feature test shared by S1 (segment edges) and S2 (gap boundaries).
# `dist`: distance of each event with data to the feature; `expected`: the
# share expected at random phase. Returns n_near, share, p and the flag
# (NA when there is no event with data or no expectation).
near_feature_test <- function(dist, window, expected, alpha, min_near) {
  n <- length(dist)
  x <- sum(dist <= window)
  p <- binom_tail(x, n, expected)
  list(
    n_near = x, share = if (n > 0L) x / n else NA_real_, expected = expected,
    p = p, flag = if (is.na(p)) NA else x >= min_near && p < alpha
  )
}

# ---- folded light curve ---------------------------------------------------

# Phase (days from the nearest transit centre, in [-P/2, P/2)).
fold_phase <- function(time, period, t0) {
  ((time - t0 + period / 2) %% period) - period / 2
}

# Depth (reference minus mean flux) of the points whose phase from `centre` is
# inside `half` days, with its error (robust scatter of the out-of-window
# points over sqrt(n)). reference: median of the points outside `exclude`
# (a logical vector, the windows to leave out of the reference).
window_depth <- function(flux, in_window, exclude) {
  ref <- stats::median(flux[!exclude])
  n <- sum(in_window)
  if (n == 0L || !is.finite(ref)) {
    return(list(depth = NA_real_, err = NA_real_, n = n))
  }
  list(depth = ref - mean(flux[in_window]),
       err = robust_sd(flux[!exclude]) / sqrt(n), n = n)
}

# Primary and secondary depth of a folded binned light curve.
fold_depths <- function(time, flux, period, t0, duration) {
  ph <- fold_phase(time, period, t0)
  ph2 <- fold_phase(time, period, t0 + period / 2)
  prim <- abs(ph) < duration / 2
  sec <- abs(ph2) < duration / 2
  excl <- prim | sec
  list(primary = window_depth(flux, prim, excl),
       secondary = window_depth(flux, sec, excl))
}

# Inner-half over outer-half depth of the box (E3, P3). NA unless the box is at
# least `min_duration` days wide; Inf when the outer half has no dip but the
# inner has.
shape_ratio <- function(time, flux, period, t0, duration, min_duration) {
  if (!is.finite(duration) || duration < min_duration) {
    return(NA_real_)
  }
  ph <- abs(fold_phase(time, period, t0))
  prim <- ph < duration / 2
  inner <- ph < duration / 4
  outer <- prim & !inner
  if (sum(inner) == 0L || sum(outer) == 0L) {
    return(NA_real_)
  }
  ref <- stats::median(flux[!prim])
  d_in <- ref - mean(flux[inner])
  d_out <- ref - mean(flux[outer])
  if (!is.finite(d_in) || !is.finite(d_out)) {
    return(NA_real_)
  }
  if (d_out <= 0) {
    return(if (d_in > 0) Inf else NA_real_)
  }
  d_in / d_out
}

# ---- physical plausibility ------------------------------------------------

# Radius of the body that would produce `depth`, in Jupiter radii (NA without a
# stellar radius in solar radii).
implied_radius_rjup <- function(radius_rsun, depth) {
  if (!is.finite(radius_rsun) || radius_rsun <= 0 || !is.finite(depth) || depth < 0) {
    return(NA_real_)
  }
  radius_rsun * sqrt(depth) / RJUP_IN_RSUN
}

# Duration (days) of a central transit: 13 h (P / 365.25 d)^(1/3) R M^(-1/3),
# with the crude mass M = R^0.8 (solar units). Rough; unreliable for giants.
central_duration_d <- function(period, radius_rsun) {
  if (!is.finite(radius_rsun) || radius_rsun <= 0 || !is.finite(period) || period <= 0) {
    return(NA_real_)
  }
  (13 / 24) * (period / 365.25)^(1 / 3) * radius_rsun * (radius_rsun^0.8)^(-1 / 3)
}

# ---- per-event consistency ------------------------------------------------

# Depth agreement and dominance over the events with data. `events`: depth,
# n_in, snr. Error of an event = |depth / snr|. Events that show no dip count
# against agreement. chisq_p: NA below 2 usable events.
event_consistency <- function(events) {
  ev <- events[!is.na(events$n_in) & events$n_in > 0 & is.finite(events$snr) &
                 events$snr != 0 & is.finite(events$depth), , drop = FALSE]
  if (nrow(ev) == 0L) {
    return(list(n = 0L, chisq_p = NA_real_, top_share = NA_real_))
  }
  err <- abs(ev$depth / ev$snr)
  w <- 1 / err^2
  mean_d <- sum(w * ev$depth) / sum(w)
  chisq <- sum(((ev$depth - mean_d) / err)^2)
  list(
    n = nrow(ev),
    chisq_p = if (nrow(ev) >= 2L) stats::pchisq(chisq, nrow(ev) - 1L, lower.tail = FALSE) else NA_real_,
    top_share = max(ev$snr^2) / sum(ev$snr^2)
  )
}

# Odd minus even event depth in combined error, from the events table (the
# fallback of E1). NA unless both parities have an event with data.
odd_even_from_events <- function(events, period, t0) {
  ev <- events[!is.na(events$n_in) & events$n_in > 0 & is.finite(events$snr) &
                 events$snr != 0 & is.finite(events$depth), , drop = FALSE]
  if (nrow(ev) == 0L) {
    return(NA_real_)
  }
  odd <- round((ev$time - t0) / period) %% 2 == 1
  if (!any(odd) || all(odd)) {
    return(NA_real_)
  }
  err <- abs(ev$depth / ev$snr)
  w <- 1 / err^2
  m <- function(s) sum(w[s] * ev$depth[s]) / sum(w[s])
  se <- function(s) sqrt(1 / sum(w[s]))
  (m(odd) - m(!odd)) / sqrt(se(odd)^2 + se(!odd)^2)
}

# ---- other stars and the flipped search ----------------------------------

# Stars that share a signal with this one. `signals`: tic_id, rank, period for
# the other stars; `events`: tic_id, rank, time for their events with data.
# `our_times`: this star's event centres with data. A star shares it when one
# of its signals has a period within `period_tol` of `period` and, for at least
# `share_min` of our events (and `share_min_events`), an event centre within
# `max(duration, 0.1)` days. Returns the sharing tic ids.
shared_signal_stars <- function(our_times, period, duration, signals, events,
                                self_tic, period_tol, share_min,
                                share_min_events) {
  if (length(our_times) == 0L) {
    return(numeric())
  }
  cand <- signals[signals$tic_id != self_tic &
                    abs(signals$period / period - 1) <= period_tol, , drop = FALSE]
  if (nrow(cand) == 0L) {
    return(numeric())
  }
  tol <- max(duration, 0.1)
  hit <- vapply(seq_len(nrow(cand)), function(i) {
    ev <- events$time[events$tic_id == cand$tic_id[i] & events$rank == cand$rank[i]]
    if (length(ev) == 0L) {
      return(FALSE)
    }
    matched <- sum(nearest_distance(our_times, ev) <= tol)
    matched >= share_min_events && matched >= share_min * length(our_times)
  }, logical(1))
  unique(cand$tic_id[hit])
}

# S4: the strongest flipped peak whose period is within `period_tol` of the
# real period or of half or double of it. NA when there is none.
flipped_match_snr <- function(flipped, period, period_tol) {
  if (nrow(flipped) == 0L) {
    return(NA_real_)
  }
  ok <- Reduce(`|`, lapply(c(1, 0.5, 2), function(f) {
    abs(flipped$period / (f * period) - 1) <= period_tol
  }))
  if (!any(ok)) {
    return(NA_real_)
  }
  max(flipped$snr[ok])
}

# ---- one star's checks ----------------------------------------------------

# cfg: inspect_thresholds(...) (the thresholds of config.R).
# inp: list(
#   star      one-row data frame: tic_id, camera, ccd, tessmag, radius, teff
#   signal    one-row data frame: rank, period, t0, duration, snr, depth,
#             odd_even_sigma, n_events_data
#   events    that signal's events: time, depth, n_in, snr
#   binned    the prepared binned light curve: time, flux
#   cad_time  sorted times of the star's kept cadences
#   bounds    segment_bounds() of those times
#   flipped   the star's flipped_signals rows: period, snr
#   stars     all stars (tic_id, camera, ccd, search_status)
#   signals   all other-star signals (tic_id, rank, period)
#   events_all  all events with data (tic_id, rank, time)
# )
inspect_star_checks <- function(inp, cfg) {
  absent <- setdiff(INSPECT_THRESHOLD_NAMES, names(cfg))
  if (length(absent) > 0L) {
    cli::cli_abort(c(
      "x" = "inspect_star_checks() lacks threshold{?s}: {absent}.",
      "i" = "Pass inspect_thresholds(cfg_inspect)."
    ))
  }
  sig <- inp$signal
  P <- sig$period
  D <- sig$duration
  t0 <- sig$t0
  ev <- inp$events
  with_data <- ev[!is.na(ev$n_in) & ev$n_in > 0, , drop = FALSE]
  tc <- with_data$time

  # S1 and S2
  s1 <- near_feature_test(
    nearest_distance(tc, c(inp$bounds$start, inp$bounds$end)),
    cfg$edge_window_d, expected_edge_share(inp$bounds, cfg$edge_window_d),
    cfg$binom_alpha, cfg$min_near
  )
  gaps <- gap_boundaries(inp$cad_time, cfg$gap_min_d)
  exp_gap <- if (length(inp$cad_time) > 0L) {
    mean(nearest_distance(inp$cad_time, gaps) <= cfg$gap_window_d)
  } else {
    NA_real_
  }
  s2 <- near_feature_test(nearest_distance(tc, gaps), cfg$gap_window_d, exp_gap,
                          cfg$binom_alpha, cfg$min_near)

  # S3
  others <- inp$signals
  evs <- inp$events_all
  stars <- inp$stars
  sharing <- function(times) {
    shared_signal_stars(times, P, D, others, evs, inp$star$tic_id,
                        cfg$period_tol, cfg$share_min, cfg$share_min_events)
  }
  cam_of <- function(tics) stars$camera[match(tics, stars$tic_id)]
  ccd_of <- function(tics) stars$ccd[match(tics, stars$tic_id)]
  real <- sharing(tc)
  null <- sharing(tc + P / 2)
  same_cam <- sum(cam_of(real) %in% inp$star$camera)
  null_cam <- sum(cam_of(null) %in% inp$star$camera)
  s3 <- same_cam >= cfg$same_camera_min && same_cam - null_cam >= cfg$null_excess_min

  # S4
  fm <- flipped_match_snr(inp$flipped, P, cfg$period_tol)
  s4 <- if (is.na(fm)) FALSE else fm >= cfg$flipped_snr_frac * sig$snr
  f1 <- inp$flipped[which.min(inp$flipped$rank), , drop = FALSE]
  f1_snr <- if (nrow(f1) > 0L) f1$snr else NA_real_
  f1_period <- if (nrow(f1) > 0L) f1$period else NA_real_

  # E1 to E4
  oe_events <- odd_even_from_events(ev, P, t0)
  oe <- if (is.finite(sig$odd_even_sigma)) sig$odd_even_sigma else oe_events
  e1 <- if (is.na(oe)) NA else abs(oe) >= cfg$odd_even_sigma
  fd <- fold_depths(inp$binned$time, inp$binned$flux, P, t0, D)
  prim <- fd$primary$depth
  sec <- fd$secondary
  sec_sigma <- if (is.finite(sec$err) && sec$err > 0) sec$depth / sec$err else NA_real_
  e2 <- if (sec$n < cfg$secondary_min_bins || is.na(sec_sigma) || !is.finite(prim) || prim <= 0) {
    NA
  } else {
    sec_sigma >= cfg$secondary_sigma && sec$depth >= cfg$secondary_frac * prim
  }
  ratio <- shape_ratio(inp$binned$time, inp$binned$flux, P, t0, D,
                       cfg$shape_min_duration_d)
  e3 <- if (is.na(ratio)) NA else ratio >= cfg$v_ratio
  rp <- implied_radius_rjup(inp$star$radius, sig$depth)
  e4 <- if (is.na(rp)) NA else rp > cfg$rjup_max

  # P1 to P5
  cons <- event_consistency(ev)
  p1 <- nrow(with_data) >= cfg$min_events_planet
  p2 <- if (is.na(cons$chisq_p)) NA else
    cons$chisq_p > cfg$chisq_alpha && cons$top_share <= cfg$top_share_max
  p3 <- if (is.na(e3)) NA else !e3
  tdur <- central_duration_d(P, inp$star$radius)
  p4 <- if (is.na(tdur)) NA else D <= cfg$duration_factor * tdur
  p5 <- if (is.na(e4)) NA else !e4

  out <- tibble::tibble(
    tic_id = inp$star$tic_id, rank = as.integer(sig$rank),
    period_d = P, epoch_t0 = t0, duration_d = D, snr = sig$snr,
    camera = inp$star$camera, ccd = inp$star$ccd, tessmag = inp$star$tessmag,
    radius_rsun = inp$star$radius, teff = inp$star$teff,
    depth_ppm = sig$depth * 1e6,
    n_events = nrow(ev), n_events_data = nrow(with_data),
    near_edge_n = s1$n_near, near_edge_share = s1$share,
    near_edge_expected = s1$expected, near_edge_p = s1$p, S1_edge = s1$flag,
    near_gap_n = s2$n_near, near_gap_share = s2$share,
    near_gap_expected = s2$expected, near_gap_p = s2$p, S2_gap = s2$flag,
    shared_same_camera = same_cam,
    shared_same_ccd = sum(cam_of(real) %in% inp$star$camera &
                            ccd_of(real) %in% inp$star$ccd),
    shared_any_camera = length(real), shared_null_same_camera = null_cam,
    S3_other_stars = s3,
    flipped_rank1_snr = f1_snr, flipped_rank1_period_d = f1_period,
    flipped_match_snr = fm, S4_flipped = s4,
    odd_even_sigma = sig$odd_even_sigma, odd_even_sigma_events = oe_events,
    E1_odd_even = e1,
    secondary_depth_ppm = sec$depth * 1e6, secondary_sigma = sec_sigma,
    secondary_over_primary = if (is.finite(prim) && prim > 0) sec$depth / prim else NA_real_,
    E2_secondary = e2,
    shape_ratio = ratio, E3_v_shape = e3,
    implied_radius_rjup = rp, E4_too_large = e4,
    events_chisq_p = cons$chisq_p, top_event_snr_share = cons$top_share,
    P1_repeats = p1, P2_depths_agree = p2, P3_not_v = p3,
    expected_duration_d = tdur,
    duration_over_expected = if (is.na(tdur)) NA_real_ else D / tdur,
    P4_duration = p4, P5_size = p5,
    # what the eb vetting stage (R/eb_vetting.R) needs to say why a check is
    # unknown; appended, so the columns above are unchanged
    primary_depth_ppm = prim * 1e6, primary_n_bins = fd$primary$n,
    secondary_n_bins = sec$n
  )
  out$rule_verdict <- inspect_rule_verdict(out)
  out
}

# ---- the verdict rule -----------------------------------------------------

INSPECT_VERDICTS <- c("planet-like", "eclipsing-binary-like", "systematic",
                      "inconclusive")

# The plan's rule, in its order. NA counts as not TRUE; a planet needs P1 to P5
# all TRUE (an NA among them stops it).
inspect_rule_verdict <- function(checks) {
  yes <- function(x) !is.na(x) & x
  systematic <- yes(checks$S1_edge) | yes(checks$S2_gap) |
    yes(checks$S3_other_stars) | yes(checks$S4_flipped)
  ebl <- yes(checks$E1_odd_even) | yes(checks$E2_secondary) |
    yes(checks$E3_v_shape) | yes(checks$E4_too_large)
  planet <- yes(checks$P1_repeats) & yes(checks$P2_depths_agree) &
    yes(checks$P3_not_v) & yes(checks$P4_duration) & yes(checks$P5_size)
  ifelse(systematic, "systematic",
         ifelse(ebl, "eclipsing-binary-like",
                ifelse(planet, "planet-like", "inconclusive")))
}

# The recommendation on min_events from the verdict counts (rule written in the
# plan before any plot): 2 when at least 4 are astrophysical, otherwise 1.
inspect_recommendation <- function(verdicts) {
  a <- sum(verdicts %in% c("planet-like", "eclipsing-binary-like"))
  s <- sum(verdicts %in% "systematic")
  tibble::tibble(
    n_stars = length(verdicts), n_astrophysical = a, n_systematic = s,
    n_other = length(verdicts) - a - s,
    recommended_min_events = if (a >= 4L) 2L else 1L,
    reason = if (a >= 4L) {
      "at least 4 astrophysical: the rule finds real periodic signals"
    } else if (s >= 4L) {
      "at least 4 systematic: the entering stars are systematics the old cutoff hid"
    } else {
      "neither count reaches 4: six stars do not settle it"
    }
  )
}

# ---- one star's prepared light curve ---------------------------------------

# The star's light curve as the search saw it, plus what the preparation
# removed. `cad`: time, flux, flux_err of ONE star's kept cadences; `cfg`:
# bin_minutes, seg_gap_days, seg_min_points, seg_edge_trim_days (cfg_search).
#   binned    the 10-minute bins the BLS ran on (time, flux, err, n)
#   raw       normalised kept-segment cadences (time, flux, trimmed)
#   dropped   times of cadences in segments dropped for being short
#   bounds    segment_bounds() before the trim
#   cad_time  sorted kept cadence times
inspect_prepare <- function(cad, cfg) {
  cad <- cad[order(cad$time), , drop = FALSE]
  nl <- normalise_lc(cad$time, cad$flux, cad$flux_err, cfg$seg_gap_days,
                     cfg$seg_min_points)
  keep <- trim_edges(nl$time, nl$segment, cfg$seg_edge_trim_days)
  binned <- bin_lightcurve(nl$time[keep], nl$flux[keep], nl$err[keep],
                           width = cfg$bin_minutes / 1440)
  list(
    binned = binned,
    raw = tibble::tibble(time = nl$time, flux = nl$flux, trimmed = !keep),
    dropped = cad$time[!(cad$time %in% nl$time)],
    bounds = segment_bounds(cad$time, cfg$seg_gap_days, cfg$seg_min_points),
    cad_time = cad$time
  )
}

# One sentence of verdict counts, for the plan's results section.
inspect_verdict_sentence <- function(verdicts) {
  n <- table(factor(verdicts, levels = INSPECT_VERDICTS))
  sprintf(
    "Of %d stars: %d systematic, %d eclipsing-binary-like, %d planet-like, %d inconclusive.",
    length(verdicts), n[["systematic"]], n[["eclipsing-binary-like"]],
    n[["planet-like"]], n[["inconclusive"]]
  )
}
