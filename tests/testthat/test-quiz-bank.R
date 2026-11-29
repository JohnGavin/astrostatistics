testthat::local_edition(3)

# plans/0035-faq-quiz.md tests 1 to 7, 10 and 14: the inputs, the numbers, the distractors, the answers, the pairs, the completed-only
# rule, determinism and the settings' home. Each names the input that turns it red.

all_options <- function(bank) unlist(lapply(bank$questions, function(q) q$options), recursive = FALSE)

test_that("1. inputs: thin data is INDETERMINATE, a missing id or column aborts naming it", {
  p <- quiz_fix_project()
  r <- quiz_read_inputs(p$values, p$glossary, p$words)
  expect_identical(r$status, "ok")
  # a values file whose tables are emptied is not a bank of zero questions
  v <- quiz_fix_values()
  v$tables <- lapply(v$tables, function(t) { t$rows <- list(); t })
  e <- quiz_fix_project(values = v)
  r2 <- quiz_read_inputs(e$values, e$glossary, e$words)
  expect_identical(r2$status, "INDETERMINATE")
  expect_match(r2$reason, "no rows")
  expect_error(quiz_fix_bank(e), "INDETERMINATE")
  # a missing glossary, an unknown faq entry, an unknown glossary id
  expect_error(quiz_read_inputs(p$values, file.path(p$root, "nope.yml"), p$words))
  w <- quiz_fix_words(); w$templates[[1]]$faq_entry <- "no-such-entry"
  expect_error(quiz_read_inputs(quiz_fix_project(words = w)$values, p$glossary, quiz_fix_project(words = w)$words), "no-such-entry")
  w <- quiz_fix_words(); w$templates[[1]]$glossary_terms <- list("no-such-term")
  q <- quiz_fix_project(words = w)
  expect_error(quiz_read_inputs(q$values, q$glossary, q$words), "no-such-term")
  # a vanished or renamed column or scalar names the key, it does not shrink the bank
  w <- quiz_fix_words(); w$templates[[3]]$source$column <- "no_such_column"
  q <- quiz_fix_project(words = w)
  expect_error(quiz_read_inputs(q$values, q$glossary, q$words), "no_such_column")
  w <- quiz_fix_words(); w$templates[[1]]$source$scalar <- "no_such_scalar"
  q <- quiz_fix_project(words = w)
  expect_error(quiz_read_inputs(q$values, q$glossary, q$words), "no_such_scalar")
})

test_that("2. every number is looked up in values.json and formatted by the FAQ's formatter", {
  p <- quiz_fix_project()
  bank <- quiz_fix_bank(p)
  raw <- jsonlite::fromJSON(p$values, simplifyVector = FALSE) # a second, simple reading of the file
  lookup <- function(pv) {
    if (pv$kind == "scalar") {
      return(raw$scalars[[pv$key]]$shown)
    }
    t <- raw$tables[[pv$table]]
    dec <- Filter(function(cl) cl$id == pv$column, t$columns)[[1L]]$decimals
    row <- Filter(function(r) identical(as.character(r[[pv$key_column]]), as.character(pv$key)), t$rows)
    vals <- vapply(row, function(r) as.numeric(r[[pv$column]]), numeric(1))
    faq_cell_text(if (isTRUE(pv$aggregate == "max")) max(vals) else vals[1L], dec)
  }
  checked <- 0L
  for (q in bank$questions) {
    for (o in q$options) {
      expect_false(is.null(o$provenance), info = paste(q$id, o$id))
      pv <- o$provenance
      if (pv$kind %in% c("scalar", "cell") && q$format == "mc_number") {
        expect_identical(o$shown, lookup(pv), info = paste(q$id, o$id))
        checked <- checked + 1L
      } else if (pv$kind == "rule") {
        expect_true(!is.null(pv$from) && pv$from$kind %in% c("scalar", "cell"), info = q$id)
      }
    }
  }
  expect_gte(checked, 6L) # one correct option for each of the six number questions of the fixture
  # the stem and the explanation carry numbers too: each is the looked-up, formatted one, never a raw cell (roborev 15860)
  for (q in bank$questions) {
    txt <- paste(quiz_text(q$stem), quiz_text(q$explanation))
    expect_false(grepl("[0-9]\\.[0-9]{6}", txt), info = q$id)
    if (q$format == "mc_number") {
      ok <- Filter(function(o) isTRUE(o$correct), q$options)[[1L]]
      expect_true(grepl(ok$shown, quiz_text(q$explanation), fixed = TRUE), info = q$id) # {{correct}} is the looked-up answer
    }
    if (q$format == "pair_larger") {
      ids <- as.integer(sub("^Sector ", "", vapply(q$options, function(o) o$shown, character(1))))
      column <- if (grepl("orbit", q$template)) "orbit_len_d" else "length_d"
      dec <- Filter(function(cl) cl$id == column, raw$tables$sectors$columns)[[1L]]$decimals
      for (id in ids) {
        row <- Filter(function(r) identical(as.integer(r$sector), id), raw$tables$sectors$rows)[[1L]]
        expect_true(grepl(faq_cell_text(as.numeric(row[[column]]), dec), quiz_text(q$explanation), fixed = TRUE), info = paste(q$id, id))
      }
    }
  }
  expect_true(any(vapply(bank$questions, function(q) q$format == "pair_larger", logical(1)))) # the loop above saw a pair question
  # the table cells are raw (27.8055555555556): none is shown unformatted
  expect_false(any(grepl("[0-9]\\.[0-9]{6}", vapply(all_options(bank), function(o) o$shown, character(1)))))
  # a changed cell changes exactly the answer that reads it
  v2 <- quiz_fix_values(median_points = 12600)
  bank2 <- quiz_fix_bank(quiz_fix_project(values = v2))
  a <- quiz_by_id(bank)
  b <- quiz_by_id(bank2)
  expect_identical(sort(names(a)), sort(names(b)))
  changed <- names(a)[!vapply(names(a), function(n) identical(a[[n]], b[[n]]), logical(1))]
  expect_identical(changed, "points-median-98")
})

