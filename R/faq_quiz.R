# The quiz on the FAQ facts (plans/0035-faq-quiz.md). Every number, option and distractor is looked up in faq/values.json and formatted by
# the FAQ's own formatter (faq_cell_text(), faq_fmt()); the words are templates in quiz/quiz.yml; every rule (option count, scales,
# offsets, windows, caps, seed) is read from cfg, the settings list of the quiz stage (config.R). Nothing is drawn from the caller's
# random stream: each question has its own local stream (withr::with_seed) seeded from the config seed and the question's id.
QUIZ_YML_PATH <- "quiz/quiz.yml"
QUIZ_JSON_PATH <- "quiz/quiz.json"
QUIZ_PAGE_PATH <- "dashboard/_quiz.md"
QUIZ_FORMATS <- c("mc_number", "mc_term", "pair_larger")
# distractor rule (the key a template names) -> the setting it reads (NA: no setting)
QUIZ_RULES <- c(int_offsets = "quiz_int_offsets", scales = "quiz_scale_factors", date_offsets_d = "quiz_date_offsets_d",
                other_terms = NA_character_, none = NA_character_)
QUIZ_TOKEN_RE <- "\\{\\{(term:[a-z0-9-]+(?:\\|[^}]*)?|[a-z_]+)\\}\\}"
QUIZ_ROUND_ID <- "round"
QUIZ_PAIR <- c("a", "b") # the two options of a pair question
QUIZ_EXIT <- c(ok = 0L, stale = 1L, indeterminate = 3L) # exit code of the check: never 0 when it could not decide
QUIZ_ESCAPES <- c("<" = "\\u003c", ">" = "\\u003e", "&" = "\\u0026", " " = "\\u2028", " " = "\\u2029")

# ---- reading and checking the inputs -----------------------------------------------------------------------------------------
quiz_table_df <- function(tab) {
  cols <- vapply(tab$columns, function(cl) cl$id, character(1))
  rows <- lapply(tab$rows, function(r) {
    x <- lapply(cols, function(cn) if (is.null(r[[cn]])) NA else r[[cn]])
    names(x) <- cols
    as.data.frame(x, stringsAsFactors = FALSE, check.names = FALSE)
  })
  if (length(rows) == 0L) {
    return(stats::setNames(data.frame(matrix(nrow = 0L, ncol = length(cols))), cols))
  }
  do.call(rbind, rows)
}

# The rows a question may read: a table with a state column holds in-progress and scheduled rows too (and a truncated one), and
# none of them is an answer or a distractor.
quiz_rows <- function(values, table) {
  df <- quiz_table_df(values$tables[[table]])
  if ("state" %in% names(df)) {
    df <- df[!is.na(df$state) & df$state == "completed", , drop = FALSE]
  }
  df
}

quiz_col <- function(values, table, column) Filter(function(cl) identical(cl$id, column), values$tables[[table]]$columns)[[1L]]

quiz_decimals <- function(values, table, column) {
  d <- quiz_col(values, table, column)$decimals
  if (is.null(d)) NA_integer_ else d
}

quiz_tokens <- function(text) regmatches(text, gregexpr(QUIZ_TOKEN_RE, text, perl = TRUE))[[1L]]

quiz_template_terms <- function(tpl) {
  tk <- quiz_tokens(paste(tpl$stem, tpl$explanation))
  unique(sub("\\|.*$", "", sub("^\\{\\{term:", "", tk[grepl("^\\{\\{term:", tk)])))
}

quiz_linked_terms <- function(faq) {
  out <- list()
  for (q in faq$questions) {
    ids <- sub("^\\]\\(#term-(.*)\\)$", "\\1", regmatches(q$answer, gregexpr("\\]\\(#term-[a-z0-9-]+\\)", q$answer))[[1L]])
    for (id in ids) if (is.null(out[[id]])) out[[id]] <- q$id
  }
  out
}

# list(status, reason, values, glossary, words, faq, templates). status is "ok" or "INDETERMINATE" (the values hold no rows at all: a
# bank must not be built from nothing). A template that names an id, column or scalar that does not exist stops with the name.
quiz_read_inputs <- function(values_path, glossary_path, words_paths) {
  for (p in c(values_path, glossary_path, words_paths)) {
    if (!file.exists(p)) cli::cli_abort("The quiz input {.file {p}} is missing.")
  }
  values <- faq_read_values(values_path)
  glossary <- yaml::read_yaml(glossary_path)
  words <- yaml::read_yaml(words_paths[1L])
  faq <- faq_read_yml(utils::tail(words_paths, 1L)) # the words are c(quiz.yml, faq.yml)
  out <- list(status = "ok", reason = NA_character_, values = values, glossary = glossary, words = words, faq = faq,
              templates = words$templates)
  if (length(glossary$terms) == 0L) {
    cli::cli_abort("{.file {glossary_path}} has no terms.")
  }
  if (length(words$templates) == 0L) {
    cli::cli_abort("{.file {words_paths[1L]}} has no templates.")
  }
  n_rows <- sum(vapply(values$tables, function(t) length(t$rows), integer(1)))
  if (n_rows == 0L) {
    out$status <- "INDETERMINATE"
    out$reason <- "faq/values.json has no rows in any table, so no question can be made"
    return(out)
  }
  faq_ids <- vapply(faq$questions, function(q) as.character(q$id), character(1))
  term_ids <- vapply(glossary$terms, function(t) as.character(t$id), character(1))
  ids <- vapply(words$templates, function(t) as.character(t$id), character(1))
  if (anyDuplicated(ids) > 0L) cli::cli_abort("Template id {.val {ids[duplicated(ids)]}} is used more than once.")
  for (tpl in words$templates) {
    who <- tpl$id
    if (!isTRUE(tpl$format %in% QUIZ_FORMATS)) cli::cli_abort("Template {.val {who}}: the format {.val {tpl$format}} is not one of {QUIZ_FORMATS}.")
    if (!isTRUE(tpl$distractor_rule %in% names(QUIZ_RULES))) cli::cli_abort("Template {.val {who}}: the distractor rule {.val {tpl$distractor_rule}} is not one of {names(QUIZ_RULES)}.")
    if (!identical(tpl$format, "mc_term") && !isTRUE(tpl$faq_entry %in% faq_ids)) {
      cli::cli_abort("Template {.val {who}} names the faq entry {.val {tpl$faq_entry}}, which is not in faq/faq.yml.")
    }
    for (g in unlist(tpl$glossary_terms)) {
      if (!g %in% term_ids) cli::cli_abort("Template {.val {who}} names the glossary term {.val {g}}, which is not in the glossary.")
    }
    for (g in setdiff(quiz_template_terms(tpl), unlist(tpl$glossary_terms))) {
      if (!identical(tpl$format, "mc_term")) cli::cli_abort("Template {.val {who}} uses the term {.val {g}} but does not list it in glossary_terms.")
    }
    src <- tpl$source
    if (!is.null(src$scalar) && !src$scalar %in% names(values$scalars)) {
      cli::cli_abort("Template {.val {who}} reads the scalar {.val {src$scalar}}, which is not in faq/values.json.")
    }
    if (!is.null(src$table)) {
      if (!src$table %in% names(values$tables)) cli::cli_abort("Template {.val {who}} reads the table {.val {src$table}}, which is not in faq/values.json.")
      have <- vapply(values$tables[[src$table]]$columns, function(cl) cl$id, character(1))
      for (cn in c(src$column, src$key)) {
        if (!cn %in% have) cli::cli_abort("Template {.val {who}} reads the column {.val {cn}} of {.val {src$table}}, which is not in faq/values.json.")
      }
    }
  }
  out
}

