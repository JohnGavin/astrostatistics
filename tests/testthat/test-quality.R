testthat::local_edition(3)

synthetic_quality <- function() {
  # orbit 1: 0, 0 (flux not finite), 1, 3 (= 1 + 2), 2, 32
  # orbit 2: 2^29, 2^30, 2^30 + 32 (multi-bit), 2^31 (> integer max), NA
  q <- c(0, 0, 1, 3, 2, 32, 2^29, 2^30, 2^30 + 32, 2^31, NA)
  n <- length(q)
  flux <- rep(1, n)
  flux[2] <- NA
  quality_accounting(
    tic_id = 99, quality = q, orbit = c(rep(1L, 6), rep(2L, 5)),
    time = seq_len(n), flux = flux, flux_err = rep(0.1, n)
  )
}

bit_row <- function(acc, orbit, b) {
  acc[acc$kind == "bit" & acc$orbit_id == orbit & acc$bit == b, , drop = FALSE]
}
kind_n <- function(acc, orbit, kind) {
  acc$n_rows_with[acc$kind == kind & acc$orbit_id == orbit]
}

test_that("bits are decoded per orbit, multi-bit and bit 31 included", {
  acc <- synthetic_quality()
  # orbit 1: bit 0 set in values 1 and 3, alone only in 1
  expect_equal(c(bit_row(acc, 1, 0)$n_rows_with, bit_row(acc, 1, 0)$n_rows_only),
               c(2L, 1L))
  # bit 1 set in 3 and 2, alone only in 2
  expect_equal(c(bit_row(acc, 1, 1)$n_rows_with, bit_row(acc, 1, 1)$n_rows_only),
               c(2L, 1L))
  expect_equal(c(bit_row(acc, 1, 5)$n_rows_with, bit_row(acc, 1, 5)$n_rows_only),
               c(1L, 1L))
  # orbit 2: bit 30 in 2^30 and 2^30 + 32 (alone once); bit 5 only inside the
  # multi-bit value; bit 29 and bit 31 alone
  expect_equal(c(bit_row(acc, 2, 30)$n_rows_with, bit_row(acc, 2, 30)$n_rows_only),
               c(2L, 1L))
  expect_equal(c(bit_row(acc, 2, 5)$n_rows_with, bit_row(acc, 2, 5)$n_rows_only),
               c(1L, 0L))
  expect_equal(c(bit_row(acc, 2, 29)$n_rows_with, bit_row(acc, 2, 29)$n_rows_only),
               c(1L, 1L))
  expect_equal(c(bit_row(acc, 2, 31)$n_rows_with, bit_row(acc, 2, 31)$n_rows_only),
               c(1L, 1L))
  # no spurious bits: orbit 1 uses bits 0, 1, 5 only
  expect_setequal(acc$bit[acc$kind == "bit" & acc$orbit_id == 1], c(0, 1, 5))
  expect_snapshot(names(acc)) # schema drift
})

test_that("row accounting adds up within each orbit; NA quality is invalid", {
  acc <- synthetic_quality()
  expect_equal(kind_n(acc, 1, "rows_total"), 6L)
  expect_equal(kind_n(acc, 1, "flagged_any"), 4L)
  expect_equal(kind_n(acc, 1, "nonfinite_dropped"), 1L)
  expect_equal(kind_n(acc, 1, "rows_kept"), 1L)
  expect_equal(kind_n(acc, 2, "quality_invalid"), 1L)
  for (o in 1:2) {
    parts <- sum(sapply(c("rows_kept", "flagged_any", "nonfinite_dropped",
                          "quality_invalid"), function(k) kind_n(acc, o, k)))
    expect_equal(parts, kind_n(acc, o, "rows_total"))
  }
  expect_true(all(is.na(acc$bit_meaning))) # meanings are never guessed
  expect_snapshot(print(as.data.frame(acc[acc$kind != "bit", c("orbit_id", "kind", "n_rows_with")])))
})

test_that("kept rows agree with reduce_cadences", {
  d <- tibble::tibble(
    time = 1:5, flux = c(1, 1, NA, 1, 1), flux_err = rep(1, 5),
    quality = c(0, 4, 0, 0, 2^31), orbit = rep(1L, 5)
  )
  acc <- quality_accounting(1, d$quality, d$orbit, d$time, d$flux, d$flux_err)
  expect_equal(kind_n(acc, 1, "rows_kept"), nrow(reduce_cadences(d)))
})

test_that("orbit derived from time gaps when ORBITID is absent", {
  tm <- c(1, 1.1, 1.2, 5, 5.1, NA, 9)
  expect_equal(derive_orbit(tm, gap = 1), c(1L, 1L, 1L, 2L, 2L, NA, 3L))
})
