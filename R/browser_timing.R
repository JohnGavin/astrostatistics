# Browser read timing: parse the results JSON that browser/read_timing.html
# produces (schema 1, saved by scripts/serve_browser.py when the page is opened
# with ?save=1) and turn it into run-log rows and per-request rows.
#
# The page already strips URL query strings (signatures, expiry). Every reader
# here refuses a file that still has one, so a signed URL can never be recorded.
#
# Mapping to plans/run_log.csv (one row per step; stage "1c-hf",
# run "browser-<started_utc as YYYYmmddTHHMMSS>", step "browser:<step id>"):
#   seconds_sum  = the step's time in seconds (NA when the step errored: a failed
#                  step's time means nothing)
#   n_stars      = stars read: the row count of the stars steps, 1 for the
#                  one-star steps, NA for instantiate and register
#   bytes_in     = body bytes received by the step (NA when not counted); this is
#                  the same column the R/DuckDB diagnosis rows use for bytes read
#   bytes_out    = NA (the page writes nothing to the hosted dataset)
#   n_workers    = NA
# Requests per step, ranges and host classes go to plans/browser_read_timing.csv.

BROWSER_HOST_CLASSES <- c("resolve", "cdn", "jsdelivr", "local", "unknown")
BROWSER_SIGNATURE_PATTERN <- "X-Amz|Signature|Expires="
BROWSER_URL_QUERY_PATTERN <- "[A-Za-z][A-Za-z0-9+.-]*://[^[:space:]\"'<>]*\\?"
BROWSER_REQUEST_COLUMNS <- c(
  "run", "step", "method", "host_class", "requested_host_class", "file",
  "range_start", "range_end", "status", "bytes", "ms"
)

# Abort when text still carries a signature, an expiry or a URL query string.
browser_assert_clean <- function(text, what = "results file") {
  text <- paste(text, collapse = "\n")
  if (grepl(BROWSER_SIGNATURE_PATTERN, text, ignore.case = TRUE)) {
    cli::cli_abort(c(
      "x" = "The {what} contains a signature or expiry marker, so it was not used.",
      "i" = "Signed URLs must never be stored; the page strips them before saving."
    ))
  }
  if (grepl(BROWSER_URL_QUERY_PATTERN, text, ignore.case = TRUE)) {
    cli::cli_abort(c(
      "x" = "The {what} contains a URL with a query string, so it was not used.",
      "i" = "Only scheme, host and path may be kept."
    ))
  }
  invisible(TRUE)
}

browser_num <- function(x) if (is.null(x)) NA_real_ else as.numeric(x)
browser_chr <- function(x) if (is.null(x)) NA_character_ else as.character(x)

# Read and validate one results file. Returns the parsed list (nulls are NULL).
read_browser_results <- function(path) {
  if (!file.exists(path)) {
    cli::cli_abort(c("x" = "No results file at {.path {path}}."))
  }
  text <- paste(readLines(path, warn = FALSE), collapse = "\n")
  browser_assert_clean(text)
  res <- tryCatch(
    jsonlite::fromJSON(text, simplifyVector = FALSE),
    error = function(e) {
      cli::cli_abort(c("x" = "{.path {path}} is not valid JSON.", "i" = conditionMessage(e)))
    }
  )
  validate_browser_results(res)
  res
}

validate_browser_results <- function(res) {
  if (!is.list(res) || !identical(res$schema, 1L)) {
    cli::cli_abort(c(
      "x" = "Results must be a JSON object with {.code schema: 1}.",
      "i" = "Got schema {.val {if (is.list(res)) format(res$schema) else class(res)}}."
    ))
  }
  need <- c("started_utc", "steps", "overall")
  miss <- setdiff(need, names(res))
  if (length(miss) > 0) {
    cli::cli_abort(c("x" = "Results lack field{?s} {.field {miss}}."))
  }
  if (!grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}", res$started_utc)) {
    cli::cli_abort(c("x" = "{.field started_utc} is not an ISO timestamp: {.val {res$started_utc}}."))
  }
  if (!res$overall %in% c("PASS", "FAIL", "INDETERMINATE")) {
    cli::cli_abort(c("x" = "{.field overall} must be PASS, FAIL or INDETERMINATE, not {.val {res$overall}}."))
  }
  if (length(res$steps) == 0) {
    cli::cli_abort(c("x" = "Results hold no steps, so there is nothing to record."))
  }
  for (s in res$steps) {
    if (is.null(s$id) || !nzchar(s$id)) {
      cli::cli_abort(c("x" = "A step has no {.field id}."))
    }
  }
  invisible(TRUE)
}

