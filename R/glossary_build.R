# Glossary, part 2: read glossary/terms.yml, check it, and build from it
#   dashboard/glossary.json           popup data (term, short line, links)
#   dashboard/_glossary.md            the page body, included by dashboard/glossary.qmd
#   glossary/glossary_standalone.html one self-contained page for sharing by link
#   glossary/glossary_share.html      the same page as a fragment for a host that adds
#                                     its own document skeleton (ISSUES.md #21)
# (ISSUES.md #19). terms.yml is the only hand-written copy of the text; every
# number in a worked example comes from glossary/examples.json, written by the
# `glossary_examples` target (R/glossary.R). The build is deterministic: the
# same two inputs give byte-identical outputs, which is how a test notices a
# stale output. No function here reads the global CONFIG.

GLOSSARY_TERMS_PATH <- "glossary/terms.yml"
LABEL_ALLOW_PATH <- "glossary/label_allow.json" # labels shown without a glossary link, each with its reason
GLOSSARY_JSON_PATH <- "dashboard/glossary.json"
GLOSSARY_PAGE_PATH <- "dashboard/_glossary.md"
GLOSSARY_STANDALONE_PATH <- "glossary/glossary_standalone.html"
GLOSSARY_SHARE_PATH <- "glossary/glossary_share.html"
GLOSSARY_SITE_STANDALONE <- "dashboard/_site/glossary_standalone.html"
# A side gutter that follows the device's safe area, so the content never touches
# the screen edge at phone width (and the page needs no horizontal scroll).
GLOSSARY_GUTTER_CSS <- paste(
  ".topnav-inner, .wrap {",
  "  padding-left: max(16px, env(safe-area-inset-left));",
  "  padding-right: max(16px, env(safe-area-inset-right));",
  "}", sep = "\n")
# Tags a page for a host that adds its own skeleton must not contain, and the
# dashboard-only page it must not link to.
GLOSSARY_WRAPPER_TAG_RE <- "(?i)<!doctype\\b|</?(html|head|body|meta)\\b"
GLOSSARY_DASHBOARD_ONLY_LINK <- "details.html"
GLOSSARY_PAGE_FILE <- "glossary.html" # the page the popups link to from other pages
GLOSSARY_FORMULA_CATEGORY <- "Formulas (worked examples)"
GLOSSARY_FIELDS <- c("id", "term", "aka", "category", "short", "body", "links", "see_also", "formula", "match")
GLOSSARY_REQUIRED <- c("id", "term", "category", "short", "body", "links")
GLOSSARY_SHORT_MAX <- 240L

read_glossary <- function(path) {
  g <- yaml::read_yaml(path)
  if (!is.list(g) || is.null(g$terms) || is.null(g$categories)) {
    cli::cli_abort("{.file {path}} needs top-level {.field categories} and {.field terms}.")
  }
  g
}

# ---- placeholders and numbers -------------------------------------------------------------
PLACEHOLDER_RE <- "\\{\\{([A-Za-z0-9_]+)\\}\\}"

placeholder_keys <- function(text) {
  m <- regmatches(text, gregexpr(PLACEHOLDER_RE, text, perl = TRUE))[[1]]
  unique(sub(PLACEHOLDER_RE, "\\1", m, perl = TRUE))
}

# Replace {{key}} by values[[key]]; a key without a value is an error.
glossary_fill <- function(text, values) {
  if (is.null(text) || is.na(text)) {
    return(text)
  }
  for (k in placeholder_keys(text)) {
    v <- values[[k]]
    if (is.null(v)) {
      cli::cli_abort("The placeholder {.val {k}} has no value in the examples file.")
    }
    text <- gsub(paste0("{{", k, "}}"), v, text, fixed = TRUE)
  }
  text
}

# Digits left in a text field that no placeholder supplies. Placeholders, link
# targets, inline code and bare addresses are removed first; a token attached to
# letters (DR3, M_G) is a name, not a number.
glossary_numbers <- function(text) {
  if (is.null(text) || is.na(text)) {
    return(character())
  }
  t <- gsub(PLACEHOLDER_RE, " ", text, perl = TRUE)
  t <- gsub("\\]\\([^)]*\\)", "]", t)
  t <- gsub("`[^`]*`", " ", t)
  t <- gsub("https?://[^[:space:])]+", " ", t)
  regmatches(t, gregexpr("(?<![A-Za-z0-9_.])[0-9]+(?:[.,][0-9]+)*(?![A-Za-z0-9_])", t, perl = TRUE))[[1]]
}

