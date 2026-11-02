testthat::local_edition(3)

# Six stars. Real rank-1 period is 2 for all; the flipped rank-1 period is
#   1: 2.018  ratio 1.009  -> matches at 1 (inside 1%)
#   2: 4.0    ratio 2      -> matches at 2
#   3: 1.0    ratio 0.5    -> matches at 0.5
#   4: 2.1    ratio 1.05   -> no match (and its flipped rank 2 DOES match: ignored)
#   5: 2.022  ratio 1.011  -> no match (just outside 1%)
#   6: no flipped rows at all -> not flagged
vf_fixture <- function() {
  signals <- data.frame(
    tic_id = rep(1:6, each = 2), rank = rep(1:2, 6), period = rep(c(2, 7), 6),
    snr = c(90, 20, 80, 20, 70, 20, 60, 20, 50, 20, 40, 20)
  )
  flipped <- data.frame(
    tic_id = c(1, 2, 3, 4, 4, 5), rank = c(1L, 1L, 1L, 1L, 2L, 1L),
    period = c(2.018, 4.0, 1.0, 2.1, 2.0, 2.022), t0 = 0, duration = 0.1,
    snr = c(60, 55, 50, 45, 44, 30), n_events_data = 3L
  )
  stars <- data.frame(
    tic_id = 1:6, search_status = c(rep("ok", 5), "ok"),
    best_snr = c(90, 80, 70, 60, 50, 40),
    flipped_best_snr = c(60, 55, 50, 45, 30, NA)
  )
  list(signals = signals, flipped = flipped, stars = stars)
}

test_that("a star is flagged when the flipped rank-1 period is at ratio 1, 0.5 or 2", {
  f <- vf_fixture()
  fl <- variable_flag_table(f$signals, f$flipped, 0.01)
  expect_equal(fl$tic_id, 1:6)
  expect_equal(fl$match_factor, c(1, 2, 0.5, NA, NA, NA))
  expect_equal(fl$flagged, c(TRUE, TRUE, TRUE, FALSE, FALSE, FALSE))
  expect_equal(fl$flipped_period[6], NA_real_)
  # a wider tolerance reaches the 1.011 star but not the 1.05 one
  expect_equal(variable_flag_table(f$signals, f$flipped, 0.02)$flagged,
               c(TRUE, TRUE, TRUE, FALSE, TRUE, FALSE))
  expect_snapshot(print(as.data.frame(fl)))
})

test_that("the match factor tolerates missing and non-positive periods", {
  expect_equal(variable_match_factor(c(2, NA, 0, 2), c(2, 2, 2, NA), 0.01),
               c(1, NA, NA, NA))
  expect_equal(variable_match_factor(numeric(), numeric(), 0.01), numeric())
})

test_that("a bad tolerance or switch is an error, not a silent default", {
  f <- vf_fixture()
  expect_error(variable_flag_table(f$signals, f$flipped, 0), "above 0")
  expect_error(variable_flag_table(f$signals, f$flipped, NA_real_), "above 0")
  expect_error(variable_flag_table(f$signals, f$flipped, c(0.01, 0.02)), "single number")
  expect_error(variable_flag_table(f$signals, f$flipped, 0.5), "below 0.25")
  fl <- variable_flag_table(f$signals, f$flipped, 0.01)
  expect_error(variable_vetting_table(f$stars, fl, NA), "TRUE or FALSE")
  expect_error(variable_vetting_table(f$stars, fl, "yes"), "TRUE or FALSE")
})

test_that("the flag removes a star from both sides, and switched off removes nothing", {
  f <- vf_fixture()
  fl <- variable_flag_table(f$signals, f$flipped, 0.01)
  off <- variable_vetting_table(f$stars, fl, FALSE)
  expect_equal(off$best_snr_kept, f$stars$best_snr)
  expect_equal(off$flipped_best_snr_kept, f$stars$flipped_best_snr)
  expect_equal(off$flagged, fl$flagged)
  on <- variable_vetting_table(f$stars, fl, TRUE)
  expect_equal(on$best_snr_kept, c(NA, NA, NA, 60, 50, 40))
  expect_equal(on$flipped_best_snr_kept, c(NA, NA, NA, 45, 30, NA))
  # the two sides lose the same stars
  expect_equal(is.na(on$best_snr_kept), on$flagged)
  expect_equal(is.na(on$flipped_best_snr_kept) & is.finite(on$flipped_best_snr),
               on$flagged)
  # a star the flag table does not know is kept
  extra <- rbind(f$stars, data.frame(tic_id = 99, search_status = "ok",
                                     best_snr = 5, flipped_best_snr = 4))
  expect_equal(variable_vetting_table(extra, fl, TRUE)$best_snr_kept[7], 5)
})

