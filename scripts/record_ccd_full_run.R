# Evidence of a sharded run (plans/0020-shard-stream.md): one row for the run, one per shard
# (fetch/write seconds), one per shard branch (seconds, worker peak memory), the free-space
# series and the upload log. Reads data/metrics.duckdb and the targets store; writes NEW csv
# files under plans/ (refuses to overwrite).
#   Rscript --vanilla scripts/record_ccd_full_run.R <run_id> [--project=ccd_full]
args <- commandArgs(trailingOnly = TRUE)
flags <- grep("^--", args, value = TRUE)
pos <- setdiff(args, flags)
project <- "ccd_full"
for (fl in flags) if (grepl("^--project=", fl)) project <- sub("^--project=", "", fl)
if (length(pos) != 1L) {
  message("usage: record_ccd_full_run.R <run_id> [--project=ccd_full]")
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
tg <- q("SELECT * FROM targets WHERE run_id = %s AND family = 'shard_result'")
disk <- q("SELECT * FROM disk WHERE run_id = %s ORDER BY time_utc")
wk <- q("SELECT * FROM workers WHERE run_id = %s")
if (nrow(runs) != 1L) {
  message("INDETERMINATE: run ", run_id, " is not in ", cfg$metrics_db)
  quit(status = 3)
}
sm <- targets::tar_read(shard_tables_all, store = proj$store)$summary
tag <- sub("^ccd-", "", cfg$stage)
paths <- file.path("plans", c(sprintf("ccd_%s_run.csv", tag), sprintf("ccd_%s_shards.csv", tag),
                              sprintf("ccd_%s_branches.csv", tag), sprintf("ccd_%s_disk.csv", tag),
                              sprintf("ccd_%s_upload_log.csv", tag)))
if (any(file.exists(paths))) {
  message("refusing to overwrite: ", paste(paths[file.exists(paths)], collapse = ", "))
  quit(status = 1)
}
gib <- 1024^3
run_row <- cbind(runs[, c("run_id", "stage", "started_utc", "ended_utc", "wall_seconds", "n_workers", "n_built",
                         "n_errored", "n_skipped", "exit_status", "free_start_bytes", "free_end_bytes",
                         "free_min_bytes", "store_start_bytes", "store_end_bytes")],
                 peak_main_rss_bytes = max(disk$main_rss_bytes, na.rm = TRUE),
                 peak_worker_rss_bytes = max(wk$rss_peak_bytes, na.rm = TRUE),
                 max_branch_rss_bytes = max(tg$worker_rss_peak_bytes, na.rm = TRUE),
                 median_branch_rss_bytes = stats::median(tg$worker_rss_peak_bytes, na.rm = TRUE),
                 max_free_drop_gib = (runs$free_start_bytes - runs$free_min_bytes) / gib,
                 n_shards = nrow(sm), n_stars = sum(sm$n_stars), n_ok = sum(sm$n_ok), n_usable = sum(sm$n_usable),
                 rows_kept = sum(sm$rows_kept), shard_bytes = sum(sm$bytes))
utils::write.csv(run_row, paths[1], row.names = FALSE)
utils::write.csv(as.data.frame(sm), paths[2], row.names = FALSE)
utils::write.csv(tg[, c("target", "status", "start_utc", "end_utc", "seconds", "bytes", "worker",
                        "worker_rss_peak_bytes", "n_samples")], paths[3], row.names = FALSE)
utils::write.csv(disk, paths[4], row.names = FALSE)
up <- file.path(cfg$data_dir, "upload_log.csv")
if (file.exists(up)) file.copy(up, paths[5])
cat("wrote", paths, "\n")
print(t(run_row))
