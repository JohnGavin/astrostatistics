# Stage 1c storage measurements (plan 0007 step 7, local files only).
# Usage (project root): Rscript --vanilla scripts/archive/storage_1c.R
# Reads data/*.parquet written by tar_make(); writes measurement parquet under
# data/storage/ and the numbers to plans/storage_1c.csv (plus the proxy rows,
# which scripts/archive/storage_proxy_1c.R appends).
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
if (length(this_file) == 1L) setwd(dirname(dirname(dirname(normalizePath(this_file)))))
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
ROW_GROUP <- 98304L # 48 x 2,048-row DuckDB vectors; the one size used throughout
COMP <- "zstd"
dir.create("data/storage", showWarnings = FALSE, recursive = TRUE)
rows <- list()
add <- function(section, item, metric, value, note = "") {
  rows[[length(rows) + 1L]] <<- data.frame(section = section, item = item,
    metric = metric, value = as.numeric(value), note = note,
    stringsAsFactors = FALSE)
}
meta_of <- function(path) {
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  DBI::dbGetQuery(con, sprintf(
    "SELECT count(DISTINCT row_group_id) AS rg
     FROM parquet_metadata('%s')", path))
}
nrow_of <- function(path) {
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  DBI::dbGetQuery(con, sprintf("SELECT count(*) n FROM read_parquet('%s')", path))$n
}
describe <- function(section, item, path, note = "") {
  m <- meta_of(path)
  add(section, item, "rows", nrow_of(path), note)
  add(section, item, "bytes", file.size(path), note)
  add(section, item, "row_groups", m$rg, note)
}

# a. sizes ------------------------------------------------------------------
# Hosted-candidate tables as the pipeline wrote them (nanoparquet, snappy,
# nanoparquet's default row groups).
for (t in c("stars", "signals", "events", "calibration", "manifest", "threshold")) {
  describe("size", paste0(t, "_pipeline_snappy"), file.path("data", paste0(t, ".parquet")),
           "as written by the pipeline (nanoparquet, snappy)")
}
cad_path <- "data/cadences.parquet"
describe("size", "cadences_full_pipeline_snappy", cad_path,
         "as written by the pipeline, sorted by tic_id, time")
cad <- as.data.frame(nanoparquet::read_parquet(cad_path))
stopifnot(!is.unsorted(cad$tic_id))

w <- function(name, src, order_by, comp = COMP, note = "") {
  out <- file.path("data/storage", name)
  write_parquet_ordered(src, out, order_by, ROW_GROUP, comp)
  describe("size", sub("\\.parquet$", "", name), out, note)
  out
}
note <- sprintf("row group %d rows, sorted by tic_id, time", ROW_GROUP)
full_zstd <- w("cadences_full_zstd.parquet", cad_path, "tic_id, time", "zstd", note)
w("cadences_full_snappy.parquet", cad_path, "tic_id, time", "snappy", note)
t0 <- proc.time()[["elapsed"]]
b10 <- bin_cadences(cad, 10)
add("size", "bin_10min", "seconds_to_bin", proc.time()[["elapsed"]] - t0)
t0 <- proc.time()[["elapsed"]]
b30 <- bin_cadences(cad, 30)
add("size", "bin_30min", "seconds_to_bin", proc.time()[["elapsed"]] - t0)
p10 <- w("cadences_10min_zstd.parquet", b10, "tic_id, time", "zstd", note)
p30 <- w("cadences_30min_zstd.parquet", b30, "tic_id, time", "zstd", note)
shuf <- w("cadences_full_zstd_shuffled.parquet", cad_path, "random()", "zstd",
          "same rows, random order (falsification copy)")
rm(b10, b30)

# b. query timings (median of 5; fresh connection each run; OS cache warm) ----
ids <- sort(unique(cad$tic_id))
star <- ids[ceiling(length(ids) / 2)]
add("query", "setup", "star_tic_id", star, "median-position star in the file")
add("query", "setup", "star_rows_full", sum(cad$tic_id == star))
rm(cad)
timed_q <- function(item, sql) {
  r <- median_query_seconds(sql, 5L)
  add("query", item, "median_seconds", r$median, "median of 5, fresh connection each")
  add("query", item, "min_seconds", r$min)
  add("query", item, "max_seconds", r$max)
}
timed_q("stars_read_all", "SELECT * FROM read_parquet('data/stars.parquet')")
timed_q("cadences_full_one_star",
        sprintf("SELECT * FROM read_parquet('%s') WHERE tic_id = %.0f", full_zstd, star))
timed_q("cadences_10min_one_star",
        sprintf("SELECT * FROM read_parquet('%s') WHERE tic_id = %.0f", p10, star))
timed_q("cadences_30min_one_star",
        sprintf("SELECT * FROM read_parquet('%s') WHERE tic_id = %.0f", p30, star))
timed_q("cadences_full_one_star_shuffled",
        sprintf("SELECT * FROM read_parquet('%s') WHERE tic_id = %.0f", shuf, star))
timed_q("cadences_full_scan_aggregate",
        sprintf("SELECT count(*) n, avg(flux) m, stddev(flux) s FROM read_parquet('%s')", full_zstd))
timed_q("cadences_10min_scan_aggregate",
        sprintf("SELECT count(*) n, avg(flux) m, stddev(flux) s FROM read_parquet('%s')", p10))

# c. row-group pruning ---------------------------------------------------------
three <- ids[c(1, ceiling(length(ids) / 2), length(ids))]
set.seed(1098)
twenty <- sample(ids, 20)
for (nm in c("full_zstd", "10min_zstd", "30min_zstd")) {
  path <- file.path("data/storage", paste0("cadences_", nm, ".parquet"))
  s <- row_groups_touched(path, star)
  item <- paste0("cadences_", nm, "_sorted")
  add("pruning", item, "row_groups_total", s$row_groups_total)
  add("pruning", item, "row_groups_touched_one_star", s$row_groups_touched)
  add("pruning", item, "bytes_touched_one_star", s$bytes_touched)
  add("pruning", item, "bytes_rowgroups_total", s$bytes_rowgroups_total)
  m20 <- vapply(twenty, function(i) row_groups_touched(path, i)$row_groups_touched, numeric(1))
  add("pruning", item, "row_groups_touched_mean_20_random_stars", mean(m20))
  add("pruning", item, "row_groups_touched_max_20_random_stars", max(m20))
}
r <- row_groups_touched(shuf, star)
item <- "cadences_full_zstd_shuffled"
add("pruning", item, "row_groups_total", r$row_groups_total, "FALSIFICATION: not sorted by tic_id")
add("pruning", item, "row_groups_touched_one_star", r$row_groups_touched)
add("pruning", item, "bytes_touched_one_star", r$bytes_touched)
add("pruning", item, "bytes_rowgroups_total", r$bytes_rowgroups_total)
m20 <- vapply(twenty, function(i) row_groups_touched(shuf, i)$row_groups_touched, numeric(1))
add("pruning", item, "row_groups_touched_mean_20_random_stars", mean(m20))
add("pruning", item, "row_groups_touched_max_20_random_stars", max(m20))

# EXPLAIN ANALYZE of the one-star query on both files, kept for inspection
con <- DBI::dbConnect(duckdb::duckdb())
ex <- function(p) {
  DBI::dbExecute(con, "PRAGMA enable_profiling = 'no_output'")
  x <- DBI::dbGetQuery(con, sprintf(
    "EXPLAIN ANALYZE SELECT * FROM read_parquet('%s') WHERE tic_id = %.0f", p, star))
  x[[2]]
}
writeLines(c("== sorted", ex(full_zstd), "== shuffled", ex(shuf)),
           "data/storage/explain_analyze.txt")
DBI::dbDisconnect(con, shutdown = TRUE)

out <- do.call(rbind, rows)
utils::write.csv(out, "plans/storage_1c.csv", row.names = FALSE)
print(out, row.names = FALSE)
