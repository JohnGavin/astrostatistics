# Read-back check of a hosted copy against the staged MANIFEST.csv. `base` is
# the hosted location (hf://datasets/<repo>, an https resolve URL, or a local
# directory, which is how the logic is tested offline). Three outcomes, never
# two: PASS, FAIL (a read succeeded and disagrees), INDETERMINATE (a read could
# not be made, so nothing can be said).

# Run fn(); return list(value =) or list(error = <message>). The caller
# classifies the message; nothing is swallowed.
hf_capture <- function(fn) {
  tryCatch(list(value = fn()),
           error = function(e) list(error = conditionMessage(e)))
}

# First line of an error message, cut to 120 characters, for the result table.
short_msg <- function(msg) substr(strsplit(msg, "\n", fixed = TRUE)[[1]][1], 1, 120)

# TRUE if the error means "could not reach / find the thing" rather than "the
# thing was read and is wrong".
hf_error_is_unreachable <- function(msg) {
  grepl(paste0("resolve|connect|timed? ?out|HTTP|SSL|network|No files found|",
               "does not exist|No such file|extension|download|install|40[0-9]|50[0-9]"),
        msg, ignore.case = TRUE)
}

# Compare one hosted parquet with its manifest row. Returns list(state, detail).
compare_hosted_file <- function(base, row, rel_tol = 1e-9) {
  got <- hf_capture(function() parquet_info(paste0(base, "/", row$file)))
  if (!is.null(got$error)) {
    state <- if (hf_error_is_unreachable(got$error)) "INDETERMINATE" else "FAIL"
    return(list(state = state, detail = paste("read failed:", short_msg(got$error))))
  }
  g <- got$value
  want <- parse_col_sums(row$col_sums)
  problems <- character()
  if (g$rows != row$rows) {
    problems <- c(problems, sprintf("rows %.0f, manifest %.0f", g$rows, row$rows))
  }
  if (g$row_groups != row$row_groups) {
    problems <- c(problems, sprintf("row groups %.0f, manifest %.0f", g$row_groups, row$row_groups))
  }
  if (!setequal(names(g$col_sums), names(want))) {
    problems <- c(problems, "numeric columns differ from the manifest")
  } else {
    for (n in names(want)) {
      diff <- abs(g$col_sums[[n]] - want[[n]])
      if (diff > rel_tol * max(1, abs(want[[n]]))) {
        problems <- c(problems, sprintf("sum of %s differs by %.3g", n, diff))
      }
    }
  }
  list(state = if (length(problems) == 0) "PASS" else "FAIL",
       detail = paste(problems, collapse = "; "))
}

# Text file (README, MANIFEST) must read back byte-identical to the staged one.
compare_hosted_text <- function(base, file, local_path) {
  got <- hf_capture(function() {
    con <- DBI::dbConnect(duckdb::duckdb())
    on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
    DBI::dbGetQuery(con, sprintf("SELECT content FROM read_text(%s)",
                                 sql_quote(paste0(base, "/", file))))$content
  })
  if (!is.null(got$error)) {
    state <- if (hf_error_is_unreachable(got$error)) "INDETERMINATE" else "FAIL"
    return(list(state = state, detail = paste("read failed:", short_msg(got$error))))
  }
  if (length(got$value) == 0) {
    # read_text() returns zero rows, not an error, when no file matches
    return(list(state = "INDETERMINATE", detail = "read failed: no such file hosted"))
  }
  want <- paste(readLines(local_path, warn = FALSE), collapse = "\n")
  same <- identical(trimws(got$value, "right"), trimws(want, "right"))
  list(state = if (same) "PASS" else "FAIL",
       detail = if (same) "" else "hosted text differs from the staged file")
}

# ---- the per-star file (cadences_by_star.bin) --------------------------------
# Transport. `base` is a local directory (offline tests), an https URL, or
# hf://datasets/<repo> (read as the https resolve URL). Network failures raise an
# R error whose message the caller classifies (INDETERMINATE); a read that
# succeeds and disagrees is a FAIL.

# The location of `file` under `base`.
hf_object_url <- function(base, file) {
  if (grepl("^hf://datasets/", base)) {
    # hf://datasets/<owner>/<name>[/<folder>]: the revision goes after the repo id,
    # before any folder (plans/0019: a slice lives in a folder of the repo)
    base <- sub("/+$", "", base)
    folder <- sub("^hf://datasets/[^/]+/[^/]+/?", "", base)
    repo <- sub("^hf://datasets/([^/]+/[^/]+).*$", "\\1", base)
    base <- paste0("https://huggingface.co/datasets/", repo, "/resolve/main",
                   if (nzchar(folder)) paste0("/", folder))
  }
  paste0(sub("/+$", "", base), "/", file)
}

