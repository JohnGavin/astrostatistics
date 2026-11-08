# The plan renderers (R/plan_render.R) rewrite plans/*.md in place. A plan holds pre-registered text and dated notes
# that must never change, so the one thing these tests insist on is: only the lines between a BEGIN/END marker pair
# change, and every other byte of the plan is written back as it was.
testthat::local_edition(3)

# The plan with the interior of every marker pair removed (the BEGIN/END lines stay), as bytes, and whether it ends in a
# newline. Handles `<!-- BEGIN table:NAME -->` and `<!-- BEGIN NAME -->`.
outside_markers <- function(path) {
  txt <- readChar(path, file.size(path), useBytes = TRUE)
  lines <- strsplit(txt, "\n", fixed = TRUE, useBytes = TRUE)[[1]]
  keep <- rep(TRUE, length(lines))
  open <- NA_integer_
  for (i in seq_along(lines)) {
    if (is.na(open) && grepl("^<!-- BEGIN (table:)?[^ ]+ -->$", lines[i], useBytes = TRUE)) {
      open <- i
    } else if (!is.na(open) && grepl("^<!-- END (table:)?[^ ]+ -->$", lines[i], useBytes = TRUE)) {
      if (i > open + 1L) keep[(open + 1L):(i - 1L)] <- FALSE
      open <- NA_integer_
    }
  }
  list(text = paste(lines[keep], collapse = "\n"), final_newline = endsWith(txt, "\n"), crlf = grepl("\r", txt, fixed = TRUE),
       n_markers = sum(grepl("^<!-- BEGIN ", lines, useBytes = TRUE)))
}

# every plan a renderer rewrites: the paths of CONFIG$plan_files and the plan of the flipped tail
all_plans <- function() {
  p <- c(unname(CONFIG$plan_files), CONFIG_FLIPPED_TAIL$ft_files$plan)
  p <- file.path(project_root, p)
  skip_if_not(all(file.exists(p)), "a plan is not in this checkout")
  p
}

# a copy of a plan in a temporary directory (the committed plan is never written)
copy_plan <- function(path, frame = parent.frame()) {
  d <- withr::local_tempdir(.local_envir = frame)
  to <- file.path(d, basename(path))
  file.copy(path, to)
  to
}

test_that("every renderer leaves every byte outside the markers of the real plans as it was", {
  for (plan in all_plans()) {
    before <- outside_markers(plan)
    expect_gt(before$n_markers, 0)
    x <- copy_plan(plan)
    if (grepl("0022-flipped-tail", plan, fixed = TRUE)) {
      src <- withr::local_tempfile(fileext = ".md")
      writeLines(c("a new conclusion", "", "| x |"), src)
      render_plan_block(x, "conclusion", src)
    } else {
      render_plan_tables(x) # every table "Not yet run.": the regions change, nothing else may
    }
    after <- outside_markers(x)
    expect_identical(after$text, before$text, label = basename(plan))
    expect_identical(after$final_newline, before$final_newline, label = basename(plan))
    expect_false(after$crlf, label = basename(plan))
    expect_identical(after$n_markers, before$n_markers, label = basename(plan))
    expect_false(identical(readBin(x, "raw", file.size(x)), readBin(plan, "raw", file.size(plan))), label = basename(plan)) # something did change inside
  }
})

test_that("the outside-the-markers check can fail: a changed line outside a region is caught", {
  plan <- all_plans()[1]
  x <- copy_plan(plan)
  render_plan_tables(x)
  lines <- readLines(x)
  lines[1] <- paste(lines[1], "(edited)")
  writeLines(lines, x)
  expect_false(identical(outside_markers(x)$text, outside_markers(plan)$text))
})

