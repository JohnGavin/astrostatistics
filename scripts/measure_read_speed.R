# Time the read of one star from the hosted dataset, one lever at a time
# (ISSUES #14, plans/0017-read-speed.md). Reads the network; writes nothing to
# Hugging Face.
#
# Usage (any working directory):
#   Rscript --vanilla scripts/measure_read_speed.R [tic_id] [run label]
# Defaults: tic_id 201374538, label read-speed-<UTC>. The number of timed reads
# per variant is CONFIG$read_speed_reps (at least 5); the target is
# CONFIG$read_one_star_target_s.
#
# Design. Every variant is one change from the baseline (the SELECT * query that
# scripts/verify_hf.R times). A round runs every variant once, in an order
# shuffled with a fixed seed, so the baseline is re-measured in every round and
# a slow minute hits all variants alike. "Cold" here means a new DuckDB
# connection and a new curl handle per read: no DuckDB cache, no open connection.
# It does NOT reach the operating system's DNS cache or the CDN's own cache, so
# it is cold-ish. LOAD httpfs happens before the timer starts (a one-off per
# process, not per read).
#
# Exit codes: 0 done, 2 usage (also: project root not found), 3 INDETERMINATE
# (a read failed or returned different rows from the baseline; nothing is
# logged). ASTRO_MEASURE_NOLOG=1 skips the CSV and run-log writes.
args <- commandArgs(trailingOnly = TRUE)
if (length(args) > 2 || (length(args) >= 1 && !grepl("^[0-9]+$", args[1]))) {
  message("usage: measure_read_speed.R [tic_id] [run label]")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
if (!file.exists(file.path(root, "config.R"))) {
  cli::cli_alert_danger("measure_read_speed.R: no config.R in the project root {.path {root}}")
  quit(status = 2)
}
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

tic <- if (length(args) >= 1) as.numeric(args[1]) else 201374538
run <- if (length(args) >= 2) args[2] else format(Sys.time(), "read-speed-%Y%m%dT%H%M%S", tz = "UTC")
reps <- CONFIG$read_speed_reps
if (reps < READ_SPEED_MIN_REPS) {
  cli::cli_abort(c("x" = "CONFIG$read_speed_reps is {reps}; a median needs at least {READ_SPEED_MIN_REPS}."))
}

# The three plans/hf_read_*.csv files are appended to, one `run` label per run
# (ISSUES.md #23). Files written before the `run` column existed get the label
# of the run log's matching run; no match is an error, never a guess. A label
# already used is refused here, before any network time is spent.
legacy_run <- NA_character_
if (!identical(Sys.getenv("ASTRO_MEASURE_NOLOG"), "1")) {
  old_summary <- file.path("plans", READ_SPEED_CSV_FILES[["summary"]])
  if (file.exists(old_summary) && !"run" %in% names(utils::read.csv(old_summary, nrows = 1))) {
    legacy_run <- read_speed_legacy_run(old_summary, utils::read.csv(CONFIG$run_log_csv, stringsAsFactors = FALSE,
                                                                    colClasses = c(run = "character")))
    if (is.na(legacy_run)) {
      cli::cli_abort(c("x" = "{.file {old_summary}} has no {.field run} column and the run log has no single matching run."))
    }
    cat("PROGRESS: the existing CSVs are the rows of run", legacy_run, "\n")
  }
  assert_read_speed_run_free(run, "plans", CONFIG$run_log_csv, legacy_run)
}
repo <- CONFIG$hf_repo
hf_base <- paste0("hf://datasets/", repo)
files <- c(full = "cadences.parquet", min10 = "cadences_10min.parquet")

# The commit the dataset is at now, for the pinned-revision URL.
revision <- local({
  r <- hf_http(paste0("https://huggingface.co/api/datasets/", repo))
  if (r$status != 200) cli::cli_abort(c("x" = "The dataset API answered {r$status}."))
  jsonlite::fromJSON(rawToChar(r$body))$sha
})
pinned_base <- paste0("https://huggingface.co/datasets/", repo, "/resolve/", revision)
cat("PROGRESS: dataset revision", revision, "\n")

q_all <- function(url, tic) sprintf("SELECT * FROM read_parquet(%s) WHERE tic_id = %.0f", sql_quote(url), tic)
q_3col <- function(url, tic) sprintf("SELECT time, flux, flux_err FROM read_parquet(%s) WHERE tic_id = %.0f",
                                     sql_quote(url), tic)

# A query variant: which URL base, which SQL, which option to set first.
query_variant <- function(name, base, sql = q_all, option = NULL) {
  list(name = name, files = names(files), blob = FALSE, base = base, sql = sql, option = option)
}
variants <- list(
  query_variant("baseline", hf_base),
  query_variant("projection", hf_base, q_3col),
  query_variant("pinned_https", pinned_base),
  query_variant("metadata_cache", hf_base, option = c("enable_http_metadata_cache", "true")),
  query_variant("prefetch_all", hf_base, option = c("prefetch_all_parquet_files", "true")),
  query_variant("client_curl", hf_base, option = c("httpfs_client_implementation", "'curl'")),
  query_variant("client_httplib", hf_base, option = c("httpfs_client_implementation", "'httplib'")),
  # two levers stacked (curl client + 3 columns): the best a plain DuckDB query can do here
  query_variant("curl_projection", hf_base, q_3col, c("httpfs_client_implementation", "'curl'")),
  # R reads the per-star file: the index table is fetched inside the timer
  list(name = "blob_with_index", files = "full", blob = TRUE, index = FALSE, bin = NULL),
  # the index already in memory (second and later stars of a session)
  list(name = "blob_index_cached", files = "full", blob = TRUE, index = TRUE, bin = NULL),
  # the 10-minute rows made from the star's full-cadence rows
  list(name = "blob_binned_10min", files = "min10", blob = TRUE, index = TRUE,
       bin = CONFIG$bin_minutes)
)
cells <- do.call(rbind, lapply(variants, function(v) {
  data.frame(variant = v$name, file = v$files, stringsAsFactors = FALSE)
}))

new_connection <- function(option) {
  con <- DBI::dbConnect(duckdb::duckdb())
  DBI::dbExecute(con, "LOAD httpfs")
  if (!is.null(option)) hf_set_option(con, option[1], option[2])
  con
}

# One timed read of one cell: list(seconds, data). `index` is the in-memory index
# for the variants that start with it.
time_cell <- function(v, file, index) {
  if (v$blob) {
    t0 <- proc.time()[["elapsed"]]
    d <- if (v$index) read_hf_star(hf_base, tic, index, v$bin) else read_hf_star(hf_base, tic)
    return(list(seconds = proc.time()[["elapsed"]] - t0, data = d))
  }
  con <- new_connection(v$option)
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  sql <- v$sql(paste0(v$base, "/", files[[file]]), tic)
  t0 <- proc.time()[["elapsed"]]
  d <- DBI::dbGetQuery(con, sql)
  list(seconds = proc.time()[["elapsed"]] - t0, data = d)
}

# Rows a variant returns must equal the baseline's for the same file: same star,
# same values (columns compared by name, sorted by time). A lever that returns
# different data is not a lever.
same_rows <- function(got, want, file) {
  cols <- intersect(names(got), if (file == "full") STAR_BLOB_COLUMNS else c(STAR_BLOB_COLUMNS, "n_points"))
  if (!all(STAR_BLOB_COLUMNS %in% cols)) return(FALSE)
  g <- got[order(got$time), cols, drop = FALSE]
  w <- want[order(want$time), cols, drop = FALSE]
  rownames(g) <- NULL
  rownames(w) <- NULL
  isTRUE(all.equal(as.list(g), as.list(w), tolerance = 1e-12))
}

# the in-memory index, read once (its own cost is the blob_with_index variant)
index <- hf_capture(function() read_hf_star_index(hf_base))
if (!is.null(index$error)) {
  message("INDETERMINATE: cannot read the stars index: ", short_msg(index$error))
  quit(status = 3)
}
index <- index$value

# --- correctness check, once, before timing: every variant against the baseline
reference <- list()
for (f in names(files)) {
  r <- hf_capture(function() time_cell(variants[[1]], f, index))
  if (!is.null(r$error)) {
    message("INDETERMINATE: baseline read failed: ", short_msg(r$error))
    quit(status = 3)
  }
  reference[[f]] <- r$value$data
}
for (i in seq_len(nrow(cells))) {
  v <- variants[[match(cells$variant[i], vapply(variants, `[[`, character(1), "name"))]]
  r <- hf_capture(function() time_cell(v, cells$file[i], index))
  if (!is.null(r$error)) {
    message("INDETERMINATE: ", cells$variant[i], "/", cells$file[i], " failed: ", short_msg(r$error))
    quit(status = 3)
  }
  if (!same_rows(r$value$data, reference[[cells$file[i]]], cells$file[i])) {
    message("INDETERMINATE: ", cells$variant[i], "/", cells$file[i], " returned different rows from the baseline")
    quit(status = 3)
  }
}
cat("PROGRESS: all", nrow(cells), "cells return the baseline rows\n")

# --- timed rounds
set.seed(1098L)
runs <- list()
for (rep in seq_len(reps)) {
  for (i in sample.int(nrow(cells))) {
    v <- variants[[match(cells$variant[i], vapply(variants, `[[`, character(1), "name"))]]
    r <- hf_capture(function() time_cell(v, cells$file[i], index))
    if (!is.null(r$error)) {
      message("INDETERMINATE: ", cells$variant[i], "/", cells$file[i], " rep ", rep,
              " failed: ", short_msg(r$error))
      quit(status = 3)
    }
    runs[[length(runs) + 1L]] <- data.frame(variant = cells$variant[i], file = cells$file[i],
                                            rep = rep, seconds = r$value$seconds,
                                            rows = nrow(r$value$data))
  }
  cat(sprintf("PROGRESS: round %d/%d done\n", rep, reps))
}
runs <- do.call(rbind, runs)

# --- requests per query variant: one extra, UNTIMED read per cell with DuckDB's own
# HTTP log on (the timed reads above ran with logging off). The blob variants
# make 2 requests (index GET, Range GET) or 1 (index in memory) by construction.
http_log <- function(con) {
  DBI::dbGetQuery(con, paste(
    "SELECT request.type AS type, epoch_us(request.start_time) / 1e6 AS start_s,",
    "request.duration_ms AS duration_ms, request.headers['Range'] AS range,",
    "response.headers['content-length'] AS content_length,",
    "response.headers['content-range'] AS content_range,",
    "response.status AS status FROM duckdb_logs_parsed('HTTP')"))
}
profile <- do.call(rbind, lapply(seq_len(nrow(cells)), function(i) {
  v <- variants[[match(cells$variant[i], vapply(variants, `[[`, character(1), "name"))]]
  if (v$blob) return(NULL)
  con <- new_connection(v$option)
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  DBI::dbExecute(con, "CALL enable_logging('HTTP')")
  t0 <- proc.time()[["elapsed"]]
  DBI::dbGetQuery(con, v$sql(paste0(v$base, "/", files[[cells$file[i]]]), tic))
  wall <- proc.time()[["elapsed"]] - t0
  s <- diag_summarise(diag_classify(http_log(con)), wall)
  cbind(data.frame(variant = cells$variant[i], file = cells$file[i]),
        s[, c("n_requests", "n_head", "n_footer", "n_data", "bytes", "request_s")])
}))
cat("\n== requests in one untimed, logged read per query variant ==\n")
print(transform(profile, bytes = round(bytes), request_s = round(request_s, 3)), row.names = FALSE)

summ <- read_speed_verdict(read_speed_summary(runs), "baseline", CONFIG$read_one_star_target_s)
options(width = 200)
cat("\n== one-star read, seconds (median, min, max over", reps, "cold-ish reads; target",
    CONFIG$read_one_star_target_s, "s) ==\n")
print(transform(summ, median_s = round(median_s, 3), min_s = round(min_s, 3),
                max_s = round(max_s, 3), speedup = round(speedup, 2)), row.names = FALSE)

if (!identical(Sys.getenv("ASTRO_MEASURE_NOLOG"), "1")) {
  append_read_speed(runs, summ, profile, run, "plans", legacy_run)
  sha <- system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE)
  if (!is.null(attr(sha, "status"))) sha <- NA_character_
  now <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  rows <- dplyr::bind_rows(lapply(seq_len(nrow(summ)), function(i) {
    run_log_row(HF_READ_LOG_STAGE, run, sprintf("read:%s:%s", summ$variant[i], summ$file[i]),
                1L, NA_integer_, summ$median_s[i], timestamp_utc = now, git_sha = sha)
  }))
  append_run_log(rows, CONFIG$run_log_csv, CONFIG$data_dir)
  cat("run log: appended", nrow(rows), "rows for", HF_READ_LOG_STAGE, "/", run, "\n")
}
quit(status = 0)
