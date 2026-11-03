# Record the other-years check (plans/0011 amendment, ISSUES.md #9) after tar_make():
#   - plans/control_other_years.csv: one row per (variant, sector): the rule's
#     table and the post hoc variant's table, in the form the plan shows;
#   - plans/other_years_sectors.csv: the sectors MAST lists for the control star
#     and the product of each (which earlier sectors exist, and in what year);
#   - plans/run_log.csv: stage <stage argument>, one row per step.
# Usage (any working directory):
#   Rscript --vanilla scripts/record_other_years.R <run label> <tar_make output file> [stage]
# Exit codes: 0 recorded; 2 usage; 3 INDETERMINATE (the sector query or a fetch
# did not give a table; what could be recorded is, and the reason is printed).
args <- commandArgs(trailingOnly = TRUE)
if (!length(args) %in% c(2L, 3L)) {
  message("usage: record_other_years.R <run label> <tar_make output file> [stage]")
  quit(status = 2)
}
run <- args[1]
args[2] <- normalizePath(args[2], mustWork = FALSE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
stage <- if (length(args) == 3L) args[3] else CONFIG$stage

query <- targets::tar_read(other_sectors)
if (!identical(query$status, "ok")) {
  message("INDETERMINATE: the MAST sector query gave ", query$status, ": ", query$message)
  quit(status = 3)
}
utils::write.csv(as.data.frame(query$sectors[, c("sector", "provenance", "exptime_s", "year")]),
                 "plans/other_years_sectors.csv", row.names = FALSE, na = "")

show <- function(tbl, variant) {
  d <- as.data.frame(tbl)
  d$variant <- variant
  d$depth_ppm <- d$depth * 1e6
  d[, intersect(c("variant", "year", "sector", "exptime_s", "fetch_status", "search_status", "verdict",
                  "reported_rank", "period", "snr", "cutoff_snr", "depth_ppm", "n_events_with_data",
                  "n_events_predicted", "verdict_reason"), names(d))]
}
rule <- targets::tar_read(other_years_tbl)
scaled <- targets::tar_read(other_years_scaled_tbl)
out <- dplyr::bind_rows(show(rule, "rule (settings unchanged)"),
                        show(scaled, "post hoc variant (segment minimum scaled to cadence)"))
utils::write.csv(out, "plans/control_other_years.csv", row.names = FALSE, na = "")
print(out[, c("variant", "year", "sector", "search_status", "verdict", "reported_rank", "period", "snr")])

log_lines <- readLines(args[2], warn = FALSE)
wall <- parse_tar_wall_seconds(log_lines)
if (is.na(wall)) message("INDETERMINATE: no 'ended pipeline' line in ", args[2], "; total_wall will be NA")
sha <- tryCatch(system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE),
                error = function(e) NA_character_)
meta <- targets::tar_meta(fields = c("seconds", "name"))
q_seconds <- meta$seconds[meta$name == "other_sectors"]
parquet <- c(other_years = file.path(CONFIG$data_dir, "other_years.parquet"),
             other_years_scaled = file.path(CONFIG$data_dir, "other_years_scaled.parquet"))
stopifnot(all(file.exists(parquet)))
rows <- other_years_run_log_rows(
  stage, run, CONFIG$n_workers, if (length(q_seconds) == 1L) q_seconds else NA_real_,
  manifest = dplyr::bind_rows(lapply(targets::tar_read(other_fetched), `[[`, "manifest")),
  summary = dplyr::bind_rows(lapply(targets::tar_read(other_searched), `[[`, "summary")),
  parquet = parquet, wall_seconds = wall, git_sha = sha,
  timestamp_utc = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
  summary_scaled = dplyr::bind_rows(lapply(targets::tar_read(other_searched_scaled), `[[`, "summary"))
)
append_run_log(rows, CONFIG$run_log_csv, CONFIG$data_dir)
message("recorded ", nrow(rows), " rows for ", stage, "/", run)
quit(status = 0)
