testthat::local_edition(3)

# Hygiene of tests/expected_skips.csv (plan 0034, finding 4): the allow-list scripts/run_tests.R judges skips by.
# A stale or loose row would let a skip pass for the wrong reason, so every row is checked here.

allow_path <- file.path(project_root, "tests", "expected_skips.csv")

read_allow <- function(path = allow_path) {
  utils::read.csv(path, stringsAsFactors = FALSE, colClasses = "character", na.strings = character())
}

# Problems of an allow-list table, one string each; character(0) means none.
allow_list_problems <- function(tab, test_dir = file.path(project_root, "tests", "testthat")) {
  out <- character()
  if (!identical(names(tab), c("file", "reason_pattern", "environment", "why"))) {
    return("columns are not file, reason_pattern, environment, why")
  }
  for (i in seq_len(nrow(tab))) {
    row <- sprintf("row %d (%s)", i, tab$file[i])
    if (!file.exists(file.path(test_dir, tab$file[i]))) out <- c(out, paste(row, "names a test file that does not exist"))
    if (!tab$environment[i] %in% c("ci", "local", "any")) out <- c(out, paste(row, "has an environment that is not ci, local or any"))
    if (!nzchar(trimws(tab$why[i]))) out <- c(out, paste(row, "has an empty why"))
    pat <- tab$reason_pattern[i]
    ok <- tryCatch({
      grepl(pat, "", perl = TRUE)
      TRUE
    }, error = function(e) FALSE, warning = function(w) FALSE)
    if (!ok) {
      out <- c(out, paste(row, "has a reason_pattern that is not a valid regex"))
    } else if (!nzchar(pat) || grepl(pat, "", perl = TRUE) ||
               (grepl(pat, "x", perl = TRUE) && grepl(pat, "Reason: probe text 12345 qqqq", perl = TRUE))) {
      out <- c(out, paste(row, "has a catch-all reason_pattern"))
    }
  }
  key <- paste(tab$file, tab$reason_pattern, tab$environment, sep = "\r")
  if (anyDuplicated(key) > 0L) out <- c(out, "a (file, reason_pattern, environment) row appears twice")
  out
}

test_that("every row of tests/expected_skips.csv names an existing test file, a valid environment, a real why and a specific pattern", {
  expect_true(file.exists(allow_path), info = "tests/expected_skips.csv is tracked by git and must be present")
  tab <- read_allow()
  expect_gt(nrow(tab), 0L)
  expect_identical(allow_list_problems(tab), character(0))
})

test_that("the hygiene check can fail: a missing file, an empty why, a bad environment, a catch-all and a duplicate are each found", {
  good <- data.frame(file = "test-bls.R", reason_pattern = "astropy is not available", environment = "ci", why = "x is absent in CI",
                     stringsAsFactors = FALSE)
  expect_identical(allow_list_problems(good), character(0))
  expect_match(allow_list_problems(transform(good, file = "test-nope.R")), "does not exist")
  expect_match(allow_list_problems(transform(good, why = "")), "empty why")
  expect_match(allow_list_problems(transform(good, environment = "prod")), "environment")
  for (pat in c(".*", ".", "")) expect_match(allow_list_problems(transform(good, reason_pattern = pat)), "catch-all")
  expect_match(allow_list_problems(transform(good, reason_pattern = "(")), "not a valid regex")
  expect_match(allow_list_problems(rbind(good, good)), "appears twice")
  expect_match(allow_list_problems(data.frame(a = 1)), "columns are not")
})