test_that("3. distractors: count, distinct after rounding, the gap, never the truth, integers and signs; scale fallback is reported", {
  p <- quiz_fix_project()
  cfg <- quiz_fix_cfg()
  bank <- quiz_fix_bank(p, cfg)
  num <- function(s) suppressWarnings(as.numeric(gsub(",", "", s)))
  n_mc <- 0L
  for (q in bank$questions) {
    shown <- vapply(q$options, function(o) o$shown, character(1))
    expect_identical(anyDuplicated(shown), 0L, info = q$id)
    expect_identical(sum(vapply(q$options, function(o) isTRUE(o$correct), logical(1))), 1L, info = q$id)
    expect_identical(q$n_options, length(q$options))
    if (q$format != "pair_larger") {
      expect_identical(length(q$options), as.integer(cfg$quiz_n_options), info = q$id)
    }
    v <- num(shown)
    if (q$format == "mc_number" && !anyNA(v)) {
      n_mc <- n_mc + 1L
      expect_true(all(v >= 0), info = q$id)
      gap <- outer(v, v, function(x, y) abs(x - y) / pmax(abs(x), abs(y), 1))
      expect_gt(min(gap[upper.tri(gap)]), cfg$quiz_min_distractor_gap, label = q$id)
    }
  }
  expect_gte(n_mc, 5L) # the five number questions that are not a date
  counts <- quiz_by_id(bank)[["sectors-completed"]]
  expect_true(all(grepl("^[0-9,]+$", vapply(counts$options, function(o) o$shown, character(1))))) # integers stay integers
  # a one-row table has no neighbours: scales only, and it says so
  fam <- bank$families[["points-median"]]
  expect_true(fam$fallback_scales > 0L)
  # a scale factor of 1 is never the truth; factors that round to the same text leave too few options: skipped, not padded
  b1 <- quiz_fix_bank(p, quiz_fix_cfg(quiz_scale_factors = c(1, 2, 0.5, 4, 0.25)))
  for (o in quiz_by_id(b1)[["points-median-98"]]$options) if (!isTRUE(o$correct)) expect_false(identical(o$shown, "12,573"))
  # five factors, so the option count alone cannot cause the skip: every factor but 1 rounds to the truth's own text (12573.13 -> "12,573")
  b2 <- quiz_fix_bank(p, quiz_fix_cfg(quiz_scale_factors = c(1, 1.00001, 1.00002, 1.00003, 1.000035)))
  expect_false("points-median-98" %in% names(quiz_by_id(b2)))
  expect_identical(b2$families[["points-median"]]$status, "INDETERMINATE")
  expect_match(b2$families[["points-median"]]$reason, "distinct")
})

