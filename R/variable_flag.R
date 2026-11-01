# Variable-star flag (plans/0015-variable-flag.md): a star is variable when its
# real rank-1 BLS peak and its flipped rank-1 BLS peak are at the same period
# (flipped / real within `tol` of 1, 0.5 or 2). A flagged star is removed as a
# whole from the list compared with the noise cutoff AND from the flipped
# distribution the cutoff is taken from, so both sides lose the same stars.
# Pure functions over stored tables: the settings come in as arguments
# (cfg_vet$variable_flag, cfg_vet$variable_flag_tol), never CONFIG.

# Period ratios (flipped / real) that count as "the same period": the period
# itself, and half and double it (a wave with two equal minima per cycle folds
# at twice its period). The same three as flipped_match_snr() in R/inspect.R.
VARIABLE_FLAG_FACTORS <- c(1, 0.5, 2)

check_variable_tol <- function(tol) {
  if (!is.numeric(tol) || length(tol) != 1L || !is.finite(tol) || tol <= 0 || tol >= 0.25) {
    cli::cli_abort(c(
      "x" = "{.arg tol} must be a single number above 0 and below 0.25.",
      "i" = "Got {.val {tol}}; the tolerance is relative, 0.01 is 1%."
    ))
  }
  invisible(tol)
}

check_variable_apply <- function(apply) {
  if (!is.logical(apply) || length(apply) != 1L || is.na(apply)) {
    cli::cli_abort(c(
      "x" = "{.arg apply} must be TRUE or FALSE.",
      "i" = "It is the `variable_flag` setting of the vet stage."
    ))
  }
  invisible(apply)
}

# The factor (1, 0.5 or 2) at which the flipped period matches the real one
# within `tol`, per pair; NA when none does or either period is missing. When
# more than one factor matches (only for a large tol) the first of
# VARIABLE_FLAG_FACTORS wins.
variable_match_factor <- function(real_period, flipped_period, tol) {
  check_variable_tol(tol)
  out <- rep(NA_real_, length(real_period))
  usable <- is.finite(real_period) & is.finite(flipped_period) & real_period > 0
  for (f in rev(VARIABLE_FLAG_FACTORS)) {
    hit <- which(usable & abs(flipped_period / (f * real_period) - 1) <= tol)
    out[hit] <- f
  }
  out
}

# One row per star with a real rank-1 signal. `signals`, `flipped`: tic_id,
# rank, period, snr (the flipped table also has t0, duration, n_events_data,
# unused here). A star with no flipped rank-1 peak is not flagged (no pair to
# compare); its flipped columns are NA.
variable_flag_table <- function(signals, flipped, tol) {
  check_variable_tol(tol)
  real <- signals[signals$rank == 1L, c("tic_id", "period", "snr"), drop = FALSE]
  real <- real[!duplicated(real$tic_id), , drop = FALSE]
  flip <- flipped[flipped$rank == 1L, c("tic_id", "period", "snr"), drop = FALSE]
  m <- match(real$tic_id, flip$tic_id)
  fp <- flip$period[m]
  factor <- variable_match_factor(real$period, fp, tol)
  tibble::tibble(
    tic_id = real$tic_id, period = real$period, snr = real$snr,
    flipped_period = fp, flipped_snr = flip$snr[m],
    period_ratio = fp / real$period, match_factor = factor,
    flagged = !is.na(factor)
  )
}

# One row per sampled star: the real and flipped best SNR before the flag and
# the same two after it. `stars`: tic_id, search_status, best_snr,
# flipped_best_snr; `flags`: variable_flag_table(). `apply` is the
# `variable_flag` setting: FALSE leaves every star in (the switched-off check),
# TRUE sets the "kept" columns to NA for a flagged star, on both sides.
variable_vetting_table <- function(stars, flags, apply) {
  check_variable_apply(apply)
  flagged <- flags$flagged[match(stars$tic_id, flags$tic_id)]
  flagged[is.na(flagged)] <- FALSE
  drop <- apply & flagged
  tibble::tibble(
    tic_id = stars$tic_id, search_status = stars$search_status,
    best_snr = stars$best_snr,
    best_snr_kept = ifelse(drop, NA_real_, stars$best_snr),
    flipped_best_snr = stars$flipped_best_snr,
    flipped_best_snr_kept = ifelse(drop, NA_real_, stars$flipped_best_snr),
    flagged = flagged, applied = apply
  )
}

# Long table (metric, value): the baseline and flagged cutoffs, the stars above
# each, and how the flag acts on the two sides. `vv`: variable_vetting_table();
# `threshold`: the threshold table (metric flipped_q99 is the baseline cutoff).
variable_summary_table <- function(vv, threshold, apply) {
  check_variable_apply(apply)
  base <- threshold$value[threshold$metric == "flipped_q99"]
  ok <- vv[vv$search_status %in% "ok", , drop = FALSE]
  cut <- vetting_cutoff(ok$flipped_best_snr_kept)
  above <- function(x, c) !is.na(x) & x > c
  a_base <- above(vv$best_snr, base)
  a_new <- above(vv$best_snr_kept, cut)
  a_real_only <- above(vv$best_snr_kept, base)
  top10 <- order(-ok$flipped_best_snr)[seq_len(min(10L, nrow(ok)))]
  tibble::tibble(
    metric = c("variable_flag", "cutoff_baseline", "cutoff_flagged",
               "n_searched", "n_flagged",
               "n_removed_real_side", "n_removed_flipped_side",
               "n_flagged_top10_flipped", "n_flagged_above_baseline",
               "n_above_baseline", "n_above_flagged",
               "n_above_rule_on_real_only", "n_left_list", "n_entered_list"),
    value = c(as.numeric(apply), base, cut,
              nrow(ok), sum(ok$flagged),
              sum(is.finite(ok$best_snr) & is.na(ok$best_snr_kept)),
              sum(is.finite(ok$flipped_best_snr) & is.na(ok$flipped_best_snr_kept)),
              sum(ok$flagged[top10]), sum(vv$flagged & a_base),
              sum(a_base), sum(a_new), sum(a_real_only),
              sum(a_base & !a_new), sum(a_new & !a_base))
  )
}

# The positive controls under the flag. `controls`: tic_id, verdict;
# `control_signals`: their real signals; `control_flipped`: their flipped
# signals (flipped_signals_one()). A RECOVERED control that is flagged would
# lose its verdict. Never feeds the cutoff.
control_variable_check <- function(controls, control_signals, control_flipped,
                                   tol, apply) {
  check_variable_apply(apply)
  fl <- variable_flag_table(control_signals, control_flipped, tol)
  m <- match(controls$tic_id, fl$tic_id)
  flagged <- fl$flagged[m]
  flagged[is.na(flagged)] <- FALSE
  tibble::tibble(
    tic_id = controls$tic_id, verdict = controls$verdict,
    period = fl$period[m], snr = fl$snr[m],
    flipped_period = fl$flipped_period[m], flipped_snr = fl$flipped_snr[m],
    match_factor = fl$match_factor[m], flagged = flagged,
    verdict_with_flag = ifelse(
      apply & flagged & controls$verdict %in% "RECOVERED",
      "NOT RECOVERED (flagged variable)", as.character(controls$verdict)
    )
  )
}
