testthat::local_edition(3)

dash_dir <- file.path(project_root, "dashboard")

test_that("one card passes, two stacked cards and a nested card fail", {
  one <- '<div class="wrap"><section class="card"><p>tabs</p></section></div>'
  expect_equal(nrow(find_stacked_cards(one)), 0)

  two <- '<div><section class="card">a</section>\n  <section class="card">b</section></div>'
  out <- find_stacked_cards(two)
  expect_equal(out$kind, "stacked")
  expect_snapshot(print(out$kind))

  nested <- '<div class="card"><div class="card inner">x</div></div>'
  expect_equal(find_stacked_cards(nested)$kind, "nested")
})

test_that("cards separated by a heading or prose are not stacked; a class like cardinal is not a card", {
  split <- '<section class="card">a</section><h2>Next</h2><section class="card">b</section>'
  expect_equal(nrow(find_stacked_cards(split)), 0)
  prose <- '<section class="card">a</section><p>text</p><section class="card">b</section>'
  expect_equal(nrow(find_stacked_cards(prose)), 0)
  word <- '<div class="cardinal">a</div><div class="cardinal">b</div>'
  expect_equal(nrow(find_stacked_cards(word)), 0)
})

test_that("a stacked pair inside script text or a comment is ignored", {
  hidden <- '<script>var s = "<div class=\\"card\\"></div><div class=\\"card\\"></div>";</script><!-- <div class="card"></div><div class="card"></div> -->'
  expect_equal(nrow(find_stacked_cards(hidden)), 0)
})

test_that("a number typed into prose fails; a number from data, code or the header does not", {
  qmd <- c(
    "---", 'title: "Sector 98"', "---", "",
    "Plain prose with no figures.",
    "The sector has 1000 stars.",
    "Call `charts.mountPage(5)` and see [docs](https://example.org/v2).",
    "```{ojs}", "x = 42", "```",
    "```{=html}", '<p class="question">Is it 3 or 4?</p>', '<p>All good, <code>?tic=12</code>.</p>', "```"
  )
  hits <- find_typed_numbers_qmd(qmd)
  expect_equal(hits$line, c(6L, 12L))
  expect_snapshot(print(hits))
})

test_that("the allow-list lets a number through only with a stated reason", {
  qmd <- c("The sector has 1000 stars.", "Step 2 of the method.")
  allow <- data.frame(pattern = "Step 2", reason = "a step label, not a data value", stringsAsFactors = FALSE)
  expect_equal(find_typed_numbers_qmd(qmd, allow)$line, 1L)
  no_reason <- data.frame(pattern = "Step 2", reason = " ", stringsAsFactors = FALSE)
  expect_error(find_typed_numbers_qmd(qmd, no_reason), "reason")
  expect_snapshot(error = TRUE, find_typed_numbers_qmd(qmd, no_reason))
})

test_that("sentences in JavaScript: typed numbers fail, computed ones and code strings pass", {
  js <- c(
    "// a comment with 99 in it is not shown to a reader",
    'const a = `n = ${fmt.int(n)} stars were searched in this sector`;',
    'const b = `about 8 stars are expected by chance`;',
    "const url = `https://example.org/npm/pkg@1.2.3/+esm`;",
    'const path = "M7 2 L12 12 L2 12 Z";',
    'const c = "the sector holds " + n + " stars";'
  )
  hits <- find_typed_numbers_js(js)
  expect_equal(hits$line, 3L)
  expect_match(hits$text, "about 8 stars")
})

test_that("a CDN URL needs an exact version, typed or from VERSIONS", {
  good <- c('import("https://cdn.jsdelivr.net/npm/@duckdb/duckdb-wasm@1.29.0/+esm")',
            "`https://cdn.jsdelivr.net/npm/@observablehq/plot@${VERSIONS.plot}/+esm`")
  expect_length(find_unpinned_cdn(good), 0)
  bad <- c('"https://cdn.jsdelivr.net/npm/d3/+esm"', '"https://cdn.jsdelivr.net/npm/d3@7/+esm"',
           '"https://cdn.jsdelivr.net/npm/d3@latest/+esm"')
  expect_length(find_unpinned_cdn(bad), 3)
  v <- js_versions('export const VERSIONS = { duckdbWasm: "1.29.0", plot: "0.6" };')
  expect_equal(unname(v), c("1.29.0", "0.6"))
  expect_equal(names(v)[!grepl("^[0-9]+\\.[0-9]+\\.[0-9]+$", v)], "plot")
})

