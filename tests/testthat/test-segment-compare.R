testthat::local_edition(3)

# Two stars. Star 1: 3 segments (60, 50 and 5 cadences) with 2-day gaps.
# Star 2: one segment of 30 cadences.
toy_cadences <- function() {
  step <- 200 / 86400
  seg <- function(start, n) start + (seq_len(n) - 1) * step
  data.frame(
    tic_id = c(rep(1, 60 + 50 + 5), rep(2, 30)),
    time = c(seg(0, 60), seg(2, 50), seg(4, 5), seg(0, 30)),
    flux = 1000
  )
}

test_that("gap_class_table counts gaps per class and star", {
  gt <- gap_class_table(toy_cadences(), breaks = c(0, 0.1, 1, Inf))
  expect_equal(gt$n_gaps, c(141L, 0L, 2L))
  expect_equal(sum(gt$n_gaps), 60 + 50 + 5 - 1 + 30 - 1)
  expect_snapshot(print(as.data.frame(gt)))
})

test_that("segment_table lists segments and applies the min-points rule", {
  seg <- segment_table(toy_cadences(), gap_days = 0.5, min_points = 10L)
  expect_equal(seg$n_cadences, c(60L, 50L, 5L, 30L))
  expect_equal(seg$kept, c(TRUE, TRUE, FALSE, TRUE))
  expect_equal(seg$tic_id, c(1, 1, 1, 2))
  expect_equal(seg$t_start[2], 2)
  expect_equal(segment_count_table(seg)$n_stars, c(1L, 1L))
  expect_equal(segment_count_table(seg)$n_segments, c(1L, 3L))
  drop <- segment_drop_table(seg)
  expect_equal(drop$value[drop$quantity == "cadences dropped"], 5)
  expect_equal(drop$value[drop$quantity == "segments dropped"], 1)
  expect_equal(drop$value[drop$quantity == "shortest kept segment (cadences)"], 30)
})

test_that("threshold_compare and recovery_by_depth summarise correctly", {
  old <- data.frame(metric = c("a", "b"), value = c(10, 20))
  new <- data.frame(metric = c("b", "a"), value = c(25, 7))
  cmp <- threshold_compare(old, new)
  expect_equal(cmp$new, c(7, 25))
  expect_equal(cmp$change, c(-3, 5))
  cal <- data.frame(
    kind = c("flipped", rep("injection_recovery", 6)),
    inj_depth = c(NA, 0.001, 0.001, 0.001, 0.01, 0.01, 0.01),
    recovered = c(NA, TRUE, FALSE, FALSE, TRUE, TRUE, FALSE)
  )
  r <- recovery_by_depth(cal)
  expect_equal(r$n, c(3L, 3L))
  expect_equal(r$n_recovered, c(1L, 2L))
  expect_equal(r$rate, c(1 / 3, 2 / 3))
})

test_that("above_cutoff_table and the prediction check", {
  stars <- data.frame(tic_id = 1:4, tessmag = 10, camera = 1,
                      best_snr = c(300, 150, 50, NA))
  sig <- data.frame(tic_id = rep(1:3, each = 2), rank = rep(1:2, 3),
                    period = c(1.468, 5, 2, 3, 4, 6), duration = 0.2,
                    depth = 0.01, snr = c(300, 1, 150, 1, 50, 1))
  a <- above_cutoff_table(stars, sig, cutoff = 100)
  expect_equal(a$tic_id, c(1, 2))
  expect_equal(a$period_d, c(1.468, 2))
  expect_equal(a$depth_ppm, c(1e4, 1e4))
  new_stars <- stars
  new_stars$best_snr <- c(280, 40, 30, NA)
  new_sig <- sig
  new_sig$period[1] <- 1.4681
  cmp <- tic_compare(stars, sig, new_stars, new_sig, 100, 100, tics = 1:2)
  expect_equal(cmp$old_above, c(TRUE, TRUE))
  expect_equal(cmp$new_above, c(TRUE, FALSE))
  p <- prediction_check(cmp, keep = 1)
  expect_equal(p$held, c(TRUE, TRUE))
  p2 <- prediction_check(cmp, keep = 2)
  expect_equal(p2$held, c(FALSE, FALSE))
  # staying above with a new period counts only when the period is not required
  cmp2 <- cmp
  cmp2$new_period_d[1] <- 3
  expect_equal(prediction_check(cmp2, keep = 1)$held, c(FALSE, TRUE))
  expect_equal(prediction_check(cmp2, keep = 1, require_same_period = FALSE)$held,
               c(TRUE, TRUE))
  expect_snapshot(print(as.data.frame(p)))
})

