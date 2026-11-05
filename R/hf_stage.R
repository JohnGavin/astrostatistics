# Staging for Hugging Face (HF) hosting. Local files only: this builds the
# directory that scripts/upload_hf.sh uploads; nothing here touches the network.
# Output = the small tables (HF_SMALL_TABLES, the positive-control tables among them), cadences (full and 10-minute), the per-star file
# cadences_by_star.bin (R/star_blob.R; its index is added to the stars table), a
# dataset card (README.md) and MANIFEST.csv. The repo is public, so nothing staged may carry
# a local path, a user name or an email address.

# Positive controls (plans/0011, R/control.R): stars with a published signal,
# searched like the sample but kept out of it. Small, so staged like the rest.
HF_CONTROL_TABLES <- c("controls", "control_signals", "control_events", "control_cadences")
HF_SMALL_TABLES <- c("stars", "signals", "events", "manifest", "calibration",
                     "threshold", "quality_bits", HF_CONTROL_TABLES)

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
       columns = cols$column_name, types = cols$column_type)
}

# One-line meaning of every column of every hosted table: the ONLY place the
# dataset card's Schema section takes meanings from. Names and types come from
# the staged files; a column without a meaning stops the staging (see
# schema_meaning_gaps), and a test fails for a meaning whose column is gone.
HF_COLUMN_MEANINGS <- list(
  stars = c(
    tic_id = "TESS Input Catalog (TIC) identifier of the star",
    status = "download and parse status of the star's light-curve file (ok = read)",
    tessmag = "TESS magnitude (brightness in the TESS band; smaller is brighter)",
    radius = "stellar radius in solar radii, from the QLP file header (empty when unknown)",
    teff = "effective temperature in kelvin, from the QLP file header (empty when unknown)",
    camera = "TESS camera (1 to 4) that observed the star",
    ccd = "detector (1 to 4) within the camera",
    ra = "right ascension in degrees",
    dec = "declination in degrees",
    search_status = "outcome of the transit search: ok, no_good_rows (no usable rows), or the reason it was skipped",
    n_binned = "number of binned points the search used (empty when not searched)",
    noise_ppm = "scatter of the binned flux in parts per million (robust standard deviation; empty when not searched)",
    flipped_best_snr = "best SNR found on the flipped (inverted) light curve, where any dip is noise",
    best_snr = "SNR of the strongest search peak (empty when no peak)",
    n_signals = "number of search peaks kept for the star (rows in `signals`; 0 when none)",
    cad_offset = "byte position where the star's file starts in `cadences_by_star.bin` (empty when it has none)",
    cad_bytes = "length in bytes of the star's file in `cadences_by_star.bin` (empty when it has none)",
    cad_rows = "number of rows (cadences) in the star's file in `cadences_by_star.bin` (empty when it has none)"
  ),
  signals = c(
    tic_id = "TIC identifier of the star",
    rank = "peak rank within the star, 1 = strongest",
    period = "orbital period of the peak in days",
    t0 = "mid-time of a transit, in BTJD (BJD - 2457000, days)",
    duration = "transit duration in days",
    depth = "fractional dip in flux during transit",
    depth_err = "uncertainty of `depth`",
    snr = "signal-to-noise ratio (SNR) of the depth",
    power = "box least squares (BLS) power at the peak",
    depth_odd = "depth from odd-numbered transits only",
    depth_even = "depth from even-numbered transits only",
    odd_even_sigma = "difference of odd and even depths in standard errors (empty when either is undefined)"
  ),
  events = c(
    tic_id = "TIC identifier of the star",
    rank = "rank of the signal this transit belongs to (matches `signals.rank`)",
    time = "predicted mid-time of the single transit, in BTJD (days)",
    depth = "fractional dip in flux measured in that transit (empty when no data fall in it)",
    n_in = "number of binned points inside the transit window",
    snr = "SNR of that single transit's depth (empty when no data fall in it)"
  ),
  manifest = c(
    tic_id = "TIC identifier of the star",
    status = "ok, download_failed or parse_failed",
    bytes = "size in bytes of the downloaded light-curve file",
    rows_total = "rows in the light-curve file",
    rows_kept = "rows kept (QUALITY == 0 and finite time, flux and flux error)",
    seconds = "total seconds spent on the star",
    download_seconds = "seconds spent downloading",
    reduce_seconds = "seconds spent reading and reducing",
    tessmag = "TESS magnitude",
    radius = "stellar radius in solar radii (empty when unknown)",
    teff = "effective temperature in kelvin (empty when unknown)",
    camera = "TESS camera (1 to 4)",
    ccd = "detector (1 to 4) within the camera",
    message = "error text when the download or parse failed"
  ),
  calibration = c(
    kind = "positive_control, negative_control, injection_recovery (synthetic transits added to a real light curve) or flipped (search on the inverted light curve)",
    tic_id = "TIC identifier of the star",
    inj_period = "period of the injected transit in days (empty for flipped rows)",
    inj_depth = "fractional depth of the injected transit (empty for flipped rows)",
    best_period = "period of the strongest peak the search then found, in days",
    best_snr = "SNR of that peak",
    recovered = "TRUE when the found period matched the injected one within tolerance (empty for flipped rows)",
    recovered_alias = "TRUE when the found period matched half or twice the injected one instead (period ambiguous; not counted as recovered; empty for flipped rows)",
    seconds = "seconds the search took"
  ),
  threshold = c(
    metric = "name of the summary statistic (counts, quantiles and maxima of best SNR)",
    value = "value of the statistic"
  ),
  quality_bits = c(
    tic_id = "TIC identifier of the star",
    orbit_id = "orbit of the spacecraft the rows belong to",
    orbit_source = "where the orbit came from: ORBITID (file column) or time_gap (derived from gaps in time)",
    kind = "what is counted: rows_total, bit (one QUALITY flag bit), or another dropped-row category",
    bit = "QUALITY flag bit number (empty unless kind is bit)",
    n_rows_with = "rows in the orbit counted under this kind (for a bit: rows with that bit set)",
    n_rows_only = "for a bit: rows where it is the only bit set (empty otherwise)",
    bit_meaning = "meaning of the bit (empty: the QLP file does not state one)",
    meaning_source = "source of the stated meaning (empty when none)"
  ),
  controls = c(
    tic_id = "TIC identifier of the control star (a star with a published signal; not in the random sample)",
    sector = "TESS sector the published claim refers to",
    in_random_sample = "TRUE when the star also happens to be in the random sample",
    fetch_status = "download and parse status of the star's light-curve file (ok = read)",
    search_status = "outcome of the transit search (ok, or why the star was not searched)",
    claimed_period_days = "period the publication claims, in days (typed by hand from it; single home controls/article_claims.csv)",
    claimed_radius_earth = "planet radius the publication claims, in Earth radii (typed by hand)",
    other_years = "other years in which the publication says the same dips appear, separated by ;",
    n_tests = "number of tests the publication says were run on the signal (typed by hand; dropped, see `n_tests_verdict`)",
    n_tests_verdict = "DROPPED: the claim of the number of tests has no machine-readable source, so it is not checked or shown",
    n_tests_reason = "why that claim is dropped, in words",
    prediction_start = "first day (YYYY-MM-DD) of the new observations that test the publication's posted prediction",
    prediction_end = "last day (YYYY-MM-DD) of those observations",
    source_url = "address of the publication the claims come from",
    date_read = "day (YYYY-MM-DD) the publication was read",
    verdict = "RECOVERED, NOT RECOVERED or INDETERMINATE: does a top signal match the claimed period or its half or double",
    verdict_reason = "why the verdict was reached, in words",
    period_tolerance = "relative period error below which a signal matches (the injection-recovery tolerance)",
    alias_factors = "multiples of the claimed period tried, separated by ;",
    matched_rank = "rank of the matching signal (empty when none matches)",
    match_factor = "multiple of the claimed period it matched (1 = the claim itself; empty when none)",
    period_rel_error = "relative error of the matching period against that multiple of the claim",
    reported_rank = "rank of the signal reported in the columns below (the matching one, else rank 1)",
    period = "period of the reported signal in days",
    t0 = "mid-time of a transit of the reported signal, in BTJD (days)",
    duration = "transit duration of the reported signal in days",
    depth = "fractional depth of the reported signal",
    depth_err = "uncertainty of `depth`",
    snr = "signal-to-noise ratio (SNR) of the reported signal",
    odd_even_sigma = "difference of odd and even depths in standard errors",
    best_snr = "SNR of the star's strongest search peak",
    flipped_best_snr = "best SNR on the star's flipped (inverted) light curve, where any dip is noise",
    noise_ppm = "scatter of the binned flux in parts per million",
    cutoff_metric = "the sample's noise-cutoff metric the SNR is compared with (a `threshold` metric)",
    cutoff_snr = "value of that metric in the sample's `threshold` table",
    above_cutoff = "TRUE when the reported signal's SNR is above the cutoff",
    n_events_predicted = "single transits of the reported signal predicted inside the data span",
    n_events_with_data = "of those, transits with at least one binned point",
    min_edge_distance_days = "smallest distance in days from a transit with data to the first or last cadence of its light-curve segment",
    n_events_near_edge = "transits with data closer to a segment edge than the signal's duration",
    tic_status = "outcome of the TESS Input Catalog (TIC) query on the public MAST API (ok, or why not)",
    tic_version = "TIC catalogue version of the row read",
    tic_rad = "stellar radius in solar radii from the TIC",
    tic_e_rad = "uncertainty of `tic_rad`",
    tic_teff = "effective temperature in kelvin from the TIC",
    tic_contratio = "TIC contamination ratio: light from neighbours over the star's own (no correction applied)",
    header_radius = "stellar radius in solar radii from the QLP file header (empty when unknown)",
    implied_radius_earth = "planet radius implied by `depth` and `tic_rad`, in Earth radii (no dilution correction; empty when not computed)",
    implied_radius_err = "uncertainty of `implied_radius_earth`",
    radius_nsigma = "number of uncertainties within which implied and claimed radius count as consistent",
    radius_verdict = "CONSISTENT, INCONSISTENT or INDETERMINATE: does the implied radius agree with the claimed one",
    radius_reason = "why the radius verdict was reached, in words"
  ),
  control_signals = c(
    tic_id = "TIC identifier of the control star",
    rank = "peak rank within the star, 1 = strongest",
    period = "orbital period of the peak in days",
    t0 = "mid-time of a transit, in BTJD (days)",
    duration = "transit duration in days",
    depth = "fractional dip in flux during transit",
    depth_err = "uncertainty of `depth`",
    snr = "signal-to-noise ratio (SNR) of the depth",
    power = "box least squares (BLS) power at the peak",
    depth_odd = "depth from odd-numbered transits only",
    depth_even = "depth from even-numbered transits only",
    odd_even_sigma = "difference of odd and even depths in standard errors (empty when either is undefined)"
  ),
  control_events = c(
    tic_id = "TIC identifier of the control star",
    rank = "rank of the reported signal these transits belong to (matches `control_signals.rank`)",
    time = "predicted mid-time of the single transit, in BTJD (days)",
    depth = "fractional dip measured in that transit (empty when no data fall in it)",
    n_in = "number of binned points inside the transit window",
    snr = "SNR of that single transit's depth (empty when no data fall in it)",
    edge_distance_days = "days from the transit to the first or last cadence of its light-curve segment (empty in a gap)",
    near_edge = "TRUE when that distance is shorter than the signal's duration"
  ),
  control_cadences = c(
    tic_id = "TIC identifier of the control star",
    time = "time of the observation in BTJD (days)",
    flux = "relative flux as the search used it: each segment divided by its own median, segment edges trimmed",
    flux_err = "uncertainty of `flux`, scaled the same way",
    segment = "light-curve segment number (a gap longer than the segment gap setting starts a new one)"
  ),
  cadences = c(
    tic_id = "TIC identifier of the star",
    time = "time of the observation in BTJD (BJD - 2457000, days)",
    flux = "detrended QLP flux (DET_FLUX column) as delivered, not re-normalised",
    flux_err = "uncertainty of `flux` (DET_FLUX_ERR column)",
    quality = "QLP QUALITY flag; always 0 here, because only QUALITY == 0 rows are kept"
  ),
  cadences_10min = c(
    tic_id = "TIC identifier of the star",
    time = "mean time of the cadences in the bin, in BTJD (days)",
    flux = "mean flux of the cadences in the bin",
    flux_err = "uncertainty of the binned flux",
    n_points = "number of cadences averaged into the bin"
  )
)

