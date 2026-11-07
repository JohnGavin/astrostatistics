# plans/0022-flipped-tail.md: the functions of R/flipped_tail.R, each check made to fail once.

cfg_ft <- list(
  bin_minutes = 10, seg_gap_days = 0.5, seg_min_points = 720L, seg_edge_trim_days = 0.35,
  bls_durations = c(0.03, 0.05, 0.08, 0.12, 0.2), bls_min_period = 0.5, bls_max_period = 28,
  bls_frequency_factor = 1, bls_period_grid = "twopass", bls_grid_oversample = 3, bls_grid_density = 1,
  bls_objective = "snr", bls_top_n = 3L, peak_mask_frac = 0.02
)

# Cadences at 200 s over two segments (a 1.5-day gap), noise 1e-3.
ft_cadences <- function(seed = 1) {
  t1 <- 3000 + seq(0, 12, by = 200 / 86400)
  t2 <- 3013.5 + seq(0, 12, by = 200 / 86400)
  time <- c(t1, t2)
  flux <- withr::with_seed(seed, 100 + stats::rnorm(length(time), 0, 0.1))
  data.frame(tic_id = 1, time = time, flux = flux, flux_err = 0.1)
}

test_that("ft_cohorts: TOP are the highest, CTRL never holds a TOP star, the seed fixes CTRL", {
  res <- data.frame(tic_id = 1:500, search_status = "ok", flipped_best_snr = c(rep(5, 400), 1000 - 0:99))
  a <- ft_cohorts(res, 10, 20, 7)
  expect_equal(sort(a$tic_id[a$cohort == "TOP"]), 401:410)
  expect_false(any(a$tic_id[a$cohort == "CTRL"] %in% a$tic_id[a$cohort == "TOP"]))
  expect_equal(sum(a$cohort == "CTRL"), 20L)
  expect_identical(a, ft_cohorts(res, 10, 20, 7))
  expect_false(identical(a$tic_id, ft_cohorts(res, 10, 20, 8)$tic_id))
  # a tie goes to the lower tic_id
  tie <- data.frame(tic_id = c(9, 3, 5), search_status = "ok", flipped_best_snr = c(10, 10, 1))
  expect_equal(ft_cohorts(tie, 1, 1, 1)$tic_id[1], 3)
  expect_error(ft_cohorts(tie, 3, 3, 1), "needed")
})

test_that("ft_prepare gives the binned curve of prepare_binned() and the segment edges", {
  cad <- ft_cadences()
  p <- ft_prepare(cad, cfg_ft)
  ref <- prepare_binned(cad, cfg_ft$bin_minutes, cfg_ft$seg_gap_days, cfg_ft$seg_min_points, cfg_ft$seg_edge_trim_days)
  expect_equal(p$binned, ref)
  expect_length(p$edges$start, 2L)
  expect_equal(p$edges$start, c(3000, 3013.5), tolerance = 1e-9)
  expect_equal(p$edges$end, c(3012, 3025.5), tolerance = 1e-4)
})

test_that("ft_edge_distance returns the known distance; a wrong edge list changes it", {
  edges <- list(start = c(0, 20), end = c(12, 32))
  expect_equal(ft_edge_distance(c(1, 11.5, 16, 19.5), edges), c(1, 0.5, 4, 0.5))
  expect_false(isTRUE(all.equal(ft_edge_distance(1, list(start = 5, end = 12)), 1)))
})

test_that("ft_reproduces: a stored SNR changed by 1 percent is not reproduced", {
  ok <- ft_reproduces(100, 9.3, 100, 9.3, FT$ft_core$reproduce_tol)
  expect_true(ok$reproduced)
  bad <- ft_reproduces(100, 9.3, 101, 9.3, FT$ft_core$reproduce_tol)
  expect_false(bad$reproduced)
  expect_equal(bad$rel_diff_snr, 0.01)
  expect_false(ft_reproduces(100, 9.3, 100, 9.4, FT$ft_core$reproduce_tol)$reproduced)
  expect_false(ft_reproduces(NA_real_, 9.3, 100, 9.3, FT$ft_core$reproduce_tol)$reproduced)
})

