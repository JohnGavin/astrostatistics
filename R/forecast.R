# A frozen forecast of the Sector 110 transits of signal A with an honest uncertainty, scored by the CDF at the observed time
# (plans/0026-s110-forecast.md; ISSUES.md #27). Written from scratch for this pipeline.
#
# The method: plan 0025's cycle-count hypotheses (timing_fit_ephemeris(), unchanged: it now also returns the list it
# already built) are weighted by exp(-(chi2 - chi2_min) / (2 s^2)), s^2 = max(1, reduced chi-squared of the best one); a
# transit's forecast is the mixture of normals with the hypotheses' means and s^2-scaled variances. The "naive" forecast
# is the best hypothesis alone with the errors the ephemeris table quotes. Pure functions: the settings come in as `cfg`
# (cfg_forecast), never CONFIG; the timing and epoch settings as cfg_timing and cfg_timing_epoch. Times are BTJD (days).
#
# Which transit is "transit n": the hypotheses count cycles differently between the fitted sectors, so the same raw
# index n is a different physical transit in each of them. A forecast of "cycle n" is therefore labelled by the BEST
# hypothesis' index, and hypothesis i forecasts the SAME physical transit: the cycle n_i of its own line that lands nearest
# the time the best hypothesis predicts for cycle n, n_i = round((t_best(n) - t0_i) / P_i), recorded as n_hyp_cycle.
# Counting from the last fitted sector (n + the offset difference) is wrong far from it: the periods differ, so after
# hundreds of cycles that index lands several periods from the best one's transit (GitHub #30 finding 3, #31 finding 1).

# ---- the mixture ----------------------------------------------------------------------------------------------------

# CDF of the mixture sum_i w_i N(mean_i, sd_i^2) at each x.
forecast_mixture_cdf <- function(x, mean, sd, w) {
  vapply(x, function(xx) sum(w * stats::pnorm((xx - mean) / sd)), numeric(1))
}

# Log predictive density of the mixture at x (a single value).
forecast_mixture_logpdf <- function(x, mean, sd, w) {
  log(sum(w * stats::dnorm(x, mean, sd)))
}

# The p-quantile of the mixture, by root search on its CDF between 12 sd below the lowest and above the highest mean.
forecast_mixture_quantile <- function(p, mean, sd, w, tol) {
  lo <- min(mean - 12 * sd)
  hi <- max(mean + 12 * sd)
  vapply(p, function(pp) {
    stats::uniroot(function(x) forecast_mixture_cdf(x, mean, sd, w) - pp, c(lo, hi), tol = tol)$root
  }, numeric(1))
}

# ---- time ------------------------------------------------------------------------------------------------------------

# BTJD -> UTC (POSIXct): the Julian date (BTJD plus the offset) on the TDB scale, minus TDB - UTC. The barycentric
# correction (up to about 8 minutes, depends on the sky position and the date) is NOT applied: this is the calendar reading
# the pre-registered record uses, not a timing claim.
forecast_btjd_to_utc <- function(btjd, cfg) {
  as.POSIXct((btjd + cfg$forecast_btjd_offset - cfg$forecast_unix_epoch_jd) * 86400 - cfg$forecast_tdb_minus_utc_s,
             origin = "1970-01-01", tz = "UTC")
}

# UTC text -> BTJD (the inverse of forecast_btjd_to_utc()).
forecast_utc_to_btjd <- function(text, cfg) {
  t <- as.POSIXct(text, tz = "UTC", format = "%Y-%m-%d %H:%M:%S")
  if (anyNA(t)) {
    cli::cli_abort(c("x" = "A time {.val {text[is.na(t)]}} is not {.code YYYY-MM-DD HH:MM:SS} (UTC)."))
  }
  (as.numeric(t) + cfg$forecast_tdb_minus_utc_s) / 86400 + cfg$forecast_unix_epoch_jd - cfg$forecast_btjd_offset
}

# UTC text, to the minute, of BTJD times (what the tables and the dashboard show); NA stays NA.
forecast_utc_text <- function(btjd, cfg) {
  format(forecast_btjd_to_utc(btjd, cfg), "%Y-%m-%d %H:%M", tz = "UTC")
}

# ---- the mixture of one ephemeris fit -------------------------------------------------------------------------------

# The scale s and the alias weights of a fit (timing_fit_ephemeris()'s result, with its `hypotheses`). Returns
# list(ok, reason, s, hyp, best): `hyp` the hypotheses kept, with their normalised weight w (columns hyp, t0, period,
# var_t0, var_p, cov, chi2, w, off), `best` the row of `hyp` with the lowest chi-squared, `off` the offset of the last
# fitted sector. ok FALSE (with the reason) when there is nothing to mix: INDETERMINATE, never a made-up forecast.
forecast_aliases <- function(eph, cfg) {
  no <- function(why) list(ok = FALSE, reason = why, s = NA_real_, hyp = NULL, best = NA_integer_)
  if (!isTRUE(eph$ok)) {
    return(no(paste("ephemeris not fitted:", eph$reason)))
  }
  hyp <- eph$hypotheses
  if (is.null(hyp) || nrow(hyp) == 0L) {
    return(no("the fit has no cycle-count hypotheses"))
  }
  if (!is.finite(eph$chi2_red)) {
    return(no("no degrees of freedom: the scatter of the fit cannot be measured"))
  }
  off_cols <- grep("^off_", names(hyp), value = TRUE)
  last <- off_cols[which.max(as.integer(sub("^off_", "", off_cols)))]
  s2 <- max(cfg$forecast_scale_floor, eph$chi2_red)
  w <- exp(-(hyp$chi2 - min(hyp$chi2)) / (2 * s2))
  w <- w / sum(w)
  keep <- w >= cfg$forecast_weight_cut
  if (!any(keep)) {
    return(no("every hypothesis has a weight below the cut"))
  }
  hyp <- hyp[keep, , drop = FALSE]
  hyp$w <- w[keep] / sum(w[keep])
  hyp$off <- hyp[[last]]
  list(ok = TRUE, reason = NA_character_, s = sqrt(s2), hyp = hyp, best = which.min(hyp$chi2))
}

# The components of the mixture for the transit that is cycle `n` of the best hypothesis: per kept hypothesis its
# weight, mean and sd (days). Hypothesis i uses the cycle n_hyp_cycle of its own line nearest the best hypothesis' time for
# cycle n, so every mean is within half a period of the others. Returns a table with one row per hypothesis, ordered by
# weight (alias 1 = heaviest).
forecast_components <- function(al, n, cfg) {
  h <- al$hyp
  t_target <- h$t0[al$best] + n * h$period[al$best]
  ni <- round((t_target - h$t0) / h$period)
  var <- al$s^2 * (h$var_t0 + ni^2 * h$var_p + 2 * ni * h$cov)
  out <- tibble::tibble(hyp = h$hyp, weight = h$w, n_hyp_cycle = ni, mean = h$t0 + ni * h$period, sd = sqrt(pmax(0, var)))
  out <- out[order(-out$weight), , drop = FALSE]
  out$alias <- seq_len(nrow(out))
  out[, c("alias", "hyp", "weight", "n_hyp_cycle", "mean", "sd")]
}

