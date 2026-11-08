# Pure helpers for scripts/archive/diagnose_hf_read.R: turn DuckDB's HTTP log (one row
# per request) into counts, bytes and a time split, and say whether the time
# follows the request count or the bytes. No network here; the script reads
# the log and these functions only do arithmetic, so they are tested offline.
#
# A log table has one row per HTTP request with columns:
#   type (HEAD/GET), start_s (seconds, any origin), duration_ms, range
#   ("bytes=a-b" or NA), content_length, content_range ("bytes a-b/total" or
#   NA), status.

DIAG_LOG_COLUMNS <- c("type", "start_s", "duration_ms", "range",
                      "content_length", "content_range", "status")

# First capture group of `pattern` in each element, as numbers (NA if no match).
diag_capture_num <- function(x, pattern, group = 1L) {
  out <- rep(NA_real_, length(x))
  has <- !is.na(x)
  m <- regmatches(x[has], regexec(pattern, x[has]))
  out[has] <- vapply(m, function(g) {
    if (length(g) > group && grepl("^[0-9]+$", g[[group + 1L]])) {
      as.numeric(g[[group + 1L]])
    } else {
      NA_real_
    }
  }, numeric(1))
  out
}

# Label each request: "head" (size/metadata probe), "footer" (a ranged GET that
# ends at the last byte of the file: the parquet footer), "data" (any other
# GET), or "get_unclassified" (a ranged GET when the file size is unknown, so
# it cannot be said whether it is the footer).
diag_classify <- function(log) {
  missing <- setdiff(DIAG_LOG_COLUMNS, names(log))
  if (length(missing) > 0) {
    cli::cli_abort(c(
      "x" = "The HTTP log is missing column{?s}: {.field {missing}}.",
      "i" = "Expected columns: {.field {DIAG_LOG_COLUMNS}}."
    ))
  }
  log <- log[order(log$start_s), , drop = FALSE]
  clen <- as.numeric(log$content_length)
  is_head <- log$type == "HEAD"
  total <- diag_capture_num(log$content_range, "/([0-9]+)$")
  size <- if (any(is_head & !is.na(clen))) {
    clen[is_head & !is.na(clen)][1]
  } else if (any(!is.na(total))) {
    max(total, na.rm = TRUE)
  } else {
    NA_real_
  }
  rng_end <- diag_capture_num(log$range, "^bytes=([0-9]+)-([0-9]*)$", 2L)
  ranged <- !is.na(log$range)
  # an open-ended range "bytes=a-" runs to the end of the file
  open_end <- ranged & grepl("^bytes=[0-9]+-$", log$range)
  to_end <- open_end | (!is.na(rng_end) & rng_end + 1 == size)
  # NB: is.na(size) is a single value, so it must not be an ifelse() test
  role <- rep("data", length(is_head))
  role[ranged & to_end] <- "footer"
  if (is.na(size)) role[ranged] <- "get_unclassified"
  role[is_head] <- "head"
  data.frame(
    role = role,
    start_s = log$start_s,
    duration_s = log$duration_ms / 1000,
    bytes = ifelse(is_head, 0, clen),
    stringsAsFactors = FALSE
  )
}

# One row for one query: request counts, body bytes, summed request seconds
# per role, whether requests were strictly one after another, and the part of
# the wall time outside the first-to-last request span (planning, decoding).
diag_summarise <- function(tab, wall_s) {
  n <- nrow(tab)
  sec <- function(r) if (n == 0) 0 else sum(tab$duration_s[tab$role == r])
  end_s <- tab$start_s + tab$duration_s
  span_s <- if (n == 0) 0 else max(end_s) - min(tab$start_s)
  sequential <- if (n < 2) NA else {
    o <- order(tab$start_s)
    all(tab$start_s[o][-1] >= end_s[o][-n] - 0.005)
  }
  has_unclassified <- any(tab$role == "get_unclassified")
  data.frame(
    n_requests = n,
    n_head = sum(tab$role == "head"),
    n_footer = sum(tab$role == "footer"),
    n_data = sum(tab$role == "data"),
    bytes = if (n == 0) 0 else sum(tab$bytes, na.rm = TRUE),
    request_s = if (n == 0) 0 else sum(tab$duration_s),
    head_s = sec("head"),
    footer_s = if (has_unclassified) NA_real_ else sec("footer"),
    data_s = if (has_unclassified) NA_real_ else sec("data"),
    span_s = span_s,
    wall_s = wall_s,
    outside_s = max(wall_s - span_s, 0),
    sequential = sequential,
    stringsAsFactors = FALSE
  )
}

