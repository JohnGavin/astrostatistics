# Fixtures of the quiz tests (plans/0035-faq-quiz.md). A small values.json-shaped document (a sectors table with a tie, outlier
# sectors, an in-progress sector, two scheduled ones and a truncated one; one-row held tables; scalars with and without an as-of
# date), a small glossary and FAQ, and a quiz.yml with one template of each v1 family. A fixture with a planted fault is a copy
# with one change. Nothing here is the real data: the numbers are made up, and the real files are tested by test-quiz-pages.R.

quiz_fix_sectors <- function() {
  data.frame(
    sector = 1:12,
    length_d = c(27.0, 27.1, 27.0, 12.9, 38.2, 54.6, 26.8, 27.3, 26.9, 20.0, 27.0, 12.4),
    n_orbits = c(2, 2, 2, 1, 1, 2, 2, 2, 2, 1, 2, 1),
    orbit_len_d = c(13.5, 13.6, 13.5, 12.9, 38.2, 13.4, 13.4, 13.7, 13.5, 10.0, 13.5, 12.4),
    state = c(rep("completed", 9L), "in progress", "scheduled", "scheduled"),
    stringsAsFactors = FALSE)
}

quiz_fix_col <- function(id, header, unit = "", decimals = NA_integer_) {
  list(id = id, header = header, unit = unit, decimals = decimals, source = "fixture")
}

quiz_fix_rows <- function(df) lapply(seq_len(nrow(df)), function(i) lapply(as.list(df[i, , drop = FALSE]), function(v) if (is.na(v)) NULL else v))

quiz_fix_values <- function(sectors = quiz_fix_sectors(), as_of = "2026-01-15", median_points = 12573) {
  sc <- function(value, shown, unit = "", as_of = NULL) list(value = value, shown = shown, unit = unit, source = "fixture", as_of = as_of)
  list(
    schema = 1L,
    scalars = list(
      btjd_offset_date = sc("2014-12-08", "2014-12-08"),
      sectors_completed = sc(9L, "9", "sectors", as_of), sectors_in_progress = sc(1L, "1", "sectors", as_of),
      sectors_scheduled = sc(2L, "2", "sectors", as_of), sectors_listed = sc(12L, "12", "sectors", as_of),
      orbit_fetched = sc("2026-01-20", "2026-01-20"), commit_at_rebuild = sc("abc123", "abc123")),
    tables = list(
      sectors = list(columns = list(quiz_fix_col("sector", "Sector", "", 0L), quiz_fix_col("length_d", "Length", "days", 2L),
                                    quiz_fix_col("n_orbits", "Orbits", "", 0L), quiz_fix_col("orbit_len_d", "Orbit length", "days", 2L),
                                    quiz_fix_col("state", "State")),
                     rows = quiz_fix_rows(sectors[, c("sector", "length_d", "n_orbits", "orbit_len_d", "state")]), as_of = as_of),
      cadence = list(columns = list(quiz_fix_col("sector", "Sector", "", 0L), quiz_fix_col("mast_exptime_s", "Exposure", "seconds", 0L),
                                    quiz_fix_col("held_step_s", "Step", "seconds", 0L)),
                     rows = list(list(sector = 6L, mast_exptime_s = 1800, held_step_s = NULL), list(sector = 98L, mast_exptime_s = 200, held_step_s = 200)),
                     as_of = NULL),
      held_points = list(columns = list(quiz_fix_col("sector", "Sector", "", 0L), quiz_fix_col("median", "Median", "points", 0L)),
                         rows = list(list(sector = 98L, median = median_points)), as_of = NULL),
      gaps = list(columns = list(quiz_fix_col("sector", "Sector", "", 0L), quiz_fix_col("length_d", "Length", "days", 3L)),
                  rows = list(list(sector = 98L, length_d = 0.662747877410766), list(sector = 98L, length_d = 0.31)), as_of = NULL)),
    lists = list(sectors_held = list(items = list("98"), style = "inline", status = "ok", source = "fixture", as_of = NULL)))
}

