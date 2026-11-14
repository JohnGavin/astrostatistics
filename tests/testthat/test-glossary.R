testthat::local_edition(3)

# ISSUES.md #19. The glossary: glossary/terms.yml (the one home of the text),
# glossary/examples.json (the worked examples, written by the `glossary_examples`
# target), and the outputs built from them.

gl_root <- project_root
gl <- read_glossary(file.path(gl_root, GLOSSARY_TERMS_PATH))
gl_ex <- read_glossary_examples(file.path(gl_root, GLOSSARY_EXAMPLES_PATH))
gl_ids <- vapply(gl$terms, function(t) t$id, character(1))
rd_lines <- function(p) paste(readLines(file.path(gl_root, p), warn = FALSE, encoding = "UTF-8"), collapse = "\n")
mutate_term <- function(id, f) {
  g <- gl
  i <- match(id, gl_ids)
  g$terms[[i]] <- f(g$terms[[i]])
  g
}

# ---- schema -----------------------------------------------------------------------------------
test_that("the real glossary has no problems and has the seed terms", {
  expect_identical(validate_glossary(gl, gl_ex), character(0))
  seeds <- c("tess", "sector", "qlp", "mast", "tic", "tic-version", "gaia", "gaia-dr3", "gaia-dr2", "flame",
             "gsp-phot", "ruwe", "parallax", "parsec", "apparent-magnitude", "absolute-magnitude",
             "luminosity", "solar-radius", "jupiter-radius", "teff", "spectral-type", "exofop", "toi", "ctoi",
             "cds", "vizier", "simbad", "tap-adql", "light-curve", "cadence", "flux", "transit", "depth",
             "period", "epoch-t0", "duration", "phase-fold", "bls", "snr", "peak-rank", "harmonic-alias",
             "flipped-light-curve", "noise-cutoff", "percentile", "injection-recovery", "positive-control",
             "odd-even-test", "events-with-data", "segment", "segment-edge-trim", "momentum-dump",
             "quality-flags", "variable-star", "eclipsing-binary", "pre-registration", "zenodo",
             "indeterminate", "targets", "crew", "nix-rix", "reticulate", "astropy", "parquet", "duckdb",
             "hugging-face", "ojs", "ragg")
  expect_identical(setdiff(seeds, gl_ids), character(0))
  expect_identical(sort(unique(vapply(gl$terms, function(t) t$category, character(1)))), sort(unlist(gl$categories)))
})

test_that("a broken id, a missing field, a non-https link and a typed number each fail validation", {
  # a body link to an id that does not exist
  g1 <- mutate_term("mast", function(t) {
    t$body <- paste(t$body, "See [nothing](#term-no-such-term).")
    t
  })
  expect_match(validate_glossary(g1, gl_ex), "links to unknown term 'no-such-term'", all = FALSE)
  # see_also to an id that does not exist
  g2 <- mutate_term("mast", function(t) {
    t$see_also <- c(t$see_also, "no-such-term")
    t
  })
  expect_match(validate_glossary(g2, gl_ex), "see_also 'no-such-term' is not a term", all = FALSE)
  # a required field removed
  g3 <- mutate_term("mast", function(t) {
    t$short <- NULL
    t
  })
  expect_match(validate_glossary(g3, gl_ex), "missing or empty field 'short'", all = FALSE)
  # an empty links list, and an http link
  g4 <- mutate_term("mast", function(t) {
    t$links <- list(list(label = "x", url = "http://example.org/"))
    t
  })
  expect_match(validate_glossary(g4, gl_ex), "is not an https address", all = FALSE)
  g5 <- mutate_term("mast", function(t) {
    t$links <- list()
    t
  })
  expect_match(validate_glossary(g5, gl_ex), "missing or empty field 'links'", all = FALSE)
  # a number typed into the text
  g6 <- mutate_term("mast", function(t) {
    t$body <- paste(t$body, "It holds 42 missions.")
    t
  })
  expect_match(validate_glossary(g6, gl_ex), "the number '42' is typed", all = FALSE)
  # a placeholder with no value
  ex7 <- gl_ex
  ex7$values$cutoff <- NULL
  expect_match(validate_glossary(gl, ex7), "placeholder \\{\\{cutoff\\}\\} has no value", all = FALSE)
  # a duplicate id, an unknown category, a formula that is not a formula entry, an unknown field
  g8 <- gl
  g8$terms[[2]]$id <- g8$terms[[1]]$id
  expect_match(validate_glossary(g8, gl_ex), "used more than once", all = FALSE)
  g9 <- mutate_term("mast", function(t) {
    t$category <- "No such category"
    t
  })
  expect_match(validate_glossary(g9, gl_ex), "is not in categories", all = FALSE)
  g10 <- mutate_term("depth", function(t) {
    t$formula <- "mast"
    t
  })
  expect_match(validate_glossary(g10, gl_ex), "is not in the category", all = FALSE)
  g11 <- mutate_term("mast", function(t) {
    t$shortt <- "typo"
    t
  })
  expect_match(validate_glossary(g11, gl_ex), "unknown field shortt", all = FALSE)
  # a formula entry without a worked example
  ex12 <- gl_ex
  ex12$examples[["formula-snr"]] <- NULL
  expect_match(validate_glossary(gl, ex12), "formula entry 'formula-snr' has no worked example", all = FALSE)
})

