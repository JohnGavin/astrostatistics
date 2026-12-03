testthat::local_edition(3)

# Plan 0037, release watch: is a QLP Sector 110 light curve of the star on MAST? Tests use fixtures and stubs, never live HTTP.
# mast_absent.json is a real MAST catalogue reply for the star, saved when this test was written (no Sector 110 product).
# The "present" reply is that reply with one invented row added.

fixture <- function(...) file.path(project_root, "tests", "testthat", "fixtures", "s110_watch", ...)
absent_text <- function() paste(readLines(fixture("mast_absent.json"), warn = FALSE), collapse = "\n")
tic_w <- function() read_control_claims(file.path(project_root, CONFIG$control_claims_file))$tic_id[1]
with_rows <- function(text, rows) {
  j <- jsonlite::fromJSON(text, simplifyVector = FALSE)
  j$data <- c(j$data, rows)
  as.character(jsonlite::toJSON(j, auto_unbox = TRUE, digits = NA))
}
s110_row <- function(provenance, exptime) {
  list(dataproduct_type = "timeseries", obs_collection = "HLSP", provenance_name = provenance, sequence_number = 110,
       t_exptime = exptime, t_min = 61344.5, target_name = sprintf("%.0f", tic_w()))
}
decide <- function(text, http = 404L) {
  s110_watch_decide(parse_mast_sectors(text, tic_w()), http, tic_w(), CONFIG$forecast_s110_sector, CONFIG$other_years_provenance)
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
                           CONFIG$forecast_s110_sector, CONFIG$other_years_provenance)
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
  row <- s110_watch_probe(tic_w(), cfg,
                          fetch_mast = function(tic, cfg) parse_mast_sectors(absent_text(), tic),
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
