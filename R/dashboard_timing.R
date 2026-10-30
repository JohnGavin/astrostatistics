# Run-log rows for the cold-load timing of the dashboard pages.
# scripts/time_dashboard.mjs loads each page in a fresh headless Chrome and
# writes a JSON file (one entry per page, one per run: the milliseconds until the
# page's first chart or table was on screen, and the bytes fetched). Here that
# file becomes run-log rows, same columns as every other stage (R/runlog.R):
#   stage "dashboard", step "page:<name>", run "dashboard-timing-<start>-r<k>",
#   seconds_sum = ms / 1000, bytes_in = bytes fetched until the page was ready.
# One run label per cold load, so every run is kept, not just the median. A run
# that produced no time (the page never became ready, or showed an error) is
# recorded with an empty seconds_sum, never dropped.

DASHBOARD_TIMING_VERDICTS <- c("PASS", "FAIL", "INDETERMINATE")

read_dashboard_timing <- function(path) {
  if (!file.exists(path)) {
    cli::cli_abort(c("x" = "No timing file at {.path {path}}."))
  }
  res <- tryCatch(
    jsonlite::fromJSON(path, simplifyVector = FALSE),
    error = function(e) {
      why <- conditionMessage(e)   # may hold braces, so it goes in as a value, not as markup
      cli::cli_abort(c("x" = "{.path {path}} is not valid JSON.", "i" = "{why}"))
    }
  )
  miss <- setdiff(c("started_utc", "verdict", "pages"), names(res))
  if (length(miss) > 0) {
    cli::cli_abort(c("x" = "Timing file lacks field{?s} {.field {miss}}."))
  }
  if (!is.character(res$started_utc) || !grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$", res$started_utc)) {
    cli::cli_abort(c("x" = "{.field started_utc} is not an ISO timestamp: {.val {res$started_utc}}."))
  }
  if (!res$verdict %in% DASHBOARD_TIMING_VERDICTS) {
    cli::cli_abort(c("x" = "{.field verdict} must be PASS, FAIL or INDETERMINATE, not {.val {res$verdict}}."))
  }
  if (length(res$pages) == 0) {
    cli::cli_abort(c("x" = "The timing file holds no pages, so there is nothing to record."))
  }
  for (p in res$pages) {
    if (!is.character(p$page) || length(p$runs) == 0) {
      cli::cli_abort(c("x" = "Every page needs a name and at least one run."))
    }
  }
  res
}

dashboard_timing_rows <- function(res, git_sha, timestamp_utc) {
  stamp <- gsub("[-:]", "", res$started_utc)
  rows <- list()
  for (p in res$pages) {
    for (i in seq_along(p$runs)) {
      r <- p$runs[[i]]
      ms <- r$ms %||% NA_real_
      rows[[length(rows) + 1L]] <- run_log_row(
        stage = "dashboard",
        run = sprintf("dashboard-timing-%s-r%d", stamp, as.integer(r$run %||% i)),
        step = paste0("page:", p$page),
        n_stars = NA_integer_, n_workers = NA_integer_,
        seconds_sum = as.numeric(ms) / 1000,
        bytes_in = as.numeric(r$bytes %||% NA_real_),
        timestamp_utc = timestamp_utc, git_sha = git_sha
      )
    }
  }
  dplyr::bind_rows(rows)
}

# One line per page for the terminal: the verdict and the runs, from the file.
dashboard_timing_summary <- function(res) {
  line <- function(p) {
    ms <- vapply(p$runs, function(r) if (is.null(r$ms)) "none" else as.character(round(r$ms)), character(1))
    sprintf("%-7s %-13s median %s ms, limit %s ms (runs: %s)", p$page, p$status %||% "?",
            if (is.null(p$median_ms)) "n/a" else round(p$median_ms), p$limit_ms %||% "n/a", paste(ms, collapse = ", "))
  }
  c(vapply(res$pages, line, character(1)), sprintf("verdict: %s", res$verdict))
}