test_that("a renderer fills the region between a marker pair and nothing else", {
  d <- withr::local_tempdir()
  plan <- file.path(d, "plan.md")
  writeLines(c("# Plan", "pre-registered text", "<!-- BEGIN table:a -->", "old a", "<!-- END table:a -->", "between",
               "<!-- BEGIN table:b -->", "<!-- END table:b -->", "<!-- BEGIN table:c -->", "old c", "<!-- END table:c -->",
               "## Note (2026-11-08): a dated note"), plan)
  a <- file.path(d, "a.csv")
  utils::write.csv(data.frame(x = c(1, 2.5), y = c("p", NA)), a, row.names = FALSE)
  expect_identical(render_plan_tables(plan, list(a = a, b = file.path(d, "missing.csv")), list(c = "a sentence")), plan)
  expect_identical(readLines(plan), c(
    "# Plan", "pre-registered text", "<!-- BEGIN table:a -->", "", "| x | y |", "|---|---|", "| 1 | p |", "| 2.5 |  |", "",
    "<!-- END table:a -->", "between", "<!-- BEGIN table:b -->", "", "Not yet run.", "", "<!-- END table:b -->",
    "<!-- BEGIN table:c -->", "", "a sentence", "", "<!-- END table:c -->", "## Note (2026-11-08): a dated note"))
  # idempotent: a second run gives the same bytes
  once <- readBin(plan, "raw", file.size(plan))
  render_plan_tables(plan, list(a = a, b = file.path(d, "missing.csv")), list(c = "a sentence"))
  expect_identical(readBin(plan, "raw", file.size(plan)), once)
  # a marker pair that is missing its end stops the render and leaves the plan alone
  writeLines(c("<!-- BEGIN table:a -->", "old a"), plan)
  expect_error(render_plan_tables(plan, list(a = a)), "Marker pair")
  expect_identical(readLines(plan), c("<!-- BEGIN table:a -->", "old a"))
})

test_that("plan_table_paths names each table by its file, minus the prefix, and refuses a file of another set", {
  p <- plan_table_paths(c("plans/min_events_above.csv", "plans/min_events_sides.csv"), "min_events_")
  expect_identical(names(p), c("above", "sides"))
  expect_identical(p$sides, "plans/min_events_sides.csv")
  expect_error(plan_table_paths(c("plans/min_events_above.csv", "plans/other.csv"), "min_events_"), "Not every table file")
})

test_that("render_plan_block replaces the block and stops when the marker is missing", {
  d <- withr::local_tempdir()
  plan <- file.path(d, "plan.md")
  txt <- file.path(d, "conclusion.md")
  writeLines(c("keep", "<!-- BEGIN conclusion -->", "old", "<!-- END conclusion -->", "keep too"), plan)
  writeLines(c("new 1", "new 2"), txt)
  render_plan_block(plan, "conclusion", txt)
  expect_identical(readLines(plan), c("keep", "<!-- BEGIN conclusion -->", "new 1", "new 2", "<!-- END conclusion -->", "keep too"))
  expect_error(render_plan_block(plan, "other", txt), "BEGIN and one END")
})

# ---- the committed plans of the follow-up and the flipped tail are what the renderer writes -----------------------
test_that("rendering the committed CSVs gives the committed plan 0016 (follow-up) byte for byte", {
  plan <- file.path(project_root, CONFIG$plan_files[["followup"]])
  stem <- sprintf("tic_%.0f_", CONFIG$followup_tic_id)
  csvs <- file.path(project_root, CONFIG$plans_dir, paste0(stem, c("result", "verdict", "queries"), ".csv"))
  skip_if_not(all(file.exists(c(plan, csvs))), "the plan or its CSVs are not in this checkout")
  x <- copy_plan(plan)
  render_plan_tables(x, plan_table_paths(csvs, stem))
  expect_identical(readBin(x, "raw", file.size(x)), readBin(plan, "raw", file.size(plan)))
})

test_that("rendering the committed conclusion gives the committed plan 0022 byte for byte", {
  plan <- file.path(project_root, CONFIG_FLIPPED_TAIL$ft_files$plan)
  src <- file.path(project_root, CONFIG_FLIPPED_TAIL$ft_files$plans_dir, "flipped_tail_conclusion.md")
  skip_if_not(all(file.exists(c(plan, src))), "the plan or its conclusion is not in this checkout")
  x <- copy_plan(plan)
  render_plan_block(x, "conclusion", src)
  expect_identical(readBin(x, "raw", file.size(x)), readBin(plan, "raw", file.size(plan)))
})

