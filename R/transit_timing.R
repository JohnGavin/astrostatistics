# Per-transit mid-times, a linear ephemeris and a hold-out prediction
# (plans/0024-transit-timing.md; ISSUES.md #26 rows B and C). Written from scratch for
# this pipeline: the published analysis is not copied.
#
# A candidate's light curves in several sectors go in (already through the search's own
# preparation, timing_prepare_sector()); for each predicted transit a box of fixed depth
# and duration is fitted for its mid-time, the uncertainty is calibrated by injecting the
# same box into the sector's own data, a straight line time = T0 + epoch * P is fitted with
# the cycle count between sectors searched, and each sector in turn is held out and
# predicted from the others. Pure functions: the settings come in as `cfg` (cfg_timing),
# never CONFIG; the search settings as `cfg_search`. Times are in the unit of the cadence
# table (days).

# ---- geometry ---------------------------------------------------------------------------

# Length of the union of the intervals [lo, hi].
timing_union_length <- function(lo, hi) {
  if (length(lo) == 0L) {
    return(0)
  }
  o <- order(lo)
  lo <- lo[o]
  hi <- hi[o]
  reach <- cummax(hi)
  before <- c(-Inf, reach[-length(reach)])
  sum(pmax(0, reach - pmax(lo, before)))
}

# Share of [lo, hi] covered by points, each point covering `width` days around its time.
timing_cover <- function(time, width, lo, hi) {
  if (!is.finite(lo) || !is.finite(hi) || hi <= lo) {
    cli::cli_abort(c("x" = "{.arg lo} and {.arg hi} must be finite with {.arg hi} above {.arg lo}."))
  }
  if (length(time) == 0L) {
    return(0)
  }
  timing_union_length(pmax(time - width / 2, lo), pmin(time + width / 2, hi)) / (hi - lo)
}

# For each point (rows) and each trial mid-time (columns): the share of the point's interval
# [t - width/2, t + width/2] inside the box [mid - dur/2, mid + dur/2]. A point is not an
# instant, so chi-squared is continuous in the mid-time.
timing_box_overlap <- function(time, width, mids, dur) {
  lo <- outer(time - width / 2, mids - dur / 2, pmax)
  hi <- outer(time + width / 2, mids + dur / 2, pmin)
  ov <- hi - lo # pmax() would drop the matrix shape, so clip in place
  ov[ov < 0] <- 0
  ov / width
}

# ---- one transit ------------------------------------------------------------------------

# Fit the mid-time of the box (depth, dur fixed) to the points within the window around
# `centre`, with a free baseline level. Returns one row: status (not_covered, no_dip,
# at_window_edge, ok: rules 1 to 3 of the plan, in that order), the mid-time (parabola
# through the best grid point and its neighbours), dchi2 (constant baseline minus best),
# the formal error (change of chi-squared of 1; not the uncertainty used), n_points and the
# two covers. `sigma` is the one scatter of the sector.
timing_fit_window <- function(time, flux, width, centre, depth, dur, sigma, cfg) {
  w <- cfg$timing_window_d
  step <- cfg$timing_step_d
  sel <- abs(time - centre) <= w
  tt <- time[sel]
  ff <- flux[sel]
  wc <- timing_cover(tt, width, centre - w, centre + w)
  bc <- timing_cover(tt, width, centre - dur / 2, centre + dur / 2)
  row <- function(status, mid = NA_real_, dchi2 = NA_real_, ferr = NA_real_) {
    tibble::tibble(status = status, mid = mid, dchi2 = dchi2, formal_err = ferr,
                   n_points = length(tt), window_cover = wc, box_cover = bc)
  }
  if (wc < cfg$timing_min_window_cover || bc < cfg$timing_min_box_cover) {
    return(row("not_covered"))
  }
  grid <- centre + seq(-w, w, by = step)
  g <- 1 - depth * timing_box_overlap(tt, width, grid, dur)
  base <- colSums(ff * g) / colSums(g^2)
  chi <- colSums((ff - sweep(g, 2, base, `*`))^2) / sigma^2
  chi_null <- sum((ff - mean(ff))^2) / sigma^2
  i <- which.min(chi)
  dchi2 <- chi_null - chi[i]
  mid <- grid[i]
  if (i > 1L && i < length(grid)) {
    den <- chi[i - 1L] - 2 * chi[i] + chi[i + 1L]
    if (is.finite(den) && den > 0) {
      mid <- grid[i] + step * 0.5 * (chi[i - 1L] - chi[i + 1L]) / den
    }
  }
  within <- chi <= chi[i] + 1
  lo <- i
  while (lo > 1L && within[lo - 1L]) lo <- lo - 1L
  hi <- i
  while (hi < length(grid) && within[hi + 1L]) hi <- hi + 1L
  ferr <- if (lo > 1L && hi < length(grid)) (hi - lo + 1L) * step / 2 else NA_real_
  if (dchi2 < cfg$timing_min_dchi2) {
    return(row("no_dip", mid, dchi2, ferr))
  }
  if (i <= 2L || i >= length(grid) - 1L) {
    return(row("at_window_edge", mid, dchi2, ferr))
  }
  row("ok", mid, dchi2, ferr)
}

# The uncertainty of a transit by injection (rule 4 and step 4 of the plan): `n_inject` trials
# at centres drawn from the data within half a period of `centre` whose window holds no
# predicted transit and passes the cover rule; the box is injected with a true mid-time
# drawn within half a window of the trial centre, fitted by timing_fit_window() and
# accepted by its rules. Returns n_trials, n_accept, sigma (1.4826 MAD of fitted minus
# injected, floored at timing_sigma_min_d; NA when fewer than timing_min_inject_accept were
# accepted) and bias (their median). `seed` fixes the random stream.
timing_calibrate <- function(time, flux, width, centre, all_centres, depth, dur, sigma, period,
                             cfg, seed) {
  w <- cfg$timing_window_d
  near <- abs(time - centre) <= period / 2 + w
  flux <- flux[near]
  time <- time[near]
  cand <- time[abs(time - centre) <= period / 2]
  free <- vapply(cand, function(t) all(abs(t - all_centres) > 2 * w), logical(1))
  cand <- cand[free]
  ok <- vapply(cand, function(t) {
    tt <- time[abs(time - t) <= w]
    timing_cover(tt, width, t - w, t + w) >= cfg$timing_min_window_cover &&
      timing_cover(tt, width, t - dur / 2, t + dur / 2) >= cfg$timing_min_box_cover
  }, logical(1))
  pool <- cand[ok]
  none <- tibble::tibble(n_trials = 0L, n_accept = 0L, sigma = NA_real_, bias = NA_real_)
  if (length(pool) == 0L) {
    return(none)
  }
  err <- withr::with_seed(seed, {
    pick <- pool[sample.int(length(pool), cfg$timing_n_inject, replace = TRUE)]
    truth <- pick + stats::runif(cfg$timing_n_inject, -w / 2, w / 2)
    vapply(seq_along(pick), function(j) {
      sel <- abs(time - pick[j]) <= w
      ff <- flux[sel] * (1 - depth * timing_box_overlap(time[sel], width, truth[j], dur)[, 1L])
      fit <- timing_fit_window(time[sel], ff, width, pick[j], depth, dur, sigma, cfg)
      if (identical(fit$status, "ok")) fit$mid - truth[j] else NA_real_
    }, numeric(1))
  })
  acc <- err[is.finite(err)]
  tibble::tibble(
    n_trials = as.integer(cfg$timing_n_inject), n_accept = length(acc),
    sigma = if (length(acc) >= cfg$timing_min_inject_accept) max(cfg$timing_sigma_min_d, stats::mad(acc)) else NA_real_,
    bias = if (length(acc) >= 1L) stats::median(acc) else NA_real_
  )
}

