testthat::local_edition(3)

# plans/0033-faq-page.md tests 8, 9, 10, 13, 14 and 15: glossary links, no typed numbers, placeholders and values, staleness and
# the check's three outcomes, no sector facts typed in R, and nothing else outdated.

faq_path <- file.path(project_root, FAQ_YML_PATH)
values_path <- file.path(project_root, FAQ_VALUES_PATH)

# A page that uses every value of the fixture's values: one paragraph for each scalar, then each table and list.
fixture_faq <- function(v, drop = character(), rename = character()) {
  keys <- setdiff(names(v$scalars), drop)
  body <- c(paste0("{{", keys, "}}"), paste0("{{table:", names(v$tables), "}}"), paste0("{{list:", names(v$lists), "}}"))
  body <- ifelse(body %in% names(rename), rename[body], body)
  list(title = "A title", subtitle = "A question", freshness = "Stamps.", scope = "Scope.",
       questions = list(list(id = "everything", question = "What is there", answer = paste(body, collapse = "\n\n"))))
}

test_that("8. the glossary-link scan: the first use of a technical term in an answer must be a link, and every id must exist", {
  g <- list(terms = list(list(id = "light-curve", term = "Light curve", match = "light curve"),
                         list(id = "sector", term = "Sector", match = "sector", aka = "pointing"),
                         list(id = "plain", term = "Plain")))
  ok <- list(a = "A [light curve](#term-light-curve) of a [sector](#term-sector). A light curve and a sector again, unlinked.")
  r <- faq_term_problems(ok, g)
  expect_identical(r$problems, character(0))
  expect_identical(r$scanned, c("light-curve", "sector")) # a term with neither match nor aka is not scanned
  expect_match(faq_term_problems(list(a = "A light curve of a [sector](#term-sector)."), g)$problems, "light curve.*not a glossary link")
  expect_match(faq_term_problems(list(a = "A [light curve](#term-nope) of a [sector](#term-sector)."), g)$problems, "unknown term 'nope'")
  expect_match(faq_term_problems(list(a = "[A light curve](#term-light-curve) of a pointing."), g)$problems, "pointing.*not a glossary link") # aka
  expect_identical(faq_term_problems(list(a = "[light curves](#term-light-curve) and [sectors](#term-sector)"), g)$problems, character(0)) # plurals
  # the first use per answer, not per page: a second answer that does not link it fails on its own
  two <- list(a = "[light curve](#term-light-curve) [sector](#term-sector)", b = "A light curve and a [sector](#term-sector).")
  expect_match(faq_term_problems(two, g)$problems, "^b: ")
  expect_match(faq_term_problems(ok, g, skip = list(list(id = "sector", reason = "")))$problems, "needs an id and a reason")
  expect_match(faq_term_problems(ok, g, skip = list(list(id = "nope", reason = "r")))$problems, "not a glossary term")
  expect_identical(faq_term_problems(list(a = "A light curve."), g, skip = list(list(id = "light-curve", reason = "named, not used")))$problems, character(0))
})

test_that("8. the real page: every glossary term it uses is linked on its first use in each answer", {
  g <- read_glossary(file.path(project_root, GLOSSARY_TERMS_PATH))
  faq <- faq_read_yml(faq_path)
  v <- faq_read_values(values_path)
  blocks <- stats::setNames(lapply(faq$questions, function(q) faq_blocks_text(faq_answer_blocks(q$answer, v))), vapply(faq$questions, function(q) q$id, character(1)))
  r <- faq_term_problems(blocks, g, faq$term_scan_skip)
  expect_identical(r$problems, character(0), info = paste(r$problems, collapse = "\n"))
  expect_gte(length(r$scanned), 10L) # an empty term list cannot pass
  # the scan can fail: the same page with its first glossary link of each answer taken out
  unlinked <- lapply(blocks, function(b) sub("\\[([^]]*)\\]\\(#term-[a-z0-9-]+\\)", "\\1", b))
  expect_gt(length(faq_term_problems(unlinked, g, faq$term_scan_skip)$problems), 0L)
})

