testthat::local_edition(3)

fake_summary <- function(n = 100) {
  tibble::tibble(
    tic_id = seq_len(n) * 11, search_status = "ok",
    flipped_best_snr = as.numeric(seq_len(n)) # 1..100
  )
}

test_that("injection design: 10 stars x 3 depths, periods in range, seeded", {
  s <- fake_summary()
  cfg10 <- utils::modifyList(CONFIG, list(inj_n_stars = 10L))
  d <- injection_design(s, cfg10)
  expect_equal(nrow(d), 30L)
  expect_length(unique(d$tic_id), 10L)
  expect_setequal(d$depth, c(1e-3, 3e-3, 1e-2))
  expect_true(all(d$period >= 1 & d$period <= 10))
  expect_identical(d, injection_design(s, cfg10))
  other <- injection_design(s, utils::modifyList(cfg10, list(inj_seed = 1L)))
  expect_false(identical(d$tic_id, other$tic_id))
  expect_snapshot(names(d)) # schema drift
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
  # the full messages, including the counts
  expect_snapshot(error = TRUE, run_injection_row(row, cad, CONFIG))
  expect_snapshot(error = TRUE, run_injection_row(row, cad[cad$tic_id == 11, ], CONFIG))
  expect_snapshot(error = TRUE, run_injection_row(row, cad[0, ], CONFIG))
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
  expect_equal(v("flipped_q99_9"), 99.901) # 1 + 0.999 * 99
  expect_equal(v("n_real_above_flipped_q99_9"), 3) # 100.5, 101, 150 > 99.901
  # 99.9 must not collapse onto another label (round(99.9) is 100)
  expect_equal(sum(startsWith(th$metric, "flipped_q")), 5L)
  expect_snapshot(print(as.data.frame(th)))
})

test_that("quantile_label keeps 0.99 and 0.999 apart", {
  expect_identical(quantile_label(c(0.5, 0.95, 0.99, 0.999)),
                   c("q50", "q95", "q99", "q99_9"))
})

test_that("threshold_by_camera judges each camera by the global thresholds", {
  s <- fake_summary() # flipped best SNR 1..100
  stars <- tibble::tibble(
    tic_id = s$tic_id, camera = rep(c(1, 2), each = 50),
    best_snr = c(rep(5, 49), 120, rep(5, 49), 100.5) # one star per camera high
  )
  tc <- threshold_by_camera(s, stars, CONFIG)
  v <- function(cam, m) tc$value[tc$camera == cam & tc$metric == m]
  expect_equal(v(1, "n_flipped"), 50)
  expect_equal(v(2, "n_flipped"), 50)
  expect_equal(v(1, "flipped_max"), 50) # camera 1 holds SNRs 1..50
  expect_equal(v(2, "flipped_max"), 100)
  # global q99 = 99.01, global max = 100
  expect_equal(v(1, "n_real_above_global_q99"), 1) # 120
  expect_equal(v(2, "n_real_above_global_q99"), 1) # 100.5
  expect_equal(v(1, "n_real_above_global_max"), 1)
  expect_equal(v(2, "n_real_above_global_max"), 1)
  expect_equal(v(2, "real_max"), 100.5)
})

test_that("threshold_table refuses an empty flipped distribution", {
  s <- fake_summary(5)
  s$flipped_best_snr <- NA_real_
  expect_error(threshold_table(s, tibble::tibble(tic_id = s$tic_id,
                                                  best_snr = 1), CONFIG))
  expect_snapshot(error = TRUE,
                  threshold_table(s, tibble::tibble(tic_id = s$tic_id, best_snr = 1), CONFIG))
})

test_that("assert_prefix passes for a prefix and fails otherwise", {
  expect_true(assert_prefix(c(5, 6, 7, 8), c(5, 6)))
  expect_error(assert_prefix(c(5, 6, 7, 8), c(6, 5)))
  expect_error(assert_prefix(c(5, 6), c(5, 6, 7)))
  expect_snapshot(error = TRUE, assert_prefix(c(5, 6, 7, 8), c(6, 5)))
})

# ---- recovered_alias (owner decision 2026-11-03, plans/0018 amendment 2) -------------

