# Time reads of the hosted SHARDED detector (plans/0020-shard-stream.md). Reads the network;
# writes nothing to Hugging Face. Usage (any working directory):
#   Rscript --vanilla scripts/measure_ccd_full_hosted.R <folder-in-repo> <run label>
# e.g.  ccd/s0098-cam1-ccd3-full  ccd-full-1
# Each variant is read on a NEW DuckDB connection / curl handle (cold-ish, as
# scripts/measure_ccd_hosted.R), in an order shuffled with a fixed seed per round.
# CONFIG$read_speed_reps reads (7) for the light variants, `heavy_reps` (3) for the two that
# read all 254 shard footers (a glob over the detector). Variants:
#   one_star:      baseline = DuckDB SELECT on the ONE shard file the index names
#                  blob_with_index       = per-star file, lean star_index.parquet read inside the timer
#                  blob_with_stars_index = per-star file, stars.parquet read inside the timer as the index
#                  blob_index_cached     = per-star file, index already in memory
#   ccd_summary:   baseline = GROUP BY camera, ccd over stars.parquet
#   prune_vs_scan: baseline = full scan count(*), avg(flux) over the glob cadences/shard-*.parquet
#                  glob_pruned = the same WHERE tic_id BETWEEN a AND b over the glob (every footer is read)
#                  shard_pruned = the same filter on the one shard file the range lies in
# Every result is checked before timing against the stars table's own row counts: a read that
# returns other numbers is INDETERMINATE (exit 3, nothing logged). The star is the median-position
# star among those with usable rows; the range is 5 stars around it. Evidence is appended to
# plans/ccd_full_reads/ (new run label, never overwritten) and the run log. Exit 0 / 2 / 3.
args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 2L || !grepl("^[A-Za-z0-9._/-]+$", args[1])) {
  message("usage: measure_ccd_full_hosted.R <folder-in-repo> <run label>")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
cfg <- CONFIG_CCD_FULL
run <- args[2]
reps <- cfg$read_speed_reps
heavy_reps <- 3L
base <- paste0("hf://datasets/", cfg$hf_repo, "/", args[1])
src <- function(f) sql_quote(paste0(base, "/", f))
evidence_dir <- "plans/ccd_full_reads"
assert_read_speed_run_free(run, evidence_dir, cfg$run_log_csv)

stop_indet <- function(msg) {
  message("INDETERMINATE: ", msg)
  quit(status = 3)
}
lean <- hf_capture(function() read_shard_index(base))
if (!is.null(lean$error)) stop_indet(paste("cannot read the lean index:", short_msg(lean$error)))
index <- lean$value
usable <- index[!is.na(index$cad_rows) & index$cad_rows > 0, , drop = FALSE]
usable <- usable[order(usable$tic_id), ]
pos <- ceiling(nrow(usable) / 2)
star <- usable$tic_id[pos]
star_shard <- usable$shard[pos]
rng <- usable[pos:(pos + 4L), ]
lo <- min(rng$tic_id)
hi <- max(rng$tic_id)
want_star_rows <- usable$cad_rows[pos]
in_rng <- !is.na(index$cad_rows) & index$tic_id >= lo & index$tic_id <= hi
want_range_rows <- sum(index$cad_rows[in_rng])
want_all_rows <- sum(index$cad_rows, na.rm = TRUE)
rng_shards <- unique(index$shard[in_rng])
shard_file <- function(layer, id) shard_file_path(layer, id)
cat(sprintf("PROGRESS: base %s; %d stars, %d with rows, %d shards; star %.0f in shard %d (%d rows); range %.0f..%.0f (%.0f rows, shards %s); all %.0f rows\n",
            base, nrow(index), nrow(usable), length(unique(index$shard)), star, star_shard, want_star_rows,
            lo, hi, want_range_rows, paste(rng_shards, collapse = ","), want_all_rows))
if (length(rng_shards) != 1L) stop_indet("the 5-star range spans more than one shard; pick another star")

new_con <- function() {
  con <- DBI::dbConnect(duckdb::duckdb())
  DBI::dbExecute(con, "LOAD httpfs")
  # a scan over all 254 files meets the Hub's HTTP 429 (rate limit); ride it out with DuckDB's
  # own retry-with-backoff instead of failing (the first run without it failed on shard-00163)
  DBI::dbExecute(con, "SET http_retries=12")
  DBI::dbExecute(con, "SET http_retry_wait_ms=3000")
  DBI::dbExecute(con, "SET http_retry_backoff=2")
  con
}
query_read <- function(sql) {
  con <- new_con()
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  t0 <- proc.time()[["elapsed"]]
  d <- DBI::dbGetQuery(con, sql)
  list(seconds = proc.time()[["elapsed"]] - t0, data = d)
}
glob <- src("cadences/shard-*.parquet")
one_file <- src(shard_file("cadences", star_shard))
sql_one <- sprintf("SELECT * FROM read_parquet(%s) WHERE tic_id = %.0f", one_file, star)
sql_sum <- sprintf("SELECT camera, ccd, count(*) AS n_stars, avg(tessmag) AS mean_tessmag, sum(cad_rows) AS cad_rows FROM read_parquet(%s) GROUP BY camera, ccd ORDER BY camera, ccd", src("stars.parquet"))
sql_scan <- sprintf("SELECT count(*) AS n, avg(flux) AS m FROM read_parquet(%s)", glob)
sql_gprune <- sprintf("SELECT count(*) AS n, avg(flux) AS m FROM read_parquet(%s) WHERE tic_id BETWEEN %.0f AND %.0f", glob, lo, hi)
sql_sprune <- sprintf("SELECT count(*) AS n, avg(flux) AS m FROM read_parquet(%s) WHERE tic_id BETWEEN %.0f AND %.0f", one_file, lo, hi)

cells <- data.frame(
  variant = c("baseline", "blob_with_index", "blob_with_stars_index", "blob_index_cached", "baseline",
              "baseline", "glob_pruned", "shard_pruned"),
  file = c("one_star", "one_star", "one_star", "one_star", "ccd_summary",
           "prune_vs_scan", "prune_vs_scan", "prune_vs_scan"),
  heavy = c(FALSE, FALSE, FALSE, FALSE, FALSE, TRUE, TRUE, FALSE),
  stringsAsFactors = FALSE
)
read_cell <- function(i) {
  key <- paste(cells$file[i], cells$variant[i])
  switch(key,
    "one_star baseline" = query_read(sql_one),
    "one_star blob_with_index" = {
      t0 <- proc.time()[["elapsed"]]
      d <- read_shard_star(base, star)
      list(seconds = proc.time()[["elapsed"]] - t0, data = d)
    },
    "one_star blob_with_stars_index" = {
      t0 <- proc.time()[["elapsed"]]
      d <- read_shard_star(base, star, read_shard_index(base, "stars.parquet"))
      list(seconds = proc.time()[["elapsed"]] - t0, data = d)
    },
    "one_star blob_index_cached" = {
      t0 <- proc.time()[["elapsed"]]
      d <- read_shard_star(base, star, index)
      list(seconds = proc.time()[["elapsed"]] - t0, data = d)
    },
    "ccd_summary baseline" = query_read(sql_sum),
    "prune_vs_scan baseline" = query_read(sql_scan),
    "prune_vs_scan glob_pruned" = query_read(sql_gprune),
    "prune_vs_scan shard_pruned" = query_read(sql_sprune)
  )
}
rows_of <- function(i, d) {
  key <- paste(cells$file[i], cells$variant[i])
  switch(key,
    "ccd_summary baseline" = sum(d$cad_rows, na.rm = TRUE),
    "prune_vs_scan baseline" = d$n,
    "prune_vs_scan glob_pruned" = d$n,
    "prune_vs_scan shard_pruned" = d$n,
    nrow(d)
  )
}
want_rows <- function(i) {
  key <- paste(cells$file[i], cells$variant[i])
  switch(key,
    "ccd_summary baseline" = want_all_rows,
    "prune_vs_scan baseline" = want_all_rows,
    "prune_vs_scan glob_pruned" = want_range_rows,
    "prune_vs_scan shard_pruned" = want_range_rows,
    want_star_rows
  )
}
for (i in seq_len(nrow(cells))) {
  t0 <- proc.time()[["elapsed"]]
  r <- hf_capture(function() read_cell(i))
  if (!is.null(r$error)) stop_indet(paste(cells$file[i], cells$variant[i], "failed:", short_msg(r$error)))
  got <- rows_of(i, r$value$data)
  if (!isTRUE(all.equal(as.numeric(got), as.numeric(want_rows(i))))) {
    stop_indet(sprintf("%s/%s returned %s rows; the stars table says %s", cells$file[i], cells$variant[i], got, want_rows(i)))
  }
  cat(sprintf("PROGRESS: check %s/%s ok (%.1f s)\n", cells$file[i], cells$variant[i], proc.time()[["elapsed"]] - t0))
}

set.seed(5098L)
runs <- list()
for (rep in seq_len(reps)) {
  todo <- sample.int(nrow(cells))
  if (rep > heavy_reps) todo <- todo[!cells$heavy[todo]]
  for (i in todo) {
    r <- hf_capture(function() read_cell(i))
    if (!is.null(r$error)) stop_indet(paste(cells$file[i], cells$variant[i], "rep", rep, "failed:", short_msg(r$error)))
    runs[[length(runs) + 1L]] <- data.frame(variant = cells$variant[i], file = cells$file[i], rep = rep,
                                            seconds = r$value$seconds, rows = rows_of(i, r$value$data))
  }
  cat(sprintf("PROGRESS: round %d/%d done at %s\n", rep, reps, format(Sys.time(), "%H:%M:%S")))
}
runs <- do.call(rbind, runs)

http_log <- function(con) {
  DBI::dbGetQuery(con, paste(
    "SELECT request.type AS type, epoch_us(request.start_time) / 1e6 AS start_s,",
    "request.duration_ms AS duration_ms, request.headers['Range'] AS range,",
    "response.headers['content-length'] AS content_length,",
    "response.headers['content-range'] AS content_range,",
    "response.status AS status FROM duckdb_logs_parsed('HTTP')"))
}
sqls <- list("one_star baseline" = sql_one, "ccd_summary baseline" = sql_sum,
             "prune_vs_scan baseline" = sql_scan, "prune_vs_scan glob_pruned" = sql_gprune,
             "prune_vs_scan shard_pruned" = sql_sprune)
profile <- do.call(rbind, lapply(seq_len(nrow(cells)), function(i) {
  key <- paste(cells$file[i], cells$variant[i])
  if (is.null(sqls[[key]])) return(NULL)
  con <- new_con()
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  DBI::dbExecute(con, "CALL enable_logging('HTTP')")
  t0 <- proc.time()[["elapsed"]]
  DBI::dbGetQuery(con, sqls[[key]])
  wall <- proc.time()[["elapsed"]] - t0
  s <- diag_summarise(diag_classify(http_log(con)), wall)
  cbind(data.frame(variant = cells$variant[i], file = cells$file[i]),
        s[, c("n_requests", "n_head", "n_footer", "n_data", "bytes", "request_s")])
}))
cat("\n== requests in one untimed, logged read per query cell ==\n")
print(transform(profile, bytes = round(bytes), request_s = round(request_s, 3)), row.names = FALSE)

summ <- read_speed_verdict(read_speed_summary(runs), "baseline", cfg$read_one_star_target_s, min_reps = 3L)
options(width = 200)
cat("\n== hosted sharded detector reads, seconds (median, min, max) ==\n")
print(transform(summ, median_s = round(median_s, 3), min_s = round(min_s, 3), max_s = round(max_s, 3),
                speedup = round(speedup, 2)), row.names = FALSE)

append_read_speed(runs, summ, profile, run, evidence_dir)
sha <- system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE)
if (!is.null(attr(sha, "status"))) sha <- NA_character_
now <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
rows <- dplyr::bind_rows(lapply(seq_len(nrow(summ)), function(i) {
  run_log_row(HF_READ_LOG_STAGE, run, sprintf("ccd_full_read:%s:%s", summ$variant[i], summ$file[i]),
              1L, NA_integer_, summ$median_s[i], timestamp_utc = now, git_sha = sha)
}))
append_run_log(rows, cfg$run_log_csv, cfg$data_dir)
cat("run log: appended", nrow(rows), "rows for", HF_READ_LOG_STAGE, "/", run, "\n")
quit(status = 0)