test_that("a small table read through registerFileURL is named; the lazy cadences read and comments are not", {
  slow <- c(
    "for (const t of TABLES) {",
    "  await db.registerFileURL(`${t}.parquet`, `${HF_BASE}${t}.parquet`, proto, false);",
    "}",
    '// a comment that mentions registerFileURL(x) is not a call',
    'cadences = db.registerFileURL("cadences_10min.parquet", url, proto, false);'
  )
  hits <- find_url_registered_tables(slow)
  expect_length(hits, 1)
  expect_snapshot(cat(gsub("\\s+", " ", hits), "\n"))
  expect_length(find_url_registered_tables(slow[4:5]), 0)
  # the shipped sources read no small table by URL (the falsification: the same
  # file with the original loop planted back must be named)
  shipped <- readLines(file.path(dash_dir, "lib", "dash.js"), warn = FALSE)
  expect_length(find_url_registered_tables(shipped), 0)
  expect_length(find_url_registered_tables(c(shipped, slow[1:3])), 1)
})

test_that("scripts and stylesheets may only come from the allowed hosts", {
  ok <- paste('<script src="https://cdn.jsdelivr.net/npm/x@1.0.0/a.js"></script>',
              '<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Oswald">',
              '<link rel="stylesheet" href="css/dashboard.css"><a href="https://example.org/">link</a>')
  expect_length(find_external_hosts(ok), 0)
  bad <- paste('<script src="https://evil.example/x.js"></script>',
               '<link rel="stylesheet" href="https://cdnjs.cloudflare.com/x.css">')
  expect_equal(find_external_hosts(bad), c("evil.example", "cdnjs.cloudflare.com"))
})

test_that("css tokens: the shipped sheet is clean, and planted faults are named", {
  css <- readLines(file.path(dash_dir, "css", "dashboard.css"), warn = FALSE)
  expect_identical(css_token_problems(css), character(0))

  broken <- gsub("--accent: #4fd8c4;", "", paste(css, collapse = "\n"), fixed = TRUE)
  broken <- paste0(broken, "\n.x { color: #123456; }\n")
  expect_snapshot(cat(css_token_problems(broken), sep = "\n"))

  expect_match(css_token_problems(":root { --a: #fff; }"), "prefers-color-scheme", all = FALSE)
})

test_that("css tokens: the two dark blocks must agree", {
  css <- paste(readLines(file.path(dash_dir, "css", "dashboard.css"), warn = FALSE), collapse = "\n")
  # change one value in the forced block only (its copy is the second occurrence)
  parts <- strsplit(css, "--ink-3: #cdd3e5;", fixed = TRUE)[[1]]
  expect_length(parts, 3L)
  skewed <- paste0(parts[1], "--ink-3: #cdd3e5;", parts[2], "--ink-3: #cdd3e6;", parts[3])
  found <- css_token_problems(skewed)
  expect_length(found, 1L)
  expect_match(found, "--ink-3 differs between the dark blocks", fixed = TRUE)
  # a token present in one dark block only
  one_sided <- sub("--accent-ink: #aaf1e5;", "", css, fixed = TRUE)
  expect_match(css_token_problems(one_sided), "differs between the dark blocks", all = FALSE)
})

