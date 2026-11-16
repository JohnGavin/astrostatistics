testthat::local_edition(3)

# plans/0033-faq-page.md tests 1, 2, 3 and 16: the sector table of MIT, its parser, the derived length and orbit count, the
# counts as of the table's own date, and the cached fetch with its sanitised committed copy. Every check is shown to pass on good
# input and fail on a planted fault (the faults are run by the dated note of the plan).

test_that("1. the orbit table parses: header, UTC times, the comment line read for its date only", {
  p <- faq_parse_orbit_table(faq_fix_orbit_lines())
  expect_identical(p$status, "ok")
  expect_identical(nrow(p$orbits), 10L) # the comment line is not a row
  expect_identical(p$created, as.Date("2018-03-29"))
  expect_identical(p$orbits$start[1], as.POSIXct("2018-01-01 00:00:00", tz = "UTC"))
  expect_true(all(p$orbits$end >= p$orbits$start)) # no negative length
  expect_identical(faq_parse_orbit_table(faq_fix_orbit_lines())$orbits$sector[1:2], c(1L, 1L))
})

test_that("1. an empty reply is INDETERMINATE with a reason, never a zero-row table", {
  for (txt in list(character(), "", "   \n  ")) {
    p <- faq_parse_orbit_table(txt)
    expect_identical(p$status, "INDETERMINATE")
    expect_true(nzchar(p$reason))
    expect_null(p$orbits)
  }
  expect_identical(faq_parse_orbit_table("Sector,Orbit,Start of Orbit,End of Orbit\n# Created 2018-03-29")$status, "INDETERMINATE")
  expect_identical(faq_parse_orbit_table("not,a,table\n1,2,3")$status, "INDETERMINATE")
  expect_identical(faq_parse_orbit_table(sub("# Created.*", "", faq_fix_orbit_lines()))$status, "INDETERMINATE") # no date to be as of
})

test_that("1. a segment that ends before it starts aborts (the start and end columns swapped)", {
  swapped <- sub("^(\\d+,\\d+),([^,]+),([^,]+)$", "\\1,\\3,\\2", faq_fix_orbit_lines())
  expect_error(faq_parse_orbit_table(swapped), "end before they start")
})

test_that("1. the user name of the comment line is nowhere: not in the result, the committed text, or the page's values", {
  p <- faq_parse_orbit_table(faq_fix_orbit_lines())
  seen <- paste(c(utils::capture.output(utils::str(p)), utils::capture.output(print(p))), collapse = "\n")
  expect_false(grepl(FAQ_FIX_USER, seen, fixed = TRUE))
  committed <- faq_orbit_file_text(p$orbits, p$created, as.Date("2026-11-16"))
  expect_false(any(grepl(FAQ_FIX_USER, committed, fixed = TRUE)))
  expect_false(grepl("by ", paste(committed[length(committed) - 1L], committed[length(committed)])))
  json <- faq_values_json(faq_fix_values())
  expect_false(grepl(FAQ_FIX_USER, json, fixed = TRUE))
  # the check can fail: a copy that kept the raw comment line does hold the name
  expect_true(any(grepl(FAQ_FIX_USER, faq_fix_orbit_lines(), fixed = TRUE)))
})

test_that("1. the committed sanitised file round-trips: the same rows, created date and fetch date", {
  p <- faq_parse_orbit_table(faq_fix_orbit_lines())
  q <- faq_parse_orbit_table(faq_orbit_file_text(p$orbits, p$created, as.Date("2026-11-16")))
  expect_identical(q$status, "ok")
  expect_equal(as.data.frame(q$orbits), as.data.frame(p$orbits))
  expect_identical(q$created, p$created)
  expect_identical(q$fetched, as.Date("2026-11-16"))
})

test_that("2. sector length and orbits are derived: a four-orbit sector is about twice a two-orbit one, a split orbit counts once", {
  ot <- faq_fix_orbit_times()
  sx <- faq_sectors_from(ot)
  s1 <- sx[sx$sector == 1, ]
  s2 <- sx[sx$sector == 2, ]
  expect_identical(s1$n_orbits, 2L) # four rows, two orbit numbers
  expect_identical(s2$n_orbits, 4L)
  expect_equal(s1$length_d, 26)
  expect_equal(s2$length_d, 55)
  expect_gt(s2$length_d / s1$length_d, 1.9)
  expect_lt(s2$length_d / s1$length_d, 2.2)
  expect_equal(s1$orbit_len_d, 12.5) # median of the two orbits' own lengths
  expect_identical(c(s1$orbit_first, s1$orbit_last), c(9L, 10L))
})