test_that("rendering twice gives the same bytes for every plan with its committed CSVs", {
  pd <- file.path(project_root, CONFIG$plans_dir)
  sets <- list(
    min_events = plan_table_paths(file.path(pd, paste0("min_events_", c("prediction", "decision", "baseline", "above", "named",
                                                                        "sides", "headline"), ".csv")), "min_events_"),
    variable_flag = plan_table_paths(file.path(pd, paste0("variable_flag_", c("baseline", "prediction", "decision", "above", "named",
                                                                              "sides", "headline"), ".csv")), "variable_flag_")
  )
  for (nm in names(sets)) {
    plan <- file.path(project_root, CONFIG$plan_files[[nm]])
    skip_if_not(all(file.exists(c(plan, unlist(sets[[nm]])))), "a plan or CSV is not in this checkout")
    x <- copy_plan(plan)
    render_plan_tables(x, sets[[nm]])
    once <- readBin(x, "raw", file.size(x))
    render_plan_tables(x, sets[[nm]])
    expect_identical(readBin(x, "raw", file.size(x)), once, label = nm)
  }
})

# ---- plan 0011: the claims, the rule, the sentences and the run log -------------------------------------------------
test_that("plan_0011_text takes the rule from the settings, the cutoff from the threshold table and the run log of one stage", {
  d <- withr::local_tempdir()
  cfg <- list(inj_tolerance = 0.02, control_alias_factors = c(0.5, 1, 2), control_cutoff_metric = "flipped_q99",
              control_radius_nsigma = 3)
  thr <- file.path(d, "threshold.parquet")
  nanoparquet::write_parquet(data.frame(metric = c("flipped_q99", "flipped_q95"), value = c(52.0381, 40)), thr)
  log <- file.path(d, "run_log.csv")
  utils::write.csv(data.frame(stage = c("s1", "s2", "s1"), run = c("r1", "r2", "r3"), step = "download", n_stars = 3L,
                              n_workers = 2L, seconds_sum = 1.5, seconds_per_star = 0.5, bytes_in = 10, bytes_out = NA,
                              timestamp_utc = "t", git_sha = "g"), log, row.names = FALSE)
  claims <- tibble::tibble(tic_id = 7, period_days = 1.5, window = as.Date("2020-01-02"))
  t <- plan_0011_text(claims, cfg, 4L, thr, file.path(d, "no_result.csv"), log, "s1")
  expect_true(any(grepl("| 2020-01-02 |", t$claims, fixed = TRUE))) # a date as text
  expect_true(any(grepl("| bls_top_n | 4 |", t$rule, fixed = TRUE)))
  expect_true(any(grepl("| control_alias_factors | 0.5, 1.0, 2.0 |", t$rule, fixed = TRUE)))
  expect_true(any(grepl("| cutoff value (sample threshold table) | 52.04 |", t$rule, fixed = TRUE)))
  expect_true(any(grepl("| inj_tolerance | 0.02 |", t$rule, fixed = TRUE)))
  expect_null(t$verdict) # no result CSV: the markers read "Not yet run."
  expect_null(t$prediction)
  expect_identical(sum(grepl("^\\| r[0-9] ", t$runlog)), 2L) # stage s1 only
  expect_false(any(grepl("r2", t$runlog)))
  # a missing threshold file, and a stage with no rows
  t2 <- plan_0011_text(claims, cfg, 4L, file.path(d, "no_threshold.parquet"), file.path(d, "no_result.csv"), log, "none")
  expect_true(any(grepl("threshold table not found", t2$rule, fixed = TRUE)))
  expect_null(t2$runlog)
})

