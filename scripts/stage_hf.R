# Build the Hugging Face staging directory (plan 0007 step 6). Local files only.
# Usage (any working directory; relative arguments are relative to it):
#   Rscript --vanilla scripts/stage_hf.R [input_dir] [out_dir] [run label] [--project=main|ccd]
# input_dir holds the pipeline's parquet (default: the project config's data_dir); out_dir
# defaults to its hf_stage_dir. --project=ccd stages the one-detector slice
# (plans/0019-ccd-slice.md): CONFIG_CCD, only the tables it has (hf_small_tables),
# one more bin width (hf_extra_bin_minutes) and a card that says what the slice is.
# Appends stage HF_STAGE_LOG_STAGE (R/runlog.R; "1c-hf-stage"), step "stage" (and one
# row per staged file) to the run log, then prints the manifest. verify_hf.R logs
# under its own stage name, so the same run label can be used for both. The upload
# itself is scripts/upload_hf.sh (dry run unless APPLY=1).
args <- commandArgs(trailingOnly = TRUE)
flags <- grep("^--", args, value = TRUE)
args <- setdiff(args, flags)
project <- "main"
for (fl in flags) {
  if (grepl("^--project=(main|ccd)$", fl)) {
    project <- sub("^--project=", "", fl)
  } else {
    cli::cli_abort("usage: stage_hf.R [input_dir] [out_dir] [run label] [--project=main|ccd]")
  }
}
if (length(args) > 3) {
  cli::cli_abort("usage: stage_hf.R [input_dir] [out_dir] [run label] [--project=main|ccd]")
}
# Arguments are relative to the caller's directory: resolve them, then move to
# the project root (found from this file's location, so the cwd is free).
for (i in seq_len(min(length(args), 2L))) args[i] <- normalizePath(args[i], mustWork = FALSE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
if (!file.exists(file.path(root, "config.R"))) {
  cli::cli_abort("no config.R in the project root {.path {root}}")
}
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
cfg <- get(PIPELINE_PROJECTS[[project]]$config, envir = globalenv())
input_dir <- if (length(args) >= 1) args[1] else cfg$data_dir
out_dir <- if (length(args) >= 2) args[2] else cfg$hf_stage_dir
run <- if (length(args) >= 3) args[3] else "stage"

if (project == "ccd") {
  stars_in <- as.data.frame(nanoparquet::read_parquet(file.path(input_dir, "stars.parquet")))
  res <- stage_hf(input_dir, out_dir, repo = cfg$hf_repo, sector = cfg$sector,
                  bin_minutes = cfg$bin_minutes, row_group = cfg$hf_row_group,
                  star_columns = cfg$hf_star_columns, small_tables = cfg$hf_small_tables,
                  extra_bin_minutes = cfg$hf_extra_bin_minutes,
                  slice_note = slice_note(stars_in, cfg$sector))
} else {
  res <- stage_hf(input_dir, out_dir, repo = cfg$hf_repo, sector = cfg$sector,
                  bin_minutes = cfg$bin_minutes, row_group = cfg$hf_row_group,
                  star_columns = cfg$hf_star_columns)
}
m <- res$manifest
print(m[, c("file", "bytes", "rows", "row_groups")], row.names = FALSE)
total <- sum(m$bytes)
cat(sprintf("staged %d files, %.1f MB, %.1f s; dropped columns: %s\n",
            nrow(m), total / 1e6, res$seconds,
            if (length(res$dropped) > 0) paste(res$dropped, collapse = ", ") else "none"))
cat(sprintf("per-star file %s: %d stars, %.1f MB, %.1f s (built and read back against the source)\n",
            res$blob$file, res$blob$n_stars, res$blob$bytes / 1e6, res$blob$seconds))

sha <- system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE)
if (!is.null(attr(sha, "status"))) sha <- NA_character_
now <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
n_stars <- m$rows[m$file == "stars.parquet"]
mk <- function(step, secs, bin = NA_real_, bout = NA_real_) {
  run_log_row(HF_STAGE_LOG_STAGE, run, step, n_stars, NA_integer_, secs, bin, bout, now, sha)
}
rows <- dplyr::bind_rows(
  mk("stage", res$seconds, bin = res$bytes_in, bout = total),
  mk("star_blob", res$blob$seconds, bin = res$bytes_in, bout = res$blob$bytes),
  lapply(seq_len(nrow(m)), function(i) mk(paste0("file:", m$file[i]), NA_real_, bout = m$bytes[i]))
)
append_run_log(rows, cfg$run_log_csv, cfg$data_dir)
cat("run log: appended", nrow(rows), "rows for", HF_STAGE_LOG_STAGE, "/", run, "\n")
