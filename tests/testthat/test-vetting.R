testthat::local_edition(3)

# Two stars with three signals each. Events with data per signal:
# star 1: rank 1 has 1 event with data (the others have n_in = 0 or are absent),
#         rank 2 has 3, rank 3 has 2
# star 2: rank 1 has 2, rank 2 has 0 (no event row), rank 3 has 1
vet_fixture <- function() {
  signals <- data.frame(
    tic_id = rep(c(1, 2), each = 3), rank = rep(1:3, 2),
    period = c(10, 2, 3, 4, 5, 6), t0 = 0, duration = 0.1,
    snr = c(90, 40, 30, 60, 50, 20)
  )
  events <- data.frame(
    tic_id = c(1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2),
    rank = c(1, 1, 2, 2, 2, 3, 3, 3, 1, 1, 3),
    n_in = c(5L, 0L, 4L, 4L, 4L, 2L, 3L, 0L, 6L, 1L, 2L)
  )
  list(signals = signals, events = events)
}

test_that("count_events_with_data counts events with a binned point in the box", {
  f <- vet_fixture()
  n <- count_events_with_data(f$signals, f$events)
  expect_equal(n$n_events_data, c(1L, 3L, 2L, 2L, 0L, 1L))
  expect_equal(nrow(n), nrow(f$signals))
  # no events at all: every signal has 0
  expect_equal(count_events_with_data(f$signals, f$events[0, ])$n_events_data,
               rep(0L, 6))
  expect_snapshot(print(as.data.frame(n)))
})

test_that("the rule keeps the best passing signal and drops a star with none", {
  f <- vet_fixture()
  n <- count_events_with_data(f$signals, f$events)
  # N = 1: any signal with data counts
  expect_equal(best_vetted_snr(n, c(1, 2, 3), 1), c(90, 60, NA))
  # N = 2: star 1 rank 1 (1 event) no longer counts, rank 2 (3 events) does;
  # star 2 rank 1 (2 events) counts; star 3 has no signal
  expect_equal(best_vetted_snr(n, c(1, 2, 3), 2), c(40, 60, NA))
  # N = 4: nothing passes
  expect_equal(best_vetted_snr(n, c(1, 2), 4), c(NA_real_, NA_real_))
})

test_that("switched off (min_events = 1) the vetted values equal the unvetted ones", {
  # every signal from a real search has at least one event with data, so N = 1
  # must reproduce best_snr, the flipped best SNR and the baseline cutoff
  set.seed(3)
  tics <- 1:200
  sig <- data.frame(tic_id = rep(tics, each = 3), rank = rep(1:3, 200),
                    snr = c(t(replicate(200, sort(stats::runif(3, 5, 60),
                                                  decreasing = TRUE)))),
                    n_events_data = sample(1:6, 600, replace = TRUE))
  # every star keeps one passing signal (rank 3 has 6 events), so no star drops
  # out of the null sample: dropping stars can move a quantile either way
  sig$n_events_data[sig$rank == 3] <- 6L
  flip <- sig
  flip$snr <- sig$snr / 2
  stars <- data.frame(
    tic_id = tics, search_status = "ok",
    best_snr = as.numeric(tapply(sig$snr, sig$tic_id, max)[as.character(tics)]),
    flipped_best_snr = as.numeric(tapply(flip$snr, flip$tic_id, max)[as.character(tics)])
  )
  v1 <- vetting_star_table(stars, sig, flip, 1L)
  expect_equal(v1$best_snr_vetted, as.numeric(stars$best_snr))
  expect_equal(v1$flipped_best_snr_vetted, as.numeric(stars$flipped_best_snr))
  thr <- data.frame(metric = "flipped_q99",
                    value = stats::quantile(stars$flipped_best_snr, 0.99,
                                            names = FALSE, type = 7))
  s1 <- vetting_summary_table(v1, thr, 1L)
  val <- function(s, m) s$value[s$metric == m]
  expect_equal(val(s1, "cutoff_vetted"), val(s1, "cutoff_baseline"))
  expect_equal(val(s1, "n_above_vetted"), val(s1, "n_above_baseline"))
  expect_equal(val(s1, "n_left_list"), 0)
  expect_equal(val(s1, "n_entered_list"), 0)
  # with the rule on, the cutoff cannot rise and every best SNR can only fall
  v3 <- vetting_star_table(stars, sig, flip, 3L)
  expect_true(all(v3$best_snr_vetted <= v3$best_snr | is.na(v3$best_snr_vetted)))
  s3 <- vetting_summary_table(v3, thr, 3L)
  expect_equal(val(s3, "n_flipped_no_passing"), 0)
  expect_lte(val(s3, "cutoff_vetted"), val(s3, "cutoff_baseline") + 1e-9)
  expect_snapshot(print(as.data.frame(s3), digits = 6))
})