# Header lines of the LAST response in a curl header dump (redirect hops dropped),
# as a named character vector with lower-case names.
hf_final_headers <- function(raw) {
  lines <- strsplit(if (is.raw(raw)) rawToChar(raw) else raw, "\r?\n")[[1]]
  starts <- grep("^HTTP/", lines)
  if (length(starts) > 0) lines <- lines[seq(max(starts), length(lines))]
  lines <- lines[grepl(":", lines, fixed = TRUE)]
  stats::setNames(trimws(sub("^[^:]*:", "", lines)), tolower(sub(":.*$", "", lines)))
}

# One HTTP request: list(status, headers, body). Redirects are followed (Hugging
# Face answers 302, then the CDN answers). A network failure is an error.
hf_http <- function(url, range = NULL, head = FALSE) {
  h <- curl::new_handle(followlocation = TRUE, connecttimeout = 30, timeout = 300, nobody = head)
  if (!is.null(range)) curl::handle_setheaders(h, Range = range)
  res <- curl::curl_fetch_memory(url, h)
  list(status = res$status_code, headers = hf_final_headers(res$headers), body = res$content)
}

# Size in bytes of the object at `url` (HEAD), or of a local file. An HTTP error
# status is raised as an error (it is not a statement about the file).
hf_object_size <- function(url) {
  if (!grepl("^https?://", url)) {
    if (!file.exists(url)) stop("No such file: ", basename(url), call. = FALSE)
    return(as.numeric(file.size(url)))
  }
  r <- hf_http(url, head = TRUE)
  if (r$status >= 400) stop("HTTP ", r$status, " on HEAD", call. = FALSE)
  # Only a plain digit string is a length; anything else is "no content-length"
  # (checked explicitly, so no coercion warning is needed or hidden).
  hdr <- unname(r$headers["content-length"]) # NA when the header is absent
  if (length(hdr) != 1L || !grepl("^[0-9]+$", trimws(hdr))) {
    stop("HTTP HEAD gave no content-length", call. = FALSE)
  }
  as.numeric(trimws(hdr))
}

# `length` bytes from `start` of the object at `url`: list(status, bytes). A local
# file reports status 206, as a range-capable server would.
hf_object_range <- function(url, start, length) {
  if (!grepl("^https?://", url)) {
    if (!file.exists(url)) stop("No such file: ", basename(url), call. = FALSE)
    con <- file(url, "rb")
    on.exit(close(con), add = TRUE)
    seek(con, where = start)
    return(list(status = 206L, bytes = readBin(con, "raw", n = length)))
  }
  r <- hf_http(url, range = sprintf("bytes=%.0f-%.0f", start, start + length - 1))
  if (r$status >= 400) stop("HTTP ", r$status, " on Range read", call. = FALSE)
  list(status = r$status, bytes = r$body)
}

# Three stars that have a byte range: the first, the last and one in the middle,
# by cad_offset. `index` = rows of the stars table with tic_id, cad_offset,
# cad_bytes, cad_rows.
pick_blob_stars <- function(index) {
  index <- index[!is.na(index$cad_offset), , drop = FALSE]
  index <- index[order(index$cad_offset), , drop = FALSE]
  n <- nrow(index)
  if (n == 0) return(index)
  index[unique(c(1L, ceiling(n / 2), n)), , drop = FALSE]
}