# ---- hashes and seeds -----------------------------------------------------------------------------------------------------------
quiz_sha256_text <- function(text) {
  f <- tempfile()
  on.exit(unlink(f))
  writeBin(charToRaw(enc2utf8(text)), f)
  file_sha256(f)
}

# The part of faq/values.json the templates read (and nothing else): the scalars, and the columns and rows of the tables. A rebuild
# that changes only orbit_fetched or commit_at_rebuild leaves it, and so its hash, as it was.
quiz_values_subdoc <- function(values, templates) {
  scal <- unique(unlist(lapply(templates, function(t) t$source$scalar)))
  tabs <- unique(unlist(lapply(templates, function(t) t$source$table)))
  sub_t <- lapply(stats::setNames(tabs, tabs), function(tb) {
    use <- unique(unlist(lapply(Filter(function(t) identical(t$source$table, tb), templates), function(t) c(t$source$key, t$source$column))))
    use <- unique(c(use, intersect("state", vapply(values$tables[[tb]]$columns, function(cl) cl$id, character(1)))))
    list(as_of = values$tables[[tb]]$as_of,
         columns = Filter(function(cl) cl$id %in% use, values$tables[[tb]]$columns),
         rows = lapply(values$tables[[tb]]$rows, function(r) r[use]))
  })
  list(scalars = lapply(stats::setNames(scal, scal), function(k) values$scalars[[k]][c("value", "shown", "unit", "as_of")]), tables = sub_t)
}

quiz_json_text <- function(x) {
  paste0(as.character(jsonlite::toJSON(x, auto_unbox = TRUE, pretty = TRUE, na = "null", null = "null", digits = NA)), "\n")
}

quiz_seed_for <- function(seed, label) {
  u <- utf8ToInt(label)
  as.integer((seed + sum(u * seq_along(u))) %% .Machine$integer.max)
}

quiz_local <- function(seed, label, code) {
  withr::with_seed(quiz_seed_for(seed, label), code, .rng_kind = "Mersenne-Twister", .rng_normal_kind = "Inversion", .rng_sample_kind = "Rejection")
}

# ---- text: placeholders, segments -----------------------------------------------------------------------------------------------
# A string with {{name}} values, {{term:id}} or {{term:id|text}} glossary references and {{subject}} (the term a question is about)
# as segments: list(text = ) and list(term = , text = ). `vars` is list(name = list(text, prov)); a value with a provenance is
# recorded in `numbers`.
quiz_fill <- function(text, vars, term_names, who) {
  tokens <- quiz_tokens(text)
  pieces <- regmatches(text, gregexpr(QUIZ_TOKEN_RE, text, perl = TRUE), invert = TRUE)[[1L]]
  segs <- list()
  numbers <- list()
  for (i in seq_along(pieces)) {
    if (nzchar(pieces[i])) segs[[length(segs) + 1L]] <- list(text = pieces[i])
    if (i > length(tokens)) next
    inner <- sub("^\\{\\{(.*)\\}\\}$", "\\1", tokens[i])
    if (startsWith(inner, "term:")) {
      spec <- sub("^term:", "", inner)
      id <- sub("\\|.*$", "", spec)
      label <- if (grepl("|", spec, fixed = TRUE)) sub("^[^|]*\\|", "", spec) else term_names[[id]]
      segs[[length(segs) + 1L]] <- list(term = id, text = label)
    } else if (identical(inner, "subject") && !is.null(vars$subject)) {
      segs[[length(segs) + 1L]] <- vars$subject
    } else {
      v <- vars[[inner]]
      if (is.null(v)) cli::cli_abort("Template {.val {who}}: the placeholder {.val {inner}} has no value for this question.")
      segs[[length(segs) + 1L]] <- list(text = v$text)
      if (!is.null(v$prov)) numbers[[length(numbers) + 1L]] <- list(placeholder = inner, shown = v$text, provenance = v$prov)
    }
  }
  merged <- list()
  for (s in segs) {
    n <- length(merged)
    if (n > 0L && !is.null(s$text) && is.null(s$term) && !is.null(merged[[n]]$text) && is.null(merged[[n]]$term)) {
      merged[[n]]$text <- paste0(merged[[n]]$text, s$text)
    } else {
      merged[[n + 1L]] <- s
    }
  }
  list(segments = merged, numbers = numbers)
}

