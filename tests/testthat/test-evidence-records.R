# The committed evidence tables rebuilt by the main pipeline (R/evidence_records.R).
testthat::local_edition(3)

# a table through a parquet file, as the pipeline stores it
as_parquet <- function(df, frame = parent.frame()) {
  p <- withr::local_tempfile(fileext = ".parquet", .local_envir = frame)
  nanoparquet::write_parquet(df, p)
  p
}

test_that("rec_claims_check_csv writes the stored table unchanged, missing values as empty cells", {
  committed <- file.path(project_root, CONFIG$plans_dir, "claims_check.csv")
  skip_if_not(file.exists(committed), "plans/claims_check.csv is not in this checkout")
  x <- utils::read.csv(committed, stringsAsFactors = FALSE, na.strings = "")
  x$reason[2] <- NA_character_ # a missing value must come out as an empty cell, not the text NA
  out_dir <- withr::local_tempdir()
  p <- rec_claims_check_csv(as_parquet(x), out_dir)
  expect_identical(p, file.path(out_dir, "claims_check.csv"))
  ref <- withr::local_tempfile(fileext = ".csv")
  utils::write.csv(x, ref, row.names = FALSE, na = "")
  expect_identical(readLines(p), readLines(ref))
  expect_match(readLines(p)[3], ",\"AGREES\",$") # the NA reason is the last, empty cell of row 2
})

test_that("rec_claims_check_csv rebuilds the committed plans/claims_check.csv byte for byte", {
  committed <- file.path(project_root, CONFIG$plans_dir, "claims_check.csv")
  skip_if_not(file.exists(committed), "plans/claims_check.csv is not in this checkout")
  x <- utils::read.csv(committed, stringsAsFactors = FALSE, na.strings = "")
  out_dir <- withr::local_tempdir()
  expect_identical(readLines(rec_claims_check_csv(as_parquet(x), out_dir)), readLines(committed))
})

test_that("claims_check_status: indeterminate outranks disagrees; dropped, not-checked and the post hoc variant do not count", {
  row <- function(check, verdict) data.frame(check = check, verdict = verdict, stringsAsFactors = FALSE)
  tbl <- function(...) do.call(rbind, list(...))
  expect_identical(claims_check_status(tbl(row("period", "AGREES"), row("radius", "AGREES"))), "AGREES")
  expect_identical(claims_check_status(tbl(row("period", "AGREES"), row("radius", "DISAGREES"))), "DISAGREES")
  expect_identical(claims_check_status(tbl(row("period", "DISAGREES"), row("radius", "INDETERMINATE"))), "INDETERMINATE")
  not_counted <- tbl(row("n tests", N_TESTS_VERDICT), row("window", "NOT CHECKED"), row(OTHER_YEARS_VARIANT_CHECK, "DISAGREES"),
                     row("period", "AGREES"))
  expect_identical(claims_check_status(not_counted), "AGREES")
  expect_identical(claims_check_status(tbl(row(OTHER_YEARS_VARIANT_CHECK, "INDETERMINATE"))), "AGREES")
})

