# How much keeping the single-file artifact in step with the Quarto site costs: lines changed per dashboard commit by
# file set (git history) and build seconds by build (plans/run_log.csv). File sets and stages: config.R DASHBOARD_COST.
# Usage: Rscript --vanilla scripts/two_builds_cost.R [--since <sha>]
#   --since <sha>  also summarise the commits after <sha> (for example the commits of one piece of work)
# Writes plans/two_builds_cost.csv (one row per dashboard commit) and plans/two_builds_cost_summary.csv.
# Exit codes: 0 written, 2 usage, 3 INDETERMINATE (git history or the run log could not be read; nothing written).
args <- commandArgs(trailingOnly = TRUE)
since <- NULL
if ("--since" %in% args) {
  at <- match("--since", args)
  since <- args[at + 1L]
  args <- args[-c(at, at + 1L)]
}
if (length(args) > 0 || (!is.null(since) && is.na(since))) {
  message("usage: two_builds_cost.R [--since <sha>]")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

log <- tryCatch(system2("git", c("-C", shQuote(root), "log", "--no-ext-diff", "--numstat", "--format=@@%H%x09%cI"), stdout = TRUE, stderr = FALSE),
                error = function(e) structure(character(), status = 1L), warning = function(w) structure(character(), status = 1L))
if (!is.null(attr(log, "status")) || length(log) == 0L) {
  message("INDETERMINATE: git history could not be read; nothing written")
  quit(status = 3)
}
numstat <- parse_numstat_log(log)
if (nrow(numstat) == 0L) {
  message("INDETERMINATE: git log gave no file changes (was --no-ext-diff honoured?); nothing written")
  quit(status = 3)
}
run_log <- tryCatch(utils::read.csv(CONFIG$run_log_csv, stringsAsFactors = FALSE), error = function(e) NULL)
if (is.null(run_log) || !all(c("stage", "run", "step", "seconds_sum") %in% names(run_log))) {
  message("INDETERMINATE: ", CONFIG$run_log_csv, " could not be read; nothing written")
  quit(status = 3)
}
by_commit <- two_builds_cost_by_commit(numstat, DASHBOARD_COST$file_sets)
scopes <- list(all = by_commit$sha)
if (!is.null(since)) {
  after <- tryCatch(system2("git", c("-C", shQuote(root), "rev-list", paste0(since, "..HEAD")), stdout = TRUE, stderr = FALSE),
                    error = function(e) NULL, warning = function(w) NULL)
  if (is.null(after)) {
    message("INDETERMINATE: the commits after ", since, " could not be listed; nothing written")
    quit(status = 3)
  }
  scopes[[paste0("after ", substr(since, 1, 7))]] <- by_commit$sha[by_commit$sha %in% after]
}
summary <- two_builds_summary(by_commit, two_builds_seconds(run_log, DASHBOARD_COST$stages), scopes)
utils::write.csv(by_commit, "plans/two_builds_cost.csv", row.names = FALSE)
utils::write.csv(summary, "plans/two_builds_cost_summary.csv", row.names = FALSE)
print(summary, row.names = FALSE)
quit(status = 0)