quiz_segments_md <- function(segs) {
  paste(vapply(segs, function(s) if (!is.null(s$term)) paste0("[", s$text, "](#term-", s$term, ")") else if (!is.null(s$text)) s$text else "", character(1)), collapse = "")
}

# ---- options ---------------------------------------------------------------------------------------------------------------------
# Distractors for a number or a date. `neighbours` are the same quantity of other rows (real values, preferred); the rule's setting
# supplies the rest. A candidate is refused when it shows as the truth or as an option already taken, when it is negative while the
# truth is not, or when it is within cfg$quiz_min_distractor_gap (a share of the larger) of an option already taken.
# Returns list(ok, reason, options, scaled) where options are list(shown, num, prov) of the distractors.
quiz_distractors <- function(truth, truth_shown, kind, decimals, neighbours, rule, cfg, prov, seed, label) {
  need <- cfg$quiz_n_options - 1L # the truth is one of the options
  quiz_local(seed, label, {
    cands <- list()
    rule_prov <- function(extra) c(list(kind = "rule", rule = rule, from = prov, from_shown = truth_shown), extra)
    if (length(neighbours) > 0L) {
      for (i in sample.int(length(neighbours))) {
        n <- neighbours[[i]]
        cands[[length(cands) + 1L]] <- list(shown = faq_cell_text(n$num, decimals), num = n$num, prov = n$prov, scaled = FALSE)
      }
    }
    setting <- QUIZ_RULES[[rule]]
    steps <- if (is.na(setting)) numeric() else cfg[[setting]]
    for (i in sample.int(length(steps))) {
      st <- steps[i]
      if (identical(rule, "scales")) {
        num <- round(truth * st, if (is.na(decimals)) 0L else decimals)
        cands[[length(cands) + 1L]] <- list(shown = faq_cell_text(num, decimals), num = num, prov = rule_prov(list(factor = st)), scaled = TRUE)
      } else if (identical(rule, "int_offsets")) {
        num <- truth + st
        cands[[length(cands) + 1L]] <- list(shown = faq_cell_text(num, decimals), num = num, prov = rule_prov(list(offset = st)), scaled = FALSE)
      } else if (identical(rule, "date_offsets_d")) {
        d <- as.Date(truth) + st
        cands[[length(cands) + 1L]] <- list(shown = format(d, FAQ_DATE_FORMAT), num = NA_real_, prov = rule_prov(list(offset_d = st)), scaled = FALSE)
      }
    }
    taken <- list()
    nums <- if (identical(kind, "date")) numeric() else truth
    shown_taken <- truth_shown
    for (cd in cands) {
      if (length(taken) >= need) break
      if (cd$shown %in% shown_taken) next
      if (!identical(kind, "date")) {
        if (truth >= 0 && cd$num < 0) next
        if (any(abs(cd$num - nums) / pmax(abs(cd$num), abs(nums), 1) <= cfg$quiz_min_distractor_gap)) next
        nums <- c(nums, cd$num)
      }
      shown_taken <- c(shown_taken, cd$shown)
      taken[[length(taken) + 1L]] <- cd
    }
    if (length(taken) < need) {
      return(list(ok = FALSE, reason = sprintf("only %d distinct options could be made and %d are needed (rule %s)", length(taken) + length(truth_shown), cfg$quiz_n_options, rule)))
    }
    list(ok = TRUE, options = taken, scaled = any(vapply(taken, function(x) isTRUE(x$scaled), logical(1))))
  })
}

# Options in the seeded order, lettered.
quiz_order_options <- function(opts, seed, label) {
  ord <- quiz_local(seed, paste0(label, "/order"), sample.int(length(opts)))
  opts <- opts[ord]
  for (i in seq_along(opts)) opts[[i]]$id <- letters[i]
  lapply(opts, function(o) o[c("id", "shown", "correct", "provenance")])
}

# ---- one family at a time ------------------------------------------------------------------------------------------------------------
quiz_pair_pool <- function(values, column, cfg, table = "sectors", key = "sector") {
  df <- quiz_rows(values, table)
  df <- df[!is.na(df[[column]]), , drop = FALSE]
  empty <- data.frame(a = numeric(), b = numeric(), larger = numeric(), smaller = numeric())
  if (nrow(df) < length(QUIZ_PAIR)) {
    return(empty)
  }
  idx <- utils::combn(nrow(df), length(QUIZ_PAIR)) # a < b in row order, so no pair appears twice, mirrored
  last <- length(QUIZ_PAIR)
  out <- data.frame(a = df[[key]][idx[1L, ]], b = df[[key]][idx[last, ]], va = df[[column]][idx[1L, ]], vb = df[[column]][idx[last, ]])
  out$larger <- pmax(out$va, out$vb)
  out$smaller <- pmin(out$va, out$vb)
  ratio <- out$larger / out$smaller
  keep <- out$va != out$vb & ratio >= cfg$quiz_pair_ratio_min & ratio <= cfg$quiz_pair_ratio_max
  out[keep, , drop = FALSE]
}

# A finished question: the stem and explanation filled from `vars`, the explanation ending in the FAQ reference.
quiz_assemble <- function(tpl, id, vars, options, faq_entry, term_names) {
  s <- quiz_fill(tpl$stem, vars, term_names, tpl$id)
  e <- quiz_fill(tpl$explanation, vars, term_names, tpl$id)
  expl <- c(e$segments, list(list(faq = faq_entry)))
  terms <- unique(unlist(lapply(c(s$segments, e$segments), function(x) x$term)))
  list(id = id, template = tpl$id, format = tpl$format, stem = s$segments, explanation = expl, options = options,
       faq_entry = faq_entry, glossary_terms = as.list(terms), n_options = length(options), numbers = c(s$numbers, e$numbers))
}

