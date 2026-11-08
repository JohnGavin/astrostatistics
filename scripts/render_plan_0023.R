# Fill the tables of plans/0023-eb-vetting.md between their BEGIN/END markers from
# plans/eb_vetting_*.csv (the pipeline target eb_vetting_tables). Nothing between a marker
# is typed. Idempotent. Usage (any working directory):
#   Rscript --vanilla scripts/render_plan_0023.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

rd <- function(name) utils::read.csv(file.path("plans", paste0("eb_vetting_", name, ".csv")),
                                     check.names = FALSE, stringsAsFactors = FALSE)
stars <- rd("stars")
checks <- rd("checks")
summ <- rd("summary")
repro <- rd("reproduction")

tmp <- file.path(tempdir(), "eb_vetting_tables")
dir.create(tmp, showWarnings = FALSE)
wr <- function(df, name) utils::write.csv(df, file.path(tmp, paste0(name, ".csv")),
                                          row.names = FALSE, na = "")

st <- stars
for (cn in c("period_d", "duration_d", "snr", "radius_rsun")) st[[cn]] <- signif(st[[cn]], 4L)
wr(st, "stars")
wr(summ[summ$kind == "sample", c("check", "group", "n_stars", "n_pass", "n_flag", "n_indeterminate")],
   "summary_sample")
ctl <- checks[checks$kind == "control", c("tic_id", "check", "outcome", "value", "threshold", "reason")]
ctl$value <- signif(ctl$value, 4L)
ctl$threshold <- signif(ctl$threshold, 4L)
wr(ctl, "control")
rp <- do.call(rbind, lapply(split(repro, repro$tic_id), function(d) {
  data.frame(tic_id = d$tic_id[1], values = nrow(d), same = sum(d$same))
}))
wr(rp, "reproduction")
ind <- checks[checks$outcome == "INDETERMINATE", c("tic_id", "check", "reason")]
wr(ind, "indeterminate")

n_samp <- sum(stars$kind == "sample")
text <- list(
  reproduction_sentence = sprintf(
    "%d of %d values (14 columns for each of %d stars) are the same as in plans/inspect_six_flags.csv.",
    sum(repro$same), nrow(repro), length(unique(repro$tic_id))),
  coverage_sentence = sprintf(
    "The stage ran on %d stars above the vetted cutoff and %d positive control; %d of the %d have prep_status ok.",
    n_samp, sum(stars$kind == "control"), sum(stars$prep_status == "ok"), nrow(stars)),
  outcome_sentence = sprintf(
    "Stage outcome of E1 to E4 over the %d sample stars: %d FLAG, %d INDETERMINATE, %d PASS.",
    n_samp, sum(stars$eb_outcome[stars$kind == "sample"] == "FLAG"),
    sum(stars$eb_outcome[stars$kind == "sample"] == "INDETERMINATE"),
    sum(stars$eb_outcome[stars$kind == "sample"] == "PASS"))
)
plan <- "plans/0023-eb-vetting.md"
writeLines(fill_tables(readLines(plan), tmp, text), plan)
message("filled ", plan)