test_that("ft_window_mean is the mean of the points strictly inside the window", {
  t <- c(1, 2, 3, 4, 5)
  f <- c(10, 20, 30, 40, 50)
  expect_equal(ft_window_mean(t, f, c(1.5, 4.5), c(4.5, 9)), c(30, 50))
  expect_true(is.na(ft_window_mean(t, f, 5.5, 7)))
  expect_equal(ft_window_mean(t, f, 1, 4), 25) # 1 and 4 themselves are outside
})

test_that("ft_flipped_events finds a brightening of the real curve as the dominant flipped event", {
  lc <- synthetic_lc(depth = 0, seed = 3, sd = 1e-3)
  flux <- inject_box(lc$time, lc$flux, period = 9.3, t0 = 3995, duration = 0.2, depth = -0.02) # +2 % bump
  r <- ft_flipped_events(data.frame(time = lc$time, flux = flux, err = lc$err), cfg_ft)
  expect_equal(r$peak$period, 9.3, tolerance = 0.02)
  expect_gt(r$peak$snr, 50)
  expect_false(is.na(r$dominant))
  expect_gt(r$events$n_in[r$dominant], 0)
  share <- ft_dominant_share(r$events, r$dominant)
  expect_true(share > 0 && share <= 1)
  expect_true(is.na(ft_dominant_share(r$events, NA_integer_)))
})

test_that("ft_overlap_test: identical windows give a small p, independent windows a large one", {
  curves <- lapply(1:30, function(i) tibble::tibble(time = 3000 + seq(0, 25, by = 0.05)))
  same <- ft_overlap_test(rep(3010, 30), rep(3010.2, 30), curves, n_null = 400, seed = 2, cell = FT$ft_core$cell_days)
  expect_equal(same$S, 30)
  expect_lt(same$p, 0.01)
  spread <- seq(3001, 3024, length.out = 30)
  ind <- ft_overlap_test(spread, spread + 0.2, curves, n_null = 400, seed = 2, cell = FT$ft_core$cell_days)
  expect_lt(ind$S, 5)
  expect_gt(ind$p, 0.05)
})

test_that("ft_window_crowding counts the stars in the cells a window covers", {
  start <- c(10, 10, 20)
  end <- c(10.3, 10.3, 20.3)
  o <- ft_overlap_test(start, end, list(data.frame(time = c(9, 25)), data.frame(time = c(9, 25)), data.frame(time = c(9, 25))),
                       n_null = 20, seed = 1, cell = FT$ft_core$cell_days)
  expect_equal(ft_window_crowding(start, end, o$counts, o$origin, FT$ft_core$cell_days), c(2, 2, 1))
})

test_that("ft_cross_deviation: a brightening shared by the stars shows; none gives about zero", {
  mk <- function(seed, bump) {
    t <- 3000 + seq(0, 25, by = 0.05)
    f <- 1 + withr::with_seed(seed, stats::rnorm(length(t), 0, 1e-3))
    if (bump) f[t > 3010 & t < 3010.4] <- f[t > 3010 & t < 3010.4] + 0.01
    tibble::tibble(time = t, flux = f)
  }
  with_bump <- lapply(1:60, mk, bump = TRUE)
  without <- lapply(1:60, mk, bump = FALSE)
  c_on <- ft_cross_deviation(with_bump, 3010, 3010.4, FT$ft_core$cw_min_stars)
  c_off <- ft_cross_deviation(without, 3010, 3010.4, FT$ft_core$cw_min_stars)
  expect_gt(c_on, 3)
  expect_lt(abs(c_off), 0.5)
  # the null windows (away from the bump) give values near 0 on the bumped stars
  w <- ft_random_windows(without, widths = 0.4, n = 50, seed = 5)
  null <- ft_cross_deviation(without, w$start, w$end, FT$ft_core$cw_min_stars)
  expect_lt(max(abs(null), na.rm = TRUE), 1.5)
  expect_gt(c_on, stats::quantile(abs(null), 0.99, na.rm = TRUE))
  # fewer than min_stars with data gives NA
  expect_true(is.na(ft_cross_deviation(with_bump[1:10], 3010, 3010.4, FT$ft_core$cw_min_stars)))
})