test_that("plan 0011's run-log table shows only the control run's stage, not the main pipeline's", {
  d <- withr::local_tempdir()
  cfg <- list(inj_tolerance = 0.02, control_alias_factors = c(0.5, 1, 2), control_cutoff_metric = "flipped_q99",
              control_radius_nsigma = 3)
  thr <- file.path(d, "threshold.parquet")
  nanoparquet::write_parquet(data.frame(metric = "flipped_q99", value = 52.0381), thr)
  log <- file.path(d, "run_log.csv")
  utils::write.csv(data.frame(stage = c(CONFIG$control_log_stage, CONFIG$control_log_stage, CONFIG$stage, CONFIG$stage),
                              run = c("rc", "rc", "rm", "rm"),
                              step = c("control:download", "control:bls_real", "download", "pm:search"),
                              n_stars = 1L, n_workers = 2L, seconds_sum = 1.5, seconds_per_star = 0.5,
                              bytes_in = 10, bytes_out = NA, timestamp_utc = "t", git_sha = "g"), log, row.names = FALSE)
  claims <- tibble::tibble(tic_id = 7, period_days = 1.5, window = as.Date("2020-01-02"))
  # the stage the target passes is the one named by the plan_run_log settings
  t <- plan_0011_text(claims, cfg, 4L, thr, file.path(d, "no_result.csv"), log, stage_cfg(CONFIG, CONFIG_STAGES$plan_run_log)$control_log_stage)
  expect_identical(sum(grepl("^\\| rc", t$runlog)), 2L)
  expect_true(any(grepl("control:download", t$runlog, fixed = TRUE)))
  expect_false(any(grepl("pm:search|\\| rm ", t$runlog)))
  expect_false(identical(CONFIG$control_log_stage, CONFIG$stage))
})

# ---- plan 0023: tables and sentences from the stage CSVs ------------------------------------------------------------
test_that("render_plan_eb_vetting writes the tables and the three sentences from the stage CSVs", {
  d <- withr::local_tempdir()
  stars <- data.frame(kind = c("sample", "sample", "sample", "control"), tic_id = c(1, 2, 3, 9), rank = 1L,
                      period_d = c(1.23456, 2, 3, 4), duration_d = 0.123456, snr = 12.34567, radius_rsun = 1.5,
                      prep_status = c("ok", "ok", "no_data", "ok"), eb_outcome = c("FLAG", "PASS", "INDETERMINATE", "PASS"))
  checks <- data.frame(kind = c("sample", "control", "control"), tic_id = c(1, 9, 9), check = c("E1", "E1", "E2"),
                       outcome = c("FLAG", "PASS", "INDETERMINATE"), value = c(1, 0.123456, NA), threshold = c(1, 0.5, NA),
                       reason = c("r", "", "no data"))
  summ <- data.frame(kind = c("sample", "control"), check = "E1", group = "g", n_stars = 3L, n_pass = 1L, n_flag = 1L,
                     n_indeterminate = 1L)
  repro <- data.frame(tic_id = c(1, 1, 2), column = c("a", "b", "a"), same = c(TRUE, TRUE, FALSE))
  csv <- function(df, name) {
    p <- file.path(d, paste0(name, ".csv"))
    utils::write.csv(df, p, row.names = FALSE, na = "")
    p
  }
  plan <- file.path(d, "plan.md")
  mk <- function(nm) c(paste0("<!-- BEGIN table:", nm, " -->"), "old", paste0("<!-- END table:", nm, " -->"))
  writeLines(c("pre-registered", unlist(lapply(c("coverage_sentence", "stars", "outcome_sentence", "summary_sample",
                                                 "indeterminate", "control", "reproduction_sentence", "reproduction"), mk)),
               "## Note (2026-11-08): kept"), plan)
  render_plan_eb_vetting(plan, csv(stars, "s"), csv(checks, "c"), csv(summ, "m"), csv(repro, "r"))
  x <- readLines(plan)
  expect_identical(x[c(1, length(x))], c("pre-registered", "## Note (2026-11-08): kept"))
  expect_false(any(x == "old"))
  expect_true("The stage ran on 3 stars above the vetted cutoff and 1 positive control; 3 of the 4 have prep_status ok." %in% x)
  expect_true("Stage outcome of E1 to E4 over the 3 sample stars: 1 FLAG, 1 INDETERMINATE, 1 PASS." %in% x)
  expect_true("2 of 3 values (14 columns for each of 2 stars) are the same as in plans/inspect_six_flags.csv." %in% x)
  expect_true("| sample | 1 | 1 | 1.235 | 0.1235 | 12.35 | 1.5 | ok | FLAG |" %in% x) # rounded to 4 significant digits
  expect_true(any(grepl("| 9 | E1 | PASS | 0.1235 | 0.5 |  |", x, fixed = TRUE))) # the control rounded to 4 significant digits
  expect_true(any(grepl("| 9 | E2 | no data |", x, fixed = TRUE)))
  expect_true(any(grepl("| 1 | 2 | 2 |", x, fixed = TRUE))) # reproduction: star 1, two values, both the same
})

