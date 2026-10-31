# Build the Hugging Face staging directory (plan 0007 step 6). Local files only.
# Usage (any working directory; relative arguments are relative to it):
#   Rscript --vanilla scripts/stage_hf.R [input_dir] [out_dir] [run label]
# input_dir holds the pipeline's parquet (default CONFIG$data_dir); out_dir
# defaults to CONFIG$hf_stage_dir. Appends stage HF_STAGE_LOG_STAGE (R/runlog.R;
# "1c-hf-stage"), step "stage" (and one row per staged file) to the run log, then
# prints the manifest. verify_hf.R logs under its own stage name, so the same run
# label can be used for both. The upload itself is scripts/upload_hf.sh (dry run
# unless APPLY=1).
args <- commandArgs(trailingOnly = TRUE)
if (length(args) > 3) {
  cli::cli_abort("usage: stage_hf.R [input_dir] [out_dir] [run label]")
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
input_dir <- if (length(args) >= 1) args[1] else CONFIG$data_dir
out_dir <- if (length(args) >= 2) args[2] else CONFIG$hf_stage_dir
run <- if (length(args) >= 3) args[3] else "stage"

res <- stage_hf(input_dir, out_dir, repo = CONFIG$hf_repo, sector = CONFIG$sector,
                bin_minutes = CONFIG$bin_minutes, row_group = CONFIG$hf_row_group,
                star_columns = CONFIG$hf_star_columns)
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
append_run_log(rows, CONFIG$run_log_csv, CONFIG$data_dir)
cat("run log: appended", nrow(rows), "rows for", HF_STAGE_LOG_STAGE, "/", run, "\n")