# ---- plans/variable_flag_*.csv --------------------------------------------------------------------
# 200 noise stars (best 5-15, flipped 3-20), variables 201:208 (flipped period = real period), two clean strong
# signals (301, 302) and the hero 303; the positive control is star 4206066 of the control tables.
vf_world <- function(dir = withr::local_tempdir(.local_envir = parent.frame()), tamper = NULL) {
  withr::local_seed(5)
  tics <- c(1:200, 201:208, 301:303)
  best <- c(stats::runif(200, 5, 15), 60 + 0:7, 90, 90, 46)
  flip <- c(stats::runif(200, 3, 20), 55 + 0:7, 10, 10, 8)
  stars <- data.frame(tic_id = tics, search_status = "ok", best_snr = best, flipped_best_snr = flip,
                      tessmag = 12, camera = 1L)
  # real periods of the noise stars vary, so that shuffled flipped periods match some of them by chance
  signals <- data.frame(tic_id = tics, rank = 1L, period = c(stats::runif(200, 2, 3.5), rep(3, 11)), snr = best,
                        duration = 0.1, depth = 1e-3)
  flipped <- data.frame(tic_id = tics, rank = 1L, period = ifelse(tics %in% 201:208, 3, 8), snr = flip)
  thr <- data.frame(metric = "flipped_q99", value = stats::quantile(flip, 0.99, names = FALSE, type = 7))
  ctl <- data.frame(tic_id = 4206066, verdict = "RECOVERED")
  csig <- data.frame(tic_id = 4206066, rank = 1L, period = 11, snr = 8)
  cflip <- data.frame(tic_id = 4206066, rank = 1L, period = 4, snr = 5)
  flags <- variable_flag_table(signals, flipped, 0.01)
  cfg <- list(variable_flag = FALSE, variable_flag_tol = 0.01, followup_tic_id = 303,
              variable_flag_n_shuffles = 20L, variable_flag_shuffle_seed = 1L, variable_flag_shuffle_prob = 0.9,
              variable_flag_top_n = 5L, inspect_six_n = 3L)
  base_cut <- thr$value
  above <- tics[best > base_cut]
  cfg$variable_flag_leave <- above[above %in% 201:208]
  cfg$variable_flag_stay <- above[!above %in% 201:208]
  vv_off <- variable_vetting_table(stars, flags, FALSE)
  tabs <- list(stars = stars, signals = signals, threshold = thr, flipped_signals = flipped,
               variable_flags = as.data.frame(flags),
               variable_summary = variable_summary_table(vv_off, thr, FALSE),
               controls = ctl, control_signals = csig, control_flipped = cflip,
               control_variable = control_variable_check(ctl, csig, cflip, 0.01, FALSE))
  if (!is.null(tamper)) tabs[[tamper]] <- tabs[[tamper]][-1, ]
  paths <- lapply(names(tabs), function(n) {
    p <- file.path(dir, paste0(n, ".parquet"))
    nanoparquet::write_parquet(as.data.frame(tabs[[n]]), p)
    p
  })
  names(paths) <- names(tabs)
  six <- file.path(dir, "six.csv")
  utils::write.csv(data.frame(tic_id = c(201, 202, 303)), six, row.names = FALSE)
  list(paths = paths, six = six, cfg = cfg)
}

test_that("rec_variable_flag_tables returns the plan's seven tables, labelled from the settings", {
  w <- vf_world()
  t <- rec_variable_flag_tables(w$paths, w$six, 4206066, w$cfg)
  expect_named(t, c("baseline", "prediction", "decision", "above", "named", "sides", "headline"))
  h <- stats::setNames(t$headline$value, t$headline$quantity)
  expect_equal(unname(h["stars flagged (each side)"]), 8)
  expect_true("TIC 303 best SNR" %in% t$headline$quantity)
  expect_equal(unname(h["TIC 303 best SNR"]), 46)
  # the shuffle labels carry the settings (20 draws, the 90th percentile, the top 5), not typed numbers
  expect_true(all(c("flagged by chance, flipped periods shuffled across stars (mean of 20)",
                    "flagged by chance, 90th percentile of the 20 shuffles",
                    "flagged among the 5 highest flipped rank-1 SNRs") %in% t$sides$quantity))
  expect_setequal(t$baseline$tic_id, c(w$cfg$variable_flag_leave, w$cfg$variable_flag_stay))
  expect_true(all(t$baseline$flagged[t$baseline$tic_id %in% 201:208]))
  expect_true("positive control (rank-1 peak)" %in% t$named$what)
})