test_that("a number allow-list entry needs a reason; an allowed number passes, an unlisted one fails", {
  expect_identical(glossary_numbers("DR3 and M_G and TIC 8.2 and 2457000 and `x1 2`."), c("8.2", "2457000"))
  g <- gl
  g$number_allow <- list(list(pattern = "^8\\.2$"))
  expect_match(validate_glossary(g, gl_ex), "number_allow entry needs a pattern and a reason", all = FALSE)
  g2 <- gl
  g2$number_allow <- NULL
  expect_match(validate_glossary(g2, gl_ex), "the number '8.2' is typed", all = FALSE)
})

test_that("the build refuses an invalid glossary", {
  g <- mutate_term("mast", function(t) {
    t$body <- paste(t$body, "[x](#term-gone)")
    t
  })
  expect_error(assert_glossary(g, gl_ex), "problem")
})

# ---- the formulas ---------------------------------------------------------------------------
test_that("each formula function gives the textbook value on a simple input, and NA on a bad one", {
  expect_equal(distance_pc_from_parallax(2), 500)
  expect_equal(max_star_radius_rsun(0.01, 2, 0.1), 2)
  expect_equal(luminosity_from_abs_mag(4.67, 4.67), 1)
  expect_equal(luminosity_from_abs_mag(-0.33, 4.67), 100) # five magnitudes brighter = 100 times
  expect_equal(teff_needed_k(16, 4, 5000), 5000) # L = 16, R = 4: same surface flux as the Sun
  expect_equal(snr_from_depth(0.01, 0.001), 10)
  expect_equal(noise_cutoff_snr(0:100, 0.99), 99)
  expect_true(is.na(distance_pc_from_parallax(-1)))
  expect_true(is.na(max_star_radius_rsun(0, 2, 0.1)))
  expect_true(is.na(teff_needed_k(1, 0, 5772)))
  expect_true(is.na(snr_from_depth(0.01, 0)))
  expect_true(is.na(noise_cutoff_snr(numeric(), 0.99)))
})

# ---- the worked examples --------------------------------------------------------------------
gl_cases <- function() {
  out <- list()
  for (id in names(gl_ex$examples)) {
    for (k in seq_along(gl_ex$examples[[id]]$cases)) {
      out[[length(out) + 1L]] <- list(id = id, k = k, cs = gl_ex$examples[[id]]$cases[[k]])
    }
  }
  out
}
gl_args <- function(args) lapply(args, function(a) if (is.list(a)) unlist(a) else a)

test_that("every worked example equals its formula function applied to the recorded inputs", {
  cases <- gl_cases()
  expect_gte(length(cases), 8L)
  for (cc in cases) {
    got <- gl_eval(cc$cs$fn, gl_args(cc$cs$args), cc$cs$pick)
    expect_equal(got, cc$cs$result$value, tolerance = 1e-12, info = paste(cc$id, cc$k))
    expect_identical(gl_fmt(got, 4L) == cc$cs$result$shown || gl_fmt(got, 5L) == cc$cs$result$shown, TRUE,
                     info = paste("shown value of", cc$id, cc$k))
    expect_true(isTRUE(cc$cs$check$ok), info = paste(cc$id, cc$k))
    expect_equal(got, cc$cs$check$pipeline_value, tolerance = cc$cs$check$tolerance * 10, info = paste(cc$id, cc$k))
  }
})