test_that("3. the counts are as of the table's own date, the boundary included, and the clock is not asked", {
  ot <- faq_fix_orbit_times()
  sx <- faq_sectors_from(ot)
  expect_identical(sx$state, c("completed", "completed", "scheduled")) # as of 2018-03-29, long past on the clock
  at <- function(when) faq_sectors_table(ot$orbits, as.POSIXct(when, tz = "UTC"))$state
  expect_identical(at("2018-02-10 00:00:00"), c("completed", "in progress", "scheduled"))
  expect_identical(at("2018-01-27 00:00:00"), c("completed", "scheduled", "scheduled")) # a sector ending exactly now is completed
  expect_identical(at("2018-01-26 23:59:59"), c("in progress", "scheduled", "scheduled"))
  expect_identical(at("2018-02-01 00:00:00"), c("completed", "in progress", "scheduled")) # a start exactly now is in progress
  counts <- faq_sector_counts(sx)
  expect_identical(c(counts$completed, counts$in_progress, counts$scheduled, counts$listed), c(2L, 0L, 1L, 3L))
  # a later created date moves every count with the file, not with the clock
  later <- faq_sectors_from(faq_fix_orbit_times(faq_fix_orbit_lines(created = "2018-12-31")))
  expect_identical(later$state, rep("completed", 3L))
  expect_identical(faq_as_of(as.Date("2018-03-29")), as.POSIXct("2018-03-29 00:00:00", tz = "UTC"))
})

# ---- 16. the cached fetch ----------------------------------------------------------------------------------------------
fetch_fixture <- function(fetched = NA, today = as.Date("2026-11-16"), lines = faq_fix_orbit_lines(), get_status = "ok") {
  root <- withr::local_tempdir(.local_envir = parent.frame())
  cfg <- faq_fix_cfg()$faq
  if (!is.na(fetched)) {
    p <- faq_parse_orbit_table(faq_fix_orbit_lines())
    dir.create(file.path(root, dirname(cfg$faq_orbit_times_path)), recursive = TRUE)
    writeLines(faq_orbit_file_text(p$orbits, p$created, as.Date(fetched)), file.path(root, cfg$faq_orbit_times_path))
  }
  calls <- new.env()
  calls$n <- 0L
  get <- function(url, cfg) {
    calls$n <- calls$n + 1L
    if (get_status != "ok") {
      return(list(status = "request_failed", http = NA_integer_, text = NA_character_, date = NA_character_, bytes = NA_real_, message = "no route"))
    }
    list(status = "ok", http = 200L, text = paste(lines, collapse = "\n"), date = "Mon, 16 Nov 2026 13:31:38 GMT", bytes = 1000, message = NA_character_)
  }
  list(root = root, cfg = cfg, calls = calls, get = get, today = today, path = file.path(root, cfg$faq_orbit_times_path),
       run = function(today = NULL) faq_fetch_cached(cfg, today = if (is.null(today)) as.Date("2026-11-16") else today, get = get, root = root))
}

test_that("16. a file younger than the maximum age is not asked for again; an older one is", {
  max_age <- faq_fix_cfg()$faq$faq_orbit_max_age_d
  young <- fetch_fixture(fetched = as.Date("2026-11-16") - max_age + 1)
  expect_identical(young$run()$status, "cached")
  expect_identical(young$calls$n, 0L)
  old <- fetch_fixture(fetched = as.Date("2026-11-16") - max_age - 1)
  expect_identical(old$run()$status, "unchanged") # the same table came back
  expect_identical(old$calls$n, 1L)
})

test_that("16. a failed refetch keeps the file (stale_kept); no file and no reply is request_failed with the reason", {
  stale <- fetch_fixture(fetched = as.Date("2020-01-01"), get_status = "fail")
  before <- readLines(stale$path)
  r <- stale$run()
  expect_identical(r$status, "stale_kept")
  expect_identical(readLines(stale$path), before)
  none <- fetch_fixture(get_status = "fail")
  r <- none$run()
  expect_identical(r$status, "request_failed")
  expect_match(r$message, "no route")
  expect_false(file.exists(none$path))
  # a reply that is not a table is also a failure, not a file
  junk <- fetch_fixture(lines = "<html>not found</html>")
  expect_identical(junk$run()$status, "request_failed")
  expect_false(file.exists(junk$path))
  # and the path target says why when there is no file
  expect_error(faq_orbit_file_path(r, none$cfg, root = none$root), "INDETERMINATE")
})