test_that("a vetted cutoff needs at least one passing flipped signal", {
  expect_error(vetting_cutoff(c(NA_real_, NA_real_)), "no cutoff")
  expect_equal(vetting_cutoff(c(1, 2, 3, NA), prob = 0.5), 2)
})

test_that("combine_flipped_signals checks coverage and the stored rank-1 SNR", {
  summary <- data.frame(tic_id = c(1, 2, 3),
                        search_status = c("ok", "ok", "too_few_points"),
                        flipped_best_snr = c(10, 20, NA))
  one <- function(tic, snr) {
    tibble::tibble(tic_id = tic, rank = 1:2, period = 1, t0 = 0, duration = 0.1,
                   snr = c(snr, snr / 2), n_events_data = c(3L, 2L))
  }
  ok <- combine_flipped_signals(list(one(1, 10), one(2, 20)), summary)
  expect_equal(nrow(ok), 4L)
  expect_error(combine_flipped_signals(list(one(1, 10), one(2, 20.5)), summary),
               "differs from the stored")
  expect_error(combine_flipped_signals(list(one(1, 10)), summary),
               "no rank-1 flipped signal")
})

test_that("the repeated flipped search reproduces the stored flipped SNR and counts events", {
  lc <- synthetic_lc(depth = 4e-3)
  item <- list(
    manifest = manifest_row(7, "ok", rows_total = 8280L, rows_kept = 8280L),
    cadences = tibble::tibble(tic_id = 7, time = lc$time, flux = lc$flux,
                              flux_err = lc$err, quality = 0L)
  )
  r <- search_one(item, CONFIG)
  fl <- flipped_signals_one(item, CONFIG)
  expect_equal(nrow(fl), CONFIG$bls_top_n)
  expect_equal(fl$snr[1], r$summary$flipped_best_snr)
  expect_true(all(fl$n_events_data >= 1L))
  expect_equal(nrow(combine_flipped_signals(list(fl), r$summary)), nrow(fl))
  # a star the search skipped gives no rows, with the same columns
  none <- flipped_signals_one(
    list(manifest = manifest_row(5, "download_failed"), cadences = NULL), CONFIG
  )
  expect_equal(nrow(none), 0L)
  expect_equal(names(none), names(fl))
  expect_snapshot(names(fl))
})

test_that("the control keeps its verdict only if the matched signal passes the rule", {
  controls <- data.frame(tic_id = c(10, 11, 12), verdict = c("RECOVERED", "RECOVERED", "NOT RECOVERED"),
                         reported_rank = c(2L, 1L, NA))
  sig <- data.frame(tic_id = c(10, 10, 11, 12), rank = c(1, 2, 1, 1),
                    period = 1, t0 = 0, duration = 0.1, snr = 5)
  ev <- data.frame(tic_id = c(10, 10, 10, 11), rank = c(2, 2, 1, 1),
                   n_in = c(3L, 4L, 5L, 2L))
  v2 <- control_vetting(controls, sig, ev, 2L)
  expect_equal(v2$n_events_data_matched, c(2L, 1L, NA))
  expect_equal(v2$verdict_with_rule,
               c("RECOVERED", "NOT RECOVERED (fails the rule)", "NOT RECOVERED"))
  expect_equal(control_vetting(controls, sig, ev, 1L)$verdict_with_rule[2], "RECOVERED")
  expect_snapshot(print(as.data.frame(v2)))
})

test_that("min_events belongs to the vet stage and to no other", {
  expect_true("min_events" %in% CONFIG_STAGES$vet)
  expect_false("min_events" %in% unlist(CONFIG_STAGES[names(CONFIG_STAGES) != "vet"]))
})