# Median and central intervals of a mixture (one row): median, lo68, hi68, lo95, hi95.
forecast_interval_row <- function(comp, cfg) {
  inner <- (1 - cfg$forecast_inner) / 2
  outer <- (1 - cfg$forecast_outer) / 2
  q <- forecast_mixture_quantile(c(0.5, inner, 1 - inner, outer, 1 - outer), comp$mean, comp$sd, comp$weight,
                                 cfg$forecast_quantile_tol_d)
  tibble::tibble(median = q[1], lo68 = q[2], hi68 = q[3], lo95 = q[4], hi95 = q[5])
}

# The naive forecast of cycle n: the best hypothesis alone, with the errors the ephemeris table quotes (t0_err and
# period_err scaled by the fit's own sqrt(chi2/dof) when that is above 1; plan 0026 item 5). One normal.
forecast_naive_components <- function(eph, n) {
  sd <- sqrt(max(0, eph$t0_err^2 + n^2 * eph$period_err^2 + 2 * n * eph$cov))
  tibble::tibble(alias = 1L, hyp = NA_integer_, weight = 1, n_hyp_cycle = n, mean = eph$t0 + n * eph$period, sd = sd)
}

# Forecasts of the cycles `n` (of the best hypothesis' index): list(ok, reason, forecasts, components). `forecasts`
# has one row per source ("ours", "ours_naive") and cycle; `components` one row per source, cycle and alias.
forecast_cycles <- function(eph, al, n, cfg) {
  if (!isTRUE(al$ok)) {
    return(list(ok = FALSE, reason = al$reason, forecasts = tibble::tibble(), components = tibble::tibble()))
  }
  rows <- list()
  comps <- list()
  for (k in n) {
    for (src in c("ours", "ours_naive")) {
      comp <- if (src == "ours") forecast_components(al, k, cfg) else forecast_naive_components(eph, k)
      rows[[length(rows) + 1L]] <- dplyr::bind_cols(
        tibble::tibble(source = src, cycle = as.integer(k)), forecast_interval_row(comp, cfg),
        tibble::tibble(scale_s = if (src == "ours") al$s else NA_real_, n_alias = nrow(comp)))
      comps[[length(comps) + 1L]] <- dplyr::bind_cols(tibble::tibble(source = src, cycle = as.integer(k)), comp)
    }
  }
  list(ok = TRUE, reason = NA_character_, forecasts = dplyr::bind_rows(rows), components = dplyr::bind_rows(comps))
}

# The cycles whose mixture median falls inside [start, end] (BTJD): candidates are the best hypothesis' own cycles
# in the window, widened by `slack` cycles each side (the alias spread can move a median by a cycle or more).
forecast_window_cycles <- function(eph, al, start, end, cfg, slack = 2L) {
  if (!isTRUE(al$ok)) {
    return(integer())
  }
  lo <- floor((start - eph$t0) / eph$period) - slack
  hi <- ceiling((end - eph$t0) / eph$period) + slack
  cand <- seq(lo, hi)
  med <- vapply(cand, function(k) forecast_interval_row(forecast_components(al, k, cfg), cfg)$median, numeric(1))
  as.integer(cand[med >= start & med <= end])
}

# ---- the other forecast: the pre-registered times --------------------------------------------------------------------

# The pre-registered signal-A times (fetch_prereg_ephemeris()'s result) as forecast rows, labelled with the cycle of the
# best hypothesis nearest in time. They carry no bounds: the parser keeps only P, T0 and the epochs, so they are a
# point forecast (scored by absolute error, no CDF at the observed time). Zero rows (and the reason) when the source was not read.
forecast_prereg_rows <- function(prereg, eph) {
  empty <- tibble::tibble(source = character(), cycle = integer(), median = numeric(), lo68 = numeric(), hi68 = numeric(),
                          lo95 = numeric(), hi95 = numeric(), scale_s = numeric(), n_alias = integer())
  if (!identical(prereg$status, "ok") || !isTRUE(eph$ok)) {
    return(empty)
  }
  tc <- prereg$epochs_a$tc_btjd
  tibble::tibble(source = "prereg", cycle = as.integer(round((tc - eph$t0) / eph$period)), median = tc,
                 lo68 = NA_real_, hi68 = NA_real_, lo95 = NA_real_, hi95 = NA_real_, scale_s = NA_real_,
                 n_alias = NA_integer_)
}

# The pre-registered record's signal B times (prereg_b_from_text()'s result) as forecast rows: signal B, the same example as
# our B rows, source "prereg", cycle = the record's own epoch number (there is no ephemeris of ours for B to label them),
# no bounds (a point forecast), inside the Sector 110 window, and a `note` on the row (cfg_b: signal_b_prereg_note when a B
# forecast of ours exists, signal_b_prereg_note_none when it does not). Zero rows when the record was not read or has no B.
forecast_prereg_b_rows <- function(prereg_b, tic, cfg, cfg_b, no_b_forecast) {
  if (is.null(prereg_b) || !identical(prereg_b$status, "ok") || !isTRUE(prereg_b$present) || nrow(prereg_b$epochs_b) == 0L) {
    return(NULL)
  }
  start <- forecast_utc_to_btjd(cfg$forecast_s110_start_utc, cfg)
  end <- forecast_utc_to_btjd(cfg$forecast_s110_end_utc, cfg)
  e <- prereg_b$epochs_b
  e <- e[e$tc_btjd >= start & e$tc_btjd <= end, , drop = FALSE]
  if (nrow(e) == 0L) {
    return(NULL)
  }
  tibble::tibble(example = cfg_b$signal_b_example, star = tic, signal = cfg_b$signal_b_signal, source = "prereg",
                 sector = as.integer(cfg$forecast_s110_sector), cycle = e$epoch, median = e$tc_btjd, lo68 = NA_real_, hi68 = NA_real_,
                 lo95 = NA_real_, hi95 = NA_real_, scale_s = NA_real_, n_alias = NA_integer_, frozen_sha256 = NA_character_,
                 note = if (no_b_forecast) cfg_b$signal_b_prereg_note_none else cfg_b$signal_b_prereg_note,
                 ours_label = if (no_b_forecast) cfg$forecast_b_none_label else NA_character_)
}

# The pre-registered times as one-component forecasts: for each forecast row of source "prereg", the stated sigma (days) of the
# record's epoch of the same signal whose time is within cfg$forecast_prereg_match_tol_d of it. A time with no such epoch, or
# with no finite sigma, gets no component (the page then shows the time without a bar). Zero rows when `unc` is NULL or empty.
forecast_prereg_components <- function(forecasts, unc, cfg) {
  empty <- tibble::tibble(example = character(), source = character(), cycle = integer(), alias = integer(),
                          weight = numeric(), mean = numeric(), sd = numeric())
  if (is.null(unc) || is.null(unc$epochs) || nrow(unc$epochs) == 0L) {
    return(empty)
  }
  pre <- forecasts[forecasts$source == "prereg" & is.finite(forecasts$median), , drop = FALSE]
  rows <- lapply(seq_len(nrow(pre)), function(i) {
    e <- unc$epochs[unc$epochs$signal == pre$signal[i] & is.finite(unc$epochs$sigma_d) &
                      abs(unc$epochs$tc_btjd - pre$median[i]) <= cfg$forecast_prereg_match_tol_d, , drop = FALSE]
    if (nrow(e) != 1L) {
      return(NULL)
    }
    tibble::tibble(example = pre$example[i], source = "prereg", cycle = as.integer(pre$cycle[i]), alias = 1L, weight = 1,
                   mean = pre$median[i], sd = e$sigma_d)
  })
  dplyr::bind_rows(empty, rows)
}

