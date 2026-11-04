# Shard-streamed run of a whole detector (plans/0020-shard-stream.md, ISSUES #7).
# A shard is a run of consecutive tic_ids (default 250 stars). One shard = one
# targets branch: fetch each star, reduce, write the shard's four files, verify
# them, record a marker. Files are staged in the HOSTED layout
#   <stage>/<layer>/shard-NNNNN.<ext>      layers: SHARD_LAYERS
# and a separate process (scripts/upload_shards.R, R/shard_upload.R) uploads them
# in batches and deletes them after the Hub's listing confirms size and checksum.
# The targets store holds only the small tables a branch returns.
# No function here reads CONFIG; settings arrive as arguments. No network access
# except through the `fetch_fn` the caller supplies.

# layer -> file extension. The folder name is the layer name.
SHARD_LAYERS <- c(cadences = "parquet", cadences_10min = "parquet",
                  cadences_30min = "parquet", by_star = "bin")
SHARD_BIN_MINUTES <- c(cadences_10min = 10, cadences_30min = 30)
# stars table: the shard of the star is a small integer; same types as the hosted tables
SHARD_TYPES <- c(WHOLE_NUMBER_TYPES, shard = "INTEGER", n_stars = "INTEGER", n_rows = "BIGINT")

shard_name <- function(id) sprintf("shard-%05d", as.integer(id))

# Hosted path of one shard file, relative to the prefix: "cadences/shard-00007.parquet".
shard_file_path <- function(layer, id) {
  paste0(layer, "/", shard_name(id), ".", SHARD_LAYERS[[layer]])
}

# The state folders of a run: `work` (partial shards), `stage` (finished, not yet
# uploaded; hosted layout), `state` (markers and the small tables), `batch`.
shard_dirs <- function(root) {
  d <- list(root = root, work = file.path(root, "work"), stage = file.path(root, "stage"),
            state = file.path(root, "state"), batch = file.path(root, "batch"),
            final = file.path(root, "final"))
  for (p in d[-1]) dir.create(p, showWarnings = FALSE, recursive = TRUE)
  d
}

# One row per shard: shard number, first and last tic_id, number of stars.
# Stars are sorted by tic_id and cut into runs of `shard_size`.
shard_plan <- function(tic_ids, shard_size) {
  if (length(shard_size) != 1L || !is.finite(shard_size) || shard_size < 1 || shard_size != trunc(shard_size)) {
    cli::cli_abort("{.arg shard_size} must be one whole number of at least 1.")
  }
  if (anyNA(tic_ids) || anyDuplicated(tic_ids) > 0L || length(tic_ids) == 0L) {
    cli::cli_abort("{.arg tic_ids} must be a non-empty set of distinct, non-missing ids.")
  }
  ids <- sort(tic_ids)
  grp <- ceiling(seq_along(ids) / shard_size)
  tibble::tibble(
    shard = as.integer(sort(unique(grp))),
    tic_min = as.numeric(tapply(ids, grp, min)),
    tic_max = as.numeric(tapply(ids, grp, max)),
    n_stars = as.integer(tabulate(grp))
  )
}

# The branch inputs: a list with one element per shard, list(shard, tic_ids).
# `max_shards` (NA = all) keeps the first few, for a smoke run.
make_shard_jobs <- function(tic_ids, shard_size, max_shards = NA_integer_) {
  ids <- sort(tic_ids)
  plan <- shard_plan(ids, shard_size)
  if (!is.na(max_shards)) plan <- plan[seq_len(min(nrow(plan), max_shards)), , drop = FALSE]
  lapply(seq_len(nrow(plan)), function(i) {
    list(shard = plan$shard[i], tic_ids = ids[ids >= plan$tic_min[i] & ids <= plan$tic_max[i]])
  })
}

# ---- markers ---------------------------------------------------------------------

