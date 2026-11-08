testthat::local_edition(3)

# nanoparquet 0.4.3 corrupts LOGICAL columns on a write/read round trip above about
# 8e6 rows (issues/0005, note of 2026-11-08). write_parquet_file() reads every
# logical column back (check_logical_round_trip(), R/tables.R); quality_cadences$finite
# is stored as 0/1 integer, which round-trips exactly at every size.

# 16e6 rows is the smallest size verified to corrupt (6,251,257 wrong values with a
# random flag); it writes and reads in a few seconds.
N_BIG <- 16e6

big_flags <- function(n = N_BIG) {
  set.seed(5)
  stats::runif(n) > 0.3
}

test_that("a small logical column round-trips and passes the check", {
  dir <- withr::local_tempdir()
  df <- data.frame(tic_id = 1:5, flag = c(TRUE, FALSE, NA, TRUE, TRUE))
  p <- write_parquet_file(df, "t.parquet", dir)
  expect_true(file.exists(p))
  expect_identical(nanoparquet::read_parquet(p)$flag, df$flag)
})

test_that("the check stops, names the column and deletes the file when values read back wrong", {
  dir <- withr::local_tempdir()
  df <- data.frame(tic_id = 1:4, flag = c(TRUE, FALSE, TRUE, FALSE))
  p <- file.path(dir, "t.parquet")
  nanoparquet::write_parquet(transform(df, flag = !flag), p) # a file that differs from df
  expect_error(check_logical_round_trip(df, p), "flag.*4 wrong values")
  expect_false(file.exists(p))
})

test_that("write_parquet_file refuses a corrupted large logical column (red without the guard)", {
  skip_on_cran()
  dir <- withr::local_tempdir()
  df <- data.frame(flag = big_flags())
  expect_error(write_parquet_file(df, "big_logical.parquet", dir), "flag.*wrong value")
  expect_false(file.exists(file.path(dir, "big_logical.parquet")))
})

test_that("the integer form of a 16e6-row flag round-trips with the identical TRUE count", {
  skip_on_cran()
  dir <- withr::local_tempdir()
  flag <- big_flags()
  p <- write_parquet_file(data.frame(finite = as.integer(flag)), "big_int.parquet", dir)
  back <- nanoparquet::read_parquet(p)$finite
  expect_type(back, "integer")
  expect_identical(sum(back == 1L), sum(flag))
  expect_identical(back, as.integer(flag))
})

test_that("quality_cadences_for_file stores finite as 0/1 integer and leaves the rest alone", {
  qc <- data.frame(tic_id = 1:3, quality = c(0, 8, 0), finite = c(TRUE, FALSE, NA))
  out <- quality_cadences_for_file(qc)
  expect_type(out$finite, "integer")
  expect_identical(out$finite, c(1L, 0L, NA_integer_))
  expect_identical(out[c("tic_id", "quality")], qc[c("tic_id", "quality")])
  expect_type(qc$finite, "logical") # the input is not modified
})

# ---- read-side guard for files written before the fix --------------------------------
test_that("the read guard refuses a large table with a logical finite and accepts the other forms", {
  big <- data.frame(finite = rep(TRUE, 12))
  expect_error(check_quality_cadences_format(big, "qc.parquet", min_rows = 10), "corrupted pre-fix format")
  expect_error(check_quality_cadences_format(big, "qc.parquet", min_rows = 10), "tar_make")
  # integer finite (the fixed format) at the same size passes, and so does a small logical table
  expect_silent(check_quality_cadences_format(data.frame(finite = rep(1L, 12)), "qc.parquet", min_rows = 10))
  expect_silent(check_quality_cadences_format(big, "qc.parquet", min_rows = 20))
  expect_silent(check_quality_cadences_format(data.frame(x = 1:12), "qc.parquet", min_rows = 10))
})

test_that("a pre-fix file read from disk has a logical finite, which the guard stops above the size", {
  p <- withr::local_tempfile(fileext = ".parquet")
  nanoparquet::write_parquet(data.frame(tic_id = 1L, finite = TRUE), p)
  qc <- rec_parquet(p)
  expect_true(is.logical(qc$finite))
  expect_error(check_quality_cadences_format(qc, p, min_rows = 0), "corrupted pre-fix format")
})