test_that("rec_variable_flag_tables: the chance shuffles are reproducible and leave the random stream alone", {
  w <- vf_world()
  set.seed(99)
  before <- .Random.seed
  a <- rec_variable_flag_tables(w$paths, w$six, 4206066, w$cfg)
  expect_identical(.Random.seed, before)
  b <- rec_variable_flag_tables(w$paths, w$six, 4206066, w$cfg)
  expect_identical(a$sides, b$sides)
  expect_gt(a$sides$value[4], 0) # the chance count is not trivially zero
  w$cfg$variable_flag_shuffle_seed <- 2L
  expect_false(identical(a$sides$value[4], rec_variable_flag_tables(w$paths, w$six, 4206066, w$cfg)$sides$value[4]))
})

test_that("rec_variable_flag_tables stops, rather than writing, when a stored table or a named star does not fit", {
  # a stored variable_flags table that lacks a row is not what the stored signals give
  w <- vf_world(tamper = "variable_flags")
  expect_error(rec_variable_flag_tables(w$paths, w$six, 4206066, w$cfg), "variable_flags")
  # a star named as leaving that is not above the baseline cutoff
  w <- vf_world()
  w$cfg$variable_flag_leave <- c(w$cfg$variable_flag_leave, 1)
  expect_error(rec_variable_flag_tables(w$paths, w$six, 4206066, w$cfg), "baseline cutoff")
  # a control that is not in the control tables
  w <- vf_world()
  expect_error(rec_variable_flag_tables(w$paths, w$six, 1234, w$cfg), "positive control")
  # a six-star list of the wrong size
  w <- vf_world()
  w$cfg$inspect_six_n <- 6L
  expect_error(rec_variable_flag_tables(w$paths, w$six, 4206066, w$cfg), "six-star list")
})

# ---- plans/eb_vetting_*.csv -----------------------------------------------------------------------
# The stage functions are tested in test-vetting.R and test-eb-vetting.R; here the wiring: which tables are written,
# which min_events the reproduction runs at, which cadences it reads, and when it stops. The stage functions are
# replaced by recorders for the call.
test_that("rec_eb_vetting_tables passes plan 0014's min_events (not the configured one) and only the six stars' cadences", {
  seen <- new.env()
  env <- environment()
  pq <- function(df) as_parquet(df, frame = env)
  paths <- list(
    eb_stars = pq(data.frame(kind = "sample", tic_id = 1, rank = 1L, period_d = 2, duration_d = 0.1, snr = 9, radius_rsun = 1,
                             n_events_data = 3L, prep_status = "ok", eb_outcome = "PASS", rule_verdict = "KEEP", extra = "dropped")),
    eb_checks = pq(data.frame(tic_id = 1, check = "S1")), eb_summary = pq(data.frame(check = "S1", n = 1L)),
    stars = pq(data.frame(tic_id = 1:3)), signals = pq(data.frame(tic_id = 1:3)), events = pq(data.frame(tic_id = 1:3)),
    vet_signals = pq(data.frame(tic_id = 1:3)), flipped_signals = pq(data.frame(tic_id = 1:3)),
    threshold = pq(data.frame(metric = "m", value = 1)),
    cadences = pq(data.frame(tic_id = c(1, 1, 2, 3), time = 1:4, flux = 1, flux_err = 0.1, other = 0))
  )
  old_file <- withr::local_tempfile(fileext = ".csv")
  utils::write.csv(data.frame(tic_id = c(1, 5), a = c(TRUE, FALSE)), old_file, row.names = FALSE)
  local_override("vetting_star_table", function(stars, vsig, flip, min_events) {
    seen$vet_min <- min_events
    data.frame(x = 1)
  })
  local_override("vetting_summary_table", function(vet, thr, min_events) {
    seen$sum_min <- min_events
    data.frame(metric = c("cutoff_baseline", "cutoff_vetted"), value = c(50, 30))
  })
  local_override("inspect_candidates", function(vsig, min_events, vetted_cutoff, base_cutoff) {
    seen$cand <- c(min_events, vetted_cutoff, base_cutoff)
    data.frame(tic_id = c(1, 2), rank = 1L)
  })
  local_override("eb_vet_list", function(vsig, vet, summ, min_events) data.frame(tic_id = c(1, 2, 3)))
  local_override("eb_vet_context", function(stars, vsig, events) list())
  local_override("eb_vet_rows", function(sel, stars, signals, events, flipped, cadences, ctx, cfg_i, cfg_s, kind) {
    seen$cad <- cadences
    seen$kind <- kind
    data.frame(tic_id = sel$tic_id)
  })
  local_override("eb_vet_compare_flags", function(new, old) data.frame(tic_id = c(1, 2), same = c(TRUE, FALSE)))
  msgs <- testthat::capture_messages(t <- rec_eb_vetting_tables(paths, old_file, list(), list(), 7L))
  expect_match(msgs, "min_events 7: vetted cutoff 30", all = FALSE)
  expect_match(msgs, "reproduction: 1 of 2 values the same", all = FALSE)
  expect_match(msgs, "in today's band but not in plan 0014's list: 2", all = FALSE)
  expect_match(msgs, "in plan 0014's list but not in today's band: 5", all = FALSE)
  expect_identical(c(seen$vet_min, seen$sum_min), c(7L, 7L)) # the argument, never a typed 2 or the configured value
  expect_identical(seen$cand, c(7, 30, 50))
  expect_identical(seen$kind, "sample")
  expect_identical(names(seen$cad), c("tic_id", "time", "flux", "flux_err")) # only the columns the checks read
  expect_identical(seen$cad$tic_id, c(1, 1, 2)) # star 3 is not one of the six
  expect_named(t, c("checks", "stars", "summary", "reproduction"))
  expect_identical(names(t$stars), c("kind", "tic_id", "rank", "period_d", "duration_d", "snr", "radius_rsun",
                                     "n_events_data", "prep_status", "eb_outcome", "rule_verdict"))
})

