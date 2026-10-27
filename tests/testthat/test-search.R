testthat::local_edition(3)

test_that("a star with no usable rows is recorded, not an error", {
  item <- list(
    manifest = manifest_row(5, "ok", rows_total = 100L, rows_kept = 0L),
    cadences = tibble::tibble(tic_id = numeric(), time = numeric(),
                              flux = numeric(), flux_err = numeric(),
                              quality = integer())
  )
  r <- search_one(item, CONFIG)
  expect_equal(r$summary$search_status, "no_good_rows")
  expect_null(r$signals)
})

test_that("a failed download yields a no_data search row", {
  item <- list(manifest = manifest_row(5, "download_failed"), cadences = NULL)
  expect_equal(search_one(item, CONFIG)$summary$search_status, "no_data")
})

test_that("search_one returns signals and events for a synthetic star", {
  lc <- synthetic_lc(depth = 4e-3)
  item <- list(
    manifest = manifest_row(7, "ok", rows_total = 8280L, rows_kept = 8280L),
    cadences = tibble::tibble(tic_id = 7, time = lc$time, flux = lc$flux,
                              flux_err = lc$err, quality = 0L)
  )
  r <- search_one(item, CONFIG)
  expect_equal(r$summary$search_status, "ok")
  expect_equal(nrow(r$signals), CONFIG$bls_top_n)
  expect_true(recovered(r$signals$period[1], 3.18, CONFIG$inj_tolerance))
  expect_true(all(r$events$tic_id == 7))
  expect_true(all(r$events$rank %in% 1:3))
  # schema drift in the three returned tables
  expect_snapshot(names(r$summary))
  expect_snapshot(names(r$signals))
  expect_snapshot(names(r$events))
})
