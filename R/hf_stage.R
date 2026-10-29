# Staging for Hugging Face (HF) hosting. Local files only: this builds the
# directory that scripts/upload_hf.sh uploads; nothing here touches the network.
# Output = 7 small tables, cadences (full and 10-minute), the per-star file
# cadences_by_star.bin (R/star_blob.R; its index is added to the stars table), a
# dataset card (README.md) and MANIFEST.csv. The repo is public, so nothing staged may carry
# a local path, a user name or an email address.

HF_SMALL_TABLES <- c("stars", "signals", "events", "manifest", "calibration",
                     "threshold", "quality_bits")

# Strings that must never appear in a staged file: a home-directory prefix, the
# owner's login name and the owner's email stem. Built from pieces so this file
# does not itself contain them (the repo's private-data scan would flag it).
# Kept in step with P1-P3 in scripts/upload_hf.sh; a test checks the two agree.
HF_FORBIDDEN <- c(paste0("/Use", "rs/"), paste0("john", "gavin"),
                  paste0("john", ".b.", "gavin"))

# A local filesystem path inside a text value. Written to be valid for both PCRE
# (R, perl = TRUE) and RE2 (DuckDB regexp_matches).
HF_PATH_REGEX <- paste0(
  "(^|[^A-Za-z0-9_.:/-])/(Users|home|private|tmp|var|nix|opt|etc|root|mnt|Volumes)/",
  "|(^|\\s)~/|[A-Za-z]:\\\\"
)

sql_quote <- function(x) paste0("'", gsub("'", "''", x, fixed = TRUE), "'")
sql_ident <- function(x) paste0('"', gsub('"', '""', x, fixed = TRUE), '"')

# TRUE where a text value holds a forbidden string or a filesystem path.
is_private_text <- function(x) {
  x <- as.character(x)
  hit <- grepl(HF_PATH_REGEX, x, perl = TRUE)
  for (s in HF_FORBIDDEN) {
    hit <- hit | grepl(s, x, fixed = TRUE)
  }
  hit & !is.na(x)
}

# Names of the character columns of `df` where any value is private text.
# Every character column is checked, not a list of suspects.
private_text_columns <- function(df) {
  chr <- names(df)[vapply(df, is.character, logical(1))]
  chr[vapply(chr, function(n) any(is_private_text(df[[n]])), logical(1))]
}

# Drop the private-text columns; report which ones went.
drop_private_columns <- function(df) {
  bad <- private_text_columns(df)
  list(data = df[, setdiff(names(df), bad), drop = FALSE], dropped = bad)
}

# Decoded scan of a parquet file: column names, key-value metadata and every
# VARCHAR value (compressed bytes cannot be grepped, so this reads the data).
# Returns a data frame (where, n) of hits; zero rows = clean.
scan_parquet_private <- function(path) {
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  src <- sprintf("read_parquet(%s)", sql_quote(path))
  cols <- DBI::dbGetQuery(con, sprintf("DESCRIBE SELECT * FROM %s", src))
  hits <- list()
  add <- function(where, n) {
    if (n > 0) hits[[length(hits) + 1L]] <<- data.frame(where = where, n = n)
  }
  add("column name", sum(is_private_text(cols$column_name)))
  kv <- DBI::dbGetQuery(con, sprintf(
    "SELECT key, value FROM parquet_kv_metadata(%s)", sql_quote(path)))
  kv_txt <- c(vapply(kv$key, rawToChar, character(1)),
              vapply(kv$value, rawToChar, character(1)))
  add("key-value metadata", sum(is_private_text(kv_txt)))
  for (n in cols$column_name[cols$column_type == "VARCHAR"]) {
    id <- sql_ident(n)
    pred <- paste(
      c(sprintf("contains(%s, %s)", id, sql_quote(HF_FORBIDDEN)),
        sprintf("regexp_matches(%s, %s)", id, sql_quote(HF_PATH_REGEX))),
      collapse = " OR ")
    k <- DBI::dbGetQuery(con, sprintf("SELECT count(*) AS n FROM %s WHERE %s", src, pred))$n
    add(paste("column", n), k)
  }
  if (length(hits) == 0) {
    return(data.frame(where = character(), n = numeric()))
  }
  do.call(rbind, hits)
}