test_that("9. no hand-typed numbers: digits and spelled-out quantities in the words are found; placeholders and addresses are not", {
  mk <- function(answer, question = "Why") list(title = "T", questions = list(list(id = "a", question = question, answer = answer)))
  expect_identical(nrow(faq_typed_numbers(mk("Seen in {{sectors_listed}} sectors, see https://example.org/a2 and [x](#term-b2)."))), 0L)
  for (bad in c("Seen in 7 sectors.", "Seen in seven sectors.", "A two-second exposure.", "twenty-four hours", "Half of them.", "A hundred stars.")) {
    expect_gt(nrow(faq_typed_numbers(mk(bad))), 0L)
  }
  expect_identical(nrow(faq_typed_numbers(mk("One star at a time."))), 0L) # the word "one" is idiomatic and not scanned
  t <- faq_typed_numbers(mk("Fine.", question = "What happened in Sector 98"))
  expect_identical(t$where, "a: question") # a sector number in a question title fails too
  expect_error(faq_typed_numbers(list(title = "T", questions = mk("x")$questions, number_allow = list(list(pattern = "^7$", reason = "")))), "pattern and a reason")
  allowed <- faq_typed_numbers(list(title = "T", questions = mk("Seen in 7 sectors.")$questions, number_allow = list(list(pattern = "^7$", reason = "a label, not a value"))))
  expect_identical(nrow(allowed), 0L)
})

test_that("9. the real words and the page file hold no typed number", {
  faq <- faq_read_yml(faq_path)
  t <- faq_typed_numbers(faq)
  expect_identical(nrow(t), 0L, info = paste(t$where, t$text, collapse = "; "))
  qmd <- readLines(file.path(project_root, "dashboard", "faq.qmd"), warn = FALSE)
  expect_identical(nrow(find_typed_numbers_qmd(qmd)), 0L)
  expect_false(any(grepl("[0-9]", qmd[!startsWith(qmd, "title") & !qmd %in% c("---")]))) # nothing typed in the page file at all
})

test_that("10. every placeholder has a value and every value is used; a fixture sector adds a row and an item with no edit to the words", {
  v <- faq_fix_roundtrip(faq_fix_values())
  faq <- fixture_faq(v)
  expect_identical(faq_problems(faq, v), character(0))
  # a key renamed in the words: no value for the new name, and the old value is now unused
  p <- faq_problems(fixture_faq(v, rename = c("{{sector_first}}" = "{{sector_firsts}}")), v)
  expect_true(any(grepl("sector_firsts has no value", p)))
  expect_true(any(grepl("'sector_first' is used by no answer", p)))
  # an extra key in the values
  v2 <- v
  v2$scalars$extra <- faq_scalar(1, "1", "", "x")
  expect_true(any(grepl("'extra' is used by no answer", faq_problems(faq, v2))))
  # a value with no recorded source
  v3 <- v
  v3$scalars$sector_first$source <- NULL
  expect_true(any(grepl("'sector_first' has no recorded source", faq_problems(faq, v3))))
  v4 <- v
  v4$tables$gaps$columns[[1]]$source <- ""
  expect_true(any(grepl("'gaps' has a column with no recorded source", faq_problems(faq, v4))))
  # an unknown table or list aborts
  expect_error(faq_answer_blocks("{{table:nope}}", v), "no table")
  expect_error(faq_answer_blocks("{{list:nope}}", v), "no list")
  expect_error(faq_answer_blocks("{{nope}}", v), "no value")
  # a question title with a number: the scan of test 9 finds it
  titled <- fixture_faq(v)
  titled$questions[[1]]$question <- "What happened in Sector 98"
  expect_gt(nrow(faq_typed_numbers(titled)), 0L)
  # one more sector in the orbit table: one more table row, no edit of the words
  more <- faq_fix_roundtrip(faq_fix_values(extra_sector = TRUE))
  expect_identical(faq_problems(faq, more), character(0))
  rows <- function(vv) lengths(regmatches(faq_fragment(faq, vv), gregexpr("<tr><td>", faq_fragment(faq, vv))))
  expect_gt(rows(more), rows(v))
})

test_that("10. the real words and the real values file agree: every placeholder has a value, every value is used", {
  expect_identical(faq_problems(faq_read_yml(faq_path), faq_read_values(values_path)), character(0))
})

test_that("10. one more sector gives exactly one more row of the sector table and one more item of a list", {
  v <- faq_fix_roundtrip(faq_fix_values())
  more <- faq_fix_roundtrip(faq_fix_values(extra_sector = TRUE))
  expect_identical(length(more$tables$sectors$rows), length(v$tables$sectors$rows) + 1L)
  star <- faq_fix_roundtrip(faq_fix_values(extra_star_sector = TRUE))
  expect_identical(length(star$lists$star_sectors$items), length(v$lists$star_sectors$items) + 1L)
  expect_identical(length(star$tables$sectors$rows), length(v$tables$sectors$rows))
})

