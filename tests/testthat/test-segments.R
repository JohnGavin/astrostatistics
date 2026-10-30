testthat::local_edition(3)

# Three stretches of 50 cadences (200 s apart) separated by 2-day gaps, each at
# its own flux level. Returns time, flux, err.
three_segments <- function(levels = c(1000, 987, 1010), n = 50, gap = 2) {
  step <- 200 / 86400
  time <- unlist(lapply(seq_along(levels), function(i) {
    start <- (i - 1) * (n * step + gap)
    start + (seq_len(n) - 1) * step
  }))
  list(time = time,
       flux = rep(levels, each = n),
       err = rep(levels / 100, each = n),
       seg = rep(seq_along(levels), each = n))
}

test_that("every segment's median becomes 1 after per-segment normalisation", {
  d <- three_segments()
  nl <- normalise_lc(d$time, d$flux, d$err, gap_days = 0.5, min_points = 10L)
  meds <- tapply(nl$flux, d$seg, stats::median)
  expect_equal(as.numeric(meds), c(1, 1, 1))
  # the error is divided by the same per-segment median
  expect_equal(nl$err, rep(c(0.01, 0.01, 0.01), each = 50))
  expect_equal(nl$time, d$time)
  expect_equal(nl$segment, d$seg)
})

test_that("a box transit inside one segment keeps its depth", {
  d <- three_segments(levels = c(1000, 987, 1010), n = 200)
  in_box <- d$seg == 2 & seq_along(d$time) %% 200 >= 90 &
    seq_along(d$time) %% 200 < 100
  d$flux[in_box] <- d$flux[in_box] * (1 - 0.01)
  nl <- normalise_lc(d$time, d$flux, d$err, gap_days = 0.5, min_points = 10L)
  expect_equal(nl$flux[in_box], rep(0.99, sum(in_box)))
  expect_equal(nl$flux[d$seg == 2 & !in_box], rep(1, sum(d$seg == 2 & !in_box)))
})

test_that("a single-segment curve equals the old global normalisation", {
  time <- (0:99) * (200 / 86400)
  set.seed(7)
  flux <- 5000 + stats::rnorm(100, 0, 20)
  err <- rep(20, 100)
  nl <- normalise_lc(time, flux, err, gap_days = 0.5, min_points = 10L)
  old_med <- stats::median(flux)
  expect_equal(nl$flux, flux / old_med)
  expect_equal(nl$err, err / old_med)
  expect_equal(nl$segment, rep(1L, 100))
})

test_that("a gap exactly at the threshold does not split, a larger one does", {
  expect_equal(segment_ids(c(0, 0.5, 1.0), gap_days = 0.5), c(1L, 1L, 1L))
  expect_equal(segment_ids(c(0, 0.5, 1.0 + 1e-6), gap_days = 0.5),
               c(1L, 1L, 2L))
  expect_equal(segment_ids(numeric(), gap_days = 0.5), integer())
  expect_equal(segment_ids(5, gap_days = 0.5), 1L)
})

test_that("segments shorter than min_points are dropped, equal ones kept", {
  d <- three_segments(n = 50)
  keep <- d$seg != 3
  d$time <- c(d$time[keep], d$time[!keep][1:9])      # third segment: 9 points
  d$flux <- c(d$flux[keep], rep(1010, 9))
  d$err <- c(d$err[keep], rep(10.1, 9))
  nl <- normalise_lc(d$time, d$flux, d$err, gap_days = 0.5, min_points = 10L)
  expect_length(nl$time, 100)                         # 9-point segment gone
  expect_equal(max(nl$segment), 2L)
  nl_keep <- normalise_lc(d$time, d$flux, d$err, gap_days = 0.5, min_points = 9L)
  expect_length(nl_keep$time, 109)                    # exactly min_points kept
  expect_equal(nl_keep$segment, c(rep(1L, 50), rep(2L, 50), rep(3L, 9)))
})

test_that("a curve whose segments are all too short comes back empty", {
  d <- three_segments(n = 5)
  nl <- normalise_lc(d$time, d$flux, d$err, gap_days = 0.5, min_points = 10L)
  expect_length(nl$time, 0)
  expect_length(nl$flux, 0)
  expect_length(nl$err, 0)
  expect_length(nl$segment, 0)
})

test_that("a segment that will be dropped needs no valid median", {
  d <- three_segments(n = 50)
  d$flux[d$seg == 3] <- -1
  # segment 3 (50 points) is too short for min_points = 51: dropped, no abort
  nl <- normalise_lc(d$time, d$flux, d$err, gap_days = 0.5, min_points = 51L)
  expect_length(nl$time, 0)
  # the same segment at min_points = 50 is kept, so its bad median aborts
  expect_error(
    normalise_lc(d$time, d$flux, d$err, gap_days = 0.5, min_points = 50L),
    "segment 3"
  )
})

test_that("a non-positive, non-finite median or unsorted time aborts clearly", {
  d <- three_segments()
  bad <- d$flux
  bad[d$seg == 2] <- -5
  expect_error(
    normalise_lc(d$time, bad, d$err, gap_days = 0.5, min_points = 10L),
    "segment 2"
  )
  expect_snapshot(
    error = TRUE,
    normalise_lc(d$time, bad, d$err, gap_days = 0.5, min_points = 10L)
  )
  nan_flux <- d$flux
  nan_flux[d$seg == 1] <- NA_real_
  expect_error(
    normalise_lc(d$time, nan_flux, d$err, gap_days = 0.5, min_points = 10L),
    "segment 1"
  )
  expect_snapshot(
    error = TRUE,
    normalise_lc(rev(d$time), d$flux, d$err, gap_days = 0.5, min_points = 10L)
  )
})

test_that("prepare_binned removes a level step between segments", {
  d <- three_segments(levels = c(1000, 987, 1010), n = 120)
  cad <- data.frame(time = d$time, flux = d$flux, flux_err = d$err)
  b <- prepare_binned(cad, bin_minutes = 10, gap_days = 0.5, min_points = 10L,
                      trim_days = 0)
  expect_snapshot(print(round(range(b$flux), 6)))
  expect_equal(range(b$flux), c(1, 1))
})