# ---- one sector -------------------------------------------------------------------------

# Every predicted transit of one sector: its status (not_covered, no_dip, at_window_edge,
# calibration_failed, sigma_too_large, or timed: rules 1 to 5 of the plan) and, where
# fitted, its mid-time, delta chi-squared and calibrated uncertainty. `lc`: list(sector, time,
# flux, width, sigma); `seed`: list(t0, period, duration, depth). k counts transits from the
# seed epoch.
timing_sector_times <- function(lc, seed, cfg, variant_index = 1L, sector_index = 1L) {
  ks <- ceiling((min(lc$time) - seed$t0) / seed$period):floor((max(lc$time) - seed$t0) / seed$period)
  if (length(ks) >= 100L) {
    cli::cli_abort("A sector with {length(ks)} predicted transits is more than the seed scheme allows (99).")
  }
  centres <- seed$t0 + ks * seed$period
  rows <- lapply(seq_along(ks), function(j) {
    fit <- timing_fit_window(lc$time, lc$flux, lc$width, centres[j], seed$depth, seed$duration,
                             lc$sigma, cfg)
    cal <- tibble::tibble(n_trials = NA_integer_, n_accept = NA_integer_, sigma = NA_real_, bias = NA_real_)
    status <- fit$status
    if (identical(status, "ok")) {
      cal <- timing_calibrate(lc$time, lc$flux, lc$width, centres[j], centres, seed$depth,
                              seed$duration, lc$sigma, seed$period, cfg,
                              seed = cfg$timing_inject_seed + 1000L * variant_index + 100L * sector_index + j)
      status <- if (is.na(cal$sigma)) {
        "calibration_failed"
      } else if (cal$sigma > cfg$timing_sigma_max_d) {
        "sigma_too_large"
      } else {
        "timed"
      }
    }
    tibble::tibble(
      sector = as.integer(lc$sector), k = ks[j], centre = centres[j], status = status,
      mid = fit$mid, dchi2 = fit$dchi2, formal_err_d = fit$formal_err, sigma_d = cal$sigma,
      bias_d = cal$bias, n_trials = cal$n_trials, n_accept = cal$n_accept,
      n_points = fit$n_points, window_cover = fit$window_cover, box_cover = fit$box_cover,
      depth = seed$depth, duration_d = seed$duration
    )
  })
  dplyr::bind_rows(rows)
}

# ---- the ephemeris ----------------------------------------------------------------------

# Weighted least squares of time = T0 + n * P. Returns the estimates, their covariance and
# chi-squared. n is centred internally for stability.
timing_wls_line <- function(n, t, sigma) {
  wt <- 1 / sigma^2
  s <- sum(wt)
  sx <- sum(wt * n)
  sy <- sum(wt * t)
  sxx <- sum(wt * n^2)
  sxy <- sum(wt * n * t)
  d <- s * sxx - sx^2
  p <- (s * sxy - sx * sy) / d
  t0 <- (sy - p * sx) / s
  list(t0 = t0, period = p, var_t0 = sxx / d, var_p = s / d, cov = -sx / d,
       chi2 = sum(wt * (t - t0 - p * n)^2))
}

# Fit a linear ephemeris to the TIMED transits of `fit_sectors` (`times`: timing_sector_times()
# rows of all sectors; `seeds`: tibble sector, t0, period). The cycle count between the first
# sector and each other is searched: N_nom = round(seed epoch difference / claimed period),
# plus j with |j| <= ceiling(tol * N_nom) + 1. Epoch 0 is the first timed transit of the first
# sector. Returns list(ok, reason, ...): T0, P with errors (scaled by sqrt(chi2/dof) when above
# 1), chi2, dof, n_hyp, n_alias (hypotheses within alias_dchi2 of the best), dchi2_second, the
# chosen cycle counts, and the epoch-0 transit (sector, k).
# `min_times` (plan 0025): NULL (plan 0024: cfg$timing_min_sector_times in every sector) or a vector named
# by sector with the number of times each fitted sector needs.
timing_fit_ephemeris <- function(times, seeds, fit_sectors, claimed_period, tol, cfg, min_times = NULL) {
  fit_sectors <- sort(fit_sectors)
  tm <- times[times$status == "timed" & times$sector %in% fit_sectors, , drop = FALSE]
  n_by <- vapply(fit_sectors, function(s) sum(tm$sector == s), integer(1))
  bad <- function(why) list(ok = FALSE, reason = why)
  if (is.null(min_times)) {
    if (any(n_by < cfg$timing_min_sector_times)) {
      return(bad(sprintf("fewer than %d timed transits in sector %s", cfg$timing_min_sector_times,
                         paste(fit_sectors[n_by < cfg$timing_min_sector_times], collapse = ", "))))
    }
  } else {
    need <- unname(min_times[as.character(fit_sectors)])
    if (anyNA(need) || any(n_by < need)) {
      return(bad(paste0("fewer entry times than needed in sector ",
                        paste(sprintf("%s (%d of %s)", fit_sectors, n_by, need)[is.na(need) | n_by < need], collapse = ", "))))
    }
  }
  ref <- fit_sectors[1L]
  t0_ref <- seeds$t0[seeds$sector == ref]
  others <- fit_sectors[-1L]
  nom <- vapply(others, function(s) round((seeds$t0[seeds$sector == s] - t0_ref) / claimed_period), numeric(1))
  jmax <- ceiling(tol * abs(nom)) + 1
  ref_rows <- tm[tm$sector == ref, , drop = FALSE]
  first <- ref_rows[which.min(ref_rows$k), , drop = FALSE]
  js <- do.call(expand.grid, stats::setNames(lapply(jmax, function(m) seq(-m, m)), as.character(others)))
  fits <- lapply(seq_len(nrow(js)), function(r) {
    offs <- stats::setNames(c(0, nom + unlist(js[r, ], use.names = FALSE)), as.character(fit_sectors))
    n <- offs[as.character(tm$sector)] + tm$k - first$k
    c(timing_wls_line(n, tm$mid, tm$sigma_d), list(offsets = offs))
  })
  chi <- vapply(fits, `[[`, numeric(1), "chi2")
  o <- order(chi)
  best <- fits[[o[1L]]]
  dof <- nrow(tm) - 2L
  scale <- if (dof > 0 && best$chi2 / dof > 1) sqrt(best$chi2 / dof) else 1
  list(ok = TRUE, reason = NA_character_, n_times = nrow(tm), t0 = best$t0, period = best$period,
       t0_err = sqrt(best$var_t0) * scale, period_err = sqrt(best$var_p) * scale,
       cov = best$cov * scale^2, scale = scale, chi2 = best$chi2, dof = dof,
       chi2_red = if (dof > 0) best$chi2 / dof else NA_real_,
       n_hyp = length(fits), n_alias = sum(chi <= chi[o[1L]] + cfg$timing_alias_dchi2),
       dchi2_second = if (length(chi) > 1L) chi[o[2L]] - chi[o[1L]] else NA_real_,
       cycles = best$offsets, epoch0_sector = first$sector, epoch0_k = first$k,
       # plan 0026: every hypothesis, in the order they were fitted (RAW errors: not scaled by `scale`), for the forecast
       hypotheses = timing_hypotheses_table(fits, fit_sectors))
}

