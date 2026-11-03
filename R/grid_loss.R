# Why do some injections that autoperiod recovers drop on the Ofir grid?
# (plans/0018-period-grid.md, Amendment 1; ISSUES.md #3). Pure helpers: the
# categories, their order and the thresholds are the plan's words, written before
# the lost rows were listed. scripts/diagnose_grid_loss.R drives them.

# Thresholds of the plan, one home (values come in as arguments below).
GRID_LOSS_RULE <- list(
  window_tol = 0.01, # "within 1 %": the injection test's own tolerance
  drop_frac = 0.1, # C2: the signal SNR on the Ofir grid is more than 10 % lower
  margin_frac = 0.1, # C4: peak kept within 10 %; autoperiod's margin over its runner-up within 10 %
  harmonics = c(1 / 3, 1 / 2, 2, 3), # pick_peaks()'s masked harmonics
  share = 2 / 3 # a cause is "leading" if it holds for this share of the lost rows
)

GRID_LOSS_CATEGORIES <- c("C1", "C2", "C3", "C4", "C5", "C6")

# Status of each row between two arms' recovered flags (same row order):
# "lost" (first arm recovers, second does not), "gained" (the reverse), "both",
# "neither". An NA flag is an error, not a status.
row_status <- function(first, second) {
  if (length(first) != length(second) || anyNA(first) || anyNA(second)) {
    cli::cli_abort(c("x" = "{.arg first} and {.arg second} must be equal-length flags without NA."))
  }
  ifelse(first & second, "both", ifelse(first, "lost", ifelse(second, "gained", "neither")))
}

# The highest SNR among trial periods within `tol` (relative) of `centre`, and the
# period it is at. An error when the grid has no trial there.
window_peak <- function(periods, snr, centre, tol = GRID_LOSS_RULE$window_tol) {
  near <- which(abs(periods - centre) <= tol * centre & is.finite(snr))
  if (length(near) == 0L) {
    cli::cli_abort(c("x" = "No trial period within {100 * tol}% of {centre} d."))
  }
  k <- near[which.max(snr[near])]
  list(snr = snr[k], period = periods[k], n_trials = length(near))
}

# The search's top `top_n` peaks (pick_peaks() masking) of one spectrum, and
# the first of them that is NOT within `tol` of `centre` (the runner-up to the
# injected signal). `spec` has period and power. Returns list(peaks, runner_snr,
# runner_period); runner is NA when every peak is the signal.
peaks_and_runner <- function(spec, centre, top_n, mask_frac, tol = GRID_LOSS_RULE$window_tol) {
  j <- pick_peaks(spec$period, spec$power, top_n, mask_frac)
  pk <- spec[j, , drop = FALSE]
  pk$rank <- seq_along(j)
  other <- which(abs(pk$period - centre) > tol * centre)
  list(peaks = pk,
       runner_snr = if (length(other)) pk$snr[other[1]] else NA_real_,
       runner_period = if (length(other)) pk$period[other[1]] else NA_real_)
}

# Median relative step between neighbouring trial periods around `centre`
# (within `tol`): the grid's local spacing as a fraction of the period.
local_rel_step <- function(periods, centre, tol = 0.05) {
  p <- sort(periods[abs(periods - centre) <= tol * centre])
  if (length(p) < 2L) {
    return(NA_real_)
  }
  stats::median(diff(p)) / centre
}

# Name the cause of ONE lost row by the plan's order C1 to C6. `r` is a one-row
# list or data frame with:
#   inj_period; grid_min, grid_max (the Ofir grid's range); sig_snr_auto,
#   sig_snr_ofir (best SNR within 1 % of the injected period on each grid);
#   auto_runner_snr (autoperiod's highest peak outside that window);
#   ofir_best_period (the Ofir grid's rank-1 period); baseline_days;
#   baseline_p10 (10th percentile of the baselines of the rows recovered by both).
# Any missing (NA) field a category needs makes the answer NA_character_ for
# that category's test only when it is the one deciding: a category cannot be
# claimed on a missing number, so the row falls through (and is C6 only if all
# categories were decidable and none held; otherwise "INDETERMINATE").
classify_lost <- function(r, rule = GRID_LOSS_RULE) {
  need <- c("inj_period", "grid_min", "grid_max", "sig_snr_auto", "sig_snr_ofir",
            "auto_runner_snr", "ofir_best_period", "baseline_days", "baseline_p10")
  if (!all(need %in% names(r))) {
    cli::cli_abort(c("x" = "{.fn classify_lost} needs {.field {need}}.",
                     "i" = "Missing {.field {setdiff(need, names(r))}}."))
  }
  r <- as.list(r)
  if (anyNA(unlist(r[c("inj_period", "grid_min", "grid_max", "ofir_best_period")]))) {
    return("INDETERMINATE")
  }
  if (r$inj_period < r$grid_min || r$inj_period > r$grid_max) {
    return("C1")
  }
  if (is.na(r$sig_snr_auto) || is.na(r$sig_snr_ofir)) {
    return("INDETERMINATE")
  }
  if (r$sig_snr_ofir < (1 - rule$drop_frac) * r$sig_snr_auto) {
    return("C2")
  }
  ratio <- r$ofir_best_period / r$inj_period
  if (any(abs(ratio - rule$harmonics) <= rule$window_tol * rule$harmonics)) {
    return("C3")
  }
  if (!is.na(r$auto_runner_snr) &&
      r$sig_snr_auto <= (1 + rule$margin_frac) * r$auto_runner_snr) {
    return("C4") # peak kept (not C2), best peak elsewhere (not C1, C2), thin margin
  }
  if (!is.na(r$baseline_days) && !is.na(r$baseline_p10) && r$baseline_days < r$baseline_p10) {
    return("C5")
  }
  "C6"
}

# Share of lost rows per category and the verdict: the leading cause is the
# category holding for at least `rule$share` of the rows; none = INDETERMINATE
# (mixed causes), the largest named only as the largest. An empty set is an
# error (nothing was lost: there is nothing to diagnose).
leading_cause <- function(classes, rule = GRID_LOSS_RULE) {
  if (length(classes) == 0L) {
    cli::cli_abort(c("x" = "No lost rows to diagnose."))
  }
  tab <- table(factor(classes, levels = c(GRID_LOSS_CATEGORIES, "INDETERMINATE")))
  n <- length(classes)
  top <- names(tab)[which.max(tab)]
  hit <- tab[[top]] / n >= rule$share && top != "INDETERMINATE"
  list(counts = tab, n = n, largest = top, largest_share = tab[[top]] / n,
       verdict = if (hit) top else "INDETERMINATE")
}
