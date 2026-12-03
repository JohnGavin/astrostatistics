# The Sector 110 release probe (plans/0037-s110-scoring.md, "Release watch"; GitHub #11). Written from scratch for this pipeline.
# Is a QLP Sector 110 light curve of the star on MAST? MAST's catalogue reply is requested and parsed by the existing
# mast_sectors_request_json() / fetch_mast_sectors() / parse_mast_sectors() (R/other_years.R, unchanged); the Sector 110 QLP target
# list's HTTP status is reported beside it, unjudged. Three outcomes: present, absent, INDETERMINATE (a failed or unreadable reply is
# never "absent"). scripts/s110_watch.R runs it and appends one row to plans/s110_watch_log.csv. Settings come in as `cfg`.

# The target list's state from its HTTP status: 200 present, 404 absent, anything else (or none) INDETERMINATE.
s110_watch_list_status <- function(code) {
  if (length(code) != 1L || is.na(code)) {
    return("INDETERMINATE")
  }
  if (code == 200L) "present" else if (code == 404L) "absent" else "INDETERMINATE"
}

# One row from a parsed MAST reply (`query`: list(status, message, sectors)) and the target list's HTTP status. present: the reply
# lists a `provenance` light curve of the star in `sector`; absent: the reply is valid and lists none; INDETERMINATE: the reply
# failed or is not the expected JSON. Other products of that sector (SPOC, TESS-SPOC, ...) are listed, unjudged.
s110_watch_decide <- function(query, list_http, tic_id, sector, provenance) {
  s <- query$sectors
  here <- s[!is.na(s$sector) & s$sector == as.integer(sector) & s$tic_id == tic_id, , drop = FALSE]
  mine <- here[!is.na(here$provenance) & here$provenance == provenance, , drop = FALSE]
  others <- setdiff(unique(here$provenance[!is.na(here$provenance)]), provenance)
  ok <- identical(query$status, "ok")
  outcome <- if (!ok) "INDETERMINATE" else if (nrow(mine) > 0L) "present" else "absent"
  reason <- if (!ok) {
    sprintf("the MAST catalogue query gave %s: %s", query$status, query$message)
  } else if (nrow(mine) > 0L) {
    sprintf("MAST lists %d %s light curve(s) of TIC %.0f in sector %d", nrow(mine), provenance, tic_id, as.integer(sector))
  } else {
    sprintf("MAST lists no %s light curve of TIC %.0f in sector %d", provenance, tic_id, as.integer(sector))
  }
  tibble::tibble(tic_id = tic_id, sector = as.integer(sector), provenance = provenance, mast_status = query$status,
                 n_product = as.integer(nrow(mine)), other_products = if (length(others) == 0L) "" else paste(sort(others), collapse = ";"),
                 target_list_http = as.integer(list_http), target_list = s110_watch_list_status(list_http), outcome = outcome,
                 reason = reason)
}

# The exit status of the probe: 0 present, 1 absent, 3 INDETERMINATE (anything else is INDETERMINATE).
s110_watch_exit_status <- function(outcome) {
  if (identical(outcome, "present")) 0L else if (identical(outcome, "absent")) 1L else 3L
}

# The HTTP status of a HEAD request (no body read): list(code, message); code NA with the error message when the request failed.
s110_watch_http_status <- function(url, timeout_s) {
  h <- curl::new_handle(nobody = TRUE, timeout = timeout_s)
  res <- tryCatch(curl::curl_fetch_memory(url, handle = h), error = function(e) e)
  if (inherits(res, "error")) {
    return(list(code = NA_integer_, message = conditionMessage(res)))
  }
  list(code = as.integer(res$status_code), message = NA_character_)
}

# One probe: the MAST query of the star and the target list's status, as one dated row (checked_utc first). `fetch_mast` and
# `http_status` are injected so tests make no request. cfg: tic_api_url, download_tries, download_timeout_s,
# confirm_target_list_pattern, forecast_s110_sector, other_years_provenance.
s110_watch_probe <- function(tic_id, cfg, fetch_mast = fetch_mast_sectors, http_status = s110_watch_http_status,
                             now = Sys.time()) {
  q <- fetch_mast(tic_id, cfg)
  url <- sprintf(cfg$confirm_target_list_pattern, as.integer(cfg$forecast_s110_sector))
  h <- http_status(url, cfg$download_timeout_s)
  row <- s110_watch_decide(q, h$code, tic_id, cfg$forecast_s110_sector, cfg$other_years_provenance)
  dplyr::bind_cols(tibble::tibble(checked_utc = format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")), row)
}

# Append a probe row to the log (created with its header when absent). A log whose columns differ is refused, never rewritten.
s110_watch_append <- function(row, csv) {
  if (file.exists(csv)) {
    have <- names(utils::read.csv(csv, nrows = 1L, stringsAsFactors = FALSE))
    if (!identical(have, names(row))) {
      cli::cli_abort(c("x" = "The log {.path {csv}} has columns {have}, not the probe's {names(row)}.",
                       "i" = "Nothing was appended."))
    }
    utils::write.table(row, csv, sep = ",", row.names = FALSE, col.names = FALSE, append = TRUE, qmethod = "double", na = "")
  } else {
    dir.create(dirname(csv), recursive = TRUE, showWarnings = FALSE)
    utils::write.csv(row, csv, row.names = FALSE, na = "")
  }
  invisible(csv)
}
