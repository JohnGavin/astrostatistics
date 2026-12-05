# The Sector 110 release probe (plans/0037-s110-scoring.md, "Release watch"; GitHub #11). Written from scratch for this pipeline.
# Is a QLP Sector 110 light curve of the star on MAST? MAST's catalogue reply is requested with mast_sectors_request_json() and
# parsed by parse_mast_sectors() (R/other_years.R, unchanged); the Sector 110 QLP target list's HTTP status is reported beside it,
# unjudged. Three outcomes: present, absent, INDETERMINATE (a failed or unreadable reply is never "absent"). A positive control
# (plan 0037, dated note of 2026-12-03, item 6): the reply must list a QLP light curve of the star in the sector the pipeline
# searched, and be complete (paging.rowsTotal equals the rows returned), or the outcome is INDETERMINATE. scripts/s110_watch.R
# runs it and appends one row to plans/s110_watch_log.csv. Settings come in as `cfg`.

# The target list's state from its HTTP status: 200 present, 404 absent, anything else (or none) INDETERMINATE.
s110_watch_list_status <- function(code) {
  if (length(code) != 1L || is.na(code)) {
    return("INDETERMINATE")
  }
  if (code == 200L) "present" else if (code == 404L) "absent" else "INDETERMINATE"
}

# The reply's paging: list(rows_total, rows_returned, message). rows_total is paging.rowsTotal, rows_returned the length of
# `data`; both NA (with the reason) when the text is not JSON or has no numeric rowsTotal.
s110_watch_paging <- function(text) {
  none <- function(why) list(rows_total = NA_integer_, rows_returned = NA_integer_, message = why)
  if (length(text) != 1L || is.na(text)) {
    return(none("no reply"))
  }
  j <- tryCatch(jsonlite::fromJSON(text, simplifyVector = FALSE), error = function(e) NULL)
  if (!is.list(j)) {
    return(none("the reply is not JSON"))
  }
  tot <- j$paging$rowsTotal
  if (is.null(tot) || !is.numeric(tot) || length(tot) != 1L) {
    return(none("the reply has no paging.rowsTotal"))
  }
  list(rows_total = as.integer(tot), rows_returned = length(j$data), message = NA_character_)
}

