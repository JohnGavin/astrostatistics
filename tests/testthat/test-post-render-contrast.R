testthat::local_edition(3)

# scripts/post_render_contrast.sh is the Quarto post-render step: it runs the
# contrast checker kept outside this repository, or says it skipped it.

wrapper <- file.path(project_root, "scripts", "post_render_contrast.sh")

# Runs the wrapper with CONTRAST_CHECK_SCRIPT set (a fake checker or a missing path)
# and HOME pointing at an empty directory, so the default location is never found.
run_wrapper <- function(checker) {
  home <- withr::local_tempdir(.local_envir = parent.frame())
  res <- processx::run("bash", wrapper,
    env = c("current", CONTRAST_CHECK_SCRIPT = checker, HOME = home),
    error_on_status = FALSE)
  res
}

fake_checker <- function(exit_code, frame = parent.frame()) {
  d <- withr::local_tempdir(.local_envir = frame)
  path <- file.path(d, "checker.sh")
  writeLines(c("#!/usr/bin/env bash", "echo FAKE-CHECKER-RAN", sprintf("exit %d", exit_code)), path)
  Sys.chmod(path, "755")
  path
}

test_that("a checker that passes: the wrapper runs it and exits 0", {
  skip_if(Sys.which("bash") == "", "bash is not available")
  res <- run_wrapper(fake_checker(0))
  expect_identical(res$status, 0L)
  expect_match(res$stdout, "FAKE-CHECKER-RAN", fixed = TRUE)
  expect_false(grepl("SKIPPED", res$stderr, fixed = TRUE))
})

test_that("a checker that fails: the wrapper exits with its code", {
  skip_if(Sys.which("bash") == "", "bash is not available")
  res <- run_wrapper(fake_checker(1))
  expect_identical(res$status, 1L)
  expect_match(res$stdout, "FAKE-CHECKER-RAN", fixed = TRUE)
})

test_that("no checker: the wrapper says it skipped the check and exits 0", {
  skip_if(Sys.which("bash") == "", "bash is not available")
  res <- run_wrapper(file.path(tempdir(), "no-such-checker.sh"))
  expect_identical(res$status, 0L)
  expect_match(res$stderr, "contrast check SKIPPED: checker not found (set CONTRAST_CHECK_SCRIPT)", fixed = TRUE)
  expect_false(grepl("pass", paste(res$stdout, res$stderr), ignore.case = TRUE))
})

test_that("no tracked source names a path on one machine", {
  skip_if(Sys.which("git") == "", "git is not available")
  tracked <- suppressWarnings(system2("git", c("-C", shQuote(project_root), "ls-files",
    "dashboard", "scripts", "R", "':(glob)*.R'", "':(glob)*.yml'", "':!scripts/archive'"), stdout = TRUE, stderr = FALSE))
  skip_if(length(tracked) == 0L, "not a git checkout, or no tracked files")
  tracked <- tracked[file.exists(file.path(project_root, tracked))]
  # a path under /Users/ only exists on the owner's laptop
  hits <- Filter(function(f) any(grepl("/Users/", readLines(file.path(project_root, f), warn = FALSE), fixed = TRUE)), tracked)
  expect_length(hits, 0)
})