test_that("the control's radius example is the control table's implied radius; the other examples equal the follow-up table", {
  store <- file.path(gl_root, "_targets")
  skip_if_not(dir.exists(store) && file.exists(file.path(store, "meta", "meta")),
              "no targets store here (the stored comparison is checked by the target itself)")
  controls <- targets::tar_read(controls, store = store)
  followup <- targets::tar_read(followup, store = store)
  threshold <- targets::tar_read(threshold, store = store)
  a <- gl_ex$examples[["formula-radius-from-depth"]]$cases[[1]]
  expect_equal(gl_eval(a$fn, gl_args(a$args), a$pick), controls$implied_radius_earth[1], tolerance = 1e-12)
  b <- gl_ex$examples[["formula-radius-from-depth"]]$cases[[2]]
  expect_equal(gl_eval(b$fn, gl_args(b$args), b$pick), followup$rstar_max_planet_rsun, tolerance = 1e-12)
  t <- gl_ex$examples[["formula-stefan-boltzmann"]]$cases[[1]]
  expect_equal(gl_eval(t$fn, gl_args(t$args), t$pick), followup$teff_needed_k, tolerance = 1e-12)
  s <- gl_ex$examples[["formula-noise-cutoff"]]$cases[[1]]
  expect_equal(gl_eval(s$fn, gl_args(s$args), s$pick), threshold$value[threshold$metric == "flipped_q99"], tolerance = 1e-12)
})

test_that("a worked example that differs from the stored value is caught", {
  c0 <- gl_ex$examples[["formula-snr"]]$cases[[1]]
  args <- gl_args(c0$args)
  args$depth <- args$depth * 1.01
  expect_gt(abs(gl_eval(c0$fn, args, c0$pick) - c0$result$value) / c0$result$value, 1e-3)
  chk <- gl_check("stored", c0$check$pipeline_value, c0$check$pipeline_value * 1.01)
  expect_false(chk$ok)
  expect_true(gl_check("stored", c0$check$pipeline_value, c0$check$pipeline_value)$ok)
})

test_that("the headline numbers are the ones plan 0016 quotes (largest star, hottest bound) and the noise cutoff", {
  v <- gl_ex$values
  case_b <- gl_ex$examples[["formula-radius-from-depth"]]$cases[[2]]
  expect_identical(v$rstar_max, gl_fmt(case_b$check$pipeline_value, 3L))
  expect_identical(v$teff_bound, "12,000")
  expect_identical(v$cutoff, "52.04")
  expect_identical(v$rjup_max, "2")
})

test_that("the constants table lists the pipeline's constant next to astropy's, with the difference", {
  tab <- gl_ex$examples[["formula-constants"]]$table
  expect_gte(length(tab), 4L)
  for (r in tab) {
    expect_lt(abs(r$rel_diff - (r$pipeline_value - r$astropy_value) / r$astropy_value), 1e-12)
    expect_match(r$astropy_name, "[A-Za-z]")
    expect_match(r$astropy_reference, "[A-Za-z]")
  }
  sun <- Filter(function(r) r$astropy_name == "R_sun", tab)[[1]]
  expect_equal(sun$pipeline_value, R_SUN_M)
  expect_equal(sun$rel_diff, 0)
  earth <- Filter(function(r) r$astropy_name == "R_sun / R_earth", tab)[[1]]
  expect_equal(earth$pipeline_value, SOLAR_TO_EARTH_RADII)
  expect_lt(abs(earth$rel_diff), 1e-9)
})

test_that("astropy's own constants are what the table says (a live read, not the stored file)", {
  skip_if_not(reticulate::py_module_available("astropy"), "astropy is not available here")
  k <- astropy_constant("R_sun")
  tab <- gl_ex$examples[["formula-constants"]]$table
  sun <- Filter(function(r) r$astropy_name == "R_sun", tab)[[1]]
  expect_equal(k$value, sun$astropy_value)
  expect_equal(astropy_distance_pc(2), 500, tolerance = 1e-9)
})