# Columns without a meaning ("missing") and meanings without a column ("extra"),
# for `info` = parquet_info() results named by table. A zero-row result = they agree.
schema_meaning_gaps <- function(info, meanings = HF_COLUMN_MEANINGS) {
  rows <- function(tbl, cols, problem) {
    data.frame(table = rep(tbl, length(cols)), column = as.character(cols),
               problem = rep(problem, length(cols)))
  }
  gaps <- lapply(names(info), function(tbl) {
    have <- info[[tbl]]$columns
    want <- names(meanings[[tbl]])
    rbind(rows(tbl, setdiff(have, want), "missing"), rows(tbl, setdiff(want, have), "extra"))
  })
  # a meaning list for a table that is not in `info` is a gap too
  orphan <- setdiff(names(meanings), names(info))
  out <- do.call(rbind, c(list(rows(character(), character(), character())), gaps,
                          lapply(orphan, function(tbl) rows(tbl, names(meanings[[tbl]]), "extra"))))
  rownames(out) <- NULL
  out
}

# Types of the columns of one star's parquet file inside the per-star file, read
# from the bytes themselves (the first star in the index that has a range).
star_blob_types <- function(blob_file, index) {
  i <- which(!is.na(index$cad_offset))[1]
  bytes <- read_star_bytes(blob_file, index$cad_offset[i], index$cad_bytes[i])
  p <- tempfile(fileext = ".parquet")
  on.exit(unlink(p), add = TRUE)
  writeBin(bytes, p)
  parquet_schema_types(p)
}