shard_marker_paths <- function(dirs, id) {
  nm <- shard_name(id)
  list(files = file.path(dirs$state, paste0(nm, "-files.csv")),
       tables = file.path(dirs$state, paste0(nm, "-tables.rds")),
       uploaded = file.path(dirs$state, paste0(nm, "-uploaded.txt")))
}

shard_is_uploaded <- function(dirs, id) file.exists(shard_marker_paths(dirs, id)$uploaded)

# TRUE when the shard's files.csv exists and every file it lists is present with
# the recorded size (or the shard is recorded as uploaded, its files deleted).
shard_is_done <- function(dirs, id) {
  m <- shard_marker_paths(dirs, id)
  if (!file.exists(m$files) || !file.exists(m$tables)) return(FALSE)
  if (file.exists(m$uploaded)) return(TRUE)
  f <- utils::read.csv(m$files, stringsAsFactors = FALSE)
  p <- file.path(dirs$stage, f$file)
  all(file.exists(p)) && all(as.numeric(file.size(p)) == f$bytes)
}

# The small result of a finished shard (what its branch returned).
shard_read_done <- function(dirs, id) {
  if (!shard_is_done(dirs, id)) return(NULL)
  readRDS(shard_marker_paths(dirs, id)$tables)
}

# ---- one shard ---------------------------------------------------------------------

# Combine the per-star fetch results of one shard into its small tables. `res` is
# a list of fetch results (manifest, cadences, quality_bits; a failed star has NULL
# cadences). `positions` has tic_id, ra, dec (the detector's stars).
shard_tables <- function(res, positions) {
  manifest <- dplyr::bind_rows(lapply(res, `[[`, "manifest"))
  cad <- dplyr::bind_rows(lapply(res, `[[`, "cadences"))
  if (nrow(cad) > 0L) cad <- cad[order(cad$tic_id, cad$time), , drop = FALSE]
  bits <- dplyr::bind_rows(lapply(res, `[[`, "quality_bits"))
  hosted <- manifest[, setdiff(names(manifest), c("sector", "flux_column"))]
  list(
    manifest = manifest, cadences = cad, quality_bits = bits,
    stars = build_slice_stars(hosted, positions)
  )
}

# Write one shard's four files into `out` (hosted layout below it), read each back
# against the in-memory table, and return the file table (layer, file, bytes, rows,
# sha256) and the index (tic_id, cad_offset, cad_bytes, cad_rows). Writes nothing
# for a shard with no cadence rows (the file table is then empty).
shard_write_files <- function(cadences, id, out, row_group, star_columns, bin_columns = SHARD_BIN_MINUTES) {
  if (nrow(cadences) == 0L) {
    return(list(files = shard_files_table(), index = star_index_empty()))
  }
  path <- function(layer) {
    p <- file.path(out, shard_file_path(layer, id))
    dir.create(dirname(p), showWarnings = FALSE, recursive = TRUE)
    p
  }
  write_one <- function(df, layer) {
    write_parquet_ordered(df, path(layer), "tic_id, time", row_group, types = SHARD_TYPES)
  }
  write_one(cadences, "cadences")
  for (layer in names(bin_columns)) {
    write_one(bin_cadences(cadences, bin_columns[[layer]]), layer)
  }
  cad_path <- path("cadences")
  idx <- build_star_blob(cad_path, path("by_star"), columns = star_columns)
  chk <- verify_star_blob(path("by_star"), idx, cad_path, columns = star_columns)
  if (!identical(chk$status, "PASS")) {
    cli::cli_abort(c("x" = "Shard {id}: the per-star file does not read back to its cadences.",
                     "i" = "{nrow(chk$bad)} star{?s} differ; first: {chk$bad$reason[1]}"))
  }
  # read back: row counts and the sums of the numeric columns of the full file
  info <- parquet_info(cad_path)
  if (!identical(info$rows, as.numeric(nrow(cadences)))) {
    cli::cli_abort("Shard {id}: cadences file holds {info$rows} rows, expected {nrow(cadences)}.")
  }
  for (col in intersect(c("time", "flux", "flux_err"), names(info$col_sums))) {
    want <- sum(cadences[[col]][is.finite(cadences[[col]])])
    if (!isTRUE(all.equal(unname(info$col_sums[[col]]), want, tolerance = 1e-9))) {
      cli::cli_abort("Shard {id}: the sum of {.field {col}} read back differs from the written table.")
    }
  }
  for (layer in names(bin_columns)) {
    b <- bin_cadences(cadences, bin_columns[[layer]])
    n <- parquet_info(path(layer))$rows
    if (!identical(n, as.numeric(nrow(b)))) {
      cli::cli_abort("Shard {id}: {layer} holds {n} rows, expected {nrow(b)}.")
    }
  }
  layers <- names(SHARD_LAYERS)
  rows <- c(cadences = nrow(cadences),
            cadences_10min = parquet_info(path("cadences_10min"))$rows,
            cadences_30min = parquet_info(path("cadences_30min"))$rows,
            by_star = sum(idx$cad_rows))
  files <- shard_files_table(
    layer = layers, file = vapply(layers, shard_file_path, character(1), id = id),
    bytes = vapply(layers, function(l) as.numeric(file.size(path(l))), numeric(1)),
    rows = as.numeric(rows[layers]),
    sha256 = vapply(layers, function(l) file_sha256(path(l)), character(1))
  )
  list(files = files, index = idx)
}

