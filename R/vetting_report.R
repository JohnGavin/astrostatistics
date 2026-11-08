# Read the vetting run back against the predictions of plans/0013-min-events.md.
# Pure functions over the tables the pipeline wrote; rec_min_events_tables()
# (R/evidence_records.R, the pipeline target min_events_report) calls them and
# the file targets write plans/min_events_*.csv.

# Value of one metric of a (metric, value) table.
metric_value <- function(tab, metric) {
  tab$value[match(metric, tab$metric)]
}

# Stars above a cutoff by a best-SNR column (NA never counts).
stars_above <- function(tic_id, snr, cutoff) {
  tic_id[!is.na(snr) & snr > cutoff]
}

# One row per prediction P1 to P10: the text, what was observed and whether it
# held. s2 / s1: vetting_summary_table() with the rule on / switched off
# (min_events = 1); vet: vetting_star_table() with the rule on; rank1_n: tic_id
# and n_events_data of each star's rank-1 real signal; control: the
# control_vetting() row of the positive control; single: the stars predicted to
# leave; stays: the star predicted to stay; repeating_n: events with data from
# which a rank-1 signal counts as repeating (P5).
vetting_prediction_table <- function(s2, s1, vet, rank1_n, control, single, stays,
                                     repeating_n = 8L) {
  base_cut <- metric_value(s2, "cutoff_baseline")
  vet_cut <- metric_value(s2, "cutoff_vetted")
  above_base <- stars_above(vet$tic_id, vet$best_snr, base_cut)
  above_vet <- stars_above(vet$tic_id, vet$best_snr_vetted, vet_cut)
  above_real_only <- stars_above(vet$tic_id, vet$best_snr_vetted, base_cut)
  rep_star <- above_base[above_base %in% rank1_n$tic_id[rank1_n$n_events_data >= repeating_n]]
  n_searched <- metric_value(s2, "n_searched")
  no_pass <- metric_value(s2, "n_flipped_no_passing")
  fmt <- function(x) format(signif(x, 5), trim = TRUE)
  yes <- function(x) if (isTRUE(x)) "yes" else "no"
  p1 <- isTRUE(all.equal(metric_value(s1, "cutoff_vetted"), metric_value(s1, "cutoff_baseline"),
                         tolerance = 1e-12)) &&
    metric_value(s1, "n_above_vetted") == metric_value(s1, "n_above_baseline") &&
    metric_value(s1, "n_left_list") == 0 && metric_value(s1, "n_entered_list") == 0
  held_p9 <- identical(control$verdict_with_rule, "RECOVERED") &&
    identical(as.integer(control$reported_rank), 2L) &&
    isTRUE(control$n_events_data_matched >= 2L)
  tibble::tibble(
    id = paste0("P", 1:10),
    prediction = c(
      "min_events = 1 reproduces the baseline cutoff and the count of stars above it",
      paste0("TIC ", single[1], " leaves the list"),
      paste0("TIC ", single[2], " leaves the list"),
      paste0("TIC ", stays, " stays above the cutoff"),
      paste0("no star whose rank-1 signal has ", repeating_n,
             " or more events with data leaves the list"),
      "the vetted cutoff is lower than the baseline cutoff and not below 35",
      "7 stars (range 6 to 8) are above the vetted cutoff",
      "fewer than 5% of searched stars have no passing flipped peak",
      "the positive control stays RECOVERED at rank 2 with at least 2 events with data",
      "rule on the real side only (baseline cutoff) leaves the same stars above as both sides"
    ),
    observed = c(
      paste0("cutoff ", fmt(metric_value(s1, "cutoff_vetted")), " vs ",
             fmt(metric_value(s1, "cutoff_baseline")), "; above ",
             metric_value(s1, "n_above_vetted"), " vs ", metric_value(s1, "n_above_baseline")),
      paste0("above after the rule: ", yes(single[1] %in% above_vet)),
      paste0("above after the rule: ", yes(single[2] %in% above_vet)),
      paste0("above after the rule: ", yes(stays %in% above_vet)),
      paste0(length(rep_star), " such stars above before; ",
             sum(rep_star %in% above_vet), " still above"),
      paste0("vetted cutoff ", fmt(vet_cut), " vs baseline ", fmt(base_cut)),
      paste0(length(above_vet), " stars above ", fmt(vet_cut)),
      paste0(no_pass, " of ", n_searched, " (", fmt(100 * no_pass / n_searched), "%)"),
      paste0(control$verdict_with_rule, ", rank ", control$reported_rank, ", ",
             control$n_events_data_matched, " events with data"),
      paste0(length(above_real_only), " stars above ", fmt(base_cut), " vs ",
             length(above_vet), " above ", fmt(vet_cut), "; same set: ",
             yes(setequal(above_real_only, above_vet)))
    ),
    held = c(
      p1,
      !(single[1] %in% above_vet),
      !(single[2] %in% above_vet),
      stays %in% above_vet,
      all(rep_star %in% above_vet),
      vet_cut < base_cut && vet_cut >= 35,
      length(above_vet) >= 6 && length(above_vet) <= 8,
      no_pass / n_searched < 0.05,
      held_p9,
      setequal(above_real_only, above_vet)
    )
  )
}

