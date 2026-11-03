# Scratch projects for the pipeline-metrics tests: a tiny targets pipeline in a
# temp dir with the same crew-metrics controller option as the real _targets.R.

scratch_cfg <- function(...) {
  utils::modifyList(list(
    metrics_db = "data/metrics.duckdb", metrics_csv = "plans/pipeline_metrics.csv",
    run_log_csv = "plans/run_log.csv", data_dir = "data", metrics_seconds = 1,
    disk_min_free_gib = 0, disk_hard_floor_gib = 0, disk_poll_seconds = 1,
    disk_per_star_parents = "y", n_stars = 3L, n_workers = 2L
  ), list(...))
}

# `targets_code`: the list(...) of targets, as text.
local_scratch_project <- function(targets_code, frame = parent.frame()) {
  dir <- withr::local_tempdir(.local_envir = frame)
  dir <- normalizePath(dir)
  # An empty project .Rprofile, as the real project has: it shadows the user's
  # ~/.Rprofile, which needs packages the Nix shell lacks, so crew workers
  # started in this directory can start.
  writeLines("", file.path(dir, ".Rprofile"))
  writeLines(c(
    "library(targets)",
    "tar_option_set(controller = crew::crew_controller_local(",
    "  workers = 2,",
    "  options_metrics = crew::crew_options_metrics(",
    '    path = "data/metrics/crew", seconds_interval = 1)))',
    targets_code
  ), file.path(dir, "_targets.R"))
  dir
}

SLOW_BRANCHES <- paste(
  "list(",
  "  tar_target(x, 1:3),",
  "  tar_target(y, { big <- numeric(1e7); Sys.sleep(2.5); x * 2 }, pattern = map(x)),",
  "  tar_target(z, sum(unlist(y)))",
  ")",
  sep = "\n"
)

metrics_table <- function(dir, table, cfg = scratch_cfg()) {
  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = file.path(dir, cfg$metrics_db),
                        read_only = TRUE)
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  DBI::dbReadTable(con, table)
}

quiet_run <- function(...) {
  out <- NULL
  utils::capture.output(out <- suppressMessages(run_pipeline_with_metrics(...)))
  out
}