# Column types of a local parquet file, read from its schema (no query), named
# by column and labelled as DuckDB's DESCRIBE labels them. Only the types the
# project's files hold are known; any other type is an error, never a guess.
parquet_schema_types <- function(path) {
  s <- as.data.frame(nanoparquet::read_parquet_schema(path))
  s$logical_type <- unclass(s$logical_type)
  s <- s[!is.na(s$type), , drop = FALSE] # drop the root "schema" element
  label <- function(type, lt) {
    lt_type <- if (is.null(lt)) NA_character_ else lt$type
    signed_int <- is.na(lt_type) || (identical(lt_type, "INT") && isTRUE(lt$is_signed))
    if (type == "DOUBLE" && is.na(lt_type)) return("DOUBLE")
    if (type == "FLOAT" && is.na(lt_type)) return("FLOAT")
    if (type == "BOOLEAN" && is.na(lt_type)) return("BOOLEAN")
    if (type == "INT32" && signed_int && !identical(lt$bit_width, 8L) && !identical(lt$bit_width, 16L)) {
      return("INTEGER")
    }
    if (type == "INT64" && signed_int) return("BIGINT")
    if (type == "BYTE_ARRAY" && identical(lt_type, "STRING")) return("VARCHAR")
    NA_character_
  }
  out <- vapply(seq_len(nrow(s)), function(i) label(s$type[i], s$logical_type[[i]]),
                character(1))
  unknown <- s$name[is.na(out)]
  if (length(unknown) > 0) {
    file <- basename(path)
    cli::cli_abort(c(
      "x" = "No type label for column(s) {.val {unknown}} in {.file {file}}.",
      "i" = "Add the parquet type to parquet_schema_types() in R/hf_stage.R."
    ))
  }
  stats::setNames(out, s$name)
}