# The per-hypothesis list of timing_fit_ephemeris() as a table (plan 0026): one row per cycle-count hypothesis with its
# line (t0, period), the variance and covariance of those (unscaled), chi-squared, and the cycle offset of each fitted
# sector in columns off_<sector>.
timing_hypotheses_table <- function(fits, fit_sectors) {
  offs <- do.call(rbind, lapply(fits, function(f) unname(f$offsets[as.character(fit_sectors)])))
  colnames(offs) <- paste0("off_", fit_sectors)
  dplyr::bind_cols(
    tibble::tibble(hyp = seq_along(fits),
                   t0 = vapply(fits, `[[`, numeric(1), "t0"), period = vapply(fits, `[[`, numeric(1), "period"),
                   var_t0 = vapply(fits, `[[`, numeric(1), "var_t0"), var_p = vapply(fits, `[[`, numeric(1), "var_p"),
                   cov = vapply(fits, `[[`, numeric(1), "cov"), chi2 = vapply(fits, `[[`, numeric(1), "chi2")),
    tibble::as_tibble(offs)
  )
}

# ---- the hold-out -----------------------------------------------------------------------

# P(at least m successes) for independent trials with probabilities p (exact, by recursion).
timing_pb_tail <- function(p, m) {
  if (m <= 0L) {
    return(1)
  }
  if (m > length(p)) {
    return(0)
  }
  d <- 1
  for (pi in p) {
    d <- c(d * (1 - pi), 0) + c(0, d * pi)
  }
  sum(d[(m + 1L):length(d)])
}

# Fit on `fit_sectors`, predict `held`, score. Returns list(row, matches): `row` is one
# hold-out row (outcome PASS, FAIL or INDETERMINATE with the reason of the plan's rule),
# `matches` one row per observed timed transit of the held sector.
timing_holdout <- function(times, seeds, held, fit_sectors, claimed_period, tol, cfg) {
  eph <- timing_fit_ephemeris(times, seeds, fit_sectors, claimed_period, tol, cfg)
  obs <- times[times$status == "timed" & times$sector == held, , drop = FALSE]
  row <- function(outcome, reason, ...) {
    tibble::tibble(held_sector = as.integer(held), fit_sectors = paste(sort(fit_sectors), collapse = ";"),
                   n_fit_times = if (isTRUE(eph$ok)) eph$n_times else NA_integer_,
                   n_held_times = nrow(obs), n_alias = if (isTRUE(eph$ok)) eph$n_alias else NA_integer_,
                   dchi2_second = if (isTRUE(eph$ok)) eph$dchi2_second else NA_real_,
                   outcome = outcome, reason = reason, ...)
  }
  empty <- function() tibble::tibble(held_sector = integer(), sector_k = integer(), centre = numeric(),
                                     observed = numeric(), sigma_obs = numeric(), predicted = numeric(),
                                     sigma_pred = numeric(), oc = numeric(), sigma_comb = numeric(),
                                     n_sigma = numeric(), matched = logical(), chance = numeric())
  if (!isTRUE(eph$ok)) {
    return(list(row = row("INDETERMINATE", paste("ephemeris not fitted:", eph$reason),
                          n_matched = NA_integer_, matched_share = NA_real_, chance_p = NA_real_),
                matches = empty()))
  }
  if (nrow(obs) < cfg$timing_min_holdout_times) {
    return(list(row = row("INDETERMINATE",
                          sprintf("%d timed transits in the held-out sector; at least %d needed",
                                  nrow(obs), cfg$timing_min_holdout_times),
                          n_matched = NA_integer_, matched_share = NA_real_, chance_p = NA_real_),
                matches = empty()))
  }
  n_pred <- round((obs$mid - eph$t0) / eph$period)
  pred <- eph$t0 + n_pred * eph$period
  sig_pred <- sqrt(pmax(0, eph$t0_err^2 + n_pred^2 * eph$period_err^2 + 2 * n_pred * eph$cov))
  sig_comb <- sqrt(obs$sigma_d^2 + sig_pred^2)
  oc <- obs$mid - pred
  matched <- abs(oc) <= cfg$timing_match_k * sig_comb
  w <- cfg$timing_window_d
  lo <- pmax(pred - cfg$timing_match_k * sig_comb, obs$centre - w)
  hi <- pmin(pred + cfg$timing_match_k * sig_comb, obs$centre + w)
  chance <- pmax(0, hi - lo) / (2 * w)
  n_m <- sum(matched)
  share <- n_m / nrow(obs)
  cp <- timing_pb_tail(chance, n_m)
  matches <- tibble::tibble(held_sector = as.integer(held), sector_k = obs$k, centre = obs$centre,
                            observed = obs$mid, sigma_obs = obs$sigma_d, predicted = pred,
                            sigma_pred = sig_pred, oc = oc, sigma_comb = sig_comb,
                            n_sigma = oc / sig_comb, matched = matched, chance = chance)
  strong <- share >= cfg$timing_pass_frac
  if (strong && n_m >= cfg$timing_min_matched && cp <= cfg$timing_chance_alpha) {
    outcome <- "PASS"
    why <- sprintf("%d of %d matched; chance probability %.3g", n_m, nrow(obs), cp)
  } else if (strong) {
    outcome <- "INDETERMINATE"
    why <- sprintf("%d of %d matched, but chance is not excluded (at least %d matched and chance probability at most %g needed; got %.3g)",
                   n_m, nrow(obs), cfg$timing_min_matched, cfg$timing_chance_alpha, cp)
  } else if (eph$n_alias == 1L) {
    outcome <- "FAIL"
    why <- sprintf("%d of %d matched; the fitted ephemeris is unique, so the prediction was sharp and missed", n_m, nrow(obs))
  } else {
    outcome <- "INDETERMINATE"
    why <- sprintf("%d of %d matched; %d cycle counts fit the other sectors about equally, so the chosen one may be the wrong alias",
                   n_m, nrow(obs), eph$n_alias)
  }
  list(row = row(outcome, why, n_matched = n_m, matched_share = share, chance_p = cp), matches = matches)
}

# ---- sectors in, tables out -------------------------------------------------------------

# A sector's light curve through the search's own preparation (prepare_binned(), the segment
# minimum rescaled to the sector's cadence as in plans/0011) and its BLS spectrum.
# `item`: list(manifest, cadences) as fetch_reduce_sector() / fetch_reduce_star() return;
# `ref_exptime_s`: the cadence the settings were written for. width: the wider of a bin and a
# cadence, days; sigma: robust scatter of the binned flux.
timing_prepare_sector <- function(item, sector, cfg_search, ref_exptime_s) {
  cad <- item$cadences
  if (is.null(cad) || nrow(cad) == 0L) {
    cli::cli_abort("Sector {sector} has no cadences to time.")
  }
  exptime_s <- stats::median(diff(cad$time)) * 86400
  cfg_s <- scale_search_cfg(cfg_search, exptime_s, ref_exptime_s)
  b <- prepare_binned(cad, cfg_s$bin_minutes, cfg_s$seg_gap_days, cfg_s$seg_min_points,
                      cfg_s$seg_edge_trim_days)
  if (nrow(b) < cfg_s$min_binned_points) {
    cli::cli_abort("Sector {sector} has {nrow(b)} binned points, fewer than {cfg_s$min_binned_points}.")
  }
  list(sector = as.integer(sector), exptime_s = exptime_s, time = b$time, flux = b$flux,
       err = b$err, width = max(cfg_s$bin_minutes / 1440, stats::median(diff(cad$time))),
       sigma = robust_sd(b$flux), spec = bls_spectrum(b$time, b$flux, b$err, cfg_s))
}

