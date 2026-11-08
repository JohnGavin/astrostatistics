# Run the pipeline: guarded against filling the disk, and recorded.
# Use this instead of calling tar_make() directly.
#   Rscript --vanilla scripts/run_pipeline.R [stage] [--project=main|ccd|ccd_full|ccd_full_smoke|ccd_full_resume|ccd_search|ccd_search_smoke|flipped_tail] [--names=a,b,...] [--offline]
# stage defaults to the project's config stage (the label of the run in the
# metrics tables). --project picks the targets project from PIPELINE_PROJECTS in
# config.R: main (default: _targets.R, store _targets, CONFIG), ccd (the
# one-detector slice: _targets_ccd.R, store _targets_ccd, CONFIG_CCD), ccd_full (the
# whole detector in shards, plans/0020: _targets_ccd_full.R) or ccd_full_smoke (the
# same script on 2 shards of 50 stars); ccd_full_resume, ccd_search, ccd_search_smoke
# and flipped_tail are the other entries of PIPELINE_PROJECTS (a test keeps the usage
# line equal to that list).
# --names=a,b,... runs only those targets and their outdated ancestors (plain
# names, comma separated). --offline refuses (exit 2, naming them) when any
# target that would run, ancestors included, is in the project's entry of
# PIPELINE_NETWORK_TARGETS (config.R); a project without an entry cannot be
# judged (exit 3). Nothing is requested or built when it refuses.
#
# 1. refuses to start when free disk minus the run's projected growth would be
#    below the config's disk_min_free_gib (exit 1), or when free space cannot be
#    read (exit 3);
# 2. runs tar_make() in a background process; a watcher samples free space every
#    disk_poll_seconds and stops tar_make cleanly (SIGINT; the next run
#    resumes from the store) if it falls below disk_hard_floor_gib (exit 1);
# 3. afterwards writes the run to data/metrics.duckdb, plans/pipeline_metrics.csv
#    and plans/run_log.csv.
# Exit codes: 0 ok, 1 run failed / stopped or refused for space, 2 usage or
# --offline refused, 3 could not tell. The arguments are handled by
# run_pipeline_cli() in R/run_pipeline.R.
args <- commandArgs(trailingOnly = TRUE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
if (!file.exists(file.path(root, "config.R"))) {
  cli::cli_abort("no config.R in the project root {.path {root}}")
}
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

sha <- system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE)
if (length(sha) != 1L) {
  sha <- NA_character_
}
quit(save = "no", status = run_pipeline_cli(args, root, sha = sha))
