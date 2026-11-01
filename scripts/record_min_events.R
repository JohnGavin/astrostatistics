# Read a finished tar_make() run back against plans/0013-min-events.md and write
# plans/min_events_*.csv (the plan's tables are filled from them by
# scripts/render_plan_0013.R). Reads the pipeline's own tables in data/
# (vetting, vetting_summary, vet_signals, flipped_signals, control_vetting,
# stars, signals, threshold); no value is typed. The switched-off check
# (min_events = 1) is recomputed here from the same signal-level tables.
# Logic lives in R/vetting.R and R/vetting_report.R (tested).
# Usage (any working directory):  Rscript --vanilla scripts/record_min_events.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

rd <- function(name) {
  as.data.frame(nanoparquet::read_parquet(file.path(CONFIG$data_dir, paste0(name, ".parquet"))))
}
wr <- function(df, name) {
  utils::write.csv(df, file.path("plans", paste0("min_events_", name, ".csv")),
                   row.names = FALSE, na = "")
}
# the stars the plan names (their home is the plan's prediction list)
SINGLE <- c(139670098, 199754469)
STAYS <- 358108279
CONTROL <- 4206066

stars <- rd("stars")
signals <- rd("signals")
threshold <- rd("threshold")
vet <- rd("vetting")
s2 <- rd("vetting_summary")
vsig <- rd("vet_signals")
flip <- rd("flipped_signals")
min_events <- s2$value[s2$metric == "min_events"]
stopifnot(min_events == CONFIG$min_events)

message("PROGRESS: switched-off check and tables")
# the rule switched off, from the same tables
vet1 <- vetting_star_table(stars, vsig, flip, 1L)
s1 <- vetting_summary_table(vet1, threshold, 1L)
base_cut <- s2$value[s2$metric == "cutoff_baseline"]
vet_cut <- s2$value[s2$metric == "cutoff_vetted"]

# the rule as configured (it may be 1): recompute at N = 2 so the prediction is
# always judged at the proposed value, whatever config.R says after the decision
RULE_N <- 2L
vet2 <- vetting_star_table(stars, vsig, flip, RULE_N)
s_rule <- vetting_summary_table(vet2, threshold, RULE_N)
if (min_events == RULE_N) {
  stopifnot(isTRUE(all.equal(s_rule$value, s2$value)))
}

r1 <- vsig[vsig$rank == 1L, c("tic_id", "n_events_data")]
# the control, judged at the proposed value N = 2, not the configured one
cv <- control_vetting(rd("controls"), rd("control_signals"), rd("control_events"), RULE_N)
ctl_row <- cv[cv$tic_id == CONTROL, , drop = FALSE]
stopifnot(nrow(ctl_row) == 1L)

pred <- vetting_prediction_table(s_rule, s1, vet2, r1, ctl_row, single = SINGLE,
                                 stays = STAYS)
wr(pred, "prediction")
wr(min_events_decision(pred, n_rule = RULE_N), "decision")

# baseline: the stars above the unvetted cutoff, with their rank-1 events
base <- above_cutoff_table(stars, signals, base_cut)
base$n_events_data_rank1 <- r1$n_events_data[match(base$tic_id, r1$tic_id)]
wr(base[, c("tic_id", "best_snr", "period_d", "n_events_data_rank1")], "baseline")

# before and after, star by star: everything above either cutoff
inlist <- vet2$tic_id[(!is.na(vet2$best_snr) & vet2$best_snr > base_cut) |
                        (!is.na(vet2$best_snr_vetted) & vet2$best_snr_vetted > vet_cut)]
ab <- vet2[vet2$tic_id %in% inlist, c("tic_id", "best_snr", "best_snr_vetted")]
ab$n_events_data_rank1 <- r1$n_events_data[match(ab$tic_id, r1$tic_id)]
ab$above_baseline <- !is.na(ab$best_snr) & ab$best_snr > base_cut
ab$above_vetted <- !is.na(ab$best_snr_vetted) & ab$best_snr_vetted > vet_cut
ab$change <- ifelse(ab$above_baseline & ab$above_vetted, "stays",
                    ifelse(ab$above_baseline, "leaves", "enters"))
wr(ab[order(-ab$best_snr), ], "above")

# the named stars' signals (ranks 1 to 3) and the control
named_sig <- function(tic) {
  s <- vsig[vsig$tic_id == tic, c("tic_id", "rank", "period", "snr", "n_events_data")]
  s$passes_rule <- s$n_events_data >= RULE_N
  s
}
named <- dplyr::bind_rows(lapply(c(SINGLE, STAYS), named_sig))
cs <- count_events_with_data(rd("control_signals"), rd("control_events"))
cs <- cs[cs$tic_id == CONTROL, c("tic_id", "rank", "period", "snr", "n_events_data")]
cs$passes_rule <- cs$n_events_data >= RULE_N
named <- dplyr::bind_rows(named, cs)
named$what <- ifelse(named$tic_id == CONTROL, "positive control",
                     ifelse(named$tic_id %in% SINGLE, "single-event star (leaves, predicted)",
                            "three-event star (stays, predicted)"))
wr(named[, c("what", "tic_id", "rank", "period", "snr", "n_events_data", "passes_rule")], "named")

# how the rule acts on the two sides (rank 1 only, the peak the old cutoff used)
f1 <- flip[flip$rank == 1L, ]
fail_f <- f1$n_events_data < RULE_N
fail_r <- r1$n_events_data < RULE_N
top10_f <- order(-f1$snr)[1:10]
sides <- tibble::tibble(
  quantity = c("flipped rank-1 peaks", "flipped rank-1 peaks failing the rule",
               "flipped rank-1 failing, among the 10 highest",
               "real rank-1 signals (all searched stars)",
               "real rank-1 signals failing the rule",
               "real rank-1 failing, among stars above the baseline cutoff"),
  value = c(nrow(f1), sum(fail_f), sum(fail_f[top10_f]), nrow(r1), sum(fail_r),
            sum(r1$n_events_data[match(base$tic_id, r1$tic_id)] < RULE_N))
)
wr(sides, "sides")

headline <- tibble::tibble(
  quantity = c("min_events proposed", "min_events in config.R after the decision",
               "baseline cutoff (flipped q99)", "vetted cutoff (flipped q99, rule on both sides)",
               "stars above the baseline cutoff", "stars above the vetted cutoff",
               "stars above the baseline cutoff with the rule on the real side only",
               "stars that leave the list", "stars that enter the list",
               "searched stars", "stars with no passing flipped peak",
               "switched-off cutoff (min_events = 1)", "switched-off stars above"),
  value = c(RULE_N, min_events, s_rule$value[s_rule$metric == "cutoff_baseline"],
            s_rule$value[s_rule$metric == "cutoff_vetted"],
            s_rule$value[s_rule$metric == "n_above_baseline"],
            s_rule$value[s_rule$metric == "n_above_vetted"],
            s_rule$value[s_rule$metric == "n_above_rule_on_real_only"],
            s_rule$value[s_rule$metric == "n_left_list"],
            s_rule$value[s_rule$metric == "n_entered_list"],
            s_rule$value[s_rule$metric == "n_searched"],
            s_rule$value[s_rule$metric == "n_flipped_no_passing"],
            s1$value[s1$metric == "cutoff_vetted"], s1$value[s1$metric == "n_above_vetted"])
)
wr(headline, "headline")
message("wrote plans/min_events_*.csv")