# The seed ephemeris of a prepared sector: the BLS row at the claimed period.
timing_seed <- function(prep, claimed_period, tol) {
  at <- spectrum_at(prep$spec, claimed_period, tol)
  list(sector = prep$sector, t0 = at$t0, period = at$period, duration = at$duration, depth = at$depth,
       snr = at$snr)
}

# The light curves and seeds of one variant: real; flipped (flux -> 2 - flux, seeds of the
# real light curve); shifted (real light curve, seed epochs moved by shift_phase of a period).
timing_variant <- function(prepared, seeds, variant, cfg) {
  lcs <- lapply(prepared, function(p) {
    f <- if (identical(variant, "flipped")) 2 - p$flux else p$flux
    list(sector = p$sector, time = p$time, flux = f, width = p$width, sigma = p$sigma)
  })
  moved <- lapply(seeds, function(s) {
    if (identical(variant, "shifted")) s$t0 <- s$t0 + cfg$timing_neg_shift_phase * s$period
    s
  })
  list(lcs = lcs, seeds = moved)
}

TIMING_VARIANTS <- c("real", "flipped", "shifted")

# Put the variant name in front of a table (an empty table stays empty).
timing_tag <- function(x, variant) {
  if (nrow(x) == 0L) x else dplyr::bind_cols(tibble::tibble(variant = variant), x)
}

# The prepared sectors of the first (and only) candidate in `claims`: its searched sector from
# `control_fetched` (a list of fetch results) and the sectors of `other_plan` from
# `other_fetched`, in time order. A sector whose fetch did not give cadences stops the stage with
# its status (a missing sector is not an empty one). The cadence the settings were written for is
# that of the searched sector.
timing_prepare_all <- function(control_fetched, claims, other_fetched, other_plan, cfg_search) {
  if (nrow(claims) != 1L) {
    cli::cli_abort(c("x" = "The timing stage times one candidate; the claims table has {nrow(claims)} rows."))
  }
  items <- c(
    stats::setNames(control_fetched[1L], as.character(claims$sector)),
    if (nrow(other_plan) > 0L) stats::setNames(other_fetched, as.character(other_plan$sector))
  )
  items <- items[order(as.integer(names(items)))]
  ok <- vapply(items, function(i) !isTRUE(i$skipped) && identical(i$manifest$status, "ok"), logical(1))
  if (!all(ok)) {
    cli::cli_abort(c("x" = "Sector{?s} {names(items)[!ok]} did not fetch ok; the candidate cannot be timed there."))
  }
  ref <- stats::median(diff(control_fetched[[1L]]$cadences$time)) * 86400
  Map(function(it, sec) timing_prepare_sector(it, as.integer(sec), cfg_search, ref), items, names(items)) |>
    unname()
}

# The four tables of the stage for one candidate. `prepared`: timing_prepare_sector() results,
# ordered by time; `claimed_period` and `tol`: the claim and its relative tolerance.
# times: every predicted transit; ephemeris: the fit on all sectors and on each leave-one-out
# set; holdout: one row per held-out sector; matches: one row per scored transit. Each has a
# `variant` column.
timing_run <- function(prepared, claimed_period, tol, cfg, variants = TIMING_VARIANTS) {
  sectors <- vapply(prepared, `[[`, integer(1), "sector")
  seeds0 <- lapply(prepared, timing_seed, claimed_period = claimed_period, tol = tol)
  out <- lapply(seq_along(variants), function(vi) {
    v <- timing_variant(prepared, seeds0, variants[vi], cfg)
    times <- dplyr::bind_rows(lapply(seq_along(v$lcs), function(si) {
      timing_sector_times(v$lcs[[si]], v$seeds[[si]], cfg, variant_index = vi, sector_index = si)
    }))
    seeds <- tibble::tibble(sector = sectors, t0 = vapply(v$seeds, `[[`, numeric(1), "t0"),
                            period = vapply(v$seeds, `[[`, numeric(1), "period"))
    eph_row <- function(id, fit_sectors) {
      e <- timing_fit_ephemeris(times, seeds, fit_sectors, claimed_period, tol, cfg)
      tibble::tibble(
        fit = id, fit_sectors = paste(sort(fit_sectors), collapse = ";"),
        n_times = if (e$ok) e$n_times else NA_integer_,
        t0 = if (e$ok) e$t0 else NA_real_, t0_err = if (e$ok) e$t0_err else NA_real_,
        period = if (e$ok) e$period else NA_real_, period_err = if (e$ok) e$period_err else NA_real_,
        chi2 = if (e$ok) e$chi2 else NA_real_, dof = if (e$ok) e$dof else NA_integer_,
        chi2_red = if (e$ok) e$chi2_red else NA_real_, n_hyp = if (e$ok) e$n_hyp else NA_integer_,
        n_alias = if (e$ok) e$n_alias else NA_integer_,
        dchi2_second = if (e$ok) e$dchi2_second else NA_real_,
        unique_cycle_count = if (e$ok) e$n_alias == 1L else NA,
        epoch0_sector = if (e$ok) e$epoch0_sector else NA_integer_,
        epoch0_k = if (e$ok) e$epoch0_k else NA_integer_,
        reason = if (e$ok) NA_character_ else e$reason
      )
    }
    eph <- dplyr::bind_rows(c(
      list(eph_row("all", sectors)),
      if (length(sectors) >= 3L) lapply(sectors, function(h) eph_row(sprintf("holdout_s%d", h), setdiff(sectors, h)))
    ))
    ho <- if (length(sectors) >= 3L) lapply(sectors, function(h) {
      timing_holdout(times, seeds, h, setdiff(sectors, h), claimed_period, tol, cfg)
    }) else list()
    list(
      times = timing_tag(times, variants[vi]),
      ephemeris = timing_tag(eph, variants[vi]),
      holdout = timing_tag(dplyr::bind_rows(lapply(ho, `[[`, "row")), variants[vi]),
      matches = timing_tag(dplyr::bind_rows(lapply(ho, `[[`, "matches")), variants[vi])
    )
  })
  list(
    times = dplyr::bind_rows(lapply(out, `[[`, "times")),
    ephemeris = dplyr::bind_rows(lapply(out, `[[`, "ephemeris")),
    holdout = dplyr::bind_rows(lapply(out, `[[`, "holdout")),
    matches = dplyr::bind_rows(lapply(out, `[[`, "matches"))
  )
}

# The negative control's verdict from the hold-out table: TRUE when neither the flipped nor
# the shifted variant has a PASS (the plan's step 7); FALSE when one does; NA when neither
# variant has a hold-out row.
timing_negative_control_ok <- function(holdout) {
  neg <- holdout[holdout$variant != "real", , drop = FALSE]
  if (nrow(neg) == 0L) {
    return(NA)
  }
  !any(neg$outcome == "PASS")
}

# ---- display precision --------------------------------------------------------------------
# Text for the plan: each number is shown to the precision its uncertainty supports. The CSVs keep
# full precision; only the prose and tables use these.

# Spacing of neighbouring cycle counts in the period: one extra cycle over the span of the fitted
# mid-times shifts the period by about P^2 / span (days).
timing_alias_spacing <- function(period, mids) {
  mids <- mids[!is.na(mids)]
  if (length(mids) < 2L || is.na(period) || diff(range(mids)) <= 0) return(NA_real_)
  period^2 / diff(range(mids))
}

