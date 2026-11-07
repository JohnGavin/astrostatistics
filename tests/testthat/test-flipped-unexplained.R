# plans/0022-flipped-tail.md, Amendment 3: tests of the unexplained half of the flipped tail

A3 <- FT$ft_a3
A3B <- FT$ft_bars
FF <- function(m) fu_faint_flag(m, FT_SVC$margin_mag, A3B$float_tol)
OC <- function(...) fu_overlap_count(..., tol = A3B$float_tol)
CU <- function(null_cw, null_nc) fu_cutoffs(null_cw, null_nc, FT$ft_core$null_prob)
SP <- function(b, start, end) fu_spike(b, start, end, A3$spike_share, A3$spike_min_points)
GP <- function(b, centre, duration, edges, bin_minutes) fu_gap(b, centre, duration, edges, bin_minutes, A3$cover_min, A3$edge_days)
DC <- function(excess, p) fu_decide(excess, p, A3B)
# (R/flipped_unexplained.R). Each check was made to fail once on purpose (the way is named in the test).

mk_windows <- function() {
  data.frame(
    condition = c("TOP", "TOP", "TOP", "TOP", "CTRL", "SHIFT", "TOP"),
    tic_id = c(1, 2, 3, 4, 5, 1, 6),
    query_ok = c(TRUE, TRUE, FALSE, TRUE, TRUE, TRUE, TRUE),
    hit = c(TRUE, FALSE, NA, FALSE, FALSE, FALSE, NA)
  )
}

test_that("fu_unexplained_set: answered TOP windows with no hit, nothing else", {
  u <- fu_unexplained_set(mk_windows())
  expect_equal(sort(u), c(2, 4))
  # a hit is explained (red if hit rows were kept), a failed window is in neither half (red if NA counted as no hit)
  expect_false(1 %in% u)
  expect_false(3 %in% u)
  # an answered window whose hit is missing is not "no hit" (red if NA were read as FALSE)
  expect_false(6 %in% u)
  # control and shifted rows never enter
  expect_false(5 %in% u)
})

mk_matched <- function(vmag, v_lim, near = TRUE, hit = FALSE) {
  data.frame(vmag = vmag, v_lim = v_lim, near = near, hit = hit)
}

test_that("fu_faint_flag: an object near the star, fainter than the limit by at most the band", {
  expect_true(FF(mk_matched(17.0, 16.0)))
  # exactly at the band edge is in, 0.1 beyond is out (red when the band is 1.0 or 2.0 instead of 1.5)
  expect_true(FF(mk_matched(17.5, 16.0)))
  expect_false(FF(mk_matched(17.6, 16.0)))
  # at or brighter than the limit is a hit, not a faint match; the window is explained already
  expect_false(FF(mk_matched(15.0, 16.0, hit = TRUE)))
  expect_false(FF(mk_matched(16.0, 16.0)))
  # a far object is not a match
  expect_false(FF(mk_matched(17.0, 16.0, near = FALSE)))
  # a window with a hit is never a faint-only window even if a faint object is also near
  expect_false(FF(rbind(mk_matched(17.0, 16.0), mk_matched(15.0, 16.0, hit = TRUE))))
  # no objects, a missing magnitude or a missing limit: not flagged
  expect_false(FF(mk_matched(numeric(), numeric(), logical(), logical())))
  expect_false(FF(mk_matched(NA_real_, 16.0)))
  expect_false(FF(mk_matched(17.0, NA_real_)))
})

