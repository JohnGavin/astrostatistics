testthat::local_edition(3)

# Plan 0034, finding 5: a file git tracks is knowable, so its absence is a FAILURE, never a skip.

# Run a throwaway test file (after sourcing the helper) and return its result table.
run_throwaway <- function(body) {
  f <- file.path(withr::local_tempdir(.local_envir = parent.frame()), "test-throwaway.R")
  writeLines(c(sprintf('source("%s")', file.path(project_root, "tests", "testthat", "helper-tracked-files.R")), body), f)
  as.data.frame(testthat::test_file(f, reporter = "silent", stop_on_failure = FALSE))
}

test_that("expect_tracked(): a missing file is one failure, the lines after a return() do not run, an existing file passes", {
  missing <- run_throwaway(c(
    'test_that("m", {',
    '  if (!expect_tracked("no/such/tracked_table.csv")) return(invisible())',
    '  expect_true(FALSE)      # must not run: the input is missing (two lines, so a plant that lets them run changes the count)',
    '  expect_true(FALSE)',
    '})'
  ))
  expect_identical(sum(missing$failed), 1L)
  expect_identical(sum(missing$skipped), 0L)
  expect_identical(sum(missing$error), 0L)
  present <- run_throwaway(c(
    sprintf('test_that("p", { expect_true(expect_tracked("%s")) })', file.path(project_root, "config.R"))
  ))
  expect_identical(sum(present$failed), 0L)
  expect_identical(sum(present$passed), 2L)
  # every missing name is reported, so the failure says which file
  two <- run_throwaway(c('test_that("t", { expect_false(isTRUE(expect_tracked(c("a_missing.csv", "b_missing.csv")))) })'))
  expect_identical(sum(two$failed), 1L)
})

test_that("no test skips on the existence of a file that git tracks", {
  files <- list.files(file.path(project_root, "tests", "testthat"), pattern = "^test-.*\\.R$", full.names = TRUE)
  expect_gt(length(files), 50)
  # Things git does not track, so a skip on them is allowed (and judged by tests/expected_skips.csv): the Chrome
  # binary, the _targets store, data/, a built artifact or site. test-b110.R belongs to PR #27 (branch b-s110-test).
  allowed <- c("Google Chrome", "meta", "data/", "stars.parquet", "index.html", "_site", "_artifact")
  exempt_files <- "test-b110.R"
  hits <- character()
  for (f in files[!basename(files) %in% exempt_files]) {
    ln <- readLines(f, warn = FALSE)
    is_skip <- grepl("skip(_if_not|_if)?\\(.*(file|dir)\\.exists", ln)
    ok <- vapply(ln, function(l) any(vapply(allowed, grepl, logical(1), x = l, fixed = TRUE)), logical(1))
    bad <- which(is_skip & !ok)
    if (length(bad)) hits <- c(hits, sprintf("%s:%d: %s", basename(f), bad, trimws(ln[bad])))
  }
  expect_identical(hits, character(0))
})
