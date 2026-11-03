# One-star read from Hugging Face (ISSUES #14). Pure helpers and the R reader of
# the per-star file; scripts/measure_read_speed.R does the timing. No function
# here times anything or reads CONFIG.
#
# The reader: DuckDB reads one star from the hosted cadences.parquet with 7
# sequential requests (plans/0007, "Read-time diagnosis"), about 0.5 s each. The
# per-star file (R/star_blob.R) makes it one Range request, so an R session can
# do the same as the dashboard: take the star's byte range from the stars table,
# fetch it, decode it. `base` is a local directory (offline tests), an https URL
# or hf://datasets/<repo>.

# Whole object at `url` (one GET), or the bytes of a local file. An HTTP error
# status is raised as an error (it is not a statement about the file).
hf_object_bytes <- function(url) {
  if (!grepl("^https?://", url)) {
    if (!file.exists(url)) cli::cli_abort(c("x" = "No such file: {basename(url)}"))
    return(readBin(url, "raw", n = file.size(url)))
  }
  r <- hf_http(url)
  if (r$status >= 400) cli::cli_abort(c("x" = "HTTP {r$status} on GET"))
  r$body
}

# The stars table's index columns (tic_id, cad_offset, cad_bytes, cad_rows) from
# `base`, read with ONE GET of stars.parquet (65 KB) instead of the several
# requests DuckDB makes. Read it once per session and pass it to read_hf_star().
read_hf_star_index <- function(base) {
  bytes <- hf_object_bytes(hf_object_url(base, "stars.parquet"))
  p <- tempfile(fileext = ".parquet")
  on.exit(unlink(p), add = TRUE)
  writeBin(bytes, p)
  stars <- as.data.frame(nanoparquet::read_parquet(p))
  absent <- setdiff(STAR_INDEX_COLUMNS, names(stars))
  if (length(absent) > 0) {
    cli::cli_abort(c(
      "x" = "The hosted stars table lacks column{?s} {.field {absent}}.",
      "i" = "It was staged before the per-star file existed; re-stage and upload."
    ))
  }
  idx <- stars[, STAR_INDEX_COLUMNS, drop = FALSE]
  idx[] <- lapply(idx, as.numeric)
  idx
}

# One star's cadences (time, flux, flux_err; plus tic_id) with one Range request.
# `bin_minutes` averages them into bins of that width, the way the hosted
# cadences_10min.parquet was made (bin_cadences(), columns tic_id, time, flux,
# flux_err, n_points), so the 10-minute read needs no second file.
read_hf_star <- function(base, tic_id, index = read_hf_star_index(base), bin_minutes = NULL) {
  if (length(tic_id) != 1L || !is.finite(tic_id)) {
    cli::cli_abort(c("x" = "{.arg tic_id} must be one finite number.",
                     "i" = "Got {.val {tic_id}}."))
  }
  ix <- index[index$tic_id == tic_id, , drop = FALSE]
  if (nrow(ix) != 1L) {
    cli::cli_abort(c("x" = "Star {.val {tic_id}} is in the index {nrow(ix)} times, not once."))
  }
  if (is.na(ix$cad_offset) || is.na(ix$cad_bytes)) {
    cli::cli_abort(c("x" = "Star {.val {tic_id}} has no per-star file (its offset or length is NA)."))
  }
  r <- hf_object_range(hf_object_url(base, STAR_BLOB_NAME), ix$cad_offset, ix$cad_bytes)
  if (r$status != 206L) {
    cli::cli_abort(c("x" = "The range request answered {r$status}, expected 206.",
                     "i" = "The server may ignore Range, so the whole file would be sent."))
  }
  if (length(r$bytes) != ix$cad_bytes) {
    cli::cli_abort(c("x" = "The range returned {length(r$bytes)} bytes, the index says {ix$cad_bytes}."))
  }
  d <- decode_star_bytes(r$bytes)
  if (nrow(d) != ix$cad_rows) {
    cli::cli_abort(c("x" = "The range holds {nrow(d)} rows, the index says {ix$cad_rows}."))
  }
  d <- cbind(data.frame(tic_id = tic_id), d)
  if (is.null(bin_minutes)) return(d)
  as.data.frame(bin_cadences(d, bin_minutes))
}