# Aborts if a text file (README, MANIFEST) holds private text.
assert_clean_text_file <- function(path) {
  txt <- readLines(path, warn = FALSE)
  if (any(is_private_text(txt))) {
    cli::cli_abort(c("x" = "{.file {basename(path)}} holds a local path, user name or email.",
                     "i" = "Fix the source of the text; do not edit the staged file."))
  }
  invisible(TRUE)
}

# rows, row groups and the sum of each numeric column (non-finite values
# skipped) of a parquet file. `path` may be a local path or an hf:// / https
# URL; the same function measures the staged file and the hosted copy.
parquet_info <- function(path) {
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  src <- sprintf("read_parquet(%s)", sql_quote(path))
  cols <- DBI::dbGetQuery(con, sprintf("DESCRIBE SELECT * FROM %s", src))
  rows <- DBI::dbGetQuery(con, sprintf("SELECT count(*) AS n FROM %s", src))$n
  rg <- DBI::dbGetQuery(con, sprintf(
    "SELECT count(DISTINCT row_group_id) AS n FROM parquet_metadata(%s)",
    sql_quote(path)))$n
  is_num <- grepl("^(U?(TINY|SMALL|BIG|HUGE)?INT(EGER)?|DOUBLE|FLOAT|REAL)$|^DECIMAL",
                  cols$column_type)
  num <- cols$column_name[is_num]
  col_sums <- stats::setNames(numeric(), character())
  if (length(num) > 0) {
    parts <- vapply(num, function(n) {
      v <- sprintf("CAST(%s AS DOUBLE)", sql_ident(n))
      sprintf("sum(CASE WHEN isfinite(%s) THEN %s END)", v, v)
    }, character(1))
    s <- DBI::dbGetQuery(con, sprintf("SELECT %s FROM %s",
                                      paste(parts, collapse = ", "), src))
    col_sums <- stats::setNames(as.numeric(unlist(s)), num)
    col_sums[is.na(col_sums)] <- 0 # a column with no finite value sums to 0
  }
  list(rows = as.numeric(rows), row_groups = as.numeric(rg), col_sums = col_sums,
       columns = cols$column_name)
}

# "name=value;name=value" for the manifest (a per-column checksum: one sum per
# numeric column, so a change in one column cannot hide behind another).
format_col_sums <- function(col_sums) {
  paste(sprintf("%s=%.15g", names(col_sums), col_sums), collapse = ";")
}

parse_col_sums <- function(txt) {
  if (is.na(txt) || !nzchar(txt)) {
    return(stats::setNames(numeric(), character()))
  }
  kv <- strsplit(strsplit(txt, ";", fixed = TRUE)[[1]], "=", fixed = TRUE)
  stats::setNames(as.numeric(vapply(kv, `[`, character(1), 2)),
                  vapply(kv, `[`, character(1), 1))
}

file_sha256 <- function(path) {
  tool <- Sys.which(c("shasum", "sha256sum"))
  tool <- tool[nzchar(tool)]
  if (length(tool) == 0) {
    cli::cli_abort("Neither {.code shasum} nor {.code sha256sum} is on the PATH.")
  }
  args <- if (names(tool)[1] == "shasum") c("-a", "256", shQuote(path)) else shQuote(path)
  out <- system2(tool[[1]], args, stdout = TRUE)
  hash <- substr(out[1], 1, 64)
  if (!grepl("^[0-9a-f]{64}$", hash)) {
    cli::cli_abort("Could not read a sha256 for {.file {basename(path)}}.")
  }
  hash
}