test_that("ft_poisson_binomial_upper agrees with the binomial for equal probabilities", {
  expect_equal(ft_poisson_binomial_upper(7, rep(0.3, 20)), stats::pbinom(6, 20, 0.3, lower.tail = FALSE))
  expect_equal(ft_poisson_binomial_upper(0, c(0.2, 0.5)), 1)
  expect_equal(ft_poisson_binomial_upper(3, c(0.2, 0.5)), 0)
  expect_equal(ft_poisson_binomial_upper(2, c(0.2, 0.5)), 0.1)
  expect_error(ft_poisson_binomial_upper(1, c(0.2, 1.5)), "Probabilities")
})

test_that("ft_edge_probability is the share of the star's own times near an edge", {
  edges <- list(start = 0, end = 10)
  expect_equal(ft_edge_probability(0:10, edges, 1), 4 / 11) # 0, 1, 9, 10
})

test_that("ft_nn_test flags a tight cluster on the sky and not a random set", {
  withr::local_seed(11)
  ra <- stats::runif(2000, 80, 83)
  dec <- stats::runif(2000, 15, 18)
  tight <- 1:30
  ra[tight] <- 81 + stats::runif(30, 0, 0.05)
  dec[tight] <- 16 + stats::runif(30, 0, 0.05)
  a <- ft_nn_test(ra, dec, tight, n_null = 200, seed = 1, q_prob = FT$ft_core$nn_null_prob)
  expect_lt(a$observed, a$null_q05)
  expect_lt(a$p, 0.01)
  b <- ft_nn_test(ra, dec, 100:129, n_null = 200, seed = 1, q_prob = FT$ft_core$nn_null_prob)
  expect_gt(b$p, 0.05)
})

test_that("ft_local_density counts the neighbours within the radius", {
  ra <- c(0, 0.01, 0.02, 1)
  dec <- c(0, 0, 0, 0)
  expect_equal(ft_local_density(ra, dec, 0.015), c(1, 2, 1, 0))
})

test_that("ft_shard_concentration flags a tail confined to 3 shards, not a spread one", {
  shard <- rep(1:100, each = 50)
  v <- rep(1, 5000)
  conc <- v
  conc[1:30] <- 500 # all in shard 1
  conc[51:60] <- 500 # shard 2
  conc[101:110] <- 500 # shard 3
  a <- ft_shard_concentration(shard, conc, 200, n_null = 300, seed = 3, q_prob = FT$ft_core$null_prob)
  expect_equal(a$n_shards, 3)
  expect_lt(a$p, 0.01)
  spread <- v
  spread[seq(1, 5000, by = 100)] <- 500
  b <- ft_shard_concentration(shard, spread, 200, n_null = 300, seed = 3, q_prob = FT$ft_core$null_prob)
  expect_gt(b$p, 0.05)
})

test_that("ft_density_ratio is the densest-decile share over the sparsest-decile share", {
  dens <- 1:1000
  val <- rep(1, 1000)
  val[901:1000][1:30] <- 500
  r <- ft_density_ratio(dens, val, 200, FT$ft_core$density_decile_probs)
  expect_equal(r$share_densest, 0.3)
  expect_equal(r$share_sparsest, 0)
  expect_true(is.infinite(r$ratio))
  expect_true(is.na(ft_density_ratio(dens, rep(1, 1000), 200, FT$ft_core$density_decile_probs)$ratio))
})

base_m <- function(...) {
  m <- list(n_top_read = 100, n_ctrl_read = 200, S_top = 2, p_overlap = 0.5, frac_c = 0.01, edge_share = 0.1,
            edge_p = 0.5, edge_expected = 0.15, harmonic_share = 0.5, nn_below_q05 = FALSE,
            p_tessmag = 0.5, p_density = 0.5, density_ratio = 1)
  utils::modifyList(m, list(...))
}
verdict_of <- function(m, h) ft_decide(m, FT$ft_core)$verdict[ft_decide(m, FT$ft_core)$hypothesis == h]

