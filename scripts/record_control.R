# Record the positive-control run (plans/0011) after tar_make():
#   - plans/control_result.csv, control_signals.csv, control_events.csv: the
#     control tables as the plan shows them;
#   - plans/control_isolation.csv: the sample outputs now against the archived
#     stage 1c-trim run (data/runs/1c-trim_n1000), table by table;
#   - plans/run_log.csv: stage CONFIG$stage ("1c-control"), one row per step;
#   - data/runs/<stage>_<run>/: a copy of the control parquet files.
# Usage (any working directory):
#   Rscript --vanilla scripts/record_control.R <run label> <tar_make output file> [reference run dir]
# Exit codes: 0 recorded and the sample outputs are unchanged; 1 a sample output
# differs from the reference; 2 usage; 3 INDETERMINATE (a reference table is
# missing, so isolation could not be judged; the rest is still recorded).
args <- commandArgs(trailingOnly = TRUE)
if (!length(args) %in% c(2L, 3L)) {
  message("usage: record_control.R <run label> <tar_make output file> [reference run dir]")
  quit(status = 2)
}
run <- args[1]
args[-1] <- normalizePath(args[-1], mustWork = FALSE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
ref_dir <- if (length(args) == 3L) args[3] else file.path(CONFIG$data_dir, "runs", "1c-trim_n1000")

tables <- targets::tar_read(control_tables)
long <- control_result_long(tables$controls)
utils::write.csv(long, "plans/control_result.csv", row.names = FALSE)
sig <- as.data.frame(tables$control_signals)
utils::write.csv(sig, "plans/control_signals.csv", row.names = FALSE)
ev <- as.data.frame(tables$control_events)
utils::write.csv(ev, "plans/control_events.csv", row.names = FALSE)
sample_tables <- c("signals", "stars", "events", "threshold", "calibration", "manifest")
iso <- compare_sample_outputs(CONFIG$data_dir, ref_dir, sample_tables)
iso$reference <- basename(ref_dir)
utils::write.csv(iso, "plans/control_isolation.csv", row.names = FALSE)
print(as.data.frame(iso))

log_lines <- readLines(args[2], warn = FALSE)
wall <- parse_tar_wall_seconds(log_lines)
if (is.na(wall)) message("INDETERMINATE: no 'ended pipeline' line in ", args[2], "; total_wall will be NA")
sha <- tryCatch(system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE),
                error = function(e) NA_character_)
names_pq <- c("controls", "control_signals", "control_events", "control_cadences")
parquet <- stats::setNames(file.path(CONFIG$data_dir, paste0(names_pq, ".parquet")), names_pq)
stopifnot(all(file.exists(parquet)))
fetched <- targets::tar_read(control_fetched)
searched <- targets::tar_read(control_searched)
rows <- control_run_log_rows(
  CONFIG$stage, run, CONFIG$n_workers,
  manifest = dplyr::bind_rows(lapply(fetched, `[[`, "manifest")),
  summary = dplyr::bind_rows(lapply(searched, `[[`, "summary")),
  meta = targets::tar_meta(fields = c("seconds", "parent", "type")),
  parquet = parquet, wall_seconds = wall, git_sha = sha,
  timestamp_utc = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
)
append_run_log(rows, CONFIG$run_log_csv, CONFIG$data_dir)
arch <- file.path(CONFIG$data_dir, "runs", paste(CONFIG$stage, run, sep = "_"))
dir.create(arch, recursive = TRUE, showWarnings = FALSE)
invisible(file.copy(parquet, arch, overwrite = TRUE))
message("recorded ", nrow(rows), " rows for ", CONFIG$stage, "/", run, "; archived to ", arch)
cat(control_sentence(long), sep = "\n")

if (any(iso$state == "DIFFERENT")) {
  message("FAIL: a sample output differs from ", basename(ref_dir), ": ",
          paste(iso$table[iso$state == "DIFFERENT"], collapse = ", "))
  quit(status = 1)
}
if (any(iso$state == "INDETERMINATE")) {
  message("INDETERMINATE: reference table missing: ",
          paste(iso$table[iso$state == "INDETERMINATE"], collapse = ", "))
  quit(status = 3)
}
message("isolation: all ", nrow(iso), " sample tables identical to ", basename(ref_dir))
quit(status = 0)
