# Record one dashboard cold-load timing run (scripts/time_dashboard.mjs --json FILE)
# in plans/run_log.csv: stage "dashboard", step "page:<name>", one run label per
# cold load (R/dashboard_timing.R documents the columns). Prints the summary.
# Usage (inside the project's nix shell, any working directory):
#   node scripts/time_dashboard.mjs --json /tmp/dash.json
#   Rscript --vanilla scripts/record_dashboard_timing.R [--dry-run] /tmp/dash.json
# Exit codes: 0 recorded (the timing verdict is printed, not the exit code),
# 2 usage, 3 INDETERMINATE (the file was missing or malformed; nothing written).
# --dry-run prints the summary and the rows without writing.
args <- commandArgs(trailingOnly = TRUE)
dry_run <- "--dry-run" %in% args
args <- setdiff(args, "--dry-run")
if (length(args) != 1) {
  message("usage: record_dashboard_timing.R [--dry-run] <timing.json>")
  quit(status = 2)
}
file_arg <- normalizePath(args[1], mustWork = FALSE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
if (!file.exists(file.path(root, "config.R"))) {
  message("record_dashboard_timing.R: no config.R in the project root ", root)
  quit(status = 2)
}
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

res <- tryCatch(read_dashboard_timing(file_arg), error = function(e) e)
if (inherits(res, "error")) {
  message("INDETERMINATE: ", gsub("\n", " ", conditionMessage(res)))
  quit(status = 3)
}
cat(dashboard_timing_summary(res), sep = "\n")

sha <- tryCatch(
  system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE),
  error = function(e) NA_character_,
  warning = function(w) NA_character_
)
now <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
rows <- dashboard_timing_rows(res, git_sha = sha, timestamp_utc = now)
if (dry_run) {
  print(as.data.frame(rows[, c("run", "step", "seconds_sum", "bytes_in")]), row.names = FALSE)
} else {
  append_run_log(rows, CONFIG$run_log_csv, CONFIG$data_dir)
  cat(sprintf("run log: appended %d rows for stage dashboard (%d runs)\n", nrow(rows), length(unique(rows$run))))
}
quit(status = 0)