test_that("dark mode: every ink token is at or above the lightness floor; a darker one is named", {
  css <- paste(readLines(file.path(dash_dir, "css", "dashboard.css"), warn = FALSE), collapse = "\n")
  expect_identical(css_dark_ink_problems(css), character(0))
  expect_equal(hex_lightness("#ffffff"), 1)
  expect_equal(hex_lightness("#000000"), 0)
  # the old secondary ink (lightness about 0.79) in both dark blocks: two problems, each naming --ink-3
  old <- gsub("--ink-3: #[0-9a-f]{6};", "--ink-3: #b8c1da;", css)   # the light block's copy too; only the dark ones are checked
  dark_media <- css_tokens(css_block(old, "@media (prefers-color-scheme: dark)"))
  expect_identical(unname(dark_media[["--ink-3"]]), "#b8c1da")
  found <- css_dark_ink_problems(old)
  expect_length(found, 2L)
  expect_match(found, "^--ink-3: #b8c1da has lightness 0\\.788")
  # a block the check cannot find is a problem, not a pass
  expect_match(css_dark_ink_problems(":root { --ink: #000000; }"), "cannot be checked", all = FALSE)
})

test_that("the shipped dashboard sources pass every build check", {
  found <- check_dashboard(dash_dir, site = NULL)
  expect_identical(nrow(found), 0L, info = paste(found$detail, collapse = "; "))
})

test_that("the rendered site passes the page checks (when it has been rendered)", {
  skip_if_not(dir.exists(file.path(dash_dir, "_site")), "run scripts/build_dashboard.R first")
  found <- check_dashboard(dash_dir)
  expect_identical(nrow(found), 0L, info = paste(found$detail, collapse = "; "))
})

test_that("the run-log rows of a build use the shared columns and the dashboard stage", {
  rows <- dashboard_run_log_rows("dashboard-x", 12.5, 0.4, 3.2e6, "abc123", "2026-10-29T00:00:00Z")
  expect_identical(names(rows), RUN_LOG_COLUMNS[RUN_LOG_COLUMNS %in% names(rows)])
  expect_setequal(rows$step, c("dashboard:render", "dashboard:site", "dashboard:checks"))
  expect_true(all(rows$stage == "dashboard"))
  expect_equal(rows$seconds_sum[rows$step == "dashboard:render"], 12.5)
  expect_equal(rows$bytes_out[rows$step == "dashboard:site"], 3.2e6)
  d <- withr::local_tempdir()
  writeBin(raw(10), file.path(d, "a"))
  dir.create(file.path(d, "sub"))
  writeBin(raw(5), file.path(d, "sub", "b"))
  expect_equal(dir_bytes(d), 15)
})

test_that("every page is linked from the nav and rendered; a missing link or page is named", {
  nav <- '<nav class="pills"><a class="pill" href="index.html">S</a><a class="pill" href="control.html">C</a></nav>'
  pages <- list(sector = list(file = "index.qmd"), control = list(file = "control.qmd"),
                star = list(file = "star.qmd"))
  expect_identical(find_unlinked_pages(nav, pages), "star.html")
  expect_length(find_unlinked_pages(nav, pages[1:2]), 0)
  # the shipped nav links every page, the positive-control page among them
  expect_true("control" %in% names(DASHBOARD_PAGES))
  expect_length(find_unlinked_pages(readLines(file.path(dash_dir, "_nav.html")), DASHBOARD_PAGES), 0)
  # check_dashboard reports a page the rendered site lacks
  d <- withr::local_tempdir()
  file.copy(list.files(dash_dir, full.names = TRUE, pattern = "\\.(qmd|html|csv|json)$"), d)
  dir.create(file.path(d, "lib")); dir.create(file.path(d, "css")); dir.create(file.path(d, "_site"))
  file.copy(list.files(file.path(dash_dir, "lib"), full.names = TRUE), file.path(d, "lib"))
  file.copy(file.path(dash_dir, "css", "dashboard.css"), file.path(d, "css"))
  for (p in DASHBOARD_PAGES) writeLines("<p>x</p>", file.path(d, "_site", sub("\\.qmd$", ".html", p$file)))
  expect_identical(nrow(check_dashboard(d)), 0L)
  file.remove(file.path(d, "_site", "control.html"))
  found <- check_dashboard(d)
  expect_identical(found$check, "page not rendered")
  expect_identical(found$file, "control.html")
  # a page's question lives in its front matter and reaches the page through the shared shell: a number typed
  # there is still found
  star <- readLines(file.path(d, "star.qmd"), warn = FALSE)
  writeLines(sub("^question: \"What", "question: \"In 3 days, what", star), file.path(d, "star.qmd"))
  found <- check_dashboard(d, site = NULL)
  expect_identical(found$check, "typed number in prose")
  expect_identical(found$file, "star.qmd")
  expect_match(found$detail, "In 3 days", fixed = TRUE)
})