# Check one star's byte range against the hosted cadences.parquet. `star` is one
# row of the stars table (tic_id, cad_offset, cad_bytes, cad_rows). Returns
# list(state, detail): the range must answer 206 with cad_bytes bytes that are one
# parquet file of cad_rows rows equal to that star's hosted rows.
check_blob_star <- function(base, star, columns = STAR_BLOB_COLUMNS) {
  url <- hf_object_url(base, STAR_BLOB_NAME)
  got <- hf_capture(function() hf_object_range(url, star$cad_offset, star$cad_bytes))
  if (!is.null(got$error)) {
    state <- if (hf_error_is_unreachable(got$error)) "INDETERMINATE" else "FAIL"
    return(list(state = state, detail = paste("range read failed:", short_msg(got$error))))
  }
  r <- got$value
  if (r$status != 206L) {
    return(list(state = "FAIL", detail = sprintf("the range request answered %d, expected 206", r$status)))
  }
  if (length(r$bytes) != star$cad_bytes) {
    return(list(state = "FAIL", detail = sprintf("the range returned %d bytes, the stars table says %.0f",
                                                 length(r$bytes), star$cad_bytes)))
  }
  dec <- tryCatch(decode_star_bytes(r$bytes), error = function(e) conditionMessage(e))
  if (is.character(dec)) {
    return(list(state = "FAIL", detail = paste("not a parquet file:", short_msg(dec))))
  }
  if (nrow(dec) != star$cad_rows) {
    return(list(state = "FAIL", detail = sprintf("range holds %d rows, cad_rows is %.0f",
                                                 nrow(dec), star$cad_rows)))
  }
  want <- hf_capture(function() {
    con <- DBI::dbConnect(duckdb::duckdb())
    on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
    DBI::dbGetQuery(con, sprintf(
      "SELECT %s FROM read_parquet(%s) WHERE tic_id = %.0f ORDER BY time, flux, flux_err",
      paste(sql_ident(columns), collapse = ", "),
      sql_quote(hf_object_url(base, "cadences.parquet")), star$tic_id))
  })
  if (!is.null(want$error)) {
    state <- if (hf_error_is_unreachable(want$error)) "INDETERMINATE" else "FAIL"
    return(list(state = state, detail = paste("hosted cadences read failed:", short_msg(want$error))))
  }
  w <- want$value
  d <- dec[order(dec$time, dec$flux, dec$flux_err), columns, drop = FALSE]
  rownames(d) <- NULL
  rownames(w) <- NULL
  if (nrow(w) != nrow(d)) {
    return(list(state = "FAIL", detail = sprintf("range holds %d rows, hosted cadences.parquet has %d",
                                                 nrow(d), nrow(w))))
  }
  if (!identical(as.list(d), as.list(w))) {
    return(list(state = "FAIL", detail = "range rows differ from hosted cadences.parquet"))
  }
  list(state = "PASS", detail = "")
}

# The per-star file: (a) hosted size equals the manifest's bytes (HEAD); (b) three
# stars read by one Range request equal the hosted cadences. Rows for the result
# table (file, state, detail). Nothing is added when the manifest does not list
# the file (a dataset hosted before the layout existed).
verify_blob_rows <- function(base, manifest) {
  row <- manifest[manifest$file == STAR_BLOB_NAME, , drop = FALSE]
  if (nrow(row) == 0) return(list())
  one <- function(file, r) data.frame(file = file, state = r$state, detail = r$detail)
  size <- hf_capture(function() hf_object_size(hf_object_url(base, STAR_BLOB_NAME)))
  rows <- list()
  if (!is.null(size$error)) {
    state <- if (hf_error_is_unreachable(size$error)) "INDETERMINATE" else "FAIL"
    rows[[1]] <- one(STAR_BLOB_NAME, list(state = state, detail = paste("size read failed:", short_msg(size$error))))
  } else if (size$value != row$bytes) {
    rows[[1]] <- one(STAR_BLOB_NAME, list(state = "FAIL",
      detail = sprintf("hosted %.0f bytes, manifest %.0f", size$value, row$bytes)))
  } else {
    rows[[1]] <- one(STAR_BLOB_NAME, list(state = "PASS", detail = ""))
  }
  idx <- hf_capture(function() {
    con <- DBI::dbConnect(duckdb::duckdb())
    on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
    DBI::dbGetQuery(con, sprintf(
      "SELECT tic_id, cad_offset, cad_bytes, cad_rows FROM read_parquet(%s)",
      sql_quote(hf_object_url(base, "stars.parquet"))))
  })
  if (!is.null(idx$error)) {
    state <- if (hf_error_is_unreachable(idx$error)) "INDETERMINATE" else "FAIL"
    rows[[2]] <- one(paste0(STAR_BLOB_NAME, " ranges"),
                     list(state = state, detail = paste("stars table read failed:", short_msg(idx$error))))
    return(rows)
  }
  picks <- pick_blob_stars(idx$value)
  if (nrow(picks) == 0) {
    rows[[2]] <- one(paste0(STAR_BLOB_NAME, " ranges"),
                     list(state = "FAIL", detail = "the hosted stars table gives no star a byte range"))
    return(rows)
  }
  for (i in seq_len(nrow(picks))) {
    rows[[length(rows) + 1L]] <- one(sprintf("%s range, star %.0f", STAR_BLOB_NAME, picks$tic_id[i]),
                                     check_blob_star(base, picks[i, ]))
  }
  rows
}