# ---- validation ------------------------------------------------------------------------------
# All problems with the glossary, as a character vector (empty = fine). `ex` is
# the examples object (values and examples).
validate_glossary <- function(g, ex) {
  p <- character()
  add <- function(...) p <<- c(p, paste0(...))
  terms <- g$terms
  if (!is.character(g$title) || length(g$title) != 1L || !nzchar(trimws(g$title))) {
    add("the glossary needs a top-level 'title' (the page name, the one home of it)")
  }
  ids <- vapply(terms, function(t) if (is.null(t$id)) NA_character_ else as.character(t$id), character(1))
  if (anyNA(ids)) add("a term has no id")
  dup <- unique(ids[duplicated(ids) & !is.na(ids)])
  for (d in dup) add("id '", d, "' is used more than once")
  values <- ex$values
  allow <- g$number_allow
  if (!is.null(allow)) {
    for (a in allow) {
      if (is.null(a$pattern) || is.null(a$reason) || !nzchar(trimws(a$reason))) {
        add("a number_allow entry needs a pattern and a reason")
      }
    }
  }
  for (i in seq_along(terms)) {
    t <- terms[[i]]
    id <- ids[i]
    who <- if (is.na(id)) paste0("term #", i) else paste0("'", id, "'")
    unknown <- setdiff(names(t), GLOSSARY_FIELDS)
    if (length(unknown) > 0) add(who, ": unknown field ", paste(unknown, collapse = ", "))
    for (f in GLOSSARY_REQUIRED) {
      v <- t[[f]]
      empty <- is.null(v) || length(v) == 0 || (is.character(v) && !all(nzchar(trimws(v))))
      if (empty) add(who, ": missing or empty field '", f, "'")
    }
    if (!is.na(id) && !grepl("^[a-z0-9]+(-[a-z0-9]+)*$", id)) add(who, ": id is not kebab-case")
    if (!is.null(t$category) && !t$category %in% unlist(g$categories)) {
      add(who, ": category '", t$category, "' is not in categories")
    }
    if (is.character(t$short) && length(t$short) == 1L) {
      if (grepl("\n", t$short)) add(who, ": short has a line break")
      if (nchar(t$short) > GLOSSARY_SHORT_MAX) add(who, ": short is longer than ", GLOSSARY_SHORT_MAX, " characters")
    }
    # links
    lk <- t$links
    if (!is.null(lk)) {
      if (length(lk) < 1L || length(lk) > 3L) add(who, ": needs one to three links, has ", length(lk))
      for (l in lk) {
        if (is.null(l$label) || !nzchar(trimws(l$label))) add(who, ": a link has no label")
        if (is.null(l$url) || !grepl("^https://[^[:space:]]+$", l$url)) {
          add(who, ": link '", l$url, "' is not an https address")
        }
      }
    }
    text_fields <- unlist(t[intersect(c("term", "aka", "short", "body"), names(t))], use.names = FALSE)
    text_fields <- as.character(text_fields)
    # placeholders
    for (k in unique(unlist(lapply(text_fields, placeholder_keys)))) {
      if (is.null(values[[k]])) add(who, ": placeholder {{", k, "}} has no value")
    }
    # term links in the text
    for (tx in text_fields) {
      m <- regmatches(tx, gregexpr("\\]\\(#term-([A-Za-z0-9-]+)\\)", tx, perl = TRUE))[[1]]
      for (target in sub("^\\]\\(#term-(.*)\\)$", "\\1", m)) {
        if (!target %in% ids) add(who, ": links to unknown term '", target, "'")
      }
      other <- regmatches(tx, gregexpr("\\]\\((?!#term-|https://)[^)]*\\)", tx, perl = TRUE))[[1]]
      for (o in other) add(who, ": link target ", o, " is neither #term-<id> nor https")
      for (n in glossary_numbers(tx)) {
        ok <- !is.null(allow) && any(vapply(allow, function(a) grepl(a$pattern, n), logical(1)))
        if (!ok) add(who, ": the number '", n, "' is typed in the text; use a {{placeholder}} or add a reasoned number_allow entry")
      }
    }
    # see_also, formula
    for (s in unlist(t$see_also)) {
      if (!s %in% ids) add(who, ": see_also '", s, "' is not a term")
      if (identical(s, id)) add(who, ": see_also names itself")
    }
    if (!is.null(t$formula)) {
      f <- t$formula
      fi <- match(f, ids)
      if (is.na(fi)) {
        add(who, ": formula '", f, "' is not a term")
      } else if (!identical(terms[[fi]]$category, GLOSSARY_FORMULA_CATEGORY)) {
        add(who, ": formula '", f, "' is not in the category ", GLOSSARY_FORMULA_CATEGORY)
      }
    }
  }
  # formula entries and the examples must correspond
  fids <- ids[vapply(terms, function(t) identical(t$category, GLOSSARY_FORMULA_CATEGORY), logical(1))]
  fids <- fids[grepl("^formula-", fids)]
  for (f in setdiff(fids, names(ex$examples))) add("formula entry '", f, "' has no worked example in the examples file")
  for (f in setdiff(names(ex$examples), ids)) add("the examples file has '", f, "', which is not a term")
  for (cat in unlist(g$categories)) {
    if (!any(vapply(terms, function(t) identical(t$category, cat), logical(1)))) add("category '", cat, "' has no term")
  }
  p
}

