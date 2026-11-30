# Signal B (the 11.13 d signal of TIC 4206066): its search with signal A masked, the detection gate and, when the gate
# passes, its own frozen Sector 110 forecast (plans/0026-s110-forecast.md section "Signal B"; ISSUES.md #34).
# Written from scratch for this pipeline. It reuses, unchanged, the pipeline's own pieces: bls_spectrum() and
# spectrum_peaks() (the search), timing_run() and timing_epoch_run() (plans 0024 and 0025), forecast_aliases(),
# forecast_components() and forecast_forward() (plan 0026's mixture). Pure functions: the settings come in as `cfg_b`
# (cfg_signal_b), `cfg_search`, `cfg_timing`, `cfg_epoch` and `cfg_forecast`, never CONFIG. Times are BTJD (days).
#
# The search is NOT blind to B: plan 0026 records that an 11.12 d peak was seen post hoc as the top Sector 6 peak
# (ISSUES.md #9) before this plan was written; every result below carries that caveat.

# ---- masking signal A -------------------------------------------------------------------------------------------------

# The times of A's transits inside [lo, hi] at every kept alias of A's mixture `al` (forecast_aliases()): for each
# hypothesis, t0 + n * period for the integers n that fall in the range. Sorted, unique. Aborts when A has no mixture:
# masking with an empty set would silently leave A in the data.
signal_b_a_centres <- function(al, lo, hi) {
  if (!isTRUE(al$ok)) {
    cli::cli_abort(c("x" = "Signal A has no alias mixture, so its transits cannot be masked.",
                     "i" = "{al$reason}"))
  }
  h <- al$hyp
  centres <- unlist(lapply(seq_len(nrow(h)), function(i) {
    n <- seq(ceiling((lo - h$t0[i]) / h$period[i]), floor((hi - h$t0[i]) / h$period[i]))
    h$t0[i] + n * h$period[i]
  }))
  sort(unique(centres))
}

# TRUE for the points to keep: those farther than `half_width` from every centre.
signal_b_keep <- function(time, centres, half_width) {
  keep <- rep(TRUE, length(time))
  for (cc in centres) {
    keep <- keep & abs(time - cc) > half_width
  }
  keep
}

# ---- the search ---------------------------------------------------------------------------------------------------------

# One prepared sector (timing_prepare_sector()'s item) with A's transits removed and the BLS spectrum recomputed on the
# periods cfg_b restricts it to, with the search's own settings otherwise. `a_duration`: A's duration in this sector (days).
# Returns list(prep, n_masked, n_kept): `prep` is the item with the masked time, flux, err, the robust scatter of the
# masked flux and the new spectrum, ready for timing_run().
signal_b_search_sector <- function(prep, al, a_duration, cfg_search, cfg_b) {
  half <- cfg_b$signal_b_mask_half_width_durations * a_duration
  centres <- signal_b_a_centres(al, min(prep$time) - half, max(prep$time) + half)
  keep <- signal_b_keep(prep$time, centres, half)
  if (sum(keep) < 2L) {
    cli::cli_abort(c("x" = "Masking A leaves {sum(keep)} point{?s} in sector {prep$sector}."))
  }
  cfg_s <- cfg_search
  cfg_s$bls_min_period <- cfg_b$signal_b_period_min_d
  cfg_s$bls_max_period <- cfg_b$signal_b_period_max_d
  out <- prep
  out$time <- prep$time[keep]
  out$flux <- prep$flux[keep]
  out$err <- prep$err[keep]
  out$sigma <- robust_sd(out$flux)
  out$spec <- bls_spectrum(out$time, out$flux, out$err, cfg_s)
  list(prep = out, n_masked = sum(!keep), n_kept = sum(keep))
}

# The peak of a spectrum nearest the plan's period among the peaks the search would report (the top `bls_top_n`, chosen
# as the search chooses them), and, for reference only, the best trial period within the match tolerance of it. One
# row; the numbers are NA when the spectrum has no finite power. Columns: rank, period, duration, depth, snr, power,
# near_period, near_snr (the strongest trial period within the tolerance; not used by the gate).
signal_b_peak <- function(spec, cfg_search, cfg_b) {
  none <- tibble::tibble(rank = NA_integer_, period = NA_real_, duration = NA_real_, depth = NA_real_, snr = NA_real_,
                         power = NA_real_, near_period = NA_real_, near_snr = NA_real_)
  peaks <- spectrum_peaks(spec, cfg_search$bls_top_n, cfg_search$peak_mask_frac)
  if (nrow(peaks) == 0L) {
    return(none)
  }
  p <- peaks[which.min(abs(peaks$period - cfg_b$signal_b_period_d)), , drop = FALSE]
  near <- which(abs(spec$period - cfg_b$signal_b_period_d) <= cfg_b$signal_b_match_tol_d & is.finite(spec$power))
  nr <- if (length(near)) near[which.max(spec$power[near])] else NA_integer_
  tibble::tibble(rank = as.integer(p$rank), period = p$period, duration = p$duration, depth = p$depth, snr = p$snr,
                 power = p$power, near_period = if (is.na(nr)) NA_real_ else spec$period[nr],
                 near_snr = if (is.na(nr)) NA_real_ else spec$snr[nr])
}