# ---- one type scale, no text under 12 pt (16 px) ------------------------------------------------
test_that("the type scale: the shipped sheet is clean, and each planted fault is named", {
  css <- paste(readLines(file.path(dash_dir, "css", "dashboard.css"), warn = FALSE), collapse = "\n")
  art <- paste(readLines(file.path(dash_dir, "css", "artifact.css"), warn = FALSE), collapse = "\n")
  expect_identical(css_type_scale_problems(paste(css, art, sep = "\n")), character(0))

  # the smallest token under 16 px at the default base
  small <- sub("--fs-xs: max(16px, 0.64rem);", "--fs-xs: 0.3rem;", css, fixed = TRUE)   # 12 px at the 40 px default
  expect_match(css_type_scale_problems(small), "--fs-xs", all = FALSE)
  # a literal size beside the tokens
  lit <- paste0(css, "\n.x { font-size: 0.6875rem; }\n")
  expect_match(css_type_scale_problems(lit), "font-size: 0.6875rem", all = FALSE, fixed = TRUE)
  # a size set through the font shorthand
  sh <- paste0(css, "\n.y { font: 11px sans-serif; }\n")
  expect_match(css_type_scale_problems(sh), "font: 11px", all = FALSE, fixed = TRUE)
  # a token the check cannot read is a problem, not a pass
  odd <- sub("--fs-small: max(16px, 0.8rem);", "--fs-small: calc(1vw + 4px);", css, fixed = TRUE)
  expect_match(css_type_scale_problems(odd), "--fs-small", all = FALSE)
  # no base token at all: the scale cannot be evaluated
  expect_match(css_type_scale_problems(":root { --fs-small: 1rem; }"), "--fs-base", all = FALSE)
})

test_that("the type scale's floor holds at every base the text-size buttons allow", {
  css <- paste(readLines(file.path(dash_dir, "css", "dashboard.css"), warn = FALSE), collapse = "\n")
  js <- paste(readLines(file.path(dash_dir, "lib", "textsize.js"), warn = FALSE), collapse = "\n")
  num <- function(name, txt) as.numeric(sub(sprintf("^.*%s = ([0-9.]+);.*$", name), "\\1", regmatches(txt, regexpr(sprintf("%s = [0-9.]+;", name), txt))))
  default <- as.numeric(sub("^--fs-base:\\s*([0-9.]+)px;$", "\\1", regmatches(css, regexpr("--fs-base:\\s*[0-9.]+px;", css))))
  ratio <- num("RATIO", js); down <- num("STEPS_DOWN", js); up <- num("STEPS_UP", js)
  # the range the buttons allow is derived from the stylesheet default, not typed in the script
  lo <- round(default / ratio^down)
  hi <- round(default * ratio^up)
  expect_false(grepl("MIN_PX = [0-9]+;|MAX_PX = [0-9]+;", js), info = "no literal size limits in textsize.js")
  expect_true(is.finite(lo) && is.finite(hi) && lo < hi)
  for (base in c(lo, hi)) {
    expect_identical(css_type_scale_problems(css, base_px = base), character(0), info = paste("base", base))
  }
  # a floor-less token fails at the smallest base the buttons allow
  floorless <- sub("--fs-xs: max(16px, 0.64rem);", "--fs-xs: 0.5rem;", css, fixed = TRUE)   # 12.5 px at the 25 px minimum, 20 px at the default
  expect_match(css_type_scale_problems(floorless, base_px = lo), "--fs-xs", all = FALSE)
})

# ---- the chart sources: an entry module and the local modules it imports ----------------------
write_js <- function(dir, files) {
  for (f in names(files)) {
    dir.create(dirname(file.path(dir, f)), recursive = TRUE, showWarnings = FALSE)
    writeLines(files[[f]], file.path(dir, f))
  }
  invisible(dir)
}

