fake_summary <- function(n = 100) {
  tibble::tibble(
    tic_id = seq_len(n) * 11, search_status = "ok",
    flipped_best_snr = as.numeric(seq_len(n)) # 1..100
  )
}

test_that("injection design: 10 stars x 3 depths, periods in range, seeded", {
  s <- fake_summary()
  d <- injection_design(s)
  expect_equal(nrow(d), 30L)
  expect_length(unique(d$tic_id), 10L)
  expect_setequal(d$depth, c(1e-3, 3e-3, 1e-2))
  expect_true(all(d$period >= 1 & d$period <= 10))
  expect_identical(d, injection_design(s))
  other <- injection_design(s, utils::modifyList(CONFIG, list(inj_seed = 1L)))
  expect_false(identical(d$tic_id, other$tic_id))
})

test_that("injection design only uses searched stars", {
  s <- fake_summary(20)
  s$search_status[1:15] <- "no_good_rows"
  d <- injection_design(s)
  expect_true(all(d$tic_id %in% s$tic_id[16:20]))
})

test_that("threshold quantiles and exceedance counts are exact", {
  s <- fake_summary() # flipped best SNR 1..100
  stars <- tibble::tibble(tic_id = s$tic_id,
                          best_snr = c(rep(5, 96), 99.5, 100.5, 101, 150))
  th <- threshold_table(s, stars)
  v <- function(m) th$value[th$metric == m]
  expect_equal(v("flipped_q50"), 50.5)
  expect_equal(v("flipped_q99"), 99.01)
  expect_equal(v("flipped_max"), 100)
  expect_equal(v("n_real_above_flipped_q99"), 4) # 99.5, 100.5, 101, 150 > 99.01
  expect_equal(v("n_real_above_flipped_max"), 3) # 100.5, 101, 150 -> >100
})

test_that("threshold_table refuses an empty flipped distribution", {
  s <- fake_summary(5)
  s$flipped_best_snr <- NA_real_
  expect_error(threshold_table(s, tibble::tibble(tic_id = s$tic_id,
                                                  best_snr = 1)))
})

test_that("assert_prefix passes for a prefix and fails otherwise", {
  expect_true(assert_prefix(c(5, 6, 7, 8), c(5, 6)))
  expect_error(assert_prefix(c(5, 6, 7, 8), c(6, 5)))
  expect_error(assert_prefix(c(5, 6), c(5, 6, 7)))
})