test_that("rec_eb_reproduction_check stops when a value differs, after reading the written table", {
  ok <- withr::local_tempfile(fileext = ".csv")
  bad <- withr::local_tempfile(fileext = ".csv")
  ev_csv(data.frame(tic_id = 1:2, column = "a", same = c(TRUE, TRUE)), ok)
  ev_csv(data.frame(tic_id = 1:2, column = "a", same = c(TRUE, FALSE)), bad)
  expect_true(rec_eb_reproduction_check(ok))
  expect_error(rec_eb_reproduction_check(bad), "does not reproduce")
})

# ---- plans/quality_flag_*.csv ---------------------------------------------------------------------
# 4 stars (camera/ccd 1/1, 1/2, 2/1, 2/1) x 40 cadences in two orbits. Bit 29 on cadences 5 to 7 of every star (a
# shared flag), bit 30 on cadences 10 to 12 of star 1 only, bit 11 on cadences 30 and 31 of stars 1 and 2, and one
# non-finite row with QUALITY 0 (star 4, cadence 20).
qf_world <- function(bits_ok = TRUE, frame = parent.frame()) {
  qc <- expand.grid(cadenceno = 1:40, tic_id = 1:4)
  qc$orbit <- ifelse(qc$cadenceno <= 20, 1L, 2L)
  qc$time <- qc$cadenceno * (20 / 1440)
  qc$quality <- 0
  qc$quality[qc$cadenceno %in% 5:7] <- 2^29
  qc$quality[qc$tic_id == 1 & qc$cadenceno %in% 10:12] <- 2^30
  qc$quality[qc$tic_id %in% 1:2 & qc$cadenceno %in% 30:31] <- 2^11
  qc$finite <- as.integer(!(qc$tic_id == 4 & qc$cadenceno == 20)) # stored as 0/1 integer
  stars <- data.frame(tic_id = 1:4, camera = c(1L, 1L, 2L, 2L), ccd = c(1L, 2L, 1L, 1L))
  bits <- data.frame(kind = c("bit", "bit", "bit", "nonfinite_dropped"), bit = c(29L, 30L, 11L, NA),
                     n_rows_with = c(12L, 3L, 4L, 1L) + if (bits_ok) 0L else 1L)
  list(paths = list(quality_cadences = as_parquet(qc, frame), stars = as_parquet(stars, frame),
                    quality_bits = as_parquet(bits, frame)))
}
qf_cfg <- function(...) {
  utils::modifyList(list(quality_flag_bits = c(29L, 30L, 11L), quality_flag_share_probs = c(0.1, 0.5, 0.9),
                         quality_flag_share_thresholds = c(0.5, 0.9, 0.99), quality_flag_group_thresholds = c(0.9, 0.99),
                         quality_flag_run_prob = 0.9, quality_flag_consensus_share = 0.5, quality_flag_star_frac = 0.5), list(...))
}
qf_value <- function(t, item, metric) t$findings$value[t$findings$item == item & t$findings$metric == metric]