# Is the cycle count unsettled? TRUE when the next cycle count is within `cfg$timing_alias_dchi2`
# of the best once the errors are scaled by chi2_red (as the plan's column dchi2_second_scaled).
# NA (no second hypothesis, no fit) is not ambiguous.
timing_cycle_ambiguous <- function(dchi2_second, chi2_red, cfg) {
  scaled <- dchi2_second / chi2_red
  !is.na(scaled) & scaled < cfg$timing_alias_dchi2
}

# Decimals that keep `sig` significant figures of x (at least 0).
timing_decimals <- function(x, sig = 1L) {
  ok <- !is.na(x) & x != 0
  d <- rep(0L, length(x))
  if (!any(ok)) return(d)
  d[ok] <- pmax(0L, as.integer(sig - 1L - floor(log10(abs(x[ok])))))
  # rounding up to the next power of ten (0.096 -> 0.1) loses a decimal
  r <- round(x[ok], d[ok])
  d[ok] <- pmax(0L, as.integer(sig - 1L - floor(log10(abs(r) + (abs(r) == 0)))))
  d
}

timing_fixed <- function(x, decimals) {
  out <- rep(NA_character_, length(x))
  ok <- !is.na(x)
  decimals <- rep_len(decimals, length(x))
  out[ok] <- vapply(which(ok), function(i) {
    r <- round(x[i], decimals[i])
    formatC(if (r == 0) 0 else r, format = "f", digits = decimals[i]) # no "-0.00"
  },
                    character(1))
  out
}

# x to `sig` significant figures, as text.
timing_sig <- function(x, sig = 2L) timing_fixed(x, timing_decimals(x, sig))

# x at the decimal of the leading digit of its uncertainty `err` (same length or length 1).
timing_at_err <- function(x, err) timing_fixed(x, timing_decimals(rep_len(err, length(x)), 1L))

# The period and its effective uncertainty as text. The effective uncertainty is the alias spacing
# when the cycle count is ambiguous (and larger than the formal error), else the formal error;
# shown to one significant figure, the period at the same decimal.
timing_period_display <- function(period, period_err, alias_spacing, ambiguous) {
  use_alias <- !is.na(ambiguous) & ambiguous & !is.na(alias_spacing) & alias_spacing > period_err
  eff <- ifelse(use_alias, alias_spacing, period_err)
  list(period = timing_at_err(period, eff), err = timing_sig(eff, 1L), eff_err = eff,
       alias_limited = use_alias)
}

# ---- plan 0025: a sector epoch, a settled cycle count, a scored negative control ---------------------------------
# (plans/0025-sector-epoch.md). `cfg` below is c(cfg_timing, cfg_timing_epoch): plan 0024's settings and the epoch_*
# ones. Written from scratch for this pipeline.

# The stacked fit of one sector (Rule 2): one common shift of the box at every covered predicted centre, each window
# with its own free baseline. `centres`: the predicted centres c_k; `ks`: their transit numbers. Returns one row:
# status (not_covered, no_dip, at_window_edge, ok), delta (shift, days), dchi2, n_windows (covered), k_ref
# (round of the mean k of the covered ones), formal_err.
timing_stack_fit <- function(time, flux, width, centres, ks, depth, dur, sigma, cfg) {
  w <- cfg$timing_window_d
  grid <- seq(-w, w, by = cfg$timing_step_d)
  chi <- rep(0, length(grid))
  chi_null <- 0
  covered <- logical(length(centres))
  for (j in seq_along(centres)) {
    sel <- abs(time - centres[j]) <= w
    tt <- time[sel]
    if (timing_cover(tt, width, centres[j] - w, centres[j] + w) < cfg$timing_min_window_cover ||
        timing_cover(tt, width, centres[j] - dur / 2, centres[j] + dur / 2) < cfg$timing_min_box_cover) {
      next
    }
    covered[j] <- TRUE
    ff <- flux[sel]
    g <- 1 - depth * timing_box_overlap(tt, width, centres[j] + grid, dur)
    base <- colSums(ff * g) / colSums(g^2)
    chi <- chi + colSums((ff - sweep(g, 2, base, `*`))^2) / sigma^2
    chi_null <- chi_null + sum((ff - mean(ff))^2) / sigma^2
  }
  n_win <- sum(covered)
  row <- function(status, delta = NA_real_, dchi2 = NA_real_, ferr = NA_real_) {
    tibble::tibble(status = status, delta = delta, dchi2 = dchi2, n_windows = n_win,
                   k_ref = if (n_win > 0L) as.integer(round(mean(ks[covered]))) else NA_integer_,
                   formal_err = ferr)
  }
  if (n_win < cfg$epoch_min_windows) {
    return(row("not_covered"))
  }
  i <- which.min(chi)
  delta <- grid[i]
  if (i > 1L && i < length(grid)) {
    den <- chi[i - 1L] - 2 * chi[i] + chi[i + 1L]
    if (is.finite(den) && den > 0) {
      delta <- grid[i] + cfg$timing_step_d * 0.5 * (chi[i - 1L] - chi[i + 1L]) / den
    }
  }
  within <- chi <= chi[i] + 1
  lo <- i
  while (lo > 1L && within[lo - 1L]) lo <- lo - 1L
  hi <- i
  while (hi < length(grid) && within[hi + 1L]) hi <- hi + 1L
  ferr <- if (lo > 1L && hi < length(grid)) (hi - lo + 1L) * cfg$timing_step_d / 2 else NA_real_
  dchi2 <- chi_null - chi[i]
  if (dchi2 < cfg$epoch_min_dchi2) {
    return(row("no_dip", delta, dchi2, ferr))
  }
  if (i <= 2L || i >= length(grid) - 1L) {
    return(row("at_window_edge", delta, dchi2, ferr))
  }
  row("ok", delta, dchi2, ferr)
}

# The uncertainty of a sector epoch by injection (Rule 3): `timing_n_inject` trials, each a train of the box at
# c_k + d + u for every k (d uniform in [2 w, period - 2 w], so no injected window is within 2 w of a predicted one;
# u uniform in +/- w/2), fitted by timing_stack_fit() on the windows centred at c_k + d and accepted when it is "ok".
# Returns n_trials, n_accept, sigma (1.4826 MAD of fitted minus injected, floored at timing_sigma_min_d; NA when
# fewer than timing_min_inject_accept were accepted) and bias (their median).
timing_stack_calibrate <- function(time, flux, width, centres, ks, depth, dur, sigma, period, cfg, seed) {
  w <- cfg$timing_window_d
  n <- cfg$timing_n_inject
  err <- withr::with_seed(seed, {
    d <- stats::runif(n, 2 * w, period - 2 * w)
    u <- stats::runif(n, -w / 2, w / 2)
    vapply(seq_len(n), function(j) {
      ov <- rowSums(timing_box_overlap(time, width, centres + d[j] + u[j], dur))
      fit <- timing_stack_fit(time, flux * (1 - depth * ov), width, centres + d[j], ks, depth, dur, sigma, cfg)
      if (identical(fit$status, "ok")) fit$delta - u[j] else NA_real_
    }, numeric(1))
  })
  acc <- err[is.finite(err)]
  tibble::tibble(
    n_trials = as.integer(n), n_accept = length(acc),
    sigma = if (length(acc) >= cfg$timing_min_inject_accept) max(cfg$timing_sigma_min_d, stats::mad(acc)) else NA_real_,
    bias = if (length(acc) >= 1L) stats::median(acc) else NA_real_
  )
}