# ---- scoring ---------------------------------------------------------------------------------------------------------

# The CDF at the observed time of an observation (t_obs, sigma_obs) under a mixture: sum_i w_i Phi((t_obs - mu_i) / sqrt(sd_i^2 + sigma_obs^2)).
# NA when the mixture is empty or any input is not finite.
forecast_cdf_at_obs <- function(t_obs, sigma_obs, comp) {
  if (nrow(comp) == 0L || !is.finite(t_obs) || !is.finite(sigma_obs)) {
    return(NA_real_)
  }
  sum(comp$weight * stats::pnorm((t_obs - comp$mean) / sqrt(comp$sd^2 + sigma_obs^2)))
}

# Log predictive density at t_obs: the mixture with each component widened by sigma_obs.
forecast_logscore <- function(t_obs, sigma_obs, comp) {
  if (nrow(comp) == 0L || !is.finite(t_obs) || !is.finite(sigma_obs)) {
    return(NA_real_)
  }
  forecast_mixture_logpdf(t_obs, comp$mean, sqrt(comp$sd^2 + sigma_obs^2), comp$weight)
}

# The outcome of the sector epoch's CDF at the observed time (plan 0026, dated note 2026-11-11 item 3): INDETERMINATE (reason "too wide") when the
# central outer interval (width_d, days) is wider than cfg$forecast_wide_period_share of the period (period_d, days), because
# such a forecast cannot be contradicted; otherwise PASS inside [lo, hi] and FAIL outside; INDETERMINATE (with the reason)
# when there is no CDF at the observed time or the width cannot be judged. Returns list(outcome, reason).
forecast_outcome <- function(cdf_at_obs, cfg, why_missing = "no CDF at the observed time could be computed", width_d = NA_real_,
                             period_d = NA_real_) {
  if (!is.finite(width_d) || !is.finite(period_d)) {
    return(list(outcome = "INDETERMINATE", reason = "the width of the forecast, or the period it is compared with, is not known"))
  }
  limit <- cfg$forecast_wide_period_share * period_d
  if (width_d > limit) {
    return(list(outcome = "INDETERMINATE",
                reason = sprintf("too wide: the central %g%% interval is %.2f d, wider than %g of the period (%.2f d)",
                                 100 * cfg$forecast_outer, width_d, cfg$forecast_wide_period_share, limit)))
  }
  if (!is.finite(cdf_at_obs)) {
    return(list(outcome = "INDETERMINATE", reason = why_missing))
  }
  inside <- cdf_at_obs >= cfg$forecast_cdf_at_obs_lo && cdf_at_obs <= cfg$forecast_cdf_at_obs_hi
  list(outcome = if (inside) "PASS" else "FAIL",
       reason = sprintf("CDF at the observed time %.3f is %s [%g, %g]", cdf_at_obs, if (inside) "inside" else "outside", cfg$forecast_cdf_at_obs_lo, cfg$forecast_cdf_at_obs_hi))
}

# One score row: forecast `fc` (a forecasts row) with its components, against one observation. A point forecast (no
# bounds) gets the absolute error only. `primary` marks the sector epoch, the only row that carries an outcome. `period_d`
# is the period the interval width is compared with; `post_hoc` says the width rule was set after the result was seen (the
# Sector 98 backtest), and is recorded on every row that carries an outcome.
forecast_score_row <- function(fc, comp, obs, cfg, period_d = NA_real_, post_hoc = FALSE) {
  point <- is.na(fc$lo68)
  cdf_at_obs <- if (point) NA_real_ else forecast_cdf_at_obs(obs$t_obs, obs$sigma_obs, comp)
  # the naive forecast is never the score of record (plan 0026 item 5): it gets the numbers but no outcome
  primary <- identical(obs$kind, "epoch") && identical(fc$source, "ours")
  oc <- if (primary && !point) {
    forecast_outcome(cdf_at_obs, cfg, if (nrow(comp) == 0L) "the mixture has no components" else "no CDF at the observed time could be computed",
                     width_d = fc$hi95 - fc$lo95, period_d = period_d)
  } else {
    list(outcome = NA_character_, reason = NA_character_)
  }
  tibble::tibble(
    example = obs$example, source = fc$source, kind = obs$kind, sector = obs$sector, cycle = fc$cycle,
    cdf_at_obs = cdf_at_obs, log_score = if (point) NA_real_ else forecast_logscore(obs$t_obs, obs$sigma_obs, comp),
    abs_error = abs(obs$t_obs - fc$median),
    inside_68 = if (point) NA else obs$t_obs >= fc$lo68 && obs$t_obs <= fc$hi68,
    inside_95 = if (point) NA else obs$t_obs >= fc$lo95 && obs$t_obs <= fc$hi95,
    outcome = oc$outcome, reason = oc$reason, post_hoc = isTRUE(post_hoc) && !is.na(oc$outcome)
  )
}

# Score every observation (rows of `obs`: kind, sector, t_obs, sigma_obs, cycle, example) against the forecasts of its
# cycle, for every source that has one. `fc`: forecast rows; `comps`: components. Returns the scores table.
forecast_score_all <- function(fc, comps, obs, cfg, period_d = NA_real_, post_hoc = FALSE) {
  rows <- lapply(seq_len(nrow(obs)), function(i) {
    f <- fc[fc$cycle == obs$cycle[i], , drop = FALSE]
    dplyr::bind_rows(lapply(seq_len(nrow(f)), function(j) {
      cm <- comps[comps$source == f$source[j] & comps$cycle == f$cycle[j], , drop = FALSE]
      forecast_score_row(f[j, ], cm, obs[i, ], cfg, period_d, post_hoc)
    }))
  })
  dplyr::bind_rows(rows)
}

# ---- example 2: the backtest ----------------------------------------------------------------------------------------