# "Schema" section of the dataset card: one table of (column, type, meaning) per
# parquet file and the layout of the per-star file. Types come from the staged
# files (`info`, `blob$types`); meanings from HF_COLUMN_MEANINGS only.
schema_card_lines <- function(info, stars, blob = NULL, meanings = HF_COLUMN_MEANINGS) {
  gaps <- schema_meaning_gaps(info, meanings)
  miss <- gaps[gaps$problem == "missing", , drop = FALSE]
  if (nrow(miss) > 0) {
    cli::cli_abort(c(
      "x" = "No meaning is written for column{?s} {.val {paste0(miss$table, '.', miss$column)}}.",
      "i" = "Add the missing meaning to HF_COLUMN_MEANINGS in R/hf_stage.R."
    ))
  }
  one_table <- function(tbl) {
    i <- info[[tbl]]
    c(sprintf("### `%s.parquet`", tbl), "",
      "| Column | Type | Meaning |", "|---|---|---|",
      sprintf("| `%s` | %s | %s |", i$columns, i$types, unname(meanings[[tbl]][i$columns])),
      "")
  }
  no_rows <- sum(stars$search_status %in% "no_good_rows")
  bin <- if (is.null(blob)) {
    character()
  } else {
    cols <- blob$columns
    c(sprintf("### `%s`", blob$file), "",
      sprintf(paste0("Not a parquet file itself: each star is its own zstd-compressed parquet file ",
                     "with the columns %s (same meaning as in `cadences.parquet`), laid end to end ",
                     "in ascending `tic_id` order. In `stars.parquet`, `cad_offset`, `cad_bytes` and ",
                     "`cad_rows` give a star's byte range and row count; the %s stars with ",
                     "`search_status` `no_good_rows` have no range (those three columns are empty). ",
                     "Rows within a star are ordered by `time`."),
              paste(sprintf("`%s`", cols), collapse = ", "),
              format(no_rows, big.mark = ",", scientific = FALSE, trim = TRUE)),
      "",
      "| Column | Type | Meaning |", "|---|---|---|",
      sprintf("| `%s` | %s | %s |", cols, unname(blob$types[cols]),
              unname(meanings$cadences[cols])),
      "")
  }
  c("## Schema", "",
    paste0("Column types are read from the files in this repository, not typed by hand. ",
           "Times are BTJD (BJD - 2457000, days). \"Empty\" means a missing value."),
    "",
    unlist(lapply(intersect(c(HF_SMALL_TABLES, "cadences", "cadences_10min"), names(info)), one_table),
           use.names = FALSE),
    bin)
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
# `small_tables`, `extra_bins` and `slice_note` serve a slice with no search
# (plans/0019): the tables staged besides the cadences, further bin widths in
# minutes (files cadences_<m>min.parquet, columns as cadences_10min), and a
# paragraph that replaces the prototype's opening one. Defaults = the prototype.
build_dataset_card <- function(info, stars, repo, sector, bin_minutes,
                               row_group, dropped, blob = NULL,
                               small_tables = HF_SMALL_TABLES,
                               extra_bins = integer(), slice_note = NULL) {
  n <- function(x) format(x, big.mark = ",", scientific = FALSE, trim = TRUE)
  meaning <- c(
    stars = "one row per sampled star: TIC id, TESS magnitude, radius, temperature, camera, CCD, position, search status, noise level, best signal-to-noise ratio (SNR), number of signals",
    signals = "one row per star and BLS peak (top peaks of the box least squares search): period, mid-transit time, duration, depth, SNR, power, odd and even depths",
    events = "one row per single transit of a signal: time, depth, points in transit, SNR",
    manifest = "one row per sampled star: download and parse status, rows read and kept, timings",
    calibration = "positive and negative controls and injection-recovery trials (synthetic transits added to real light curves)",
    threshold = "summary of the best SNR found in inverted (flipped) light curves, where any dip is noise",
    quality_bits = "rows per star, orbit and QUALITY flag bit (counts only; bit meanings are not stated)",
    controls = "positive control: one row per star with a published signal (not in the sample): the published claim, the verdict, the reported signal against the noise cutoff, and the implied radius",
    control_signals = "the control stars' top BLS peaks, same columns as `signals`",
    control_events = "single transits of each control star's reported signal, with the distance to the nearest segment edge",
    control_cadences = "the control stars' light curves as the search used them (per-segment normalised, edges trimmed)",
    cadences = "full-resolution light curves of the stars with usable rows (200 s cadence), sorted by tic_id then time",
    cadences_10min = sprintf("the same light curves averaged into %s-minute bins (n_points = cadences averaged), same ordering",
                             bin_minutes)
  )
  extra_stems <- if (length(extra_bins) > 0) sprintf("cadences_%dmin", as.integer(extra_bins)) else character()
  for (j in seq_along(extra_stems)) {
    meaning[[extra_stems[j]]] <- sprintf(
      "the same light curves averaged into %d-minute bins, columns as `cadences_10min.parquet`", as.integer(extra_bins[j]))
  }
  stems <- c(small_tables, "cadences", "cadences_10min", extra_stems)
  table_rows <- vapply(stems, function(s) {
    i <- info[[s]]
    sprintf("| `%s.parquet` | %s | %s | %s |", s, n(i$rows), n(i$row_groups), meaning[[s]])
  }, character(1))
  # the schema tables list the files that have a column-meaning list
  info_schema <- info[setdiff(names(info), extra_stems)]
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
    if (is.null(slice_note)) {
      sprintf(paste0("**This is a prototype.** It is a random sample of %s stars from TESS ",
                     "(Transiting Exoplanet Survey Satellite) Sector %s, taken from the Quick-Look ",
                     "Pipeline (QLP) full-frame-image light curves, run through a transit search to test ",
                     "how a whole sector's results can be hosted and read. It makes no claim of planet ",
                     "detections: the search peaks (`signals`) are candidates from an automated search ",
                     "and are not vetted. The `threshold` and `calibration` tables show how noisy that ",
                     "search is."), n(nrow(stars)), sector)
    } else {
      slice_note
    },
    "",
    "## What is in it",
    "",
    if (is.null(slice_note)) {
      sprintf(paste0("Only cadences with `QUALITY == 0` and finite time, flux and flux error are kept. ",
                     "%s of the %s stars were searched; %s had no usable rows and appear in `stars` and ",
                     "`manifest` only. Flux is the detrended `DET_FLUX` column, not normalised. ",
                     "Row groups are %s rows, zstd-compressed, so a reader can fetch one star's rows ",
                     "without the whole file."),
              n(searched), n(nrow(stars)), n(no_rows), n(row_group))
    } else {
      sprintf(paste0("Only cadences with `QUALITY == 0` and finite time, flux and flux error are kept. ",
                     "%s of the %s stars have such rows; %s had none and appear in `stars` and ",
                     "`manifest` only. Flux is the detrended flux column of the QLP file, not normalised. ",
                     "Row groups are %s rows, zstd-compressed, so a reader can fetch one star's rows ",
                     "without the whole file."),
              n(nrow(stars) - no_rows), n(nrow(stars)), n(no_rows), n(row_group))
    },
    "",
    "| File | Rows | Row groups | Meaning |",
    "|---|---|---|---|",
    table_rows,
    "",
    if (all(HF_CONTROL_TABLES %in% small_tables)) {
      c(paste0("The `controls`, `control_signals`, `control_events` and `control_cadences` tables are a ",
               "positive control: stars with a signal published elsewhere, searched with the same ",
               "settings as the sample but kept out of it, out of the noise threshold and out of the ",
               "calibration. The published values in `controls` were typed by hand from the source ",
               "named in `source_url`; a match of period is not a vetting of the signal."),
        "")
    },
    drop_line,
    "`MANIFEST.csv` lists each file with its bytes, rows, row groups, SHA-256 and the sum of each numeric column (`col_sums`).",
    "",
    schema_card_lines(info_schema, stars, blob),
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
#
# For a slice with no search (plans/0019): `small_tables` names the tables staged
# besides the cadences (default HF_SMALL_TABLES), `extra_bin_minutes` further bin
# widths (files cadences_<m>min.parquet), and `slice_note` is the card's opening
# paragraph. The defaults stage exactly what the prototype staged.
stage_hf <- function(input_dir, out_dir, repo, sector, bin_minutes = 10,
                     row_group = 98304L, star_columns = STAR_BLOB_COLUMNS,
                     small_tables = HF_SMALL_TABLES, extra_bin_minutes = integer(),
                     slice_note = NULL) {
  t0 <- proc.time()[["elapsed"]]
  dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)
  extra_stems <- if (length(extra_bin_minutes) > 0) {
    sprintf("cadences_%dmin", as.integer(extra_bin_minutes))
  } else {
    character()
  }
  if (!"stars" %in% small_tables) {
    cli::cli_abort("{.arg small_tables} must include {.val stars}: it carries the per-star index.")
  }
  stems <- c(small_tables, "cadences", "cadences_10min", extra_stems)
  # Check inputs before clearing the old stage, so a bad input_dir leaves it intact.
  need <- file.path(input_dir, paste0(c(small_tables, "cadences"), ".parquet"))
  if (!all(file.exists(need))) {
    cli::cli_abort(c("x" = "Missing input parquet in {.path {input_dir}}.",
                     "i" = "Missing: {basename(need[!file.exists(need)])}"))
  }
  unlink(file.path(out_dir, c(paste0(stems, ".parquet"), STAR_BLOB_NAME,
                              "README.md", "MANIFEST.csv")))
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
               types = star_blob_types(blob_file, star_index),
               seconds = proc.time()[["elapsed"]] - t_blob)

  dropped <- character()
  for (t in small_tables) {
    d <- drop_private_columns(as.data.frame(
      nanoparquet::read_parquet(file.path(input_dir, paste0(t, ".parquet")))))
    dropped <- c(dropped, if (length(d$dropped) > 0) paste0(t, ".", d$dropped))
    if (t == "stars") d$data <- add_star_index(d$data, star_index)
    write_parquet_ordered(d$data, file.path(out_dir, paste0(t, ".parquet")),
                          row_group_size = row_group, types = WHOLE_NUMBER_TYPES)
  }

  write_parquet_ordered(cad_in, file.path(out_dir, "cadences.parquet"),
                        "tic_id, time", row_group, types = WHOLE_NUMBER_TYPES)
  cad <- as.data.frame(nanoparquet::read_parquet(cad_in))
  b <- bin_cadences(cad, bin_minutes)
  write_parquet_ordered(b, file.path(out_dir, "cadences_10min.parquet"),
                        "tic_id, time", row_group, types = WHOLE_NUMBER_TYPES)
  for (j in seq_along(extra_stems)) {
    bx <- bin_cadences(cad, extra_bin_minutes[j])
    write_parquet_ordered(bx, file.path(out_dir, paste0(extra_stems[j], ".parquet")),
                          "tic_id, time", row_group, types = WHOLE_NUMBER_TYPES)
  }
  rm(cad)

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
                                dropped, blob, small_tables = small_tables,
                                extra_bins = extra_bin_minutes, slice_note = slice_note), card)
  assert_clean_text_file(card)

  manifest <- build_hf_manifest(out_dir)
  write_hf_manifest(manifest, file.path(out_dir, "MANIFEST.csv"))
  assert_clean_text_file(file.path(out_dir, "MANIFEST.csv"))
  list(manifest = manifest, dropped = dropped, bytes_in = bytes_in, blob = blob,
       seconds = proc.time()[["elapsed"]] - t0)
}