test_that("4. exactly one correct answer, and it is right", {
  p <- quiz_fix_project()
  bank <- quiz_fix_bank(p)
  raw <- quiz_fix_sectors()
  pair_qs <- bank$questions[vapply(bank$questions, function(q) q$format == "pair_larger", logical(1))]
  expect_gt(length(pair_qs), 0L) # the checks below must run on real questions, not pass on none (roborev 15860)
  for (q in pair_qs) {
    ids <- as.integer(sub("^Sector ", "", vapply(q$options, function(o) o$shown, character(1))))
    col <- sub("^pair-([a-z_]+)-.*$", "\\1", q$id)
    column <- if (grepl("orbit", q$template)) "orbit_len_d" else "length_d"
    vals <- raw[[column]][match(ids, raw$sector)]
    expect_false(vals[1L] == vals[2L], info = q$id) # a tie is never a question
    correct <- ids[vapply(q$options, function(o) isTRUE(o$correct), logical(1))]
    expect_identical(correct, ids[which.max(vals)], info = q$id)
  }
  # mc_term: the marked option is the term's own short; no distractor repeats it
  g <- quiz_fix_glossary()
  shorts <- stats::setNames(vapply(g$terms, function(t) t$short, character(1)), vapply(g$terms, function(t) t$id, character(1)))
  n_term <- 0L
  for (q in bank$questions[vapply(bank$questions, function(q) q$format == "mc_term", logical(1))]) {
    n_term <- n_term + 1L
    id <- sub("^term-describe-", "", q$id)
    ok <- Filter(function(o) isTRUE(o$correct), q$options)[[1L]]
    expect_identical(ok$shown, unname(shorts[id]))
    expect_identical(sum(vapply(q$options, function(o) identical(o$shown, ok$shown), logical(1))), 1L)
    expect_true(id %in% c("sector", "orbit", "cadence", "btjd", "median", "light-curve", "julian-date")) # only terms the FAQ links
  }
  expect_gt(n_term, 3L)
})

test_that("5. pairs: ratio window from config, per-item cap, no mirrored pair, seed decides the order", {
  p <- quiz_fix_project()
  cfg <- quiz_fix_cfg()
  v <- faq_read_values(p$values)
  pool <- quiz_pair_pool(v, "length_d", cfg)
  expect_gt(nrow(pool), 0L)
  ratio <- pool$larger / pool$smaller
  expect_true(all(ratio >= cfg$quiz_pair_ratio_min & ratio <= cfg$quiz_pair_ratio_max))
  expect_identical(anyDuplicated(t(apply(cbind(pool$a, pool$b), 1L, sort)) |> as.data.frame()), 0L) # no mirrored pair
  bank <- quiz_fix_bank(p, cfg)
  pairs <- Filter(function(q) q$format == "pair_larger" && grepl("length", q$id), bank$questions)
  expect_gt(length(pairs), 0L)
  items <- unlist(lapply(pairs, function(q) q$options |> vapply(function(o) o$shown, character(1))))
  expect_true(all(table(items) <= cfg$quiz_max_uses_per_item))
  other <- quiz_fix_bank(p, quiz_fix_cfg(quiz_seed = cfg$quiz_seed + 1L))
  expect_false(identical(bank$rounds, other$rounds) && identical(bank$questions, other$questions))
  expect_identical(quiz_fix_bank(p, cfg)$questions, bank$questions)
  # a cap of one use per item is obeyed too
  tight <- quiz_fix_bank(p, quiz_fix_cfg(quiz_max_uses_per_item = 1L))
  expect_gt(length(Filter(function(q) q$format == "pair_larger" && grepl("length", q$id), tight$questions)), 0L)
  items1 <- unlist(lapply(Filter(function(q) q$format == "pair_larger" && grepl("length", q$id), tight$questions),
                          function(q) vapply(q$options, function(o) o$shown, character(1))))
  expect_true(all(table(items1) <= 1L))
})