# The observations of the held-out sector: its timed transits (rows of plan 0024's times, status "timed") and, when it
# has one, its stacked sector epoch (timing_sector_epoch()'s row, status "stacked"). A held-out sector with no epoch
# still gets an epoch row, with status and t_obs NA, so the outcome is INDETERMINATE with its reason, not absent.
# Cycles are the best hypothesis' index nearest in time. `shift` (days) moves every observed time (the falsification test).
forecast_backtest_observations <- function(times, epoch, eph, sector, tic, signal, cfg, shift = 0) {
  tm <- times[times$variant == "real" & times$status == "timed" & times$sector == sector, , drop = FALSE]
  tr <- tibble::tibble(example = "s98_backtest", star = tic, signal = signal, kind = "transit", sector = as.integer(sector),
                       t_obs = tm$mid, sigma_obs = tm$sigma_d, status = "timed")
  ep <- tibble::tibble(example = "s98_backtest", star = tic, signal = signal, kind = "epoch", sector = as.integer(sector),
                       t_obs = if (identical(epoch$status, "stacked")) epoch$mid else NA_real_,
                       sigma_obs = if (identical(epoch$status, "stacked")) epoch$sigma_d else NA_real_,
                       status = epoch$status)
  obs <- dplyr::bind_rows(tr, ep)
  obs$t_obs <- obs$t_obs + shift
  obs$cycle <- if (isTRUE(eph$ok)) as.integer(round((obs$t_obs - eph$t0) / eph$period)) else NA_integer_
  obs
}

# The whole backtest: forecasts of the held-out sector's cycles from the fit on the other sectors, the observations and
# the scores. Returns list(ok, reason, forecasts, components, observations, scores). When the epoch has no t_obs its
# score row is INDETERMINATE with the status as the reason.
forecast_backtest <- function(eph, times, epoch, sector, tic, signal, cfg, shift = 0) {
  al <- forecast_aliases(eph, cfg)
  obs <- forecast_backtest_observations(times, epoch, eph, sector, tic, signal, cfg, shift)
  have <- is.finite(obs$t_obs)
  fcs <- forecast_cycles(eph, al, sort(unique(obs$cycle[have])), cfg)
  fc <- fcs$forecasts
  fc$example <- rep("s98_backtest", nrow(fc))
  scores <- if (nrow(fc) > 0L) forecast_score_all(fc, fcs$components, obs[have, , drop = FALSE], cfg, period_d = eph$period, post_hoc = TRUE) else tibble::tibble()
  # the epoch with no usable time (no stack) or no mixture: INDETERMINATE, never silently absent
  missing_epoch <- obs$kind == "epoch" & !have
  if (any(missing_epoch) || (!isTRUE(al$ok) && any(obs$kind == "epoch"))) {
    why <- if (!isTRUE(al$ok)) al$reason else paste("the held-out sector has no sector epoch:", obs$status[missing_epoch][1])
    scores <- dplyr::bind_rows(scores, tibble::tibble(example = "s98_backtest", source = "ours", kind = "epoch",
                                                      sector = as.integer(sector), cycle = NA_integer_, cdf_at_obs = NA_real_,
                                                      log_score = NA_real_, abs_error = NA_real_, inside_68 = NA,
                                                      inside_95 = NA, outcome = "INDETERMINATE", reason = why,
                                                      post_hoc = FALSE))
  }
  list(ok = isTRUE(al$ok), reason = al$reason, forecasts = fc, components = fcs$components, observations = obs,
       scores = scores, aliases = al)
}

# Judge a shifted backtest `bt` (forecast_backtest() with a shift): `what` says how far it was moved (text). PASS when the
# shifted epoch's CDF at the observed time is outside [lo, hi], FAIL when it is still inside (the forecast cannot be
# contradicted by that shift), INDETERMINATE when the shifted run has no CDF at the observed time for the epoch.
forecast_shift_judge <- function(bt, what, cfg) {
  cdf_at_obs <- bt$scores$cdf_at_obs[bt$scores$kind == "epoch" & bt$scores$source == "ours"]
  cdf_at_obs <- cdf_at_obs[is.finite(cdf_at_obs)]
  if (length(cdf_at_obs) == 0L) {
    return(list(status = "INDETERMINATE", reason = "the shifted backtest has no CDF at the observed time for the sector epoch"))
  }
  cdf_at_obs <- cdf_at_obs[1]
  if (cdf_at_obs < cfg$forecast_cdf_at_obs_lo || cdf_at_obs > cfg$forecast_cdf_at_obs_hi) {
    list(status = "PASS", reason = sprintf("shifted by %s, the epoch's CDF at the observed time is %.4f: outside [%g, %g], FAIL as it must",
                                           what, cdf_at_obs, cfg$forecast_cdf_at_obs_lo, cfg$forecast_cdf_at_obs_hi))
  } else {
    list(status = "FAIL", reason = sprintf("shifted by %s, the epoch's CDF at the observed time is still %.4f: inside [%g, %g]; this forecast cannot be contradicted by that shift",
                                           what, cdf_at_obs, cfg$forecast_cdf_at_obs_lo, cfg$forecast_cdf_at_obs_hi))
  }
}

# The check that the scoring can go red (plan 0026 "Must go red once"): the backtest's observed times moved by a share
# of a period (cfg$forecast_shift_period_fraction, half a period as pre-registered) must leave the epoch's CDF at the observed time outside [lo, hi]. It judges the CDF at the observed time itself, not
# the outcome, so the too-wide rule (which makes the outcome INDETERMINATE) does not hide whether the shift is detected.
# Returns list(check, status, reason, shift_d): PASS when the shifted epoch's CDF at the observed time is outside the band, FAIL when it is still inside (the
# forecast is too wide to be contradicted by that shift), INDETERMINATE when the shifted run has no CDF at the observed time for the epoch.
forecast_shift_check <- function(eph, times, epoch, sector, tic, signal, cfg) {
  shift <- cfg$forecast_shift_period_fraction * eph$period
  bt <- forecast_backtest(eph, times, epoch, sector, tic, signal, cfg, shift = shift)
  c(list(check = "shift_by_half_period"), forecast_shift_judge(bt, sprintf("%g of a period", cfg$forecast_shift_period_fraction), cfg),
    list(shift_d = shift))
}

# The predictive sd of a forecast (components `comp`: weight, mean, sd) for an observation with error `sigma_obs`: the sd of
# the mixture of the components each widened by sigma_obs, as the CDF at the observed time scores it. NA when there is
# nothing to measure.
forecast_predictive_sd <- function(comp, sigma_obs) {
  if (nrow(comp) == 0L || !is.finite(sigma_obs)) {
    return(NA_real_)
  }
  m <- sum(comp$weight * comp$mean)
  sqrt(sum(comp$weight * (comp$sd^2 + sigma_obs^2 + (comp$mean - m)^2)))
}

