testthat::local_edition(3)

# A small world of 213 stars (hero = 303):
#   1:200    noise: best SNR 5-15, flipped 3-20, flipped period unrelated
#   201:208  variables: best 60+, flipped 55+, flipped period = real period
#   301,302  clean strong signals: best 90, flipped 10
#   303      the hero: best 46, flipped 8, below the old cutoff (about 55)
# so the old cutoff is set by the variables and the hero rises above the new one.
report_world <- function() {
  set.seed(5)
  tics <- c(1:200, 201:208, 301:303)
  n <- length(tics)
  best <- c(stats::runif(200, 5, 15), 60 + 0:7, 90, 90, 46)
  flip <- c(stats::runif(200, 3, 20), 55 + 0:7, 10, 10, 8)
  vtx <- tics %in% 201:208
  stars <- data.frame(tic_id = tics, search_status = "ok", best_snr = best,
                      flipped_best_snr = flip)
  signals <- data.frame(tic_id = tics, rank = 1L, period = 3, snr = best)
  flipped <- data.frame(tic_id = tics, rank = 1L, period = ifelse(vtx, 3, 8),
                        snr = flip)
  thr <- data.frame(metric = "flipped_q99",
                    value = stats::quantile(flip, 0.99, names = FALSE, type = 7))
  flags <- variable_flag_table(signals, flipped, 0.01)
  ctl <- tibble::tibble(tic_id = 4206066, verdict = "RECOVERED", period = 11,
                        snr = 8, flipped_period = 4, flipped_snr = 5,
                        match_factor = NA_real_, flagged = FALSE,
                        verdict_with_flag = "RECOVERED")
  vv_on <- variable_vetting_table(stars, flags, TRUE)
  list(
    flags = flags, vv_on = vv_on, control = ctl,
    s_on = variable_summary_table(vv_on, thr, TRUE),
    s_off = variable_summary_table(variable_vetting_table(stars, flags, FALSE), thr, FALSE)
  )
}

pred_of <- function(w, ...) {
  args <- modifyList(
    list(s_on = w$s_on, s_off = w$s_off, vv_on = w$vv_on, flags = w$flags,
         control = w$control, five = 201:205, leave = 201:204, stay = 301:302,
         hero = 303),
    list(...)
  )
  do.call(variable_prediction_table, args)
}

test_that("the prediction table reads each prediction off the tables", {
  w <- report_world()
  p <- pred_of(w)
  expect_equal(p$id, paste0("V", 1:10))
  # 8 flagged (V2 wants 25 to 80), cutoff about 20 (V4 wants 33 to 48), 3 stars
  # above the new cutoff (V8 wants 6 to 12); the rest hold
  expect_equal(p$held, c(TRUE, FALSE, TRUE, FALSE, TRUE, TRUE, TRUE, FALSE, TRUE, TRUE))
  expect_snapshot(print(as.data.frame(p[, c("id", "observed", "held")])))
})

test_that("V3, V6 and V7 fail when the named stars behave otherwise", {
  w <- report_world()
  # V3: star 1 is noise (not flagged), so a "five variables" list with it fails
  expect_false(pred_of(w, five = c(201:204, 1))$held[3])
  # V6: a flagged star cannot be the hero, even though its SNR is high
  expect_false(pred_of(w, hero = 201)$held[6])
  # V7: a star predicted to leave that is not flagged, or one predicted to stay
  # that is not above the new cutoff (star 1 is noise), fails
  expect_false(pred_of(w, leave = c(201, 301))$held[7])
  expect_false(pred_of(w, stay = c(301, 1))$held[7])
  expect_true(pred_of(w, leave = 201:208, stay = 301:303)$held[7])
})

test_that("each decision line can be reached and the lines do not overlap", {
  w <- report_world()
  dec <- function(p = pred_of(w), s_on = w$s_on, hero_flagged = FALSE) {
    variable_flag_decision(p, s_on, hero_flagged)
  }
  d <- dec()
  expect_equal(d$decision, "adopt")
  expect_true(d$variable_flag)
  # V2, V4, V8 fail in this world and do not change the decision
  expect_false(all(pred_of(w)$held))
  # line 1: the switched-off check disagrees (V1)
  s_off <- w$s_off
  s_off$value[s_off$metric == "cutoff_flagged"] <- 49
  d1 <- dec(pred_of(w, s_off = s_off))
  expect_equal(d1$decision, "do not adopt")
  expect_false(d1$variable_flag)
  expect_match(d1$failed, "V1")
  # line 1: the control is flagged (V9)
  ctl <- w$control
  ctl$flagged <- TRUE
  ctl$verdict_with_flag <- "NOT RECOVERED (flagged variable)"
  expect_equal(dec(pred_of(w, control = ctl))$decision, "do not adopt")
  # line 1: the hero is flagged
  expect_equal(dec(hero_flagged = TRUE)$decision, "do not adopt")
  expect_match(dec(hero_flagged = TRUE)$failed, "hero_flagged")
  # line 1: a tenth of the sample or more is flagged (V10), checked on the table
  s_big <- w$s_on
  s_big$value[s_big$metric == "n_flagged"] <- 22
  d10 <- dec(pred_of(w, s_on = s_big), s_on = s_big)
  expect_equal(d10$decision, "do not adopt")
  expect_match(d10$failed, "V10")
  # line 1 wins over line 3 when both could apply: V1 fails AND V5 fails
  s_top <- w$s_on
  s_top$value[s_top$metric == "n_flagged_top10_flipped"] <- 1
  d_both <- dec(pred_of(w, s_off = s_off, s_on = s_top), s_on = s_top)
  expect_equal(d_both$decision, "do not adopt")
  # line 3: V5 fails only (the mechanism is not shown)
  d5 <- dec(pred_of(w, s_on = s_top), s_on = s_top)
  expect_equal(d5$decision, "ambiguous")
  expect_false(d5$variable_flag)
  expect_match(d5$failed, "V5")
  # line 3: the hero stays below the new cutoff (V6)
  vv <- w$vv_on
  vv$best_snr[vv$tic_id == 303] <- 10
  vv$best_snr_kept[vv$tic_id == 303] <- 10
  d6 <- dec(pred_of(w, vv_on = vv))
  expect_equal(d6$decision, "ambiguous")
  expect_match(d6$failed, "V6")
  # line 3: the cutoff does not fall
  s_flat <- w$s_on
  # (the hero, 46, is still above the "new" cutoff 45; only the fall is missing)
  s_flat$value[s_flat$metric == "cutoff_flagged"] <- 45
  s_flat$value[s_flat$metric == "cutoff_baseline"] <- 40
  expect_equal(dec(pred_of(w, s_on = s_flat), s_on = s_flat)$decision, "ambiguous")
  expect_snapshot(print(as.data.frame(d)))
})