test_that("10. an empty cell prints 'not available' and an INDETERMINATE one 'not determined', never blank or NA", {
  expect_identical(faq_cell_text(NULL, 2L), "not available")
  expect_identical(faq_cell_text(NA_real_, 2L), "not available")
  expect_identical(faq_cell_text("INDETERMINATE", NA), "not determined")
  expect_identical(faq_cell_text(1234.5, 1L), "1,234.5")
  expect_identical(faq_cell_text(TRUE, NA), "yes")
  v <- faq_fix_roundtrip(faq_fix_values())
  html <- faq_table_html(v$tables$sectors)
  expect_match(html, "not available", fixed = TRUE) # a sector with no held light curve
  expect_false(grepl("<td></td>|<td>NA</td>", html))
  expect_match(html, "<th>Length (days)</th>", fixed = TRUE) # header and unit have one home: the values file
})

test_that("10. the words and the values are checked together by the build, which stops on a problem", {
  root <- withr::local_tempdir()
  dir.create(file.path(root, "faq"))
  dir.create(file.path(root, "dashboard"))
  v <- faq_fix_values()
  faq_write_values(v, file.path(root, FAQ_VALUES_PATH), commit = "abc123def456")
  yaml::write_yaml(fixture_faq(faq_read_values(file.path(root, FAQ_VALUES_PATH))), file.path(root, FAQ_YML_PATH))
  expect_identical(build_faq_files(root), FAQ_PAGE_PATH)
  y <- readLines(file.path(root, FAQ_YML_PATH))
  writeLines(sub("{{sector_first}}", "{{sector_firsts}}", y, fixed = TRUE), file.path(root, FAQ_YML_PATH))
  expect_error(build_faq_files(root), "problem")
})

test_that("13. the page is a function of the two files: the stamps are in it, no clock value is, and two builds give identical bytes", {
  a <- faq_fix_values()
  json_a <- faq_values_json(a, "abc123def456")
  Sys.sleep(1.1) # a clock value would differ between two builds a second apart
  b <- faq_fix_values()
  expect_identical(json_a, faq_values_json(b, "abc123def456"))
  expect_false(any(c("orbit_age", "orbit_status", "now", "age", "status") %in% names(a$scalars)))
  v <- faq_fix_roundtrip(a)
  faq <- list(title = "T", subtitle = "S", scope = "Scope.",
              freshness = "Made on {{orbit_created}}, hash {{orbit_sha256}}, fetched {{orbit_fetched}}, sectors held {{list:sectors_held}}, commit {{commit_at_rebuild}}.",
              questions = list(list(id = "q", question = "Q", answer = "{{sectors_listed}}\n\n{{table:sectors}}\n\n{{table:held_points}}\n\n{{table:held_spans}}\n\n{{table:held_brightness}}\n\n{{table:gaps}}\n\n{{table:quality}}\n\n{{table:accounting}}\n\n{{table:cadence}}\n\n{{table:checks}}\n\n{{table:columns}}\n\n{{list:star_sectors}}")))
  page <- faq_page_text(faq, v)
  expect_identical(page, faq_page_text(faq, v))
  for (s in c("2018-03-29", v$scalars$orbit_sha256$value, v$scalars$orbit_fetched$value, "abc123def456")) expect_match(page, s, fixed = TRUE)
  expect_match(page, "sectors held 1", fixed = TRUE)
  expect_match(page, "Do not edit", fixed = TRUE)
})

test_that("13. --check has three outcomes: 0 up to date, 1 stale (naming the newer file), 3 INDETERMINATE (never 0)", {
  root <- withr::local_tempdir()
  dir.create(file.path(root, "faq"))
  dir.create(file.path(root, "dashboard"))
  expect_identical(faq_check_files(root)$code, 3L) # nothing there
  v <- faq_fix_values()
  faq_write_values(v, file.path(root, FAQ_VALUES_PATH), commit = "abc123def456")
  yaml::write_yaml(fixture_faq(faq_read_values(file.path(root, FAQ_VALUES_PATH))), file.path(root, FAQ_YML_PATH))
  expect_identical(faq_check_files(root)$code, 1L) # the page was never built
  build_faq_files(root)
  expect_identical(faq_check_files(root)$code, 0L)
  y <- readLines(file.path(root, FAQ_YML_PATH))
  writeLines(sub("A title", "Another title", y, fixed = TRUE), file.path(root, FAQ_YML_PATH))
  Sys.setFileTime(file.path(root, FAQ_YML_PATH), Sys.time() + 60)
  r <- faq_check_files(root)
  expect_identical(r$code, 1L)
  expect_match(r$message, "faq/faq.yml is newer", fixed = TRUE)
  build_faq_files(root)
  expect_identical(faq_check_files(root)$code, 0L)
  writeLines("{not json", file.path(root, FAQ_VALUES_PATH))
  expect_identical(faq_check_files(root)$code, 3L)
  unlink(file.path(root, FAQ_VALUES_PATH))
  expect_identical(faq_check_files(root)$code, 3L)
})