# The same check with a shift sized by the backtest's OWN predictive sd (cfg$forecast_shift_sd_multiple times the sd of the
# epoch's forecast, GitHub #30 finding 4): a fixed half period is detected only by a forecast narrower than that, and so
# says nothing about a forecast tight enough to be tested. A shift of half a period or more lands on another transit's cycle,
# so it cannot be judged: INDETERMINATE (the forecast is too wide for this check) with the reason.
# Returns list(check, status, reason, shift_d).
forecast_shift_check_sd <- function(eph, times, epoch, sector, tic, signal, cfg) {
  out <- function(status, reason, shift = NA_real_) list(check = "shift_by_predictive_sd", status = status, reason = reason, shift_d = shift)
  base <- forecast_backtest(eph, times, epoch, sector, tic, signal, cfg)
  ep <- base$observations[base$observations$kind == "epoch", , drop = FALSE]
  if (!isTRUE(base$ok) || nrow(ep) != 1L || !is.finite(ep$t_obs)) {
    return(out("INDETERMINATE", "the backtest has no forecast, or no time for the sector epoch, to size the shift by"))
  }
  comp <- base$components[base$components$source == "ours" & base$components$cycle == ep$cycle, , drop = FALSE]
  sd_pred <- forecast_predictive_sd(comp, ep$sigma_obs)
  if (!is.finite(sd_pred)) {
    return(out("INDETERMINATE", "the predictive sd of the sector epoch's forecast cannot be computed"))
  }
  shift <- cfg$forecast_shift_sd_multiple * sd_pred
  if (shift >= eph$period / 2) {
    return(out("INDETERMINATE", sprintf("a shift of %g predictive sd is %.3f d, not under half a period (%.3f d): the shifted time would land on another transit's cycle, so this forecast is too wide for this check",
                                        cfg$forecast_shift_sd_multiple, shift, eph$period / 2), shift))
  }
  bt <- forecast_backtest(eph, times, epoch, sector, tic, signal, cfg, shift = shift)
  j <- forecast_shift_judge(bt, sprintf("%g predictive sd (%.4f d)", cfg$forecast_shift_sd_multiple, shift), cfg)
  out(j$status, j$reason, shift)
}

# The shift checks (the lists forecast_shift_check*() return) as one table: check, status, reason.
forecast_shift_table <- function(results) {
  tibble::tibble(check = vapply(results, function(r) r$check, character(1)),
                 status = vapply(results, function(r) r$status, character(1)),
                 reason = vapply(results, function(r) r$reason, character(1)))
}

# A backtest PASS needs every shift check to have gone red as it must (GitHub #31 finding 2, #30 finding 4): when one of
# `checks` (forecast_shift_table()) is FAIL or INDETERMINATE the sector epoch's PASS is withdrawn, as INDETERMINATE with the
# reason naming the check(s) and keeping the PASS's own reason. A FAIL or INDETERMINATE outcome is left as it is. Returns
# the backtest with its scores changed. An empty table of checks is an error: no shift check at all cannot be read as all clear.
forecast_backtest_gate <- function(bt, checks) {
  if (is.null(checks) || nrow(checks) == 0L) {
    cli::cli_abort(c("x" = "There is no shift check to gate the backtest outcome on.",
                     "i" = "A backtest PASS needs the checks that show the scoring can go red."))
  }
  bad <- checks[is.na(checks$status) | checks$status != "PASS", , drop = FALSE]
  if (nrow(bad) == 0L) {
    return(bt)
  }
  sc <- bt$scores
  hit <- which(sc$kind == "epoch" & sc$source == "ours" & sc$outcome %in% "PASS")
  why <- paste(sprintf("%s is %s (%s)", bad$check, ifelse(is.na(bad$status), "NA", bad$status), bad$reason), collapse = "; ")
  sc$reason[hit] <- sprintf("the PASS is withdrawn because a shift check did not go red as it must: %s. The score was: %s", why, sc$reason[hit])
  sc$outcome[hit] <- "INDETERMINATE"
  bt$scores <- sc
  bt
}

# The table of plans/forecast_checks.csv: the original freeze, the amended freeze and the shift checks
# (forecast_shift_check*() results), each with the name it gave itself.
forecast_checks_table <- function(freeze, amended, shifts) {
  dplyr::bind_rows(
    tibble::tibble(check = c("freeze", "freeze_amended"), status = c(freeze$status, amended$status),
                   reason = c(sprintf("sha256 %s", freeze$sha256), sprintf("sha256 %s", amended$sha256))),
    forecast_shift_table(shifts))
}

# ---- inputs rebuilt from the stage's tables -------------------------------------------------------------------------

# The entries, entry times and seeds of the real variant, rebuilt from plan 0024's `times` and plan 0025's `stacks`
# tables exactly as timing_epoch_run() builds them (its internals are not part of its result). Returns
# list(entries, entry_times, seeds).
forecast_inputs <- function(prepared, times, stacks, claimed_period, tol, cfg_timing) {
  sectors <- vapply(prepared, `[[`, integer(1), "sector")
  seeds0 <- lapply(prepared, timing_seed, claimed_period = claimed_period, tol = tol)
  seeds <- tibble::tibble(sector = sectors, t0 = vapply(seeds0, `[[`, numeric(1), "t0"),
                          period = vapply(seeds0, `[[`, numeric(1), "period"))
  st <- stacks[stacks$variant == "real", , drop = FALSE]
  entries <- tibble::tibble(sector = st$sector, entry = st$entry,
                            reason = ifelse(st$entry == "per_transit", "timed", st$stack_status))
  stacked <- tibble::tibble(sector = st$sector, k_ref = as.integer(st$k_ref), centre = st$centre, mid = st$mid,
                            sigma_d = st$sigma_d)
  list(entries = entries,
       entry_times = timing_epoch_entry_times(times[times$variant == "real", , drop = FALSE], stacked, entries),
       seeds = seeds)
}

# The ephemeris fit on `fit_sectors` exactly as plan 0025 does it (timing_epoch_fit()), from forecast_inputs().
forecast_fit <- function(inp, fit_sectors, claimed_period, tol, cfg_timing, cfg_epoch) {
  timing_epoch_fit(inp$entry_times, inp$entries, inp$seeds, fit_sectors, claimed_period, tol,
                   c(cfg_timing, cfg_epoch))
}

# The rebuilt fit against the committed ephemeris table (plan 0025's `ephemeris` table, the row `fit`): stops when the
# rebuilt t0, period or chi-squared differs from it, so the forecast cannot silently start from another fit.
# Returns TRUE when they agree.
forecast_assert_fit_matches <- function(eph, ephemeris, fit, tol = 1e-9) {
  row <- ephemeris[ephemeris$fit == fit, , drop = FALSE]
  if (nrow(row) != 1L || !isTRUE(eph$ok)) {
    cli::cli_abort(c("x" = "The rebuilt fit {.val {fit}} cannot be compared with the ephemeris table.",
                     "i" = "Rows found: {nrow(row)}; fit ok: {isTRUE(eph$ok)}."))
  }
  d <- c(t0 = eph$t0 - row$t0, period = eph$period - row$period, chi2 = eph$chi2 - row$chi2)
  if (any(abs(d) > tol)) {
    cli::cli_abort(c("x" = "The forecast's fit {.val {fit}} differs from plan 0025's ephemeris table.",
                     "i" = "Differences: {paste(names(d), signif(d, 3), collapse = ', ')}."))
  }
  TRUE
}

# The stacked sector epoch of one sector for the backtest (timing_sector_epoch() with plan 0025's settings and seeds,
# real variant), for a sector whose entry was per-transit and so has no stack in plan 0025's table.
forecast_sector_epoch <- function(prepared, claimed_period, tol, sector, cfg_timing, cfg_epoch) {
  cfg <- c(cfg_timing, cfg_epoch)
  sectors <- vapply(prepared, `[[`, integer(1), "sector")
  seeds0 <- lapply(prepared, timing_seed, claimed_period = claimed_period, tol = tol)
  v <- timing_variant(prepared, seeds0, "real", cfg)
  si <- match(sector, sectors)
  if (is.na(si)) {
    cli::cli_abort(c("x" = "Sector {sector} is not among the prepared sectors {sectors}."))
  }
  timing_sector_epoch(v$lcs[[si]], v$seeds[[si]], cfg, variant_index = 1L, sector_index = si)
}