# A diagnostic, not a rule (added after the first computation; see the dated note of plans/0025): how often the stacked
# fit of the sector's own light curve, with NO box injected, at `timing_n_inject` random phases (d as in the calibration),
# reaches delta chi-squared of at least epoch_min_dchi2. Returns n (phases with at least epoch_min_windows covered
# windows) and share (of those). It says how easily the gate is cleared by the sector's own structure at a phase where no
# signal is predicted. Nothing is gated or rescaled by it.
timing_stack_null_share <- function(time, flux, width, centres, ks, depth, dur, sigma, period, cfg, seed) {
  w <- cfg$timing_window_d
  d <- withr::with_seed(seed, stats::runif(cfg$timing_n_inject, 2 * w, period - 2 * w))
  dchi2 <- vapply(d, function(x) {
    timing_stack_fit(time, flux, width, centres + x, ks, depth, dur, sigma, cfg)$dchi2
  }, numeric(1))
  ok <- !is.na(dchi2)
  tibble::tibble(null_n = sum(ok), null_share = if (any(ok)) mean(dchi2[ok] >= cfg$epoch_min_dchi2) else NA_real_)
}

# The sector epoch of one sector (Rules 2 and 3): the stacked fit, its calibration when the fit passes, and the final
# status (not_covered, no_dip, at_window_edge, calibration_failed, sigma_too_large, stacked). `lc` and `seed` as for
# timing_sector_times(). mid is the time of the reference transit, c_(k_ref) + delta, whenever a fit was made.
timing_sector_epoch <- function(lc, seed, cfg, variant_index = 1L, sector_index = 1L) {
  ks <- ceiling((min(lc$time) - seed$t0) / seed$period):floor((max(lc$time) - seed$t0) / seed$period)
  centres <- seed$t0 + ks * seed$period
  fit <- timing_stack_fit(lc$time, lc$flux, lc$width, centres, ks, seed$depth, seed$duration, lc$sigma, cfg)
  cal <- tibble::tibble(n_trials = NA_integer_, n_accept = NA_integer_, sigma = NA_real_, bias = NA_real_)
  status <- fit$status
  if (identical(status, "ok")) {
    cal <- timing_stack_calibrate(lc$time, lc$flux, lc$width, centres, ks, seed$depth, seed$duration, lc$sigma,
                                  seed$period, cfg,
                                  seed = cfg$epoch_inject_seed + 1000L * variant_index + 100L * sector_index)
    status <- if (is.na(cal$sigma)) {
      "calibration_failed"
    } else if (cal$sigma > cfg$timing_sigma_max_d) {
      "sigma_too_large"
    } else {
      "stacked"
    }
  }
  centre <- if (is.na(fit$k_ref)) NA_real_ else seed$t0 + fit$k_ref * seed$period
  nul <- tibble::tibble(null_n = NA_integer_, null_share = NA_real_)
  if (fit$n_windows >= cfg$epoch_min_windows) {
    nul <- timing_stack_null_share(lc$time, lc$flux, lc$width, centres, ks, seed$depth, seed$duration, lc$sigma,
                                   seed$period, cfg,
                                   seed = cfg$epoch_inject_seed + 1000L * variant_index + 100L * sector_index + 50L)
  }
  tibble::tibble(
    sector = as.integer(lc$sector), status = status, n_predicted = length(ks), n_windows = fit$n_windows,
    k_ref = fit$k_ref, centre = centre, mid = centre + fit$delta, delta = fit$delta, dchi2 = fit$dchi2,
    formal_err_d = fit$formal_err, sigma_d = cal$sigma, bias_d = cal$bias, n_trials = cal$n_trials,
    n_accept = cal$n_accept, null_n = nul$null_n, null_share = nul$null_share
  )
}

# Is the cycle count settled (Rule 4)? TRUE when the second-best count's delta chi-squared, divided by
# max(1, chi-squared per degree of freedom), is at least epoch_settle_dchi2; TRUE when there is no second count.
# `chi2_red` NA (no degrees of freedom) counts as 1.
timing_cycle_settled <- function(dchi2_second, chi2_red, cfg) {
  is.na(dchi2_second) | dchi2_second / pmax(1, chi2_red, na.rm = TRUE) >= cfg$epoch_settle_dchi2
}

# The entry of each sector for one variant (Rule 1). `n_timed`: named by sector, the timed transits of 0024's table;
# `stacks`: timing_sector_epoch() rows (sector, status) of the sectors that needed one. Returns sector, entry
# (per_transit, stacked, none) and the status that decided it.
timing_epoch_entries <- function(n_timed, stacks, cfg) {
  sectors <- as.integer(names(n_timed))
  kind <- vapply(seq_along(sectors), function(i) {
    if (n_timed[[i]] >= cfg$timing_min_sector_times) {
      return(c("per_transit", "timed"))
    }
    st <- stacks$status[stacks$sector == sectors[i]]
    if (length(st) == 1L && identical(st, "stacked")) c("stacked", st) else c("none", if (length(st) == 1L) st else "no_stack")
  }, character(2))
  tibble::tibble(sector = sectors, entry = kind[1L, ], reason = kind[2L, ])
}

# The times that enter an ephemeris, one table for all sectors of one variant: a per_transit sector's timed
# transits as 0024 wrote them, a stacked sector's one epoch (status "timed" so that timing_fit_ephemeris() reads it),
# nothing for a sector with no entry. `times`: 0024's times of this variant; `stacks`: this variant's epochs.
timing_epoch_entry_times <- function(times, stacks, entries) {
  cols <- c("sector", "k", "centre", "mid", "sigma_d", "status")
  rows <- lapply(seq_len(nrow(entries)), function(i) {
    s <- entries$sector[i]
    if (entries$entry[i] == "per_transit") {
      d <- times[times$sector == s & times$status == "timed", cols, drop = FALSE]
    } else if (entries$entry[i] == "stacked") {
      d <- stacks[stacks$sector == s, , drop = FALSE]
      d <- tibble::tibble(sector = s, k = d$k_ref, centre = d$centre, mid = d$mid, sigma_d = d$sigma_d, status = "timed")
    } else {
      d <- times[0, cols, drop = FALSE]
    }
    d
  })
  dplyr::bind_rows(rows)
}

# Times needed from each fitted sector, by its entry (per_transit: timing_min_sector_times; stacked:
# epoch_stack_times), named by sector; NA for a sector with no entry.
timing_epoch_min_times <- function(entries, sectors, cfg) {
  kind <- entries$entry[match(sectors, entries$sector)]
  stats::setNames(ifelse(kind == "per_transit", cfg$timing_min_sector_times,
                         ifelse(kind == "stacked", cfg$epoch_stack_times, NA_integer_)), as.character(sectors))
}

