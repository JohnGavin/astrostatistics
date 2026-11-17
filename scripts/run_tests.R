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
#   Rscript scripts/run_tests.R --expected-skips <csv>   the skip allow-list (default tests/expected_skips.csv)
#   Rscript scripts/run_tests.R --skips-report <csv>     also write every skip (file, test, reason, environment,
#                                                    listed) to that CSV, and print the allow-list entries that
#                                                    never fired; this changes no exit status
#
# The last line is always
#   TOTALS failed=<n> error=<n> skipped=<n> passed=<n>
# computed from the test_dir() result, and the exit status says what it means:
#   0  PASS: no failure, no error, at least one test passed, and EVERY skip is on the allow-list for
#      this environment
#   1  FAIL: at least one failure or error (a red test is decided, so this wins over 3)
#   3  INDETERMINATE: the run produced no results (no test files, nothing passed, or the run itself
#      stopped), OR at least one skip is not on the allow-list, OR the allow-list could not be used
#      (missing, wrong columns, an unknown environment, an empty why, a catch-all pattern). The totals
#      are then NA or all zero, or a skip could not be shown to be expected; this is not a pass.
#   2  usage error: an unknown option, an option without its path, an unknown ASTRO_TEST_ENV.
# Before the TOTALS line the runner prints
#   SKIPS listed=<n> unlisted=<m> env=<ci|local>
#   UNLISTED SKIP <file>: <test>: <reason>        one line per unlisted skip
# (SKIPS counts skip expectations; TOTALS counts tests that skipped, so the two can differ).
#
# The environment decides which allow-list rows apply: ASTRO_TEST_ENV=ci|local when set (any other
# value is exit 2), else GITHUB_ACTIONS=true means ci, else local. tests/expected_skips.csv has the
# columns file, reason_pattern (a regex matched, unanchored, against testthat's skip message, which
# reads "Reason: <text>"), environment (ci, local or any) and why (one sentence, required). A local run
# that skips what only CI is expected to skip (the data tests) is INDETERMINATE on purpose: it means
# the data vanished. A contributor without data/ runs with ASTRO_TEST_ENV=ci (README.qmd).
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
expected_skips <- NULL
skips_report <- NULL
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
  } else if (a == "--expected-skips" && i < length(args)) {
    i <- i + 1L
    expected_skips <- args[[i]]
  } else if (a == "--skips-report" && i < length(args)) {
    i <- i + 1L
    skips_report <- args[[i]]
  } else if (startsWith(a, "--")) {
    cat("usage: Rscript scripts/run_tests.R [--all] [--dir <tests dir>] [--by-file <csv path>] [--expected-skips <csv path>] [--skips-report <csv path>] [filter regex]\n")
    cat("TOTALS failed=NA error=NA skipped=NA passed=NA\n")
    quit(save = "no", status = 2L)
  } else {
    user_filter <- a
  }
  i <- i + 1L
}

file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
root <- normalizePath(file.path(dirname(sub("^--file=", "", file_arg[1L])), ".."))
if (is.null(dir)) {
  setwd(root)
  dir <- "tests/testthat"
}
if (is.null(expected_skips)) expected_skips <- file.path(root, "tests", "expected_skips.csv")

# The environment the skips are judged in: ASTRO_TEST_ENV, else GITHUB_ACTIONS, else local.
test_env <- Sys.getenv("ASTRO_TEST_ENV", unset = "")
if (!nzchar(test_env)) {
  test_env <- if (identical(Sys.getenv("GITHUB_ACTIONS", unset = ""), "true")) "ci" else "local"
} else if (!test_env %in% c("ci", "local")) {
  cat("usage: ASTRO_TEST_ENV must be ci or local, not '", test_env, "'\n", sep = "")
  cat("TOTALS failed=NA error=NA skipped=NA passed=NA\n")
  quit(save = "no", status = 2L)
}

Sys.setenv(NOT_CRAN = "true")

filter <- if (!is.null(user_filter)) user_filter else NULL
if (!all_files) {
  filter <- paste0("^(?!dashboard-timing)", if (is.null(filter)) ".*" else paste0("(?:", filter, ")"))
}

raw <- tryCatch(
  testthat::test_dir(dir, filter = filter, perl = TRUE, reporter = "summary", stop_on_failure = FALSE),
  error = function(e) {
    cat("\nINDETERMINATE: the test run stopped: ", conditionMessage(e), "\n", sep = "")
    NULL
  }
)
res <- if (is.null(raw)) NULL else as.data.frame(raw)