assert_glossary <- function(g, ex) {
  p <- validate_glossary(g, ex)
  if (length(p) > 0) {
    cli::cli_abort(c("x" = "The glossary has {length(p)} problem{?s}.", stats::setNames(p, rep("i", length(p)))))
  }
  invisible(TRUE)
}

# ---- text to HTML -------------------------------------------------------------------------------
gl_h <- function(x) {
  x <- gsub("&", "&amp;", x, fixed = TRUE)
  x <- gsub("<", "&lt;", x, fixed = TRUE)
  x <- gsub(">", "&gt;", x, fixed = TRUE)
  gsub("\"", "&quot;", x, fixed = TRUE)
}

# Inline Markdown on already placeholder-filled text: `code`, **bold**, and
# [text](#term-id) / [text](https://...) links. `prefix` is put before #term-
# in links to terms ("" on the glossary page itself).
gl_inline <- function(text, prefix = "") {
  x <- gl_h(text)
  x <- gsub("`([^`]+)`", "<code>\\1</code>", x, perl = TRUE)
  x <- gsub("\\*\\*([^*]+)\\*\\*", "<strong>\\1</strong>", x, perl = TRUE)
  x <- gsub("\\[([^\\]]+)\\]\\(#term-([a-z0-9-]+)\\)",
            paste0("<a class=\"gl\" href=\"", prefix, "#term-\\2\">\\1</a>"), x, perl = TRUE)
  gsub("\\[([^\\]]+)\\]\\((https://[^)\\s]+)\\)", "<a href=\"\\2\" rel=\"noopener\">\\1</a>", x, perl = TRUE)
}

# A body: paragraphs separated by blank lines.
gl_paragraphs <- function(text, prefix = "") {
  paras <- trimws(strsplit(trimws(text), "\n[[:space:]]*\n")[[1]])
  paras <- gsub("[[:space:]]*\n[[:space:]]*", " ", paras)
  paste0("<p>", vapply(paras, gl_inline, character(1), prefix = prefix, USE.NAMES = FALSE), "</p>", collapse = "\n")
}

# ---- MathML for the formula entries ------------------------------------------------------
gl_mi <- function(x) paste0("<mi>", x, "</mi>")
gl_mn <- function(x) paste0("<mn>", x, "</mn>")
gl_mo <- function(x) paste0("<mo>", x, "</mo>")
gl_msub <- function(a, b) paste0("<msub>", a, b, "</msub>")
gl_msup <- function(a, b) paste0("<msup>", a, b, "</msup>")
gl_mfrac <- function(a, b) paste0("<mfrac>", a, b, "</mfrac>")
gl_msqrt <- function(a) paste0("<msqrt>", a, "</msqrt>")
gl_mrow <- function(...) paste0("<mrow>", paste0(..., collapse = ""), "</mrow>")
gl_math <- function(...) paste0("<math display=\"block\" xmlns=\"http://www.w3.org/1998/Math/MathML\">", paste0(..., collapse = ""), "</math>")

GL_STAR <- "\u2605"
GL_SUN <- "\u2609"
GL_PLX <- "\u03d6"