# All checks. `manifest` = read_hf_manifest() of the STAGED MANIFEST.csv (the
# expected values); `stage_dir` supplies the staged text files.
verify_hosted <- function(base, manifest, stage_dir, rel_tol = 1e-9) {
  pq <- manifest[grepl("\\.parquet$", manifest$file), , drop = FALSE]
  if (nrow(pq) == 0) {
    return(list(status = "INDETERMINATE",
                table = data.frame(file = character(), state = character(), detail = character()),
                reason = "the manifest lists no parquet file"))
  }
  rows <- lapply(seq_len(nrow(pq)), function(i) {
    r <- compare_hosted_file(base, pq[i, ], rel_tol)
    data.frame(file = pq$file[i], state = r$state, detail = r$detail)
  })
  for (f in c("README.md", "MANIFEST.csv")) {
    r <- compare_hosted_text(base, f, file.path(stage_dir, f))
    rows[[length(rows) + 1L]] <- data.frame(file = f, state = r$state, detail = r$detail)
  }
  rows <- c(rows, verify_blob_rows(base, manifest))
  tab <- do.call(rbind, rows)
  status <- if (any(tab$state == "FAIL")) {
    "FAIL"
  } else if (any(tab$state == "INDETERMINATE")) {
    "INDETERMINATE"
  } else {
    "PASS"
  }
  list(status = status, table = tab, reason = "")
}

# Seconds for one query on a fresh connection; also returns the rows read.
time_query <- function(sql) {
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  t0 <- proc.time()[["elapsed"]]
  res <- DBI::dbGetQuery(con, sql)
  list(seconds = proc.time()[["elapsed"]] - t0, rows = nrow(res))
}

# Timed reads the dashboard will make: all of `stars`, then one star's
# cadences (median-position star), full and 10-minute. One cold run each
# (fresh connection); no repeat, so the numbers include connection set-up.
# The first three steps are DuckDB queries on the cadence parquet files (7
# sequential requests, ISSUES #14). With `blob` TRUE two more steps read the same
# star with the R reader of the per-star file (R/read_speed.R): the index GET plus
# ONE Range request and decoding (the second step also bins to `bin_minutes`).
# Each includes its own index read, so it is a session's first star.
time_hosted_reads <- function(base, blob = FALSE, bin_minutes = 10) {
  src <- function(f) sprintf("read_parquet(%s)", sql_quote(paste0(base, "/", f)))
  stars <- time_query(sprintf("SELECT * FROM %s", src("stars.parquet")))
  con <- DBI::dbConnect(duckdb::duckdb())
  ids <- DBI::dbGetQuery(con, sprintf("SELECT tic_id FROM %s ORDER BY tic_id",
                                      src("stars.parquet")))$tic_id
  DBI::dbDisconnect(con, shutdown = TRUE)
  star <- ids[ceiling(length(ids) / 2)]
  one <- function(f) time_query(sprintf("SELECT * FROM %s WHERE tic_id = %.0f", src(f), star))
  full <- one("cadences.parquet")
  bin <- one("cadences_10min.parquet")
  out <- data.frame(
    step = c("hf_read:stars", "hf_read:one_star_full", "hf_read:one_star_10min"),
    n = c(stars$rows, full$rows, bin$rows),
    seconds = c(stars$seconds, full$seconds, bin$seconds),
    tic_id = c(NA_real_, star, star)
  )
  if (!blob) return(out)
  timed_star <- function(minutes) {
    t0 <- proc.time()[["elapsed"]]
    d <- read_hf_star(base, star, bin_minutes = minutes)
    list(seconds = proc.time()[["elapsed"]] - t0, rows = nrow(d))
  }
  bf <- timed_star(NULL)
  bb <- timed_star(bin_minutes)
  rbind(out, data.frame(
    step = c("hf_read:one_star_blob", "hf_read:one_star_10min_blob"),
    n = c(bf$rows, bb$rows),
    seconds = c(bf$seconds, bb$seconds),
    tic_id = c(star, star)
  ))
}