# "browser-20261027T214512" from started_utc "2026-10-27T21:45:12.345Z".
browser_run_label <- function(res) {
  # a run against the local server (?data=local) is labelled so it is never read as a hosted run
  paste0("browser-", if (identical(res$mode, "local")) "local-" else "", gsub("[^0-9T]", "", substr(res$started_utc, 1, 19)))
}

# One row per step.
browser_steps_table <- function(res) {
  rows <- lapply(res$steps, function(s) {
    tibble::tibble(
      step = s$id, ms = browser_num(s$ms), rows = browser_num(s$rows),
      limit_ms = browser_num(s$limit_ms), verdict = browser_chr(s$verdict),
      error = browser_chr(s$error), requests = browser_num(s$requests),
      body_bytes = browser_num(s$body_bytes), candidate = isTRUE(s$candidate)
    )
  })
  dplyr::bind_rows(rows)
}

# "bytes=100-199" -> c(100, 199); "bytes=100-" -> c(100, NA); NULL -> c(NA, NA).
browser_parse_range <- function(range) {
  if (is.null(range) || is.na(range)) {
    return(c(NA_real_, NA_real_))
  }
  m <- regmatches(range, regexec("^bytes=([0-9]+)-([0-9]*)$", range))[[1]]
  if (length(m) != 3) {
    cli::cli_abort(c("x" = "Cannot read the Range header {.val {range}}."))
  }
  c(as.numeric(m[2]), if (nzchar(m[3])) as.numeric(m[3]) else NA_real_)
}

# One row per request, sanitised fields only.
browser_requests_table <- function(res) {
  run <- browser_run_label(res)
  rows <- list()
  for (s in res$steps) {
    for (r in s$request_list) {
      rng <- browser_parse_range(r$range)
      rows[[length(rows) + 1L]] <- data.frame(
        run = run, step = s$id, method = browser_chr(r$method),
        host_class = browser_chr(r$host_class),
        requested_host_class = browser_chr(r$requested_host_class),
        file = browser_chr(r$file), range_start = rng[1], range_end = rng[2],
        status = browser_num(r$status), bytes = browser_num(r$bytes),
        ms = browser_num(r$ms), stringsAsFactors = FALSE
      )
    }
  }
  out <- if (length(rows) == 0) {
    stats::setNames(data.frame(matrix(ncol = length(BROWSER_REQUEST_COLUMNS), nrow = 0)),
                    BROWSER_REQUEST_COLUMNS)
  } else {
    do.call(rbind, rows)
  }
  bad_class <- setdiff(stats::na.omit(c(out$host_class, out$requested_host_class)),
                       BROWSER_HOST_CLASSES)
  if (length(bad_class) > 0) {
    cli::cli_abort(c("x" = "Unknown host class {.val {bad_class}}; expected one of {.val {BROWSER_HOST_CLASSES}}."))
  }
  if (any(grepl("[?=&]", out$file))) {
    cli::cli_abort(c("x" = "A request {.field file} holds a query-string character, so nothing was recorded."))
  }
  out[, BROWSER_REQUEST_COLUMNS]
}

# Run-log rows (see the mapping at the top of this file).
browser_run_log_rows <- function(res, git_sha, timestamp_utc, stage = "1c-hf") {
  run <- browser_run_label(res)
  steps <- browser_steps_table(res)
  dplyr::bind_rows(lapply(seq_len(nrow(steps)), function(i) {
    s <- steps[i, ]
    n_stars <- if (startsWith(s$step, "stars_")) {
      s$rows
    } else if (grepl("^(full_|min10_|prefetch_star|blob_|perstar_)", s$step)) {
      1
    } else {
      NA_real_
    }
    secs <- if (is.na(s$error)) s$ms / 1000 else NA_real_
    run_log_row(stage, run, paste0("browser:", s$step), n_stars, NA_integer_,
                secs, bytes_in = s$body_bytes, timestamp_utc = timestamp_utc,
                git_sha = git_sha)
  }))
}

