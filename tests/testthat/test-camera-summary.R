testthat::local_edition(3)

qb_rows <- function(id, total, flagged, nonfinite, kept) {
  tibble::tibble(
    tic_id = id, orbit_id = 205L,
    kind = c("rows_total", "flagged_any", "nonfinite_dropped", "rows_kept"),
    n_rows_with = as.integer(c(total, flagged, nonfinite, kept))
  )
}

test_that("camera_summary counts stars and shares rows per camera", {
  stars <- tibble::tibble(
    tic_id = c(1, 2, 3, 4, 5),
    camera = c(1, 1, 1, 2, NA),
    status = c("ok", "ok", "ok", "ok", "download_failed"),
    search_status = c("ok", "no_good_rows", "no_good_rows", "ok", "no_data")
  )
  qb <- dplyr::bind_rows(
    qb_rows(1, 100, 40, 10, 50), qb_rows(2, 100, 50, 50, 0),
    qb_rows(3, 100, 50, 50, 0), qb_rows(4, 100, 10, 0, 90)
  )
  cs <- camera_summary(stars, qb)
  c1 <- cs[cs$camera == "1", ]
  expect_equal(c1$n_sampled, 3)
  expect_equal(c1$n_searched, 1)
  expect_equal(c1$n_zero_row, 2)
  expect_equal(c1$rows_total, 300)
  expect_equal(c1$frac_nonfinite_dropped, 110 / 300)
  expect_equal(c1$frac_flagged, 140 / 300)
  # the three shares are an identity: flagged + nonfinite + kept = all rows
  expect_equal(c1$frac_flagged + c1$frac_nonfinite_dropped + c1$frac_kept, 1)
  expect_equal(cs$n_download_failed[cs$camera == "unknown"], 1)
  expect_equal(cs$n_sampled[cs$camera == "2"], 1)
  expect_equal(sum(cs$n_sampled), nrow(stars))
  expect_snapshot(names(cs)) # schema drift
  expect_snapshot(print(as.data.frame(cs[, c("camera", "n_sampled", "n_searched", "rows_total")])))
})
