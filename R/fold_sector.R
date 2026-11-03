# Fold one sector's light curve at a given period and measure what is there
# (plans/0011-positive-control.md, amendment of 2026-11-03; ISSUES.md #9).
# The question: the claimed period was recovered in Sector 32 and not in
# Sector 6; is there a dip at the claimed period in Sector 6, and how does its
# BLS power compare with the three peaks the search reported?
#
# Everything reuses the pipeline: the same preparation and binning
# (prepare_binned()), the same BLS grid and settings (as bls_search()), the
# same peak picking (pick_peaks()), the same event table (transit_events()) and
# fold (fold_depths()). The periods come in as arguments, never typed here. The
# settings come in as arguments (cfg), never CONFIG.

# Run-log stage of scripts/fold_sector6.R (one row per step).
FOLD_LOG_STAGE <- "fold-sector6"

# The whole BLS spectrum on the pipeline's grid: one row per trial period with
# the power, the best epoch and duration at that period, and the depth, its
# error and SNR there. Same grid, durations and objective as bls_search().
bls_spectrum <- function(time, flux, err, cfg) {
  ap <- reticulate::import("astropy.timeseries", convert = TRUE)
  bls <- ap$BoxLeastSquares(time, flux, dy = err)
  periods <- bls$autoperiod(cfg$bls_durations, minimum_period = cfg$bls_min_period,
                            maximum_period = cfg$bls_max_period,
                            frequency_factor = cfg$bls_frequency_factor)
  res <- bls$power(periods, cfg$bls_durations, objective = cfg$bls_objective, method = "fast")
  tibble::tibble(
    period = as.numeric(periods), power = as.numeric(res$power),
    t0 = as.numeric(res$transit_time), duration = as.numeric(res$duration),
    depth = as.numeric(res$depth), depth_err = as.numeric(res$depth_err),
    snr = as.numeric(res$depth_snr)
  )
}

# The three (top_n) peaks of a spectrum, chosen as the search chooses them.
spectrum_peaks <- function(spec, top_n, mask_frac) {
  j <- pick_peaks(spec$period, spec$power, top_n, mask_frac)
  out <- spec[j, , drop = FALSE]
  out$rank <- seq_along(j)
  out
}

# The row of the spectrum at `period`: the highest power among trial periods
# within `tol_frac` of it. An error when the grid has no finite trial there (a
# missing answer is not a zero).
spectrum_at <- function(spec, period, tol_frac) {
  if (length(period) != 1L || !is.finite(period) || period <= 0) {
    cli::cli_abort(c("x" = "{.arg period} must be one positive number.", "i" = "Got {.val {period}}."))
  }
  near <- which(abs(spec$period - period) <= tol_frac * period & is.finite(spec$power))
  if (length(near) == 0L) {
    cli::cli_abort(c("x" = "The grid has no trial period within {100 * tol_frac}% of {period} d."))
  }
  spec[near[which.max(spec$power[near])], , drop = FALSE]
}

# One row of numbers for one sector folded at one period. `b`: the binned light
# curve (time, flux, err); `spec`: bls_spectrum() of it; `peaks`:
# spectrum_peaks(); `period`: the period to fold at, `claimed`: the claimed
# period the row is about (the same, or the period recovered in another year);
# `tol`: the relative tolerance of the control rule (inj_tolerance), used for the
# trial periods that count as "at the period" and for "in the top three".
# depth_*: the BLS box at the best epoch AT that period; fold_*: the fold with
# the pipeline's fold_depths() at that epoch and duration (robust scatter, an
# independent error). power_ratio_third: power at the period over the power of
# the third peak (below 1: the period would not be in the top three);
# power_percentile: the share of the grid with a lower power.
fold_row <- function(label, b, spec, peaks, period, claimed, tol) {
  at <- spectrum_at(spec, period, tol)
  ev <- transit_events(b$time, b$flux, at$period, at$t0, at$duration)
  fd <- fold_depths(b$time, b$flux, at$period, at$t0, at$duration)$primary
  third <- peaks$power[min(3L, nrow(peaks))]
  finite <- is.finite(spec$power)
  tibble::tibble(
    label = label, period_asked = period, period_used = at$period, t0 = at$t0,
    duration_h = at$duration * 24,
    depth_ppm = at$depth * 1e6, depth_err_ppm = at$depth_err * 1e6, snr_bls = at$snr,
    fold_depth_ppm = fd$depth * 1e6, fold_snr = fd$depth / fd$err,
    n_events_predicted = nrow(ev), n_events_with_data = sum(ev$n_in > 0L),
    power = at$power, power_third_peak = third, power_ratio_third = at$power / third,
    power_percentile = mean(spec$power[finite] < at$power),
    top1_period = peaks$period[1], top2_period = peaks$period[2], top3_period = peaks$period[3],
    top1_power = peaks$power[1], top2_power = peaks$power[2], top3_power = peaks$power[3],
    in_top3 = any(vapply(peaks$period, function(p) recovered(p, claimed, tol), logical(1)))
  )
}

