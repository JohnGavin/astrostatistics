# Evidence of a detector search run (plans/0021-ccd-search.md): the run, its shards, branches,
# disk series, the per-star results' summaries, the CCD-scale cutoff, main's cutoff read from
# its threshold table, their comparison, and one table of measured quantities for the plan's
# predictions. Reads data/metrics.duckdb and the targets store; writes NEW csv files under
# plans/ (refuses to overwrite). Every number in the plan's results comes from these files.
#   Rscript --vanilla scripts/record_ccd_search.R <run_id> --main-threshold=<main threshold.parquet> [--project=ccd_search]
args <- commandArgs(trailingOnly = TRUE)
flags <- grep("^--", args, value = TRUE)
pos <- setdiff(args, flags)
project <- "ccd_search"
main_path <- NA_character_
for (fl in flags) {
  if (grepl("^--project=", fl)) project <- sub("^--project=", "", fl)
  if (grepl("^--main-threshold=", fl)) main_path <- sub("^--main-threshold=", "", fl)
}
if (length(pos) != 1L || is.na(main_path) || !project %in% c("ccd_search", "ccd_search_smoke")) {
  message("usage: record_ccd_search.R <run_id> --main-threshold=<path> [--project=ccd_search|ccd_search_smoke]")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
proj <- PIPELINE_PROJECTS[[project]]
cfg <- get(proj$config)
run_id <- pos[1]
con <- metrics_connect(cfg$metrics_db)
on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
q <- function(sql) DBI::dbGetQuery(con, sprintf(sql, DBI::dbQuoteString(con, run_id)))
runs <- q("SELECT * FROM runs WHERE run_id = %s")
tg <- q("SELECT * FROM targets WHERE run_id = %s AND family = 'shard_search'")
disk <- q("SELECT * FROM disk WHERE run_id = %s ORDER BY time_utc")
wk <- q("SELECT * FROM workers WHERE run_id = %s")
if (nrow(runs) != 1L) {
  message("INDETERMINATE: run ", run_id, " is not in ", cfg$metrics_db)
  quit(status = 3)
}
if (!file.exists(main_path)) {
  message("INDETERMINATE: main's threshold table not found")
  quit(status = 3)
}
rd <- function(name) targets::tar_read_raw(name, store = proj$store)
results <- rd("search_results")
sh <- rd("search_shards")
status <- rd("search_status")
threshold <- rd("threshold")
tag <- gsub("-", "_", cfg$stage)
names_out <- c("run", "shards", "branches", "disk", "status", "threshold", "main_threshold", "comparison", "seconds",
               "measured")
paths <- stats::setNames(file.path("plans", sprintf("%s_%s.csv", tag, names_out)), names_out)
if (any(file.exists(paths))) {
  message("refusing to overwrite: ", paste(paths[file.exists(paths)], collapse = ", "))
  quit(status = 1)
}

main <- as.data.frame(nanoparquet::read_parquet(main_path))
if (!all(c("metric", "value") %in% names(main)) || !"flipped_q99" %in% main$metric) {
  message("INDETERMINATE: main's threshold table lacks metric/value or flipped_q99")
  quit(status = 3)
}
main$source_sha256 <- file_sha256(main_path)
comparison <- ccd_search_comparison(threshold, main[, c("metric", "value")])

gib <- 1024^3
gb <- 1e9
ok <- results[results$search_status == "ok", ]
sec_q <- function(x) stats::quantile(x, c(0, 0.25, 0.5, 0.75, 0.95, 1), na.rm = TRUE, names = FALSE)
seconds <- tibble::tibble(
  quantity = rep(c("search_one_seconds", "bls_seconds", "flipped_seconds", "bin_seconds"), each = 6),
  stat = rep(c("min", "q25", "median", "q75", "q95", "max"), 4),
  value = c(sec_q(ok$seconds), sec_q(ok$bls_seconds), sec_q(ok$flipped_seconds), sec_q(ok$bin_seconds)))
run_row <- cbind(runs[, c("run_id", "stage", "started_utc", "ended_utc", "wall_seconds", "n_workers", "n_built",
                         "n_errored", "n_skipped", "exit_status", "free_start_bytes", "free_end_bytes",
                         "free_min_bytes", "store_start_bytes", "store_end_bytes")],
                 peak_main_rss_bytes = max(disk$main_rss_bytes, na.rm = TRUE),
                 peak_worker_rss_bytes = max(wk$rss_peak_bytes, na.rm = TRUE),
                 max_branch_rss_bytes = max(tg$worker_rss_peak_bytes, na.rm = TRUE),
                 median_branch_rss_bytes = stats::median(tg$worker_rss_peak_bytes, na.rm = TRUE),
                 max_free_drop_gib = (runs$free_start_bytes - runs$free_min_bytes) / gib,
                 n_shards = nrow(sh), n_stars = nrow(results), n_ok = nrow(ok), shard_bytes = sum(sh$bytes))
final_manifest <- file.path(cfg$hf_stage_dir, "MANIFEST.csv")
hosted_bytes <- if (file.exists(final_manifest)) {
  m <- read_hf_manifest(final_manifest)
  sum(m$bytes) + as.numeric(file.size(final_manifest))
} else {
  NA_real_
}
tv <- function(m) threshold$value[threshold$metric == m]
measured <- tibble::tibble(
  quantity = c("shards searched", "stars searched (rows)", "stars with status ok", "share ok",
               "median search_one seconds per star", "median real-search seconds", "median flipped-search seconds",
               "wall hours", "median branch peak RSS GB", "max branch peak RSS GB", "peak main RSS GB",
               "peak disk growth GiB", "store end MB", "shards needing a retry", "share of shards needing a retry",
               "shards with a search_error star", "hosted bytes of the new prefix",
               "flipped_q50", "flipped_q95", "flipped_q99", "flipped_q99_9", "flipped_max",
               "real above flipped_q99", "share of searched real stars above flipped_q99", "real above flipped_q99_9",
               "real above flipped_max", "main flipped_q99", "main real above flipped_q99",
               "ratio of CCD to main flipped_q99"),
  value = c(nrow(sh), nrow(results), nrow(ok), nrow(ok) / nrow(results),
            stats::median(ok$seconds), stats::median(ok$bls_seconds), stats::median(ok$flipped_seconds),
            runs$wall_seconds / 3600, stats::median(tg$worker_rss_peak_bytes, na.rm = TRUE) / gb,
            max(tg$worker_rss_peak_bytes, na.rm = TRUE) / gb, max(disk$main_rss_bytes, na.rm = TRUE) / gb,
            (runs$free_start_bytes - runs$free_min_bytes) / gib, runs$store_end_bytes / 1e6,
            sum(sh$attempts > 1L), mean(sh$attempts > 1L), sum(sh$n_error > 0L), hosted_bytes,
            tv("flipped_q50"), tv("flipped_q95"), tv("flipped_q99"), tv("flipped_q99_9"), tv("flipped_max"),
            tv("n_real_above_flipped_q99"), tv("n_real_above_flipped_q99") / tv("n_real"),
            tv("n_real_above_flipped_q99_9"), tv("n_real_above_flipped_max"),
            main$value[main$metric == "flipped_q99"], main$value[main$metric == "n_real_above_flipped_q99"],
            tv("flipped_q99") / main$value[main$metric == "flipped_q99"]))

utils::write.csv(run_row, paths[["run"]], row.names = FALSE)
utils::write.csv(as.data.frame(sh), paths[["shards"]], row.names = FALSE)
utils::write.csv(tg[, c("target", "status", "start_utc", "end_utc", "seconds", "bytes", "worker",
                        "worker_rss_peak_bytes", "n_samples")], paths[["branches"]], row.names = FALSE)
utils::write.csv(disk, paths[["disk"]], row.names = FALSE)
utils::write.csv(as.data.frame(status), paths[["status"]], row.names = FALSE)
utils::write.csv(as.data.frame(threshold), paths[["threshold"]], row.names = FALSE)
utils::write.csv(main, paths[["main_threshold"]], row.names = FALSE)
utils::write.csv(as.data.frame(comparison), paths[["comparison"]], row.names = FALSE)
utils::write.csv(as.data.frame(seconds), paths[["seconds"]], row.names = FALSE)
utils::write.csv(as.data.frame(measured), paths[["measured"]], row.names = FALSE)
cat("wrote", paths, "\n")
options(width = 200)
print(as.data.frame(measured), row.names = FALSE)