quiz_family <- function(tpl) {
  list(format = tpl$format, asked = 0L, skipped = 0L, status = "ok", reason = "", fallback_scales = 0L, pool = NA_integer_)
}

quiz_family_close <- function(fam, qs, skips) {
  fam$asked <- length(qs)
  fam$skipped <- length(skips)
  if (length(qs) == 0L) {
    fam$status <- "INDETERMINATE"
    fam$reason <- if (length(skips) > 0L) skips[1L] else "no question could be made from the values"
  } else if (length(skips) > 0L) {
    fam$reason <- paste(length(skips), "skipped, the first:", skips[1L])
  }
  list(questions = qs, family = fam)
}

quiz_as_of_text <- function(x) if (is.null(x) || is.na(x)) NA_character_ else format(as.Date(x), FAQ_DATE_FORMAT)

# mc_number: a scalar, or a column of a table (a row for each key, or the largest value for each key).
quiz_mc_number <- function(tpl, inputs, cfg) {
  src <- tpl$source
  values <- inputs$values
  fam <- quiz_family(tpl)
  skips <- character()
  uses_as_of <- grepl("{{as_of}}", paste(tpl$stem, tpl$explanation), fixed = TRUE)
  rule <- tpl$distractor_rule
  items <- list()
  if (!is.null(src$scalar)) {
    s <- values$scalars[[src$scalar]]
    kind <- if (identical(rule, "date_offsets_d")) "date" else "number"
    items[[1L]] <- list(id = tpl$id, key = NULL, truth = if (identical(kind, "date")) s$value else as.numeric(s$value), shown = faq_scalar_text(list(shown = s$shown)),
                        decimals = if (identical(kind, "date")) NA_integer_ else 0L, unit = if (is.null(s$unit)) "" else s$unit,
                        as_of = quiz_as_of_text(s$as_of), prov = list(kind = "scalar", key = src$scalar), kind = kind, neighbours = list(),
                        as_of_prov = list(kind = "scalar_as_of", key = src$scalar))
  } else {
    df <- quiz_rows(values, src$table)
    dec <- quiz_decimals(values, src$table, src$column)
    unit <- quiz_col(values, src$table, src$column)$unit
    key_dec <- quiz_decimals(values, src$table, src$key)
    shown_df <- df[!is.na(df[[src$column]]), , drop = FALSE]
    for (k in setdiff(unique(df[[src$key]]), unique(shown_df[[src$key]]))) {
      skips <- c(skips, paste0(tpl$id, ": no value for ", src$key, " ", k, " (not available)"))
    }
    if (!is.null(src$aggregate)) {
      if (!identical(src$aggregate, "max")) cli::cli_abort("Template {.val {tpl$id}}: the aggregate {.val {src$aggregate}} is not known (only max).")
      keys <- unique(shown_df[[src$key]])
      vals <- vapply(keys, function(k) max(shown_df[[src$column]][shown_df[[src$key]] == k]), numeric(1))
    } else {
      keys <- shown_df[[src$key]]
      vals <- shown_df[[src$column]]
      if (anyDuplicated(keys) > 0L) cli::cli_abort("Template {.val {tpl$id}}: {.field {src$key}} is not unique in {.val {src$table}}; name an aggregate.")
    }
    cell_prov <- function(k) c(list(kind = "cell", table = src$table, key_column = src$key, key = k, column = src$column),
                               if (is.null(src$aggregate)) NULL else list(aggregate = src$aggregate))
    for (i in seq_along(keys)) {
      neigh <- lapply(setdiff(seq_along(keys), i), function(j) list(num = vals[j], prov = cell_prov(keys[j])))
      items[[length(items) + 1L]] <- list(id = paste(tpl$id, faq_cell_text(keys[i], key_dec), sep = "-"), key = keys[i], key_text = faq_cell_text(keys[i], key_dec),
                                          key_prov = list(kind = "cell", table = src$table, key_column = src$key, key = keys[i], column = src$key),
                                          truth = vals[i], shown = faq_cell_text(vals[i], dec), decimals = dec, unit = if (is.null(unit)) "" else unit,
                                          as_of = quiz_as_of_text(values$tables[[src$table]]$as_of), prov = cell_prov(keys[i]), kind = "number", neighbours = neigh,
                                          as_of_prov = list(kind = "table_as_of", table = src$table))
    }
  }
  qs <- list()
  for (it in items) {
    if (uses_as_of && is.na(it$as_of)) {
      skips <- c(skips, paste0(it$id, ": the value has no as-of date, so no question about it is asked"))
      next
    }
    d <- quiz_distractors(it$truth, it$shown, it$kind, it$decimals, it$neighbours, rule, cfg, it$prov, cfg$quiz_seed, it$id)
    if (!isTRUE(d$ok)) {
      skips <- c(skips, paste0(it$id, ": too few distinct options: ", d$reason))
      next
    }
    opts <- c(list(list(shown = it$shown, correct = TRUE, provenance = it$prov)),
              lapply(d$options, function(o) list(shown = o$shown, correct = FALSE, provenance = o$prov)))
    vars <- list(correct = list(text = it$shown, prov = it$prov), unit = list(text = it$unit))
    if (!is.na(it$as_of)) vars$as_of <- list(text = it$as_of, prov = it$as_of_prov)
    if (!is.null(it$key)) vars[[src$key]] <- list(text = it$key_text, prov = it$key_prov)
    if (isTRUE(d$scaled) && identical(rule, "scales")) fam$fallback_scales <- fam$fallback_scales + 1L
    qs[[length(qs) + 1L]] <- quiz_assemble(tpl, it$id, vars, quiz_order_options(opts, cfg$quiz_seed, it$id), tpl$faq_entry, inputs$term_names)
  }
  quiz_family_close(fam, qs, skips)
}

