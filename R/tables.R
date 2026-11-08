# Level tables, referential checks, parquet output.

stack_fetched <- function(fetched) {
  list(
    manifest = dplyr::bind_rows(lapply(fetched, `[[`, "manifest")),
    cadences = dplyr::bind_rows(lapply(fetched, `[[`, "cadences")),
    quality_bits = dplyr::bind_rows(lapply(fetched, `[[`, "quality_bits")),
    quality_cadences = dplyr::bind_rows(lapply(fetched, `[[`, "quality_cadences"))
  )
}

# One row per sampled star.
build_stars <- function(manifest, target_list, summary, signals) {
  best <- if (nrow(signals) > 0) {
    stats::aggregate(snr ~ tic_id, data = signals, FUN = max)
  } else {
    data.frame(tic_id = numeric(), snr = numeric())
  }
  names(best)[2] <- "best_snr"
  n_sig <- as.data.frame(table(tic_id = signals$tic_id), responseName = "n_signals",
                         stringsAsFactors = FALSE)
  n_sig$tic_id <- as.numeric(n_sig$tic_id)
  stars <- manifest[, c("tic_id", "status", "tessmag", "radius", "teff",
                        "camera", "ccd")]
  stars <- merge(stars, target_list[, c("tic_id", "ra", "dec")], by = "tic_id",
                 all.x = TRUE, sort = FALSE)
  stars <- merge(stars, summary[, c("tic_id", "search_status", "n_binned",
                                    "noise_ppm", "flipped_best_snr")],
                 by = "tic_id", all.x = TRUE, sort = FALSE)
  stars <- merge(stars, best, by = "tic_id", all.x = TRUE, sort = FALSE)
  stars <- merge(stars, n_sig, by = "tic_id", all.x = TRUE, sort = FALSE)
  stars$n_signals[is.na(stars$n_signals)] <- 0L
  stars <- stars[order(stars$tic_id), , drop = FALSE]
  tibble::as_tibble(stars)
}

# One row per camera (NA camera = the file never downloaded, so unknown):
# stars sampled, searched, with zero kept rows, failed, and the share of file
# rows lost to QUALITY != 0 and to non-finite values on QUALITY == 0 rows.
# `quality_bits` supplies the row counts (kinds rows_total, flagged_any,
# nonfinite_dropped, rows_kept).
camera_summary <- function(stars, quality_bits) {
  rows_of <- function(kind) {
    k <- quality_bits[quality_bits$kind == kind, , drop = FALSE]
    tapply(k$n_rows_with, factor(k$tic_id, levels = stars$tic_id), sum)
  }
  n <- function(x) as.numeric(ifelse(is.na(x), 0, x))
  d <- data.frame(
    camera = stars$camera, status = stars$status,
    search_status = stars$search_status,
    total = n(rows_of("rows_total")), flagged = n(rows_of("flagged_any")),
    nonfinite = n(rows_of("nonfinite_dropped")), kept = n(rows_of("rows_kept")),
    stringsAsFactors = FALSE
  )
  d$camera_label <- ifelse(is.na(d$camera), "unknown", as.character(d$camera))
  out <- do.call(rbind, lapply(split(d, d$camera_label), function(g) {
    data.frame(
      camera = g$camera_label[1], n_sampled = nrow(g),
      n_searched = sum(g$search_status %in% "ok"),
      n_zero_row = sum(g$search_status %in% "no_good_rows"),
      n_download_failed = sum(g$status == "download_failed"),
      n_other_unsearched = sum(!(g$search_status %in% c("ok", "no_good_rows")) &
                                 g$status != "download_failed"),
      rows_total = sum(g$total), rows_kept = sum(g$kept),
      frac_flagged = sum(g$flagged) / sum(g$total),
      frac_nonfinite_dropped = sum(g$nonfinite) / sum(g$total),
      frac_kept = sum(g$kept) / sum(g$total),
      stringsAsFactors = FALSE
    )
  }))
  rownames(out) <- NULL
  tibble::as_tibble(out)
}

