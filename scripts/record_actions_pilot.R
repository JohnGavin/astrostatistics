# Ingest the log of one GitHub Actions pilot run into plans/actions_pilot_*.csv (plans/0038-actions-shard-pilot.md).
#   Rscript --vanilla scripts/record_actions_pilot.R <log file> <run id> [--tag=<tag>] [--out=<dir>]
# <log file> is the text of the run's job logs (for example `gh run view <run id> --log > run.log`); <run id> is the
# GitHub run number, recorded in both tables. The PILOT_TIMING lines are parsed by R/pilot_record.R (never read by
# hand), the baseline is derived from the laptop run's committed tables, and the verdict follows the plan's rules with
# the thresholds of CONFIG_PILOT. It writes plans/actions_pilot_shards.csv and plans/actions_pilot_verdict.csv (with
# --tag, actions_pilot_<tag>_*.csv, for a second run) and refuses to overwrite either.
# Exit codes: 0 recorded (the verdict is printed: GO, NO-GO or INDETERMINATE; it is not the exit code), 1 a log line was
# malformed or a table already exists, 2 usage, 3 the log has no plan line, so how many shards were started is unknown.
args <- commandArgs(trailingOnly = TRUE)
flags <- grep("^--", args, value = TRUE)
pos <- setdiff(args, flags)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
valued <- function(name) {
  hit <- grep(paste0("^--", name, "="), flags, value = TRUE)
  if (length(hit) == 0L) "" else sub(paste0("^--", name, "="), "", hit[length(hit)])
}
if (length(pos) != 2L || length(setdiff(flags, grep("^--(tag|out)=", flags, value = TRUE))) > 0L) {
  message("usage: record_actions_pilot.R <log file> <run id> [--tag=<tag>] [--out=<dir>]")
  quit(save = "no", status = 2L)
}
log_path <- normalizePath(pos[1], mustWork = FALSE)
if (!file.exists(log_path)) {
  message("no such log file: ", pos[1])
  quit(save = "no", status = 2L)
}
out_dir <- if (nzchar(valued("out"))) normalizePath(valued("out"), mustWork = FALSE) else file.path(root, "plans")
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
cfg <- CONFIG_PILOT

res <- tryCatch({
  parsed <- pilot_parse_log(readLines(log_path, warn = FALSE))
  if (is.null(parsed$plan)) {
    message("INDETERMINATE: the log has no plan line, so the number of shards started is unknown")
    3L
  } else {
    baseline <- pilot_baseline(utils::read.csv(cfg$pilot_baseline_branches), utils::read.csv(cfg$pilot_baseline_search),
                               utils::read.csv(cfg$pilot_baseline_shards))
    sector_shards <- pilot_sector_shards(utils::read.csv(cfg$pilot_selection_csv), cfg$shard_size)
    shards <- pilot_shards_table(parsed)
    verdict <- pilot_verdict(shards, parsed$plan$n_shards, baseline, cfg, sector_shards = sector_shards)
    paths <- pilot_write_records(shards, verdict, out_dir, run_id = pos[2], tag = valued("tag"))
    print(verdict[, c("check", "value", "bound", "state")], row.names = FALSE)
    cat("wrote", basename(paths), "\nVERDICT:", verdict$state[verdict$check == "verdict"], "\n")
    0L
  }
}, error = function(e) {
  message("record_actions_pilot.R: ", conditionMessage(e))
  1L
})
quit(save = "no", status = res)