# Run `SET name = value` on `con` and read it back; a value that did not take
# is an error, so a lever that silently did nothing cannot be measured.
hf_set_option <- function(con, name, value) {
  DBI::dbExecute(con, sprintf("SET %s = %s", name, value))
  got <- DBI::dbGetQuery(con, sprintf("SELECT current_setting('%s') AS v", name))$v
  if (!identical(tolower(as.character(got)), tolower(gsub("'", "", value)))) {
    cli::cli_abort(c("x" = "Setting {.field {name}} is {.val {got}}, not {.val {value}}."))
  }
  invisible(TRUE)
}

# ---- summarising repeated reads ----------------------------------------------
# `runs`: one row per timed read, columns variant, file, rep, seconds.

READ_SPEED_MIN_REPS <- 5L

# Median, minimum, maximum and count of `seconds` per (variant, file), in order
# of first appearance. A missing or non-finite time is an error: a read that did
# not complete has no time to summarise.
read_speed_summary <- function(runs) {
  need <- c("variant", "file", "rep", "seconds")
  if (!all(need %in% names(runs)) || nrow(runs) == 0) {
    cli::cli_abort(c("x" = "{.arg runs} must have rows and columns {.field {need}}."))
  }
  if (!all(is.finite(runs$seconds))) {
    cli::cli_abort(c("x" = "{.arg runs} has a missing or non-finite time.",
                     "i" = "Drop failed reads before summarising; they have no time."))
  }
  key <- paste(runs$variant, runs$file, sep = "\r")
  idx <- split(seq_len(nrow(runs)), factor(key, levels = unique(key)))
  out <- do.call(rbind, lapply(idx, function(i) {
    s <- runs$seconds[i]
    data.frame(variant = runs$variant[i[1]], file = runs$file[i[1]], n = length(i),
               median_s = stats::median(s), min_s = min(s), max_s = max(s))
  }))
  rownames(out) <- NULL
  out
}

# Add, per row of `summary`, the speed-up over the baseline variant of the same
# file (baseline median / median) and the verdict against `target_s`:
# PASS (median under the target), FAIL (not), INDETERMINATE (fewer than
# `min_reps` reads, so a median says too little). A missing baseline for a file
# is an error, not an NA.
read_speed_verdict <- function(summary, baseline, target_s, min_reps = READ_SPEED_MIN_REPS) {
  if (length(target_s) != 1L || !is.finite(target_s) || target_s <= 0) {
    cli::cli_abort(c("x" = "{.arg target_s} must be one positive number.", "i" = "Got {.val {target_s}}."))
  }
  base <- summary[summary$variant == baseline, , drop = FALSE]
  miss <- setdiff(unique(summary$file), base$file)
  if (length(miss) > 0) {
    cli::cli_abort(c("x" = "No baseline variant {.val {baseline}} for file{?s} {.val {miss}}."))
  }
  summary$speedup <- base$median_s[match(summary$file, base$file)] / summary$median_s
  summary$verdict <- ifelse(summary$n < min_reps, "INDETERMINATE",
                            ifelse(summary$median_s < target_s, "PASS", "FAIL"))
  summary
}

# ---- keeping every run's evidence (ISSUES.md #23) ------------------------------
# The three CSVs of scripts/measure_read_speed.R used to be overwritten by each
# run, so a second star's run replaced the first star's evidence. They are now
# appended to, one `run` label per run (first column), and a label already
# present is refused, as append_run_log() does for the run log.

READ_SPEED_CSV_FILES <- c(runs = "hf_read_speed_runs.csv", summary = "hf_read_speed.csv",
                          requests = "hf_read_requests.csv")

# The run label of a CSV written before the `run` column existed, derived from
# the run log: the one label of stage HF_READ_LOG_STAGE whose rows
# `read:<variant>:<file>` hold exactly the medians of `summary_csv`. NA when no
# label, or more than one, matches (then the history cannot be labelled).
read_speed_legacy_run <- function(summary_csv, run_log) {
  s <- utils::read.csv(summary_csv, stringsAsFactors = FALSE)
  want <- stats::setNames(s$median_s, paste0("read:", s$variant, ":", s$file))
  log <- run_log[run_log$stage == HF_READ_LOG_STAGE, , drop = FALSE]
  hit <- vapply(unique(log$run), function(r) {
    x <- log[log$run == r, , drop = FALSE]
    got <- stats::setNames(x$seconds_sum, x$step)
    setequal(names(got), names(want)) && isTRUE(all.equal(got[names(want)], want, tolerance = 1e-9))
  }, logical(1))
  if (sum(hit) == 1L) unique(log$run)[hit] else NA_character_
}