# ---- the outputs ----------------------------------------------------------------------------
test_that("the committed outputs are up to date with terms.yml and examples.json", {
  expect_identical(glossary_stale(gl_root), character(0))
})

test_that("a changed term makes the outputs stale (the staleness check can fail)", {
  tmp <- withr::local_tempdir()
  for (p in c(GLOSSARY_TERMS_PATH, GLOSSARY_EXAMPLES_PATH, "dashboard/css/dashboard.css",
              "dashboard/lib/glossary-popups.js", "dashboard/lib/glossary-page.js",
              GLOSSARY_JSON_PATH, GLOSSARY_PAGE_PATH, GLOSSARY_STANDALONE_PATH, GLOSSARY_SHARE_PATH)) {
    dir.create(file.path(tmp, dirname(p)), recursive = TRUE, showWarnings = FALSE)
    file.copy(file.path(gl_root, p), file.path(tmp, p))
  }
  expect_identical(glossary_stale(tmp), character(0))
  txt <- readLines(file.path(tmp, GLOSSARY_TERMS_PATH), warn = FALSE, encoding = "UTF-8")
  i <- grep("short: \"NASA's archive", txt, fixed = TRUE)
  txt[i] <- sub("NASA's archive", "A changed archive", txt[i], fixed = TRUE)
  writeLines(txt, file.path(tmp, GLOSSARY_TERMS_PATH))
  expect_setequal(glossary_stale(tmp), c(GLOSSARY_JSON_PATH, GLOSSARY_PAGE_PATH, GLOSSARY_STANDALONE_PATH, GLOSSARY_SHARE_PATH))
  # a missing output is stale too
  unlink(file.path(tmp, GLOSSARY_JSON_PATH))
  expect_true(GLOSSARY_JSON_PATH %in% glossary_stale(tmp))
})

test_that("the popup data has every term with a short line and links", {
  js <- jsonlite::read_json(file.path(gl_root, GLOSSARY_JSON_PATH))
  expect_identical(sort(names(js$terms)), sort(gl_ids))
  for (id in gl_ids) {
    t <- js$terms[[id]]
    expect_true(nzchar(t$short), info = id)
    expect_gte(length(t$links), 1L)
    expect_true(all(vapply(t$links, function(l) startsWith(l$url, "https://"), logical(1))), info = id)
    expect_false(grepl("{{", paste(t$term, t$short), fixed = TRUE), info = id)
  }
  # the formula link of a term points at a formula entry
  expect_identical(js$terms$depth$formula$id, "formula-radius-from-depth")
  expect_identical(js$page, GLOSSARY_PAGE_FILE)
})