# The detection gate fixed in the plan: a sector counts when its peak's SNR is at least `cutoff` (the threshold
# target's value) and its period is within cfg_b$signal_b_match_tol_d of the plan's; the outcome is "B forecast" when at
# least cfg_b$signal_b_min_sectors sectors count, "no B forecast" otherwise, INDETERMINATE (with the reason) when there
# is no usable cutoff or no sector. `peaks`: one row per sector with sector, period, snr. Returns list(peaks, outcome,
# reason): `peaks` gains delta_period_d, pass.
signal_b_gate <- function(peaks, cutoff, cfg_b) {
  if (nrow(peaks) == 0L) {
    return(list(peaks = peaks, outcome = "INDETERMINATE", reason = "no sector was searched"))
  }
  peaks$delta_period_d <- peaks$period - cfg_b$signal_b_period_d
  peaks$pass <- is.finite(peaks$snr) & is.finite(peaks$period) & is.finite(cutoff) & peaks$snr >= cutoff &
    abs(peaks$delta_period_d) <= cfg_b$signal_b_match_tol_d
  if (!is.finite(cutoff)) {
    return(list(peaks = peaks, outcome = "INDETERMINATE", reason = "the threshold has no finite cutoff"))
  }
  n <- sum(peaks$pass)
  list(peaks = peaks, outcome = if (n >= cfg_b$signal_b_min_sectors) "B forecast" else "no B forecast",
       reason = sprintf("%d of %d sectors have a peak with SNR at least %.2f within %g d of %g d; %d are needed",
                        n, nrow(peaks), cutoff, cfg_b$signal_b_match_tol_d, cfg_b$signal_b_period_d,
                        cfg_b$signal_b_min_sectors))
}

# The cutoff of the threshold table: the metric the controls use (cfg_control$control_cutoff_metric), read from the
# `threshold` target; NA when the table has no one finite value for it.
signal_b_cutoff <- function(threshold, metric) {
  v <- threshold$value[threshold$metric == metric]
  if (length(v) == 1L && is.finite(v)) v else NA_real_
}

# The whole search of signal B on the prepared sectors of the timing stage. `prepared`: timing_prepare_all()'s result;
# `al`: forecast_aliases() of A's all-sector fit; `claimed_period_a` and `tol`: as timing_seed() takes them (A's
# duration in each sector is read from the same spectrum the timing seeds use); `cutoff`: signal_b_cutoff().
# Returns list(table, outcome, reason, prepared): the per-sector table (sector, how many points A's mask removed, the
# peak, the gate result and the outcome on every row) and the masked sectors with their B spectra.
signal_b_search <- function(prepared, al, claimed_period_a, tol, cutoff, cfg_search, cfg_b) {
  per <- lapply(prepared, function(p) {
    a_dur <- timing_seed(p, claimed_period_a, tol)$duration
    s <- signal_b_search_sector(p, al, a_dur, cfg_search, cfg_b)
    pk <- signal_b_peak(s$prep$spec, cfg_search, cfg_b)
    list(prep = s$prep, row = dplyr::bind_cols(tibble::tibble(sector = as.integer(p$sector), a_duration_d = a_dur,
                                                              n_masked = s$n_masked, n_kept = s$n_kept), pk))
  })
  rows <- dplyr::bind_rows(lapply(per, `[[`, "row"))
  g <- signal_b_gate(rows, cutoff, cfg_b)
  tab <- g$peaks
  tab$cutoff_snr <- cutoff
  tab$outcome <- g$outcome
  tab$reason <- g$reason
  list(table = tab, outcome = g$outcome, reason = g$reason, prepared = lapply(per, `[[`, "prep"))
}

# ---- the forecast, when the gate passes -------------------------------------------------------------------------------

