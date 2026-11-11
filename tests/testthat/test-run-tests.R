testthat::local_edition(3)

# scripts/run_tests.R is the one runner of the suite. Its exit status is the contract:
# 0 all passed, 1 a failure or error, 3 no results (INDETERMINATE), and the last line is
# always TOTALS. These tests run it on tiny synthetic test directories.

runner <- file.path(project_root, "scripts", "run_tests.R")

# Write `files` (a named list: file name -> lines) into a fresh directory.
tiny_tests <- function(files) {
  dir <- withr::local_tempdir(.local_envir = parent.frame())
  for (nm in names(files)) writeLines(files[[nm]], file.path(dir, nm))
  dir
}

run_runner <- function(args) {
  out <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"),
                                  c("--vanilla", shQuote(runner), args),
                                  stdout = TRUE, stderr = TRUE))
  list(out = out, status = attr(out, "status") %||% 0L, last = utils::tail(out, 1L))
}

test_that("all tests pass: exit 0 and a TOTALS line", {
  d <- tiny_tests(list("test-a.R" = c('test_that("one", { expect_true(TRUE) })',
                                      'test_that("two", { expect_equal(1 + 1, 2) })')))
  r <- run_runner(c("--dir", shQuote(d)))
  expect_identical(r$status, 0L, info = paste(r$out, collapse = "\n"))
  expect_identical(r$last, "TOTALS failed=0 error=0 skipped=0 passed=2")
})

test_that("a failing expectation gives exit 1", {
  d <- tiny_tests(list("test-a.R" = c('test_that("ok", { expect_true(TRUE) })',
                                      'test_that("bad", { expect_equal(1, 2) })')))
  r <- run_runner(c("--dir", shQuote(d)))
  expect_identical(r$status, 1L, info = paste(r$out, collapse = "\n"))
  expect_identical(r$last, "TOTALS failed=1 error=0 skipped=0 passed=1")
})

test_that("an error in a test gives exit 1", {
  d <- tiny_tests(list("test-a.R" = c('test_that("ok", { expect_true(TRUE) })',
                                      'test_that("boom", { stop("boom") })')))
  r <- run_runner(c("--dir", shQuote(d)))
  expect_identical(r$status, 1L, info = paste(r$out, collapse = "\n"))
  expect_match(r$last, "^TOTALS failed=0 error=1 ")
})

test_that("an empty test directory gives exit 3 (INDETERMINATE), not a pass", {
  d <- tiny_tests(list())
  r <- run_runner(c("--dir", shQuote(d)))
  expect_identical(r$status, 3L, info = paste(r$out, collapse = "\n"))
  expect_identical(r$last, "TOTALS failed=NA error=NA skipped=NA passed=NA")
})

test_that("a directory whose tests are all skipped passed nothing: exit 3", {
  d <- tiny_tests(list("test-a.R" = 'test_that("skipped", { skip("no") })'))
  r <- run_runner(c("--dir", shQuote(d)))
  expect_identical(r$status, 3L, info = paste(r$out, collapse = "\n"))
  expect_identical(r$last, "TOTALS failed=0 error=0 skipped=1 passed=0")
})

test_that("a filter regex selects files, dashboard-timing is skipped unless --all, an unknown option is a usage error", {
  d <- tiny_tests(list("test-a.R" = 'test_that("a", { expect_true(TRUE) })',
                       "test-b.R" = 'test_that("b", { expect_equal(1, 2) })',
                       "test-dashboard-timing.R" = 'test_that("t", { expect_true(TRUE) })'))
  only_a <- run_runner(c("--dir", shQuote(d), "^a$"))
  expect_identical(only_a$status, 0L, info = paste(only_a$out, collapse = "\n"))
  expect_identical(only_a$last, "TOTALS failed=0 error=0 skipped=0 passed=1")
  # default: a and b, not dashboard-timing (1 passed + 1 failed)
  dflt <- run_runner(c("--dir", shQuote(d)))
  expect_identical(dflt$last, "TOTALS failed=1 error=0 skipped=0 passed=1")
  # --all adds dashboard-timing (2 passed + 1 failed)
  all <- run_runner(c("--dir", shQuote(d), "--all"))
  expect_identical(all$last, "TOTALS failed=1 error=0 skipped=0 passed=2")
  bad <- run_runner("--nope")
  expect_identical(bad$status, 2L)
})

test_that("--by-file writes one row per test file that sums to TOTALS; the TOTALS line and the exit status do not change", {
  d <- tiny_tests(list("test-a.R" = c('test_that("one", { expect_true(TRUE) })', 'test_that("two", { expect_equal(1 + 1, 2) })'),
                       "test-b.R" = c('test_that("ok", { expect_true(TRUE) })', 'test_that("bad", { expect_equal(1, 2) })'),
                       "test-c.R" = c('test_that("skipped", { skip("no") })', 'test_that("boom", { stop("boom") })')))
  csv <- file.path(withr::local_tempdir(), "by_file.csv")
  plain <- run_runner(c("--dir", shQuote(d)))
  r <- run_runner(c("--dir", shQuote(d), "--by-file", shQuote(csv)))
  expect_identical(r$last, plain$last)                                    # TOTALS unchanged
  expect_identical(r$status, plain$status)
  expect_identical(r$status, 1L)
  tab <- utils::read.csv(csv, stringsAsFactors = FALSE)
  expect_identical(names(tab), c("file", "passed", "failed", "skipped", "error"))
  expect_equal(nrow(tab), 3L)
  expect_identical(sort(tab$file), c("test-a.R", "test-b.R", "test-c.R"))
  by <- function(f, col) tab[[col]][tab$file == f]
  expect_equal(c(by("test-a.R", "passed"), by("test-a.R", "failed")), c(2, 0))
  expect_equal(c(by("test-b.R", "passed"), by("test-b.R", "failed")), c(1, 1))
  expect_equal(c(by("test-c.R", "skipped"), by("test-c.R", "error")), c(1, 1))
  # the rows add up to the TOTALS line
  tot <- as.numeric(regmatches(r$last, gregexpr("[0-9]+", r$last))[[1L]])      # failed, error, skipped, passed
  expect_equal(c(sum(tab$failed), sum(tab$error), sum(tab$skipped), sum(tab$passed)), tot)
})

test_that("--by-file on a run with no results writes a header-only table and still exits 3; --by-file with no path is a usage error", {
  d <- tiny_tests(list())
  csv <- file.path(withr::local_tempdir(), "none.csv")
  r <- run_runner(c("--dir", shQuote(d), "--by-file", shQuote(csv)))
  expect_identical(r$status, 3L)
  expect_identical(r$last, "TOTALS failed=NA error=NA skipped=NA passed=NA")
  expect_true(file.exists(csv))
  expect_equal(nrow(utils::read.csv(csv)), 0L)
  expect_identical(names(utils::read.csv(csv)), c("file", "passed", "failed", "skipped", "error"))
  expect_identical(run_runner(c("--dir", shQuote(d), "--by-file"))$status, 2L)
})