test_that("an alias at half or twice the injected period is not recovered", {
  f <- CONFIG$inj_alias_factors
  tol <- CONFIG$inj_tolerance
  expect_identical(f, c(0.5, 2))
  # by hand: injected 5 d; 10.0 d is 2x, 2.5 d is 1/2x, 5.0 d is the injection itself
  expect_false(recovered(10, 5, tol))
  expect_true(recovered_alias(10, 5, tol, f))
  expect_false(recovered(2.5, 5, tol))
  expect_true(recovered_alias(2.5, 5, tol, f))
  expect_true(recovered(5.02, 5, tol))
  expect_false(recovered_alias(5.02, 5, tol, f)) # recovered rows are never aliases
  # inside and outside the 1 % tolerance of 2 x (relative to the aliased period)
  expect_true(recovered_alias(10.09, 5, tol, f))
  expect_false(recovered_alias(10.11, 5, tol, f))
  expect_true(recovered_alias(2.476, 5, tol, f))
  expect_false(recovered_alias(2.474, 5, tol, f))
  # 3x, 1/3x and unrelated periods are neither recovered nor aliases
  expect_false(recovered_alias(15, 5, tol, f))
  expect_false(recovered_alias(5 / 3, 5, tol, f))
  expect_false(recovered_alias(7.1, 5, tol, f))
  # no period found
  expect_false(recovered_alias(NA_real_, 5, tol, f))
  expect_false(recovered_alias(Inf, 5, tol, f))
})

test_that("recovered and recovered_alias are never both TRUE, over a grid of found periods", {
  f <- CONFIG$inj_alias_factors
  found <- seq(0.4, 12, by = 0.0137)
  rec <- vapply(found, recovered, logical(1), inj_period = 5, tol = 0.01)
  ali <- vapply(found, recovered_alias, logical(1), inj_period = 5, tol = 0.01, factors = f)
  expect_false(any(rec & ali))
  expect_gt(sum(ali), 0L) # the grid does reach the aliases
  expect_gt(sum(rec), 0L)
})

test_that("injection_outcome and injection_counts keep aliases out of the recovered count", {
  expect_identical(injection_outcome(c(TRUE, FALSE, FALSE, NA), c(FALSE, TRUE, FALSE, NA)),
                   c("recovered", "recovered_alias", "missed", NA))
  expect_error(injection_outcome(TRUE, TRUE), "both")
  expect_error(injection_outcome(c(TRUE, FALSE), TRUE), "same length")
  cal <- tibble::tibble(
    kind = c(rep("injection_recovery", 6), "flipped", "positive_control"),
    inj_depth = c(0.001, 0.001, 0.001, 0.01, 0.01, 0.01, NA, 0.002),
    recovered = c(TRUE, FALSE, FALSE, TRUE, TRUE, FALSE, NA, TRUE),
    recovered_alias = c(FALSE, TRUE, FALSE, FALSE, FALSE, TRUE, NA, FALSE)
  )
  n <- injection_counts(cal)
  expect_identical(n$depth, c(0.001, 0.01, NA))
  expect_identical(n$n, c(3L, 3L, 6L))
  expect_identical(n$recovered, c(1L, 2L, 3L)) # exactly sum(recovered): no alias in it
  expect_identical(n$recovered_alias, c(1L, 1L, 2L))
  expect_identical(n$missed, c(1L, 0L, 1L))
  expect_identical(n$recovered + n$recovered_alias + n$missed, n$n)
  # a table stored before the column existed: the alias counts are unknown, not zero
  old <- injection_counts(cal[, setdiff(names(cal), "recovered_alias")])
  expect_identical(old$recovered, n$recovered)
  expect_true(all(is.na(old$recovered_alias)))
  expect_true(all(is.na(old$missed)))
})

test_that("inject_and_search reports the alias and leaves the recovered flag as it was", {
  cad <- data.frame(tic_id = 7, time = 3988.5 + (seq_len(2880) - 1) * (10 / 1440),
                    flux = withr::with_seed(2, 1 + stats::rnorm(2880, 0, 1e-3)), flux_err = 1e-3)
  cfg <- stage_cfg(CONFIG, CONFIG_STAGES$calibrate)
  cfg$seg_min_points <- 100L
  expect_true("inj_alias_factors" %in% names(cfg))
  pretend <- function(period) {
    local_override("bls_search", function(time, flux, err, cfg, top_n) {
      tibble::tibble(rank = 1L, period = period, snr = 9)
    }, frame = parent.frame())
  }
  run <- function(period) {
    pretend(period)
    inject_and_search(cad, 3, 0.01, cfg, "injection_recovery")
  }
  a <- run(6) # twice the injected 3 d
  expect_false(a$recovered)
  expect_true(a$recovered_alias)
  b <- run(3.01)
  expect_true(b$recovered)
  expect_false(b$recovered_alias)
  d <- run(4.4)
  expect_false(d$recovered)
  expect_false(d$recovered_alias)
  expect_identical(names(a), c("kind", "tic_id", "inj_period", "inj_depth", "best_period",
                               "best_snr", "recovered", "recovered_alias", "seconds"))
})
