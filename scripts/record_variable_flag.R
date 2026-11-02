# Read a finished tar_make() run back against plans/0015-variable-flag.md and
# write plans/variable_flag_*.csv (the plan's tables are filled from them by
# scripts/render_plan_0015.R). Reads the pipeline's own tables in data/ (stars,
# signals, threshold, flipped_signals, variable_summary, controls,
# control_signals, control_flipped); the six stars of plan 0014 come from
# plans/inspect_six_list.csv. The flag is recomputed here both ON and OFF from
# the same stored tables, so the prediction is always judged with the rule on,
# whatever config.R says after the decision. Logic lives in R/variable_flag.R
# and R/variable_flag_report.R (tested); no value is typed except the star ids
# the plan names (their home is the plan's prediction list).
# Usage (any working directory):  Rscript --vanilla scripts/record_variable_flag.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

rd <- function(name) {
  as.data.frame(nanoparquet::read_parquet(file.path(CONFIG$data_dir, paste0(name, ".parquet"))))
}
wr <- function(df, name) {
  utils::write.csv(df, file.path("plans", paste0("variable_flag_", name, ".csv")),
                   row.names = FALSE, na = "")
}
# the stars the plan names (V3, V6, V7, V9)
HERO <- 713222452
CONTROL <- 4206066
LEAVE <- c(180977390, 140899863, 201370911, 766107955)
STAY <- c(32829837, 358108279, 199754469, 38707720, 139670098)

stars <- rd("stars")
signals <- rd("signals")
threshold <- rd("threshold")
flip <- rd("flipped_signals")
tol <- CONFIG$variable_flag_tol
six <- utils::read.csv("plans/inspect_six_list.csv", check.names = FALSE)
FIVE <- setdiff(six$tic_id, HERO)
stopifnot(length(FIVE) == 5L, HERO %in% six$tic_id)

message("PROGRESS: flags, switched-off check and tables")
flags <- variable_flag_table(signals, flip, tol)
# the pipeline's own tables must equal this recomputation
stopifnot(isTRUE(all.equal(as.data.frame(flags), rd("variable_flags"))))
vv_on <- variable_vetting_table(stars, flags, TRUE)
vv_off <- variable_vetting_table(stars, flags, FALSE)
s_on <- variable_summary_table(vv_on, threshold, TRUE)
s_off <- variable_summary_table(vv_off, threshold, FALSE)
s_cfg <- rd("variable_summary")
if (isTRUE(CONFIG$variable_flag)) {
  stopifnot(isTRUE(all.equal(s_cfg$value, s_on$value)))
} else {
  stopifnot(isTRUE(all.equal(s_cfg$value, s_off$value)))
}
base_cut <- metric_value(s_on, "cutoff_baseline")
new_cut <- metric_value(s_on, "cutoff_flagged")

# the control, judged with the flag on, from the pipeline's own control tables
ctl_all <- control_variable_check(rd("controls"), rd("control_signals"),
                                  rd("control_flipped"), tol, TRUE)
stopifnot(all.equal(rd("control_variable")$flagged, control_variable_check(
  rd("controls"), rd("control_signals"), rd("control_flipped"), tol,
  CONFIG$variable_flag)$flagged))
ctl <- ctl_all[ctl_all$tic_id == CONTROL, , drop = FALSE]
stopifnot(nrow(ctl) == 1L)

# baseline: the stars above the unflagged cutoff, with their period
base <- above_cutoff_table(stars, signals, base_cut)
baseline_tbl <- base[, c("tic_id", "best_snr", "period_d")]
baseline_tbl$flagged <- flags$flagged[match(baseline_tbl$tic_id, flags$tic_id)]
wr(baseline_tbl, "baseline")
# the stars named as leaving / staying must be the nine above the baseline cutoff
stopifnot(setequal(c(LEAVE, STAY), base$tic_id))

pred <- variable_prediction_table(s_on, s_off, vv_on, flags, ctl, five = FIVE,
                                  leave = LEAVE, stay = STAY, hero = HERO)
wr(pred, "prediction")
hero_flagged <- flags$flagged[match(HERO, flags$tic_id)]
wr(variable_flag_decision(pred, s_on, hero_flagged), "decision")

# before and after, star by star: everything above either cutoff
above_new <- !is.na(vv_on$best_snr_kept) & vv_on$best_snr_kept > new_cut
above_old <- !is.na(vv_on$best_snr) & vv_on$best_snr > base_cut
ab <- vv_on[above_new | above_old, c("tic_id", "best_snr", "flagged")]
ab$period_d <- flags$period[match(ab$tic_id, flags$tic_id)]
ab$above_baseline <- ab$tic_id %in% vv_on$tic_id[above_old]
ab$above_new <- ab$tic_id %in% vv_on$tic_id[above_new]
ab$change <- ifelse(ab$above_baseline & ab$above_new, "stays",
                    ifelse(ab$above_baseline, "leaves", "enters"))
