# Build the dashboard as one publishable folder (dashboard/_artifact/, gitignored:
# it is rebuilt from the project files and the staged dataset) and check it.
# Usage (inside the project's nix shell):
#   Rscript --vanilla scripts/build_dashboard_artifact.R [--no-hub] [--no-log] [--stage DIR] [--forecast-db FILE]
# --no-log skips the run-log rows (stage "dashboard-artifact": build seconds, check seconds, folder size).
# --no-hub skips the Hugging Face lookups (commit and file checksums); the
# manifest then says "unknown". --stage names the staged dataset (default
# CONFIG$hf_stage_dir under the project; a worktree may point at the main
# checkout's data/hf_stage, read only). --forecast-db names the project database that holds the forecast tables
# of the Predictions page (default data/astro.duckdb under the project: written by the forecast_db target).
# Exit codes: 0 built and every check passed, 1 a check failed, 2 usage or setup.
args <- commandArgs(trailingOnly = TRUE)
stage <- NULL
if ("--stage" %in% args) {
  at <- match("--stage", args)
  stage <- args[at + 1L]
  args <- args[-c(at, at + 1L)]
}
fdb <- NULL
if ("--forecast-db" %in% args) {
  at <- match("--forecast-db", args)
  fdb <- args[at + 1L]
  args <- args[-c(at, at + 1L)]
}
if (length(setdiff(args, c("--no-hub", "--no-log"))) > 0 || (!is.null(stage) && is.na(stage)) || (!is.null(fdb) && is.na(fdb))) {
  message("usage: build_dashboard_artifact.R [--no-hub] [--no-log] [--stage DIR] [--forecast-db FILE]")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
invisible(build_faq_files(".")) # dashboard/_faq.md from faq/faq.yml and faq/values.json; the artifact reads it through faq.qmd
invisible(build_quiz_files(".", stage_cfg(CONFIG, CONFIG_STAGES$quiz))) # dashboard/_quiz.md from quiz/quiz.json, read through quiz.qmd
if (is.null(stage)) stage <- file.path(root, CONFIG$hf_stage_dir)
if (!file.exists(file.path(stage, "MANIFEST.csv"))) {
  message("usage: no staged dataset at ", stage, " (MANIFEST.csv missing)")
  quit(status = 2)
}

if (is.null(fdb)) fdb <- file.path(root, CONFIG$data_dir, CONFIG$forecast_db_file)
if (!file.exists(fdb)) {
  message("usage: no forecast database at ", fdb, " (run the forecast_db target, or name one with --forecast-db)")
  quit(status = 2)
}
t0 <- Sys.time()
manifest <- build_dashboard_artifact(".", stage_dir = stage, repo = CONFIG$hf_repo, bin_minutes = CONFIG$bin_minutes,
                                     hub = !"--no-hub" %in% args, forecast_tables = forecast_db_read(fdb))
build_seconds <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
out <- file.path(root, ARTIFACT_DIR)
t1 <- Sys.time()
found <- artifact_problems(out, file.path(root, LABEL_ALLOW_PATH))
lc_problems <- artifact_lightcurve_problems(file.path(stage, paste0(ARTIFACT_LC_BIN_SOURCE, ".parquet")), file.path(out, "data"))
if (length(lc_problems) > 0) found <- rbind(found, data.frame(check = "light curves", file = "data", detail = lc_problems))
check_seconds <- as.numeric(difftime(Sys.time(), t1, units = "secs"))
if (nrow(found) > 0) {
  cat(sprintf("%s | %s | %s\n", found$check, found$file, found$detail), sep = "")
  cat("artifact checks FAILED\n")
  quit(status = 1)
}
files <- list.files(out, recursive = TRUE)
cat(sprintf("artifact built and checked: %d files, %.1f MB in %s\n", length(files),
            sum(file.size(file.path(out, files))) / 1e6, ARTIFACT_DIR))
print(manifest[, c("file", "bytes", "hub_match")], row.names = FALSE)
if (!"--no-log" %in% args) {
  sha <- tryCatch(system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE),
                  error = function(e) NA_character_, warning = function(w) NA_character_)
  rows <- artifact_run_log_rows(paste0("dashboard-artifact-", format(Sys.time(), "%Y%m%dT%H%M%S", tz = "UTC")), build_seconds,
                                check_seconds, sum(file.size(file.path(out, files))), sha, format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))
  append_run_log(rows, CONFIG$run_log_csv, CONFIG$data_dir)
  cat(sprintf("run log: appended %d rows for stage dashboard-artifact\n", nrow(rows)))
}
quit(status = 0)
