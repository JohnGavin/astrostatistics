testthat::local_edition(3)

# Segment-edge trimming (plans/0010-segment-edge-trim.md). Order, by design:
# 1. split into segments, 2. drop segments shorter than min_points (counted on
# the WHOLE segment), 3. divide by the WHOLE segment's median, 4. drop cadences
# closer than trim_days to that segment's first or last cadence. So the median
# and the min-points rule are exactly those of stage 1c-seg; only step 4 is new.

# Segments at integer days, 1 day apart inside a segment, 10-day gaps between
# segments: segment i covers start_i, start_i + 1, ..., start_i + n_i - 1.
int_segments <- function(n = c(11, 11, 11), gap = 10) {
  starts <- cumsum(c(0, head(n, -1) - 1 + gap))
  time <- unlist(Map(function(s, k) s + seq_len(k) - 1, starts, n))
  list(time = time, flux = rep(100, length(time)), err = rep(1, length(time)),
       seg = rep(seq_along(n), n))
}

test_that("a margin of 0 is a no-op: identical to normalise_lc()", {
  d <- int_segments()
  d$flux <- d$flux + seq_along(d$flux) %% 7 # not flat, so the medians matter
  nl <- normalise_lc(d$time, d$flux, d$err, gap_days = 5, min_points = 3L)
  pl <- prepare_lc(d$time, d$flux, d$err, gap_days = 5, min_points = 3L,
                   trim_days = 0)
  expect_identical(pl, nl)
  expect_identical(trim_edges(d$time, d$seg, 0), rep(TRUE, length(d$time)))
})

test_that("cadences closer than the margin to either edge of each segment go", {
  d <- int_segments()
  keep <- trim_edges(d$time, d$seg, trim_days = 2)
  # each 11-day segment loses 2 cadences at each end (distance 0 and 1 d);
  # a cadence exactly 2 d from an edge is kept
  per_seg <- tapply(keep, d$seg, sum)
  expect_equal(as.integer(per_seg), c(7L, 7L, 7L))
  first <- d$time[d$seg == 1]
  expect_equal(first[keep[d$seg == 1]], 2:8)
  pl <- prepare_lc(d$time, d$flux, d$err, gap_days = 5, min_points = 3L,
                   trim_days = 2)
  expect_equal(pl$time, d$time[keep])
  expect_equal(pl$segment, d$seg[keep])
  expect_snapshot(print(pl$time))
})

test_that("a segment shorter than twice the margin vanishes; others are kept", {
  # segment 2 spans 3 days (4 cadences): every cadence is within 2 d of an edge
  d <- int_segments(n = c(11, 4, 11))
  keep <- trim_edges(d$time, d$seg, trim_days = 2)
  expect_equal(sum(keep[d$seg == 2]), 0L)
  expect_equal(sum(keep[d$seg == 1]), 7L)
  expect_equal(sum(keep[d$seg == 3]), 7L)
  # a span of exactly twice the margin keeps only its middle cadence
  d5 <- int_segments(n = c(5))
  expect_equal(d5$time[trim_edges(d5$time, d5$seg, trim_days = 2)], 2)
  # a single-cadence segment is gone for any positive margin
  expect_false(trim_edges(0, 1L, trim_days = 0.1))
})

test_that("min-points is decided on the whole segment, before the trim", {
  # segment 1 has 11 cadences: kept at min_points = 10 although only 7
  # survive the trim; segment 2 has 9: dropped whether trimmed or not
  d <- int_segments(n = c(11, 9))
  pl <- prepare_lc(d$time, d$flux, d$err, gap_days = 5, min_points = 10L,
                   trim_days = 2)
  expect_equal(unique(pl$segment), 1L)
  expect_length(pl$time, 7L)
})

test_that("the median is the whole segment's, not the trimmed one's", {
  # low edges: whole-segment median 6, median of the 7 kept cadences 8
  d <- int_segments(n = 11)
  d$flux <- c(1, 1, 5, 6, 7, 8, 9, 10, 11, 1, 1)
  pl <- prepare_lc(d$time, d$flux, d$err, gap_days = 5, min_points = 3L,
                   trim_days = 2)
  expect_equal(stats::median(d$flux), 6)
  expect_equal(pl$flux, c(5, 6, 7, 8, 9, 10, 11) / 6)
  expect_equal(pl$err, rep(1 / 6, 7))
})

