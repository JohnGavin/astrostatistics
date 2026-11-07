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