# Read one of the CSVs for appending: NULL when absent, else a data frame with a
# `run` column. A file without one needs `legacy_run`, its label; without it the
# rows cannot be told apart from the new run's, so this is an error.
read_speed_old_csv <- function(path, legacy_run) {
  if (!file.exists(path)) return(NULL)
  old <- utils::read.csv(path, stringsAsFactors = FALSE)
  if ("run" %in% names(old)) old$run <- as.character(old$run)
  if (!"run" %in% names(old)) {
    if (length(legacy_run) != 1L || is.na(legacy_run)) {
      cli::cli_abort(c("x" = "{.file {basename(path)}} has no {.field run} column and no label for its rows was given.",
                       "i" = "Pass {.arg legacy_run} (see read_speed_legacy_run()); rows are never dropped."))
    }
    old <- cbind(run = legacy_run, old, stringsAsFactors = FALSE)
  }
  old
}

# Append one run's three tables to the CSVs in `dir`. Every file is checked
# before any is written, so a refused label leaves all three unchanged.
# `legacy_run` labels the rows of a file that predates the `run` column.
append_read_speed <- function(runs, summary, requests, run, dir, legacy_run = NA_character_) {
  if (length(run) != 1L || is.na(run) || !nzchar(run)) {
    cli::cli_abort(c("x" = "{.arg run} must be one non-empty label."))
  }
  new <- list(runs = runs, summary = summary, requests = requests)
  paths <- file.path(dir, READ_SPEED_CSV_FILES)
  names(paths) <- names(new)
  old <- lapply(paths, read_speed_old_csv, legacy_run = legacy_run)
  for (k in names(new)) {
    if (!is.null(old[[k]]) && run %in% old[[k]]$run) {
      cli::cli_abort(c("x" = "{.file {basename(paths[[k]])}} already holds rows for run {.val {run}}.",
                       "i" = "Rows are appended, never overwritten; use a new run label."))
    }
    if (!is.null(old[[k]]) && !setequal(setdiff(names(old[[k]]), "run"), names(new[[k]]))) {
      cli::cli_abort(c("x" = "{.file {basename(paths[[k]])}} has other columns than the new rows."))
    }
  }
  out <- lapply(names(new), function(k) {
    x <- cbind(run = run, as.data.frame(new[[k]]), stringsAsFactors = FALSE)
    if (is.null(old[[k]])) x else rbind(old[[k]][, names(x), drop = FALSE], x)
  })
  names(out) <- names(new)
  dir.create(dir, showWarnings = FALSE, recursive = TRUE)
  for (k in names(new)) utils::write.csv(out[[k]], paths[[k]], row.names = FALSE)
  invisible(out)
}

# Stop BEFORE measuring when `run` is already taken in a CSV or in the run log
# (a measurement is minutes of network time; a refusal at the end wastes it).
assert_read_speed_run_free <- function(run, dir, run_log_csv, legacy_run = NA_character_) {
  for (p in file.path(dir, READ_SPEED_CSV_FILES)) {
    old <- read_speed_old_csv(p, legacy_run)
    if (!is.null(old) && run %in% old$run) {
      cli::cli_abort(c("x" = "{.file {basename(p)}} already holds rows for run {.val {run}}.",
                       "i" = "Use a new run label."))
    }
  }
  if (file.exists(run_log_csv)) {
    log <- utils::read.csv(run_log_csv, stringsAsFactors = FALSE, colClasses = c(run = "character"))
    if (any(log$stage == HF_READ_LOG_STAGE & log$run == run)) {
      cli::cli_abort(c("x" = "The run log already holds rows for {HF_READ_LOG_STAGE} / {run}.",
                       "i" = "Use a new run label."))
    }
  }
  invisible(TRUE)
}