test_that("the standalone page is self-contained, has every anchor, the title, dark mode and the worked-example numbers", {
  html <- paste(readLines(file.path(gl_root, GLOSSARY_STANDALONE_PATH), warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  expect_match(html, paste0("<title>", gl_h(gl$title), "</title>"), fixed = TRUE)
  expect_match(html, paste0("<span class=\"brand\">", gl_h(gl$title), "</span>"), fixed = TRUE)
  for (id in gl_ids) expect_true(grepl(paste0("id=\"term-", id, "\""), html, fixed = TRUE), info = id)
  # no external script, stylesheet or image
  expect_false(grepl("<script[^>]*\\bsrc=", html, perl = TRUE))
  expect_false(grepl("<link[^>]*rel=\"stylesheet\"", html, perl = TRUE))
  expect_false(grepl("<img\\b", html, perl = TRUE))
  expect_identical(find_external_hosts(html), character(0))
  # tokens, dark mode, explicit background, phone width
  expect_match(html, ":root {", fixed = TRUE)
  expect_match(html, "prefers-color-scheme: dark", fixed = TRUE)
  expect_match(html, "background: var(--bg)", fixed = TRUE)
  expect_match(html, "width=device-width", fixed = TRUE)
  expect_match(html, "id=\"glossary-data\"", fixed = TRUE)
  expect_identical(css_token_problems(rd_lines("dashboard/css/dashboard.css")), character(0))
  # every number of every worked example was inserted, as the target formatted it
  page <- rd_lines(GLOSSARY_PAGE_PATH)
  esc <- function(x) gl_h(x)
  for (cc in gl_cases()) {
    shown <- c(cc$cs$result$shown, cc$cs$check$shown, vapply(cc$cs$inputs, function(i) i$shown, character(1)))
    for (s in shown) {
      expect_true(grepl(esc(s), html, fixed = TRUE), info = paste(cc$id, "html", s))
      expect_true(grepl(esc(s), page, fixed = TRUE), info = paste(cc$id, "page", s))
    }
    for (s in unlist(cc$cs$steps)) expect_true(grepl(esc(s), html, fixed = TRUE), info = paste(cc$id, "step", s))
  }
})

test_that("the standalone page carries no number that is not from the examples, a reasoned allow-list entry, a citation label or a count", {
  html <- paste(readLines(file.path(gl_root, GLOSSARY_STANDALONE_PATH), warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  # the visible text: drop scripts, styles, MathML (symbolic constants of the formulas) and screen-reader copies
  body <- sub("(?s).*<body>", "", html, perl = TRUE)
  body <- gsub("(?s)<script\\b.*?</script>", " ", body, perl = TRUE)
  body <- gsub("(?s)<math\\b.*?</math>", " ", body, perl = TRUE)
  body <- gsub("(?s)<code>.*?</code>", " ", body, perl = TRUE)
  body <- gsub("(?s)<p class=\"sr-only\">.*?</p>", " ", body, perl = TRUE)
  body <- gsub("(?s)href=\"[^\"]*\"|aria-[a-z]+=\"[^\"]*\"|id=\"[^\"]*\"|tabindex=\"[^\"]*\"", " ", body, perl = TRUE)
  body <- gsub("<[^>]*>", " ", body)
  body <- gsub("&[a-z]+;", " ", body)
  found <- unique(glossary_numbers(body))
  # allowed: any token in a string of the examples file (shown values, steps, labels, notes)
  ex_text <- paste(unlist(gl_ex), collapse = "\n")
  from_examples <- unique(glossary_numbers(ex_text))
  # allowed: tokens of the example inputs (full numbers appear only as `shown`)
  labels <- unlist(lapply(gl$terms, function(t) vapply(t$links, function(l) l$label, character(1))))
  from_labels <- unique(glossary_numbers(paste(labels, collapse = "\n")))
  counts <- as.character(seq_len(length(gl_ids)))
  allow <- vapply(gl$number_allow, function(a) a$pattern, character(1))
  ok <- found %in% c(from_examples, from_labels, counts) |
    vapply(found, function(n) any(vapply(allow, grepl, logical(1), x = n)), logical(1))
  expect_identical(found[!ok], character(0))
})

# ---- the dashboard wiring ---------------------------------------------------------------------
test_that("every glossary link in the dashboard prose and scripts names a term, and the nav and footer load the glossary", {
  files <- c(list.files(file.path(gl_root, "dashboard"), pattern = "\\.qmd$", full.names = TRUE),
             list.files(file.path(gl_root, "dashboard", "lib"), pattern = "\\.js$", full.names = TRUE))
  used <- character()
  for (f in files) {
    txt <- paste(readLines(f, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
    used <- c(used, regmatches(txt, gregexpr("glossary\\.html#term-[a-z0-9-]+", txt))[[1]])
  }
  ids <- unique(sub("^glossary\\.html#term-", "", used))
  expect_gte(length(ids), 10L)
  expect_identical(setdiff(ids, gl_ids), character(0))
  expect_true(grepl("href=\"glossary.html\"", rd_lines("dashboard/_nav.html"), fixed = TRUE))
  expect_true(grepl("lib/glossary-popups.js", rd_lines("dashboard/_foot.html"), fixed = TRUE))
  expect_true(grepl("{{< include _glossary.md >}}", rd_lines("dashboard/glossary.qmd"), fixed = TRUE))
  expect_true(grepl("glossary.json", rd_lines("dashboard/_quarto.yml"), fixed = TRUE))
})

test_that("the glossary page and scripts pass the dashboard's own build checks", {
  expect_identical(nrow(find_typed_numbers_qmd(readLines(file.path(gl_root, "dashboard", "glossary.qmd")))), 0L)
  for (f in c("glossary-popups.js", "glossary-page.js")) {
    expect_identical(nrow(find_typed_numbers_js(readLines(file.path(gl_root, "dashboard", "lib", f)))), 0L, info = f)
  }
  found <- check_dashboard(file.path(gl_root, "dashboard"), site = NULL)
  expect_identical(found$check, character(0))
})

# ---- every technical label is a glossary link ---------------------------------------------------
label_allow <- function(...) {
  x <- c(...)
  stats::setNames(rep("a plain word, for the test", length(x)), x)
}

test_that("a label with no term is found; one with a term, an allowed one and a non-label object are not", {
  js <- c(
    '{ key: "period", label: "Period d", term: "period", num: true },',
    '{ key: "snr", label: "SNR", num: true },',
    '{ key: "metric", label: "Metric" },',
    '{ label: "star", value: fmt.id(tic) },',
    '{ label: "rank", term: "peak-rank", value: 1 },',
    '{ parts: [{ term: "depth", text: "depth" }, " "], label: "depth ppm", value: 3 },',
    'dataTable(cols, rows, { sortKey: "rank", label: "stars" });',
    '{ key: "n", label: "n", num: true }')
  hits <- find_unlinked_labels(js, label_allow("Metric", "n"))
  expect_identical(hits$label, c("SNR", "star"))
  expect_identical(hits$line, c(2L, 4L))
})

test_that("a label object split over lines is read as one, and the next object's term does not count (roborev 15341)", {
  # key on an earlier line, term on a later one: linked, no hit
  multi <- c('{',
             '  key: "period",',
             '  label: "Period d",',
             '  num: true,',
             '  term: "period"',
             '},')
  expect_identical(nrow(find_unlinked_labels(multi, label_allow())), 0L)
  # the same without its term: a hit, on the line of the label
  nolink <- multi[-5L]
  nolink[4L] <- "  num: true"
  hit <- find_unlinked_labels(nolink, label_allow())
  expect_identical(hit$label, "Period d")
  expect_identical(hit$line, 3L)
  # two objects on one line: the second one's term is in front of its label and must
  # not link the first one's label
  two <- '{ key: "snr", label: "SNR" }, { term: "depth", key: "d", label: "Depth" },'
  expect_identical(find_unlinked_labels(two, label_allow())$label, "SNR")
  # and across lines
  next_obj <- c('{ key: "snr", label: "SNR" },', '{ term: "depth", key: "d", label: "Depth" },')
  expect_identical(find_unlinked_labels(next_obj, label_allow())$label, "SNR")
})

test_that("braces inside strings, comments and regex literals do not move a label's window (roborev 15391)", {
  # a "{" in a string of the label's own object must not stretch the window over the next object's term
  str <- c('{ key: "snr", label: "SNR", hint: "{" },',
           '{ term: "depth", key: "d", label: "Depth" },')
  expect_identical(find_unlinked_labels(str, label_allow())$label, "SNR")
  # the same with a block comment, a line comment and a template literal
  blk <- c('{ key: "snr", label: "SNR", /* { */ num: true },',
           '{ term: "depth", key: "d", label: "Depth" },')
  expect_identical(find_unlinked_labels(blk, label_allow())$label, "SNR")
  cmt <- c('{ key: "snr", label: "SNR", // open {',
           '  num: true },',
           '{ term: "depth", key: "d", label: "Depth" },')
  expect_identical(find_unlinked_labels(cmt, label_allow())$label, "SNR")
  tpl <- c('{ key: "snr", label: "SNR", hint: `a { b` },',
           '{ term: "depth", key: "d", label: "Depth" },')
  expect_identical(find_unlinked_labels(tpl, label_allow())$label, "SNR")
  rx <- c('{ key: "snr", label: "SNR", re: /\\{+/ },',
          '{ term: "depth", key: "d", label: "Depth" },')
  expect_identical(find_unlinked_labels(rx, label_allow())$label, "SNR")
  # a "}" in a comment before the term must not end the window early: the label IS linked
  early <- c('{ key: "d", label: "Depth", // closes }',
             '  term: "depth" },')
  expect_identical(nrow(find_unlinked_labels(early, label_allow())), 0L)
  early_str <- '{ key: "d", label: "Depth", hint: "}", term: "depth" },'
  expect_identical(nrow(find_unlinked_labels(early_str, label_allow())), 0L)
  # division is not a regex literal: the braces around it still count
  div <- '{ key: "d", label: "Depth", num: a / b, term: "depth" },'
  expect_identical(nrow(find_unlinked_labels(div, label_allow())), 0L)
})

test_that("a label with no enclosing object is judged on its own line (roborev 15391)", {
  js <- c('x = { a: 1 };',
          'label: "SNR", key: "n"',
          '{ term: "depth" }')
  expect_identical(find_unlinked_labels(js, label_allow())$label, "SNR")
  expect_identical(find_unlinked_labels(js, label_allow())$line, 2L)
  # linked on its own line: no hit
  ok <- c('x = { a: 1 };', 'label: "SNR", key: "n", term: "snr"')
  expect_identical(nrow(find_unlinked_labels(ok, label_allow())), 0L)
})

test_that("a legend entry needs a term (a fourth item) unless its text is allowed", {
  js <- c('legend([["circle", "s-primary", "odd transits (binned)", "odd-even-test"], ["triangle", "s-secondary", "even transits (binned)"]]),',
          'legend([["circle", above ? "s-accent" : "s-primary", "this signal"], ["circle", "s-muted", `above the ${CUT.pct}% cutoff`]])')
  hits <- find_unlinked_labels(js, label_allow("this signal"))
  expect_identical(hits$label, c("even transits (binned)", "above the ${CUT.pct}% cutoff"))
})

test_that("the allow file needs a reason for every label", {
  d <- withr::local_tempdir()
  path <- file.path(d, "allow.json")
  writeLines('{"schema": 1, "labels": {"Metric": "a plain word", "Value": ""}}', path)
  expect_error(read_label_allow(path), "reason")
  writeLines('{"schema": 1, "labels": {"Metric": "a plain word"}}', path)
  expect_identical(names(read_label_allow(path)), "Metric")
  expect_error(read_label_allow(file.path(d, "missing.json")), "does not exist")
})

test_that("every label in the shipped scripts is linked or allowed; removing a term or an allow entry is caught", {
  allow <- read_label_allow(file.path(gl_root, LABEL_ALLOW_PATH))
  libs <- list.files(file.path(gl_root, "dashboard", "lib"), pattern = "\\.js$", full.names = TRUE)
  for (f in libs) {
    hits <- find_unlinked_labels(readLines(f, warn = FALSE, encoding = "UTF-8"), allow)
    expect_identical(nrow(hits), 0L, info = paste(basename(f), paste(hits$label, collapse = ", ")))
  }
  charts <- unlist(lapply(chart_sources(file.path(gl_root, "dashboard")), readLines, warn = FALSE, encoding = "UTF-8"))
  # planted fault 1: one column head loses its term
  broken <- sub('label: "Period d", term: "period"', 'label: "Period d"', charts, fixed = TRUE)
  expect_false(identical(broken, charts))
  expect_true("Period d" %in% find_unlinked_labels(broken, allow)$label)
  # planted fault 2: an allow entry is removed
  expect_true("Metric" %in% find_unlinked_labels(charts, allow[setdiff(names(allow), "Metric")])$label)
  # every term a label names is in the glossary
  ids <- unique(unlist(lapply(libs, function(f) find_glossary_term_refs(readLines(f, warn = FALSE, encoding = "UTF-8")))))
  expect_identical(setdiff(ids, gl_ids), character(0))
})

test_that("the owner's list of Top-signals labels each has a glossary term in the new glossary", {
  need <- c("tic", "peak-rank", "period", "depth", "ppm", "duration", "snr", "phase-fold", "odd-even-test", "noise-cutoff", "flipped-light-curve", "event")
  expect_identical(setdiff(need, gl_ids), character(0))
  # the signal page's chips and tab labels use them
  charts <- paste(unlist(lapply(chart_sources(file.path(gl_root, "dashboard")), readLines, warn = FALSE, encoding = "UTF-8")), collapse = "\n")
  for (id in c("tic", "peak-rank", "period", "depth", "ppm", "duration", "snr")) {
    expect_true(grepl(sprintf('term: "%s"', id), charts, fixed = TRUE), info = id)
  }
  cat <- read_catalogue(file.path(gl_root, "dashboard", "catalogue.csv"))
  sig <- cat[cat$page == "signal", ]
  expect_identical(sig$tab_term, c("phase-fold", "odd-even-test", "noise-cutoff", "event"))
})
