# Derive the summary CSVs of plans/0014-inspect-six.md from
# plans/inspect_six_checks.csv (scripts/archive/inspect_stars.R) and
# plans/inspect_six_verdicts.csv (the by-eye pass), then fill the plan's tables
# between its BEGIN/END markers. Nothing between a marker is typed.
# Idempotent. Usage (any working directory):
#   Rscript --vanilla scripts/archive/render_plan_0014.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

rd <- function(name) utils::read.csv(file.path("plans", name), check.names = FALSE,
                                     stringsAsFactors = FALSE)
wr <- function(df, name) {
  utils::write.csv(df, file.path("plans", paste0("inspect_six_", name, ".csv")),
                   row.names = FALSE, na = "")
}
checks <- rd("inspect_six_checks.csv")
verdicts <- rd("inspect_six_verdicts.csv")
cutoffs <- rd("min_events_headline.csv")
stopifnot(setequal(checks$tic_id, verdicts$tic_id))
v <- verdicts$verdict[match(checks$tic_id, verdicts$tic_id)]
if (!identical(v, checks$rule_verdict)) {
  cli::cli_abort(c(
    "x" = "The recorded verdicts differ from the rule's verdicts in the checks table.",
    "i" = "The verdict class is the rule's; by-eye notes go in the reasons."
  ))
}

wr(checks[, c("tic_id", "rank", "period_d", "duration_d", "snr", "camera", "ccd",
              "tessmag", "radius_rsun", "n_events", "n_events_data")], "list")
flags <- c("S1_edge", "S2_gap", "S3_other_stars", "S4_flipped", "E1_odd_even",
           "E2_secondary", "E3_v_shape", "E4_too_large", "P1_repeats",
           "P2_depths_agree", "P3_not_v", "P4_duration", "P5_size")
wr(checks[, c("tic_id", flags, "rule_verdict")], "flags")
nums <- checks[, c("tic_id", "snr", "flipped_rank1_snr", "flipped_match_snr",
                   "near_edge_share", "near_edge_expected", "near_gap_share",
                   "near_gap_expected", "shared_same_camera",
                   "shared_null_same_camera", "odd_even_sigma",
                   "secondary_over_primary", "shape_ratio", "implied_radius_rjup",
                   "events_chisq_p", "duration_over_expected")]
# a p-value can be 1e-23 or 1: print it as text with its bounds
p <- nums$events_chisq_p
nums$events_chisq_p <- ifelse(is.na(p), "", ifelse(
  p < 1e-4, "<0.0001", ifelse(p > 0.9999, ">0.9999", sprintf("%.4f", p))
))
wr(nums, "numbers")
wr(verdicts, "reasons")
rec <- inspect_recommendation(verdicts$verdict)
wr(rec, "recommendation")
keep <- c("baseline cutoff (flipped q99)",
          "vetted cutoff (flipped q99, rule on both sides)",
          "stars above the baseline cutoff", "stars above the vetted cutoff")
wr(cutoffs[cutoffs$quantity %in% keep, ], "cutoffs")

plan <- "plans/0014-inspect-six.md"
lines <- readLines(plan)
dir_tmp <- file.path(tempdir(), "inspect_six_csv")
dir.create(dir_tmp, showWarnings = FALSE)
for (f in list.files("plans", pattern = "^inspect_six_.*\\.csv$", full.names = TRUE)) {
  file.copy(f, file.path(dir_tmp, sub("^inspect_six_", "", basename(f))), overwrite = TRUE)
}
text <- list(summary = inspect_verdict_sentence(verdicts$verdict),
             recommendation_reason = rec$reason)
writeLines(fill_tables(lines, dir_tmp, text), plan)
message("filled ", plan)
