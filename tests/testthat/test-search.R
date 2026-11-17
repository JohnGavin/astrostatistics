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

# plan 0034, finding 7: search_one() passes the BLS signal through; check depth, duration and epoch too.
test_that("search_one's top signal has the injected depth, duration and epoch (period alone is not enough)", {
  lc <- synthetic_lc(depth = 2e-3)
  item <- list(
    manifest = manifest_row(7, "ok", rows_total = 8280L, rows_kept = 8280L),
    cadences = tibble::tibble(tic_id = 7, time = lc$time, flux = lc$flux,
                              flux_err = lc$err, quality = 0L)
  )
  r <- search_one(item, CONFIG)
  expect_equal(r$summary$search_status, "ok")
  expect_injected_signal(r$signals[1, ])
})

# plan 0034, finding 8: the too_few_points branch (R/search.R:43-45) was only ever a hand-written status in tables.
test_that("a star with fewer binned points than min_binned_points is recorded as too_few_points, with no signals", {
  lc <- synthetic_lc(depth = 2e-3)
  item <- list(
    manifest = manifest_row(8, "ok", rows_total = 30L, rows_kept = 30L),
    cadences = tibble::tibble(tic_id = 8, time = lc$time[1:30], flux = lc$flux[1:30],
                              flux_err = lc$err[1:30], quality = 0L)
  )
  r <- search_one(item, CONFIG)
  expect_equal(r$summary$search_status, "too_few_points")
  expect_true(is.na(r$summary$n_binned))
  expect_equal(r$summary$tic_id, 8)
  expect_null(r$signals)
  expect_null(r$events)
})

test_that("the too_few_points boundary: exactly min_binned_points is searched, one more is not", {
  lc <- synthetic_lc(depth = 2e-3)
  item <- list(
    manifest = manifest_row(9, "ok", rows_total = 8280L, rows_kept = 8280L),
    cadences = tibble::tibble(tic_id = 9, time = lc$time, flux = lc$flux, flux_err = lc$err, quality = 0L)
  )
  cfg <- CONFIG
  cfg$seg_min_points <- 1L
  cfg$seg_edge_trim_days <- 0
  n <- nrow(prepare_binned(item$cadences, cfg$bin_minutes, cfg$seg_gap_days, cfg$seg_min_points, cfg$seg_edge_trim_days))
  expect_gt(n, 1000L)                       # a real star's worth of points, so the boundary is not a degenerate one
  cfg$min_binned_points <- n
  at <- search_one(item, cfg)
  expect_equal(at$summary$search_status, "ok")
  expect_equal(at$summary$n_binned, n)
  cfg$min_binned_points <- n + 1L
  above <- search_one(item, cfg)
  expect_equal(above$summary$search_status, "too_few_points")
  expect_null(above$signals)
})