# Does request time follow the request count or the bytes? Fits
# duration ~ bytes over GET requests: the intercept is the time a request costs
# with no data, the slope is seconds per MB. INDETERMINATE when there are fewer
# than 3 GETs or all have the same size (nothing varies, so nothing can be said).
diag_latency_fit <- function(tab) {
  g <- tab[tab$role %in% c("footer", "data", "get_unclassified") & !is.na(tab$bytes), ,
           drop = FALSE]
  if (nrow(g) < 3) {
    return(list(state = "INDETERMINATE", n = nrow(g),
                reason = "fewer than 3 GET requests"))
  }
  if (stats::var(g$bytes) == 0) {
    return(list(state = "INDETERMINATE", n = nrow(g),
                reason = "all GET requests have the same size"))
  }
  fit <- stats::lm(duration_s ~ I(bytes / 1e6), data = g)
  cf <- unname(stats::coef(fit))
  list(state = "MEASURED", n = nrow(g), intercept_s = cf[1], slope_s_per_mb = cf[2],
       median_duration_s = stats::median(g$duration_s),
       median_bytes = stats::median(g$bytes),
       latency_share = min(1, nrow(g) * max(cf[1], 0) / sum(g$duration_s)))
}

# Median of `cols` over repeats, one row per distinct combination of `keys`.
diag_medians <- function(runs, keys, cols) {
  if (nrow(runs) == 0) {
    cli::cli_abort("{.arg runs} has no rows.")
  }
  grp <- do.call(paste, c(unname(as.list(runs[keys])), sep = "\r"))
  idx <- split(seq_len(nrow(runs)), factor(grp, levels = unique(grp)))
  rows <- lapply(idx, function(i) {
    out <- runs[i[1], keys, drop = FALSE]
    for (cc in cols) out[[cc]] <- stats::median(runs[[cc]][i])
    out$reps <- length(i)
    out
  })
  res <- do.call(rbind, rows)
  rownames(res) <- NULL
  res
}

# Parse one line printed by `curl -w` with the format
# "code=%{http_code} connect=%{time_connect} tls=%{time_appconnect}
#  ttfb=%{time_starttransfer} total=%{time_total} redirects=%{num_redirects}
#  bytes=%{size_download}" into a named numeric vector. A line that does not
# carry all seven fields is an error, never a row of NAs.
CURL_FIELDS <- c("code", "connect", "tls", "ttfb", "total", "redirects", "bytes")
diag_parse_curl_w <- function(line) {
  parts <- strsplit(trimws(line), "[[:space:]]+")[[1]]
  kv <- strsplit(parts, "=", fixed = TRUE)
  ok <- vapply(kv, length, integer(1)) == 2L &
    vapply(kv, function(p) length(p) == 2L && grepl("^[0-9.]+$", p[2]), logical(1))
  vals <- stats::setNames(
    vapply(kv[ok], function(p) as.numeric(p[2]), numeric(1)),
    vapply(kv[ok], `[`, character(1), 1L)
  )
  absent <- setdiff(CURL_FIELDS, names(vals))
  if (length(absent) > 0 || anyNA(vals[CURL_FIELDS])) {
    cli::cli_abort(c(
      "x" = "Cannot read curl timing line {.val {line}}.",
      "i" = "Missing or non-numeric field{?s}: {.field {absent}}."
    ))
  }
  vals[CURL_FIELDS]
}
