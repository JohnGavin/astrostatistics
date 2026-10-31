# Storage measurements (stage 1c, plan step 7). Local files only; nothing is
# uploaded. DuckDB writes the measurement parquet because it lets us fix the
# row-group size, the compression and the row order explicitly.

# Bin every star's cadences to `minutes`. Output columns: tic_id, time, flux,
# flux_err, n_points (cadences averaged). Flux is NOT normalised, so units
# match the full-cadence table. Sorted by tic_id, time.
bin_cadences <- function(cadences, minutes) {
  parts <- split(cadences, cadences$tic_id)
  out <- lapply(parts, function(d) {
    d <- d[order(d$time), , drop = FALSE]
    b <- bin_lightcurve(d$time, d$flux, d$flux_err, width = minutes / 1440)
    tibble::tibble(tic_id = d$tic_id[1], time = b$time, flux = b$flux,
                   flux_err = b$err, n_points = b$n)
  })
  res <- dplyr::bind_rows(out)
  res[order(res$tic_id, res$time), , drop = FALSE]
}

# Write `source` (a data frame, or a path to a parquet file) to `out` with an
# explicit row-group size, compression and ORDER BY clause ("" = keep order,
# "random()" = shuffle, seeded with `seed`). `types`: a named character vector
# column -> SQL type (WHOLE_NUMBER_TYPES for the hosted files); the columns of
# `source` it names are cast (a value that does not fit stops the write), NULL =
# keep every type. Returns the file size in bytes.
write_parquet_ordered <- function(source, out, order_by = "", row_group_size,
                                  compression = "zstd", seed = 1L, types = NULL) {
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  if (is.data.frame(source)) {
    duckdb::duckdb_register(con, "src", source)
    from <- "src"
  } else {
    from <- sprintf("read_parquet('%s')", source)
  }
  DBI::dbExecute(con, sprintf("SELECT setseed(%f)", (seed %% 1000) / 1000))
  DBI::dbExecute(con, "SET threads TO 1") # keeps ORDER BY random() reproducible
  ord <- if (nzchar(order_by)) paste("ORDER BY", order_by) else ""
  select <- "*"
  if (!is.null(types)) {
    cols <- DBI::dbGetQuery(con, sprintf("DESCRIBE SELECT * FROM %s", from))$column_name
    select <- typed_select_list(cols, types)
  }
  DBI::dbExecute(con, sprintf(
    "COPY (SELECT %s FROM %s %s) TO '%s' (FORMAT parquet, ROW_GROUP_SIZE %d, COMPRESSION %s)",
    select, from, ord, out, as.integer(row_group_size), compression
  ))
  as.numeric(file.size(out))
}

# Per row group of a parquet file: id, rows, min and max of `tic_id`, and the
# compressed bytes of the whole row group (all columns).
parquet_row_groups <- function(path) {
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  m <- DBI::dbGetQuery(con, sprintf(
    "SELECT row_group_id, row_group_num_rows, path_in_schema,
            stats_min_value, stats_max_value, total_compressed_size
     FROM parquet_metadata('%s')", path))
  key <- m[m$path_in_schema == "tic_id", ]
  bytes <- tapply(m$total_compressed_size, m$row_group_id, sum)
  data.frame(
    row_group_id = key$row_group_id, rows = key$row_group_num_rows,
    min_tic = as.numeric(key$stats_min_value),
    max_tic = as.numeric(key$stats_max_value),
    bytes = as.numeric(bytes[as.character(key$row_group_id)])
  )
}

# How many row groups (and compressed bytes) a reader must fetch for one star,
# going by the min/max statistics alone: a group is skipped when the star's id
# lies outside [min, max]. This is what a range-reading client can skip.
row_groups_touched <- function(path, tic_id) {
  g <- parquet_row_groups(path)
  hit <- g$min_tic <= tic_id & tic_id <= g$max_tic
  list(row_groups_total = nrow(g), row_groups_touched = sum(hit),
       bytes_touched = sum(g$bytes[hit]), bytes_rowgroups_total = sum(g$bytes),
       bytes_file = as.numeric(file.size(path)))
}

# Median seconds of `n` timed runs of expr_fn(); each run gets a fresh
# in-memory DuckDB connection (so no cached metadata) and the OS file cache is
# warm after the first run, which is stated in the results, not hidden.
median_query_seconds <- function(sql, n = 5L) {
  secs <- vapply(seq_len(n), function(i) {
    con <- DBI::dbConnect(duckdb::duckdb())
    on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
    t0 <- proc.time()[["elapsed"]]
    res <- DBI::dbGetQuery(con, sql)
    stopifnot(nrow(res) >= 1L)
    proc.time()[["elapsed"]] - t0
  }, numeric(1))
  list(median = stats::median(secs), min = min(secs), max = max(secs))
}