# ---- example 1: the forward forecast and its frozen table -----------------------------------------------------------

# The forward forecast of the sector window: list(ok, reason, forecasts, components, scale_s, n_alias). `forecasts` holds
# ours, ours_naive and prereg rows (all with the columns of forecast_cycles() plus example, star, signal, sector).
forecast_forward <- function(eph, prereg, tic, signal, cfg) {
  al <- forecast_aliases(eph, cfg)
  start <- forecast_utc_to_btjd(cfg$forecast_s110_start_utc, cfg)
  end <- forecast_utc_to_btjd(cfg$forecast_s110_end_utc, cfg)
  n <- forecast_window_cycles(eph, al, start, end, cfg)
  fcs <- forecast_cycles(eph, al, n, cfg)
  pre <- forecast_prereg_rows(prereg, eph)
  pre <- pre[pre$median >= start & pre$median <= end, , drop = FALSE]
  fc <- dplyr::bind_rows(fcs$forecasts, pre)
  if (nrow(fc) > 0L) {
    fc <- dplyr::bind_cols(tibble::tibble(example = "s110_forward", star = tic, signal = signal,
                                          sector = as.integer(cfg$forecast_s110_sector)), fc)
  }
  list(ok = isTRUE(al$ok), reason = al$reason, forecasts = fc, components = fcs$components,
       scale_s = al$s, n_alias = if (isTRUE(al$ok)) nrow(al$hyp) else NA_integer_, prereg_status = prereg$status,
       window = c(start = start, end = end))
}

# The forward forecast as the one table that is frozen: forecast rows (row_type "forecast") and component rows
# (row_type "component"), numbers at full precision. The columns and their order are the file format.
forecast_frozen_table <- function(fwd, tic, signal, cfg) {
  fc <- fwd$forecasts
  cm <- fwd$components
  cols <- c("row_type", "star", "signal", "source", "sector", "cycle", "alias", "weight", "mean_btjd", "sd_d",
            "median_btjd", "lo68_btjd", "hi68_btjd", "lo95_btjd", "hi95_btjd", "scale_s", "n_alias")
  f <- tibble::tibble(row_type = "forecast", star = fc$star, signal = fc$signal, source = fc$source, sector = fc$sector,
                      cycle = fc$cycle, alias = NA_integer_, weight = NA_real_, mean_btjd = NA_real_, sd_d = NA_real_,
                      median_btjd = fc$median, lo68_btjd = fc$lo68, hi68_btjd = fc$hi68, lo95_btjd = fc$lo95,
                      hi95_btjd = fc$hi95, scale_s = fc$scale_s, n_alias = fc$n_alias)
  c_ <- tibble::tibble(row_type = "component", star = tic, signal = signal, source = cm$source,
                       sector = as.integer(cfg$forecast_s110_sector), cycle = cm$cycle, alias = cm$alias,
                       weight = cm$weight, mean_btjd = cm$mean, sd_d = cm$sd, median_btjd = NA_real_, lo68_btjd = NA_real_,
                       hi68_btjd = NA_real_, lo95_btjd = NA_real_, hi95_btjd = NA_real_, scale_s = NA_real_,
                       n_alias = NA_integer_)
  out <- dplyr::bind_rows(f, c_)
  out <- out[order(out$row_type != "forecast", out$source, out$cycle, out$alias), , drop = FALSE]
  out[, cols]
}

# The frozen table split back into the forecasts (one row per source and cycle) and components tables.
forecast_unfreeze <- function(frozen) {
  f <- frozen[frozen$row_type == "forecast", , drop = FALSE]
  c_ <- frozen[frozen$row_type == "component", , drop = FALSE]
  list(
    forecasts = tibble::tibble(example = "s110_forward", star = f$star, signal = f$signal, source = f$source,
                               sector = f$sector, cycle = f$cycle, median = f$median_btjd, lo68 = f$lo68_btjd,
                               hi68 = f$hi68_btjd, lo95 = f$lo95_btjd, hi95 = f$hi95_btjd, scale_s = f$scale_s,
                               n_alias = f$n_alias),
    components = tibble::tibble(source = c_$source, cycle = c_$cycle, alias = c_$alias, weight = c_$weight,
                                mean = c_$mean_btjd, sd = c_$sd_d)
  )
}

# ---- freezing -------------------------------------------------------------------------------------------------------

# The sha256 recorded in a hash file (its first word), or NA when the file is absent or unreadable.
forecast_read_hash <- function(path) {
  if (!file.exists(path)) {
    return(NA_character_)
  }
  txt <- trimws(readLines(path, n = 1L, warn = FALSE))
  if (length(txt) != 1L || !grepl("^[0-9a-f]{64}", txt)) NA_character_ else substr(txt, 1L, 64L)
}

# Freeze, or check the freeze (plan 0026 "Freezing"). `table` is the recomputed forward table.
#  - csv absent: write it ONCE with its hash (that commit is the freeze); refused after `deadline` (a late file is not a
#    freeze) and refused with no hash to write against.
#  - csv present: its sha256 must equal the hash file's; otherwise STOP (never rewrite, never repair). A missing hash
#    file next to a present csv also stops: the freeze cannot be verified.
# Returns list(status, sha256, files, drift): status "written" or "verified"; `drift` the recomputed table against the
# frozen values (rows that differ by more than cfg$forecast_drift_tol_d, or are in only one of them); the frozen values
# stay the forecast of record. `today` is a Date (injected so a test can place itself after the deadline).
#  - a first write is also refused unless `s110_cached` is FALSE: TRUE (Sector 110 data is already cached, so the forecast
#    would not be made before the data, GitHub #30 finding 5) and NA (cannot be decided, the default) both refuse. It is a
#    lazy argument, evaluated only when a file is to be written, so a verification never runs the probe.
forecast_freeze <- function(table, csv, sha_path, cfg, today = Sys.Date(), s110_cached = NA) {
  if (!file.exists(csv)) {
    if (today >= as.Date(cfg$forecast_freeze_deadline)) {
      cli::cli_abort(c("x" = "There is no frozen forecast {.path {csv}} and the freeze deadline {cfg$forecast_freeze_deadline} has passed.",
                       "i" = "A forecast written now is not a freeze; nothing was written."))
    }
    if (nrow(table) == 0L) {
      cli::cli_abort(c("x" = "The forecast table is empty; nothing was frozen."))
    }
    if (isTRUE(s110_cached)) {
      cli::cli_abort(c("x" = "Sector 110 data is already cached, so a forecast written now is not a forecast made before the data.",
                       "i" = "Nothing was written to {.path {csv}}."))
    }
    if (!isFALSE(s110_cached)) {
      cli::cli_abort(c("x" = "Whether Sector 110 data is cached cannot be decided, so the forecast was not frozen (INDETERMINATE).",
                       "i" = "Pass {.code s110_cached = FALSE} only with evidence that no Sector 110 data is cached; nothing was written to {.path {csv}}."))
    }
    dir.create(dirname(csv), recursive = TRUE, showWarnings = FALSE)
    utils::write.csv(table, csv, row.names = FALSE, na = "")
    sha <- file_sha256(csv)
    writeLines(paste(sha, basename(csv), sep = "  "), sha_path)
    return(list(status = "written", sha256 = sha, files = c(csv, sha_path), drift = forecast_drift(table, csv, cfg)))
  }
  want <- forecast_read_hash(sha_path)
  if (is.na(want)) {
    cli::cli_abort(c("x" = "The frozen forecast {.path {csv}} exists but its hash file {.path {sha_path}} is missing or unreadable.",
                     "i" = "The freeze cannot be verified; nothing was changed."))
  }
  got <- file_sha256(csv)
  if (!identical(got, want)) {
    cli::cli_abort(c("x" = "The frozen forecast {.path {csv}} does not match its hash.",
                     "i" = "Recorded {want}; the file hashes to {got}. The file was not changed or rewritten."))
  }
  list(status = "verified", sha256 = got, files = c(csv, sha_path), drift = forecast_drift(table, csv, cfg))
}

