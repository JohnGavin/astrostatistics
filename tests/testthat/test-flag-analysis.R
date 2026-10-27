testthat::local_edition(3)

synthetic_flags <- function() {
  # 10 stars x cadences 100..119. Bit 29 (value 2^29) is set on cadences
  # 105:107 on EVERY star (a cadence-level flag) and on cadence 112 on star 1
  # only (a star-level flag). Star 10 has no row at cadence 106.
  cad <- 100:119
  qc <- expand.grid(cadenceno = cad, tic_id = 1:10, KEEP.OUT.ATTRS = FALSE)
  qc$quality <- 0
  qc$quality[qc$cadenceno %in% 105:107] <- 2^29
  qc$quality[qc$cadenceno == 112 & qc$tic_id == 1] <- 2^29
  qc <- qc[!(qc$tic_id == 10 & qc$cadenceno == 106), ]
  qc
}

test_that("share is flagged stars over stars PRESENT at that cadence", {
  qc <- synthetic_flags()
  sh <- cadence_share(qc$cadenceno, bit_flag(qc$quality, 29))
  at <- function(c) sh[sh$cadenceno == c, ]
  expect_equal(at(105)$share, 1)
  expect_equal(at(106)$n_present, 9L) # star 10 has no row here
  expect_equal(at(106)$n_flagged, 9L)
  expect_equal(at(106)$share, 1) # 9 of 9, not 9 of 10
  expect_equal(at(112)$share, 0.1) # star-level flag
  expect_equal(at(100)$share, 0)
})

test_that("share_summary separates cadence-level from star-level flags", {
  qc <- synthetic_flags()
  sh <- cadence_share(qc$cadenceno, bit_flag(qc$quality, 29))
  s <- share_summary(sh, thresholds = c(0.5, 0.9))
  expect_equal(s$n_cadences_flagged_any, c(4L, 4L))
  expect_equal(s$n_cadences_at_or_above, c(3L, 3L)) # 105:107 only
  expect_equal(s$frac_rows_on_such_cadences, rep(29 / 30, 2))
  expect_snapshot(print(s))
})

test_that("a different bit is not counted", {
  qc <- synthetic_flags()
  sh <- cadence_share(qc$cadenceno, bit_flag(qc$quality, 30))
  expect_equal(sum(sh$n_flagged), 0L)
  expect_true(is.na(share_summary(sh)$frac_rows_on_such_cadences[1]))
})

test_that("runs need consecutive cadence numbers; a missing row splits a run", {
  qc <- synthetic_flags()
  r <- flag_runs(qc$tic_id, qc$cadenceno, bit_flag(qc$quality, 29))
  s1 <- r[r$group == 1, ]
  expect_equal(sort(s1$length), c(1L, 3L)) # 105:107 and 112
  s10 <- r[r$group == 10, ]
  expect_equal(s10$length, c(1L, 1L)) # 105 and 107, split by the gap at 106
  expect_equal(nrow(r[r$group == 2, ]), 1L)
  expect_snapshot(names(r)) # schema drift
})

test_that("sharing within a group exposes a flag that only one camera has", {
  # stars 1-3 are camera A, 4-6 camera B; cadences 1:4.
  # cadence 2 is flagged on all of A only; cadence 3 on star 1 only.
  qc <- expand.grid(cadenceno = 1:4, tic_id = 1:6, KEEP.OUT.ATTRS = FALSE)
  flag <- (qc$cadenceno == 2 & qc$tic_id %in% 1:3) |
    (qc$cadenceno == 3 & qc$tic_id == 1)
  cam <- ifelse(qc$tic_id <= 3, "A", "B")
  across <- cadence_share(qc$cadenceno, flag)
  expect_equal(across$share[across$cadenceno == 2], 0.5) # 3 of 6 stars
  g <- grouped_share_summary(cam, qc$cadenceno, flag, thresholds = 0.9)
  expect_equal(g$n_cadences_flagged_any, 2L) # (A, 2) and (A, 3)
  expect_equal(g$n_cadences_at_or_above, 1L) # only (A, 2): 3 of 3
  expect_equal(g$frac_rows_on_such_cadences, 3 / 4)
  # pooled over everyone, the same flag does not reach 0.9
  a <- share_summary(across, thresholds = 0.9)
  expect_equal(a$n_cadences_at_or_above, 0L)
})

test_that("cadence_share rejects mismatched inputs", {
  expect_error(cadence_share(1:3, c(TRUE, FALSE)), "same length")
  expect_snapshot(error = TRUE, cadence_share(1:3, c(TRUE, FALSE)))
})

test_that("cadence_days is the median spacing of finite times", {
  expect_equal(cadence_days(c(0, 1, NA, 3, 4)), 1)
})