test_that("fu_overlap_count: other windows that overlap, by centre distance and half-widths", {
  # window 10 +- 0.05; others at 10.08 (width 0.1: overlaps, distance 0.08 <= 0.1), 10.2 (no), 9.93 (width 0.1: yes)
  n <- OC(centre = 10, width = 0.1, other_centre = c(10.08, 10.2, 9.93, 20), other_width = c(0.1, 0.1, 0.1, 0.1))
  expect_equal(n, 2)
  # windows 1 d apart are not counted (red if the tolerance were a whole day)
  expect_equal(OC(10, 0.1, 11, 0.1), 0)
  # touching windows count (closed intervals), and missing others are ignored
  expect_equal(OC(10, 0.1, c(10.1, NA), c(0.1, 0.1)), 1)
  # vectorised over the windows
  expect_equal(OC(c(10, 15), 0.1, c(10.05, 15.2, 15.05), 0.1), c(1, 1))
})

test_that("fu_cutoffs and fu_shared_flag: the 99th percentile of the null decides, either statistic", {
  set.seed(1)
  cut <- CU(null_cw = seq(-1, 1, length.out = 1001), null_nc = c(rep(0, 980), rep(5, 20)))
  expect_equal(cut$cw, 0.98, tolerance = 1e-9)
  expect_equal(cut$nc, 5)
  # strictly above the cut-off
  expect_equal(fu_shared_flag(cw = c(0.5, 0.99, NA, NA), nc = c(0, 0, 6, 5), cut), c(FALSE, TRUE, TRUE, FALSE))
  # red when the flag used >= instead of >: a count of exactly the cut-off would be flagged
  expect_false(fu_shared_flag(NA_real_, 5, cut))
})

test_that("fu_spike: effective number of points of the event", {
  b_flat <- data.frame(time = seq(0, 0.5, by = 1 / 144), flux = 1)
  inwin <- b_flat$time >= 0.1 & b_flat$time <= 0.3
  b_flat$flux[inwin] <- 1.01 # flat 12+ point event
  expect_false(SP(b_flat, 0.1, 0.3))
  b_one <- b_flat
  b_one$flux <- 1
  b_one$flux[which(b_one$time >= 0.2)[1]] <- 1.05 # one point carries everything
  expect_true(SP(b_one, 0.1, 0.3))
  # two points carry everything: still a spike. Three points 0.04, 0.04, 0.02 above the median: the largest
  # alone holds 0.4 (not a spike), the largest two 0.8 (a spike). Red when only the largest point is counted.
  b_two <- b_one
  ix <- which(b_two$time >= 0.2)[1:3]
  b_two$flux[ix] <- c(1.04, 1.04, 1.02)
  expect_true(SP(b_two, 0.1, 0.3))
  # fewer than 3 points in the window: cannot be called a spike (that is the gap flag's business)
  expect_false(SP(b_one, 0.2, 0.2 + 1.5 / 144))
  # no brightening at all: no positive excess, not a spike
  b_dip <- b_flat
  b_dip$flux[inwin] <- 0.99
  expect_false(SP(b_dip, 0.1, 0.3))
})

test_that("fu_gap: thin cover or a centre near a segment edge", {
  edges <- list(start = 0, end = 20)
  full <- data.frame(time = seq(9.9, 10.1, by = 1 / 144), flux = 1)
  expect_false(GP(full, centre = 10, duration = 0.2, edges = edges, bin_minutes = 10))
  half <- full[full$time < 10, ]
  expect_true(GP(half, 10, 0.2, edges, 10)) # half covered
  # 0.3 d from the end of a segment is an edge case, 1 d is not (red if the distance were 0.2)
  full3 <- data.frame(time = seq(19.6, 19.8, by = 1 / 144), flux = 1)
  expect_true(GP(full3, centre = 19.7, duration = 0.2, edges = edges, bin_minutes = 10))
  expect_false(GP(full, 10, 0.2, list(start = 9, end = 20), 10))
  # nothing at all in the window is a gap
  expect_true(GP(full[0, ], 10, 0.2, edges, 10))
})

test_that("fu_fisher_greater and fu_binom_greater are one-sided", {
  expect_lt(fu_fisher_greater(40, 48, 5, 50), 1e-10)
  expect_gt(fu_fisher_greater(5, 50, 40, 48), 0.99)
  expect_lt(fu_binom_greater(30, 48, 0.02), 1e-10)
  expect_gt(fu_binom_greater(0, 48, 0.02), 0.99)
})