shard_files_table <- function(layer = character(), file = character(), bytes = numeric(),
                              rows = numeric(), sha256 = character()) {
  data.frame(layer = layer, file = file, bytes = bytes, rows = rows, sha256 = sha256,
             stringsAsFactors = FALSE, row.names = NULL)
}

star_index_empty <- function() {
  data.frame(tic_id = numeric(), cad_offset = numeric(), cad_bytes = numeric(), cad_rows = numeric())
}

# One shard, end to end. Returns the small result list (stars, manifest,
# quality_bits, files, summary). A shard that is already done (marker, files) is
# not fetched again. `fetch_fn(tic_id)` is fetch_reduce_sector() in the pipeline
# and a fake in tests. The final move of the files and the marker are the last steps,
# so a kill at any earlier point leaves no marker and the next call rebuilds the shard.
process_shard <- function(job, fetch_fn, positions, dirs, row_group, star_columns,
                          now = Sys.time) {
  id <- job$shard
  done <- shard_read_done(dirs, id)
  if (!is.null(done)) {
    return(done)
  }
  m <- shard_marker_paths(dirs, id)
  unlink(c(m$files, m$tables, m$uploaded)) # a stale marker whose files are gone
  work <- file.path(dirs$work, shard_name(id))
  unlink(work, recursive = TRUE)
  dir.create(work, recursive = TRUE)
  on.exit(unlink(work, recursive = TRUE), add = TRUE)
  t0 <- proc.time()[["elapsed"]]
  res <- lapply(job$tic_ids, function(t) {
    r <- fetch_fn(t)
    list(manifest = r$manifest, cadences = r$cadences, quality_bits = r$quality_bits)
  })
  t_fetch <- proc.time()[["elapsed"]] - t0
  tabs <- shard_tables(res, positions)
  rm(res)
  t1 <- proc.time()[["elapsed"]]
  written <- shard_write_files(tabs$cadences, id, work, row_group, star_columns)
  t_write <- proc.time()[["elapsed"]] - t1
  stars <- add_star_index(tabs$stars, written$index)
  stars$shard <- as.integer(id)
  if (!setequal(stars$tic_id, job$tic_ids) || anyDuplicated(stars$tic_id) > 0L) {
    cli::cli_abort("Shard {id}: the stars table does not hold each of its {length(job$tic_ids)} stars once.")
  }
  usable <- sum(!is.na(stars$cad_rows) & stars$cad_rows > 0)
  man <- tabs$manifest
  summary <- tibble::tibble(
    shard = as.integer(id), tic_min = min(job$tic_ids), tic_max = max(job$tic_ids),
    n_stars = length(job$tic_ids), n_ok = sum(man$status == "ok"), n_usable = usable,
    rows_kept = sum(man$rows_kept, na.rm = TRUE), bytes = sum(written$files$bytes),
    fetch_seconds = t_fetch, write_seconds = t_write,
    manifest_seconds = sum(man$seconds, na.rm = TRUE),
    download_seconds = sum(man$download_seconds, na.rm = TRUE),
    finished_utc = format(now(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  )
  result <- list(
    stars = stars, manifest = man, quality_bits = tabs$quality_bits,
    files = written$files, summary = summary
  )
  # move into the stage tree, then the markers (files.csv last)
  for (f in written$files$file) {
    to <- file.path(dirs$stage, f)
    dir.create(dirname(to), showWarnings = FALSE, recursive = TRUE)
    if (!file.rename(file.path(work, f), to)) {
      cli::cli_abort("Shard {id}: could not move {.file {f}} into the stage folder.")
    }
  }
  saveRDS(result, m$tables)
  tmp <- paste0(m$files, ".tmp")
  utils::write.csv(written$files, tmp, row.names = FALSE)
  file.rename(tmp, m$files)
  result
}

# ---- the detector's tables, from the shard results ------------------------------------

# Bind the shard results into the detector's tables.
shard_bind <- function(results) {
  list(
    stars = dplyr::bind_rows(lapply(results, `[[`, "stars")),
    manifest = dplyr::bind_rows(lapply(results, `[[`, "manifest")),
    quality_bits = dplyr::bind_rows(lapply(results, `[[`, "quality_bits")),
    files = dplyr::bind_rows(lapply(results, `[[`, "files")),
    summary = dplyr::bind_rows(lapply(results, `[[`, "summary"))
  )
}

# Fails (cli_abort) unless every expected star is in the stars and manifest tables
# exactly once.
check_shard_integrity <- function(expected_ids, tables) {
  for (nm in c("stars", "manifest")) {
    x <- tables[[nm]]$tic_id
    if (!setequal(x, expected_ids) || anyDuplicated(x) > 0L) {
      cli::cli_abort("The {nm} table does not hold each of the {length(expected_ids)} stars exactly once.")
    }
  }
  TRUE
}

# The lean one-row-per-shard table: range, counts, and per-layer bytes and sha256.
shards_table <- function(tables) {
  s <- tables$summary
  f <- tables$files
  out <- as.data.frame(s[, c("shard", "tic_min", "tic_max", "n_stars", "n_usable", "rows_kept")])
  names(out)[names(out) == "rows_kept"] <- "n_rows"
  if (nrow(f) > 0L) {
    f$shard <- as.integer(sub("^.*shard-([0-9]+)\\..*$", "\\1", f$file))
    for (layer in names(SHARD_LAYERS)) {
      g <- f[f$layer == layer, , drop = FALSE]
      out[[paste0("bytes_", layer)]] <- g$bytes[match(out$shard, g$shard)]
      out[[paste0("sha256_", layer)]] <- g$sha256[match(out$shard, g$shard)]
    }
  }
  tibble::as_tibble(out[order(out$shard), , drop = FALSE])
}

SHARD_EXTRA_MEANINGS <- list(
  stars = c(shard = "number of the shard (a run of consecutive tic_id values) that holds the star's rows; the star's file is `by_star/shard-<shard>.bin` at `cad_offset`"),
  star_index = c(
    tic_id = "TESS Input Catalog (TIC) identifier of the star",
    shard = "shard number: the star's rows are in `cadences/shard-<shard>.parquet` and its own file in `by_star/shard-<shard>.bin`",
    cad_offset = "byte position where the star's file starts inside its shard's `.bin` (empty when it has none)",
    cad_bytes = "length in bytes of the star's file (empty when it has none)",
    cad_rows = "number of rows in the star's file (empty when it has none)"
  ),
  shards = c(
    shard = "shard number, 1 to the last shard; file names carry it zero-padded to 5 digits",
    tic_min = "smallest tic_id in the shard",
    tic_max = "largest tic_id in the shard",
    n_stars = "stars in the shard (with or without usable rows)",
    n_usable = "stars in the shard with at least one usable row",
    n_rows = "rows kept for the shard's stars (rows of its cadences file)"
  )
)

# Write the detector's top-level hosted files into `out`: stars (with the index),
# star_index (lean), manifest, quality_bits, shards, README.md and MANIFEST.csv.
# Returns the manifest data frame. `tables` = shard_bind(); `info_note` is the
# card's opening paragraph; every number in the card comes from the files.
shard_write_top_level <- function(tables, out, repo, prefix, sector, shard_size, row_group,
                                  note, bins = SHARD_BIN_MINUTES) {
  dir.create(out, showWarnings = FALSE, recursive = TRUE)
  stars <- tables$stars
  drop <- drop_private_columns(as.data.frame(stars))
  stars <- tibble::as_tibble(drop$data)
  manifest <- tables$manifest[, setdiff(names(tables$manifest), c("sector", "flux_column"))]
  put <- function(df, name) {
    write_parquet_ordered(as.data.frame(df), file.path(out, paste0(name, ".parquet")),
                          "", row_group, types = SHARD_TYPES)
  }
  stars <- stars[order(stars$tic_id), , drop = FALSE]
  put(stars, "stars")
  put(stars[, c("tic_id", "shard", "cad_offset", "cad_bytes", "cad_rows")], "star_index")
  put(manifest[order(manifest$tic_id), , drop = FALSE], "manifest")
  put(tables$quality_bits, "quality_bits")
  put(shards_table(tables), "shards")
  stems <- c("stars", "star_index", "manifest", "quality_bits", "shards")
  hits <- do.call(rbind, lapply(paste0(stems, ".parquet"), function(f) {
    h <- scan_parquet_private(file.path(out, f))
    if (nrow(h) > 0) cbind(file = f, h)
  }))
  if (!is.null(hits) && nrow(hits) > 0) {
    print(hits)
    cli::cli_abort("A top-level table holds a local path, user name or email.")
  }
  info <- stats::setNames(lapply(stems, function(s) parquet_info(file.path(out, paste0(s, ".parquet")))), stems)
  card <- file.path(out, "README.md")
  writeLines(shard_card_lines(info, tables, repo, prefix, sector, shard_size, row_group, note, bins), card)
  assert_clean_text_file(card)
  m <- shard_top_manifest(out)
  write_hf_manifest(m, file.path(out, "MANIFEST.csv"))
  assert_clean_text_file(file.path(out, "MANIFEST.csv"))
  m
}

shard_top_manifest <- function(dir) {
  files <- sort(setdiff(list.files(dir), "MANIFEST.csv"))
  do.call(rbind, lapply(files, function(f) {
    p <- file.path(dir, f)
    info <- if (grepl("\\.parquet$", f)) parquet_info(p) else NULL
    data.frame(file = f, bytes = as.numeric(file.size(p)),
               rows = if (is.null(info)) NA_real_ else info$rows,
               row_groups = if (is.null(info)) NA_real_ else info$row_groups,
               sha256 = file_sha256(p),
               col_sums = if (is.null(info)) NA_character_ else format_col_sums(info$col_sums),
               stringsAsFactors = FALSE)
  }))
}

shard_card_lines <- function(info, tables, repo, prefix, sector, shard_size, row_group, note, bins) {
  n <- function(x) format(x, big.mark = ",", scientific = FALSE, trim = TRUE)
  st <- tables$stars
  nshard <- nrow(tables$summary)
  meanings <- list(
    stars = c(HF_COLUMN_MEANINGS$stars, SHARD_EXTRA_MEANINGS$stars),
    star_index = SHARD_EXTRA_MEANINGS$star_index,
    manifest = HF_COLUMN_MEANINGS$manifest,
    quality_bits = HF_COLUMN_MEANINGS$quality_bits,
    shards = c(SHARD_EXTRA_MEANINGS$shards,
               stats::setNames(rep("bytes of the shard's file in that layer", length(SHARD_LAYERS)),
                               paste0("bytes_", names(SHARD_LAYERS))),
               stats::setNames(rep("SHA-256 of the shard's file in that layer", length(SHARD_LAYERS)),
                               paste0("sha256_", names(SHARD_LAYERS))))
  )
  table_section <- function(tbl) {
    i <- info[[tbl]]
    mean <- unname(meanings[[tbl]][i$columns])
    mean[is.na(mean)] <- "(see the layout above)"
    c(sprintf("### `%s.parquet`", tbl), "", "| Column | Type | Meaning |", "|---|---|---|",
      sprintf("| `%s` | %s | %s |", i$columns, i$types, mean), "")
  }
  lay <- function(layer) {
    switch(layer,
      cadences = "full-resolution light curves (200 s cadence) of the shard's stars with usable rows, columns `tic_id`, `time`, `flux`, `flux_err`, `quality`, sorted by `tic_id`, `time`",
      cadences_10min = "the same light curves averaged into 10-minute bins (`tic_id`, `time`, `flux`, `flux_err`, `n_points`)",
      cadences_30min = "the same light curves averaged into 30-minute bins (same columns)",
      by_star = "each star's rows as its own small zstd parquet file (columns `time`, `flux`, `flux_err`), laid end to end in `tic_id` order; a star's byte range is `cad_offset`, `cad_bytes` in `star_index.parquet`")
  }
  base <- paste0("hf://datasets/", repo, "/", prefix)
  mid <- sort(st$tic_id[!is.na(st$cad_rows) & st$cad_rows > 0])
  mid <- mid[ceiling(length(mid) / 2)]
  mid_shard <- st$shard[st$tic_id == mid]
  c(
    "---", "pretty_name: TESS QLP Sector 98, one detector, in shards", "tags:", "  - astronomy", "  - tess",
    "  - light-curves", "  - prototype", "---", "",
    sprintf("# TESS QLP Sector %s, one detector, in %s shards", sector, n(nshard)), "",
    note, "",
    "## Layout", "",
    sprintf(paste0("The detector's %s stars are sorted by `tic_id` and cut into %s shards of up to %s stars. ",
                   "Every shard has one file in each of four folders, named `shard-NNNNN` (5 digits):"),
            n(nrow(st)), n(nshard), n(shard_size)),
    "", "| Folder | Contents |", "|---|---|",
    sprintf("| `%s/` | %s |", names(SHARD_LAYERS), vapply(names(SHARD_LAYERS), lay, character(1))), "",
    paste0("Top-level tables: `stars.parquet` (one row per star, with `shard`, `cad_offset`, `cad_bytes`, `cad_rows`), ",
           "`star_index.parquet` (just those index columns, the smallest file a reader needs), `manifest.parquet`, ",
           "`quality_bits.parquet` and `shards.parquet` (one row per shard: `tic_id` range, counts, bytes and SHA-256 of its files). ",
           "Only cadences with `QUALITY == 0` and finite time, flux and flux error are kept; flux is the detrended flux column of ",
           "the QLP file, not normalised. No transit search was run. Row groups are ", n(row_group), " rows, zstd-compressed. ",
           "`MANIFEST.csv` lists the top-level files with bytes, rows, SHA-256 and column sums; `shards.parquet` carries the same ",
           "for the shard files."), "",
    "| File | Rows | Row groups |", "|---|---|---|",
    sprintf("| `%s.parquet` | %s | %s |", names(info), vapply(info, function(i) n(i$rows), character(1)),
            vapply(info, function(i) n(i$row_groups), character(1))), "",
    "## Schema", "",
    "Column types are read from the files in this repository. Times are BTJD (BJD - 2457000, days). \"Empty\" means a missing value.", "",
    unlist(lapply(names(info), table_section), use.names = FALSE),
    "## Read one star", "",
    "Take the star's row from `star_index.parquet` (or `stars.parquet`), then ONE Range request:", "",
    "```",
    sprintf("GET %s/by_star/shard-%05d.bin", base, mid_shard),
    "Range: bytes=<cad_offset>-<cad_offset + cad_bytes - 1>",
    "```", "",
    "The returned bytes are one parquet file. Or query that star's one shard file with DuckDB:", "",
    "```sql", "-- DuckDB",
    sprintf("SELECT time, flux, flux_err FROM '%s/cadences/shard-%05d.parquet'", base, mid_shard),
    sprintf("WHERE tic_id = %.0f ORDER BY time;", mid), "```", "",
    "## Data origin and citation", "",
    sprintf("- QLP target list: https://archive.stsci.edu/hlsps/qlp/target_lists/s%04d.csv", as.integer(sector)),
    "- QLP light curves (MAST High Level Science Product): https://archive.stsci.edu/hlsp/qlp",
    "- Cite the QLP data as the MAST HLSP page asks: DOI 10.17909/t9-r086-e880 (https://doi.org/10.17909/t9-r086-e880).", "",
    "## License", "",
    paste0("The source light curves are public data from NASA's Mikulski Archive for Space Telescopes (MAST). ",
           "This derived prototype adds no restriction of its own; follow the citation request on the MAST page above."),
    ""
  )
}

# ---- reading across shards -----------------------------------------------------------

# The index of a sharded dataset under `base` (a folder, an https URL or
# hf://datasets/<repo>/<folder>): ONE GET of `file` (default the lean star_index.parquet),
# columns tic_id, shard, cad_offset, cad_bytes, cad_rows as numbers.
read_shard_index <- function(base, file = "star_index.parquet") {
  bytes <- hf_object_bytes(hf_object_url(base, file))
  p <- tempfile(fileext = ".parquet")
  on.exit(unlink(p), add = TRUE)
  writeBin(bytes, p)
  x <- as.data.frame(nanoparquet::read_parquet(p))
  need <- c("tic_id", "shard", "cad_offset", "cad_bytes", "cad_rows")
  absent <- setdiff(need, names(x))
  if (length(absent) > 0) {
    cli::cli_abort("The index {.file {file}} lacks column{?s} {.field {absent}}.")
  }
  x <- x[, need, drop = FALSE]
  x[] <- lapply(x, as.numeric)
  x
}

# One star's cadences (tic_id, time, flux, flux_err) from its shard's per-star file
# with one Range request. `index` as read_shard_index().
read_shard_star <- function(base, tic_id, index = read_shard_index(base), bin_minutes = NULL) {
  if (length(tic_id) != 1L || !is.finite(tic_id)) {
    cli::cli_abort(c("x" = "{.arg tic_id} must be one finite number.", "i" = "Got {.val {tic_id}}."))
  }
  ix <- index[index$tic_id == tic_id, , drop = FALSE]
  if (nrow(ix) != 1L) {
    cli::cli_abort(c("x" = "Star {.val {tic_id}} is in the index {nrow(ix)} times, not once."))
  }
  if (is.na(ix$cad_offset) || is.na(ix$cad_bytes)) {
    cli::cli_abort(c("x" = "Star {.val {tic_id}} has no per-star file (its offset or length is NA)."))
  }
  r <- hf_object_range(hf_object_url(base, shard_file_path("by_star", ix$shard)), ix$cad_offset, ix$cad_bytes)
  if (r$status != 206L) {
    cli::cli_abort(c("x" = "The range request answered {r$status}, expected 206."))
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

# Shard number whose tic_id range holds `tic_id` (NA when none does); `shards` has
# shard, tic_min, tic_max.
shard_of_star <- function(shards, tic_id) {
  hit <- shards$shard[shards$tic_min <= tic_id & tic_id <= shards$tic_max]
  if (length(hit) == 1L) as.integer(hit) else NA_integer_
}