test_that("the summary table gives the cutoff without flagged stars and a no-op when off", {
  set.seed(11)
  n <- 300
  tics <- seq_len(n)
  # every tenth star is variable: high on both sides at the same period
  variable <- tics %% 10 == 0
  best <- ifelse(variable, 80, stats::runif(n, 5, 15))
  flip <- ifelse(variable, 70, stats::runif(n, 3, 20))
  stars <- data.frame(tic_id = tics, search_status = "ok", best_snr = best,
                      flipped_best_snr = flip)
  signals <- data.frame(tic_id = tics, rank = 1L, period = 3, snr = best)
  flipped <- data.frame(tic_id = tics, rank = 1L,
                        period = ifelse(variable, 3.01, 8), snr = flip)
  thr <- data.frame(metric = "flipped_q99",
                    value = stats::quantile(flip, 0.99, names = FALSE, type = 7))
  fl <- variable_flag_table(signals, flipped, 0.01)
  expect_equal(sum(fl$flagged), 30)
  val <- function(s, m) s$value[s$metric == m]
  s_off <- variable_summary_table(variable_vetting_table(stars, fl, FALSE), thr, FALSE)
  expect_equal(val(s_off, "cutoff_flagged"), val(s_off, "cutoff_baseline"))
  expect_equal(val(s_off, "n_above_flagged"), val(s_off, "n_above_baseline"))
  expect_equal(val(s_off, "n_left_list"), 0)
  expect_equal(val(s_off, "n_entered_list"), 0)
  expect_equal(val(s_off, "n_removed_real_side"), 0)
  expect_equal(val(s_off, "n_flagged"), 30)
  s_on <- variable_summary_table(variable_vetting_table(stars, fl, TRUE), thr, TRUE)
  # the variables set the old cutoff (70) and are gone from both sides
  expect_gt(val(s_on, "cutoff_baseline"), 60)
  expect_lt(val(s_on, "cutoff_flagged"), 20)
  expect_equal(val(s_on, "n_removed_real_side"), 30)
  expect_equal(val(s_on, "n_removed_flipped_side"), 30)
  expect_equal(val(s_on, "n_flagged_top10_flipped"), 10)
  expect_equal(val(s_on, "n_above_baseline"), 30)
  expect_equal(val(s_on, "n_above_flagged"), 0)
  expect_equal(val(s_on, "n_left_list"), 30)
  expect_snapshot(print(as.data.frame(s_on), digits = 6))
})

test_that("the control is flagged only if its flipped rank-1 period matches", {
  controls <- data.frame(tic_id = c(10, 11, 12),
                         verdict = c("RECOVERED", "RECOVERED", "NOT RECOVERED"))
  sig <- data.frame(tic_id = c(10, 11, 12), rank = 1L, period = c(11, 5, 3), snr = 8)
  fp <- data.frame(tic_id = c(10, 11, 12), rank = 1L, period = c(4.2, 5.01, 3),
                   t0 = 0, duration = 0.1, snr = 5, n_events_data = 2L)
  on <- control_variable_check(controls, sig, fp, 0.01, TRUE)
  expect_equal(on$flagged, c(FALSE, TRUE, TRUE))
  expect_equal(on$verdict_with_flag,
               c("RECOVERED", "NOT RECOVERED (flagged variable)", "NOT RECOVERED"))
  off <- control_variable_check(controls, sig, fp, 0.01, FALSE)
  expect_equal(off$flagged, c(FALSE, TRUE, TRUE))
  expect_equal(off$verdict_with_flag, c("RECOVERED", "RECOVERED", "NOT RECOVERED"))
  expect_snapshot(print(as.data.frame(on)))
})

test_that("variable_flag and its tolerance are settings of the vet stage only", {
  expect_setequal(CONFIG_STAGES$vet, c("min_events", "variable_flag", "variable_flag_tol"))
  others <- unlist(CONFIG_STAGES[names(CONFIG_STAGES) != "vet"])
  expect_false(any(c("variable_flag", "variable_flag_tol") %in% others))
  expect_false(CONFIG$variable_flag %in% NA)
  expect_equal(CONFIG$variable_flag_tol, 0.01)
})
