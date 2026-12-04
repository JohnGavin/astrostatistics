testthat::local_edition(3)

# Plan 0037, release watch: is a QLP Sector 110 light curve of the star on MAST? Tests use fixtures and stubs, never live HTTP.
# mast_absent.json is a real MAST catalogue reply for the star, saved when this test was written (no Sector 110 product).
# The "present" reply is that reply with one invented row added.

fixture <- function(...) file.path(project_root, "tests", "testthat", "fixtures", "s110_watch", ...)
absent_text <- function() paste(readLines(fixture("mast_absent.json"), warn = FALSE), collapse = "\n")
claims_w <- function() read_control_claims(file.path(project_root, CONFIG$control_claims_file))
tic_w <- function() claims_w()$tic_id[1]
# the positive control's sector: the sector the pipeline searched, read from the claims file (never typed here)
control_w <- function() claims_w()$sector[1]
# rows added to a reply keep its paging consistent (an invented row is part of a complete reply)
with_rows <- function(text, rows) {
  j <- jsonlite::fromJSON(text, simplifyVector = FALSE)
  j$data <- c(j$data, rows)
  j$paging$rows <- length(j$data)
  j$paging$rowsFiltered <- length(j$data)
  j$paging$rowsTotal <- length(j$data)
  as.character(jsonlite::toJSON(j, auto_unbox = TRUE, digits = NA))
}
set_paging <- function(text, ...) {
  j <- jsonlite::fromJSON(text, simplifyVector = FALSE)
  j$paging <- utils::modifyList(j$paging, list(...))
  as.character(jsonlite::toJSON(j, auto_unbox = TRUE, digits = NA, null = "null"))
}
s110_row <- function(provenance, exptime) {
  list(dataproduct_type = "timeseries", obs_collection = "HLSP", provenance_name = provenance, sequence_number = 110,
       t_exptime = exptime, t_min = 61344.5, target_name = sprintf("%.0f", tic_w()))
}
decide <- function(text, http = 404L) {
  s110_watch_decide(parse_mast_sectors(text, tic_w()), http, tic_w(), CONFIG$forecast_s110_sector, CONFIG$other_years_provenance,
                    control_w(), s110_watch_paging(text))
}

test_that("the real reply lists the star's earlier sectors and no Sector 110 product: absent", {
  q <- parse_mast_sectors(absent_text(), tic_w())
  expect_identical(q$status, "ok")
  expect_true(all(c(6L, 32L, 98L) %in% q$sectors$sector)) # the parser read real rows (an empty parse would also say absent)
  r <- decide(absent_text())
  expect_identical(r$outcome, "absent")
  expect_identical(r$n_product, 0L)
  expect_identical(r$target_list, "absent")
  expect_identical(s110_watch_exit_status(r$outcome), 1L)
})

test_that("a QLP Sector 110 row of the star: present (exit 0); a non-QLP row alone stays absent and is reported", {
  p <- decide(with_rows(absent_text(), list(s110_row(CONFIG$other_years_provenance, 200))), http = 200L)
  expect_identical(p$outcome, "present")
  expect_identical(p$n_product, 1L)
  expect_identical(p$target_list, "present")
  expect_identical(s110_watch_exit_status(p$outcome), 0L)
  s <- decide(with_rows(absent_text(), list(s110_row("SPOC", 120))))
  expect_identical(s$outcome, "absent")
  expect_match(s$other_products, "SPOC")
})

test_that("a failed or unreadable reply is INDETERMINATE (exit 3), never absent", {
  junk <- decide("<html>Service unavailable</html>")
  expect_identical(junk$outcome, "INDETERMINATE")
  expect_identical(s110_watch_exit_status(junk$outcome), 3L)
  err <- s110_watch_decide(list(status = "request_failed", message = "HTTP 503", sectors = empty_sectors()), 404L, tic_w(),
                           CONFIG$forecast_s110_sector, CONFIG$other_years_provenance, control_w(), s110_watch_paging(NA_character_))
  expect_identical(err$outcome, "INDETERMINATE")
  expect_match(err$reason, "HTTP 503")
  bad <- with_rows(absent_text(), list())
  bad <- sub('"status":"COMPLETE"', '"status":"ERROR"', bad, fixed = TRUE)
  expect_identical(decide(bad)$outcome, "INDETERMINATE")
})

test_that("the target list status: 200 present, 404 absent, anything else INDETERMINATE; it never decides the outcome", {
  expect_identical(s110_watch_list_status(200L), "present")
  expect_identical(s110_watch_list_status(404L), "absent")
  expect_identical(s110_watch_list_status(503L), "INDETERMINATE")
  expect_identical(s110_watch_list_status(NA_integer_), "INDETERMINATE")
  expect_identical(decide(absent_text(), http = 200L)$outcome, "absent")
  expect_identical(s110_watch_exit_status("something else"), 3L)
})

test_that("the probe (stubbed HTTP) returns one dated row; the log is appended, never rewritten", {
  cfg <- list(tic_api_url = "https://example.invalid/api", download_tries = 1L, download_timeout_s = 1,
              confirm_target_list_pattern = CONFIG$confirm_target_list_pattern, forecast_s110_sector = CONFIG$forecast_s110_sector,
              other_years_provenance = CONFIG$other_years_provenance)
  seen <- new.env()
  row <- s110_watch_probe(tic_w(), control_w(), cfg,
                          fetch_text = function(tic, cfg) list(status = "ok", message = NA_character_, text = absent_text()),
                          http_status = function(url, timeout_s) {
                            seen$url <- url
                            list(code = 404L, message = NA_character_)
                          },
                          now = as.POSIXct("2026-12-03 10:00:00", tz = "UTC"))
  expect_identical(seen$url, sprintf(CONFIG$confirm_target_list_pattern, CONFIG$forecast_s110_sector))
  expect_identical(row$checked_utc, "2026-12-03T10:00:00Z")
  expect_identical(row$outcome, "absent")
  csv <- withr::local_tempfile(fileext = ".csv")
  s110_watch_append(row, csv)
  s110_watch_append(row, csv)
  back <- utils::read.csv(csv, stringsAsFactors = FALSE)
  expect_identical(nrow(back), 2L)
  expect_identical(names(back), names(row))
  # a log with other columns is not appended to
  writeLines("a,b", csv)
  expect_error(s110_watch_append(row, csv), "columns")
})