# Append per-request rows; refuses to overwrite an existing run.
append_browser_requests <- function(tab, csv) {
  old <- if (file.exists(csv)) {
    utils::read.csv(csv, stringsAsFactors = FALSE, colClasses = c(run = "character"))
  }
  if (!is.null(old) && any(old$run %in% tab$run)) {
    cli::cli_abort(c(
      "x" = "{.path {csv}} already holds rows for this run.",
      "i" = "Rows are appended, never overwritten."
    ))
  }
  all <- dplyr::bind_rows(old, tab)
  dir.create(dirname(csv), showWarnings = FALSE, recursive = TRUE)
  utils::write.csv(all[, BROWSER_REQUEST_COLUMNS], csv, row.names = FALSE, na = "")
  invisible(all)
}

# The steps that decide the overall verdict (the owner's criteria): the stars table
# and one star read with a single Range request into cadences_by_star.bin. The
# parquet range reads of steps full_cold and min10_cold are still reported, but
# are superseded by the byte-range read and no longer judged.
BROWSER_JUDGED_STEPS <- c("stars_cold", "blob_cold")
BROWSER_SUPERSEDED_STEPS <- c("full_cold", "min10_cold")

# The overall verdict, recomputed from the steps by id (the same rule as overallOf()
# in browser/read_timing.html): any judged step over its limit is FAIL; a missing,
# unlimited or errored judged step makes it INDETERMINATE; otherwise PASS.
browser_overall <- function(steps) {
  judged <- steps[steps$step %in% BROWSER_JUDGED_STEPS & !is.na(steps$limit_ms), , drop = FALSE]
  verdict <- ifelse(!is.na(judged$error), "INDETERMINATE",
                    ifelse(judged$ms < judged$limit_ms, "PASS", "FAIL"))
  if ("FAIL" %in% verdict) {
    "FAIL"
  } else if (nrow(judged) < length(BROWSER_JUDGED_STEPS) || "INDETERMINATE" %in% verdict) {
    "INDETERMINATE"
  } else {
    "PASS"
  }
}

# The printed summary: overall verdict (re-scored from the steps), then each judged
# step against its limit, then the reported-but-not-judged parquet range reads.
browser_summary_lines <- function(res) {
  steps <- browser_steps_table(res)
  judged <- steps[steps$step %in% BROWSER_JUDGED_STEPS & !is.na(steps$limit_ms), , drop = FALSE]
  superseded <- steps[steps$step %in% BROWSER_SUPERSEDED_STEPS & !is.na(steps$limit_ms), , drop = FALSE]
  overall <- browser_overall(steps)
  show <- function(s, note = "") {
    shown <- if (!is.na(s$error)) paste0("INDETERMINATE (", s$error, ")")
             else if (s$ms < s$limit_ms) "PASS" else "FAIL"
    sprintf("  %-12s %8.0f ms (limit %.0f ms): %s%s", s$step, s$ms, s$limit_ms, shown, note)
  }
  c(sprintf("Browser read timing %s: %s", browser_run_label(res), overall),
    if (!identical(overall, res$overall)) {
      sprintf("  re-scored: the file says %s", res$overall)
    },
    vapply(seq_len(nrow(judged)), function(i) show(judged[i, ]), character(1)),
    if (nrow(judged) < length(BROWSER_JUDGED_STEPS)) {
      sprintf("  INDETERMINATE: %d of %d criteria were judged", nrow(judged), length(BROWSER_JUDGED_STEPS))
    },
    vapply(seq_len(nrow(superseded)),
           function(i) show(superseded[i, ], " [parquet range reads, superseded; reported, not judged]"),
           character(1)))
}