# Score observed times `obs` (k, centre, mid, sigma_d) of one sector against the ephemeris `eph` (Rule 5; the matching
# and chance calculation of timing_holdout()). `kind`: the entry of the sector (decides how many matches PASS needs).
# Returns list(outcome, reason, n_matched, share, chance_p, matches).
timing_epoch_score <- function(obs, eph, kind, held, cfg) {
  n_pred <- round((obs$mid - eph$t0) / eph$period)
  pred <- eph$t0 + n_pred * eph$period
  sig_pred <- sqrt(pmax(0, eph$t0_err^2 + n_pred^2 * eph$period_err^2 + 2 * n_pred * eph$cov))
  sig_comb <- sqrt(obs$sigma_d^2 + sig_pred^2)
  oc <- obs$mid - pred
  matched <- abs(oc) <= cfg$timing_match_k * sig_comb
  w <- cfg$timing_window_d
  lo <- pmax(pred - cfg$timing_match_k * sig_comb, obs$centre - w)
  hi <- pmin(pred + cfg$timing_match_k * sig_comb, obs$centre + w)
  chance <- pmax(0, hi - lo) / (2 * w)
  n_m <- sum(matched)
  share <- n_m / nrow(obs)
  cp <- timing_pb_tail(chance, n_m)
  need <- if (identical(kind, "stacked")) cfg$epoch_stack_times else cfg$timing_min_matched
  settled <- timing_cycle_settled(eph$dchi2_second, eph$chi2_red, cfg)
  strong <- share >= cfg$timing_pass_frac
  if (strong && n_m >= need && cp <= cfg$timing_chance_alpha) {
    outcome <- "PASS"
    why <- sprintf("%d of %d matched; chance probability %.3g", n_m, nrow(obs), cp)
  } else if (strong) {
    outcome <- "INDETERMINATE"
    why <- sprintf("%d of %d matched, but chance is not excluded (at least %d matched and chance probability at most %g needed; got %.3g)",
                   n_m, nrow(obs), need, cfg$timing_chance_alpha, cp)
  } else if (settled) {
    outcome <- "FAIL"
    why <- sprintf("%d of %d matched; the cycle count is settled, so the prediction was sharp and missed", n_m, nrow(obs))
  } else {
    outcome <- "INDETERMINATE"
    why <- sprintf("%d of %d matched; the cycle count is not settled, so the chosen one may be the wrong alias", n_m, nrow(obs))
  }
  list(outcome = outcome, reason = why, n_matched = n_m, share = share, chance_p = cp,
       matches = tibble::tibble(held_sector = as.integer(held), sector_k = obs$k, centre = obs$centre,
                                observed = obs$mid, sigma_obs = obs$sigma_d, predicted = pred, sigma_pred = sig_pred,
                                oc = oc, sigma_comb = sig_comb, n_sigma = oc / sig_comb, matched = matched,
                                chance = chance))
}

# The ephemeris fit shared by the real hold-out and the placebo one: on the entries of `fit_sectors`.
timing_epoch_fit <- function(entry_times, entries, seeds, fit_sectors, claimed_period, tol, cfg) {
  need <- timing_epoch_min_times(entries, sort(fit_sectors), cfg)
  if (anyNA(need)) {
    return(list(ok = FALSE, reason = sprintf("no entry in sector %s (%s)", paste(names(need)[is.na(need)], collapse = ", "),
                                             paste(entries$reason[match(as.integer(names(need)[is.na(need)]), entries$sector)], collapse = ", "))))
  }
  timing_fit_ephemeris(entry_times, seeds, fit_sectors, claimed_period, tol, cfg, min_times = need)
}

# One hold-out under plan 0025 (Rule 5): fit on `fit_sectors`' entries, predict and score the held-out sector's.
# Returns list(row, matches) like timing_holdout().
timing_epoch_holdout <- function(entry_times, entries, seeds, held, fit_sectors, claimed_period, tol, cfg) {
  eph <- timing_epoch_fit(entry_times, entries, seeds, fit_sectors, claimed_period, tol, cfg)
  kind <- entries$entry[entries$sector == held]
  obs <- entry_times[entry_times$sector == held, , drop = FALSE]
  fitted <- isTRUE(eph$ok)
  row <- function(outcome, reason, n_matched = NA_integer_, share = NA_real_, cp = NA_real_) {
    tibble::tibble(held_sector = as.integer(held), fit_sectors = paste(sort(fit_sectors), collapse = ";"),
                   held_entry = kind, n_fit_times = if (fitted) eph$n_times else NA_integer_,
                   n_held_times = nrow(obs), n_alias = if (fitted) eph$n_alias else NA_integer_,
                   settled = if (fitted) timing_cycle_settled(eph$dchi2_second, eph$chi2_red, cfg) else NA,
                   outcome = outcome, reason = reason, n_matched = n_matched, matched_share = share, chance_p = cp)
  }
  empty <- tibble::tibble(held_sector = integer(), sector_k = integer(), centre = numeric(), observed = numeric(),
                          sigma_obs = numeric(), predicted = numeric(), sigma_pred = numeric(), oc = numeric(),
                          sigma_comb = numeric(), n_sigma = numeric(), matched = logical(), chance = numeric())
  if (!fitted) {
    return(list(row = row("INDETERMINATE", paste("ephemeris not fitted:", eph$reason)), matches = empty))
  }
  need <- if (identical(kind, "stacked")) cfg$epoch_stack_times else cfg$timing_min_holdout_times
  if (nrow(obs) < need || identical(kind, "none")) {
    return(list(row = row("INDETERMINATE", sprintf("%d entry times in the held-out sector; at least %d needed (entry %s)",
                                                   nrow(obs), need, kind)), matches = empty))
  }
  sc <- timing_epoch_score(obs, eph, kind, held, cfg)
  list(row = row(sc$outcome, sc$reason, sc$n_matched, sc$share, sc$chance_p), matches = sc$matches)
}

# The placebo hold-out of one negative variant (Rule 6): the real ephemeris fitted on the real entries of
# `fit_sectors`, scored against `placebo` (k, centre, mid) of the held-out sector in the variant, with the sector's real
# sigma `sigma_real`. reached: the real ephemeris exists and the placebo has at least as many times as the real entry
# of the held-out sector requires.
timing_epoch_negative <- function(variant, entry_times, entries, seeds, held, fit_sectors, placebo, sigma_real,
                                  claimed_period, tol, cfg) {
  eph <- timing_epoch_fit(entry_times, entries, seeds, fit_sectors, claimed_period, tol, cfg)
  kind <- entries$entry[entries$sector == held]
  fitted <- isTRUE(eph$ok)
  need <- if (identical(kind, "stacked")) cfg$epoch_stack_times else cfg$timing_min_holdout_times
  reached <- fitted && nrow(placebo) >= need && !identical(kind, "none")
  sc <- if (reached) {
    placebo$sigma_d <- sigma_real
    timing_epoch_score(placebo, eph, kind, held, cfg)
  }
  tibble::tibble(
    variant = variant, held_sector = as.integer(held), fit_sectors = paste(sort(fit_sectors), collapse = ";"),
    held_entry = kind, real_ephemeris = fitted, n_placebo_times = nrow(placebo), n_required = as.integer(need),
    reached = reached, n_matched = if (reached) sc$n_matched else NA_integer_,
    chance_p = if (reached) sc$chance_p else NA_real_,
    outcome = if (reached) sc$outcome else "INDETERMINATE",
    reason = if (reached) sc$reason else if (!fitted) paste("no real ephemeris to score against:", eph$reason) else
      sprintf("%d placebo times; at least %d needed", nrow(placebo), need)
  )
}

# The check on the negative control (Rule 6): PASS when every placebo hold-out was reached, FAIL when one with a real
# ephemeris was not (its placebo had too few times), INDETERMINATE when a real ephemeris was missing or there are no
# placebo rows. Returns list(status, n_reached, n_total, reason).
timing_epoch_negative_check <- function(neg) {
  n <- nrow(neg)
  if (n == 0L) {
    return(list(status = "INDETERMINATE", n_reached = 0L, n_total = 0L, reason = "no placebo hold-out rows"))
  }
  short <- neg$real_ephemeris & !neg$reached
  nofit <- !neg$real_ephemeris
  status <- if (any(short)) "FAIL" else if (any(nofit)) "INDETERMINATE" else "PASS"
  list(status = status, n_reached = sum(neg$reached), n_total = n,
       reason = switch(status,
                       FAIL = sprintf("%d of %d placebo hold-outs were not scored (too few placebo times)", sum(short), n),
                       INDETERMINATE = sprintf("%d of %d placebo hold-outs had no real ephemeris to score against", sum(nofit), n),
                       PASS = sprintf("all %d placebo hold-outs were scored", n)))
}