# ---- plan 0024: the transit-timing tables, and the thresholds of its predictions -----------------------------------
timing_plan_csvs <- function() {
  f <- file.path(project_root, CONFIG$plans_dir, paste0("transit_", c("times", "ephemeris", "holdout"), ".csv"))
  skip_if_not(all(file.exists(f)), "the transit CSVs are not in this checkout")
  f
}

test_that("rendering the committed CSVs gives the committed plan 0024 byte for byte", {
  plan <- file.path(project_root, CONFIG$plan_files[["transit_timing"]])
  csvs <- timing_plan_csvs()
  skip_if_not(file.exists(plan), "the plan is not in this checkout")
  x <- copy_plan(plan)
  claim <- read_control_claims(file.path(project_root, CONFIG$control_claims_file))$claimed_period_days[1]
  render_plan_tables(x, text = plan_0024_text(csvs[1], csvs[2], csvs[3], claim,
                                              stage_cfg(CONFIG, CONFIG_STAGES$timing),
                                              stage_cfg(CONFIG, CONFIG_STAGES$timing_prediction)))
  expect_identical(readBin(x, "raw", file.size(x)), readBin(plan, "raw", file.size(plan)))
})

# The section "Predictions" of plan 0024, with white space collapsed (the plan wraps its lines).
plan_0024_predictions <- function() {
  plan <- file.path(project_root, CONFIG$plan_files[["transit_timing"]])
  skip_if_not(file.exists(plan), "the plan is not in this checkout")
  lines <- readLines(plan)
  b <- grep("^## Predictions", lines)
  e <- grep("^## ", lines)
  e <- e[e > b][1]
  gsub("[[:space:]]+", " ", paste(lines[(b + 1L):(e - 1L)], collapse = " "))
}

# Each timing_pred_* setting with the words the plan's Predictions use for it.
timing_pred_phrases <- function(p) {
  word <- function(v) if (v == 0) "none" else as.character(v)
  c(sprintf("Sector 98 at least %d of its predicted transits are timed", p$timing_pred_min_timed_s98),
    sprintf("Sector 32 at least %d; Sector 6 at least %d", p$timing_pred_min_timed_s32, p$timing_pred_min_timed_s6),
    sprintf("at least %d of the 3 hold-outs PASS", p$timing_pred_min_holdout_pass),
    sprintf("and %s FAILs", word(p$timing_pred_max_holdout_fail)),
    if (p$timing_pred_max_negative_pass == 0) "no hold-out of `flipped` or `shifted` PASSes" else
      sprintf("at most %d hold-outs of `flipped` or `shifted` PASS", p$timing_pred_max_negative_pass),
    sprintf("(`n_alias` = %d)", p$timing_pred_n_alias))
}

test_that("the prediction thresholds in config.R are the ones the plan's section Predictions pre-registered", {
  txt <- plan_0024_predictions()
  p <- stage_cfg(CONFIG, CONFIG_STAGES$timing_prediction)
  expect_setequal(names(p), grep("^timing_pred_", names(CONFIG), value = TRUE)) # every such setting is in the stage
  phrases <- timing_pred_phrases(p)
  expect_length(phrases, 6L)
  for (ph in phrases) expect_true(grepl(ph, txt, fixed = TRUE), label = ph)
})

test_that("the threshold check can fail: a changed config value is not in the plan's Predictions", {
  txt <- plan_0024_predictions()
  p <- stage_cfg(CONFIG, CONFIG_STAGES$timing_prediction)
  for (k in names(p)) {
    q <- p
    q[[k]] <- q[[k]] + 1L
    expect_false(all(vapply(timing_pred_phrases(q), grepl, logical(1), x = txt, fixed = TRUE)), label = k)
  }
})

