# The committed evidence tables rebuilt by the main pipeline (R/evidence_records.R).
testthat::local_edition(3)

# a table through a parquet file, as the pipeline stores it
as_parquet <- function(df, frame = parent.frame()) {
  p <- withr::local_tempfile(fileext = ".parquet", .local_envir = frame)
  nanoparquet::write_parquet(df, p)
  p
}

test_that("rec_claims_check_csv writes the stored table unchanged, missing values as empty cells", {
  committed <- file.path(project_root, CONFIG$plans_dir, "claims_check.csv")
  skip_if_not(file.exists(committed), "plans/claims_check.csv is not in this checkout")
  x <- utils::read.csv(committed, stringsAsFactors = FALSE, na.strings = "")
  x$reason[2] <- NA_character_ # a missing value must come out as an empty cell, not the text NA
  out_dir <- withr::local_tempdir()
  p <- rec_claims_check_csv(as_parquet(x), out_dir)
  expect_identical(p, file.path(out_dir, "claims_check.csv"))
  ref <- withr::local_tempfile(fileext = ".csv")
  utils::write.csv(x, ref, row.names = FALSE, na = "")
  expect_identical(readLines(p), readLines(ref))
  expect_match(readLines(p)[3], ",\"AGREES\",$") # the NA reason is the last, empty cell of row 2
})

test_that("rec_claims_check_csv rebuilds the committed plans/claims_check.csv byte for byte", {
  committed <- file.path(project_root, CONFIG$plans_dir, "claims_check.csv")
  skip_if_not(file.exists(committed), "plans/claims_check.csv is not in this checkout")
  x <- utils::read.csv(committed, stringsAsFactors = FALSE, na.strings = "")
  out_dir <- withr::local_tempdir()
  expect_identical(readLines(rec_claims_check_csv(as_parquet(x), out_dir)), readLines(committed))
})

test_that("claims_check_status: indeterminate outranks disagrees; dropped, not-checked and the post hoc variant do not count", {
  row <- function(check, verdict) data.frame(check = check, verdict = verdict, stringsAsFactors = FALSE)
  tbl <- function(...) do.call(rbind, list(...))
  expect_identical(claims_check_status(tbl(row("period", "AGREES"), row("radius", "AGREES"))), "AGREES")
  expect_identical(claims_check_status(tbl(row("period", "AGREES"), row("radius", "DISAGREES"))), "DISAGREES")
  expect_identical(claims_check_status(tbl(row("period", "DISAGREES"), row("radius", "INDETERMINATE"))), "INDETERMINATE")
  not_counted <- tbl(row("n tests", N_TESTS_VERDICT), row("window", "NOT CHECKED"), row(OTHER_YEARS_VARIANT_CHECK, "DISAGREES"),
                     row("period", "AGREES"))
  expect_identical(claims_check_status(not_counted), "AGREES")
  expect_identical(claims_check_status(tbl(row(OTHER_YEARS_VARIANT_CHECK, "INDETERMINATE"))), "AGREES")
})