test_that("rec_quality_flag_tables measures the shared and the single-star flag", {
  w <- qf_world()
  t <- rec_quality_flag_tables(w$paths, qf_cfg())
  expect_named(t, c("findings", "by_camera"))
  expect_setequal(unique(t$findings$item), c("bit29", "bit30", "bit11", "nonfinite_q0"))
  expect_identical(qf_value(t, "bit29", "rows_flagged"), 12)
  expect_identical(qf_value(t, "bit29", "stars_with_any"), 4)
  expect_identical(qf_value(t, "bit29", "cadences_flagged_any"), 3)
  expect_identical(qf_value(t, "bit29", "cadences_share_ge_0.99"), 3) # cadences 5 to 7 carry it on every star
  expect_identical(qf_value(t, "bit29", "runs_total"), 4) # one run per star
  expect_identical(qf_value(t, "bit29", "run_length_cadences_median"), 3)
  expect_identical(qf_value(t, "bit29", "consensus_run_length_cadences_max"), 3)
  expect_identical(qf_value(t, "bit30", "stars_with_any"), 1)
  expect_equal(qf_value(t, "bit30", "cadences_share_ge_0.50"), 0) # one star in four is never half
  expect_identical(qf_value(t, "nonfinite_q0", "rows_flagged"), 1)
  # the independent per-bit accounting agrees (0), and a disagreement shows as a nonzero difference
  expect_identical(qf_value(t, "bit29", "rows_flagged_minus_quality_bits"), 0)
  bad <- rec_quality_flag_tables(qf_world(bits_ok = FALSE)$paths, qf_cfg())
  expect_identical(qf_value(bad, "bit29", "rows_flagged_minus_quality_bits"), -1)
  # per item, one row per camera and ccd
  expect_identical(nrow(t$by_camera), 4L * 3L)
  expect_named(t$by_camera, c("item", "camera", "ccd", "n_stars", "mean_frac", "min_frac", "max_frac"))
})

test_that("rec_quality_flag_tables takes its bits, quantiles, thresholds and metric names from the settings", {
  w <- qf_world()
  cfg <- qf_cfg(quality_flag_bits = 29L, quality_flag_share_probs = c(0.25, 0.75), quality_flag_share_thresholds = c(0.5, 1),
                quality_flag_group_thresholds = 1, quality_flag_run_prob = 0.5, quality_flag_consensus_share = 0.75,
                quality_flag_star_frac = 0.25)
  t <- rec_quality_flag_tables(w$paths, cfg)
  expect_setequal(unique(t$findings$item), c("bit29", "nonfinite_q0"))
  m <- t$findings$metric
  expect_true(all(c("share_among_flagged_cadences_q25", "share_among_flagged_cadences_q75", "cadences_share_ge_1.00",
                    "camera_frac_flagged_rows_on_cadences_share_ge_1.00", "run_length_cadences_q50",
                    "runs_where_share_ge_0.75", "stars_with_frac_gt_0.25") %in% m))
  expect_false(any(c("share_among_flagged_cadences_q10", "cadences_share_ge_0.99", "run_length_cadences_q90",
                     "runs_where_share_ge_0.50", "stars_with_frac_gt_0.5") %in% m))
  # the single non-finite row is on one star in four: no consensus cadence, so no consensus length rows
  expect_false("consensus_run_length_cadences_max" %in% m[t$findings$item == "nonfinite_q0"])
})

