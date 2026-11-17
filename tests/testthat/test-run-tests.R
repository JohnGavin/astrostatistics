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

run_runner <- function(args, env = character()) {
  out <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"),
                                  c("--vanilla", shQuote(runner), args),
                                  stdout = TRUE, stderr = TRUE, env = env))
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

# ---- plan 0034, finding 4: skips gate -----------------------------------------------------------------------
# Exit 0 only when every skip is on the allow-list (tests/expected_skips.csv, columns file, reason_pattern,
# environment, why) for the environment (ASTRO_TEST_ENV=ci|local; else GITHUB_ACTIONS=true is ci; else local).
# An unlisted skip, or an allow-list that cannot be read, is 3 (INDETERMINATE); a failure is 1 and wins; usage is 2.

# Write an allow-list with the given rows (a list of c(file, reason_pattern, environment, why)) and return its path.
allow_list <- function(rows = list(), header = "file,reason_pattern,environment,why") {
  p <- file.path(withr::local_tempdir(.local_envir = parent.frame()), "expected_skips.csv")
  q <- function(x) paste0('"', gsub('"', '""', x, fixed = TRUE), '"')
  writeLines(c(header, vapply(rows, function(r) paste(vapply(r, q, character(1)), collapse = ","), character(1))), p)
  p
}
skip_dir <- function() {
  dir <- withr::local_tempdir(.local_envir = parent.frame())
  writeLines(c('test_that("ok", { expect_true(TRUE) })',
               'test_that("needs data", { skip("data/x.parquet is not here") })'), file.path(dir, "test-a.R"))
  dir
}
run_skips <- function(dir, list_path, env = "ASTRO_TEST_ENV=local", extra = character()) {
  run_runner(c("--dir", shQuote(dir), "--expected-skips", shQuote(list_path), extra), env = env)
}

test_that("a skip on the allow-list with a pass exits 0 and says how many skips were listed, in which environment", {
  d <- skip_dir()
  l <- allow_list(list(c("test-a.R", "data/x\\.parquet", "local", "the data is not in this checkout")))
  r <- run_skips(d, l)
  expect_identical(r$status, 0L, info = paste(r$out, collapse = "\n"))
  expect_true("SKIPS listed=1 unlisted=0 env=local" %in% r$out)
  expect_identical(r$last, "TOTALS failed=0 error=0 skipped=1 passed=1")     # the TOTALS line is unchanged and last
})

test_that("an unlisted skip with a pass exits 3 and names the file, the test and the reason", {
  d <- skip_dir()
  r <- run_skips(d, allow_list(list(c("test-a.R", "something else", "any", "unrelated"))))
  expect_identical(r$status, 3L, info = paste(r$out, collapse = "\n"))
  expect_true("SKIPS listed=0 unlisted=1 env=local" %in% r$out)
  expect_true(any(grepl("^UNLISTED SKIP test-a.R: needs data: .*data/x.parquet is not here", r$out)))
  expect_identical(r$last, "TOTALS failed=0 error=0 skipped=1 passed=1")
})

test_that("a failure plus an unlisted skip exits 1 (a red test is decided, so it wins over 3)", {
  d <- tiny_tests(list("test-a.R" = c('test_that("bad", { expect_equal(1, 2) })',
                                      'test_that("sk", { skip("nobody listed me") })')))
  r <- run_skips(d, allow_list())
  expect_identical(r$status, 1L, info = paste(r$out, collapse = "\n"))
  expect_true(any(grepl("^UNLISTED SKIP", r$out)))
})

test_that("an allow-list that cannot be read exits 3 (even with no skips): the run cannot say whether its skips were expected", {
  d <- tiny_tests(list("test-a.R" = 'test_that("ok", { expect_true(TRUE) })'))
  missing <- run_skips(d, file.path(withr::local_tempdir(), "nope.csv"))
  expect_identical(missing$status, 3L, info = paste(missing$out, collapse = "\n"))
  expect_true(any(grepl("^ALLOW-LIST unusable", missing$out)))
  wrongcols <- run_skips(d, allow_list(list(c("a", "b")), header = "file,pattern"))
  expect_identical(wrongcols$status, 3L)
  expect_true(any(grepl("^ALLOW-LIST unusable", wrongcols$out)))
  expect_identical(missing$last, "TOTALS failed=0 error=0 skipped=0 passed=1")
})