# Stops the pipeline when the check FAILs (a negative control that was not scored cannot show that noise is rejected);
# returns the check's status otherwise.
timing_epoch_assert_negative <- function(neg) {
  chk <- timing_epoch_negative_check(neg)
  if (identical(chk$status, "FAIL")) {
    cli::cli_abort(c("x" = "The negative control was not scored: {chk$reason}.",
                     "i" = "A negative control that never reaches the scoring step cannot show that noise is rejected (plans/0025, Rule 6)."))
  }
  chk$status
}

# The tables of plan 0025 for one candidate: stacks (entry and stack of every variant and sector), ephemeris, holdout,
# matches (the real hold-outs) and negative (the placebo hold-outs). `prepared`: timing_prepare_sector() results;
# `times`: plan 0024's times table (all variants); `cfg_timing`, `cfg_epoch`: the two stages' settings.
timing_epoch_run <- function(prepared, times, claimed_period, tol, cfg_timing, cfg_epoch, variants = TIMING_VARIANTS) {
  cfg <- c(cfg_timing, cfg_epoch)
  sectors <- vapply(prepared, `[[`, integer(1), "sector")
  seeds0 <- lapply(prepared, timing_seed, claimed_period = claimed_period, tol = tol)
  var_data <- lapply(variants, function(v) timing_variant(prepared, seeds0, v, cfg))
  names(var_data) <- variants
  n_timed <- function(v) {
    stats::setNames(vapply(sectors, function(s) sum(times$variant == v & times$sector == s & times$status == "timed"),
                           integer(1)), sectors)
  }
  # the sectors that need a stack are those 0024 leaves with too few timed transits in the real light curves
  need_stack <- sectors[n_timed("real") < cfg$timing_min_sector_times]
  stacks <- dplyr::bind_rows(lapply(seq_along(variants), function(vi) {
    v <- var_data[[vi]]
    dplyr::bind_rows(lapply(seq_along(sectors), function(si) {
      if (!(sectors[si] %in% need_stack)) return(NULL)
      timing_tag(timing_sector_epoch(v$lcs[[si]], v$seeds[[si]], cfg, variant_index = vi, sector_index = si), variants[vi])
    }))
  }))
  seeds_of <- function(v) {
    tibble::tibble(sector = sectors, t0 = vapply(var_data[[v]]$seeds, `[[`, numeric(1), "t0"),
                   period = vapply(var_data[[v]]$seeds, `[[`, numeric(1), "period"))
  }
  stk <- function(v) stacks[stacks$variant == v, , drop = FALSE]
  tms <- function(v) times[times$variant == v, , drop = FALSE]

  real_entries <- timing_epoch_entries(n_timed("real"), stk("real"), cfg)
  real_times <- timing_epoch_entry_times(tms("real"), stk("real"), real_entries)
  real_seeds <- seeds_of("real")

  # entry table: every variant and sector, with the real entry that decides how a placebo is scored
  entry_rows <- dplyr::bind_rows(lapply(variants, function(v) {
    nt <- n_timed(v)
    d <- tibble::tibble(variant = v, sector = sectors, entry = real_entries$entry, n_timed = as.integer(nt),
                        stack_status = ifelse(sectors %in% need_stack, NA_character_, "not needed"))
    s <- stk(v)
    for (i in seq_along(sectors)) {
      if (sectors[i] %in% need_stack) d$stack_status[i] <- s$status[s$sector == sectors[i]]
    }
    cols <- c("n_windows", "k_ref", "centre", "mid", "delta", "dchi2", "sigma_d", "bias_d", "n_accept",
              "null_n", "null_share")
    for (cn in cols) d[[cn]] <- s[[cn]][match(sectors, s$sector)]
    d
  }))

  eph_row <- function(id, fit_sectors) {
    e <- timing_epoch_fit(real_times, real_entries, real_seeds, fit_sectors, claimed_period, tol, cfg)
    # span of the fitted mid-times (days), computed before tibble() so that its column `fit_sectors` does not mask the argument
    span <- if (e$ok) diff(range(real_times$mid[real_times$sector %in% fit_sectors])) else NA_real_
    tibble::tibble(
      fit = id, fit_sectors = paste(sort(fit_sectors), collapse = ";"),
      n_times = if (e$ok) e$n_times else NA_integer_,
      t0 = if (e$ok) e$t0 else NA_real_, t0_err = if (e$ok) e$t0_err else NA_real_,
      period = if (e$ok) e$period else NA_real_, period_err = if (e$ok) e$period_err else NA_real_,
      chi2 = if (e$ok) e$chi2 else NA_real_, dof = if (e$ok) e$dof else NA_integer_,
      chi2_red = if (e$ok) e$chi2_red else NA_real_, n_hyp = if (e$ok) e$n_hyp else NA_integer_,
      n_alias = if (e$ok) e$n_alias else NA_integer_,
      dchi2_second = if (e$ok) e$dchi2_second else NA_real_,
      settled = if (e$ok) timing_cycle_settled(e$dchi2_second, e$chi2_red, cfg) else NA,
      span_d = span,
      epoch0_sector = if (e$ok) e$epoch0_sector else NA_integer_,
      epoch0_k = if (e$ok) e$epoch0_k else NA_integer_,
      reason = if (e$ok) NA_character_ else e$reason
    )
  }
  eph <- dplyr::bind_rows(c(
    list(eph_row("all", sectors)),
    if (length(sectors) >= 3L) lapply(sectors, function(h) eph_row(sprintf("holdout_s%d", h), setdiff(sectors, h)))
  ))
  ho <- if (length(sectors) >= 3L) lapply(sectors, function(h) {
    timing_epoch_holdout(real_times, real_entries, real_seeds, h, setdiff(sectors, h), claimed_period, tol, cfg)
  }) else list()

  # placebo times of one negative variant and held-out sector (Rule 6) and the real sector's sigma
  sigma_real <- function(h) {
    r <- real_times[real_times$sector == h, ]
    if (nrow(r) == 0L) NA_real_ else stats::median(r$sigma_d)
  }
  placebo <- function(v, h) {
    kind <- real_entries$entry[real_entries$sector == h]
    if (identical(kind, "stacked")) {
      s <- stk(v)
      s <- s[s$sector == h & !is.na(s$mid), , drop = FALSE]
      tibble::tibble(k = s$k_ref, centre = s$centre, mid = s$mid)
    } else {
      t <- tms(v)
      t <- t[t$sector == h & !is.na(t$mid), , drop = FALSE]
      tibble::tibble(k = t$k, centre = t$centre, mid = t$mid)
    }
  }
  negative <- if (length(sectors) >= 3L) {
    dplyr::bind_rows(lapply(setdiff(variants, "real"), function(v) {
      dplyr::bind_rows(lapply(sectors, function(h) {
        timing_epoch_negative(v, real_times, real_entries, real_seeds, h, setdiff(sectors, h), placebo(v, h),
                              sigma_real(h), claimed_period, tol, cfg)
      }))
    }))
  } else {
    tibble::tibble()
  }
  list(
    stacks = entry_rows,
    ephemeris = eph,
    holdout = dplyr::bind_rows(lapply(ho, `[[`, "row")),
    matches = dplyr::bind_rows(lapply(ho, `[[`, "matches")),
    negative = negative
  )
}
