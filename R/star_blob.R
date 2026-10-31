# One-star read layout (plan 0007, "One-star read layout"). Local files only.
#
# Why: a browser reads one star from the hosted cadences.parquet with 7 to 8
# sequential HTTP range requests (probe, footer reads, then data reads), each
# costing a fixed ~0.4 s through Hugging Face (HF). Time follows the request
# count, not the bytes. This layout makes a star ONE request:
#
#   cadences_by_star.bin = the stars' cadences, one small self-contained parquet
#   file per star, laid end to end in ascending tic_id order;
#   stars.parquet gains cad_offset, cad_bytes, cad_rows: where each star's file
#   starts, how many bytes it has and how many rows it holds (NA for a star with
#   no usable rows).
#
# A reader takes the star's row from the stars table it already has, sends one
# `Range: bytes=<cad_offset>-<cad_offset + cad_bytes - 1>` request, and opens the
# returned bytes as a parquet file. In R the three index columns are doubles
# (exact below 2^53 bytes); the hosted stars table stores cad_offset as BIGINT
# and cad_bytes, cad_rows as INTEGER (WHOLE_NUMBER_TYPES, R/schema_types.R).

STAR_BLOB_COLUMNS <- c("time", "flux", "flux_err")
STAR_INDEX_COLUMNS <- c("tic_id", "cad_offset", "cad_bytes", "cad_rows")
STAR_BLOB_NAME <- "cadences_by_star.bin"
# nanoparquet leaves zstd at its level NA, which wrote the bytes uncompressed in
# a probe (190,885 B for a 11,882-row star against 124,095 B at level 1 and
# 97,657 B at level 19). Level 19 costs write time once; reading is as fast.
STAR_BLOB_ZSTD_LEVEL <- 19L

# The tic_id of every star in a cadences parquet, ascending.
star_blob_ids <- function(con, src) {
  sort(DBI::dbGetQuery(con, sprintf("SELECT DISTINCT tic_id FROM %s", src))$tic_id)
}

# `tic_id` values as an exact SQL list. 15 significant digits keep a TIC id
# (up to 10 digits) exact.
sql_id_list <- function(ids) paste(sprintf("%.0f", ids), collapse = ", ")

star_blob_check_columns <- function(con, src, columns) {
  have <- DBI::dbGetQuery(con, sprintf("DESCRIBE SELECT * FROM %s", src))$column_name
  if (length(columns) == 0 || anyDuplicated(columns) > 0 ||
        !all(c("tic_id", columns) %in% have) || "tic_id" %in% columns) {
    cli::cli_abort(c(
      "x" = "Cannot build the per-star file from columns {.val {columns}}.",
      "i" = "They must be distinct columns of the cadences file other than {.field tic_id}; it has {.val {have}}."
    ))
  }
  invisible(TRUE)
}

# Rows of `ids` from the cadences parquet `src` (a SQL source expression), as a
# data frame ordered by tic_id then time. Used by the builder and the verifier,
# so both read the source the same way.
star_blob_read_source <- function(con, src, ids, columns) {
  DBI::dbGetQuery(con, sprintf(
    "SELECT tic_id, %s FROM %s WHERE tic_id IN (%s) ORDER BY tic_id, time",
    paste(sql_ident(columns), collapse = ", "), src, sql_id_list(ids)))
}

# Write the per-star blob for the cadences parquet `cadences` to `out`. Returns
# the index (tic_id, cad_offset, cad_bytes, cad_rows), one row per star, in blob
# order. Stars are processed `batch` at a time, so memory does not grow with the
# number of stars.
build_star_blob <- function(cadences, out, columns = STAR_BLOB_COLUMNS, batch = 250L,
                            compression_level = STAR_BLOB_ZSTD_LEVEL) {
  if (!file.exists(cadences)) {
    cli::cli_abort(c("x" = "No cadences file at {.path {cadences}}."))
  }
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  src <- sprintf("read_parquet(%s)", sql_quote(cadences))
  star_blob_check_columns(con, src, columns)
  ids <- star_blob_ids(con, src)
  if (length(ids) == 0) {
    cli::cli_abort(c("x" = "The cadences file holds no star, so there is nothing to lay out."))
  }
  dir.create(dirname(out), showWarnings = FALSE, recursive = TRUE)
  fh <- file(out, "wb")
  fh_open <- TRUE
  on.exit(if (fh_open) close(fh), add = TRUE)
  offset <- 0
  idx <- vector("list", length(ids))
  groups <- split(seq_along(ids), ceiling(seq_along(ids) / as.integer(batch)))
  for (g in groups) {
    d <- star_blob_read_source(con, src, ids[g], columns)
    by_star <- split(seq_len(nrow(d)), match(d$tic_id, ids[g]))
    for (k in seq_along(g)) {
      rows <- by_star[[as.character(k)]]
      raw <- nanoparquet::write_parquet(
        d[rows, columns, drop = FALSE], ":raw:", compression = "zstd",
        options = nanoparquet::parquet_options(compression_level = compression_level))
      writeBin(raw, fh)
      idx[[g[k]]] <- data.frame(tic_id = ids[g[k]], cad_offset = offset,
                                cad_bytes = as.numeric(length(raw)),
                                cad_rows = as.numeric(length(rows)))
      offset <- offset + length(raw)
    }
  }
  close(fh)
  fh_open <- FALSE
  do.call(rbind, idx)
}

