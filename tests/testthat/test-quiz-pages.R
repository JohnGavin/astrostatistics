testthat::local_edition(3)

# plans/0035-faq-quiz.md tests 8, 9, 11, 12, 13, 15, 18 and 19: no typed numbers or home values in the hand-written files, the links, the
# escaping of the data block, the check's outcomes, the two builds, the nothing-else-outdated gate and growth with thin data.
# Each names the input that turns it red.

root_file <- function(...) file.path(project_root, ...)
read_lines <- function(...) readLines(root_file(...), warn = FALSE, encoding = "UTF-8")
quiz_cfg <- function() stage_cfg(CONFIG, CONFIG_STAGES$quiz)
artifact_page_text <- function(root) {
  g <- read_glossary(file.path(root, GLOSSARY_TERMS_PATH))
  ex <- read_glossary_examples(file.path(root, GLOSSARY_EXAMPLES_PATH))
  paste(artifact_index_html(root, g, ex, "test build"), collapse = "\n")
}

# The hand-written files of the quiz and their prose (JS and CSS: displayed strings only, never code).
quiz_prose_of <- function(path, lang) quiz_prose_strings(read_lines(path), lang)
words_as_faq <- function(w) {
  list(title = w$title, subtitle = w$intro, questions = lapply(w$templates, function(t) list(id = t$id, question = t$stem, answer = t$explanation)))
}

test_that("8. no hand-typed numbers in the words or the front end; the scan reads prose strings, not code", {
  w <- yaml::read_yaml(root_file(QUIZ_YML_PATH))
  expect_identical(nrow(faq_typed_numbers(words_as_faq(w))), 0L)
  expect_identical(nrow(find_typed_numbers_qmd(read_lines("dashboard", "quiz.qmd"))), 0L)
  for (f in c("quiz-core.js", "quiz.js")) {
    expect_identical(quiz_prose_numbers(quiz_prose_of(file.path("dashboard", "lib", f), "js")), character(0), info = f)
  }
  expect_identical(quiz_prose_numbers(quiz_prose_of(file.path("dashboard", "css", "quiz.css"), "css")), character(0))
  expect_identical(quiz_prose_numbers(quiz_prose_of(file.path("R", "faq_quiz.R"), "r")), character(0))
  expect_gt(length(quiz_prose_of(file.path("dashboard", "lib", "quiz.js"), "js")), 5L) # the scan found the page's sentences
  # red inputs
  bad <- w
  bad$templates[[1]]$stem <- "As of {{as_of}}, how many sectors in ten questions, or 10?"
  expect_gt(nrow(faq_typed_numbers(words_as_faq(bad))), 1L)
  expect_match(quiz_prose_numbers(quiz_prose_strings("el('p', {}, 'Seen in 7 sectors.');", "js")), "7")
  expect_identical(quiz_prose_numbers(quiz_prose_strings("const a = rows[0]; const b = x.slice(1); el('p', {}, `Question ${i + 1} of ${n}`);", "js")), character(0))
  expect_error(quiz_prose_numbers("a b 7", allow = list(list(pattern = "^7$", reason = ""))), "pattern and a reason")
})

test_that("9. a value of faq/values.json is never a literal in the words, the page, the scripts, the styles or the generator", {
  values <- faq_read_values(root_file(FAQ_VALUES_PATH))
  home <- quiz_home_values(values, min_chars = 3L)
  files <- list(quiz.yml = read_lines(QUIZ_YML_PATH), quiz.qmd = read_lines("dashboard", "quiz.qmd"), quiz_core = read_lines("dashboard", "lib", "quiz-core.js"),
                quiz_js = read_lines("dashboard", "lib", "quiz.js"), quiz_css = read_lines("dashboard", "css", "quiz.css"), faq_quiz = read_lines("R", "faq_quiz.R"))
  r <- quiz_home_value_problems(home, files, min_n = 20L)
  expect_identical(r$status, "ok", info = paste(r$problems, collapse = "\n"))
  expect_gte(r$n, 20L)
  # red: the BTJD offset typed in the words, the sector count typed in the script, an empty value list
  planted <- files
  planted$quiz.yml <- c(planted$quiz.yml, "intro: The offset is 2,457,000 days.")
  expect_match(quiz_home_value_problems(home, planted, min_n = 20L)$problems, "2,457,000")
  planted <- files
  planted$quiz_js <- c(planted$quiz_js, paste0("const n = ", values$scalars$sectors_listed$shown, ";"))
  expect_match(quiz_home_value_problems(home, planted, min_n = 20L)$problems, "quiz_js")
  expect_identical(quiz_home_value_problems(character(), files, min_n = 20L)$status, "INDETERMINATE")
  expect_error(quiz_home_value_problems(home, files, allow = list(list(pattern = "x", reason = " ")), min_n = 20L), "pattern and a reason")
})