# The decision rule of plan 0013, applied to the prediction table:
#   not add     any of P1, P4, P5, P8, P9 failed (harmful, or the machinery is
#               wrong)
#   ambiguous   the harm checks held but any of P2, P3, P6, P7, P10 failed: an
#               effect nobody predicted is not evidence for the rule, so it is
#               not added either
#   add         every prediction held
# The plan's first bullet ("add if P1-P5, P8, P9 hold") and its third ("if only
# P2, P3, P6, P7 or P10 fail the result is ambiguous") overlap when only P6, P7
# or P10 fail. This function applies the conservative reading (ambiguous); the
# plan records that choice. Returns decision, the min_events value the evidence
# supports, and the predictions that failed.
min_events_decision <- function(pred, n_rule = 2L) {
  held <- stats::setNames(pred$held, pred$id)
  failed <- names(held)[!held]
  harm <- c("P1", "P4", "P5", "P8", "P9")
  decision <- if (any(harm %in% failed)) {
    "not add"
  } else if (length(failed) > 0) {
    "ambiguous"
  } else {
    "add"
  }
  tibble::tibble(
    decision = decision,
    min_events = if (decision == "add") as.integer(n_rule) else 1L,
    failed = if (length(failed)) paste(failed, collapse = ", ") else "none"
  )
}

# Before and after, star by star: every star above either cutoff. The cutoffs
# come from s_rule, the vetting_summary_table() computed with the rule ON (never
# the summary stored for a switched-off config, whose vetted cutoff is the
# baseline one and would hide every star that enters). vet: vetting_star_table()
# with the rule on; rank1_n: tic_id and n_events_data of the rank-1 signals.
# change is "stays", "leaves" or "enters".
vetting_above_table <- function(vet, rank1_n, s_rule) {
  base_cut <- metric_value(s_rule, "cutoff_baseline")
  vet_cut <- metric_value(s_rule, "cutoff_vetted")
  above_base <- !is.na(vet$best_snr) & vet$best_snr > base_cut
  above_vet <- !is.na(vet$best_snr_vetted) & vet$best_snr_vetted > vet_cut
  ab <- vet[above_base | above_vet, c("tic_id", "best_snr", "best_snr_vetted")]
  ab$n_events_data_rank1 <- rank1_n$n_events_data[match(ab$tic_id, rank1_n$tic_id)]
  ab$above_baseline <- !is.na(ab$best_snr) & ab$best_snr > base_cut
  ab$above_vetted <- !is.na(ab$best_snr_vetted) & ab$best_snr_vetted > vet_cut
  ab$change <- ifelse(ab$above_baseline & ab$above_vetted, "stays",
                      ifelse(ab$above_baseline, "leaves", "enters"))
  ab[order(-ab$best_snr), ]
}

# The control's signals with their event counts. control_events holds only the
# transits of the reported signal, so a rank with no rows there was never
# measured: its n_events_data and passes_rule are NA ("not computed"), not 0 and
# FALSE.
control_named_signals <- function(control_signals, control_events, tic, n_rule) {
  cs <- count_events_with_data(control_signals, control_events)
  cs <- cs[cs$tic_id == tic, c("tic_id", "rank", "period", "snr", "n_events_data")]
  measured <- paste(cs$tic_id, cs$rank) %in% paste(control_events$tic_id, control_events$rank)
  cs$n_events_data[!measured] <- NA_integer_
  cs$passes_rule <- cs$n_events_data >= n_rule
  cs
}