test_that("a `ci` entry is ignored when ASTRO_TEST_ENV=local and used when it is ci; `any` is used in both", {
  d <- skip_dir()
  ci_only <- allow_list(list(c("test-a.R", "data/x", "ci", "CI has no data")))
  expect_identical(run_skips(d, ci_only, env = "ASTRO_TEST_ENV=local")$status, 3L)
  r_ci <- run_skips(d, ci_only, env = "ASTRO_TEST_ENV=ci")
  expect_identical(r_ci$status, 0L, info = paste(r_ci$out, collapse = "\n"))
  expect_true("SKIPS listed=1 unlisted=0 env=ci" %in% r_ci$out)
  local_only <- allow_list(list(c("test-a.R", "data/x", "local", "needs a local service")))
  expect_identical(run_skips(d, local_only, env = "ASTRO_TEST_ENV=ci")$status, 3L)   # not quietly allowed in CI
  any_env <- allow_list(list(c("test-a.R", "data/x", "any", "both")))
  expect_identical(run_skips(d, any_env, env = "ASTRO_TEST_ENV=local")$status, 0L)
  expect_identical(run_skips(d, any_env, env = "ASTRO_TEST_ENV=ci")$status, 0L)
})

test_that("a listed pattern is bound to its file: the same reason in another file is unlisted", {
  d <- skip_dir()
  r <- run_skips(d, allow_list(list(c("test-other.R", "data/x", "any", "wrong file"))))
  expect_identical(r$status, 3L)
})

test_that("the environment: GITHUB_ACTIONS=true means ci, ASTRO_TEST_ENV wins, an unknown value is a usage error (exit 2)", {
  d <- skip_dir()
  l <- allow_list(list(c("test-a.R", "data/x", "ci", "CI has no data")))
  gh <- run_skips(d, l, env = c("ASTRO_TEST_ENV=", "GITHUB_ACTIONS=true"))
  expect_identical(gh$status, 0L, info = paste(gh$out, collapse = "\n"))
  expect_true("SKIPS listed=1 unlisted=0 env=ci" %in% gh$out)
  wins <- run_skips(d, l, env = c("ASTRO_TEST_ENV=local", "GITHUB_ACTIONS=true"))
  expect_identical(wins$status, 3L)
  bad <- run_skips(d, l, env = "ASTRO_TEST_ENV=prod")
  expect_identical(bad$status, 2L, info = paste(bad$out, collapse = "\n"))
  expect_identical(bad$last, "TOTALS failed=NA error=NA skipped=NA passed=NA")
})

test_that("--expected-skips with no path is a usage error; a catch-all pattern makes the allow-list unusable (exit 3)", {
  d <- skip_dir()
  expect_identical(run_runner(c("--dir", shQuote(d), "--expected-skips"))$status, 2L)
  for (pat in c(".*", ".", "")) {
    r <- run_skips(d, allow_list(list(c("test-a.R", pat, "any", "matches everything"))))
    expect_identical(r$status, 3L, info = paste("pattern", shQuote(pat), paste(r$out, collapse = "\n")))
    expect_true(any(grepl("^ALLOW-LIST unusable.*catch-all", r$out)), info = paste("pattern", shQuote(pat)))
  }
  bad_env <- run_skips(d, allow_list(list(c("test-a.R", "data/x", "everywhere", "not an environment"))))
  expect_identical(bad_env$status, 3L)
  no_why <- run_skips(d, allow_list(list(c("test-a.R", "data/x", "any", ""))))
  expect_identical(no_why$status, 3L)
})

test_that("--skips-report writes every skip with its environment and changes no exit status or TOTALS line", {
  d <- skip_dir()
  l <- allow_list(list(c("test-a.R", "data/x", "local", "listed here"), c("test-z.R", "never fires", "any", "unused")))
  csv <- file.path(withr::local_tempdir(), "skips.csv")
  plain <- run_skips(d, l)
  rep <- run_skips(d, l, extra = c("--skips-report", shQuote(csv)))
  expect_identical(rep$status, plain$status)
  expect_identical(rep$last, plain$last)
  tab <- utils::read.csv(csv, stringsAsFactors = FALSE)
  expect_identical(names(tab), c("file", "test", "reason", "environment", "listed"))
  expect_equal(nrow(tab), 1L)
  expect_identical(tab$file, "test-a.R")
  expect_identical(tab$environment, "local")
  expect_true(tab$listed)
  expect_match(tab$reason, "data/x.parquet is not here")
  expect_true(any(grepl("^UNUSED ALLOW-LIST ENTRY test-z.R", rep$out)))      # informational, not an error
  expect_identical(run_runner(c("--dir", shQuote(d), "--skips-report"))$status, 2L)
})
