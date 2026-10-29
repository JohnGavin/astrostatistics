testthat::local_edition(3)

timing_script <- file.path(project_root, "scripts", "time_dashboard.mjs")
timing_node_test <- file.path(project_root, "dashboard", "tests", "timing.test.mjs")

# A timing file as scripts/time_dashboard.mjs writes it (two pages, two runs; the
# second star run produced no time).
timing_fixture <- function() {
  list(
    started_utc = "2026-10-29T16:00:00Z", tic = "1", chrome = "Chrome/1", verdict = "FAIL",
    pages = list(
      list(page = "sector", status = "PASS", median_ms = 2000, limit_ms = 5000, runs = list(
        list(run = 1, ms = 2100, bytes = 1500000),
        list(run = 2, ms = 1900, bytes = 1490000))),
      list(page = "star", status = "INDETERMINATE", limit_ms = 2000, runs = list(
        list(run = 1, ms = 2400.4, bytes = 1800000),
        list(run = 2, ms = NA, error = "not ready", bytes = NA)))
    )
  )
}
write_timing_fixture <- function(x, path) {
  writeLines(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null", digits = NA), path)
  path
}

test_that("the loading-time judge passes its node tests", {
  skip_if(!nzchar(Sys.which("node")), "node is not available")
  out <- suppressWarnings(system2("node", c("--test", shQuote(timing_node_test)), stdout = TRUE, stderr = TRUE))
  expect_null(attr(out, "status"), info = paste(out, collapse = "\n"))
  expect_true(any(grepl("fail 0$", out)))
  expect_true(any(grepl("pass [1-9][0-9]*$", out)))
})

test_that("a timing file becomes one run-log row per page and cold load", {
  f <- write_timing_fixture(timing_fixture(), withr::local_tempfile(fileext = ".json"))
  res <- read_dashboard_timing(f)
  rows <- dashboard_timing_rows(res, git_sha = "abc123", timestamp_utc = "2026-10-29T16:05:00Z")
  expect_identical(names(rows), RUN_LOG_COLUMNS)
  expect_true(all(rows$stage == "dashboard"))
  expect_snapshot(print(as.data.frame(rows[, c("run", "step", "seconds_sum", "bytes_in")]), row.names = FALSE))
  # a run with no time is kept with an empty value, not dropped
  expect_true(is.na(rows$seconds_sum[rows$step == "page:star" & grepl("-r2$", rows$run)]))
  # and the rows go into the shared log without disturbing it
  d <- withr::local_tempdir()
  csv <- file.path(d, "run_log.csv")
  append_run_log(rows, csv, d)
  expect_equal(nrow(utils::read.csv(csv)), 4L)
  expect_error(append_run_log(rows, csv, d), "already holds rows")
})

test_that("a missing, malformed or empty timing file is refused with a reason", {
  expect_error(read_dashboard_timing(file.path(withr::local_tempdir(), "none.json")), "No timing file")
  bad <- withr::local_tempfile(fileext = ".json")
  writeLines("{not json", bad)
  expect_error(read_dashboard_timing(bad), "not valid JSON")
  no_pages <- write_timing_fixture(list(started_utc = "2026-10-29T16:00:00Z", verdict = "PASS", pages = list()), withr::local_tempfile(fileext = ".json"))
  expect_snapshot(error = TRUE, read_dashboard_timing(no_pages))
  wrong <- timing_fixture()
  wrong$verdict <- "GOOD"
  expect_error(read_dashboard_timing(write_timing_fixture(wrong, withr::local_tempfile(fileext = ".json"))), "PASS, FAIL or INDETERMINATE")
})

# ---- the harness itself, against a fixture site (needs node and Chrome) ------------------------------
fixture_site <- function(star_ready = TRUE, env = parent.frame()) {
  d <- withr::local_tempdir(.local_envir = env)
  page <- function(ready) {
    c("<!doctype html><html><body><p>fixture</p><script>",
      if (ready) 'setTimeout(function () { document.body.dataset.readyMs = String(Math.round(performance.now())); document.body.dataset.ready = "1"; }, 50);',
      "</script></body></html>")
  }
  writeLines(page(TRUE), file.path(d, "index.html"))
  writeLines(page(star_ready), file.path(d, "star.html"))
  writeLines(page(TRUE), file.path(d, "signal.html"))
  d
}
run_timing <- function(args) {
  out <- suppressWarnings(system2("node", c(shQuote(timing_script), args), stdout = TRUE, stderr = TRUE))
  list(out = out, status = attr(out, "status") %||% 0L)
}
skip_without_browser <- function() {
  skip_if(!nzchar(Sys.which("node")), "node is not available")
  skip_if(!file.exists("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome") &&
            !nzchar(Sys.getenv("CHROME")), "Chrome is not available")
}

test_that("the harness times a page that signals it is ready, and writes a file the recorder accepts", {
  skip_without_browser()
  site <- fixture_site()
  json <- withr::local_tempfile(fileext = ".json")
  r <- run_timing(c("--site", shQuote(site), "--pages", "sector,star", "--runs", "1", "--json", shQuote(json)))
  expect_identical(r$status, 0L, info = paste(r$out, collapse = "\n"))
  res <- read_dashboard_timing(json)
  expect_identical(res$verdict, "PASS")
  expect_setequal(vapply(res$pages, function(p) p$page, character(1)), c("sector", "star"))
  ms <- vapply(res$pages, function(p) p$runs[[1]]$ms, numeric(1))
  expect_true(all(ms >= 50 & ms < 5000), info = paste(ms, collapse = ", "))   # the 50 ms the fixture waits, plus load
})

test_that("the harness can fail and can refuse: an impossible limit gives 1, a page that never becomes ready gives 3", {
  skip_without_browser()
  r1 <- run_timing(c("--site", shQuote(fixture_site()), "--pages", "star", "--runs", "1", "--limit", "star=1"))
  expect_identical(r1$status, 1L, info = paste(r1$out, collapse = "\n"))
  expect_true(any(grepl("verdict: FAIL", r1$out)))
  r3 <- run_timing(c("--site", shQuote(fixture_site(star_ready = FALSE)), "--pages", "star", "--runs", "1", "--timeout", "1500"))
  expect_identical(r3$status, 3L, info = paste(r3$out, collapse = "\n"))
  expect_true(any(grepl("verdict: INDETERMINATE", r3$out)))
  r2 <- run_timing(c("--pages", "details"))
  expect_identical(r2$status, 2L)
  empty <- withr::local_tempdir()
  r4 <- run_timing(c("--site", shQuote(empty), "--pages", "star", "--runs", "1"))
  expect_identical(r4$status, 3L)
})