# Whether Sector 110 data is cached under `data_dir`: TRUE when the fetch stage is set to that sector (`fetch_sector`, so its
# next run writes it) or any file or folder name under data_dir holds the sector's QLP tag (s0110, as in
# hlsp_qlp_tess_ffi_s0110-<tic>_tess_v01_llc.fits, s0110.csv, ccd/s0110-cam1-...); FALSE when neither; NA (cannot decide) when
# data_dir does not exist or the fetch sector is not known. It reads names, not file contents: a parquet written by a fetch of
# another sector name is not opened. The pre-registered record's zip (S110, capital, no padding) is not data and is not matched.
forecast_s110_cached <- function(data_dir, fetch_sector, cfg) {
  if (is.na(fetch_sector) || !dir.exists(data_dir)) {
    return(NA)
  }
  sector <- as.integer(cfg$forecast_s110_sector)
  if (identical(as.integer(fetch_sector), sector)) {
    return(TRUE)
  }
  files <- list.files(data_dir, recursive = TRUE, include.dirs = TRUE, all.files = TRUE)
  any(grepl(sprintf("s%04d", sector), basename(files), fixed = TRUE))
}

# The numeric columns of the frozen table that forecast_drift() compares, and that the forecast history hashes
# (forecast_history_forecast_hash(), R/forecast_history.R): one home for both.
FORECAST_COMPARED_COLUMNS <- c("weight", "mean_btjd", "sd_d", "median_btjd", "lo68_btjd", "hi68_btjd", "lo95_btjd", "hi95_btjd",
                               "scale_s")

# The recomputed forward table against the frozen file: one row per differing (row_type, source, cycle, alias) with the
# column, the frozen and the recomputed value; zero rows = no drift.
forecast_drift <- function(table, csv, cfg) {
  frozen <- utils::read.csv(csv, stringsAsFactors = FALSE)
  key <- function(x) paste(x$row_type, x$source, x$cycle, x$alias, sep = "|")
  num <- FORECAST_COMPARED_COLUMNS
  kf <- key(frozen)
  kt <- key(table)
  rows <- list()
  for (k in union(kf, kt)) {
    a <- frozen[match(k, kf), , drop = FALSE]
    b <- table[match(k, kt), , drop = FALSE]
    if (is.na(match(k, kf)) || is.na(match(k, kt))) {
      rows[[length(rows) + 1L]] <- tibble::tibble(key = k, column = "(row)", frozen = NA_real_, recomputed = NA_real_,
                                                   note = if (is.na(match(k, kf))) "only in the recomputed forecast" else "only in the frozen file")
      next
    }
    for (cn in num) {
      x <- a[[cn]]
      y <- b[[cn]]
      same <- (is.na(x) && is.na(y)) || (!is.na(x) && !is.na(y) && abs(x - y) <= cfg$forecast_drift_tol_d)
      if (!same) {
        rows[[length(rows) + 1L]] <- tibble::tibble(key = k, column = cn, frozen = as.numeric(x), recomputed = as.numeric(y),
                                                     note = "differs")
      }
    }
  }
  if (length(rows) == 0L) {
    return(tibble::tibble(key = character(), column = character(), frozen = numeric(), recomputed = numeric(), note = character()))
  }
  dplyr::bind_rows(rows)
}

# The drift table written to plans/forecast_drift.csv: the `drift` of each forecast_freeze() result in `statuses` (the
# original frozen file and the amended one), stacked, with `frozen_file` (the file's name) as the first column so a row says
# which frozen file it was compared with. Zero rows = no drift against any of them (GitHub #42).
forecast_drift_table <- function(statuses) {
  parts <- lapply(statuses, function(s) {
    d <- s$drift
    tibble::tibble(frozen_file = rep(basename(s$files[1]), nrow(d)), d)
  })
  out <- dplyr::bind_rows(parts)
  if (nrow(out) == 0L) {
    return(tibble::tibble(frozen_file = character(), key = character(), column = character(), frozen = numeric(),
                          recomputed = numeric(), note = character()))
  }
  out
}

# The frozen file read back (the forecast of record) as the forecasts and components tables, with the file's hash.
forecast_read_frozen <- function(csv, sha_path) {
  frozen <- utils::read.csv(csv, stringsAsFactors = FALSE)
  out <- forecast_unfreeze(frozen)
  out$sha256 <- forecast_read_hash(sha_path)
  out
}

# ---- the project database -------------------------------------------------------------------------------------------

