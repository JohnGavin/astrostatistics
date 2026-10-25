# Read the hosted dataset back and compare it with the staged MANIFEST.csv
# (plan 0007 step 7). Run AFTER a real upload; reads the network.
# Usage (working directory = project root):
#   Rscript --vanilla scripts/verify_hf.R [base] [stage_dir] [run label]
# base defaults to hf://datasets/<CONFIG$hf_repo>; a local directory works too
# (that is how the comparison logic is tested offline).
# Exit codes: 0 PASS (timings appended to the run log, stage "1c-hf"),
#             1 FAIL (a read succeeded and disagrees with the manifest),
#             2 usage, 3 INDETERMINATE (network or repo unreachable, or the
#             manifest is empty: nothing can be said).
# ASTRO_VERIFY_NOLOG=1 skips the run-log append (offline checks).
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

args <- commandArgs(trailingOnly = TRUE)
if (length(args) > 3) {
  message("usage: verify_hf.R [base] [stage_dir] [run label]")
  quit(status = 2)
}
base <- if (length(args) >= 1) sub("/+$", "", args[1]) else paste0("hf://datasets/", CONFIG$hf_repo)
stage_dir <- if (length(args) >= 2) args[2] else CONFIG$hf_stage_dir
run <- if (length(args) >= 3) args[3] else format(Sys.time(), "verify-%Y%m%dT%H%M%S", tz = "UTC")

man_path <- file.path(stage_dir, "MANIFEST.csv")
if (!file.exists(man_path)) {
  message("verify_hf.R: ", man_path, " not found; run scripts/stage_hf.R first")
  quit(status = 1)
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

tm <- hf_capture(function() time_hosted_reads(base))
if (!is.null(tm$error)) {
  message("INDETERMINATE: timing reads failed: ", tm$error)
  quit(status = 3)
}
print(tm$value, row.names = FALSE)

if (!identical(Sys.getenv("ASTRO_VERIFY_NOLOG"), "1")) {
  sha <- system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE)
  if (!is.null(attr(sha, "status"))) sha <- NA_character_
  now <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  pq <- manifest[grepl("\\.parquet$", manifest$file), ]
  bytes_of <- c("hf_read:stars" = "stars.parquet", "hf_read:one_star_full" = "cadences.parquet",
                "hf_read:one_star_10min" = "cadences_10min.parquet")
  t <- tm$value
  rows <- dplyr::bind_rows(lapply(seq_len(nrow(t)), function(i) {
    run_log_row("1c-hf", run, t$step[i], t$n[i], NA_integer_, t$seconds[i],
                bytes_in = pq$bytes[pq$file == bytes_of[[t$step[i]]]],
                timestamp_utc = now, git_sha = sha)
  }))
  append_run_log(rows, CONFIG$run_log_csv, CONFIG$data_dir)
  cat("run log: appended", nrow(rows), "rows for 1c-hf /", run, "\n")
}
quit(status = 0)