test_that("a bad margin aborts clearly", {
  d <- int_segments()
  expect_error(trim_edges(d$time, d$seg, -1), "trim_days")
  expect_error(trim_edges(d$time, d$seg, NA_real_), "trim_days")
  expect_error(trim_edges(d$time, d$seg, c(1, 2)), "trim_days")
  expect_snapshot(error = TRUE, trim_edges(d$time, d$seg, -1))
  expect_identical(trim_edges(numeric(), integer(), 1), logical())
})

test_that("prepare_binned with a margin removes a dip at a segment start", {
  step <- 200 / 86400
  n <- 1000
  time <- c((seq_len(n) - 1) * step, 5 + (seq_len(n) - 1) * step)
  flux <- rep(1000, 2 * n)
  # a 1% dip in the first 0.1 d of segment 2
  flux[time >= 5 & time < 5.1] <- 990
  cad <- data.frame(time = time, flux = flux, flux_err = 1)
  b0 <- prepare_binned(cad, bin_minutes = 10, gap_days = 0.5,
                       min_points = 10L, trim_days = 0)
  expect_equal(min(b0$flux), 0.99)
  b <- prepare_binned(cad, bin_minutes = 10, gap_days = 0.5,
                      min_points = 10L, trim_days = 0.25)
  expect_equal(range(b$flux), c(1, 1))
  expect_true(min(b$time) >= 0.25)
})

test_that("search, flipped search and injection all prepare through prepare_lc", {
  # one preparation path, so the trim is applied identically everywhere
  calls <- function(fn) codetools::findGlobals(fn, merge = FALSE)$functions
  # the injection's preparation lives in injected_binned() (split out so a diagnosis can
  # rebuild the curve a stored row searched); inject_and_search() and run_injection() reach
  # prepare_lc through it or directly
  for (fn in list(prepare_binned, injected_binned, run_injection)) {
    expect_true("prepare_lc" %in% calls(fn))
    expect_false("normalise_lc" %in% calls(fn))
  }
  expect_true("injected_binned" %in% calls(inject_and_search))
  expect_false("normalise_lc" %in% calls(inject_and_search))
  expect_true("seg_edge_trim_days" %in% SEARCH_KEYS)
  expect_true("seg_edge_trim_days" %in% CONFIG_STAGES$calibrate)
})

# ---- evidence helpers (R/segment_compare.R) ----

test_that("the signed edge distance is positive inside a segment, negative in a gap", {
  d <- int_segments() # segments [0, 10], [20, 30], [40, 50]
  dist <- event_signed_edge_distance(d$time, d$seg, c(1.5, 5, 28, 15, 18.5))
  expect_equal(dist, c(1.5, 5, 2, -5, -1.5))
})

test_that("event_edge_context flags a centre in a gap and names the edges around it", {
  d <- int_segments()
  ctx <- event_edge_context(d$time, d$seg, c(1.5, 15, 18.5, 20))
  expect_equal(ctx$centre_in_gap, c(FALSE, TRUE, TRUE, FALSE))
  expect_equal(ctx$signed_edge_dist_d, c(1.5, -5, -1.5, 0))
  # inside a segment: its own start and end; in a gap: the neighbours' edges
  expect_equal(ctx$edge_before_t, c(0, 10, 10, 20))
  expect_equal(ctx$edge_after_t, c(10, 20, 20, 20))
  expect_snapshot(print(as.data.frame(ctx)))
})