test_that("a module that imports nothing is its own closure", {
  d <- write_js(withr::local_tempdir(), list(a.js = "export const a = 1;"))
  expect_identical(basename(js_module_closure(file.path(d, "a.js"))), "a.js")
})

test_that("a chain of imports and re-exports is followed, in order, each module once", {
  d <- write_js(withr::local_tempdir(), list(
    a.js = c("import {", "  b1, b2,", "} from \"./b.js\";", "import { c } from './c.js';", "export const a = b1 + c;"),
    b.js = c("export { c as b1 } from \"./c.js\";", "export * from \"./sub/d.js\";", "export const b2 = 2;"),
    c.js = "export const c = 3;",
    `sub/d.js` = c("import { e } from \"../e.js\";", "export const d = e;"),
    e.js = "export const e = 5;"))
  expect_identical(basename(js_module_closure(file.path(d, "a.js"))), c("a.js", "b.js", "c.js", "d.js", "e.js"))
})

test_that("a cycle ends: each module of the cycle is listed once", {
  d <- write_js(withr::local_tempdir(), list(
    a.js = c("import { b } from \"./b.js\";", "export const a = 1;"),
    b.js = c("import { a } from \"./a.js\";", "export const b = 2;")))
  expect_identical(basename(js_module_closure(file.path(d, "a.js"))), c("a.js", "b.js"))
})

test_that("an import of a missing file is an error naming the file and its importer", {
  d <- write_js(withr::local_tempdir(), list(
    a.js = c("import { b } from \"./b.js\";"),
    b.js = c("import { gone } from \"./gone.js\";")))
  expect_error(js_module_closure(file.path(d, "a.js")), "gone\\.js")
  expect_error(js_module_closure(file.path(d, "a.js")), "b\\.js")
  expect_error(js_module_closure(file.path(d, "missing.js")), "missing\\.js")
})

test_that("bare, URL and dynamic imports, and imports in comments, are not followed", {
  d <- write_js(withr::local_tempdir(), list(a.js = c(
    "import test from \"node:test\";",
    "import * as Plot from \"https://cdn.jsdelivr.net/npm/@observablehq/plot@0.6.16/+esm\";",
    "import \"lodash\";",
    "// import { x } from \"./commented.js\";",
    "const live = () => import(\"./backend-live.js\");",
    "export { live };")))
  expect_identical(basename(js_module_closure(file.path(d, "a.js"))), "a.js")
})

test_that("a side-effect import of a local module is followed", {
  d <- write_js(withr::local_tempdir(), list(a.js = "import \"./b.js\";", b.js = "window.b = 1;"))
  expect_identical(basename(js_module_closure(file.path(d, "a.js"))), c("a.js", "b.js"))
})

test_that("the chart sources are lib/charts.js and the charts-*.js modules it reaches, not the shared helpers", {
  d <- write_js(withr::local_tempdir(), list(
    `lib/charts.js` = c("import { el } from \"./dash.js\";", "import { renderX } from \"./charts-x.js\";"),
    `lib/charts-x.js` = c("import { el } from \"./dash.js\";", "import { y } from \"./charts-y.js\";", "function renderX() {}", "export { renderX };"),
    `lib/charts-y.js` = "export const y = 1;",
    `lib/charts-unused.js` = "export const z = 1;",
    `lib/dash.js` = "export const el = 1;"))
  expect_identical(basename(chart_sources(d)), c("charts.js", "charts-x.js", "charts-y.js"))
  # the shipped dashboard: the entry module comes first
  expect_identical(basename(chart_sources(dash_dir))[1], "charts.js")
})

test_that("every lib/charts*.js file of the shipped dashboard is reached from charts.js, so every scan sees it", {
  on_disk <- list.files(file.path(dash_dir, "lib"), pattern = CHART_MODULE_PATTERN)
  expect_gt(length(on_disk), 1)   # the split exists: an entry module and at least one part
  expect_setequal(basename(chart_sources(dash_dir)), on_disk)
})