# Every skip expectation of the un-flattened result (as.data.frame() drops the message).
collect_skips <- function(raw) {
  rows <- list()
  for (t in raw) {
    for (x in t$results) {
      if (inherits(x, "expectation_skip")) {
        rows[[length(rows) + 1L]] <- data.frame(file = t$file, test = t$test, reason = conditionMessage(x),
                                                stringsAsFactors = FALSE)
      }
    }
  }
  if (length(rows) == 0L) data.frame(file = character(), test = character(), reason = character(), stringsAsFactors = FALSE) else do.call(rbind, rows)
}

# Read and validate the allow-list. Returns list(ok, why, rows): rows only when ok.
read_allow_list <- function(path) {
  bad <- function(why) list(ok = FALSE, why = why, rows = NULL)
  if (!file.exists(path)) return(bad(paste("no such file:", path)))
  tab <- tryCatch(utils::read.csv(path, stringsAsFactors = FALSE, colClasses = "character", na.strings = character()),
                  error = function(e) NULL, warning = function(w) NULL)
  if (is.null(tab)) return(bad(paste("cannot be read as a CSV:", path)))
  need <- c("file", "reason_pattern", "environment", "why")
  if (!identical(names(tab), need)) return(bad(paste("columns must be", paste(need, collapse = ", "))))
  if (any(!tab$environment %in% c("ci", "local", "any"))) return(bad("an environment is not ci, local or any"))
  if (any(!nzchar(trimws(tab$why)))) return(bad("an entry has an empty why"))
  if (any(!nzchar(tab$file))) return(bad("an entry has no file"))
  for (k in seq_len(nrow(tab))) {
    pat <- tab$reason_pattern[k]
    ok <- tryCatch({
      grepl(pat, "", perl = TRUE)
      TRUE
    }, error = function(e) FALSE, warning = function(w) FALSE)
    if (!ok) return(bad(paste("an invalid regex:", pat)))
    # a catch-all (matches the empty string, or both of two unrelated probes) would list every skip
    if (!nzchar(pat) || grepl(pat, "", perl = TRUE) ||
        (grepl(pat, "x", perl = TRUE) && grepl(pat, "Reason: probe text 12345 qqqq", perl = TRUE))) {
      return(bad(paste0("a catch-all reason_pattern (", shQuote(pat), ") for ", tab$file[k])))
    }
  }
  list(ok = TRUE, why = "", rows = tab)
}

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

allow <- read_allow_list(expected_skips)
skips <- if (is.null(raw)) collect_skips(list()) else collect_skips(raw)
listed <- rep(NA, nrow(skips))
fired <- integer()
if (allow$ok) {
  rows <- allow$rows[allow$rows$environment %in% c(test_env, "any"), , drop = FALSE]
  listed <- vapply(seq_len(nrow(skips)), function(i) {
    hit <- which(rows$file == skips$file[i] & vapply(rows$reason_pattern, grepl, logical(1), x = skips$reason[i], perl = TRUE))
    fired <<- c(fired, hit)
    length(hit) > 0L
  }, logical(1))
}

if (!is.null(skips_report)) {
  tab <- data.frame(file = skips$file, test = skips$test, reason = skips$reason, environment = rep(test_env, nrow(skips)),
                    listed = listed, stringsAsFactors = FALSE)
  utils::write.csv(tab, skips_report, row.names = FALSE)
}

if (is.null(res)) {
  cat("TOTALS failed=NA error=NA skipped=NA passed=NA\n")
  quit(save = "no", status = 3L)
}
failed <- sum(res$failed)
errors <- sum(res$error)
skipped <- sum(res$skipped)
passed <- sum(res$passed)

n_unlisted <- NA_integer_
if (allow$ok) {
  n_unlisted <- sum(!listed)
  cat(sprintf("SKIPS listed=%d unlisted=%d env=%s\n", sum(listed), n_unlisted, test_env))
  for (i in which(!listed)) {
    cat(sprintf("UNLISTED SKIP %s: %s: %s\n", skips$file[i], skips$test[i], gsub("[\r\n]+", " ", skips$reason[i])))
  }
  if (!is.null(skips_report)) {
    unused <- setdiff(seq_len(nrow(rows)), fired)
    for (k in unused) cat(sprintf("UNUSED ALLOW-LIST ENTRY %s: %s (%s)\n", rows$file[k], rows$reason_pattern[k], rows$environment[k]))
  }
} else {
  cat(sprintf("SKIPS listed=NA unlisted=NA env=%s\n", test_env))
  cat(sprintf("ALLOW-LIST unusable: %s\n", allow$why))
}
cat(sprintf("TOTALS failed=%d error=%d skipped=%d passed=%d\n", failed, errors, skipped, passed))
status <- if (failed + errors > 0) {
  1L
} else if (passed < 1 || !allow$ok || n_unlisted > 0) {
  3L
} else {
  0L
}
quit(save = "no", status = status)