test_that("a centre in the trimmed edge is in a gap; cover_d still removes its box", {
  step <- 200 / 86400
  n <- 2000 # one segment of 4.6 d
  cad <- data.frame(tic_id = 1, time = (seq_len(n) - 1) * step, flux = 1000,
                    flux_err = 1)
  stars <- data.frame(tic_id = 1, best_snr = 80)
  signals <- data.frame(tic_id = 1, rank = 1, period = 2, duration = 0.1)
  # centre 0.30 d after the segment start: inside the 0.35 d trim, so in a gap
  # once trimmed; the box (0.25 to 0.35 d) is all removed, margin 0.35 needed
  # only to clear it, but the distance to the new edge is 0.05 d
  # second event centre 2 d in: inside the segment, positive
  events <- data.frame(tic_id = 1, rank = 1, time = c(0.30, 2), depth = 0.01,
                       n_in = c(3L, 5L))
  trimmed <- edge_event_table(cad, stars, signals, events, tics = 1, cutoff = 50,
                              gap_days = 0.5, min_points = 10L, trim_days = 0.35)
  untrimmed <- edge_event_table(cad, stars, signals, events, tics = 1,
                                cutoff = 50, gap_days = 0.5, min_points = 10L,
                                trim_days = 0)
  expect_true(trimmed$centre_in_gap[1])
  expect_lt(trimmed$signed_edge_dist_d[1], 0)
  expect_lt(abs(trimmed$signed_edge_dist_d[1] - (-0.05)), 0.005) # one 200 s step
  expect_false(trimmed$centre_in_gap[2])
  expect_gt(trimmed$signed_edge_dist_d[2], 0)
  expect_false(untrimmed$centre_in_gap[1])
  expect_equal(untrimmed$signed_edge_dist_d[1], 0.30, tolerance = 0.002)
  # box half-width 0.05: with a centre 0.05 d inside the gap it reaches 0 d
  # into kept data, so no margin is needed (cover_d is about 0, one step off)
  expect_lt(abs(trimmed$cover_d[1]), 0.005)
  sig <- edge_signal_table(trimmed)
  expect_equal(sig$n_events_centre_in_gap, 1L)
  expect_lt(sig$min_signed_edge_dist_d, 0)
  # a centre in a gap counts as within 0.25 d of an edge
  expect_equal(sig$n_events_within_0_25d, 1L)
  expect_snapshot(print(as.data.frame(sig)))
})

test_that("edge tables: single-event edge signals and the margin that removes them", {
  step <- 200 / 86400
  n <- 2000 # 4.6 d per segment
  cad <- data.frame(
    tic_id = rep(c(1, 2), each = 2 * n),
    time = rep(c((seq_len(n) - 1) * step, 10 + (seq_len(n) - 1) * step), 2),
    flux = 1000, flux_err = 1
  )
  stars <- data.frame(tic_id = c(1, 2), best_snr = c(150, 80))
  signals <- data.frame(tic_id = c(1, 2), rank = 1, period = c(20, 2),
                        duration = c(0.1, 0.1))
  # star 1: one event 0.05 d after the start of segment 2 (cover 0.1 d)
  # star 2: events well inside segments, plus one 0.3 d from an end
  events <- data.frame(
    tic_id = c(1, 1, 2, 2, 2), rank = 1,
    time = c(10.05, 30, 1, 3, 4.6 - 0.3), depth = 0.01, n_in = c(5, 0, 5, 5, 5)
  )
  ev <- edge_event_table(cad, stars, signals, events, tics = c(1, 2),
                         cutoff = 100, gap_days = 0.5, min_points = 10L,
                         trim_days = 0)
  expect_equal(nrow(ev), 4L) # the event with no data is left out
  expect_equal(ev$cover_d[1], 0.1, tolerance = 1e-9)
  sig <- edge_signal_table(ev)
  expect_equal(sig$tic_id, c(1, 2))
  expect_equal(sig$single_event_edge, c(TRUE, FALSE))
  expect_equal(sig$above_cutoff, c(TRUE, FALSE))
  mc <- margin_cover_table(sig, c(0.05, 0.11, 0.5))
  expect_equal(mc$single_event_edge_removed, c(0L, 1L, 1L))
  expect_equal(mc$other_removed, c(0L, 0L, 0L))
  loss <- trim_loss_table(cad, gap_days = 0.5, min_points = 10L,
                          margins = c(0, 0.1))
  expect_equal(loss$cadences_dropped[1], 0)
  # 0.1 d at 200 s: cadences 0..43 from each edge are < 0.1 d (43 * step =
  # 0.0995 d), so 44 per edge, 2 edges x 2 segments x 2 stars
  expect_equal(loss$cadences_dropped[2], 44 * 8)
  expect_equal(loss$segments, c(4L, 4L))
  expect_snapshot(print(as.data.frame(loss)))
})