# id -> list(math = MathML strings, text = the same equations in plain words for
# screen readers that do not read MathML).
glossary_formulas <- function() {
  rstar <- gl_msub(gl_mi("R"), gl_mi(GL_STAR))
  list(
    `formula-radius-from-depth` = list(
      math = c(
        gl_math(gl_msub(gl_mi("R"), gl_mi("p")), gl_mo("="), rstar, gl_msqrt(gl_mi("depth"))),
        gl_math(gl_msub(gl_mi("R"), gl_mrow(gl_mi(GL_STAR), gl_mo(","), gl_mi("max"))), gl_mo("="),
             gl_mfrac(gl_msub(gl_mi("R"), gl_mrow(gl_mi("p"), gl_mo(","), gl_mi("max"))), gl_msqrt(gl_mi("depth"))))
      ),
      text = c("R_p = R_star times the square root of the depth",
               "R_star,max = R_p,max divided by the square root of the depth")
    ),
    `formula-distance-from-parallax` = list(
      math = gl_math(gl_mi("d"), gl_mo("="), gl_mfrac(gl_mn("1000"), gl_mi(GL_PLX))),
      text = "d in parsecs = 1000 divided by the parallax in milliarcseconds"
    ),
    `formula-absolute-magnitude` = list(
      math = gl_math(gl_msub(gl_mi("M"), gl_mi("G")), gl_mo("="), gl_msub(gl_mi("m"), gl_mi("G")), gl_mo("+"), gl_mn("5"),
                  gl_msub(gl_mi("log"), gl_mn("10")), gl_mi(GL_PLX), gl_mo("\u2212"), gl_mn("10")),
      text = "M_G = m_G + 5 log10(parallax in mas) - 10"
    ),
    `formula-luminosity` = list(
      math = gl_math(gl_mfrac(gl_mi("L"), gl_msub(gl_mi("L"), gl_mi(GL_SUN))), gl_mo("="),
                  gl_msup(gl_mn("10"), gl_mrow(gl_mo("\u2212"), gl_mn("0.4"), gl_mo("("), gl_msub(gl_mi("M"), gl_mi("G")), gl_mo("\u2212"),
                                      gl_msub(gl_mi("M"), gl_mrow(gl_mi("G"), gl_mo(","), gl_mi(GL_SUN))), gl_mo(")")))),
      text = "L / L_sun = 10 to the power of minus 0.4 times (M_G minus M_G,sun)"
    ),
    `formula-stefan-boltzmann` = list(
      math = c(
        gl_math(gl_mi("L"), gl_mo("="), gl_mn("4"), gl_mi("\u03c0"), gl_msup(gl_mi("R"), gl_mn("2")), gl_mi("\u03c3"), gl_msup(gl_mi("T"), gl_mn("4"))),
        gl_math(gl_mi("T"), gl_mo("="), gl_msub(gl_mi("T"), gl_mi(GL_SUN)),
             gl_msup(gl_mrow(gl_mo("("), gl_mfrac(gl_mi("L"), gl_msub(gl_mi("L"), gl_mi(GL_SUN))), gl_mo(")")), gl_mfrac(gl_mn("1"), gl_mn("4"))),
             gl_msup(gl_mrow(gl_mo("("), gl_mfrac(gl_mi("R"), gl_msub(gl_mi("R"), gl_mi(GL_SUN))), gl_mo(")")), gl_mrow(gl_mo("\u2212"), gl_mfrac(gl_mn("1"), gl_mn("2")))))
      ),
      text = c("L = 4 pi R^2 sigma T^4",
               "T = T_sun (L / L_sun)^(1/4) (R / R_sun)^(-1/2)")
    ),
    `formula-snr` = list(
      math = gl_math(gl_mi("SNR"), gl_mo("="), gl_mfrac(gl_mi("depth"), gl_msub(gl_mi("\u03c3"), gl_mi("depth")))),
      text = "SNR = depth divided by the error on the depth"
    ),
    `formula-noise-cutoff` = list(
      math = gl_math(gl_mi("cutoff"), gl_mo("="), gl_msub(gl_mi("Q"), gl_mi("p")), gl_mo("("),
                  gl_msub(gl_mi("SNR"), gl_mi("flipped")), gl_mo(")")),
      text = "cutoff = the p-quantile of the best SNR over the flipped light curves"
    )
  )
}

# ---- worked examples to HTML ---------------------------------------------------------------
gl_num <- function(x) paste0("<span class=\"num\">", gl_h(x), "</span>")