test_that("13. the script's --check --store with no store is INDETERMINATE (3), never PASS", {
  skip_if(!nzchar(Sys.which("Rscript")), "no Rscript")
  out <- suppressWarnings(system2("Rscript", c("--vanilla", shQuote(file.path(project_root, "scripts", "build_faq.R")), "--check", "--store", shQuote(file.path(tempdir(), "no_such_store"))),
                                  stdout = TRUE, stderr = TRUE))
  expect_identical(attr(out, "status"), 3L, info = paste(out, collapse = "\n"))
  expect_match(paste(out, collapse = "\n"), "INDETERMINATE")
})

test_that("14. no sector number, date, cadence or offset is typed in R/faq.R, and its only URLs come from cfg_faq", {
  f <- file.path(project_root, "R", "faq.R")
  pd <- utils::getParseData(parse(f, keep.source = TRUE))
  nums <- pd$text[pd$token == "NUM_CONST"]
  nums <- sub("L$", "", nums[grepl("^[0-9]", nums)])
  # indices and places of decimals only (each is 0 to 5); a setting, a Julian date, a sector or a cadence would be a larger number
  # Allowed beyond 0 to 5, each with its reason: the HTTP success status is a protocol constant, not a pipeline value.
  allowed_numbers <- c("200" = "the HTTP status code of a successful reply")
  expect_identical(setdiff(unique(nums), c(as.character(0:5), names(allowed_numbers))), character(0))
  strs <- pd$text[pd$token == "STR_CONST"]
  # a git option, not a value: the length of an abbreviated commit hash, which only identifies a commit
  allowed_strings <- c('"--short=12"' = "the git option that abbreviates a commit hash (identification, not a pipeline value)")
  expect_identical(setdiff(grep("[0-9]{2,}", strs, value = TRUE), names(allowed_strings)), character(0))
  src <- paste(readLines(f, warn = FALSE), collapse = "\n")
  code <- paste(pd$text[pd$token != "COMMENT"], collapse = " ")
  for (lit in c("2457000", "2400000", "40587", "69.184", "2440587")) {
    expect_false(grepl(lit, code, fixed = TRUE), info = lit)
  }
  expect_false(grepl("https?://[A-Za-z0-9]", code)) # a protocol check is not an address
  expect_true(nzchar(src))
})

test_that("15. the outdated gate keeps only faq_*, cfg_faq and cheap cfg_* targets out of the difference against the baseline", {
  baseline <- readLines(file.path(project_root, "faq", "outdated_baseline.txt"))
  expect_gte(length(baseline), 100L)
  always <- c("forecast_history_code", "forecast_db")
  expect_identical(faq_gate_problems(c(baseline, "faq_values", "faq_orbit_attempt", "cfg_faq", "cfg_search"), baseline, always), character(0))
  # the check can see an edit to a function the download calls: `fetched` outdated is a problem
  expect_identical(faq_gate_problems(c(baseline, "faq_values", "fetched"), baseline, always), "fetched")
  # an always-cue target not on the named list shows (the list is named, not a pattern), and a glossary target other than by a term does
  expect_identical(faq_gate_problems(c(baseline, "mystery_clock"), baseline, always), "mystery_clock")
  expect_identical(faq_gate_problems(c(baseline, "glossary_examples"), baseline, always), "glossary_examples")
  # what is downstream of an always-cue target is named too
  expect_identical(faq_gate_problems(c(baseline, "downstream"), baseline, always, after_always = "downstream"), character(0))
})

test_that("15. against the real store: nothing but faq_* and cheap cfg_* targets is outdated beyond the baseline", {
  skip_if_not_installed("targets")
  skip_if(!file.exists(file.path(project_root, "_targets", "meta", "meta")),
          "no _targets store in this checkout: the gate cannot be read, so it is reported as skipped, never as a pass")
  baseline <- readLines(file.path(project_root, "faq", "outdated_baseline.txt"))
  now <- withr::with_dir(project_root, targets::tar_outdated(callr_function = callr::r, reporter = "silent"))
  now <- now[!startsWith(now, "quiz_")] # the quiz targets are downstream of faq_values_file and have their own gate (test-quiz-pages.R, test 18)
  expect_identical(faq_gate_problems(now, baseline, c("forecast_history_code", "forecast_db")), character(0))
})