quiz_fix_glossary <- function() {
  t <- function(id, term, short, match = tolower(term)) list(id = id, term = term, short = short, match = match, category = "Mission and data")
  list(title = "Glossary", categories = list("Mission and data"), number_allow = list(), terms = list(
    t("sector", "Sector", "One stretch of sky that the mission watches before it turns to the next."),
    t("orbit", "Orbit", "One trip of the spacecraft around the Earth."),
    t("cadence", "Cadence", "The time between two measurements of a star."),
    t("btjd", "BTJD", "The day count the light curves use, with a fixed number taken off.", match = "BTJD"),
    t("median", "Median", "The middle value of a list ordered from smallest to largest."),
    t("light-curve", "Light curve", "A star's brightness measured over time.", match = "light curve"),
    t("julian-date", "Julian date", "A running count of days used by astronomers.", match = "Julian date"),
    t("mast", "MAST", "The archive the data are downloaded from.", match = "MAST"),
    t("flux", "Flux", "The amount of light received.")))
}

# The FAQ links sector, orbit, cadence, btjd, median, light-curve and julian-date; it does not link mast or flux.
quiz_fix_faq <- function() {
  list(title = "FAQ", questions = list(
    list(id = "sector-length", question = "How long is a sector", answer = "A [sector](#term-sector) has [orbits](#term-orbit); the [median](#term-median) is used."),
    list(id = "sectors-so-far", question = "How many sectors are done", answer = "Counted per [sector](#term-sector)."),
    list(id = "time-system", question = "What is BTJD", answer = "[BTJD](#term-btjd) is a [Julian date](#term-julian-date) with a number taken off."),
    list(id = "light-curve-size", question = "How many points", answer = "Each [light curve](#term-light-curve) has points."),
    list(id = "cadence", question = "How often is each star measured", answer = "The [cadence](#term-cadence) depends on the sector."),
    list(id = "gaps", question = "Where are the gaps", answer = "A break in the data is a gap.")))
}

