# The one way to run the test suite (CI, the owner and agents all call this).
#
#   Rscript scripts/run_tests.R                      the whole suite
#   Rscript scripts/run_tests.R 'ccd|segments'       only the files whose name (without
#                                                    "test-" and ".R") matches the regex
#   Rscript scripts/run_tests.R --all                also run dashboard-timing (CI does)
#   Rscript scripts/run_tests.R --dir <tests dir>    another test directory (the runner's own tests)
#   Rscript scripts/run_tests.R --by-file <csv path> also write one row per test file to that CSV:
#                                                    file, passed, failed, skipped, error (the same
#                                                    test_dir() result as TOTALS, which they sum to;
#                                                    a header-only file when the run gave no results)
#
# The last line is always
#   TOTALS failed=<n> error=<n> skipped=<n> passed=<n>
# computed from the test_dir() result, and the exit status says what it means:
#   0  no failure, no error, at least one test passed
#   1  at least one failure or error
#   3  INDETERMINATE: the run produced no results (no test files, nothing passed, or the
#      run itself stopped). The totals are then NA or all zero; this is not a pass.
# (2 would be a usage error: an unknown option.)
#
# Settings that used to be retyped on every command line live here and only here:
#   NOT_CRAN=true   without it testthat skips every snapshot test
#   reporter        "summary"
#   stop_on_failure FALSE: the run always finishes and prints the totals; the exit status
#                   is decided here, not by testthat. (CI used stop_on_failure = TRUE; that
#                   also runs every file before it stops, so it never stopped early, and
#                   the exit status is the same: nonzero on any failure.)
#   dashboard-timing is skipped unless --all: it times the dashboard in a real Chrome
#   (test-dashboard-timing.R, skip_without_browser()), so it is a local, machine-dependent
#   measurement; CHANGELOG.md records every full-suite run with "dashboard-timing excluded
#   because it needs Chrome". CI passes --all because its Chrome-free tests (node only)
#   run there and the browser ones skip themselves.

args <- commandArgs(trailingOnly = TRUE)
all_files <- FALSE
dir <- NULL
user_filter <- NULL
by_file <- NULL
i <- 1L
while (i <= length(args)) {
  a <- args[[i]]
  if (a == "--all") {
    all_files <- TRUE
  } else if (a == "--dir" && i < length(args)) {
    i <- i + 1L
    dir <- args[[i]]
  } else if (a == "--by-file" && i < length(args)) {
    i <- i + 1L
    by_file <- args[[i]]
  } else if (startsWith(a, "--")) {
    cat("usage: Rscript scripts/run_tests.R [--all] [--dir <tests dir>] [--by-file <csv path>] [filter regex]\n")
    cat("TOTALS failed=NA error=NA skipped=NA passed=NA\n")
    quit(save = "no", status = 2L)
  } else {
    user_filter <- a
  }
  i <- i + 1L
}

if (is.null(dir)) {
  file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  root <- normalizePath(file.path(dirname(sub("^--file=", "", file_arg[1L])), ".."))
  setwd(root)
  dir <- "tests/testthat"
}

Sys.setenv(NOT_CRAN = "true")

filter <- if (!is.null(user_filter)) user_filter else NULL
if (!all_files) {
  filter <- paste0("^(?!dashboard-timing)", if (is.null(filter)) ".*" else paste0("(?:", filter, ")"))
}

res <- tryCatch(
  as.data.frame(testthat::test_dir(
    dir, filter = filter, perl = TRUE, reporter = "summary", stop_on_failure = FALSE
  )),
  error = function(e) {
    cat("\nINDETERMINATE: the test run stopped: ", conditionMessage(e), "\n", sep = "")
    NULL
  }
)

# One row per test file from the same result: the counts TOTALS adds up. `skipped` and `error` count tests, as in TOTALS.
write_by_file <- function(res, path) {
  tab <- if (is.null(res) || nrow(res) == 0L) {
    data.frame(file = character(), passed = integer(), failed = integer(), skipped = integer(), error = integer())
  } else {
    do.call(rbind, lapply(split(res, res$file), function(d) {
      data.frame(file = d$file[1L], passed = sum(d$passed), failed = sum(d$failed), skipped = sum(d$skipped), error = sum(d$error))
    }))
  }
  utils::write.csv(tab, path, row.names = FALSE)
}
if (!is.null(by_file)) {
  write_by_file(res, by_file)
}

if (is.null(res)) {
  cat("TOTALS failed=NA error=NA skipped=NA passed=NA\n")
  quit(save = "no", status = 3L)
}
failed <- sum(res$failed)
errors <- sum(res$error)
skipped <- sum(res$skipped)
passed <- sum(res$passed)
cat(sprintf("TOTALS failed=%d error=%d skipped=%d passed=%d\n", failed, errors, skipped, passed))
status <- if (failed + errors > 0) 1L else if (passed < 1) 3L else 0L
quit(save = "no", status = status)