wr(ab[order(-ab$best_snr), ], "above")

# the named stars and the control
named_row <- function(what, tic) {
  k <- match(tic, flags$tic_id)
  tibble::tibble(
    what = what, tic_id = tic, flagged = flags$flagged[k], period = flags$period[k],
    snr = flags$snr[k], flipped_period = flags$flipped_period[k],
    flipped_snr = flags$flipped_snr[k], match_factor = flags$match_factor[k],
    above_baseline = tic %in% vv_on$tic_id[above_old],
    above_new = tic %in% vv_on$tic_id[above_new]
  )
}
named <- dplyr::bind_rows(
  named_row("above the baseline, predicted to leave", LEAVE),
  named_row("above the baseline, predicted to stay", STAY),
  named_row("plan 0014 variable, predicted flagged", FIVE),
  named_row("plan 0014 real-looking dip", HERO)
)
named <- dplyr::bind_rows(named, tibble::tibble(
  what = "positive control (rank-1 peak)", tic_id = ctl$tic_id, flagged = ctl$flagged,
  period = ctl$period, snr = ctl$snr, flipped_period = ctl$flipped_period,
  flipped_snr = ctl$flipped_snr, match_factor = ctl$match_factor,
  above_baseline = ctl$snr > base_cut, above_new = ctl$snr > new_cut
))
wr(named, "named")

# how the rule acts on the two sides, and how many flags chance alone gives:
# the flipped periods shuffled across stars (the pairs no longer belong to one
# star) and matched again, 200 times
ok <- flags[flags$tic_id %in% stars$tic_id[stars$search_status %in% "ok"], ]
have <- is.finite(ok$flipped_period)
set.seed(1)
shuffled <- vapply(seq_len(200), function(i) {
  fp <- ok$flipped_period
  fp[have] <- sample(fp[have])
  sum(!is.na(variable_match_factor(ok$period, fp, tol)))
}, numeric(1))
top10 <- order(-vv_on$flipped_best_snr)[1:10]
sides <- tibble::tibble(
  quantity = c("searched stars", "flagged (real rank-1 peak removed)",
               "flagged (flipped rank-1 peak removed)",
               "flagged by chance, flipped periods shuffled across stars (mean of 200)",
               "flagged by chance, 95th percentile of the 200 shuffles",
               "flagged with real period under 1 d", "flagged with real period 1 d or over",
               "flagged among the 10 highest flipped rank-1 SNRs",
               "flagged among the stars above the baseline cutoff"),
  value = c(metric_value(s_on, "n_searched"),
            metric_value(s_on, "n_removed_real_side"),
            metric_value(s_on, "n_removed_flipped_side"),
            mean(shuffled), unname(stats::quantile(shuffled, 0.95, type = 7)),
            sum(ok$flagged & ok$period < 1), sum(ok$flagged & ok$period >= 1),
            sum(vv_on$flagged[top10]), sum(baseline_tbl$flagged))
)
wr(sides, "sides")

headline <- tibble::tibble(
  quantity = c("variable_flag in config.R after the decision", "tolerance (relative)",
               "baseline cutoff (flipped q99)", "new cutoff (flipped q99, flagged stars removed)",
               "searched stars", "stars flagged (each side)",
               "stars above the baseline cutoff", "stars above the new cutoff",
               "stars above the baseline cutoff with the flag on the real side only",
               "stars that leave the list", "stars that enter the list",
               "switched-off cutoff (variable_flag = FALSE)", "switched-off stars above",
               "TIC 713222452 best SNR"),
  value = c(as.numeric(CONFIG$variable_flag), tol, base_cut, new_cut,
            metric_value(s_on, "n_searched"), metric_value(s_on, "n_flagged"),
            metric_value(s_on, "n_above_baseline"), metric_value(s_on, "n_above_flagged"),
            metric_value(s_on, "n_above_rule_on_real_only"),
            metric_value(s_on, "n_left_list"), metric_value(s_on, "n_entered_list"),
            metric_value(s_off, "cutoff_flagged"), metric_value(s_off, "n_above_flagged"),
            vv_on$best_snr[match(HERO, vv_on$tic_id)])
)
wr(headline, "headline")
message("wrote plans/variable_flag_*.csv")