test_that("artefact_flags separates a level step from a real dip", {
  step <- 200 / 86400
  n <- 600
  t1 <- (seq_len(n) - 1) * step
  t2 <- 3 + (seq_len(n) - 1) * step
  cad <- data.frame(time = c(t1, t2), flux = c(rep(1000, n), rep(987, n)))
  # a real 1% dip at t = 0.1 d inside segment 1
  dip <- abs(cad$time - 0.1) < 0.02
  cad$flux[dip] <- cad$flux[dip] * 0.99
  signal <- data.frame(duration = 0.04)
  ev_real <- data.frame(time = 0.1, depth = 0.01)
  real <- artefact_flags(cad, signal, ev_real, gap_days = 0.5)
  expect_equal(real$n_segments, 2L)
  expect_equal(real$local_depth_ppm, 1e4, tolerance = 1e-6)
  expect_equal(real$local_over_listed, 1, tolerance = 1e-6)
  # an "event" placed at the start of segment 2 whose listed depth is the
  # whole segment offset: local depth ~ 0 and it sits on a segment edge
  ev_step <- data.frame(time = 3.01, depth = 0.013)
  step_flags <- artefact_flags(cad, signal, ev_step, gap_days = 0.5)
  expect_equal(step_flags$local_depth_ppm, 0, tolerance = 1e-9)
  expect_equal(step_flags$n_events_near_edge, 1L)
  expect_equal(step_flags$max_segment_offset_ppm,
               max(abs(c(1000, 987) / stats::median(cad$flux) - 1)) * 1e6,
               tolerance = 1e-6)
})

test_that("settings_table and prediction_sentence are derived from the data", {
  st <- settings_table(list(seg_gap_days = 0.5, seg_min_points = 720L))
  expect_equal(st$value, c(0.5, 720))
  pred <- data.frame(tic_id = 1:3, held = c(TRUE, TRUE, FALSE),
                     observed_above = c(TRUE, FALSE, FALSE))
  head <- data.frame(
    quantity = c("old cutoff (flipped q99)", "new cutoff (flipped q99)",
                 "stars above cutoff, old", "stars above cutoff, new"),
    value = c(101.665631, 90.5, 6, 2)
  )
  expect_equal(
    prediction_sentence(pred, head),
    paste0("The prediction held for 2 of 3 stars (1 of them above the new ",
           "cutoff). Cutoff (flipped 99th percentile): 101.67 before, 90.50 ",
           "after. Stars above the cutoff: 6 before, 2 after.")
  )
})

test_that("md_table keeps whole numbers exact and rounds only fractional cells (roborev 14761)", {
  # a count above 9999 is never rounded to 4 significant digits
  expect_equal(md_table(data.frame(n = c(12345, 7)))[3:4], c("| 12345 |", "| 7 |"))
  # a mixed column: the whole number stays whole, the fraction takes `digits`
  mixed <- md_table(data.frame(value = c(6, 101.665631)), digits = 4)
  expect_equal(mixed[3:4], c("| 6 |", "| 101.7 |"))
  # an integer-valued count beside a fractional column in the same table
  expect_equal(md_table(data.frame(n = 294094253, x = 1.23456), digits = 3)[3],
               "| 294094253 | 1.23 |")
  # missing values stay empty cells
  expect_equal(md_table(data.frame(n = c(12345, NA)))[4], "|  |")
})

test_that("md_table renders a pipe table and fill_tables swaps marked blocks", {
  df <- data.frame(a = c("x", NA), b = c(1.23456, NA))
  expect_equal(md_table(df, digits = 3),
               c("| a | b |", "|---|---|", "| x | 1.23 |", "|  |  |"))
  # identifiers are never rounded to significant digits
  expect_equal(md_table(data.frame(tic_id = 436639526, x = 1.23456), digits = 3)[3],
               "| 436639526 | 1.23 |")
  dir <- withr::local_tempdir()
  utils::write.csv(df, file.path(dir, "t1.csv"), row.names = FALSE)
  lines <- c("intro", "<!-- BEGIN table:t1 -->", "old", "<!-- END table:t1 -->",
             "<!-- BEGIN table:s -->", "<!-- END table:s -->", "outro")
  out <- fill_tables(lines, dir, text = list(s = "a sentence"))
  expect_snapshot(writeLines(out))
  expect_equal(fill_tables(out, dir, text = list(s = "a sentence")), out)
  expect_error(
    fill_tables(c("<!-- BEGIN table:zz -->", "x"), dir),
    "Marker pair"
  )
})
