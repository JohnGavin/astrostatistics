# Read the hosted dataset back and compare it with the staged MANIFEST.csv
# (plan 0007 step 7). Run AFTER a real upload; reads the network.
# Usage (any working directory; relative arguments are relative to it):
#   Rscript --vanilla scripts/verify_hf.R [base] [stage_dir] [run label]
# base defaults to hf://datasets/<CONFIG$hf_repo>; a local directory works too
# (that is how the comparison logic is tested offline).
# Checks: every parquet file against the manifest, README.md and MANIFEST.csv
# byte for byte, and cadences_by_star.bin (hosted size equals the manifest's bytes;
# three stars, the first, a middle and the last by cad_offset, each read with ONE
# HTTP Range request that must equal that star's rows in the hosted cadences.parquet).
# Exit codes: 0 PASS (timings appended to the run log, stage HF_VERIFY_LOG_STAGE
#             in R/runlog.R, "1c-hf-verify"; stage_hf.R logs under its own
#             stage name, so both can use one run label),
#             1 FAIL (a read succeeded and disagrees with the manifest),
#             2 usage (also: project root not found), 3 INDETERMINATE
#             (network or repo unreachable, or the manifest is missing or
#             empty: nothing can be said; also the checks PASSED but the run
#             log could not be written, e.g. a repeated run label: STATUS: PASS
#             is still printed, and the message says the log write failed).
#             A run-log problem never exits 1.
# ASTRO_VERIFY_NOLOG=1 skips the run-log append (offline checks).
args <- commandArgs(trailingOnly = TRUE)
if (length(args) > 3) {
  message("usage: verify_hf.R [base] [stage_dir] [run label]")
  quit(status = 2)
}
# Arguments are relative to the caller's directory: resolve them before moving
# to the project root (found from this file's location, so the cwd is free).
if (length(args) >= 1 && !grepl("^[a-z]+://", args[1])) {
  args[1] <- normalizePath(args[1], mustWork = FALSE)
}
if (length(args) >= 2) args[2] <- normalizePath(args[2], mustWork = FALSE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
if (!file.exists(file.path(root, "config.R"))) {
  cli::cli_alert_danger("verify_hf.R: no config.R in the project root {.path {root}}")
  quit(status = 2)
}
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

base <- if (length(args) >= 1) sub("/+$", "", args[1]) else paste0("hf://datasets/", CONFIG$hf_repo)
stage_dir <- if (length(args) >= 2) args[2] else CONFIG$hf_stage_dir
run <- if (length(args) >= 3) args[3] else format(Sys.time(), "verify-%Y%m%dT%H%M%S", tz = "UTC")

man_path <- file.path(stage_dir, "MANIFEST.csv")
if (!file.exists(man_path)) {
  # No staged manifest means nothing to compare against: INDETERMINATE, never
  # 1 (which means a read disagreed with the manifest).
  cli::cli_alert_danger(
    "INDETERMINATE: {.file {man_path}} not found; run scripts/stage_hf.R first"
  )
  quit(status = 3)
}
manifest <- read_hf_manifest(man_path)

res <- verify_hosted(base, manifest, stage_dir)
print(res$table, row.names = FALSE)
if (nzchar(res$reason)) message("reason: ", res$reason)
cat("STATUS:", res$status, "\n")
if (res$status == "FAIL") quit(status = 1)
if (res$status == "INDETERMINATE") {
  message("INDETERMINATE: a hosted file could not be read; nothing is claimed about it")
  quit(status = 3)
}

tm <- hf_capture(function() {
  time_hosted_reads(base, blob = STAR_BLOB_NAME %in% manifest$file, bin_minutes = CONFIG$bin_minutes)
})
if (!is.null(tm$error)) {
  message("INDETERMINATE: timing reads failed: ", tm$error)
  quit(status = 3)
}
print(tm$value, row.names = FALSE)

if (!identical(Sys.getenv("ASTRO_VERIFY_NOLOG"), "1")) {
  sha <- system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE)
  if (!is.null(attr(sha, "status"))) sha <- NA_character_
  now <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  bytes_of <- c("hf_read:stars" = "stars.parquet", "hf_read:one_star_full" = "cadences.parquet",
                "hf_read:one_star_10min" = "cadences_10min.parquet",
                "hf_read:one_star_blob" = STAR_BLOB_NAME, "hf_read:one_star_10min_blob" = STAR_BLOB_NAME)
  t <- tm$value
  rows <- dplyr::bind_rows(lapply(seq_len(nrow(t)), function(i) {
    run_log_row(HF_VERIFY_LOG_STAGE, run, t$step[i], t$n[i], NA_integer_, t$seconds[i],
                bytes_in = manifest$bytes[manifest$file == bytes_of[[t$step[i]]]],
                timestamp_utc = now, git_sha = sha)
  }))
  logged <- hf_capture(function() {
    append_run_log(rows, CONFIG$run_log_csv, CONFIG$data_dir)
  })
  if (!is.null(logged$error)) {
    # The checks are already decided (PASS, printed above); only the log failed.
    message("INDETERMINATE: checks passed but the run log write failed: ",
            gsub("\n", " ", logged$error))
    quit(status = 3)
  }
  cat("run log: appended", nrow(rows), "rows for", HF_VERIFY_LOG_STAGE, "/", run, "\n")
}
quit(status = 0)
