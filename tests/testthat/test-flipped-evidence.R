# Unit tests of the helpers that turn the cached answers into the #24 evidence tables (R/flipped_evidence.R).
root <- normalizePath(file.path(testthat::test_path(), "..", ".."))

test_that("ev_record returns the value, or the default when the row is absent", {
  rec <- data.frame(scope = c("s", "s"), key = c("a", "b"), field = c("f", "f"), value = c("1", "2"), stringsAsFactors = FALSE)
  expect_identical(ev_record(rec, "s", "a", "f"), "1")
  expect_true(is.na(ev_record(rec, "s", "zz", "f")))
  expect_identical(ev_record(rec, "s", "zz", "f", default = "none"), "none")
})

test_that("ev_log_count is the number of data rows and 0 for a missing file", {
  p <- withr::local_tempfile(fileext = ".csv")
  expect_identical(ev_log_count(p), 0L)
  writeLines(c("h", "r1", "r2"), p)
  expect_identical(ev_log_count(p), 2L)
})

test_that("ev_window_path names the file by condition, star and time", {
  p <- ev_window_path("d", "TOP", 123, 2460000.5)
  expect_match(basename(p), "^top_123_2460000[.]50000[.]json$")
})

test_that("ev_fill_block replaces only the lines between the markers and refuses a malformed document", {
  doc <- c("a", "<!-- BEGIN x -->", "old", "<!-- END x -->", "z")
  expect_identical(ev_fill_block(doc, "x", c("n1", "n2")), c("a", "<!-- BEGIN x -->", "n1", "n2", "<!-- END x -->", "z"))
  expect_error(ev_fill_block(doc, "missing", "t"), "marker")
  expect_error(ev_fill_block(c(doc, doc), "x", "t"), "marker")
})

test_that("ev_make_fetch_record keeps the notes, attempts and run counters, one value per row", {
  a2 <- data.frame(condition = c("TOP", "CTRL"), tic_id = c(1, 2), usable = TRUE, query_ok = c(FALSE, TRUE),
                   note = c("timeout", ""), stringsAsFactors = FALSE)
  a2b <- data.frame(used_at_start_of_this_run = c(3, 4))
  a4 <- data.frame(set = "U_T", tic_id = 7, attempts = 2L, note = "refused", stringsAsFactors = FALSE)
  a4b <- list(used_at_start_of_this_run = 1, requests_this_run = 2, passes = 3, probe_failed = FALSE, dry_run = FALSE)
  r <- ev_make_fetch_record(a2, a2b, a4, a4b)
  expect_named(r, c("scope", "key", "field", "value"))
  expect_identical(ev_record(r, "a2_window_note", "TOP:1", "note"), "timeout")
  expect_identical(ev_record(r, "a4_window", "U_T:7", "attempts"), "2")
  expect_identical(ev_record(r, "a4_window", "U_T:7", "note"), "refused")
  expect_identical(ev_record(r, "a4_run", "run", "passes"), "3")
  expect_identical(ev_record(r, "a2_budget", "jpl", "used_at_start"), "4")
  expect_identical(ev_record(r, "a4_run", "run", "probe_failed"), "FALSE")
})

test_that("the run flags survive the fetch record as TRUE, and an older 0/1 record reads the same (roborev 15343)", {
  a2 <- data.frame(condition = "TOP", tic_id = 1, usable = TRUE, query_ok = TRUE, note = "", stringsAsFactors = FALSE)
  a2b <- data.frame(used_at_start_of_this_run = c(3, 4))
  a4 <- data.frame(set = "U_T", tic_id = 7, attempts = 2L, note = "", stringsAsFactors = FALSE)
  a4b <- list(used_at_start_of_this_run = 1, requests_this_run = 2, passes = 3, probe_failed = TRUE, dry_run = TRUE)
  r <- ev_make_fetch_record(a2, a2b, a4, a4b)
  # red if c() were used again: the flags would be "1" and the passes "3" still, but "TRUE" would be lost
  expect_identical(ev_record(r, "a4_run", "run", "probe_failed"), "TRUE")
  expect_identical(ev_record(r, "a4_run", "run", "dry_run"), "TRUE")
  expect_true(ev_flag(r, "probe_failed"))
  expect_true(ev_flag(r, "dry_run"))
  old <- r
  old$value[old$field %in% c("probe_failed", "dry_run")] <- "1"
  expect_true(ev_flag(old, "probe_failed"))
  old$value[old$field == "probe_failed"] <- "0"
  expect_false(ev_flag(old, "probe_failed"))
  expect_false(ev_flag(r[r$field != "dry_run", ], "dry_run")) # absent row: FALSE
})

