# Run the pipeline: guarded against filling the disk, and recorded.
# Use this instead of calling tar_make() directly.
#   Rscript --vanilla scripts/run_pipeline.R [stage]
# stage defaults to CONFIG$stage (the label of the run in the metrics tables).
#
# 1. refuses to start when free disk minus the run's projected growth would be
#    below CONFIG$disk_min_free_gib (exit 1), or when free space cannot be read
#    (exit 3);
# 2. runs tar_make() in a background process; a watcher samples free space every
#    CONFIG$disk_poll_seconds and stops tar_make cleanly (SIGINT; the next run
#    resumes from the store) if it falls below CONFIG$disk_hard_floor_gib (exit 1);
# 3. afterwards writes the run to data/metrics.duckdb, plans/pipeline_metrics.csv
#    and plans/run_log.csv.
# Exit codes: 0 ok, 1 run failed / stopped or refused for space, 3 could not tell.
args <- commandArgs(trailingOnly = TRUE)
if (length(args) > 1L) {
  cli::cli_abort("usage: run_pipeline.R [stage]")
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
if (!file.exists(file.path(root, "config.R"))) {
  cli::cli_abort("no config.R in the project root {.path {root}}")
}
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
stage <- if (length(args) == 1L) args[1] else CONFIG$stage

sha <- system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE)
if (length(sha) != 1L) {
  sha <- NA_character_
}
res <- run_pipeline_with_metrics(root, CONFIG, stage, git_sha = sha)
quit(save = "no", status = res$exit_code)