# One row per staged file (MANIFEST.csv itself excluded). Parquet files carry
# rows, row groups and numeric_sum; the others carry NA.
build_hf_manifest <- function(dir) {
  files <- sort(setdiff(list.files(dir), "MANIFEST.csv"))
  rows <- lapply(files, function(f) {
    p <- file.path(dir, f)
    info <- if (grepl("\\.parquet$", f)) parquet_info(p) else NULL
    data.frame(
      file = f, bytes = as.numeric(file.size(p)),
      rows = if (is.null(info)) NA_real_ else info$rows,
      row_groups = if (is.null(info)) NA_real_ else info$row_groups,
      sha256 = file_sha256(p),
      col_sums = if (is.null(info)) NA_character_ else format_col_sums(info$col_sums),
      stringsAsFactors = FALSE
    )
  })
  do.call(rbind, rows)
}

write_hf_manifest <- function(manifest, path) {
  utils::write.csv(manifest, path, row.names = FALSE, quote = FALSE, na = "")
  invisible(path)
}

read_hf_manifest <- function(path) {
  utils::read.csv(path, stringsAsFactors = FALSE,
                  colClasses = c(file = "character", sha256 = "character",
                                 col_sums = "character"))
}

# Dataset card. Every number comes from `info` (parquet_info results, named by
# file stem) and `stars`; nothing is typed by hand.
build_dataset_card <- function(info, stars, repo, sector, bin_minutes,
                               row_group, dropped, blob = NULL) {
  n <- function(x) format(x, big.mark = ",", scientific = FALSE, trim = TRUE)
  meaning <- c(
    stars = "one row per sampled star: TIC id, TESS magnitude, radius, temperature, camera, CCD, position, search status, noise level, best signal-to-noise ratio (SNR), number of signals",
    signals = "one row per star and BLS peak (top peaks of the box least squares search): period, mid-transit time, duration, depth, SNR, power, odd and even depths",
    events = "one row per single transit of a signal: time, depth, points in transit, SNR",
    manifest = "one row per sampled star: download and parse status, rows read and kept, timings",
    calibration = "positive and negative controls and injection-recovery trials (synthetic transits added to real light curves)",
    threshold = "summary of the best SNR found in inverted (flipped) light curves, where any dip is noise",
    quality_bits = "rows per star, orbit and QUALITY flag bit (counts only; bit meanings are not stated)",
    cadences = "full-resolution light curves of the stars with usable rows (200 s cadence), sorted by tic_id then time",
    cadences_10min = sprintf("the same light curves averaged into %s-minute bins (n_points = cadences averaged), same ordering",
                             bin_minutes)
  )
  stems <- c(HF_SMALL_TABLES, "cadences", "cadences_10min")
  table_rows <- vapply(stems, function(s) {
    i <- info[[s]]
    sprintf("| `%s.parquet` | %s | %s | %s |", s, n(i$rows), n(i$row_groups), meaning[[s]])
  }, character(1))
  col_lines <- vapply(stems, function(s) {
    sprintf("- `%s.parquet`: %s", s, paste(sprintf("`%s`", info[[s]]$columns), collapse = ", "))
  }, character(1))
  searched <- sum(stars$search_status %in% "ok")
  no_rows <- sum(stars$search_status %in% "no_good_rows")
  mid_tic <- sort(stars$tic_id)[ceiling(nrow(stars) / 2)]
  base <- paste0("hf://datasets/", repo)
  drop_line <- if (length(dropped) > 0) {
    sprintf("Columns removed before publishing because they held local file paths: %s.",
            paste(sprintf("`%s`", dropped), collapse = ", "))
  } else {
    "No column held a local file path, so none was removed."
  }
  c(
    "---",
    "pretty_name: TESS QLP Sector 98 prototype",
    "tags:",
    "  - astronomy",
    "  - tess",
    "  - light-curves",
    "  - prototype",
    "---",
    "",
    sprintf("# TESS QLP Sector %s prototype", sector),
    "",
    sprintf(paste0("**This is a prototype.** It is a random sample of %s stars from TESS ",
                   "(Transiting Exoplanet Survey Satellite) Sector %s, taken from the Quick-Look ",
                   "Pipeline (QLP) full-frame-image light curves, run through a transit search to test ",
                   "how a whole sector's results can be hosted and read. It makes no claim of planet ",
                   "detections: the search peaks (`signals`) are candidates from an automated search ",
                   "and are not vetted. The `threshold` and `calibration` tables show how noisy that ",
                   "search is."), n(nrow(stars)), sector),
    "",
    "## What is in it",
    "",
    sprintf(paste0("Only cadences with `QUALITY == 0` and finite time, flux and flux error are kept. ",
                   "%s of the %s stars were searched; %s had no usable rows and appear in `stars` and ",
                   "`manifest` only. Flux is the detrended `DET_FLUX` column, not normalised. ",
                   "Row groups are %s rows, zstd-compressed, so a reader can fetch one star's rows ",
                   "without the whole file."),
            n(searched), n(nrow(stars)), n(no_rows), n(row_group)),
    "",
    "| File | Rows | Row groups | Meaning |",
    "|---|---|---|---|",
    table_rows,
    "",
    "Columns:",
    "",
    col_lines,
    "",
    drop_line,
    "`MANIFEST.csv` lists each file with its bytes, rows, row groups, SHA-256 and the sum of each numeric column (`col_sums`).",
    "",
    "## Read one star",
    "",
    "```sql",
    "-- DuckDB",
    "SELECT time, flux, flux_err",
    sprintf("FROM '%s/cadences.parquet'", base),
    sprintf("WHERE tic_id = %.0f", mid_tic),
    "ORDER BY time;",
    "```",
    "",
    blob_card_lines(blob),
    "## Sources and credit",
    "",
    "- QLP target list: https://archive.stsci.edu/hlsps/qlp/target_lists/s0098.csv",
    "- QLP light curves (MAST High Level Science Product): https://archive.stsci.edu/hlsp/qlp",
    "- Cite the QLP data as the MAST HLSP page asks: DOI 10.17909/t9-r086-e880 (https://doi.org/10.17909/t9-r086-e880); the page lists the QLP papers (Huang et al. 2020a, 2020b; Kunimoto et al. 2021, 2022).",
    "",
    "## License",
    "",
    paste0("The source light curves are public data from NASA's Mikulski Archive for Space ",
           "Telescopes (MAST). This derived prototype adds no restriction of its own; follow the ",
           "citation request on the MAST page above."),
    ""
  )
}