test_that("16. an identical refetch leaves the committed file's bytes and hash unchanged; a changed table rewrites it", {
  fx <- fetch_fixture(fetched = as.Date("2020-01-01"))
  before <- file_sha256(fx$path)
  r <- fx$run()
  expect_identical(r$status, "unchanged")
  expect_identical(file_sha256(fx$path), before) # the fetch date is not rewritten on an identical reply
  expect_match(paste(readLines(fx$path), collapse = "\n"), "# Fetched 2020-01-01", fixed = TRUE)
  chg <- fetch_fixture(fetched = as.Date("2020-01-01"), lines = faq_fix_orbit_lines(created = "2018-04-01"))
  before <- file_sha256(chg$path)
  expect_identical(chg$run()$status, "fetched")
  expect_false(identical(file_sha256(chg$path), before))
  expect_match(paste(readLines(chg$path), collapse = "\n"), "# Fetched 2026-11-16", fixed = TRUE)
  expect_match(paste(readLines(chg$path), collapse = "\n"), "# Created 2018-04-01", fixed = TRUE)
})

test_that("16. the raw reply's user name never reaches the committed file", {
  fx <- fetch_fixture()
  expect_identical(fx$run()$status, "fetched")
  expect_false(any(grepl(FAQ_FIX_USER, readLines(fx$path), fixed = TRUE)))
  expect_true(file.exists(fx$path))
})

test_that("16. an unchanged table is asked for once a maximum age, not on every run (the last-checked sidecar, F21)", {
  fx <- fetch_fixture(fetched = as.Date("2020-01-01"))
  expect_identical(fx$run(as.Date("2026-11-16"))$status, "unchanged")
  expect_identical(fx$calls$n, 1L)
  expect_identical(fx$run(as.Date("2026-11-17"))$status, "cached") # the committed fetch date is old, the last check is not
  expect_identical(fx$calls$n, 1L)
  expect_true(file.exists(file.path(fx$root, fx$cfg$faq_orbit_checked_path)))
  expect_identical(fx$run(as.Date("2026-11-16") + fx$cfg$faq_orbit_max_age_d + 1)$status, "unchanged") # and again after the age
  expect_identical(fx$calls$n, 2L)
})

test_that("16. from a tar_make run: an identical table leaves faq_orbit_times skipped, a changed one rebuilds it (F20)", {
  skip_if_not_installed("targets")
  skip_if_not_installed("callr")
  proj <- withr::local_tempdir()
  file.copy(file.path(project_root, "config.R"), proj)
  file.copy(file.path(project_root, "R"), proj, recursive = TRUE)
  writeLines(c(
    "library(targets)", 'source("config.R")', 'tar_source("R")',
    "list2env(stage_cfg_globals(CONFIG, CONFIG_STAGES), envir = globalenv())",
    "list(",
    "  tar_target(cfg_faq, CFG_FAQ), tar_target(cfg_forecast, CFG_FORECAST),",
    '  tar_target(faq_orbit_attempt, faq_fetch_cached(cfg_faq), cue = tar_cue(mode = "always"), deployment = "main"),',
    '  tar_target(faq_orbit_file, faq_orbit_file_path(faq_orbit_attempt, cfg_faq), format = "file", deployment = "main"),',
    "  tar_target(faq_orbit_times, faq_read_orbit_times(faq_orbit_file, cfg_forecast))",
    ")"), file.path(proj, "_targets.R"))
  cfg <- faq_fix_cfg()$faq
  write_committed <- function(lines) {
    p <- faq_parse_orbit_table(lines)
    dir.create(file.path(proj, "faq"), showWarnings = FALSE)
    writeLines(faq_orbit_file_text(p$orbits, p$created, Sys.Date()), file.path(proj, cfg$faq_orbit_times_path))
  }
  make <- function() {
    withr::with_dir(proj, {
      targets::tar_make(callr_function = callr::r, reporter = "silent")
      stats::setNames(targets::tar_progress()$progress, targets::tar_progress()$name)
    })
  }
  write_committed(faq_fix_orbit_lines())
  first <- make()
  expect_identical(first[["faq_orbit_times"]], "completed")
  second <- make() # the attempt ran again (always cue) and found the file young; nothing below it changed
  expect_identical(second[["faq_orbit_attempt"]], "completed")
  expect_identical(second[["faq_orbit_times"]], "skipped")
  write_committed(faq_fix_orbit_lines(created = "2018-04-01"))
  third <- make()
  expect_identical(third[["faq_orbit_times"]], "completed")
})
