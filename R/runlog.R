# Run log: one row per (stage, run, step), appended stage after stage.
# The committed CSV (config run_log_csv) is the single home; the parquet in
# data/ is derived from it. Timings come from the manifest, the search
# summary and targets metadata; sizes from file.size() on the written parquet.

# Run-log stage names of the Hugging Face steps: the one home, used by
# scripts/stage_hf.R and scripts/verify_hf.R. They must differ, because
# append_run_log() refuses an existing (stage, run) and the two steps are
# usually run with the same run label. (Rows logged earlier under "1c-hf" stay.)
HF_STAGE_LOG_STAGE <- "1c-hf-stage"
HF_VERIFY_LOG_STAGE <- "1c-hf-verify"
# scripts/measure_read_speed.R (one row per variant and file, the median read)
HF_READ_LOG_STAGE <- "1c-hf-read"

RUN_LOG_COLUMNS <- c(
  "stage", "run", "step", "n_stars", "n_workers", "seconds_sum",
  "seconds_per_star", "bytes_in", "bytes_out", "timestamp_utc", "git_sha"
)

# Seconds from tar_make output: sums every "ended pipeline [1m 2.3s, ...]"
# line (several lines when tar_make was re-run after a timeout). NA if none.
parse_tar_wall_seconds <- function(lines) {
  hit <- regmatches(lines, regexpr("ended pipeline \\[[^],]+", lines))
  if (length(hit) == 0) {
    return(NA_real_)
  }
  one <- function(txt) {
    txt <- sub("^ended pipeline \\[", "", txt)
    parts <- regmatches(txt, gregexpr("[0-9.]+ ?[hms]", txt))[[1]]
    if (length(parts) == 0) {
      return(NA_real_)
    }
    num <- as.numeric(sub(" ?[hms]$", "", parts))
    unit <- sub("^[0-9.]+ ?", "", parts)
    sum(num * c(h = 3600, m = 60, s = 1)[unit])
  }
  sum(vapply(hit, one, numeric(1), USE.NAMES = FALSE))
}

run_log_row <- function(stage, run, step, n_stars, n_workers, seconds_sum,
                        bytes_in = NA_real_, bytes_out = NA_real_,
                        timestamp_utc, git_sha) {
  tibble::tibble(
    stage = stage, run = run, step = step,
    n_stars = as.integer(n_stars), n_workers = as.integer(n_workers),
    seconds_sum = seconds_sum,
    seconds_per_star = if (isTRUE(n_stars > 0)) seconds_sum / n_stars else NA_real_,
    bytes_in = as.numeric(bytes_in), bytes_out = as.numeric(bytes_out),
    timestamp_utc = timestamp_utc, git_sha = git_sha
  )
}

# Pure: build the rows of one run from already-read objects.
#   manifest, summary: the pipeline tables; injections: calibration rows of
#   kind "injection_recovery"; meta: tar_meta(fields = c("seconds","parent","type"));
#   parquet: named character vector name -> path (files already written).
build_run_log_rows <- function(stage, run, n_workers, manifest, summary,
                               meta, parquet, wall_seconds, git_sha,
                               timestamp_utc) {
  mk <- function(step, n, secs, bin = NA_real_, bout = NA_real_) {
    run_log_row(stage, run, step, n, n_workers, secs, bin, bout,
                timestamp_utc, git_sha)
  }
  ssum <- function(x) if (all(is.na(x))) NA_real_ else sum(x, na.rm = TRUE)
  ok <- summary[summary$search_status == "ok", , drop = FALSE]
  fetched_ok <- manifest[manifest$status == "ok", , drop = FALSE]
  inj <- meta[!is.na(meta$parent) & meta$parent == "inj_results", , drop = FALSE]
  sizes <- vapply(parquet, function(p) as.numeric(file.size(p)), numeric(1))
  file_meta <- meta[meta$name %in% paste0(names(parquet), "_file"), ,
                    drop = FALSE]
  file_secs <- file_meta$seconds[match(paste0(names(parquet), "_file"),
                                       file_meta$name)]
  rows <- list(
    mk("download", nrow(manifest), ssum(manifest$download_seconds),
       bin = sum(manifest$bytes)),
    mk("reduce", nrow(fetched_ok), ssum(fetched_ok$reduce_seconds),
       bin = sum(fetched_ok$bytes)),
    mk("bin", nrow(ok), ssum(ok$bin_seconds)),
    mk("bls_real", nrow(ok), ssum(ok$bls_seconds)),
    mk("bls_flipped", nrow(ok), ssum(ok$flipped_seconds)),
    mk("injection", nrow(inj), ssum(inj$seconds)),
    mk("write_parquet", length(parquet), ssum(file_secs), bout = sum(sizes))
  )
  for (i in seq_along(parquet)) {
    rows[[length(rows) + 1L]] <- mk(paste0("parquet:", basename(parquet[[i]])),
                                    1L, file_secs[i], bout = sizes[[i]])
  }
  rows[[length(rows) + 1L]] <- mk("targets_seconds_sum", nrow(manifest),
                                  ssum(meta$seconds[meta$type %in%
                                                      c("stem", "branch")]))
  rows[[length(rows) + 1L]] <- mk("total_wall", nrow(manifest), wall_seconds)
  dplyr::bind_rows(rows)
}

# Append rows to the CSV; refuses to overwrite an existing (stage, run).
# Rewrites the derived parquet from the whole CSV.
append_run_log <- function(rows, csv, parquet_dir) {
  old <- if (file.exists(csv)) {
    utils::read.csv(csv, stringsAsFactors = FALSE,
                    colClasses = c(stage = "character", run = "character",
                                   git_sha = "character",
                                   timestamp_utc = "character"))
  } else {
    NULL
  }
  key <- paste(rows$stage, rows$run)
  if (!is.null(old) && any(paste(old$stage, old$run) %in% key)) {
    cli::cli_abort(c(
      "x" = "run_log already holds rows for this stage and run.",
      "i" = "Rows are appended, never overwritten; use a new run label."
    ))
  }
  all <- dplyr::bind_rows(old, as.data.frame(rows))
  all <- all[, RUN_LOG_COLUMNS]
  dir.create(dirname(csv), showWarnings = FALSE, recursive = TRUE)
  utils::write.csv(all, csv, row.names = FALSE, na = "")
  dir.create(parquet_dir, showWarnings = FALSE, recursive = TRUE)
  nanoparquet::write_parquet(as.data.frame(all),
                             file.path(parquet_dir, "run_log.parquet"))
  invisible(all)
}