quiz_fix_words <- function() {
  list(
    title = "Quiz", intro = "Answer each question, then read why. Your answers stay in this page.",
    templates = list(
      list(id = "sectors-completed", format = "mc_number", faq_entry = "sectors-so-far", glossary_terms = list("sector", "orbit"),
           source = list(scalar = "sectors_completed"), distractor_rule = "int_offsets",
           stem = "As of {{as_of}}, how many {{term:sector|sectors}} had the mission completed?",
           explanation = "The table, dated {{as_of}}, lists {{correct}} completed {{term:sector|sectors}}. A sector counts as completed when its last {{term:orbit|orbit}} has ended."),
      list(id = "sectors-listed", format = "mc_number", faq_entry = "sectors-so-far", glossary_terms = list("sector"),
           source = list(scalar = "sectors_listed"), distractor_rule = "int_offsets",
           stem = "As of {{as_of}}, how many {{term:sector|sectors}} does the table list in all?",
           explanation = "The table, dated {{as_of}}, lists {{correct}} {{term:sector|sectors}}."),
      list(id = "cadence-held", format = "mc_number", faq_entry = "cadence", glossary_terms = list("cadence", "light-curve", "sector"),
           source = list(table = "cadence", column = "held_step_s", key = "sector"), distractor_rule = "scales",
           stem = "What {{term:cadence|cadence}}, in {{unit}}, does the pipeline find in the held {{term:light-curve|light curves}} of {{term:sector|sector}} {{sector}}?",
           explanation = "The held {{term:light-curve|light curves}} of {{term:sector|sector}} {{sector}} are measured every {{correct}} {{unit}}."),
      list(id = "points-median", format = "mc_number", faq_entry = "light-curve-size", glossary_terms = list("median", "light-curve", "sector"),
           source = list(table = "held_points", column = "median", key = "sector"), distractor_rule = "scales",
           stem = "What is the {{term:median|median}} number of points in a held {{term:light-curve|light curve}} of {{term:sector|sector}} {{sector}}?",
           explanation = "The {{term:median|median}} is {{correct}} points per {{term:light-curve|light curve}} in {{term:sector|sector}} {{sector}}."),
      list(id = "gap-longest", format = "mc_number", faq_entry = "gaps", glossary_terms = list("sector"),
           source = list(table = "gaps", column = "length_d", key = "sector", aggregate = "max"), distractor_rule = "scales",
           stem = "Among the held stars of {{term:sector|sector}} {{sector}}, how long, in {{unit}}, is the longest gap in the data?",
           explanation = "The longest gap in the held data of {{term:sector|sector}} {{sector}} is {{correct}} {{unit}}."),
      list(id = "btjd-zero-date", format = "mc_number", faq_entry = "time-system", glossary_terms = list("btjd", "julian-date"),
           source = list(scalar = "btjd_offset_date"), distractor_rule = "date_offsets_d",
           stem = "On which calendar date is {{term:btjd|BTJD}} zero?",
           explanation = "{{term:btjd|BTJD}} zero is the {{term:julian-date|Julian date}} that falls on {{correct}}."),
      list(id = "term-describe", format = "mc_term", glossary_terms = list(), source = list(glossary = "faq_linked"), distractor_rule = "other_terms",
           stem = "Which description fits {{subject}}?", explanation = "The glossary describes {{subject}} as the first option says."),
      list(id = "pair-length", format = "pair_larger", faq_entry = "sector-length", glossary_terms = list("sector"),
           source = list(table = "sectors", column = "length_d", key = "sector"), distractor_rule = "none",
           stem = "Which of these two completed {{term:sector|sectors}} was longer: sector {{sector_a}} or sector {{sector_b}}?",
           explanation = "{{term:sector|Sector}} {{sector_a}} lasted {{value_a}} {{unit}} and sector {{sector_b}} lasted {{value_b}} {{unit}}.")))
}

# Writes a small project (faq/values.json, faq/faq.yml, glossary/terms.yml, quiz/quiz.yml) under `root` and returns its paths.
quiz_fix_project <- function(root = withr::local_tempdir(.local_envir = parent.frame()), values = quiz_fix_values(),
                             words = quiz_fix_words(), glossary = quiz_fix_glossary(), faq = quiz_fix_faq()) {
  for (d in c("faq", "glossary", "quiz")) dir.create(file.path(root, d), recursive = TRUE, showWarnings = FALSE)
  faq_write_text(file.path(root, "faq", "values.json"), faq_values_json(values, "fixture"))
  yaml::write_yaml(faq, file.path(root, "faq", "faq.yml"))
  yaml::write_yaml(glossary, file.path(root, "glossary", "terms.yml"))
  yaml::write_yaml(words, file.path(root, "quiz", "quiz.yml"))
  list(root = root, values = file.path(root, "faq", "values.json"), glossary = file.path(root, "glossary", "terms.yml"),
       words = c(file.path(root, "quiz", "quiz.yml"), file.path(root, "faq", "faq.yml")))
}

quiz_fix_cfg <- function(...) utils::modifyList(stage_cfg(CONFIG, CONFIG_STAGES$quiz), list(...))

quiz_fix_bank <- function(p, cfg = quiz_fix_cfg()) quiz_build_bank(p$values, p$glossary, p$words, cfg)

quiz_text <- function(segments) {
  paste(vapply(segments, function(s) if (!is.null(s$text)) s$text else if (!is.null(s$faq)) paste0("<faq:", s$faq, ">") else "", character(1)), collapse = "")
}

quiz_by_id <- function(bank) stats::setNames(bank$questions, vapply(bank$questions, function(q) q$id, character(1)))