test_that("6. completed sectors only, and the as-of date", {
  p <- quiz_fix_project()
  bank <- quiz_fix_bank(p)
  v <- faq_read_values(p$values)
  pool <- quiz_pair_pool(v, "length_d", quiz_fix_cfg())
  expect_false(any(c(pool$a, pool$b) %in% 10:12)) # in progress, scheduled and the truncated 12.4-day sector
  expect_true(any(vapply(bank$questions, function(q) q$format == "pair_larger", logical(1))))
  for (q in bank$questions) {
    if (q$format == "pair_larger") {
      ids <- as.integer(sub("^Sector ", "", vapply(q$options, function(o) o$shown, character(1))))
      expect_false(any(ids %in% 10:12), info = q$id)
    }
  }
  # every count question carries the table's own date, formatted by the FAQ's date format
  counts <- Filter(function(q) grepl("^sectors-", q$id), bank$questions)
  expect_gt(length(counts), 1L)
  for (q in counts) expect_match(quiz_text(q$stem), "2026-01-15", fixed = TRUE)
  # a count whose as_of is null yields no question and says so
  v2 <- quiz_fix_values(as_of = NULL)
  b2 <- quiz_fix_bank(quiz_fix_project(values = v2))
  expect_false(any(grepl("^sectors-", names(quiz_by_id(b2)))))
  expect_identical(b2$families[["sectors-completed"]]$status, "INDETERMINATE")
})

test_that("7. determinism and RNG hygiene", {
  p <- quiz_fix_project()
  a <- quiz_bank_json(quiz_fix_bank(p))
  b <- quiz_bank_json(quiz_fix_bank(p))
  expect_identical(a, b)
  set.seed(99)
  before <- get(".Random.seed", envir = globalenv())
  c1 <- quiz_bank_json(quiz_fix_bank(p))
  expect_identical(get(".Random.seed", envir = globalenv()), before) # the caller's stream is untouched
  set.seed(5)
  expect_identical(quiz_bank_json(quiz_fix_bank(p)), a) # and a global seed does not change the output
  expect_identical(c1, a)
  expect_false(grepl("[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:", a)) # no clock stamp
})

test_that("10. settings are in config: none typed in R/faq_quiz.R, and cfg_quiz has the stage's keys", {
  keys <- c("quiz_seed", "quiz_n_options", "quiz_scale_factors", "quiz_int_offsets", "quiz_date_offsets_d", "quiz_min_distractor_gap",
            "quiz_pair_ratio_min", "quiz_pair_ratio_max", "quiz_max_uses_per_item", "quiz_questions_per_round")
  expect_identical(sort(CONFIG_STAGES$quiz), sort(keys))
  expect_identical(sort(names(stage_cfg(CONFIG, CONFIG_STAGES$quiz))), sort(keys))
  bad <- withr::local_tempfile(fileext = ".R")
  writeLines(c("quiz_x <- function(x) {", "  n_options <- 4", "  x[1L]", "}"), bad)
  expect_identical(quiz_numeric_literals(bad)$text, "4")
  clean <- quiz_numeric_literals(file.path(project_root, "R", "faq_quiz.R"))
  expect_identical(nrow(clean), 0L, info = paste(clean$text, clean$line, collapse = "; "))
})

test_that("14. quiz_bank names faq_values_file in its command, so one tar_make() rewrites the file before the bank reads it", {
  deps_of <- function(lines) {
    exprs <- parse(text = lines)
    hit <- NULL
    walk <- function(e) {
      if (identical(e[[1L]], as.name("tar_target")) && length(e) > 2L && identical(e[[2L]], as.name("quiz_bank"))) hit <<- e[[3L]]
      for (i in seq_along(e)) if (is.call(e[[i]])) walk(e[[i]]) # an empty argument (x[, 1]) is not a call and is skipped
    }
    for (e in exprs) if (is.call(e)) walk(e)
    if (is.null(hit)) character() else all.names(hit)
  }
  real <- readLines(file.path(project_root, "_targets.R"), warn = FALSE)
  expect_true("faq_values_file" %in% deps_of(real))
  # the same text with the symbol taken out of the command fails
  broken <- sub("quiz_build_bank\\(faq_values_file,", "quiz_build_bank(FAQ_VALUES_PATH,", real)
  expect_false(identical(broken, real))
  expect_false("faq_values_file" %in% deps_of(broken))
})
