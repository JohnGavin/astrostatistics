testthat::local_edition(3)

# Plan 0034, finding 9: download_with_retry() (R/fetch.R) was always replaced by a test; its status handling
# (200 is ok, any other code and any error is retried, the last message is kept) had no test. These tests
# let the real function run with curl::curl_fetch_disk mocked (helper-curl-mock.R) and Sys.sleep shadowed.
#
# The function sleeps `i` seconds after EVERY failed try, the last one included (R/fetch.R:97), so three
# failures wait 1 + 2 + 3 = 6 s. The tests record the waits instead of paying them, and assert them, which pins
# that rule. (R/fetch.R is not edited: a built target calls it.)

# Shadow Sys.sleep in the global environment, where download_with_retry() lives; returns the log of waits.
local_sleep_log <- function(frame = parent.frame()) {
  log <- new.env()
  log$waits <- numeric()
  assign("Sys.sleep", function(time) log$waits <- c(log$waits, time), envir = globalenv())
  withr::defer(rm("Sys.sleep", envir = globalenv()), envir = frame)
  log
}

test_that("a 503 then a 200 returns ok with the file's size and no message; one wait of 1 s", {
  calls <- mock_curl_sequence(list(503L, 200L))
  slept <- local_sleep_log()
  dest <- withr::local_tempfile()
  r <- download_with_retry("https://example.org/a.fits", dest, tries = 3L, timeout = 5)
  expect_true(r$ok)
  expect_equal(r$bytes, 10)
  expect_equal(r$bytes, unname(file.size(dest)))
  expect_true(is.na(r$message))
  expect_equal(calls$n, 2L)
  expect_equal(slept$waits, 1)
})

test_that("a 200 at once is returned without any wait", {
  calls <- mock_curl_sequence(list(200L))
  slept <- local_sleep_log()
  r <- download_with_retry("https://example.org/a.fits", withr::local_tempfile(), tries = 3L, timeout = 5)
  expect_true(r$ok)
  expect_equal(calls$n, 1L)
  expect_equal(slept$waits, numeric(0))
})

test_that("a 404 is not ok: message 'HTTP 404', no bytes", {
  calls <- mock_curl_sequence(list(404L))
  slept <- local_sleep_log()
  r <- download_with_retry("https://example.org/a.fits", withr::local_tempfile(), tries = 1L, timeout = 5)
  expect_false(r$ok)
  expect_identical(r$message, "HTTP 404")
  expect_equal(r$bytes, 0)
  expect_equal(calls$n, 1L)
  expect_equal(slept$waits, 1)          # the wait follows the last failed try too
})

test_that("a network error is retried and its message kept; an error then a 200 is ok", {
  calls <- mock_curl_sequence(list("Could not resolve host", "Could not resolve host"))
  slept <- local_sleep_log()
  r <- download_with_retry("https://example.org/a.fits", withr::local_tempfile(), tries = 2L, timeout = 5)
  expect_false(r$ok)
  expect_identical(r$message, "Could not resolve host")
  expect_equal(calls$n, 2L)
  expect_equal(slept$waits, c(1, 2))
  calls2 <- mock_curl_sequence(list("Could not resolve host", 200L))
  r2 <- download_with_retry("https://example.org/a.fits", withr::local_tempfile(), tries = 3L, timeout = 5)
  expect_true(r2$ok)
  expect_equal(calls2$n, 2L)
})

test_that("three 503 replies with tries = 3 fail after exactly three calls, waiting 1, 2 and 3 s, keeping the last message", {
  calls <- mock_curl_sequence(list(503L))
  slept <- local_sleep_log()
  r <- download_with_retry("https://example.org/a.fits", withr::local_tempfile(), tries = 3L, timeout = 5)
  expect_false(r$ok)
  expect_identical(r$message, "HTTP 503")
  expect_equal(r$bytes, 0)
  expect_equal(calls$n, 3L)
  expect_equal(slept$waits, c(1, 2, 3))
})