# The outcome rows of the plan's prediction table, decided by fixed rules:
# H4 depth over twice the reference depth; H3 SNR over `snr_visible_hi` yet the
# power below the third peak; H2 depth under half the reference, or SNR under
# `snr_visible_lo`, or a power percentile under `pct_min`; H1 the rest with the
# power below the third peak; otherwise "none" (the period is in the top
# three, and the question does not arise). `ref_depth_ppm`: the depth the
# search reported for the year in which the signal was recovered.
fold_outcome <- function(row, ref_depth_ppm, snr_visible_lo = 2, snr_visible_hi = 5, pct_min = 0.9) {
  need <- c("depth_ppm", "snr_bls", "power_ratio_third", "power_percentile")
  if (!all(need %in% names(row)) || nrow(row) != 1L ||
      !all(is.finite(unlist(row[need]))) || !is.finite(ref_depth_ppm) || ref_depth_ppm <= 0) {
    cli::cli_abort(c("x" = "{.fn fold_outcome} needs one row with finite {.field {need}} and a positive reference depth."))
  }
  if (row$depth_ppm > 2 * ref_depth_ppm) return("H4")
  if (row$snr_bls > snr_visible_hi && row$power_ratio_third < 1) return("H3")
  if (row$depth_ppm < 0.5 * ref_depth_ppm || row$snr_bls < snr_visible_lo ||
      row$power_percentile < pct_min) return("H2")
  if (row$power_ratio_third < 1) return("H1")
  "none"
}

# Figure: per fold, the light curve folded at the period (grey: binned points;
# black: median in bins a quarter of the BLS duration wide; red: the BLS box)
# above the BLS spectrum (the period marked in red, the top three peaks in blue).
# folds: list of list(row, b, spec, peaks), written to `file` (PNG via ragg).
plot_fold_sector <- function(folds, file) {
  inspect_png_open(file, width = 7 * length(folds), height = 8)
  on.exit(grDevices::dev.off(), add = TRUE)
  graphics::par(mfrow = c(2, length(folds)), mar = c(4, 4.5, 3, 1), oma = c(0, 0, 0, 0))
  for (k in seq_along(folds)) {
    f <- folds[[k]]
    r <- f$row
    ph <- fold_phase(f$b$time, r$period_used, r$t0)
    ref <- stats::median(f$b$flux)
    graphics::plot(ph, f$b$flux, pch = 16, cex = 0.35, col = "grey70",
                   ylim = inspect_ylim(f$b$flux, ref - r$depth_ppm * 1e-6),
                   xlab = "Days from the best epoch", ylab = "Normalised flux")
    m <- inspect_bin_median(ph, f$b$flux, r$duration_h / 24 / 4)
    graphics::points(m$x, m$y, pch = 16, cex = 0.7, col = "black")
    inspect_box(ref, r$depth_ppm * 1e-6, r$duration_h / 24, r$period_used / 2)
    inspect_panel_title(sprintf("%s folded at %.4f d: depth %.0f ppm, SNR %.1f, %d of %d events with data",
                                r$label, r$period_used, r$depth_ppm, r$snr_bls,
                                r$n_events_with_data, r$n_events_predicted))
    graphics::plot(f$spec$period, f$spec$power, type = "l", col = "grey40", log = "x",
                   xlab = "Trial period (days)", ylab = "BLS power")
    graphics::points(f$peaks$period, f$peaks$power, pch = 1, cex = 1.6, col = "blue3", lwd = 2)
    graphics::abline(v = r$period_used, col = "red3", lty = 2, lwd = 2)
    inspect_panel_title(sprintf("%s BLS spectrum: power at the period %.1f (third peak %.1f), above %.0f%% of the grid",
                                r$label, r$power, r$power_third_peak, 100 * r$power_percentile))
  }
  invisible(file)
}
