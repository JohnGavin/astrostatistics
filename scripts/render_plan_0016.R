# Fill the tables of plans/0016-tic-713222452.md from the CSVs that
# the pipeline target followup_csvs wrote (plans/tic_<id>_*.csv). Nothing between a
# BEGIN/END marker is typed. Idempotent.
# Usage (any working directory):  Rscript --vanilla scripts/render_plan_0016.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

stem <- sprintf("tic_%.0f", CONFIG$followup_tic_id)
dir_tmp <- file.path(tempdir(), "followup_csv")
dir.create(dir_tmp, showWarnings = FALSE)
for (suffix in c("queries", "result", "verdict")) {
  src <- file.path("plans", paste0(stem, "_", suffix, ".csv"))
  if (!file.exists(src)) {
    cli::cli_abort("{.file {src}} is missing; run the pipeline (target followup_csvs) first.")
  }
  file.copy(src, file.path(dir_tmp, paste0(suffix, ".csv")), overwrite = TRUE)
}
plan <- "plans/0016-tic-713222452.md"
lines <- readLines(plan)
writeLines(fill_tables(lines, dir_tmp), plan)
message("filled ", plan)