# The B forecast. When the gate did not pass: no forecast (an empty table), with the gate's outcome. Otherwise the timing
# of plan 0024 and the sector epoch of plan 0025, unchanged and on the real light curve only, with B's depth and
# duration as the seeds; the ephemeris fit on every sector; the alias mixture and the forward forecast exactly as for A
# (forecast_forward()), with no pre-registered times (those are not read here). Returns list(outcome, reason, table,
# fwd, eph): outcome "frozen forecast" or "no B forecast" (the reason says whether the gate or the fit decided);
# `table` the forward table in the frozen format, zero rows when there is none.
signal_b_forecast <- function(search, tic, claimed_period_b, tol, cfg_timing, cfg_epoch, cfg_forecast, cfg_b) {
  no <- function(why, eph = NULL, fwd = NULL) {
    list(outcome = "no B forecast", reason = why, table = tibble::tibble(), fwd = fwd, eph = eph)
  }
  if (!identical(search$outcome, "B forecast")) {
    return(no(paste("the detection gate:", search$reason)))
  }
  tms <- timing_run(search$prepared, claimed_period_b, tol, cfg_timing, variants = "real")
  ep <- timing_epoch_run(search$prepared, tms$times, claimed_period_b, tol, cfg_timing, cfg_epoch, variants = "real")
  inp <- forecast_inputs(search$prepared, tms$times, ep$stacks, claimed_period_b, tol, cfg_timing)
  eph <- forecast_fit(inp, sort(inp$seeds$sector), claimed_period_b, tol, cfg_timing, cfg_epoch)
  prereg_none <- list(status = "not_read")
  fwd <- forecast_forward(eph, prereg_none, tic, cfg_b$signal_b_signal, cfg_forecast)
  if (!isTRUE(fwd$ok) || nrow(fwd$forecasts) == 0L) {
    return(no(if (!isTRUE(fwd$ok)) paste("the gate passed but there is no ephemeris:", fwd$reason) else
      "the gate passed but no transit falls in the sector window", eph = eph, fwd = fwd))
  }
  tab <- forecast_frozen_table(fwd, tic, cfg_b$signal_b_signal, cfg_forecast)
  list(outcome = "frozen forecast", reason = sprintf("the gate passed; %d transit%s forecast, %d aliases kept",
                                                      length(unique(fwd$forecasts$cycle)),
                                                      if (length(unique(fwd$forecasts$cycle)) == 1L) "" else "s", fwd$n_alias),
       table = tab, fwd = fwd, eph = eph)
}

# ---- freezing ---------------------------------------------------------------------------------------------------------

# Freeze or check B's own file (A's was frozen before B existed, so B cannot share it). Like forecast_freeze(): the file
# is written once, with its hash; a present file's hash must match or the run stops. The one difference: with no
# forecast and no file there is nothing to freeze, which is a status "none", not an error. Returns forecast_freeze()'s
# list, or list(status = "none", sha256 = NA, files = character(), drift = <empty>).
# `s110_cached` is passed to forecast_freeze() for a first write (FALSE only with evidence that no Sector 110 data is cached;
# NA, the default, and TRUE refuse); the pipeline passes forecast_s110_cached(...) (GitHub #42).
signal_b_freeze <- function(table, csv, sha_path, cfg_forecast, today = Sys.Date(), s110_cached = NA) {
  if (!file.exists(csv) && nrow(table) == 0L) {
    return(list(status = "none", sha256 = NA_character_, files = character(),
                drift = tibble::tibble(key = character(), column = character(), frozen = numeric(),
                                       recomputed = numeric(), note = character())))
  }
  # a run with no forecast still checks the file it froze before; its drift is then every frozen row, as columns of the same shape
  if (nrow(table) == 0L) {
    table <- utils::read.csv(csv, stringsAsFactors = FALSE)[0, , drop = FALSE]
  }
  forecast_freeze(table, csv, sha_path, cfg_forecast, today, s110_cached = s110_cached)
}

# The outcome table written to plans/ beside the search table: one row with the gate's outcome, what became of the
# forecast and the hash when one is frozen.
signal_b_outcome_table <- function(search, fc, freeze, cfg_b) {
  tibble::tibble(
    signal = cfg_b$signal_b_signal, gate_outcome = search$outcome, gate_reason = search$reason,
    outcome = fc$outcome, reason = fc$reason, freeze_status = freeze$status, sha256 = freeze$sha256,
    n_forecast_transits = if (nrow(fc$table) > 0L) length(unique(fc$table$cycle[fc$table$row_type == "forecast"])) else 0L
  )
}
