# Numbers of the finished one-detector slice run (plans/0019-ccd-slice.md): fetch
# seconds, store bytes, usable share, purity, memory, parquet sizes. Reads the
# slice's store and metrics database; writes plans/ccd_slice_run.csv
# (quantity, value, unit, how). Refuses to overwrite an existing file.
# Usage: Rscript --vanilla scripts/archive/record_ccd_run.R <run_id>
args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 1L) {
  message("usage: record_ccd_run.R <run_id>")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
setwd(dirname(dirname(dirname(normalizePath(this_file)))))
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
out <- "plans/ccd_slice_run.csv"
if (file.exists(out)) cli::cli_abort("{.file {out}} exists; evidence is not overwritten.")
cfg <- CONFIG_CCD
st <- PIPELINE_PROJECTS$ccd$store
run_id <- args[1]

man <- targets::tar_read(manifest, store = st)
pur <- targets::tar_read(purity, store = st)
flux <- targets::tar_read(flux_columns, store = st)
stars <- targets::tar_read(stars, store = st)
con <- DBI::dbConnect(duckdb::duckdb(), dbdir = cfg$metrics_db, read_only = TRUE)
on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
q <- function(sql) DBI::dbGetQuery(con, sql)
runs <- q(sprintf("SELECT * FROM runs WHERE run_id = '%s'", run_id))
tg <- q(sprintf("SELECT * FROM targets WHERE run_id = '%s'", run_id))
wk <- q(sprintf("SELECT * FROM workers WHERE run_id = '%s'", run_id))
dk <- q(sprintf("SELECT * FROM disk WHERE run_id = '%s'", run_id))
fe <- tg[tg$family == "fetched", ]

objs <- list.files(file.path(st, "objects"), recursive = TRUE, full.names = TRUE)
sz <- file.size(objs)
branch_bytes <- sum(tg$bytes[tg$family == "fetched"], na.rm = TRUE)
parq <- list.files(cfg$data_dir, pattern = "\\.parquet$", full.names = TRUE)
parq <- parq[basename(parq) != "run_log.parquet"]
ok <- man$status == "ok"
use <- man$rows_kept > 0 & ok
add <- function(q, v, unit, how) data.frame(quantity = q, value = as.numeric(v), unit = unit, how = how)
rows <- rbind(
  add("run_wall", runs$wall_seconds, "s", "metrics runs table"),
  add("n_stars", nrow(man), "stars", "manifest"),
  add("n_status_ok", sum(ok), "stars", "manifest status == ok"),
  add("n_download_failed", sum(man$status == "download_failed"), "stars", "manifest"),
  add("n_parse_failed", sum(man$status == "parse_failed"), "stars", "manifest"),
  add("n_usable", sum(use), "stars", "rows_kept > 0"),
  add("usable_share", mean(use), "share", "usable / all"),
  add("n_on_chosen_ccd", pur$n_on_ccd, "stars", "header camera and ccd equal the chosen detector"),
  add("purity", pur$purity, "share", "on chosen ccd / stars with a header value"),
  add("n_flux_det", sum(flux$n_stars[flux$flux_column %in% "DET_FLUX"]), "stars", "flux column used"),
  add("n_flux_kspsap", sum(flux$n_stars[flux$flux_column %in% "KSPSAP_FLUX"]), "stars", "flux column used"),
  add("download_s_mean", mean(man$download_seconds), "s per star", "manifest, per worker, includes retries and contention"),
  add("download_s_median", stats::median(man$download_seconds), "s per star", "manifest"),
  add("download_s_p90", stats::quantile(man$download_seconds, 0.9), "s per star", "manifest"),
  add("reduce_s_mean", mean(man$reduce_seconds), "s per star", "manifest"),
  add("file_bytes_mean", mean(man$bytes[ok]), "bytes", "downloaded FITS size"),
  add("rows_kept_total", sum(man$rows_kept, na.rm = TRUE), "rows", "manifest"),
  add("rows_kept_per_usable_star", mean(man$rows_kept[use]), "rows", "manifest"),
  add("fetch_phase_wall", as.numeric(difftime(max(fe$end_utc, na.rm = TRUE), min(fe$start_utc, na.rm = TRUE), units = "secs")),
      "s", "first start to last end of the `fetched` branches (8 workers)"),
  add("fetch_seconds_sum", sum(fe$seconds, na.rm = TRUE), "s", "sum over branches"),
  add("fetch_wall_per_star", as.numeric(difftime(max(fe$end_utc, na.rm = TRUE), min(fe$start_utc, na.rm = TRUE), units = "secs")) / nrow(man),
      "s per star", "phase wall / stars (whole pool of 8 workers)"),
  add("store_object_bytes", sum(sz), "bytes", "files under _targets_ccd/objects"),
  add("store_bytes_per_star", sum(sz) / nrow(man), "bytes", "objects / stars"),
  add("fetched_branch_bytes_per_star", branch_bytes / nrow(man), "bytes", "targets metadata, `fetched` branches"),
  add("data_dir_parquet_bytes", sum(file.size(parq)), "bytes", "data/ccd/*.parquet written by the pipeline"),
  add("main_rss_peak", max(dk$main_rss_bytes, na.rm = TRUE), "bytes", "disk table, main process sampled every poll"),
  add("worker_rss_peak", max(wk$rss_peak_bytes, na.rm = TRUE), "bytes", "workers table"),
  add("free_start", runs$free_start_bytes, "bytes", "runs table"),
  add("free_min", runs$free_min_bytes, "bytes", "runs table"),
  add("free_end", runs$free_end_bytes, "bytes", "runs table")
)
for (f in parq) rows <- rbind(rows, add(paste0("bytes:", basename(f)), file.size(f), "bytes", "file size"))
for (fam in unique(tg$family)) {
  d <- tg[tg$family == fam, ]
  rows <- rbind(rows, add(paste0("family_seconds_sum:", fam), sum(d$seconds, na.rm = TRUE), "s", "metrics targets table"))
}
utils::write.csv(rows, out, row.names = FALSE)
print(transform(rows, value = signif(value, 5)), row.names = FALSE)
