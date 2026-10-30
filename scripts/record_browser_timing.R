# Record one browser read-timing run (browser/read_timing.html, saved with
# ?save=1 to browser/results/<UTC>-<id>.json by scripts/serve_browser.py):
#   - append one row per step to plans/run_log.csv (stage "1c-hf",
#     run "browser-<started_utc>", step "browser:<id>"; the column mapping is
#     documented in R/browser_timing.R),
#   - append one row per request to plans/browser_read_timing.csv
#     (sanitised: host class, file name, byte range, bytes, ms),
#   - print the PASS / FAIL / INDETERMINATE summary.
# The file is refused if it still holds a signature, an expiry or a URL query string.
# Usage (any working directory):
#   Rscript --vanilla scripts/record_browser_timing.R [--dry-run] <results.json>
# Exit codes: 0 recorded (the verdict is printed, not the exit code), 2 usage,
# 3 INDETERMINATE (the file was refused or unreadable; nothing was written).
# --dry-run (or ASTRO_BROWSER_NOLOG=1) prints the summary without writing either CSV.
# The printed verdict is re-scored from the steps with the current judging rule
# (R/browser_timing.R, browser_overall()); when it differs from the verdict saved in
# the file, the summary says so.
args <- commandArgs(trailingOnly = TRUE)
dry_run <- "--dry-run" %in% args
args <- setdiff(args, "--dry-run")
if (length(args) != 1) {
  message("usage: record_browser_timing.R [--dry-run] <results.json>")
  quit(status = 2)
}
file_arg <- normalizePath(args[1], mustWork = FALSE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
if (!file.exists(file.path(root, "config.R"))) {
  cli::cli_alert_danger("record_browser_timing.R: no config.R in the project root {.path {root}}")
  quit(status = 2)
}
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

res <- tryCatch(read_browser_results(file_arg), error = function(e) e)
if (inherits(res, "error")) {
  message("INDETERMINATE: ", gsub("\n", " ", conditionMessage(res)))
  quit(status = 3)
}

cat(browser_summary_lines(res), sep = "\n")

if (!dry_run && !identical(Sys.getenv("ASTRO_BROWSER_NOLOG"), "1")) {
  sha <- tryCatch(
    system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE),
    error = function(e) NA_character_,
    warning = function(w) NA_character_
  )
  now <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  rows <- browser_run_log_rows(res, git_sha = sha, timestamp_utc = now)
  reqs <- browser_requests_table(res)
  append_run_log(rows, CONFIG$run_log_csv, CONFIG$data_dir)
  append_browser_requests(reqs, file.path("plans", "browser_read_timing.csv"))
  cat(sprintf("run log: appended %d rows for %s / %s; %d request rows in plans/browser_read_timing.csv\n",
              nrow(rows), rows$stage[1], rows$run[1], nrow(reqs)))
}
quit(status = 0)