# ---- plan 0025: the sector-epoch tables, and the thresholds of its predictions -------------------------------------
epoch_plan_csvs <- function() {
  f <- file.path(project_root, CONFIG$plans_dir, paste0("transit_epoch_", c("stacks", "ephemeris", "holdout", "negative"), ".csv"))
  skip_if_not(all(file.exists(f)), "the transit_epoch CSVs are not in this checkout")
  f
}

test_that("rendering the committed CSVs gives the committed plan 0025 byte for byte", {
  plan <- file.path(project_root, CONFIG$plan_files[["transit_epoch"]])
  csvs <- epoch_plan_csvs()
  skip_if_not(file.exists(plan), "the plan is not in this checkout")
  x <- copy_plan(plan)
  claim <- read_control_claims(file.path(project_root, CONFIG$control_claims_file))$claimed_period_days[1]
  neg <- utils::read.csv(csvs[4])
  status <- timing_epoch_negative_check(neg)$status
  render_plan_tables(x, text = plan_0025_text(csvs[1], csvs[2], csvs[3], csvs[4], status, claim,
                                              c(stage_cfg(CONFIG, CONFIG_STAGES$timing),
                                                stage_cfg(CONFIG, CONFIG_STAGES$timing_epoch)),
                                              stage_cfg(CONFIG, CONFIG_STAGES$timing_epoch_prediction)))
  expect_identical(readBin(x, "raw", file.size(x)), readBin(plan, "raw", file.size(plan)))
})

plan_0025_predictions <- function() {
  plan <- file.path(project_root, CONFIG$plan_files[["transit_epoch"]])
  skip_if_not(file.exists(plan), "the plan is not in this checkout")
  lines <- readLines(plan)
  b <- grep("^## Predictions", lines)
  e <- grep("^## ", lines)
  e <- e[e > b][1]
  gsub("[[:space:]]+", " ", paste(lines[(b + 1L):(e - 1L)], collapse = " "))
}

# Each epoch_pred_* setting with the words the plan's Predictions use for it.
epoch_pred_phrases <- function(p) {
  c(sprintf("at most %d of the 2 (`epoch_pred_max_negative_stack`)", p$epoch_pred_max_negative_stack),
    sprintf("(at most %d, `epoch_pred_max_negative_pass`)", p$epoch_pred_max_negative_pass),
    sprintf("at most %d (`epoch_pred_max_holdout_fail`)", p$epoch_pred_max_holdout_fail),
    sprintf("At least %d of the 3 real hold-outs PASSes (`epoch_pred_min_holdout_pass`)", p$epoch_pred_min_holdout_pass))
}

test_that("the epoch prediction thresholds in config.R are the ones the plan's section Predictions pre-registered", {
  txt <- plan_0025_predictions()
  p <- stage_cfg(CONFIG, CONFIG_STAGES$timing_epoch_prediction)
  expect_setequal(names(p), grep("^epoch_pred_", names(CONFIG), value = TRUE))
  for (ph in epoch_pred_phrases(p)) expect_true(grepl(ph, txt, fixed = TRUE), label = ph)
  # the check can fail: a changed value is not in the plan's Predictions
  for (k in names(p)) {
    q <- p
    q[[k]] <- q[[k]] + 1L
    expect_false(all(vapply(epoch_pred_phrases(q), grepl, logical(1), x = txt, fixed = TRUE)), label = k)
  }
})

test_that("every epoch setting in the plan's table of config keys is the value in config.R", {
  plan <- file.path(project_root, CONFIG$plan_files[["transit_epoch"]])
  skip_if_not(file.exists(plan), "the plan is not in this checkout")
  lines <- readLines(plan)
  for (k in CONFIG_STAGES$timing_epoch) {
    row <- grep(sprintf("^\\| `%s` \\|", k), lines, value = TRUE)
    expect_length(row, 1L)
    val <- trimws(strsplit(row, "|", fixed = TRUE)[[1]][3])
    expect_equal(as.numeric(val), as.numeric(CONFIG[[k]]), info = k)
  }
})