# One row from a parsed MAST reply (`query`: list(status, message, sectors)), the target list's HTTP status, and the reply's
# paging (s110_watch_paging()). present: the reply lists a `provenance` light curve of the star in `sector`; absent: the reply is
# valid and lists none; INDETERMINATE: the reply failed or is not the expected JSON, or it fails the positive control (it does
# not list a `provenance` light curve of the star in `control_sector`, or paging.rowsTotal differs from the rows returned).
# Other products of that sector (SPOC, TESS-SPOC, ...) are listed, unjudged.
s110_watch_decide <- function(query, list_http, tic_id, sector, provenance, control_sector, paging) {
  s <- query$sectors
  of_star <- s[!is.na(s$sector) & s$tic_id == tic_id & !is.na(s$provenance) & s$provenance == provenance, , drop = FALSE]
  here <- s[!is.na(s$sector) & s$sector == as.integer(sector) & s$tic_id == tic_id, , drop = FALSE]
  mine <- here[!is.na(here$provenance) & here$provenance == provenance, , drop = FALSE]
  others <- setdiff(unique(here$provenance[!is.na(here$provenance)]), provenance)
  ok <- identical(query$status, "ok")
  control_listed <- any(of_star$sector == as.integer(control_sector))
  complete <- isTRUE(paging$rows_total == paging$rows_returned)
  control <- sprintf("positive control: %s light curve of TIC %.0f in sector %d %s; paging.rowsTotal %s, rows returned %s",
                     provenance, tic_id, as.integer(control_sector), if (control_listed) "listed" else "NOT listed",
                     paging$rows_total, paging$rows_returned)
  outcome <- if (!ok) {
    "INDETERMINATE"
  } else if (is.na(paging$rows_total)) {
    "INDETERMINATE"
  } else if (!complete) {
    "INDETERMINATE"
  } else if (!control_listed) {
    "INDETERMINATE"
  } else if (nrow(mine) > 0L) {
    "present"
  } else {
    "absent"
  }
  reason <- if (!ok) {
    sprintf("the MAST catalogue query gave %s: %s", query$status, query$message)
  } else if (is.na(paging$rows_total)) {
    sprintf("the reply cannot be checked for completeness: %s (no paging)", paging$message)
  } else if (!complete) {
    sprintf("the reply is truncated: %s", control)
  } else if (!control_listed) {
    sprintf("the reply fails the %s", control)
  } else if (nrow(mine) > 0L) {
    sprintf("MAST lists %d %s light curve(s) of TIC %.0f in sector %d (%s)", nrow(mine), provenance, tic_id, as.integer(sector),
            control)
  } else {
    sprintf("MAST lists no %s light curve of TIC %.0f in sector %d (%s)", provenance, tic_id, as.integer(sector), control)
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

# The MAST catalogue reply for one star as text (the request of mast_sectors_request_json(), with retries as
# fetch_mast_sectors() makes them): list(status = "ok" | "request_failed" | "bad_reply", message, text). The text is kept so the
# probe can read its paging, which parse_mast_sectors() does not return. cfg: tic_api_url, download_tries, download_timeout_s.
s110_watch_fetch_text <- function(tic_id, cfg) {
  msg <- NA_character_
  for (i in seq_len(cfg$download_tries)) {
    h <- curl::new_handle(timeout = cfg$download_timeout_s)
    curl::handle_setopt(h, postfields = paste0("request=", curl::curl_escape(mast_sectors_request_json(tic_id))))
    res <- tryCatch(curl::curl_fetch_memory(cfg$tic_api_url, handle = h), error = function(e) e)
    if (inherits(res, "error")) {
      msg <- conditionMessage(res)
    } else if (res$status_code == 200L) {
      txt <- tryCatch(rawToChar(res$content), error = function(e) e)
      if (inherits(txt, "error")) {
        return(list(status = "bad_reply", message = paste("reply is not text:", conditionMessage(txt)), text = NA_character_))
      }
      return(list(status = "ok", message = NA_character_, text = txt))
    } else {
      msg <- paste("HTTP", res$status_code)
    }
    Sys.sleep(i)
  }
  list(status = "request_failed", message = msg, text = NA_character_)
}

# One probe: the MAST query of the star and the target list's status, as one dated row (checked_utc first). `control_sector` is
# the sector the pipeline searched (the claims file's `sector`). `fetch_text` and `http_status` are injected so tests make no
# request. cfg: tic_api_url, download_tries, download_timeout_s, confirm_target_list_pattern, forecast_s110_sector,
# other_years_provenance.
s110_watch_probe <- function(tic_id, control_sector, cfg, fetch_text = s110_watch_fetch_text, http_status = s110_watch_http_status,
                             now = Sys.time()) {
  r <- fetch_text(tic_id, cfg)
  ok <- identical(r$status, "ok")
  q <- if (ok) parse_mast_sectors(r$text, tic_id) else list(status = r$status, message = r$message, sectors = empty_sectors())
  pg <- s110_watch_paging(if (ok) r$text else NA_character_)
  url <- sprintf(cfg$confirm_target_list_pattern, as.integer(cfg$forecast_s110_sector))
  h <- http_status(url, cfg$download_timeout_s)
  row <- s110_watch_decide(q, h$code, tic_id, cfg$forecast_s110_sector, cfg$other_years_provenance, control_sector, pg)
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

# One run of the probe as scripts/s110_watch.R makes it: probe, append to `csv`, report, and return the exit status. Any error
# (the request, the log, anything) is INDETERMINATE: exit 3, never 1 (absent), with the error reported.
s110_watch_run <- function(tic_id, control_sector, cfg, csv, probe = s110_watch_probe) {
  tryCatch({
    row <- probe(tic_id, control_sector, cfg)
    s110_watch_append(row, csv)
    message(sprintf("%s: %s (%s); target list HTTP %s; other products: %s", row$checked_utc, row$outcome, row$reason,
                    row$target_list_http, if (nzchar(row$other_products)) row$other_products else "none"))
    s110_watch_exit_status(row$outcome)
  }, error = function(e) {
    message("INDETERMINATE: the probe stopped: ", conditionMessage(e))
    3L
  })
}

# The issue the weekly workflow opens when the probe says present (.github/workflows/s110-watch.yml): list(title, body) from one
# probe row (the last row of the log, whose repository path is `log_path`). The title carries the sector, the star and the product but no date: it is the dedupe key,
# so a second run that still says present finds the issue and opens no other. Stops for a row that is not present, or no row.
s110_watch_issue_text <- function(row, log_path) {
  if (nrow(row) != 1L) {
    cli::cli_abort(c("x" = "There is no probe row to report ({nrow(row)} rows given)."))
  }
  if (!identical(row$outcome, "present")) {
    cli::cli_abort(c("x" = "The probe row says {row$outcome}, not present: no issue text.",
                     "i" = "Only a present result opens an issue."))
  }
  title <- sprintf("Sector %d release watch: a %s light curve of TIC %.0f is on MAST", as.integer(row$sector), row$provenance,
                   row$tic_id)
  body <- c(
    sprintf("The weekly release watch (plan 0037, \"Release watch\") found a %s light curve of TIC %.0f in Sector %d on MAST.",
            row$provenance, row$tic_id, as.integer(row$sector)),
    "",
    "Probe result:",
    sprintf("- checked (UTC): %s", row$checked_utc),
    sprintf("- outcome: %s (%d %s light curve(s) listed)", row$outcome, as.integer(row$n_product), row$provenance),
    sprintf("- reason: %s", row$reason),
    sprintf("- Sector %d QLP target list HTTP status: %s (%s), reported unjudged", as.integer(row$sector), row$target_list_http,
            row$target_list),
    sprintf("- other products of that sector, unjudged: %s",
            if (is.na(row$other_products) || !nzchar(row$other_products)) "none" else paste0("`", gsub("`", "'", row$other_products, fixed = TRUE), "`")),
    "",
    "Next step:",
    "The workflow commits nothing (no push to main). The scoring is still switched off until two reviewed changes land:",
    sprintf("1. A session runs `Rscript --vanilla scripts/s110_watch.R`, which appends the present row to `%s`, and opens a pull request with that row. The fetch gate (`s110_fetch()`) reads the last row of that committed file.", log_path),
    "2. After that pull request merges, the owner switches `s110_score` on in `config.R` through a pull request.",
    "3. When the scoring is on, the owner can disable the s110-watch workflow (Actions tab, s110-watch, Disable workflow): it has nothing left to watch.",
    "",
    "This issue is opened once: the workflow finds it by its exact title and opens no second one, open or closed.")
  list(title = title, body = paste(body, collapse = "\n"))
}