example_html <- function(cs) {
  rows <- vapply(cs$inputs, function(i) {
    paste0("<tr><td>", gl_h(i$symbol), "</td><td>", gl_h(i$quantity), "</td><td class=\"num\">", gl_h(i$shown),
           "</td><td>", gl_h(i$unit), "</td><td>", gl_h(i$source), "</td></tr>")
  }, character(1))
  steps <- vapply(cs$steps, function(s) paste0("<li>", gl_h(s), "</li>"), character(1))
  err <- if (is.null(cs$result$error_shown)) "" else paste0(" \u00b1 ", gl_num(cs$result$error_shown))
  unit <- if (nzchar(cs$result$unit)) paste0(" ", gl_h(cs$result$unit)) else ""
  chk <- cs$check
  badge <- if (isTRUE(chk$ok)) "<span class=\"badge\">matches</span>" else "<span class=\"badge muted\">differs</span>"
  paste0(
    "<section class=\"example\" aria-label=\"Worked example\">\n",
    "<h4>", gl_h(cs$label), "</h4>\n",
    "<div class=\"table-scroll\"><table class=\"data\"><thead><tr><th>Symbol</th><th>Quantity</th><th class=\"num\">Value</th><th>Unit</th><th>Where it comes from</th></tr></thead><tbody>\n",
    paste(rows, collapse = "\n"), "\n</tbody></table></div>\n",
    "<ol class=\"steps\">\n", paste(steps, collapse = "\n"), "\n</ol>\n",
    "<p class=\"result\"><strong>Result:</strong> ", gl_h(cs$result$symbol), " = ", gl_num(cs$result$shown), err, unit, "</p>\n",
    "<p class=\"check\">", badge, " The pipeline's stored value, ", gl_h(chk$source), ", is ", gl_num(chk$shown), ".</p>\n",
    if (is.null(cs$note)) "" else paste0("<p class=\"note\">", gl_h(cs$note), "</p>\n"),
    "</section>")
}

constants_html <- function(tab) {
  rows <- vapply(tab, function(r) {
    paste0("<tr><td>", gl_h(r$quantity), "</td><td class=\"num\">", gl_h(r$pipeline_shown), " ", gl_h(r$pipeline_unit),
           "</td><td>", gl_h(r$pipeline_source), "</td><td>", gl_h(r$astropy_name), "</td><td class=\"num\">",
           gl_h(r$astropy_shown), " ", gl_h(r$astropy_unit), "</td><td class=\"num\">",
           gl_h(r$rel_diff_shown), "</td><td>", gl_h(r$astropy_reference), "</td></tr>")
  }, character(1))
  paste0(
    "<section class=\"example\" aria-label=\"Constants\">\n",
    "<div class=\"table-scroll\"><table class=\"data\"><thead><tr><th>Quantity</th><th class=\"num\">Pipeline value</th><th>Pipeline source</th><th>astropy entry</th><th class=\"num\">astropy value</th><th class=\"num\">Difference</th><th>astropy reference</th></tr></thead><tbody>\n",
    paste(rows, collapse = "\n"), "\n</tbody></table></div>\n</section>")
}

formula_block_html <- function(id, ex, formulas) {
  out <- character()
  f <- formulas[[id]]
  if (!is.null(f)) {
    out <- c(out, paste0("<div class=\"formula-eq\">", paste(f$math, collapse = "\n"),
                         "<p class=\"sr-only\">", gl_h(paste(f$text, collapse = "; ")), "</p></div>"))
  }
  e <- ex$examples[[id]]
  if (!is.null(e$cases)) out <- c(out, vapply(e$cases, example_html, character(1)))
  if (!is.null(e$table)) out <- c(out, constants_html(e$table))
  paste(out, collapse = "\n")
}

