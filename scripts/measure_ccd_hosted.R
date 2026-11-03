# Time reads of the hosted one-detector slice (plans/0019-ccd-slice.md, step 5).
# Reads the network; writes nothing to Hugging Face.
# Usage (any working directory):
#   Rscript --vanilla scripts/measure_ccd_hosted.R <folder-in-repo> <run label>
# e.g.  ccd/s0098-cam1-ccd3-5k  ccd-5k-1
# Variants (each read on a NEW DuckDB connection / curl handle, so cold-ish as in
# scripts/measure_read_speed.R; CONFIG$read_speed_reps reads each, in an order
# shuffled with a fixed seed per round); evidence in plans/ccd_slice_reads/:
#   one_star:       baseline  = DuckDB SELECT * ... WHERE tic_id = x on cadences.parquet
#                   blob_with_index   = R reader of the per-star file, index read inside
#                   blob_index_cached = same, index already in memory
#   ccd_summary:    baseline  = one aggregate over stars.parquet (the CCD summary)
#   prune_vs_scan:  baseline  = full scan: count(*), avg(flux) over all of cadences.parquet
#                   pruned    = the same aggregate WHERE tic_id BETWEEN a AND b, a range of
#                               stars that lies in one or two row groups
# Every result is checked before timing against the stars table's own row counts
# (cad_rows): a read that returns other numbers is INDETERMINATE (exit 3, nothing logged).
# The star is the median-position star among those with usable rows. Appends to the
# hf_read_*.csv files there (new run label, never overwritten) and the run log. Exit: 0 done, 2 usage,
# 3 INDETERMINATE.
args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 2L || !grepl("^[A-Za-z0-9._/-]+$", args[1])) {
  message("usage: measure_ccd_hosted.R <folder-in-repo> <run label>")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
cfg <- CONFIG_CCD
run <- args[2]
reps <- cfg$read_speed_reps
base <- paste0("hf://datasets/", cfg$hf_repo, "/", args[1])
src <- function(f) sql_quote(paste0(base, "/", f))
# The slice's evidence has its own folder: plans/hf_read_*.csv of the prototype
# have no `run` column on this branch (ISSUES #23 is fixed elsewhere).
evidence_dir <- "plans/ccd_slice_reads"
assert_read_speed_run_free(run, evidence_dir, cfg$run_log_csv)

stop_indet <- function(msg) {
  message("INDETERMINATE: ", msg)
  quit(status = 3)
}
index <- hf_capture(function() read_hf_star_index(base))
if (!is.null(index$error)) stop_indet(paste("cannot read the stars index:", short_msg(index$error)))
index <- index$value
usable <- index[!is.na(index$cad_rows) & index$cad_rows > 0, , drop = FALSE]
usable <- usable[order(usable$tic_id), ]
star <- usable$tic_id[ceiling(nrow(usable) / 2)]
# a range of stars with consecutive ids inside the usable ones, about 5 stars
pos <- ceiling(nrow(usable) / 2)
rng <- usable[pos:(pos + 4L), ]
lo <- min(rng$tic_id)
hi <- max(rng$tic_id)
want_star_rows <- usable$cad_rows[usable$tic_id == star]
want_range_rows <- sum(index$cad_rows[!is.na(index$cad_rows) & index$tic_id >= lo & index$tic_id <= hi])
want_all_rows <- sum(index$cad_rows, na.rm = TRUE)
cat(sprintf("PROGRESS: base %s; %d stars, %d with rows; star %.0f (%d rows); range %.0f..%.0f (%.0f rows); all %.0f rows\n",
            base, nrow(index), nrow(usable), star, want_star_rows, lo, hi, want_range_rows, want_all_rows))

new_con <- function() {
  con <- DBI::dbConnect(duckdb::duckdb())
  DBI::dbExecute(con, "LOAD httpfs")
  con
}
query_read <- function(sql) {
  con <- new_con()
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  t0 <- proc.time()[["elapsed"]]
  d <- DBI::dbGetQuery(con, sql)
  list(seconds = proc.time()[["elapsed"]] - t0, data = d)
}
sql_one <- sprintf("SELECT * FROM read_parquet(%s) WHERE tic_id = %.0f", src("cadences.parquet"), star)
sql_sum <- sprintf("SELECT camera, ccd, count(*) AS n_stars, avg(tessmag) AS mean_tessmag, sum(cad_rows) AS cad_rows FROM read_parquet(%s) GROUP BY camera, ccd ORDER BY camera, ccd", src("stars.parquet"))
sql_scan <- sprintf("SELECT count(*) AS n, avg(flux) AS m FROM read_parquet(%s)", src("cadences.parquet"))
sql_prune <- sprintf("SELECT count(*) AS n, avg(flux) AS m FROM read_parquet(%s) WHERE tic_id BETWEEN %.0f AND %.0f",
                     src("cadences.parquet"), lo, hi)

cells <- data.frame(
  variant = c("baseline", "blob_with_index", "blob_index_cached", "baseline", "baseline", "pruned"),
  file = c("one_star", "one_star", "one_star", "ccd_summary", "prune_vs_scan", "prune_vs_scan"),
  stringsAsFactors = FALSE
)
read_cell <- function(i) {
  key <- paste(cells$file[i], cells$variant[i])
  switch(key,
    "one_star baseline" = query_read(sql_one),
    "one_star blob_with_index" = {
      t0 <- proc.time()[["elapsed"]]
      d <- read_hf_star(base, star)
      list(seconds = proc.time()[["elapsed"]] - t0, data = d)
    },
    "one_star blob_index_cached" = {
      t0 <- proc.time()[["elapsed"]]
      d <- read_hf_star(base, star, index)
      list(seconds = proc.time()[["elapsed"]] - t0, data = d)
    },
    "ccd_summary baseline" = query_read(sql_sum),
    "prune_vs_scan baseline" = query_read(sql_scan),
    "prune_vs_scan pruned" = query_read(sql_prune)
  )
}
rows_of <- function(i, d) {
  key <- paste(cells$file[i], cells$variant[i])
  switch(key,
    "ccd_summary baseline" = sum(d$cad_rows, na.rm = TRUE), # a detector whose stars all lack rows sums to NULL
    "prune_vs_scan baseline" = d$n,
    "prune_vs_scan pruned" = d$n,
    nrow(d)
  )
}
want_rows <- function(i) {
  key <- paste(cells$file[i], cells$variant[i])
  switch(key,
    "ccd_summary baseline" = want_all_rows,
    "prune_vs_scan baseline" = want_all_rows,
    "prune_vs_scan pruned" = want_range_rows,
    want_star_rows
  )
}
for (i in seq_len(nrow(cells))) {
  r <- hf_capture(function() read_cell(i))
  if (!is.null(r$error)) stop_indet(paste(cells$file[i], cells$variant[i], "failed:", short_msg(r$error)))
  got <- rows_of(i, r$value$data)
  if (!isTRUE(all.equal(as.numeric(got), as.numeric(want_rows(i))))) {
    stop_indet(sprintf("%s/%s returned %s rows; the stars table says %s", cells$file[i], cells$variant[i], got, want_rows(i)))
  }
}
cat("PROGRESS: every cell returns the row count the stars table gives\n")

set.seed(5098L)
runs <- list()
for (rep in seq_len(reps)) {
  for (i in sample.int(nrow(cells))) {
    r <- hf_capture(function() read_cell(i))
    if (!is.null(r$error)) stop_indet(paste(cells$file[i], cells$variant[i], "rep", rep, "failed:", short_msg(r$error)))
    runs[[length(runs) + 1L]] <- data.frame(variant = cells$variant[i], file = cells$file[i], rep = rep,
                                            seconds = r$value$seconds, rows = rows_of(i, r$value$data))
  }
  cat(sprintf("PROGRESS: round %d/%d done\n", rep, reps))
}
runs <- do.call(rbind, runs)

# requests of one untimed, logged read per query cell (as measure_read_speed.R)
http_log <- function(con) {
  DBI::dbGetQuery(con, paste(
    "SELECT request.type AS type, epoch_us(request.start_time) / 1e6 AS start_s,",
    "request.duration_ms AS duration_ms, request.headers['Range'] AS range,",
    "response.headers['content-length'] AS content_length,",
    "response.headers['content-range'] AS content_range,",
    "response.status AS status FROM duckdb_logs_parsed('HTTP')"))
}
sqls <- list("one_star baseline" = sql_one, "ccd_summary baseline" = sql_sum,
             "prune_vs_scan baseline" = sql_scan, "prune_vs_scan pruned" = sql_prune)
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

summ <- read_speed_verdict(read_speed_summary(runs), "baseline", cfg$read_one_star_target_s)
options(width = 200)
cat("\n== hosted slice reads, seconds (median, min, max over", reps, "reads) ==\n")
print(transform(summ, median_s = round(median_s, 3), min_s = round(min_s, 3), max_s = round(max_s, 3),
                speedup = round(speedup, 2)), row.names = FALSE)

append_read_speed(runs, summ, profile, run, evidence_dir)
sha <- system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE)
if (!is.null(attr(sha, "status"))) sha <- NA_character_
now <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
rows <- dplyr::bind_rows(lapply(seq_len(nrow(summ)), function(i) {
  run_log_row(HF_READ_LOG_STAGE, run, sprintf("ccd_read:%s:%s", summ$variant[i], summ$file[i]),
              1L, NA_integer_, summ$median_s[i], timestamp_utc = now, git_sha = sha)
}))
append_run_log(rows, cfg$run_log_csv, cfg$data_dir)
cat("run log: appended", nrow(rows), "rows for", HF_READ_LOG_STAGE, "/", run, "\n")
quit(status = 0)