test_that("11. links: a FAQ and a glossary reference in every explanation, first uses linked, ids exist, no address in the data", {
  cfg <- quiz_cfg()
  bank <- quiz_build_bank(root_file(FAQ_VALUES_PATH), root_file(GLOSSARY_TERMS_PATH), c(root_file(QUIZ_YML_PATH), root_file(FAQ_YML_PATH)), cfg)
  glossary <- yaml::read_yaml(root_file(GLOSSARY_TERMS_PATH))
  faq <- faq_read_yml(root_file(FAQ_YML_PATH))
  expect_identical(quiz_bank_problems(bank, glossary, faq), character(0))
  expect_gt(length(glossary$terms), 20L) # the term list is read with a minimum count
  expect_false(grepl("href|https?:", quiz_bank_json(bank)))
  # red inputs, each on a copy of the bank
  one <- function(f) { b <- bank; b$questions[[1]] <- f(b$questions[[1]]); b }
  expect_match(quiz_bank_problems(one(function(q) { q$explanation <- Filter(function(s) is.null(s$faq), q$explanation); q }), glossary, faq), "no reference to a FAQ entry")
  expect_match(quiz_bank_problems(one(function(q) { q$explanation[[length(q$explanation)]] <- list(faq = "no-such-entry"); q }), glossary, faq), "no-such-entry")
  expect_match(quiz_bank_problems(one(function(q) { q$stem <- list(list(text = "What cadence is it?")); q }), glossary, faq), "not a glossary link")
  expect_match(quiz_bank_problems(one(function(q) { q$stem <- list(list(text = "See href=x")); q }), glossary, faq), "address")
  expect_match(quiz_bank_problems(one(function(q) { q$explanation <- c(list(list(term = "no-such-term", text = "x")), q$explanation); q }), glossary, faq), "no-such-term")
})

test_that("12. the data block is escaped: a glossary text with < and </script> cannot end it or open markup, and parses back unchanged", {
  g <- quiz_fix_glossary()
  evil <- "Stretch of <b>sky</b> and </script><script>x</script> & more"
  g$terms[[1]]$short <- evil
  p <- quiz_fix_project(glossary = g)
  bank <- quiz_fix_bank(p)
  json <- quiz_bank_json(bank)
  expect_false(grepl("</script>", json, fixed = TRUE))
  expect_false(grepl("<", json, fixed = TRUE))
  page <- quiz_page_text(json)
  expect_identical(lengths(regmatches(page, gregexpr("</script>", page, fixed = TRUE))), 1L)
  block <- sub("(?s)^.*id=\"quiz-data\">\n(.*)\n</script>.*$", "\\1", page, perl = TRUE)
  back <- jsonlite::fromJSON(block, simplifyVector = FALSE)
  shown <- unlist(lapply(back$questions, function(q) vapply(q$options, function(o) o$shown, character(1))))
  expect_true(evil %in% shown)
  # red: a writer that does not escape leaves the planted markup in the block (jsonlite already writes </ as <\/, so the unescaped text
  # cannot end the block by itself, but it still opens tags and entities)
  raw_block <- sub("(?s)^.*id=\"quiz-data\">\n(.*)\n</script>.*$", "\\1", quiz_page_text(quiz_json_text(bank)), perl = TRUE)
  expect_true(grepl("<b>", raw_block, fixed = TRUE))
  expect_false(grepl("<b>", block, fixed = TRUE))
})