# pair_larger: which of two completed sectors has the larger value; pairs come from quiz_pair_pool(), at most
# cfg$quiz_max_uses_per_item times each item, in the seeded order.
quiz_pair_questions <- function(tpl, inputs, cfg) {
  src <- tpl$source
  values <- inputs$values
  fam <- quiz_family(tpl)
  pool <- quiz_pair_pool(values, src$column, cfg, src$table, src$key)
  fam$pool <- nrow(pool)
  if (nrow(pool) == 0L) {
    return(quiz_family_close(fam, list(), "no pair of completed sectors has values inside the ratio window, so no pair question is asked"))
  }
  dec <- quiz_decimals(values, src$table, src$column)
  key_dec <- quiz_decimals(values, src$table, src$key)
  header <- quiz_col(values, src$table, src$key)$header
  unit <- quiz_col(values, src$table, src$column)$unit
  order <- quiz_local(cfg$quiz_seed, paste0(tpl$id, "/pool"), sample.int(nrow(pool)))
  used <- list()
  qs <- list()
  for (i in order) {
    p <- pool[i, ]
    ka <- faq_cell_text(p$a, key_dec)
    kb <- faq_cell_text(p$b, key_dec)
    if (isTRUE(used[[ka]] >= cfg$quiz_max_uses_per_item) || isTRUE(used[[kb]] >= cfg$quiz_max_uses_per_item)) next
    used[[ka]] <- if (is.null(used[[ka]])) 1L else used[[ka]] + 1L
    used[[kb]] <- if (is.null(used[[kb]])) 1L else used[[kb]] + 1L
    cell <- function(k) list(kind = "cell", table = src$table, key_column = src$key, key = k, column = src$column)
    id <- paste(tpl$id, ka, kb, sep = "-")
    opts <- list(list(shown = paste(header, ka), correct = p$va > p$vb, provenance = cell(p$a)),
                 list(shown = paste(header, kb), correct = p$vb > p$va, provenance = cell(p$b)))
    vars <- list(unit = list(text = unit), value_a = list(text = faq_cell_text(p$va, dec), prov = cell(p$a)), value_b = list(text = faq_cell_text(p$vb, dec), prov = cell(p$b)))
    vars[[paste0(src$key, "_a")]] <- list(text = ka, prov = list(kind = "cell", table = src$table, key_column = src$key, key = p$a, column = src$key))
    vars[[paste0(src$key, "_b")]] <- list(text = kb, prov = list(kind = "cell", table = src$table, key_column = src$key, key = p$b, column = src$key))
    qs[[length(qs) + 1L]] <- quiz_assemble(tpl, id, vars, quiz_order_options(opts, cfg$quiz_seed, id), tpl$faq_entry, inputs$term_names)
  }
  quiz_family_close(fam, qs, character())
}

# mc_term: which description fits a term the FAQ links; the right one is the term's own short, the others are the shorts of other
# linked terms.
quiz_term_questions <- function(tpl, inputs, cfg) {
  fam <- quiz_family(tpl)
  linked <- quiz_linked_terms(inputs$faq)
  shorts <- inputs$term_shorts
  ids <- sort(intersect(names(linked), names(shorts)[nzchar(shorts)]))
  fam$pool <- length(ids)
  if (length(ids) < cfg$quiz_n_options) {
    return(quiz_family_close(fam, list(), "the FAQ links too few glossary terms to make a question with the option count of the settings"))
  }
  qs <- list()
  skips <- character()
  for (id in ids) {
    qid <- paste(tpl$id, id, sep = "-")
    others <- setdiff(ids, id)
    others <- others[shorts[others] != shorts[[id]]]
    pick <- others[quiz_local(cfg$quiz_seed, qid, sample.int(length(others)))]
    pick <- pick[!duplicated(shorts[pick])]
    need <- cfg$quiz_n_options - 1L
    if (length(pick) < need) {
      skips <- c(skips, paste0(qid, ": too few distinct descriptions"))
      next
    }
    opts <- c(list(list(shown = shorts[[id]], correct = TRUE, provenance = list(kind = "term", id = id))),
              lapply(pick[seq_len(need)], function(o) list(shown = shorts[[o]], correct = FALSE, provenance = list(kind = "term", id = o))))
    vars <- list(subject = list(term = id, text = inputs$term_names[[id]]))
    qs[[length(qs) + 1L]] <- quiz_assemble(tpl, qid, vars, quiz_order_options(opts, cfg$quiz_seed, qid), linked[[id]], inputs$term_names)
  }
  quiz_family_close(fam, qs, skips)
}

# One seeded round: the questions of each template in turn (so the formats mix), in a seeded order.
quiz_round <- function(questions, cfg) {
  by <- split(seq_along(questions), vapply(questions, function(q) q$template, character(1)))
  by <- lapply(names(by), function(n) by[[n]][quiz_local(cfg$quiz_seed, paste0("round/", n), sample.int(length(by[[n]])))])
  # the dealing order takes the first template of each format before any format's second, so a short round still holds every format
  fmt <- vapply(names(split(seq_along(questions), vapply(questions, function(q) q$template, character(1)))),
                function(n) questions[[which(vapply(questions, function(q) identical(q$template, n), logical(1)))[1L]]]$format, character(1))
  by <- by[order(stats::ave(seq_along(by), fmt, FUN = seq_along), match(fmt, unique(fmt)))]
  picked <- integer()
  for (depth in seq_len(max(lengths(by)))) {
    for (g in by) if (length(g) >= depth) picked <- c(picked, g[depth])
  }
  picked <- utils::head(picked, cfg$quiz_questions_per_round)
  picked <- picked[quiz_local(cfg$quiz_seed, "round/order", sample.int(length(picked)))]
  vapply(questions[picked], function(q) q$id, character(1))
}