# ---- plans/min_events_*.csv -----------------------------------------------------------------------
# 60 noise stars (best 5-15, flipped 3-20, three events at every rank, five at the flipped peaks), two single-event
# stars (the stars the plan predicts leave: best 60 and 55, one event at rank 1, three at rank 2) and a three-event
# star (the star predicted to stay: best 70); six noise stars have a single-event flipped peak. The positive control
# is star 4206066 (recovered at rank 2, two transits with data). The stored summary is built at `stored_n`.
me_world <- function(stored_n = 1L, dir = withr::local_tempdir(.local_envir = parent.frame()), no_control = FALSE) {
  withr::local_seed(11)
  tics <- c(1:60, CONFIG$min_events_single, CONFIG$min_events_stays)
  best <- c(stats::runif(60, 5, 15), 60, 55, 70)
  flip <- c(stats::runif(60, 3, 20), 12, 12, 12)
  stars <- data.frame(tic_id = tics, search_status = "ok", best_snr = best, flipped_best_snr = flip, tessmag = 12, camera = 1L)
  rk <- expand.grid(tic_id = tics, rank = 1:3)
  rk$snr <- ifelse(rk$rank == 1L, best[match(rk$tic_id, tics)], 5)
  rk$period <- 1 + rk$rank
  rk$duration <- 0.1
  rk$depth <- 1e-3
  rk$n_events_data <- ifelse(rk$tic_id %in% CONFIG$min_events_single & rk$rank == 1L, 1L, 3L)
  fl <- rk[rk$rank == 1L, c("tic_id", "rank", "period", "snr", "n_events_data")]
  fl$snr <- flip
  fl$n_events_data <- 5L
  fl$n_events_data[fl$tic_id %in% 1:6] <- 1L # six stars have a single-event flipped peak
  thr <- data.frame(metric = "flipped_q99", value = stats::quantile(flip, 0.99, names = FALSE, type = 7))
  summ <- vetting_summary_table(vetting_star_table(stars, rk, fl, stored_n), thr, stored_n)
  ctl <- data.frame(tic_id = if (no_control) 5 else 4206066, verdict = "RECOVERED", reported_rank = 2L)
  csig <- data.frame(tic_id = 4206066, rank = 1:2, period = c(11, 22), snr = c(9, 8))
  cev <- data.frame(tic_id = 4206066, rank = 2L, n_in = c(3L, 2L, 0L))
  tabs <- list(stars = stars, signals = rk, threshold = thr, vetting_summary = summ, vet_signals = rk,
               flipped_signals = fl, controls = ctl, control_signals = csig, control_events = cev)
  paths <- lapply(names(tabs), function(n) {
    p <- file.path(dir, paste0(n, ".parquet"))
    nanoparquet::write_parquet(as.data.frame(tabs[[n]]), p)
    p
  })
  names(paths) <- names(tabs)
  list(paths = paths,
       cfg = list(min_events = stored_n, min_events_proposed = 2L, min_events_single = CONFIG$min_events_single, min_events_stays = CONFIG$min_events_stays))
}
me_tables <- function(w, control = 4206066) rec_min_events_tables(w$paths, control, w$cfg)