# Fails (cli_abort) unless every referential rule holds:
# manifest row for every sampled star; every tic_id in stars/signals/events
# exists in stars.
check_integrity <- function(sampled_ids, manifest, stars, signals, events) {
  missing_manifest <- setdiff(sampled_ids, manifest$tic_id)
  if (length(missing_manifest) > 0) {
    cli::cli_abort("Manifest lacks {length(missing_manifest)} sampled star{?s}.")
  }
  if (!setequal(stars$tic_id, sampled_ids)) {
    cli::cli_abort("stars table does not match the sampled ids.")
  }
  orphan_sig <- setdiff(signals$tic_id, stars$tic_id)
  if (length(orphan_sig) > 0) {
    cli::cli_abort("signals has {length(orphan_sig)} tic_id{?s} absent from stars.")
  }
  orphan_ev <- setdiff(events$tic_id, stars$tic_id)
  if (length(orphan_ev) > 0) {
    cli::cli_abort("events has {length(orphan_ev)} tic_id{?s} absent from stars.")
  }
  TRUE
}

# Write a data frame to parquet and return the path (format = "file"). The
# whole-number columns of WHOLE_NUMBER_TYPES (R/schema_types.R) are written as
# 32-bit integers; a value that does not fit stops the write. Every logical
# column is read back and compared with what was written (see
# check_logical_round_trip()); a mismatch deletes the file and stops the write.
write_parquet_file <- function(df, name, dir) {
  dir.create(dir, showWarnings = FALSE, recursive = TRUE)
  path <- file.path(dir, name)
  df <- as_whole_number_columns(as.data.frame(df))
  nanoparquet::write_parquet(df, path)
  check_logical_round_trip(df, path)
  path
}

# nanoparquet 0.4.3 corrupts LOGICAL (BOOLEAN) columns on a write/read round trip
# above about 8e6 rows (issues/0005, note of 2026-11-08): 6,251,257 of 16e6 values
# came back wrong, with no error. Integer columns are exact at every size. So a
# table with a large flag column stores it as 0/1 integer (quality_cadences$finite),
# and this check reads every logical column of `df` back from `path` and stops, naming
# the column and the number of wrong values, unless all of them match. The corrupt
# file is deleted so that no target can hold it.
check_logical_round_trip <- function(df, path) {
  cols <- names(df)[vapply(df, is.logical, logical(1))]
  if (length(cols) == 0) {
    return(invisible(TRUE))
  }
  back <- nanoparquet::read_parquet(path, col_select = cols)
  for (col in cols) {
    a <- df[[col]]
    b <- back[[col]]
    wrong <- sum(is.na(a) != is.na(b) | (!is.na(a) & !is.na(b) & a != b))
    if (wrong > 0) {
      unlink(path)
      cli::cli_abort(c(
        "x" = "Logical column {.field {col}} of {.file {basename(path)}} read back with {wrong} wrong value{?s} of {length(a)}.",
        "i" = "nanoparquet corrupts logical columns above about 8e6 rows; the file was deleted.",
        "i" = "Store the column as a 0/1 integer (as.integer()) instead."
      ))
    }
  }
  invisible(TRUE)
}

# Read-side guard for quality_cadences.parquet files written before the fix: there
# `finite` is a logical column, and above about 8e6 rows its values are corrupted
# (issues/0005). The files are gitignored and left in place; this stops a reader
# from using one. `qc` is the table as read from `path`. A logical `finite` in a
# small table is fine (a test fixture); the corruption needs the size.
check_quality_cadences_format <- function(qc, path = "quality_cadences.parquet", min_rows = 8e6) {
  if ("finite" %in% names(qc) && is.logical(qc$finite) && nrow(qc) > min_rows) {
    cli::cli_abort(c(
      "x" = "{.file {path}} has a logical {.field finite} column and {nrow(qc)} rows: the corrupted pre-fix format.",
      "i" = "nanoparquet corrupts logical columns above about 8e6 rows (issues/0005); the values cannot be trusted.",
      "i" = "Rebuild the file with the pipeline (tar_make()); it now stores {.field finite} as a 0/1 integer."
    ))
  }
  invisible(qc)
}

# quality_cadences as written to quality_cadences.parquet: `finite` as 0/1 integer.
# The fetch functions return `finite` as logical (their stored results are not
# touched); the conversion happens only here, at the write of the 24e6-row file
# (check_logical_round_trip() above; issues/0005).
quality_cadences_for_file <- function(qc) {
  qc <- as.data.frame(qc)
  qc$finite <- as.integer(qc$finite)
  qc
}