# ---- the bank --------------------------------------------------------------------------------------------------------------------
quiz_build_bank <- function(values_path, glossary_path, words_paths, cfg) {
  inputs <- quiz_read_inputs(values_path, glossary_path, words_paths)
  if (!identical(inputs$status, "ok")) {
    cli::cli_abort(c("x" = "INDETERMINATE: no quiz is built from nothing.", "i" = "{inputs$reason}"))
  }
  gl <- inputs$glossary$terms
  ids <- vapply(gl, function(t) as.character(t$id), character(1))
  inputs$term_names <- stats::setNames(lapply(gl, function(t) as.character(t$term)), ids)
  inputs$term_shorts <- stats::setNames(vapply(gl, function(t) if (is.null(t$short)) "" else as.character(t$short), character(1)), ids)
  res <- lapply(inputs$templates, function(tpl) {
    switch(tpl$format, mc_number = quiz_mc_number(tpl, inputs, cfg), mc_term = quiz_term_questions(tpl, inputs, cfg),
           pair_larger = quiz_pair_questions(tpl, inputs, cfg))
  })
  questions <- unlist(lapply(res, function(r) r$questions), recursive = FALSE)
  if (is.null(questions)) questions <- list()
  families <- stats::setNames(lapply(res, function(r) r$family), vapply(inputs$templates, function(t) as.character(t$id), character(1)))
  if (length(questions) == 0L) {
    cli::cli_abort(c("x" = "INDETERMINATE: no template gave a question.", "i" = "{vapply(families, function(f) f$reason, character(1))}"))
  }
  used_terms <- unique(unlist(lapply(questions, function(q) c(unlist(q$glossary_terms), unlist(lapply(q$options, function(o) if (identical(o$provenance$kind, "term")) o$provenance$id))))))
  used_faq <- unique(vapply(questions, function(q) q$faq_entry, character(1)))
  faq_q <- stats::setNames(lapply(used_faq, function(i) Filter(function(q) identical(q$id, i), inputs$faq$questions)[[1L]]$question), used_faq)
  term_info <- stats::setNames(lapply(used_terms, function(i) list(term = inputs$term_names[[i]], short = inputs$term_shorts[[i]])), used_terms)
  bank <- list(schema = 1L, seed = cfg$quiz_seed, title = inputs$words$title, intro = inputs$words$intro,
       provenance = list(values_sha256 = quiz_sha256_text(quiz_json_text(quiz_values_subdoc(inputs$values, inputs$templates))),
                         words_sha256 = file_sha256(words_paths[1L])),
       faq_questions = faq_q, terms = term_info,
       rounds = list(list(id = QUIZ_ROUND_ID, questions = as.list(quiz_round(questions, cfg)))),
       questions = questions, families = families)
  problems <- quiz_bank_problems(bank, inputs$glossary, inputs$faq)
  if (length(problems) > 0L) {
    cli::cli_abort(c("x" = "The quiz has {length(problems)} problem{?s}.", stats::setNames(problems, rep("i", length(problems)))))
  }
  bank
}

# Problems of a finished bank (empty = fine): an explanation with no FAQ reference or no glossary reference, a reference to an id that is
# not there, the first use of a glossary term in a stem or an explanation that is not a link, and an address anywhere in the data (links
# are ids; the page makes the address, per build).
quiz_bank_problems <- function(bank, glossary, faq) {
  p <- character()
  faq_ids <- vapply(faq$questions, function(q) as.character(q$id), character(1))
  term_ids <- vapply(glossary$terms, function(t) as.character(t$id), character(1))
  for (q in bank$questions) {
    refs <- Filter(function(s) !is.null(s$faq), q$explanation)
    if (length(refs) == 0L) p <- c(p, paste0(q$id, ": the explanation has no reference to a FAQ entry"))
    for (r in refs) {
      if (!r$faq %in% faq_ids) p <- c(p, paste0(q$id, ": the FAQ reference '", r$faq, "' is not in faq/faq.yml"))
      if (is.null(bank$faq_questions[[r$faq]])) p <- c(p, paste0(q$id, ": the FAQ reference '", r$faq, "' has no question text in the data"))
    }
    ex_terms <- unlist(lapply(q$explanation, function(s) s$term))
    if (length(ex_terms) == 0L) p <- c(p, paste0(q$id, ": the explanation has no reference to a glossary term"))
    for (id in setdiff(c(ex_terms, unlist(lapply(q$stem, function(s) s$term))), term_ids)) p <- c(p, paste0(q$id, ": the glossary reference '", id, "' is not in the glossary"))
    r <- faq_term_problems(list(stem = quiz_segments_md(q$stem), explanation = quiz_segments_md(q$explanation)), glossary)
    if (length(r$problems) > 0L) p <- c(p, paste0(q$id, ", ", r$problems))
  }
  if (grepl("href|https?:", quiz_json_text(bank))) p <- c(p, "the quiz data hold an address (href or http): links are ids, the page makes the address")
  p
}

# The outdated gate (plan 0035, test 18): targets outdated now that the baseline did not list. What is left must be quiz_* or cfg_*
# (a cheap settings target); anything else is returned. An empty baseline is refused: it would make every outdated target look new.
quiz_gate_problems <- function(outdated_now, baseline) {
  if (length(baseline) == 0L) {
    return(list(status = "INDETERMINATE", problems = "the baseline is empty, so no outdated target can be told from a new one"))
  }
  new <- setdiff(outdated_now, baseline)
  bad <- new[!(startsWith(new, "quiz_") | startsWith(new, "cfg_"))]
  list(status = if (length(bad) == 0L) "ok" else "FAIL", problems = bad)
}