# The four tables of the database from the forward forecast (as frozen) and the backtest.
# forecasts: star, signal, source, sector, cycle, median and bounds, frozen_sha256 (the forward rows only), plus the
# example, the scale and the alias count. forecast_components: per forecast and alias. observations: what was seen
# (the backtest's; none from the forward example until its data is public). scores: per forecast and observation.
# `extra`: a second frozen forward forecast read back by forecast_read_frozen() (plan 0027's exofop one, in its own file
# with its own hash); its rows and components are added to the forward example, each row carrying that file's hash.
# `frozen_b` (forecast_read_frozen() of signal B's own file, or NULL when there is no B forecast) adds signal B's forward
# rows under the example `cfg_b$signal_b_example`, labelled with their signal (plan 0026, "Signal B"); `cfg_b` is cfg_signal_b.
# `prereg_b` (prereg_b_from_text()'s result) adds the pre-registered record's own signal B times under the same example,
# source "prereg", with no bounds (point forecasts) and a `note` on each row, saying so and whether a B forecast of ours exists
# (plans/0028). Every other row has `note` NA. `ours_label` is the short text the Predictions page puts in the "ours" lane of a
# signal B time that has no forecast of ours (cfg$forecast_b_none_label); NA on every other row.
# `prereg_unc` (parse_prereg_uncertainty()'s result) gives each pre-registered time its stated 1-sigma: the time becomes one
# component (weight 1, mean their time, sd their sigma, used as given) in forecast_components, as plan 0026's note of 2026-11-11
# scores it. Every component carries its calendar reading (`mean_utc`) and the weight cut it passed (`weight_cut`), so the
# Predictions page types neither.
# `history` (forecast_history_read()'s result, plan 0029) adds the tables forecast_history (one row per run, forecast and
# component, with `changed` derived) and forecast_history_sources; empty tables of the same schema when it is NULL.
# `frozen` is the forecast of record; `superseded` (forecast_read_frozen() of the original frozen file, kept and still
# hash-verified, plan 0026's note of 2026-11-23) adds its rows and components under the example
# cfg$forecast_superseded_example, each row with that file's hash. Every row of a frozen file has `record_status`
# (cfg$forecast_record_status, or cfg$forecast_superseded_status for the superseded file's); the backtest's rows have NA.
forecast_tables <- function(frozen, backtest, tic, signal, cfg, frozen_b = NULL, cfg_b = NULL, extra = NULL, prereg_b = NULL,
                            prereg_unc = NULL, history = NULL, superseded = NULL) {
  fw <- frozen$forecasts
  fw$frozen_sha256 <- rep(frozen$sha256, nrow(fw))
  fw$record_status <- rep(cfg$forecast_record_status, nrow(fw))
  fcomp_fw <- frozen$components
  if (!is.null(extra)) {
    ex <- extra$forecasts
    ex$frozen_sha256 <- rep(extra$sha256, nrow(ex))
    ex$record_status <- rep(cfg$forecast_record_status, nrow(ex))
    fw <- dplyr::bind_rows(fw, ex)
    fcomp_fw <- dplyr::bind_rows(fcomp_fw, extra$components)
  }
  # the original frozen forecast, superseded by the amended one (`frozen`): its own example, so the page that plots the forward
  # example shows the forecast of record only, and the column record_status says which is which
  so <- NULL
  if (!is.null(superseded)) {
    so <- superseded$forecasts
    so$example <- rep(cfg$forecast_superseded_example, nrow(so))
    so$frozen_sha256 <- rep(superseded$sha256, nrow(so))
    so$record_status <- rep(cfg$forecast_superseded_status, nrow(so))
  }
  fb <- NULL
  if (!is.null(frozen_b)) {
    fb <- frozen_b$forecasts
    fb$example <- rep(cfg_b$signal_b_example, nrow(fb))
    fb$frozen_sha256 <- rep(frozen_b$sha256, nrow(fb))
    fb$record_status <- rep(cfg$forecast_record_status, nrow(fb))
  }
  bt <- backtest$forecasts
  if (nrow(bt) > 0L) {
    bt$star <- tic
    bt$signal <- signal
    bt$sector <- backtest$observations$sector[1]
    bt$frozen_sha256 <- NA_character_
    bt$record_status <- NA_character_
  }
  cols <- c("example", "star", "signal", "source", "sector", "cycle", "median", "lo68", "hi68", "lo95", "hi95",
            "scale_s", "n_alias", "frozen_sha256", "record_status")
  pb <- forecast_prereg_b_rows(prereg_b, tic, cfg, cfg_b, no_b_forecast = is.null(fb))
  forecasts <- dplyr::bind_rows(fw[, cols], if (!is.null(so)) so[, cols], if (nrow(bt) > 0L) bt[, cols], if (!is.null(fb)) fb[, cols], pb)
  for (extra_col in c("note", "ours_label")) {
    if (!extra_col %in% names(forecasts)) {
      forecasts[[extra_col]] <- rep(NA_character_, nrow(forecasts))
    }
  }
  forecasts <- forecasts[, c(cols, "note", "ours_label")]
  # the calendar reading is derived here, once (the dashboard shows these strings and converts nothing)
  forecasts$median_utc <- forecast_utc_text(forecasts$median, cfg)
  # the interval shares and the CDF-at-the-observed-time band are settings (config.R); they travel with the rows so no page types them
  forecasts$source_label <- ifelse(forecasts$source == "ours_naive", cfg$forecast_naive_label, NA_character_)
  forecasts$inner <- cfg$forecast_inner
  forecasts$outer <- cfg$forecast_outer
  fcomp <- dplyr::bind_rows(
    dplyr::bind_cols(tibble::tibble(example = rep("s110_forward", nrow(fcomp_fw))), fcomp_fw),
    if (!is.null(superseded)) {
      dplyr::bind_cols(tibble::tibble(example = rep(cfg$forecast_superseded_example, nrow(superseded$components))), superseded$components)
    },
    if (nrow(backtest$components) > 0L) {
      dplyr::bind_cols(tibble::tibble(example = rep("s98_backtest", nrow(backtest$components))),
                       backtest$components[, c("source", "cycle", "alias", "weight", "mean", "sd")])
    },
    if (!is.null(fb)) {
      dplyr::bind_cols(tibble::tibble(example = rep(cfg_b$signal_b_example, nrow(frozen_b$components))), frozen_b$components)
    })
  fcomp <- dplyr::bind_rows(fcomp, forecast_prereg_components(forecasts, prereg_unc, cfg))
  fcomp$mean_utc <- forecast_utc_text(fcomp$mean, cfg)
  fcomp$weight_cut <- rep(cfg$forecast_weight_cut, nrow(fcomp))
  obs <- backtest$observations
  observations <- if (nrow(obs) > 0L) obs[, c("example", "star", "signal", "kind", "sector", "cycle", "t_obs", "sigma_obs", "status")] else
    tibble::tibble(example = character(), star = numeric(), signal = character(), kind = character(), sector = integer(),
                   cycle = integer(), t_obs = numeric(), sigma_obs = numeric(), status = character())
  observations$t_obs_utc <- forecast_utc_text(observations$t_obs, cfg)
  scores <- backtest$scores
  scores$cdf_at_obs_lo <- rep(cfg$forecast_cdf_at_obs_lo, nrow(scores))
  scores$cdf_at_obs_hi <- rep(cfg$forecast_cdf_at_obs_hi, nrow(scores))
  if (is.null(history)) {
    history <- forecast_history_empty()
  }
  list(forecasts = forecasts, forecast_components = fcomp, observations = observations, scores = scores,
       forecast_history = history$history, forecast_history_sources = history$sources)
}

# Write the tables to the database file, replacing them (the database is derived and rebuilt each run). The single
# writer: only the forecast_db target calls this. Returns the path.
forecast_db_write <- function(tables, path) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = path)
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  for (nm in names(tables)) {
    DBI::dbWriteTable(con, nm, as.data.frame(tables[[nm]]), overwrite = TRUE)
  }
  path
}

# The tables read back from the database (the dashboard export reads them this way).
forecast_db_read <- function(path, names = c("forecasts", "forecast_components", "observations", "scores", "forecast_history")) {
  if (!file.exists(path)) {
    cli::cli_abort(c("x" = "The database {.path {path}} does not exist.", "i" = "Run the forecast_db target first."))
  }
  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = path, read_only = TRUE)
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  stats::setNames(lapply(names, function(n) tibble::as_tibble(DBI::dbReadTable(con, n))), names)
}