test_that("the committed probe record exists and every row's outcome is one of the three", {
  csv <- file.path(project_root, "plans", paste0(CONFIG$s110_watch_stem, ".csv"))
  expect_true(file.exists(csv))
  x <- utils::read.csv(csv, stringsAsFactors = FALSE)
  expect_gte(nrow(x), 1L)
  expect_true(all(x$outcome %in% c("present", "absent", "INDETERMINATE")))
  expect_true(all(grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$", x$checked_utc)))
})

# ---- positive control (plan 0037, dated note of 2026-12-03, item 6) --------------------------------------------------------

test_that("the saved reply passes the positive control: it lists the star's searched QLP sector and is complete", {
  pg <- s110_watch_paging(absent_text())
  expect_identical(pg$rows_total, pg$rows_returned)
  expect_gt(pg$rows_returned, 0L)
  r <- decide(absent_text())
  expect_identical(r$outcome, "absent")
  expect_match(r$reason, sprintf("positive control.*sector %d", as.integer(control_w())))
})

test_that("an empty COMPLETE reply is INDETERMINATE (the control's sector is missing), never absent", {
  empty <- '{"status":"COMPLETE","msg":"","data":[],"fields":[],"paging":{"page":1,"pageSize":0,"pagesFiltered":0,"rows":0,"rowsFiltered":0,"rowsTotal":0}}'
  expect_identical(parse_mast_sectors(empty, tic_w())$status, "ok") # the parser alone would call it a valid reply
  r <- decide(empty)
  expect_identical(r$outcome, "INDETERMINATE")
  expect_match(r$reason, sprintf("positive control.*sector %d", as.integer(control_w())))
  expect_identical(s110_watch_exit_status(r$outcome), 3L)
})

test_that("a truncated reply (paging.rowsTotal above the rows returned), or one without paging, is INDETERMINATE", {
  n <- s110_watch_paging(absent_text())$rows_returned
  r <- decide(set_paging(absent_text(), rowsTotal = n + 50L))
  expect_identical(r$outcome, "INDETERMINATE")
  expect_match(r$reason, "truncated")
  j <- jsonlite::fromJSON(absent_text(), simplifyVector = FALSE)
  j$paging <- NULL
  r2 <- decide(as.character(jsonlite::toJSON(j, auto_unbox = TRUE, digits = NA)))
  expect_identical(r2$outcome, "INDETERMINATE")
  expect_match(r2$reason, "paging")
  # a truncated reply that does list a Sector 110 QLP row is still INDETERMINATE: the control decides first
  p <- decide(set_paging(with_rows(absent_text(), list(s110_row(CONFIG$other_years_provenance, 200))), rowsTotal = 99L), http = 200L)
  expect_identical(p$outcome, "INDETERMINATE")
})

# ---- the script never says "absent" on an error (dated note item 6) -----------------------------------------------------------

test_that("s110_watch_run(): an error (a log with other columns) is INDETERMINATE, exit 3, and the log is untouched", {
  csv <- withr::local_tempfile(fileext = ".csv")
  writeLines("a,b", csv)
  row_fn <- function(tic_id, control_sector, cfg) {
    s110_watch_probe(tic_id, control_sector, cfg,
                     fetch_text = function(tic, cfg) list(status = "ok", message = NA_character_, text = absent_text()),
                     http_status = function(url, timeout_s) list(code = 404L, message = NA_character_),
                     now = as.POSIXct("2026-12-03 10:00:00", tz = "UTC"))
  }
  expect_identical(suppressMessages(s110_watch_run(tic_w(), control_w(), CONFIG, csv, probe = row_fn)), 3L)
  expect_identical(readLines(csv), "a,b")
  expect_message(s110_watch_run(tic_w(), control_w(), CONFIG, csv, probe = row_fn), "INDETERMINATE")
  # the same run on a good log appends and returns the outcome's status
  ok <- withr::local_tempfile(fileext = ".csv")
  expect_identical(suppressMessages(s110_watch_run(tic_w(), control_w(), CONFIG, ok, probe = row_fn)), 1L)
  expect_identical(nrow(utils::read.csv(ok)), 1L)
})

test_that("scripts/s110_watch.R: an error before the probe (a broken config.R) exits 3, never 1", {
  root <- withr::local_tempdir()
  dir.create(file.path(root, "scripts"))
  file.copy(file.path(project_root, "scripts", "s110_watch.R"), file.path(root, "scripts", "s110_watch.R"))
  writeLines('stop("a broken config for the test")', file.path(root, "config.R"))
  rscript <- file.path(R.home("bin"), "Rscript")
  out <- suppressWarnings(system2(rscript, c("--vanilla", shQuote(file.path(root, "scripts", "s110_watch.R"))), stdout = TRUE,
                                  stderr = TRUE))
  expect_identical(attr(out, "status"), 3L)
  expect_true(any(grepl("INDETERMINATE", out)))
  expect_false(file.exists(file.path(root, "plans")))
})
