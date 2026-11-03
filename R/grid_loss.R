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

# ---- Amendment 1b (post hoc): is the injected peak in a near-tie with its 2P harmonic? ----

# SNR within 1 % of the injected period (s1), within 1 % of twice it (s2), and
# s2 / s1, for one spectrum. 1 = tied, below 1 = the injected period is higher.
harmonic_ratio <- function(spec, inj_period, tol = GRID_LOSS_RULE$window_tol) {
  s1 <- window_peak(spec$period, spec$snr, inj_period, tol)$snr
  s2 <- window_peak(spec$period, spec$snr, 2 * inj_period, tol)$snr
  c(s1 = s1, s2 = s2, ratio = s2 / s1)
}

# The tests of Amendment 1b on a per-row table with columns: status (row_status
# of autoperiod against Ofir), cause (classify_lost() for lost rows, NA else),
# r_auto (s2 / s1 on autoperiod), s1_auto, s2_auto, s1_ofir, s2_ofir.
# T1: share of the C3 lost rows with r_auto >= `hi`, must be >= `share`;
# T2: no lost row among the autoperiod-recovered rows (status lost or both) with
#     r_auto < `lo` (this can fail);
# T3: median s1_ofir / s1_auto and s2_ofir / s2_auto on the lost rows (reported).
# SUPPORTED needs T1 and T2; a missing number makes it INDETERMINATE.
near_tie_tests <- function(rows, hi = 0.9, lo = 0.8, share = 2 / 3) {
  need <- c("status", "cause", "r_auto", "s1_auto", "s2_auto", "s1_ofir", "s2_ofir")
  if (!all(need %in% names(rows))) {
    cli::cli_abort(c("x" = "{.fn near_tie_tests} needs {.field {need}}."))
  }
  lost <- rows[rows$status == "lost", , drop = FALSE]
  c3 <- lost[!is.na(lost$cause) & lost$cause == "C3", , drop = FALSE]
  rec <- rows[rows$status %in% c("lost", "both"), , drop = FALSE]
  low <- rec[!is.na(rec$r_auto) & rec$r_auto < lo, , drop = FALSE]
  t1_share <- if (nrow(c3) == 0L || anyNA(c3$r_auto)) NA_real_ else mean(c3$r_auto >= hi)
  t2_lost <- sum(low$status == "lost")
  t1 <- if (is.na(t1_share)) NA else t1_share >= share
  t2 <- if (anyNA(rec$r_auto)) NA else t2_lost == 0L
  list(
    t1_share = t1_share, t1 = t1, t2_low_rows = nrow(low), t2_lost_among_low = t2_lost, t2 = t2,
    t3_s1 = stats::median(lost$s1_ofir / lost$s1_auto), t3_s2 = stats::median(lost$s2_ofir / lost$s2_auto),
    verdict = if (is.na(t1) || is.na(t2)) "INDETERMINATE" else if (t1 && t2) "SUPPORTED" else "NOT SUPPORTED"
  )
}

# Do alternate transits of a period fall in data gaps? `n_in`: points in each
# successive predicted transit (transit_events()$n_in). A 2P fold then sees exactly
# the transits a P fold sees, so P and 2P cannot be told apart by the data:
# `one_parity_empty` is TRUE when every odd-numbered or every even-numbered event has
# no points while the other parity has some.
parity_summary <- function(n_in) {
  if (length(n_in) < 2L || anyNA(n_in)) {
    cli::cli_abort(c("x" = "Need at least two events and no NA counts."))
  }
  odd <- n_in[seq(1L, length(n_in), by = 2L)] > 0L
  even <- n_in[seq(2L, length(n_in), by = 2L)] > 0L
  tibble::tibble(events = length(n_in), with_data = sum(n_in > 0L), odd_with_data = sum(odd),
                 even_with_data = sum(even),
                 one_parity_empty = (sum(odd) == 0L && sum(even) > 0L) || (sum(even) == 0L && sum(odd) > 0L))
}

# The autoperiod-grid trial periods within +-`window` of any of `centres`
# (sorted, unique): what pass 2 of the two-pass search adds.
refine_periods <- function(auto_periods, centres, window = 0.05) {
  if (length(centres) == 0L || anyNA(centres) || window <= 0) {
    cli::cli_abort(c("x" = "{.arg centres} must be non-empty without NA and {.arg window} > 0."))
  }
  keep <- Reduce(`|`, lapply(centres, function(c) abs(auto_periods - c) <= window * c))
  sort(unique(auto_periods[keep]))
}

# Two-pass search (post hoc variant of plans/0018 Amendment 1b): pass 1 on the
# `cfg` grid ("ofir"), then BLS on the union of that grid and the autoperiod
# trial periods within +-`window` of the best period and, when `harmonics`, of
# half and twice it. Returns the best peak of the union (period, snr, power) and
# the number of periods searched.
two_pass_search <- function(time, flux, err, cfg, harmonics = TRUE, window = 0.05) {
  ap <- reticulate::import("astropy.timeseries", convert = TRUE)
  bls <- ap$BoxLeastSquares(time, flux, dy = err)
  p1 <- as.numeric(search_periods(bls, time, cfg))
  r1 <- bls$power(p1, cfg$bls_durations, objective = cfg$bls_objective, method = "fast")
  pw1 <- as.numeric(r1$power)
  best <- p1[which.max(replace(pw1, !is.finite(pw1), -Inf))]
  auto <- as.numeric(bls$autoperiod(cfg$bls_durations, minimum_period = cfg$bls_min_period,
                                    maximum_period = cfg$bls_max_period,
                                    frequency_factor = cfg$bls_frequency_factor))
  centres <- if (harmonics) c(best, best / 2, 2 * best) else best
  periods <- sort(unique(c(p1, refine_periods(auto, centres, window))))
  res <- bls$power(periods, cfg$bls_durations, objective = cfg$bls_objective, method = "fast")
  pw <- as.numeric(res$power)
  k <- which.max(replace(pw, !is.finite(pw), -Inf))
  tibble::tibble(period = periods[k], snr = as.numeric(res$depth_snr)[k], power = pw[k],
                 n_periods = length(periods))
}
