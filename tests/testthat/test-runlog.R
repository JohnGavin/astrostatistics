testthat::local_edition(3)

test_that("tar_make wall time is parsed from the ended-pipeline line(s)", {
  expect_equal(parse_tar_wall_seconds("▶ ended pipeline [52.9s, 10 completed, 0 skipped]"), 52.9)
  expect_equal(parse_tar_wall_seconds("ended pipeline [1m 2.5s, 3 completed]"), 62.5)
  expect_equal(parse_tar_wall_seconds("ended pipeline [1h 2m 3s, 3 completed]"), 3723)
  expect_equal(parse_tar_wall_seconds(c("ended pipeline [10s, 1 errored]",
                                        "noise",
                                        "ended pipeline [5s, 1 completed]")), 15)
  expect_true(is.na(parse_tar_wall_seconds("nothing here")))
})

fake_run_inputs <- function(dir) {
  manifest <- tibble::tibble(
    tic_id = 1:3, status = c("ok", "ok", "download_failed"),
    bytes = c(100, 100, 0), download_seconds = c(1, 2, 0.5),
    reduce_seconds = c(0.5, 0.25, NA)
  )
  summary <- tibble::tibble(
    tic_id = 1:3, search_status = c("ok", "ok", "no_data"),
    bin_seconds = c(0.1, 0.1, NA), bls_seconds = c(4, 6, NA),
    flipped_seconds = c(3, 5, NA)
  )
  meta <- tibble::tibble(
    name = c("inj_results_1", "inj_results_2", "stars_file", "fetched_1"),
    parent = c("inj_results", "inj_results", NA, "fetched"),
    type = c("branch", "branch", "stem", "branch"),
    seconds = c(7, 9, 0.2, 2)
  )
  p <- file.path(dir, "stars.parquet")
  writeBin(raw(1234), p)
  list(manifest = manifest, summary = summary, meta = meta,
       parquet = c(stars = p))
}

test_that("run log rows are derived from the inputs, not retyped", {
  d <- withr::local_tempdir()
  x <- fake_run_inputs(d)
  r <- build_run_log_rows("T", "r1", 4L, x$manifest, x$summary, x$meta,
                          x$parquet, wall_seconds = 99, git_sha = "abc",
                          timestamp_utc = "2026-01-01T00:00:00Z")
  s <- function(step, col) r[[col]][r$step == step]
  expect_equal(s("download", "seconds_sum"), 3.5)
  expect_equal(s("download", "bytes_in"), 200)
  expect_equal(s("reduce", "seconds_sum"), 0.75)
  expect_equal(s("bls_real", "seconds_sum"), 10)
  expect_equal(s("bls_real", "seconds_per_star"), 5)
  expect_equal(s("bls_flipped", "seconds_sum"), 8)
  expect_equal(s("injection", "seconds_sum"), 16)
  expect_equal(s("write_parquet", "bytes_out"), 1234)
  expect_equal(s("parquet:stars.parquet", "bytes_out"), 1234)
  expect_equal(s("total_wall", "seconds_sum"), 99)
  expect_equal(s("targets_seconds_sum", "seconds_sum"), 7 + 9 + 0.2 + 2)
  expect_true(all(r$n_workers == 4L))
  expect_snapshot(names(r)) # schema drift
  expect_snapshot(print(as.data.frame(r[, c("step", "seconds_sum", "bytes_out")])))
})

test_that("append_run_log keeps earlier rows and refuses to overwrite", {
  d <- withr::local_tempdir()
  csv <- file.path(d, "run_log.csv")
  x <- fake_run_inputs(d)
  mk <- function(stage, run) {
    build_run_log_rows(stage, run, 2L, x$manifest, x$summary, x$meta,
                       x$parquet, 1, "abc", "2026-01-01T00:00:00Z")
  }
  a <- mk("1a", "only")
  append_run_log(a, csv, d)
  b <- mk("1b", "ceiling20")
  all <- append_run_log(b, csv, d)
  expect_equal(nrow(all), nrow(a) + nrow(b))
  expect_equal(all[all$stage == "1a", ]$step, a$step)
  expect_error(append_run_log(b, csv, d), "never overwritten")
  expect_snapshot(error = TRUE, append_run_log(b, csv, d))
  expect_true(file.exists(file.path(d, "run_log.parquet")))
  expect_equal(nrow(nanoparquet::read_parquet(file.path(d, "run_log.parquet"))),
               nrow(all))
})