# ---- the page fragment ---------------------------------------------------------------------------
# `usage` (optional): term id -> list of list(href, label), the pages that use the
# term; each becomes a link back to that page ("Used on").
term_html <- function(t, g, ex, formulas, values, by_id, usage = NULL) {
  id <- t$id
  fill <- function(x) glossary_fill(x, values)
  name <- fill(t$term)
  parts <- c(
    paste0("<article class=\"term\" id=\"term-", id, "\">"),
    paste0("<h3><span class=\"term-name\">", gl_h(name), "</span> <a class=\"permalink\" href=\"#term-", id,
           "\" aria-label=\"Link to ", gl_h(name), "\">#</a></h3>")
  )
  if (!is.null(t$aka)) parts <- c(parts, paste0("<p class=\"aka\">", gl_h(fill(t$aka)), "</p>"))
  parts <- c(parts, paste0("<p class=\"short\">", gl_inline(fill(t$short)), "</p>"),
             paste0("<div class=\"body\">\n", gl_paragraphs(fill(t$body)), "\n</div>"))
  if (identical(t$category, GLOSSARY_FORMULA_CATEGORY)) {
    parts <- c(parts, formula_block_html(id, ex, formulas))
  }
  pages <- usage[[id]]
  if (length(pages) > 0) {
    links <- vapply(pages, function(u) paste0("<a href=\"", gl_h(u$href), "\">", gl_h(u$label), "</a>"), character(1))
    parts <- c(parts, paste0("<p class=\"used-on\"><strong>Used on:</strong> ", paste(links, collapse = ", "), "</p>"))
  }
  if (!is.null(t$formula)) {
    ft <- fill(by_id[[t$formula]]$term)
    parts <- c(parts, paste0("<p class=\"formula-link\"><strong>Formula with a worked example:</strong> <a class=\"gl\" href=\"#term-",
                             t$formula, "\">", gl_h(ft), "</a></p>"))
  }
  parts <- c(parts, paste0("<p class=\"links\"><strong>Read more:</strong> ",
                           paste(vapply(t$links, function(l) {
                             paste0("<a href=\"", gl_h(l$url), "\" rel=\"noopener\">", gl_h(l$label), "</a>")
                           }, character(1)), collapse = " &middot; "), "</p>"))
  if (length(t$see_also) > 0) {
    sa <- vapply(unlist(t$see_also), function(s) {
      paste0("<a class=\"gl\" href=\"#term-", s, "\">", gl_h(fill(by_id[[s]]$term)), "</a>")
    }, character(1))
    parts <- c(parts, paste0("<p class=\"see-also\"><strong>See also:</strong> ", paste(sa, collapse = ", "), "</p>"))
  }
  parts <- c(parts, "</article>")
  paste(parts, collapse = "\n")
}

# The whole glossary section (heading, search box, tabset). Identical in the
# site page and the standalone page; `dashboard_links = FALSE` (the share page)
# leaves out the footer link to a dashboard-only page. `usage` (the single-page
# artifact) adds a "Used on" line of links to the pages that use each term.
glossary_fragment <- function(g, ex, dashboard_links = TRUE, usage = NULL) {
  values <- ex$values
  formulas <- glossary_formulas()
  terms <- g$terms
  by_id <- stats::setNames(terms, vapply(terms, function(t) t$id, character(1)))
  cats <- unlist(g$categories)
  slug <- function(i) paste0("gl-", i)
  tabs <- vapply(seq_along(cats), function(i) {
    n <- sum(vapply(terms, function(t) identical(t$category, cats[i]), logical(1)))
    paste0("<button type=\"button\" class=\"tab\" role=\"tab\" id=\"", slug(i), "-tab\" aria-controls=\"", slug(i),
           "-panel\" aria-selected=\"", if (i == 1L) "true" else "false", "\" tabindex=\"", if (i == 1L) "0" else "-1",
           "\">", gl_h(cats[i]), " <span class=\"tab-count\">", n, "</span></button>")
  }, character(1))
  panels <- vapply(seq_along(cats), function(i) {
    in_cat <- Filter(function(t) identical(t$category, cats[i]), terms)
    paste0("<div class=\"gl-panel\" role=\"tabpanel\" id=\"", slug(i), "-panel\" aria-labelledby=\"", slug(i), "-tab\">\n",
           "<h2 class=\"panel-title\">", gl_h(cats[i]), "</h2>\n",
           paste(vapply(in_cat, term_html, character(1), g = g, ex = ex, formulas = formulas, values = values, by_id = by_id,
                  usage = usage),
                 collapse = "\n"),
           "\n</div>")
  }, character(1))
  paste0(
    "<div class=\"wrap glossary\">\n",
    "<div class=\"section-head\">\n<h1>Glossary</h1>\n",
    "<p class=\"question\">What do the technical terms on these pages mean, and where do the numbers come from?</p>\n</div>\n",
    "<div class=\"gl-tools\"><label for=\"gl-search\">Filter terms</label> ",
    "<input type=\"search\" id=\"gl-search\" autocomplete=\"off\" placeholder=\"type part of a term\"> ",
    "<span id=\"gl-count\" aria-live=\"polite\"></span></div>\n",
    "<section id=\"glossary-tabs\" class=\"card\" aria-label=\"Glossary by category\">\n",
    "<div class=\"tablist\" role=\"tablist\" aria-label=\"Categories\">\n", paste(tabs, collapse = "\n"), "\n</div>\n",
    paste(panels, collapse = "\n"), "\n</section>\n",
    "<details>\n<summary>About this page</summary>\n<div class=\"prose\">\n",
    "<p>Every term is written once, in glossary/terms.yml. Values that belong to the pipeline (a cutoff, a catalogue version, a worked-example number) are inserted from the pipeline's own tables when the page is built, so none is typed here. ",
    "Hover or focus a dotted link anywhere on these pages to see its short definition and links.</p>\n",
    "</div>\n</details>\n",
    if (dashboard_links) {
      paste0("<p class=\"site-foot\">Data: <a href=\"", GLOSSARY_DASHBOARD_ONLY_LINK, "\">sources, versions and licence</a>.</p>\n")
    } else {
      ""
    },
    "</div>")
}