test_that("ev_conclusion_text states the share against the bar and carries every fact in the table", {
  tbl <- tibble::tibble(
    item = c("noise cutoff (flipped search SNR, detector-wide 99th percentile)", "top windows answered",
             "top windows explained by an asteroid at or brighter than the limit", "share of the answered top windows explained",
             "bar of the share the statement tests", "top windows left unexplained", "Amendment 3 H8a verdict", "Amendment 4 verdict",
             "Amendment 4 reason", "probe outcome", "probe requests made", "probe request cap",
             "Amendment 3 combined share (hits plus newly explained, over answered)", "Amendment 3 mask bar", "Amendment 3 cadence mask justified"),
    value = c("c", "10", "6", "0.6", "0.5", "4", "REFUTED", "INDETERMINATE (service)", "why", "OUT", "2", "3", "0.7", "0.8", "FALSE"),
    source = "src")
  txt <- ev_conclusion_text(tbl, list())
  expect_true(any(grepl("is at least the bar", txt, fixed = TRUE)))
  tbl$value[tbl$item == "share of the answered top windows explained"] <- "0.4"
  expect_true(any(grepl("is less than the bar", ev_conclusion_text(tbl, list()), fixed = TRUE)))
  expect_true(any(grepl("H8a REFUTED", txt, fixed = TRUE)))
  expect_identical(sum(grepl("^\\| .* \\| src \\|$", txt)), nrow(tbl))
})

test_that("a missing metric row is an error, not an NA", {
  thr <- data.frame(metric = c("a", "a"), value = c(1, 2))
  expect_error(ev_metric(thr, "a"), "not one")
  expect_error(ev_metric(thr, "b"), "not one")
})

test_that("ev_a4 reports INDETERMINATE (input) when the window table is not the one the plan states", {
  skip_if_not(file.exists(file.path(root, FT$ft_files$thr_main)))
  skip_if_not(file.exists(file.path(root, FT$ft_files$plans_dir, "flipped_tail_a2_windows.csv")))
  a4 <- FT$ft_a4
  a4$expect_u <- a4$expect_u + 1L
  r <- ev_a4(file.path(root, FT$ft_files$plans_dir, "flipped_tail_a2_windows.csv"), file.path(root, FT$ft_files$thr_main),
             file.path(root, FT$ft_files$cache_a2), file.path(root, FT$ft_files$cache_a4),
             data.frame(scope = character(), key = character(), field = character(), value = character()),
             FT_SVC, FT$ft_bars, a4, FT$bin_minutes)
  expect_identical(r$decision$verdict, "INDETERMINATE (input)")
  expect_null(r$windows)
})

test_that("ev_posthoc_tracks rebuilds the committed post hoc track table from the committed stars table, to 1e-10 in the doubles", {
  stars <- file.path(root, FT$ft_files$stars_first)
  committed <- file.path(root, FT$ft_files$posthoc_tracks)
  skip_if_not(file.exists(stars) && file.exists(committed), "the committed plans/ tables are not in this checkout")
  out <- withr::local_tempfile(fileext = ".csv")
  ev_csv(ev_posthoc_tracks(stars, FT$ft_core), out)
  # The header and every non-numeric or whole-number column must match exactly; doubles to 1e-10
  # relative (the committed file was written on macOS, and BLAS/libm differ in the last digits on Linux).
  expect_identical(readLines(out, n = 1L), readLines(committed, n = 1L))
  got <- utils::read.csv(out, stringsAsFactors = FALSE)
  want <- utils::read.csv(committed, stringsAsFactors = FALSE)
  expect_equal(got, want, tolerance = 1e-10)
})

test_that("ev_posthoc_tracks takes TOP and CTRL rows from the reproduced stars only, and labels the cohorts", {
  n <- FT$ft_core$track_min_n
  mk <- function(cohort, dec0, reproduced = TRUE) {
    data.frame(cohort = cohort, reproduced = reproduced, ra = seq_len(n) * 1.0, dec = dec0 + seq_len(n) * 1e-3,
               dom_time = seq_len(n) * 2.0, stringsAsFactors = FALSE)
  }
  x <- rbind(mk("TOP", 10), mk("TOP", 50, reproduced = FALSE), mk("CTRL", 20))
  p <- withr::local_tempfile(fileext = ".csv")
  utils::write.csv(x, p, row.names = FALSE)
  core <- utils::modifyList(FT$ft_core, list(track_n_perm = 50L))
  r <- ev_posthoc_tracks(p, core)
  expect_identical(r$cohort, c("TOP", "CTRL"))
  expect_true(all(r$dec_max[r$cohort == "TOP"] < 11)) # the non-reproduced TOP group at dec 50 is dropped
  expect_equal(r$r_squared, c(1, 1)) # times that are exactly linear in right ascension
  expect_identical(r$n, c(n, n))
})