test_that("ft_decide: each hypothesis is supported by its own pattern only", {
  expect_equal(verdict_of(base_m(S_top = 30, p_overlap = 0.0005, frac_c = 0.5), "H1"), "SUPPORTED")
  expect_equal(verdict_of(base_m(), "H1"), "REFUTED")
  expect_equal(verdict_of(base_m(S_top = 12, p_overlap = 0.002, frac_c = 0.15), "H1"), "INDETERMINATE")
  expect_equal(verdict_of(base_m(harmonic_share = 0.8), "H2"), "SUPPORTED")
  expect_equal(verdict_of(base_m(harmonic_share = 0.8, edge_share = 0.6), "H2"), "INDETERMINATE")
  expect_equal(verdict_of(base_m(harmonic_share = 0.1), "H2"), "REFUTED")
  expect_equal(verdict_of(base_m(edge_share = 0.7, edge_p = 1e-6), "H3"), "SUPPORTED")
  expect_equal(verdict_of(base_m(edge_share = 0.2), "H3"), "REFUTED")
  expect_equal(verdict_of(base_m(edge_share = 0.4, edge_p = 0.2), "H3"), "INDETERMINATE")
  expect_equal(verdict_of(base_m(S_top = 8, p_overlap = 0.001, frac_c = 0.02, nn_below_q05 = TRUE), "H5"), "SUPPORTED")
  expect_equal(verdict_of(base_m(p_tessmag = 0.001, density_ratio = 4), "H6"), "SUPPORTED")
  expect_equal(verdict_of(base_m(), "H6"), "REFUTED")
})

test_that("ft_decide: a thin read makes every verdict INDETERMINATE; a missing number supports nothing", {
  expect_true(all(ft_decide(base_m(n_top_read = 94, S_top = 30, p_overlap = 0.0005, frac_c = 0.5), FT$ft_core)$verdict == "INDETERMINATE"))
  expect_true(all(ft_decide(base_m(n_ctrl_read = 189), FT$ft_core)$verdict == "INDETERMINATE"))
  expect_false(verdict_of(base_m(frac_c = NA_real_, S_top = 30, p_overlap = 0.0005), "H1") == "SUPPORTED")
  expect_error(ft_decide(list(S_top = 1), FT$ft_core), "lacks")
})

test_that("ft_overall follows the plan", {
  v <- function(...) tibble::tibble(hypothesis = c("H1", "H2"), verdict = c(...))
  expect_equal(ft_overall(v("SUPPORTED", "REFUTED"), 0.8, TRUE, FT$ft_core$rule$overall_explained_min), "PASS")
  expect_equal(ft_overall(v("SUPPORTED", "REFUTED"), 0.5, TRUE, FT$ft_core$rule$overall_explained_min), "FAIL")
  expect_equal(ft_overall(v("REFUTED", "REFUTED"), 0, TRUE, FT$ft_core$rule$overall_explained_min), "FAIL")
  expect_equal(ft_overall(v("INDETERMINATE", "REFUTED"), 0, TRUE, FT$ft_core$rule$overall_explained_min), "INDETERMINATE")
  expect_equal(ft_overall(v("SUPPORTED", "REFUTED"), 0.9, FALSE, FT$ft_core$rule$overall_explained_min), "INDETERMINATE")
})

TF <- function(ra, dec, time, n_perm = FT$ft_core$track_n_perm, seed = FT$ft_core$track_rng_seed) {
  ft_track_fit(ra, dec, time, FT$ft_core$track_gap_deg, FT$ft_core$track_min_n, n_perm, seed)
}

test_that("ft_track_fit finds times that follow a line in right ascension, and not shuffled ones", {
  withr::local_seed(4)
  ra <- stats::runif(40, 80, 86)
  dec <- 14.2 + stats::runif(40, 0, 0.05)
  line <- 4100 - 4 * ra + stats::rnorm(40, 0, 0.3)
  a <- TF(ra, dec, line, n_perm = 300, seed = 1)
  expect_equal(nrow(a), 1L)
  expect_gt(a$r_squared, 0.95)
  expect_lt(a$p_perm, 0.01)
  expect_equal(a$slope_days_per_deg, -4, tolerance = 0.1)
  b <- TF(ra, dec, stats::runif(40, 4000, 4045), n_perm = 300, seed = 1)
  expect_gt(b$p_perm, 0.05)
  # a group below min_n is dropped, and a declination gap splits groups
  expect_equal(nrow(TF(ra[1:4], dec[1:4], line[1:4])), 0L)
  two <- TF(c(ra, ra), c(dec, dec + 3), c(line, line), n_perm = 50, seed = 1)
  expect_equal(nrow(two), 2L)
})