# ---- popup data --------------------------------------------------------------------------------
glossary_popup_data <- function(g, ex, page) {
  values <- ex$values
  by_id <- stats::setNames(g$terms, vapply(g$terms, function(t) t$id, character(1)))
  one <- function(t) {
    o <- list(term = glossary_fill(t$term, values), category = t$category,
              short = glossary_fill(t$short, values))
    if (!is.null(t$aka)) o$aka <- glossary_fill(t$aka, values)
    o$links <- lapply(t$links, function(l) list(label = l$label, url = l$url))
    if (!is.null(t$formula)) {
      o$formula <- list(id = t$formula, term = glossary_fill(by_id[[t$formula]]$term, values))
    }
    o
  }
  cats <- unlist(g$categories)
  ordered <- unlist(lapply(cats, function(cat) Filter(function(t) identical(t$category, cat), g$terms)), recursive = FALSE)
  terms <- stats::setNames(lapply(ordered, one), vapply(ordered, function(t) t$id, character(1)))
  list(page = page, terms = terms)
}

glossary_json_text <- function(data) {
  as.character(jsonlite::toJSON(data, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null"))
}

# ---- the three outputs, as text ---------------------------------------------------------------
glossary_page_text <- function(g, ex) {
  paste0(
    "<!-- Generated by scripts/build_glossary.R from glossary/terms.yml and glossary/examples.json. Do not edit. -->\n",
    "```{=html}\n", glossary_fragment(g, ex), "\n",
    "<script src=\"lib/glossary-page.js\" defer></script>\n```\n")
}

GLOSSARY_GENERATED_NOTE <- "<!-- Generated by scripts/build_glossary.R from glossary/terms.yml and glossary/examples.json. Do not edit. -->\n"

# One renderer for both pages. share = FALSE: a whole document (the standalone
# page). share = TRUE: the same title, style, header, content and scripts with
# no document wrapper and no link to a dashboard-only page, for a host that adds
# its own skeleton (the shared Artifact). The page name is g$title in both.
glossary_standalone_text <- function(g, ex, css, popups_js, page_js, share = FALSE) {
  data <- glossary_popup_data(g, ex, page = "")
  json <- gsub("</", "<\\/", glossary_json_text(data), fixed = TRUE)
  name <- gl_h(g$title)
  style <- paste0("<style>\n", css, "\n", GLOSSARY_GUTTER_CSS, "\n</style>\n")
  body <- paste0(
    "<header class=\"topnav\"><div class=\"topnav-inner\"><span class=\"brand\">", name, "</span></div></header>\n",
    glossary_fragment(g, ex, dashboard_links = !share), "\n",
    "<script id=\"glossary-data\" type=\"application/json\">\n", json, "\n</script>\n",
    "<script>\n", popups_js, "\n</script>\n<script>\n", page_js, "\n</script>\n")
  if (share) {
    return(paste0("<title>", name, "</title>\n", GLOSSARY_GENERATED_NOTE, style, body))
  }
  paste0(
    "<!doctype html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\">\n",
    "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n",
    "<title>", name, "</title>\n<link rel=\"icon\" href=\"data:,\">\n",
    GLOSSARY_GENERATED_NOTE, style, "</head>\n<body>\n", body, "</body>\n</html>\n")
}

# Problems with a share page's text (empty = fine): a document wrapper tag, or a
# link to a dashboard-only page.
glossary_share_problems <- function(html) {
  p <- character()
  m <- regmatches(html, gregexpr(GLOSSARY_WRAPPER_TAG_RE, html, perl = TRUE))[[1]]
  for (tag in unique(tolower(m))) p <- c(p, paste0("the share page contains the wrapper tag ", tag))
  if (grepl(paste0("href=\"", GLOSSARY_DASHBOARD_ONLY_LINK), html, fixed = TRUE)) {
    p <- c(p, paste0("the share page links to ", GLOSSARY_DASHBOARD_ONLY_LINK, ", a dashboard-only page"))
  }
  p
}

# Files under `root` whose text holds the page name typed out: the name has one
# home (terms.yml), so any other source or script that spells it is a defect.
# Generated outputs and the project's prose files (changelog, issues, readmes)
# are not sources of the name.
glossary_name_literals <- function(root, name) {
  dirs <- c("R", "scripts", "dashboard", "tests")
  files <- unlist(lapply(dirs, function(d) {
    list.files(file.path(root, d), pattern = "\\.(R|js|mjs|qmd|html|yml|css)$", recursive = TRUE, full.names = TRUE)
  }))
  files <- c(files, file.path(root, "config.R"), file.path(root, "_targets.R"))
  files <- files[file.exists(files) & !grepl("/(_site|\\.quarto)/", files)]
  generated <- file.path(root, c(GLOSSARY_JSON_PATH, GLOSSARY_PAGE_PATH))
  files <- setdiff(files, generated)
  hit <- vapply(files, function(f) {
    any(grepl(name, readLines(f, warn = FALSE, encoding = "UTF-8"), fixed = TRUE))
  }, logical(1))
  sub(paste0("^", normalizePath(root, mustWork = TRUE), "/?"), "", normalizePath(files[hit]))
}

# Everything `build_glossary.R --check` reports, as a character vector (empty =
# fine): stale or missing outputs, a share page with a wrapper tag or a
# dashboard-only link, and a typed copy of the page name.
glossary_check_problems <- function(root = ".") {
  p <- character()
  stale <- glossary_stale(root)
  if (length(stale) > 0) p <- c(p, paste("stale or missing:", paste(stale, collapse = ", ")))
  share <- file.path(root, GLOSSARY_SHARE_PATH)
  if (file.exists(share)) {
    p <- c(p, glossary_share_problems(paste(readLines(share, warn = FALSE, encoding = "UTF-8"), collapse = "\n")))
  }
  g <- read_glossary(file.path(root, GLOSSARY_TERMS_PATH))
  for (f in glossary_name_literals(root, g$title)) p <- c(p, paste("the page name is typed in", f))
  p
}

# Everything the build writes: named list path -> text. `root` is the project root.
glossary_outputs <- function(root = ".") {
  rd <- function(p) paste(readLines(file.path(root, p), warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  g <- read_glossary(file.path(root, GLOSSARY_TERMS_PATH))
  ex <- read_glossary_examples(file.path(root, GLOSSARY_EXAMPLES_PATH))
  assert_glossary(g, ex)
  out <- list()
  out[[GLOSSARY_JSON_PATH]] <- paste0(glossary_json_text(glossary_popup_data(g, ex, GLOSSARY_PAGE_FILE)), "\n")
  out[[GLOSSARY_PAGE_PATH]] <- glossary_page_text(g, ex)
  for (share in c(FALSE, TRUE)) {
    out[[if (share) GLOSSARY_SHARE_PATH else GLOSSARY_STANDALONE_PATH]] <- glossary_standalone_text(
      g, ex, rd("dashboard/css/dashboard.css"), rd("dashboard/lib/glossary-popups.js"),
      rd("dashboard/lib/glossary-page.js"), share = share)
  }
  out
}

write_text_utf8 <- function(path, text) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  writeBin(charToRaw(enc2utf8(text)), path)
  invisible(path)
}

build_glossary_files <- function(root = ".") {
  out <- glossary_outputs(root)
  for (p in names(out)) write_text_utf8(file.path(root, p), out[[p]])
  site <- file.path(root, dirname(GLOSSARY_SITE_STANDALONE))
  if (dir.exists(site)) {
    write_text_utf8(file.path(root, GLOSSARY_SITE_STANDALONE), out[[GLOSSARY_STANDALONE_PATH]])
  }
  names(out)
}

# Outputs on disk that differ from what the inputs now build: a stale output.
# Returns the paths; a missing output counts as stale.
glossary_stale <- function(root = ".") {
  out <- glossary_outputs(root)
  stale <- character()
  for (p in names(out)) {
    f <- file.path(root, p)
    on_disk <- if (file.exists(f)) rawToChar(readBin(f, "raw", file.size(f))) else NA_character_
    Encoding(on_disk) <- "UTF-8"
    if (is.na(on_disk) || !identical(on_disk, enc2utf8(out[[p]]))) stale <- c(stale, p)
  }
  stale
}