# The text of quiz/quiz.json: deterministic, and safe inside a <script> block (the characters that could end it or open markup are
# written as unicode escapes, which JSON.parse reads back as the same text).
quiz_bank_json <- function(bank) {
  txt <- quiz_json_text(bank)
  for (ch in names(QUIZ_ESCAPES)) txt <- gsub(ch, QUIZ_ESCAPES[[ch]], txt, fixed = TRUE)
  txt
}

# Numeric constants in an R file other than zero and one: a setting typed in code is found here (test 10).
quiz_numeric_literals <- function(path) {
  pd <- utils::getParseData(parse(path, keep.source = TRUE))
  num <- pd[pd$token == "NUM_CONST" & grepl("^[0-9.]", pd$text), , drop = FALSE] # NUM_CONST also holds TRUE, FALSE and NA
  num$text <- sub("L$", "", num$text)
  src <- readLines(path, warn = FALSE)
  num <- num[!num$text %in% c("0", "1") & !grepl("exit code", src[num$line1], fixed = TRUE), c("line1", "text"), drop = FALSE] # a line may say "exit code"
  stats::setNames(num, c("line", "text"))
}

quiz_write_bank <- function(bank, path) {
  faq_write_text(path, quiz_bank_json(bank))
  path
}

# ---- the page include, dashboard/_quiz.md ------------------------------------------------------------------------------------------
QUIZ_GENERATED_NOTE <- "<!-- Generated by scripts/build_quiz.R from quiz/quiz.json. Do not edit. -->\n"

# The one raw-HTML block both dashboard builds read: a heading, the instructions, the mount point and the data. It holds no script
# tag that loads code: each build's page shell loads lib/quiz-core.js and lib/quiz.js once (plan 0035, test 15).
quiz_page_text <- function(json_text) {
  bank <- jsonlite::fromJSON(json_text, simplifyVector = FALSE)
  paste0(QUIZ_GENERATED_NOTE, "```{=html}\n<div class=\"wrap quiz\">\n<div class=\"section-head\">\n<h1>", gl_h(bank$title),
         "</h1>\n<p class=\"question\">", gl_h(bank$intro), "</p>\n</div>\n",
         "<section id=\"quiz-app\" class=\"card\" aria-label=\"Quiz\">\n<p class=\"quiz-fallback\">The quiz needs JavaScript. Without it the questions cannot be shown.</p>\n</section>\n",
         "<script type=\"application/json\" id=\"quiz-data\">\n", sub("\n$", "", json_text), "\n</script>\n</div>\n```\n")
}

# list(code, message, built): quiz/quiz.json against the build of its inputs. 0 identical; 1 stale or missing; 3 INDETERMINATE (an input is
# missing or the bank cannot be built).
quiz_bank_state <- function(root, cfg) {
  inputs <- c(values = file.path(root, FAQ_VALUES_PATH), glossary = file.path(root, GLOSSARY_TERMS_PATH), quiz = file.path(root, QUIZ_YML_PATH),
              faq = file.path(root, FAQ_YML_PATH))
  gone <- inputs[!file.exists(inputs)]
  if (length(gone) > 0L) {
    return(list(code = QUIZ_EXIT[["indeterminate"]], message = paste("INDETERMINATE: missing input", paste(gone, collapse = ", "))))
  }
  built <- tryCatch(quiz_bank_json(quiz_build_bank(inputs[["values"]], inputs[["glossary"]], unname(inputs[c("quiz", "faq")]), cfg)), error = function(e) e)
  if (inherits(built, "error")) {
    return(list(code = QUIZ_EXIT[["indeterminate"]], message = paste("INDETERMINATE: the quiz cannot be built from its inputs:", conditionMessage(built))))
  }
  json <- file.path(root, QUIZ_JSON_PATH)
  if (!file.exists(json)) {
    return(list(code = QUIZ_EXIT[["stale"]], message = paste(QUIZ_JSON_PATH, "is missing; run the quiz_bank_file target"), built = built))
  }
  if (!identical(quiz_read_text(json), enc2utf8(built))) {
    newer <- names(inputs)[which.max(file.mtime(inputs))]
    return(list(code = QUIZ_EXIT[["stale"]], built = built,
                message = paste0(QUIZ_JSON_PATH, " is stale: it differs from the build of its inputs (", inputs[[newer]], " is newer); run the quiz_bank_file target")))
  }
  list(code = QUIZ_EXIT[["ok"]], message = paste(QUIZ_JSON_PATH, "is up to date"), built = built)
}

quiz_read_text <- function(p) {
  x <- rawToChar(readBin(p, "raw", file.size(p)))
  Encoding(x) <- "UTF-8"
  x
}

# Writes dashboard/_quiz.md from quiz/quiz.json, and stops when that file is not what the inputs build (a quiz that is out of step with
# the FAQ must not be shipped).
build_quiz_files <- function(root = ".", cfg) {
  st <- quiz_bank_state(root, cfg)
  if (st$code != QUIZ_EXIT[["ok"]]) {
    cli::cli_abort(c("x" = "The quiz is not in step with its inputs.", "i" = "{st$message}"))
  }
  faq_write_text(file.path(root, QUIZ_PAGE_PATH), quiz_page_text(st$built))
  QUIZ_PAGE_PATH
}