test_that("rec_min_events_tables returns the plan's seven tables, judged at the proposed value", {
  t <- me_tables(me_world())
  expect_named(t, c("prediction", "decision", "baseline", "above", "named", "sides", "headline"))
  expect_identical(t$prediction$id, paste0("P", 1:10))
  # the two single-event stars leave the list, the three-event star stays
  ch <- stats::setNames(t$above$change, t$above$tic_id)
  expect_identical(unname(ch[as.character(c(CONFIG$min_events_single, CONFIG$min_events_stays))]), c("leaves", "leaves", "stays"))
  expect_true(all(t$prediction$held[2:4]))
  # the positive control stays RECOVERED at rank 2 under the rule (P9)
  expect_true(t$prediction$held[9])
  expect_true(t$named$passes_rule[t$named$what == "positive control" & t$named$rank == 2])
  expect_true(is.na(t$named$passes_rule[t$named$what == "positive control" & t$named$rank == 1])) # never measured
  h <- stats::setNames(t$headline$value, t$headline$quantity)
  expect_equal(unname(h["min_events proposed"]), 2)
  expect_equal(unname(h["min_events in config.R after the decision"]), 1)
  expect_equal(unname(h["stars that leave the list"]), 2)
  expect_equal(unname(h["searched stars"]), 63)
  # the six single-event flipped peaks fail the rule on the flipped side
  expect_equal(t$sides$value[t$sides$quantity == "flipped rank-1 peaks failing the rule"], 6)
  expect_equal(t$sides$value[t$sides$quantity == "real rank-1 signals failing the rule"], 2)
  expect_setequal(t$baseline$tic_id, c(CONFIG$min_events_single, CONFIG$min_events_stays))
})

test_that("rec_min_events_tables takes the proposed value from the settings, never a typed 2", {
  w <- me_world()
  w$cfg$min_events_proposed <- 4L # three events at every rank: the three-event star no longer passes
  t <- me_tables(w)
  expect_equal(t$headline$value[1], 4)
  expect_false(t$named$passes_rule[t$named$tic_id == CONFIG$min_events_stays][1])
  # and a stored summary built at the proposed value must equal the recomputation at that value
  w2 <- me_world(stored_n = 2L)
  w2$cfg$min_events_proposed <- 2L
  expect_equal(me_tables(w2)$headline$value[2], 2)
})

test_that("rec_min_events_tables carries the labels of the committed plans/min_events_*.csv", {
  t <- me_tables(me_world())
  for (nm in names(t)) {
    committed <- file.path(project_root, CONFIG$plans_dir, paste0("min_events_", nm, ".csv"))
    skip_if_not(file.exists(committed), paste(committed, "is not in this checkout"))
    old <- utils::read.csv(committed, stringsAsFactors = FALSE, na.strings = "")
    expect_identical(names(t[[nm]]), names(old), label = paste("columns of", nm))
  }
  committed <- function(nm) utils::read.csv(file.path(project_root, CONFIG$plans_dir, paste0("min_events_", nm, ".csv")),
                                            stringsAsFactors = FALSE)
  # the text of the predictions and the labels of the headline, sides and named tables are the committed ones
  expect_identical(t$prediction$prediction, committed("prediction")$prediction)
  expect_identical(t$headline$quantity, committed("headline")$quantity)
  expect_identical(t$sides$quantity, committed("sides")$quantity)
  expect_setequal(unique(t$named$what), unique(committed("named")$what))
})

test_that("rec_min_events_tables stops, rather than writing, when a stored table or the control does not fit", {
  # a stored summary built with another min_events than the configured one
  w <- me_world(stored_n = 2L)
  w$cfg$min_events <- 1L
  expect_error(me_tables(w), "configured min_events")
  # a stored summary that is not what the stored tables give at the proposed value
  w <- me_world(stored_n = 2L)
  w$cfg$min_events <- 2L
  s <- rec_parquet(w$paths$vetting_summary)
  s$value[s$metric == "n_above_baseline"] <- s$value[s$metric == "n_above_baseline"] + 1
  nanoparquet::write_parquet(s, w$paths$vetting_summary)
  expect_error(me_tables(w), "vetting_summary")
  # a control that is not in the control tables
  expect_error(me_tables(me_world(no_control = TRUE)), "positive control")
})