# The bytes of one star: `bytes` bytes of `blob` from `offset`. This is what the
# browser's single Range request returns.
read_star_bytes <- function(blob, offset, bytes) {
  if (is.na(offset) || is.na(bytes)) {
    cli::cli_abort(c("x" = "This star has no per-star file (its offset or length is NA)."))
  }
  con <- file(blob, "rb")
  on.exit(close(con), add = TRUE)
  seek(con, where = offset)
  readBin(con, "raw", n = bytes)
}

# Decode the bytes of one star's parquet file. Aborts unless the bytes start and
# end with the parquet magic "PAR1" (a wrong offset or length shows up here).
decode_star_bytes <- function(bytes) {
  magic <- charToRaw("PAR1")
  n <- length(bytes)
  if (n < 12L || !identical(bytes[1:4], magic) || !identical(bytes[(n - 3L):n], magic)) {
    cli::cli_abort(c("x" = "These {n} bytes are not one parquet file (no PAR1 at both ends).",
                     "i" = "The offset or length is wrong."))
  }
  p <- tempfile(fileext = ".parquet")
  on.exit(unlink(p), add = TRUE)
  writeBin(bytes, p)
  as.data.frame(nanoparquet::read_parquet(p))
}

# Check the index and the blob against the source cadences. Every star is read
# back from its byte range and compared, value for value, with the source rows.
# Returns list(status = "PASS" | "FAIL", n_stars, n_rows, bad), where `bad` has
# one row per failure (tic_id, reason). A star whose bytes cannot be decoded is a
# failure, recorded with the reason; it is never skipped.
verify_star_blob <- function(blob, index, cadences, columns = STAR_BLOB_COLUMNS,
                             batch = 250L) {
  for (f in c(blob, cadences)) {
    if (!file.exists(f)) cli::cli_abort(c("x" = "No file at {.path {f}}."))
  }
  if (!all(STAR_INDEX_COLUMNS %in% names(index))) {
    cli::cli_abort(c("x" = "The index lacks column{?s} {.field {setdiff(STAR_INDEX_COLUMNS, names(index))}}."))
  }
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  src <- sprintf("read_parquet(%s)", sql_quote(cadences))
  star_blob_check_columns(con, src, columns)
  index <- index[order(index$tic_id), , drop = FALSE]
  bad <- list()
  fail <- function(id, why) bad[[length(bad) + 1L]] <<- data.frame(tic_id = id, reason = why)

  src_ids <- star_blob_ids(con, src)
  if (!identical(as.numeric(index$tic_id), as.numeric(src_ids))) {
    fail(NA_real_, sprintf("the index lists %d stars, the source has %d (or the ids differ)",
                           nrow(index), length(src_ids)))
  }
  # strictly end to end, and the file ends where the last star ends
  ord <- index[order(index$cad_offset), , drop = FALSE]
  next_start <- c(0, utils::head(ord$cad_offset + ord$cad_bytes, -1L))
  for (i in which(ord$cad_offset != next_start)) {
    fail(ord$tic_id[i], "its bytes do not start where the previous star's end")
  }
  size <- as.numeric(file.size(blob))
  if (nrow(ord) > 0 && size != max(ord$cad_offset + ord$cad_bytes)) {
    fail(NA_real_, "the blob size is not the end of its last star")
  }

  n_rows <- 0
  ids <- intersect(index$tic_id, src_ids)
  for (g in split(seq_along(ids), ceiling(seq_along(ids) / as.integer(batch)))) {
    d <- star_blob_read_source(con, src, ids[g], columns)
    for (id in ids[g]) {
      want <- d[d$tic_id == id, columns, drop = FALSE]
      rownames(want) <- NULL
      ix <- index[index$tic_id == id, , drop = FALSE]
      got <- tryCatch(
        decode_star_bytes(read_star_bytes(blob, ix$cad_offset, ix$cad_bytes)),
        error = function(e) conditionMessage(e))
      if (is.character(got)) {
        fail(id, paste("cannot read it:", gsub("[[:space:]]+", " ", got)))
      } else if (!identical(names(got), columns) || !identical(as.list(got), as.list(want))) {
        fail(id, "its rows differ from the source")
      } else if (ix$cad_rows != nrow(want)) {
        fail(id, "cad_rows is not its row count")
      }
      n_rows <- n_rows + nrow(want)
    }
  }
  bad <- if (length(bad) == 0) {
    data.frame(tic_id = numeric(), reason = character())
  } else {
    do.call(rbind, bad)
  }
  list(status = if (nrow(bad) == 0) "PASS" else "FAIL", n_stars = nrow(index),
       n_rows = n_rows, bad = bad)
}

# Put the index columns on a stars table (NA for a star with no per-star file).
add_star_index <- function(stars, index) {
  m <- match(stars$tic_id, index$tic_id)
  for (col in setdiff(STAR_INDEX_COLUMNS, "tic_id")) {
    stars[[col]] <- index[[col]][m]
  }
  stars
}

# Write each of `tic_ids` as its own parquet file `<dir>/<tic_id>.parquet`
# (approach C, one file per star; used to measure it, not part of the staging).
write_star_files <- function(blob, index, dir, tic_ids) {
  dir.create(dir, showWarnings = FALSE, recursive = TRUE)
  vapply(tic_ids, function(id) {
    ix <- index[index$tic_id == id, , drop = FALSE]
    if (nrow(ix) != 1L) cli::cli_abort(c("x" = "Star {id} is not in the index exactly once."))
    p <- file.path(dir, sprintf("%.0f.parquet", id))
    writeBin(read_star_bytes(blob, ix$cad_offset, ix$cad_bytes), p)
    p
  }, character(1))
}
