testthat::local_edition(3)

# A small world: cutoff 50 before the rule, 40 after. Stars:
# 1 repeating (12 events), SNR 100: stays
# 2 single-event (1 event), SNR 55 (above 50, vetted best 20): leaves
# 3 single-event (1 event), SNR 45 (below 50): vetted best 20 stays below
# 4 three events, SNR 70: stays
# 5 two events, SNR 42: below the baseline 50, above the vetted 40: enters
report_fixture <- function() {
  vet <- tibble::tibble(
    tic_id = 1:5, search_status = "ok",
    best_snr = c(100, 55, 45, 70, 42),
    best_snr_vetted = c(100, 20, 20, 70, 42),
    flipped_best_snr = c(10, 10, 10, 10, 10),
    flipped_best_snr_vetted = c(10, 10, 10, 10, 10), min_events = 2L
  )
  s2 <- tibble::tibble(
    metric = c("min_events", "cutoff_baseline", "cutoff_vetted", "n_searched",
               "n_flipped_with_passing", "n_flipped_no_passing"),
    value = c(2, 50, 40, 100, 98, 2)
  )
  s1 <- tibble::tibble(
    metric = c("cutoff_baseline", "cutoff_vetted", "n_above_baseline",
               "n_above_vetted", "n_left_list", "n_entered_list"),
    value = c(50, 50, 3, 3, 0, 0)
  )
  rank1_n <- data.frame(tic_id = 1:5, n_events_data = c(12, 1, 1, 3, 2))
  control <- tibble::tibble(verdict_with_rule = "RECOVERED", reported_rank = 2L,
                            n_events_data_matched = 10L)
  list(vet = vet, s2 = s2, s1 = s1, rank1_n = rank1_n, control = control)
}

test_that("the prediction table reads each prediction off the tables", {
  f <- report_fixture()
  p <- vetting_prediction_table(f$s2, f$s1, f$vet, f$rank1_n, f$control,
                                single = c(2, 3), stays = 4)
  expect_equal(p$id, paste0("P", 1:10))
  # P3 names star 3, which was never above the baseline cutoff and is not above
  # the vetted one either, so it "leaves" trivially; P7 sees stars 1, 4, 5
  expect_equal(p$held, c(TRUE, TRUE, TRUE, TRUE, TRUE, TRUE, FALSE, TRUE, TRUE, FALSE))
  expect_snapshot(print(as.data.frame(p[, c("id", "observed", "held")])))
})

test_that("each harm prediction can fail and flips the decision", {
  f <- report_fixture()
  run <- function(vet = f$vet, s1 = f$s1, s2 = f$s2, control = f$control,
                  rank1_n = f$rank1_n) {
    min_events_decision(vetting_prediction_table(s2, s1, vet, rank1_n, control,
                                                 single = c(2, 3), stays = 4,
                                                 repeating_n = 12))
  }
  # the fixture fails P7 and P10 (a lowered cutoff admits star 5): ambiguous
  expect_equal(run()$decision, "ambiguous")
  expect_equal(run()$min_events, 1L)
  expect_match(run()$failed, "P7")
  # a world where every prediction holds is the only one that adds the rule
  all_held <- tibble::tibble(id = paste0("P", 1:10), held = TRUE)
  expect_equal(min_events_decision(all_held)$decision, "add")
  expect_equal(min_events_decision(all_held)$min_events, 2L)
  # P4: the star meant to stay is lost
  v <- f$vet
  v$best_snr_vetted[4] <- 10
  expect_equal(run(vet = v)$decision, "not add")
  expect_match(run(vet = v)$failed, "P4")
  # P1: the switched-off check disagrees
  s1 <- f$s1
  s1$value[s1$metric == "cutoff_vetted"] <- 49
  d <- run(s1 = s1)
  expect_equal(d$decision, "not add")
  expect_equal(d$min_events, 1L)
  # P9: the control loses its verdict
  ctl <- f$control
  ctl$verdict_with_rule <- "NOT RECOVERED (fails the rule)"
  expect_equal(run(control = ctl)$decision, "not add")
  # P8: a thin null sample
  s2 <- f$s2
  s2$value[s2$metric == "n_flipped_no_passing"] <- 20
  expect_equal(run(s2 = s2)$decision, "not add")
  # P5: the repeating star 1 is lost
  v5 <- f$vet
  v5$best_snr_vetted[1] <- 10
  d5 <- run(vet = v5)
  expect_equal(d5$decision, "not add")
  expect_match(d5$failed, "P5")
  # P2 alone failing is ambiguous, not harmful
  v2 <- f$vet
  v2$best_snr_vetted[2] <- 90
  d2 <- run(vet = v2)
  expect_equal(d2$decision, "ambiguous")
  expect_equal(d2$min_events, 1L)
})

test_that("the before/after table takes its cutoffs from the rule-on summary", {
  f <- report_fixture()
  ab <- vetting_above_table(f$vet, f$rank1_n, f$s2)
  expect_equal(ab$tic_id, c(1, 2, 4, 5)[order(-f$vet$best_snr[c(1, 2, 4, 5)])])
  expect_equal(ab$change[ab$tic_id == 5], "enters")
  expect_equal(ab$change[ab$tic_id == 2], "leaves")
  expect_equal(sort(ab$change), c("enters", "leaves", "stays", "stays"))
  expect_equal(ab$n_events_data_rank1[ab$tic_id == 5], 2)
  # the configured summary switched off has vetted cutoff = baseline cutoff;
  # handing that one in is the roborev 14850 defect: no star enters
  off <- f$s2
  off$value[off$metric == "cutoff_vetted"] <- 50
  expect_false("enters" %in% vetting_above_table(f$vet, f$rank1_n, off)$change)
  # the rule-on summary is the one that finds the entering star
  expect_true("enters" %in% vetting_above_table(f$vet, f$rank1_n, f$s2)$change)
})

test_that("control ranks with no measured events are NA, not 0 and FALSE", {
  sig <- data.frame(tic_id = 9, rank = 1:3, period = c(11, 5, 10), snr = c(9, 20, 8))
  ev <- data.frame(tic_id = 9, rank = 2L, n_in = c(5, 3, 0))
  cs <- control_named_signals(sig, ev, tic = 9, n_rule = 2L)
  expect_equal(cs$n_events_data, c(NA, 2L, NA))
  expect_equal(cs$passes_rule, c(NA, TRUE, NA))
  # a measured rank with zero events with data is a real 0 and a real FALSE
  ev0 <- data.frame(tic_id = 9, rank = 2L, n_in = 0)
  cs0 <- control_named_signals(sig, ev0, tic = 9, n_rule = 2L)
  expect_equal(cs0$n_events_data[2], 0L)
  expect_false(cs0$passes_rule[2])
})