test_that("13. the check has outcomes 0, 1 and 3 (and the script 2); only the keys the quiz reads are compared", {
  cfg <- quiz_fix_cfg()
  p <- quiz_fix_project()
  root <- p$root
  rm_inputs <- function() unlink(file.path(root, "faq", "values.json"))
  expect_identical(quiz_check_files(withr::local_tempdir(), cfg)$code, 3L) # nothing there
  expect_identical(quiz_check_files(root, cfg)$code, 1L) # quiz.json was never written
  quiz_write_bank(quiz_fix_bank(p, cfg), file.path(root, QUIZ_JSON_PATH))
  expect_identical(quiz_check_files(root, cfg)$code, 1L) # the page was never built
  expect_match(quiz_check_files(root, cfg)$message, "_quiz.md")
  build_quiz_files(root, cfg)
  expect_identical(quiz_check_files(root, cfg)$code, 0L)
  # a field the quiz does not read changes: still 0 (a whole-file hash would turn this to 1)
  v <- quiz_fix_values()
  v$scalars$orbit_fetched$value <- "2030-01-01"
  v$scalars$orbit_fetched$shown <- "2030-01-01"
  v$scalars$commit_at_rebuild$value <- "zzz"
  faq_write_text(file.path(root, "faq", "values.json"), faq_values_json(v, "other"))
  expect_identical(quiz_check_files(root, cfg)$code, 0L)
  local({
    local_override("quiz_values_subdoc", function(values, templates) values)
    expect_identical(quiz_check_files(root, cfg)$code, 1L) # the stub hashes the whole file and reports stale
  })
  # a cell the quiz reads changes: stale, naming the newer input
  faq_write_text(file.path(root, "faq", "values.json"), faq_values_json(quiz_fix_values(median_points = 12600), "other"))
  Sys.setFileTime(file.path(root, "faq", "values.json"), Sys.time() + 60)
  r <- quiz_check_files(root, cfg)
  expect_identical(r$code, 1L)
  expect_match(r$message, "values.json")
  # one word of quiz.yml edited without a rebuild
  faq_write_text(file.path(root, "faq", "values.json"), faq_values_json(quiz_fix_values(), "x"))
  quiz_write_bank(quiz_fix_bank(p, cfg), file.path(root, QUIZ_JSON_PATH))
  build_quiz_files(root, cfg)
  expect_identical(quiz_check_files(root, cfg)$code, 0L)
  w <- quiz_fix_words()
  w$templates[[1]]$stem <- sub("completed", "finished", w$templates[[1]]$stem)
  yaml::write_yaml(w, file.path(root, "quiz", "quiz.yml"))
  expect_identical(quiz_check_files(root, cfg)$code, 1L)
  # a deleted values file is INDETERMINATE, never 0
  rm_inputs()
  expect_identical(quiz_check_files(root, cfg)$code, 3L)
  # the script: an unknown argument is a usage error (2)
  skip_if(!nzchar(Sys.which("Rscript")), "no Rscript")
  out <- suppressWarnings(system2("Rscript", c("--vanilla", shQuote(root_file("scripts", "build_quiz.R")), "--bogus"), stdout = TRUE, stderr = TRUE))
  expect_identical(attr(out, "status"), 2L)
  # the committed files are in step with their inputs
  expect_identical(quiz_check_files(project_root, quiz_cfg())$code, 0L, info = quiz_check_files(project_root, quiz_cfg())$message)
})

