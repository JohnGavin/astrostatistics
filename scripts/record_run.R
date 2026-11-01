# Record one finished tar_make() run: append to plans/run_log.csv (and the
# derived data/run_log.parquet) and archive the run's parquet files.
# Usage (any working directory):
#   Rscript --vanilla scripts/record_run.R <run label> <tar_make output file> [stage]
# The stage defaults to CONFIG$stage; give one (for example 2-search) to log a
# run of a later experiment under its own stage name.
args <- commandArgs(trailingOnly = TRUE)
if (!length(args) %in% 2:3) {
  cli::cli_abort("usage: record_run.R <run label> <tar_make output file> [stage]")
}
run <- args[1]
stage_arg <- if (length(args) == 3) args[3] else NA_character_
# The log file is relative to the caller's directory; then move to the project
# root (found from this file's location, so the cwd is free).
args[2] <- normalizePath(args[2], mustWork = FALSE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
if (!file.exists(file.path(root, "config.R"))) {
  cli::cli_abort("no config.R in the project root {.path {root}}")
}
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
stage <- if (is.na(stage_arg)) CONFIG$stage else stage_arg

sha <- tryCatch(
  system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE),
  error = function(e) NA_character_
)
log_lines <- readLines(args[2], warn = FALSE)
wall <- parse_tar_wall_seconds(log_lines)
if (is.na(wall)) {
  message("INDETERMINATE: no 'ended pipeline' line in ", args[2],
          "; total_wall will be NA")
}

meta <- targets::tar_meta(fields = c("seconds", "parent", "type"))
names_pq <- c("cadences", "stars", "signals", "events", "manifest",
              "calibration", "quality_bits", "quality_cadences", "threshold",
              "vetting", "vetting_summary", "flipped_signals", "vet_signals",
              "claims_check")
parquet <- stats::setNames(
  file.path(CONFIG$data_dir, paste0(names_pq, ".parquet")), names_pq
)
stopifnot(all(file.exists(parquet)))

rows <- build_run_log_rows(
  stage = stage, run = run, n_workers = CONFIG$n_workers,
  manifest = targets::tar_read(manifest),
  summary = targets::tar_read(search_tables)$summary,
  meta = meta, parquet = parquet, wall_seconds = wall, git_sha = sha,
  timestamp_utc = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
)
append_run_log(rows, CONFIG$run_log_csv, CONFIG$data_dir)

# Archive this run's tables so a later run (different ceiling) can be compared.
arch <- file.path(CONFIG$data_dir, "runs", paste(stage, run, sep = "_"))
dir.create(arch, recursive = TRUE, showWarnings = FALSE)
file.copy(parquet, arch, overwrite = TRUE)
message("recorded ", nrow(rows), " rows for ", stage, "/", run,
        "; archived to ", arch)
