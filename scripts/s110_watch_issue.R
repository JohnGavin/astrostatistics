# The issue text of the weekly release watch (plans/0037-s110-scoring.md, "Release watch"; GitHub #11): the title and body of the issue
# for the LAST row of the probe log, written to two files. Used by scripts/s110_watch_ci.sh only when the probe says present.
# Usage (any working directory):
#   Rscript --vanilla scripts/s110_watch_issue.R <title file> <body file> [<probe log csv>]
# The log defaults to plans/<s110_watch_stem>.csv. Exit codes: 0 written; 3 INDETERMINATE (the log is missing or unreadable, or its
# last row is not present: nothing is written); 2 usage.
args <- commandArgs(trailingOnly = TRUE)
if (!length(args) %in% c(2L, 3L)) {
  message("usage: s110_watch_issue.R <title file> <body file> [<probe log csv>]")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
title_file <- normalizePath(args[1], mustWork = FALSE)
body_file <- normalizePath(args[2], mustWork = FALSE)
csv_arg <- if (length(args) == 3L) normalizePath(args[3], mustWork = FALSE) else NA_character_

status <- tryCatch({
  setwd(root)
  source("config.R")
  source("R/s110_watch.R")
  csv <- if (is.na(csv_arg)) file.path(CONFIG$plans_dir, paste0(CONFIG$s110_watch_stem, ".csv")) else csv_arg
  if (!file.exists(csv)) {
    stop("the probe log ", csv, " does not exist")
  }
  log <- utils::read.csv(csv, stringsAsFactors = FALSE)
  it <- s110_watch_issue_text(log[nrow(log), , drop = FALSE], file.path(CONFIG$plans_dir, paste0(CONFIG$s110_watch_stem, ".csv")))
  writeLines(it$title, title_file)
  writeLines(it$body, body_file)
  0L
}, error = function(e) {
  message("INDETERMINATE: no issue text: ", conditionMessage(e))
  3L
})
quit(status = status)