test_that("15. both builds carry the same quiz through named routes", {
  expect_true("quiz" %in% names(DASHBOARD_STATIC_PAGES))
  expect_true(all(c("glossary", "faq", "quiz") %in% ARTIFACT_NUMBER_EXEMPT_PAGES))
  expect_match(artifact_section("quiz", "x"), 'data-static="1"', fixed = TRUE)
  expect_false(grepl("data-static", artifact_section("details", "x"), fixed = TRUE))
  # red: quiz in the page list only, not in the exempt list, leaves the section without data-static
  local({
    local_override("ARTIFACT_NUMBER_EXEMPT_PAGES", c("glossary", "faq"))
    expect_false(grepl("data-static", artifact_section("quiz", "x"), fixed = TRUE))
  })
  nav <- read_lines("dashboard", "_nav.html")
  pills <- sub('^.*<a class="pill" href="([a-z]+)\\.html".*$', "\\1", nav[grepl('<a class="pill" href="[a-z]+\\.html"', nav)])
  expect_true(match("faq", pills) < match("quiz", pills) && match("quiz", pills) < match("glossary", pills))
  # the block both builds carry is the page's include, byte for byte, after the artifact's own rewrite
  dir <- root_file("dashboard")
  site_block <- qmd_html_blocks(qmd_expand(read_lines("dashboard", "quiz.qmd"), dir))
  art_block <- strsplit(artifact_rewrite_page(paste(site_block, collapse = "\n"), "quiz", c("sector", "faq", "quiz", "glossary")), "\n", fixed = TRUE)[[1L]]
  expect_identical(art_block, site_block)
  expect_false(grepl("data-build", paste(site_block, collapse = "\n"), fixed = TRUE)) # the marker is on the build's own script tag
  expect_false(grepl("<script src|lib/quiz", paste(site_block, collapse = "\n"))) # no script is loaded from inside the block
  expect_gt(sum(grepl("</script>", site_block, fixed = TRUE)), 0L)
  md <- read_lines("dashboard", "_quiz.md")
  expect_identical(md[-(1:2)][seq_along(site_block)], site_block)
  # one script-loading path per build
  site_tags <- read_lines("dashboard", "_quiz_scripts.html")
  expect_identical(sum(grepl("lib/quiz-core.js", site_tags, fixed = TRUE)), 1L)
  expect_identical(sum(grepl('lib/quiz.js" data-build="site"', site_tags, fixed = TRUE)), 1L)
  shell <- artifact_page_text(project_root)
  expect_identical(lengths(regmatches(shell, gregexpr("lib/quiz-core.js", shell, fixed = TRUE))), 1L)
  expect_identical(lengths(regmatches(shell, gregexpr('lib/quiz.js" data-build="artifact"', shell, fixed = TRUE))), 1L)
  expect_true(grepl(".quiz .quiz-option", shell, fixed = TRUE)) # the stylesheet reached the single page
  expect_true(grepl('<a class="pill" data-page="quiz" href="#quiz"', shell, fixed = TRUE))
  expect_true(grepl('<section class="page" id="page-quiz" data-page="quiz" data-static="1">', shell, fixed = TRUE))
  # the glossary uses of the FAQ page: before the expand edit its qmd (front matter and an include) held none
  nav_tbl <- artifact_nav(nav)
  usage <- artifact_term_usage(project_root, nav_tbl)
  raw_faq <- find_glossary_term_refs(read_lines("dashboard", "faq.qmd"))
  expect_identical(raw_faq, character(0))
  labels_of <- function(id) vapply(usage[[id]], function(x) x$label, character(1))
  expect_true("FAQ" %in% labels_of("sector")) # the FAQ page's uses are now found (the difference this edit makes)
  expect_true("Quiz" %in% labels_of("sector")) # and the quiz's, from the terms in quiz/quiz.json
})

