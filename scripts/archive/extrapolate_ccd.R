# Extrapolate the measured one-detector slice to the full detector and the full
# sector (plans/0019-ccd-slice.md, "Decision rule"). Reads the slice's recorded
# numbers (plans/ccd_slice_run.csv, data/ccd/hf_stage/MANIFEST.csv,
# plans/ccd_slice_reads/hf_read_speed.csv, data/metrics.duckdb); writes
# plans/ccd_slice_extrapolation.csv (quantity, slice, full_ccd, sector, method) and
# plans/ccd_slice_footers.csv. Refuses to overwrite.
# Usage: Rscript --vanilla scripts/archive/extrapolate_ccd.R <run_id> <run label of the read timing>
args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 2L) {
  message("usage: extrapolate_ccd.R <run_id> <read run label>")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
setwd(dirname(dirname(dirname(normalizePath(this_file)))))
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
out <- "plans/ccd_slice_extrapolation.csv"
if (file.exists(out) || file.exists("plans/ccd_slice_footers.csv")) cli::cli_abort("evidence exists; not overwritten.")
cfg <- CONFIG_CCD
run_id <- args[1]
GiB <- 1024^3

run <- utils::read.csv("plans/ccd_slice_run.csv", stringsAsFactors = FALSE)
r <- function(q) run$value[run$quantity == q]
man <- utils::read.csv(file.path(cfg$hf_stage_dir, "MANIFEST.csv"), stringsAsFactors = FALSE)
reads <- utils::read.csv("plans/ccd_slice_reads/hf_read_speed.csv", stringsAsFactors = FALSE)
reads <- reads[reads$run == args[2], ]
med <- function(v, f) reads$median_s[reads$variant == v & reads$file == f]

n_slice <- r("n_stars")
n_ccd <- utils::read.csv("plans/ccd_slice_selection.csv")$n_stars[1] # the chosen detector's predicted stars
n_sector <- 628730 # target list rows (scripts/archive/select_ccd.R labelled 628,730)
n_pool <- utils::read.csv("plans/ccd_slice_selection.csv")$n_unanimous[1]
sc_ccd <- n_ccd / n_slice
sc_sec <- n_sector / n_slice

# footer = the length word before the final "PAR1" of each parquet file
footer_bytes <- function(path) {
  con <- file(path, "rb")
  on.exit(close(con))
  seek(con, file.size(path) - 8)
  readBin(con, "integer", size = 4L, endian = "little")
}
pq <- man[grepl("\\.parquet$", man$file), ]
ft <- data.frame(file = pq$file, bytes = pq$bytes, rows = pq$rows, row_groups = pq$row_groups,
                 footer_bytes = vapply(pq$file, function(f) footer_bytes(file.path(cfg$hf_stage_dir, f)), numeric(1)))
utils::write.csv(ft, "plans/ccd_slice_footers.csv", row.names = FALSE)
cad_footer <- ft$footer_bytes[ft$file == "cadences.parquet"]
cad_rg <- ft$row_groups[ft$file == "cadences.parquet"]

# a lean index (tic_id, cad_offset, cad_bytes, cad_rows) as its own parquet file
stars <- as.data.frame(nanoparquet::read_parquet(file.path(cfg$hf_stage_dir, "stars.parquet")))
lean <- file.path(tempdir(), "lean_index.parquet")
write_parquet_ordered(stars[, STAR_INDEX_COLUMNS], lean, "tic_id", cfg$hf_row_group, types = WHOLE_NUMBER_TYPES)
lean_bytes <- file.size(lean)
stars_bytes <- man$bytes[man$file == "stars.parquet"]

# memory by target (workers table is per process; targets table has per-target peak)
con <- DBI::dbConnect(duckdb::duckdb(), dbdir = cfg$metrics_db, read_only = TRUE)
on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
tg <- DBI::dbGetQuery(con, sprintf(
  "SELECT family, max(worker_rss_peak_bytes) AS rss FROM targets WHERE run_id = '%s' GROUP BY family ORDER BY rss DESC", run_id))
peak_family <- tg$family[1]
peak_rss <- tg$rss[1]

hosted_bytes <- sum(man$bytes)
disk_slice <- r("store_object_bytes") + r("data_dir_parquet_bytes") + hosted_bytes
upload_s <- 60 # measured wall of the one upload: 18:23:16 to 18:24:17 UTC incl. two shell round trips (upper bound)
mk <- function(q, slice, full, sector, how) data.frame(quantity = q, slice = slice, full_ccd = full, sector = sector, method = how)
lin <- function(q, v, unit, how = "linear in stars") mk(paste0(q, " [", unit, "]"), v, v * sc_ccd, v * sc_sec, how)
ex <- rbind(
  mk("stars [stars]", n_slice, n_ccd, n_sector, "slice measured; full CCD = predicted stars of the chosen detector (plans/ccd_slice_selection.csv); sector = target list"),
  lin("fetch wall at 8 workers [s]", r("fetch_phase_wall"), "s"),
  lin("pipeline store objects [bytes]", r("store_object_bytes"), "bytes"),
  lin("pipeline parquet in data dir [bytes]", r("data_dir_parquet_bytes"), "bytes"),
  lin("staging dir = hosted files [bytes]", hosted_bytes, "bytes"),
  lin("disk growth: store + parquet + staging [bytes]", disk_slice, "bytes"),
  mk("disk growth [GiB]", disk_slice / GiB, disk_slice * sc_ccd / GiB, disk_slice * sc_sec / GiB, sprintf("same, in GiB; headroom = free at start minus the %g GiB floor", cfg$disk_min_free_gib)),
  mk("disk headroom at start [GiB]", r("free_start") / GiB - cfg$disk_min_free_gib, NA, NA, "free at the run's start minus disk_min_free_gib"),
  lin("peak worker memory [bytes]", peak_rss, "bytes", paste0("linear in stars (the peak target is `", peak_family, "`, which holds the stacked tables); machine RAM is 32 GiB")),
  lin("hosted bytes per file: cadences.parquet [bytes]", man$bytes[man$file == "cadences.parquet"], "bytes"),
  lin("hosted bytes per file: cadences_by_star.bin [bytes]", man$bytes[man$file == "cadences_by_star.bin"], "bytes"),
  lin("upload time [s]", upload_s, "s", "measured 507.6 MB in <= 60 s (about 8.5 MB/s), linear"),
  mk("cadences.parquet row groups [n]", cad_rg, cad_rg * sc_ccd, cad_rg * sc_sec, "linear in rows"),
  mk("cadences.parquet footer [bytes]", cad_footer, cad_footer * sc_ccd, cad_footer * sc_sec, "linear in row groups"),
  mk("stars.parquet with the index [bytes]", stars_bytes, stars_bytes * sc_ccd, stars_bytes * sc_sec, "linear in stars"),
  mk("lean 4-column index parquet [bytes]", lean_bytes, lean_bytes * sc_ccd, lean_bytes * sc_sec, "tic_id, cad_offset, cad_bytes, cad_rows as its own file; linear in stars")
)
# read times: first-star read adds the extra index bytes at 0.03 to 0.14 s per MB
# (plans/0007 read-time diagnosis; not re-measured); DuckDB one-star adds the extra footer bytes
blob_idx <- med("blob_with_index", "one_star")
extra_mb <- function(b, sc) (b * sc - b) / 1e6
add <- function(lo_hi_mb) c(lo = 0.03, hi = 0.14) * lo_hi_mb
ex_read <- rbind(
  mk("one star, per-star file, index inside, stars.parquet as index [s] (low)", blob_idx,
     blob_idx + add(extra_mb(stars_bytes, sc_ccd))["lo"], blob_idx + add(extra_mb(stars_bytes, sc_sec))["lo"],
     "measured + extra index MB x 0.03 s/MB"),
  mk("one star, per-star file, index inside, stars.parquet as index [s] (high)", blob_idx,
     blob_idx + add(extra_mb(stars_bytes, sc_ccd))["hi"], blob_idx + add(extra_mb(stars_bytes, sc_sec))["hi"],
     "measured + extra index MB x 0.14 s/MB"),
  mk("one star, per-star file, index already in memory [s]", med("blob_index_cached", "one_star"),
     med("blob_index_cached", "one_star"), med("blob_index_cached", "one_star"), "one Range request, size of one star only"),
  mk("one star, DuckDB query on cadences.parquet [s]", med("baseline", "one_star"),
     med("baseline", "one_star") + add(extra_mb(cad_footer, sc_ccd))["lo"], med("baseline", "one_star") + add(extra_mb(cad_footer, sc_sec))["hi"],
     "measured + extra footer MB x 0.03 (full CCD) / 0.14 (sector, upper)"),
  mk("CCD summary from stars.parquet [s]", med("baseline", "ccd_summary"), med("baseline", "ccd_summary"), NA,
     "reads the projected columns only (37 KB); unchanged to first order"),
  mk("pruning filter, 5 stars [s]", med("pruned", "prune_vs_scan"), med("pruned", "prune_vs_scan"), NA,
     "6 requests; grows only with the footer"),
  mk("full scan of cadences.parquet, count + mean flux [s]", med("baseline", "prune_vs_scan"),
     med("baseline", "prune_vs_scan") * sc_ccd, med("baseline", "prune_vs_scan") * sc_sec, "linear in bytes read (the flux column, 76.7 MB at 5k)")
)
lean_rows <- rbind(
  mk("one star, per-star file, lean index inside [s] (low)", blob_idx - 0.0,
     blob_idx - add((stars_bytes - lean_bytes) / 1e6)["lo"] + add((lean_bytes * sc_ccd - lean_bytes) / 1e6)["lo"],
     blob_idx - add((stars_bytes - lean_bytes) / 1e6)["lo"] + add((lean_bytes * sc_sec - lean_bytes) / 1e6)["lo"],
     "measured, with the index bytes swapped for the lean file's, x 0.03 s/MB"),
  mk("one star, per-star file, lean index inside [s] (high)", blob_idx,
     blob_idx - add((stars_bytes - lean_bytes) / 1e6)["hi"] + add((lean_bytes * sc_ccd - lean_bytes) / 1e6)["hi"],
     blob_idx - add((stars_bytes - lean_bytes) / 1e6)["hi"] + add((lean_bytes * sc_sec - lean_bytes) / 1e6)["hi"],
     "same, x 0.14 s/MB")
)
ex <- rbind(ex, ex_read, lean_rows)
utils::write.csv(ex, out, row.names = FALSE)
print(transform(ex, slice = signif(slice, 4), full_ccd = signif(full_ccd, 4), sector = signif(sector, 4))[, 1:4], row.names = FALSE)
print(ft, row.names = FALSE)
cat(sprintf("peak worker memory by target: %s %.2f GB (top 3: %s)\n", peak_family, peak_rss / 1e9,
            paste(sprintf("%s=%.2f", tg$family[1:3], tg$rss[1:3] / 1e9), collapse = ", ")))
