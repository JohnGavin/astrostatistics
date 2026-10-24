fake_summary <- function(n = 100) {
  tibble::tibble(
    tic_id = seq_len(n) * 11, search_status = "ok",
    flipped_best_snr = as.numeric(seq_len(n)) # 1..100
  )
}

test_that("injection design: 10 stars x 3 depths, periods in range, seeded", {
  s <- fake_summary()
  d <- injection_design(s, CONFIG)
  expect_equal(nrow(d), 30L)
  expect_length(unique(d$tic_id), 10L)
  expect_setequal(d$depth, c(1e-3, 3e-3, 1e-2))
  expect_true(all(d$period >= 1 & d$period <= 10))
  expect_identical(d, injection_design(s, CONFIG))
  other <- injection_design(s, utils::modifyList(CONFIG, list(inj_seed = 1L)))
  expect_false(identical(d$tic_id, other$tic_id))
})

test_that("injection design only uses searched stars", {
  s <- fake_summary(20)
  s$search_status[1:15] <- "no_good_rows"
  d <- injection_design(s, CONFIG)
  expect_true(all(d$tic_id %in% s$tic_id[16:20]))
})

fake_cadences <- function(ids = c(11, 22, 33), n = 50) {
  tibble::tibble(
    tic_id = rep(ids, each = n),
    time = rep(seq_len(n), length(ids)),
    flux = 1, flux_err = 1e-3
  )
}

test_that("each injection branch gets one star's rows, in design order", {
  cad <- fake_cadences()
  design <- tibble::tibble(tic_id = c(22, 22, 11, 33), depth = 1, period = 2)
  lcs <- split_injection_lcs(cad, design)
  expect_length(lcs, nrow(design))
  for (i in seq_along(lcs)) {
    expect_identical(unique(lcs[[i]]$tic_id), design$tic_id[i])
    expect_equal(nrow(lcs[[i]]), 50L)
  }
})

test_that("an injection branch refuses more than one star's data", {
  cad <- fake_cadences()
  row <- tibble::tibble(tic_id = 22, depth = 1e-2, period = 3)
  # the old payload: the whole table
  expect_error(run_injection_row(row, cad, CONFIG), "wrong star")
  # another star's rows
  expect_error(run_injection_row(row, cad[cad$tic_id == 11, ], CONFIG),
               "wrong star")
  # nothing at all
  expect_error(run_injection_row(row, cad[0, ], CONFIG), "wrong star")
})

test_that("inj_results maps over per-star light curves, not the cadences table", {
  src <- paste(readLines(file.path(project_root, "_targets.R")), collapse = "\n")
  # the whole definition of the target, from its name to its map() pattern
  inj <- regmatches(src, regexpr("inj_results,[^)]*\\)[^)]*map\\([^)]*\\)", src))
  expect_length(inj, 1L)
  expect_match(inj, "map\\(inj_design, inj_lcs\\)")
  expect_false(grepl("cadences", inj))
})

test_that("threshold quantiles and exceedance counts are exact", {
  s <- fake_summary() # flipped best SNR 1..100
  stars <- tibble::tibble(tic_id = s$tic_id,
                          best_snr = c(rep(5, 96), 99.5, 100.5, 101, 150))
  th <- threshold_table(s, stars, CONFIG)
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
                                                  best_snr = 1), CONFIG))
})

test_that("assert_prefix passes for a prefix and fails otherwise", {
  expect_true(assert_prefix(c(5, 6, 7, 8), c(5, 6)))
  expect_error(assert_prefix(c(5, 6, 7, 8), c(6, 5)))
  expect_error(assert_prefix(c(5, 6), c(5, 6, 7)))
})