test_that("18. nothing outdated but the quiz's own targets; an empty baseline is refused; the protected files are untouched", {
  base <- c("fetched", "stacked", "b110_b_lc")
  ok <- quiz_gate_problems(c(base, "quiz_bank", "quiz_check", "cfg_quiz"), base)
  expect_identical(ok$status, "ok")
  bad <- quiz_gate_problems(c(base, "quiz_bank", "faq_values"), base)
  expect_identical(bad$status, "FAIL")
  expect_identical(bad$problems, "faq_values")
  expect_identical(quiz_gate_problems(c(base, "quiz_bank"), character())$status, "INDETERMINATE") # an empty baseline makes everything look new
  b <- read_lines("quiz", "outdated_baseline.txt")
  names_only <- b[!startsWith(b, "#")]
  expect_gt(length(names_only), 20L)
  expect_match(b[1], paste0("^# ", length(names_only), " "))
  # the protected files
  skip_if(!nzchar(Sys.which("git")), "no git")
  has_main <- system2("git", c("-C", shQuote(project_root), "rev-parse", "--verify", "--quiet", "origin/main"), stdout = FALSE, stderr = FALSE) == 0L
  skip_if(!has_main, "no origin/main in this checkout")
  # R/forecast*.R left this list on 2026-11-23: the amended-freeze fix of GitHub #30 and #31 changes R/forecast.R by owner decision
  # (the frozen forecast files, plans/forecast_s110.sha256 among them, still must not change)
  protected <- c("R/fetch.R", "R/bin.R", "R/confirm.R", "R/confirm_fresh.R", "R/signal_b.R", "plans/forecast_s110.sha256")
  d <- system2("git", c("-C", shQuote(project_root), "diff", "--no-ext-diff", "--name-only", "origin/main", "--", protected), stdout = TRUE)
  expect_identical(d, character(0))
  sha <- root_file("plans", "forecast_s110.sha256")
  expect_true(file.exists(sha))
})

test_that("19. growth and thin data: a new completed sector adds pair questions with no yml edit; no pair in the window gives none and says so", {
  cfg <- quiz_fix_cfg()
  base <- quiz_fix_bank(quiz_fix_project(), cfg)
  s <- quiz_fix_sectors()
  s <- rbind(s, data.frame(sector = 13L, length_d = 60.0, n_orbits = 1, orbit_len_d = 60.0, state = "completed"))
  grown <- quiz_fix_bank(quiz_fix_project(values = quiz_fix_values(sectors = s)), cfg)
  expect_gt(grown$families[["pair-length"]]$pool, base$families[["pair-length"]]$pool)
  expect_true(any(grepl("-13", names(quiz_by_id(grown)))) || grown$families[["pair-length"]]$pool > base$families[["pair-length"]]$pool)
  expect_identical(grown$families[["term-describe"]]$asked, base$families[["term-describe"]]$asked)
  # no pair in the window: no pair question, the family says so, and the rest of the bank still builds
  flat <- quiz_fix_sectors()
  flat$length_d <- 27 + seq_len(nrow(flat)) / 1000
  flat$orbit_len_d <- 13.5 + seq_len(nrow(flat)) / 1000
  thin <- quiz_fix_bank(quiz_fix_project(values = quiz_fix_values(sectors = flat)), cfg)
  expect_false(any(vapply(thin$questions, function(q) q$format == "pair_larger", logical(1))))
  expect_identical(thin$families[["pair-length"]]$status, "INDETERMINATE")
  expect_match(thin$families[["pair-length"]]$reason, "window")
  expect_gt(length(thin$questions), 0L)
})

test_that("20. the round holds every format the bank has, and the committed round does too", {
  bank <- jsonlite::read_json(root_file(QUIZ_JSON_PATH))
  by_id <- stats::setNames(bank$questions, vapply(bank$questions, function(q) q$id, character(1)))
  in_round <- unique(vapply(bank$rounds[[1]]$questions, function(i) by_id[[i]]$format, character(1)))
  in_bank <- unique(vapply(bank$questions, function(q) q$format, character(1)))
  expect_gte(length(in_bank), 3L)
  expect_setequal(in_round, in_bank)
  # red: a round of the first questions of the bank alone is not guaranteed to hold them all; the dealing order is what does
  cfg <- quiz_fix_cfg()
  cfg$quiz_questions_per_round <- 3L
  small <- quiz_fix_bank(quiz_fix_project(), cfg)
  fm <- unique(vapply(small$rounds[[1]]$questions, function(i) quiz_by_id(small)[[i]]$format, character(1)))
  expect_length(fm, 3L)
})