# The check behind `scripts/build_quiz.R --check`: list(code, message). 0 quiz/quiz.json and the page are what the inputs build; 1
# stale (and which input is newer); 3 INDETERMINATE (an input is missing or the bank cannot be built), never 0. Usage errors (2) are
# the script's.
quiz_check_files <- function(root = ".", cfg, after = NULL) { # `after`: the written bank file, so a target runs the check once it exists
  st <- quiz_bank_state(root, cfg)
  if (st$code != QUIZ_EXIT[["ok"]]) {
    return(list(code = st$code, message = st$message))
  }
  page <- file.path(root, QUIZ_PAGE_PATH)
  if (!file.exists(page) || !identical(quiz_read_text(page), enc2utf8(quiz_page_text(st$built)))) {
    return(list(code = QUIZ_EXIT[["stale"]], message = paste(QUIZ_PAGE_PATH, "is missing or stale; run scripts/build_quiz.R")))
  }
  list(code = QUIZ_EXIT[["ok"]], message = paste(QUIZ_JSON_PATH, "and", QUIZ_PAGE_PATH, "are up to date"))
}

# ---- scans of the hand-written files (tests 8 and 9) ---------------------------------------------------------------------------------
# The displayed text of a source file: its string literals that hold a space (a sentence, not a key, a class name or a length). JS
# strings may be '..', ".." or `..` (a `${..}` inside a template is code and is removed first); CSS strings are those of `content:`.
quiz_prose_strings <- function(lines, lang = c("js", "r", "css")) {
  lang <- match.arg(lang)
  text <- paste(lines, collapse = "\n")
  if (identical(lang, "js")) {
    text <- gsub("(?m)(?<![:\"'\\w])//.*$", " ", text, perl = TRUE) # a line comment may name a number
    text <- gsub("(?s)/\\*.*?\\*/", " ", text, perl = TRUE)
    text <- gsub("\\$\\{[^}]*\\}", " ", text, perl = TRUE)
    m <- regmatches(text, gregexpr("\"(?:[^\"\\\\\\n]|\\\\.)*\"|'(?:[^'\\\\\\n]|\\\\.)*'|`(?:[^`\\\\]|\\\\.)*`", text, perl = TRUE))[[1L]]
  } else if (identical(lang, "css")) {
    text <- gsub("(?s)/\\*.*?\\*/", " ", text, perl = TRUE)
    m <- regmatches(text, gregexpr("content\\s*:\\s*(\"[^\"]*\"|'[^']*')", text, perl = TRUE))[[1L]]
  } else {
    pd <- utils::getParseData(parse(text = lines, keep.source = TRUE))
    m <- pd$text[pd$token == "STR_CONST"]
  }
  m <- sub("(?s)^.(.*).$", "\\1", m, perl = TRUE) # without the quotes
  m[grepl("[A-Za-z]+ [A-Za-z]+", m)]
}

# Digits and spelled-out quantities in prose strings, outside `allow` (list of list(pattern, reason); an entry with no reason aborts).
quiz_prose_numbers <- function(strings, allow = list()) {
  for (a in allow) {
    if (is.null(a$pattern) || is.null(a$reason) || !nzchar(trimws(a$reason))) cli::cli_abort("An allow entry needs a pattern and a reason.")
  }
  word_re <- paste0("(?i)\\b(", paste(FAQ_NUMBER_WORDS, collapse = "|"), ")\\b")
  hits <- character()
  for (s in strings) {
    t <- gsub("%[a-z]", " ", s) # a format code is not a quantity
    t <- gsub("<[^>]*>|\\{[^}]*\\}|\\\\.", " ", t) # nor are markup, a glue expression or an escape
    found <- c(regmatches(t, gregexpr("[0-9]+", t))[[1L]], regmatches(t, gregexpr(word_re, t, perl = TRUE))[[1L]])
    for (x in found) {
      ok <- any(vapply(allow, function(a) grepl(a$pattern, x, perl = TRUE), logical(1)))
      if (!ok) hits <- c(hits, paste0(x, " in: ", s))
    }
  }
  hits
}

# The numeric strings of faq/values.json a hand-written file must not repeat (a scalar's shown text and a table cell formatted as the
# FAQ shows it), at least `min_chars` long.
quiz_home_values <- function(values, min_chars) {
  out <- vapply(values$scalars, function(s) if (is.null(s$shown)) NA_character_ else as.character(s$shown), character(1))
  for (nm in names(values$tables)) {
    tab <- values$tables[[nm]]
    for (cl in tab$columns) {
      for (r in tab$rows) {
        x <- r[[cl$id]]
        if (!is.null(x) && !is.na(x) && is.numeric(x)) out <- c(out, faq_cell_text(x, cl$decimals))
      }
    }
  }
  out <- unique(out[!is.na(out) & grepl("[0-9]", out) & nchar(out) >= min_chars])
  out[!grepl("^[a-f0-9]{40,}$", out)]
}

# list(status, problems, n). status "INDETERMINATE" when fewer than `min_n` home values were collected: an empty list certifies nothing.
quiz_home_value_problems <- function(home, files, allow = list(), min_n = 1L) {
  for (a in allow) {
    if (is.null(a$pattern) || is.null(a$reason) || !nzchar(trimws(a$reason))) cli::cli_abort("An allow entry needs a pattern and a reason.")
  }
  if (length(home) < min_n) {
    return(list(status = "INDETERMINATE", problems = paste("only", length(home), "home values were collected; refusing to certify"), n = length(home)))
  }
  p <- character()
  for (f in names(files)) {
    txt <- paste(files[[f]], collapse = "\n")
    for (h in home) {
      if (any(vapply(allow, function(a) grepl(a$pattern, h, perl = TRUE), logical(1)))) next
      re <- paste0("(?<![0-9A-Za-z.,])", gsub("([.,])", "\\\\\\1", h), "(?![0-9A-Za-z%]|[.,][0-9])")
      if (grepl(re, txt, perl = TRUE)) p <- c(p, paste0(f, " holds the value ", h, " of faq/values.json"))
    }
  }
  list(status = if (length(p) == 0L) "ok" else "FAIL", problems = p, n = length(home))
}
