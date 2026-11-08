# Read the variable-flag run back against the predictions of
# plans/0015-variable-flag.md. Pure functions over the tables the pipeline
# wrote; rec_variable_flag_tables() (R/evidence_records.R, the pipeline target variable_flag_report) calls them and writes
# plans/variable_flag_*.csv. metric_value() and stars_above() are in
# R/vetting_report.R.

# One row per prediction V1 to V10: the text, what was observed, whether it held.
#   s_on / s_off  variable_summary_table() with the flag on / switched off
#   vv_on         variable_vetting_table() with the flag on
#   flags         variable_flag_table()
#   control       the control_variable_check() row of the positive control
#   five          the five variables of plan 0014 (V3)
#   leave, stay   the nine stars above the baseline cutoff predicted to leave / stay (V7)
#   hero          TIC 713222452 (V6)
variable_prediction_table <- function(s_on, s_off, vv_on, flags, control, five,
                                      leave, stay, hero) {
  base_cut <- metric_value(s_on, "cutoff_baseline")
  new_cut <- metric_value(s_on, "cutoff_flagged")
  n_searched <- metric_value(s_on, "n_searched")
  n_flagged <- metric_value(s_on, "n_flagged")
  above_new <- stars_above(vv_on$tic_id, vv_on$best_snr_kept, new_cut)
  is_flagged <- function(t) {
    f <- flags$flagged[match(t, flags$tic_id)]
    !is.na(f) & f
  }
  hero_snr <- vv_on$best_snr[match(hero, vv_on$tic_id)]
  fmt <- function(x) format(signif(x, 5), trim = TRUE)
  yes <- function(x) if (isTRUE(x)) "yes" else "no"
  v1 <- isTRUE(all.equal(metric_value(s_off, "cutoff_flagged"),
                         metric_value(s_off, "cutoff_baseline"), tolerance = 1e-12)) &&
    metric_value(s_off, "n_above_flagged") == metric_value(s_off, "n_above_baseline") &&
    metric_value(s_off, "n_left_list") == 0 && metric_value(s_off, "n_entered_list") == 0
  v6 <- !is_flagged(hero) && isTRUE(hero_snr > new_cut)
  leave_ok <- all(is_flagged(leave)) && !any(leave %in% above_new)
  stay_ok <- !any(is_flagged(stay)) && all(stay %in% above_new)
  n_above <- metric_value(s_on, "n_above_flagged")
  top10 <- metric_value(s_on, "n_flagged_top10_flipped")
  tibble::tibble(
    id = paste0("V", 1:10),
    prediction = c(
      "switched off, the cutoff and the count of stars above it equal the baseline",
      "45 flagged stars among those searched (25 to 80)",
      paste0("the five variables of plan 0014 are all flagged (", length(five), " stars)"),
      "the new cutoff is 40 (33 to 48), below the baseline",
      "at least 5 of the 10 highest flipped rank-1 SNRs belong to flagged stars",
      paste0("TIC ", hero, " is not flagged and is above the new cutoff"),
      "the four short-period stars above the baseline leave (flagged); the other five stay above the new cutoff",
      "8 unflagged stars above the new cutoff (6 to 12)",
      "the positive control is not flagged and stays RECOVERED",
      "fewer than 10% of searched stars are flagged"
    ),
    observed = c(
      paste0("cutoff ", fmt(metric_value(s_off, "cutoff_flagged")), " vs ",
             fmt(metric_value(s_off, "cutoff_baseline")), "; above ",
             metric_value(s_off, "n_above_flagged"), " vs ",
             metric_value(s_off, "n_above_baseline")),
      paste0(n_flagged, " of ", n_searched, " flagged"),
      paste0(sum(is_flagged(five)), " of ", length(five), " flagged"),
      paste0("new cutoff ", fmt(new_cut), " vs baseline ", fmt(base_cut)),
      paste0(top10, " of the 10 highest are flagged"),
      paste0("flagged: ", yes(is_flagged(hero)), "; SNR ", fmt(hero_snr), " vs cutoff ",
             fmt(new_cut)),
      paste0(sum(is_flagged(leave)), " of ", length(leave), " flagged, ",
             sum(leave %in% above_new), " still above; ", sum(stay %in% above_new),
             " of ", length(stay), " stay above, ", sum(is_flagged(stay)), " flagged"),
      paste0(n_above, " stars above ", fmt(new_cut)),
      paste0("flagged: ", yes(control$flagged), "; verdict ", control$verdict_with_flag),
      paste0(n_flagged, " of ", n_searched, " (", fmt(100 * n_flagged / n_searched), "%)")
    ),
    held = c(
      v1,
      n_flagged >= 25 && n_flagged <= 80,
      all(is_flagged(five)),
      new_cut >= 33 && new_cut <= 48 && new_cut < base_cut,
      top10 >= 5,
      v6,
      leave_ok && stay_ok,
      n_above >= 6 && n_above <= 12,
      !isTRUE(control$flagged) && identical(control$verdict_with_flag, "RECOVERED"),
      n_flagged / n_searched < 0.1
    )
  )
}

# The decision rule of plan 0015, applied in this order (first true line wins):
#   1 do not adopt  V1 failed, V9 failed, the star of V6 is flagged, or V10 failed
#   2 adopt         line 1 is false, the new cutoff is below the baseline, V5
#                   held and the star of V6 is above the new cutoff (V6)
#   3 ambiguous     everything else
# `hero_flagged`: whether the star of V6 is flagged. Returns decision, the
# `variable_flag` value to set in config.R, and the reason (the failed items).
variable_flag_decision <- function(pred, s_on, hero_flagged) {
  held <- stats::setNames(pred$held, pred$id)
  below <- metric_value(s_on, "cutoff_flagged") < metric_value(s_on, "cutoff_baseline")
  harm <- c(V1 = !held[["V1"]], V9 = !held[["V9"]], hero_flagged = isTRUE(hero_flagged),
            V10 = !held[["V10"]])
  effect <- c(cutoff_below_baseline = below, V5 = held[["V5"]], V6 = held[["V6"]])
  if (any(harm)) {
    decision <- "do not adopt"
    reason <- paste(names(harm)[harm], collapse = ", ")
  } else if (all(effect)) {
    decision <- "adopt"
    reason <- "none failed"
  } else {
    decision <- "ambiguous"
    reason <- paste(names(effect)[!effect], collapse = ", ")
  }
  tibble::tibble(
    decision = decision, variable_flag = decision == "adopt", failed = reason
  )
}