# Dataset card section for the per-star file (nothing when there is none).
blob_card_lines <- function(blob) {
  if (is.null(blob)) {
    return(character())
  }
  c(
    "## Read one star in a single request",
    "",
    sprintf(paste0("`%s` holds each of the %s stars' light curves (%s) as its own small parquet ",
                   "file, laid end to end in `tic_id` order. In `stars.parquet`, `cad_offset` is ",
                   "where a star's file starts, `cad_bytes` its length in bytes and `cad_rows` its ",
                   "row count (all three are empty for a star with no usable rows). A reader takes ",
                   "those two numbers from the stars table it already has and sends one HTTP ",
                   "request, `Range: bytes=<cad_offset>-<cad_offset + cad_bytes - 1>`, then opens ",
                   "the returned bytes as a parquet file. It saves the several round trips a ",
                   "reader needs to find one star inside `cadences.parquet`. The rows are the same ",
                   "as in `cadences.parquet`; the file is %s bytes."),
            blob$file, format(blob$n_stars, big.mark = ",", scientific = FALSE, trim = TRUE),
            paste(sprintf("`%s`", blob$columns), collapse = ", "),
            format(blob$bytes, big.mark = ",", scientific = FALSE, trim = TRUE)),
    ""
  )
}

# Build the whole staging directory from the pipeline's parquet in `input_dir`.
# `repo` and `sector` only feed the dataset card. Returns the manifest, the
# dropped columns, the elapsed seconds and the input bytes.
stage_hf <- function(input_dir, out_dir, repo, sector, bin_minutes = 10,
                     row_group = 98304L, star_columns = STAR_BLOB_COLUMNS) {
  t0 <- proc.time()[["elapsed"]]
  dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)
  stems <- c(HF_SMALL_TABLES, "cadences", "cadences_10min")
  unlink(file.path(out_dir, c(paste0(stems, ".parquet"), STAR_BLOB_NAME,
                              "README.md", "MANIFEST.csv")))
  need <- file.path(input_dir, paste0(c(HF_SMALL_TABLES, "cadences"), ".parquet"))
  if (!all(file.exists(need))) {
    cli::cli_abort(c("x" = "Missing input parquet in {.path {input_dir}}.",
                     "i" = "Missing: {basename(need[!file.exists(need)])}"))
  }
  bytes_in <- sum(file.size(need))

  # One-star read layout: built first because the stars table carries its index.
  cad_in <- file.path(input_dir, "cadences.parquet")
  t_blob <- proc.time()[["elapsed"]]
  blob_file <- file.path(out_dir, STAR_BLOB_NAME)
  star_index <- build_star_blob(cad_in, blob_file, columns = star_columns)
  blob_check <- verify_star_blob(blob_file, star_index, cad_in, columns = star_columns)
  if (blob_check$status != "PASS") {
    print(utils::head(blob_check$bad, 10L))
    cli::cli_abort(c("x" = "The per-star file does not read back to the source cadences.",
                     "i" = "See the table above."))
  }
  blob <- list(file = STAR_BLOB_NAME, bytes = as.numeric(file.size(blob_file)),
               n_stars = nrow(star_index), columns = star_columns,
               seconds = proc.time()[["elapsed"]] - t_blob)

  dropped <- character()
  for (t in HF_SMALL_TABLES) {
    d <- drop_private_columns(as.data.frame(
      nanoparquet::read_parquet(file.path(input_dir, paste0(t, ".parquet")))))
    dropped <- c(dropped, if (length(d$dropped) > 0) paste0(t, ".", d$dropped))
    if (t == "stars") d$data <- add_star_index(d$data, star_index)
    write_parquet_ordered(d$data, file.path(out_dir, paste0(t, ".parquet")),
                          row_group_size = row_group)
  }

  write_parquet_ordered(cad_in, file.path(out_dir, "cadences.parquet"),
                        "tic_id, time", row_group)
  cad <- as.data.frame(nanoparquet::read_parquet(cad_in))
  b <- bin_cadences(cad, bin_minutes)
  rm(cad)
  write_parquet_ordered(b, file.path(out_dir, "cadences_10min.parquet"),
                        "tic_id, time", row_group)

  hits <- do.call(rbind, lapply(paste0(stems, ".parquet"), function(f) {
    h <- scan_parquet_private(file.path(out_dir, f))
    if (nrow(h) > 0) cbind(file = f, h)
  }))
  if (!is.null(hits) && nrow(hits) > 0) {
    print(hits)
    cli::cli_abort(c("x" = "Staged parquet holds a local path, user name or email.",
                     "i" = "See the table above; fix the source column."))
  }

  info <- stats::setNames(lapply(stems, function(s) {
    parquet_info(file.path(out_dir, paste0(s, ".parquet")))
  }), stems)
  stars <- as.data.frame(nanoparquet::read_parquet(file.path(input_dir, "stars.parquet")))
  card <- file.path(out_dir, "README.md")
  writeLines(build_dataset_card(info, stars, repo, sector, bin_minutes, row_group,
                                dropped, blob), card)
  assert_clean_text_file(card)

  manifest <- build_hf_manifest(out_dir)
  write_hf_manifest(manifest, file.path(out_dir, "MANIFEST.csv"))
  assert_clean_text_file(file.path(out_dir, "MANIFEST.csv"))
  list(manifest = manifest, dropped = dropped, bytes_in = bytes_in, blob = blob,
       seconds = proc.time()[["elapsed"]] - t0)
}