test_that("fu_decide: SUPPORTED, REFUTED, INDETERMINATE by the rule of the plan", {
  # big excess, small p
  expect_equal(DC(0.40, c(1e-6, 1e-4)), "SUPPORTED")
  # tiny excess is refuted whatever the p
  expect_equal(DC(0.05, 1e-9), "REFUTED")
  # p of 0.05 or more refutes, even with a large excess
  expect_equal(DC(0.40, c(1e-6, 0.06)), "REFUTED")
  # between: excess 0.15 passes the p but not the 0.25 bar (red if the bar were 0.10)
  expect_equal(DC(0.15, 1e-6), "INDETERMINATE")
  # p between alpha/3 and 0.05 is not enough for support (red if alpha were not split)
  expect_equal(DC(0.40, 0.03), "INDETERMINATE")
  # exactly at the bars: 0.25 supports, 0.10 is not refuted
  expect_equal(DC(0.25, 0.01), "SUPPORTED")
  expect_equal(DC(0.10, 0.01), "INDETERMINATE")
  # a missing number is never read as support or as refutation
  expect_equal(DC(NA_real_, 0.01), "INDETERMINATE")
  expect_equal(DC(0.40, NA_real_), "INDETERMINATE")
})

test_that("fu_new_explained and fu_combined_share: chance flags are subtracted", {
  # 48 windows; hypothesis A flags windows 1..20, B flags 15..30; chance rates 0.1 and 0.05
  fa <- seq_len(48) %in% 1:20
  fb <- seq_len(48) %in% 15:30
  union_n <- sum(fa | fb) # 30
  expect_equal(union_n, 30)
  expected_chance <- 48 * (1 - 0.9 * 0.95)
  expect_equal(fu_new_explained(list(fa, fb), c(0.1, 0.05)), union_n - expected_chance)
  # nothing flagged beyond chance gives 0, not a negative number
  expect_equal(fu_new_explained(list(seq_len(48) %in% 1:2), 0.5), 0)
  # no supported hypothesis: nothing new
  expect_equal(fu_new_explained(list(), numeric()), 0)
  # share: (hits + new) / answered; 51 + 0 over 99 is 0.5151..., 51 + 29 is 0.808...
  expect_equal(fu_combined_share(51, 99, 0), 51 / 99)
  expect_gte(fu_combined_share(51, 99, 29), 0.80)
  expect_lt(fu_combined_share(51, 99, 28), 0.80)
  expect_true(fu_mask_justified(fu_combined_share(51, 99, 29), A3B$share_mask))
  expect_false(fu_mask_justified(fu_combined_share(51, 99, 28), A3B$share_mask))
})

test_that("fu_refusing_fetch: no request can leave, and misses are counted", {
  f <- fu_refusing_fetch()
  expect_error(f$fn("https://example.invalid/x"), "no request")
  expect_error(f$fn("https://example.invalid/y"), "no request")
  expect_equal(f$misses(), 2L)
  # through the cache reader: a cached file is read without touching the fetch, a missing one is a failed read
  d <- withr::local_tempdir()
  p <- file.path(d, "a.json")
  writeLines("[]", p)
  g <- fu_refusing_fetch()
  r <- sb_fetch_cached("u", p, g$fn, waits = numeric(), note_max = FT_SVC$note_max_chars, http_ok = FT_SVC$http_ok, http_empty = FT_SVC$http_empty)
  expect_true(r$ok)
  expect_equal(g$misses(), 0L)
  r2 <- sb_fetch_cached("u", file.path(d, "missing.json"), g$fn, waits = numeric(), note_max = FT_SVC$note_max_chars, http_ok = FT_SVC$http_ok, http_empty = FT_SVC$http_empty)
  expect_false(r2$ok)
  expect_equal(g$misses(), 1L)
})
