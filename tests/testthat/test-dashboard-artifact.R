testthat::local_edition(3)

# The single-page artifact build (R/dashboard_artifact.R). Every check is shown to
# pass on good input AND fail on a planted fault.

art_dir <- file.path(project_root, ARTIFACT_DIR)
allow_path <- file.path(project_root, LABEL_ALLOW_PATH)
dash_js <- paste(readLines(file.path(project_root, "dashboard", "lib", "dash.js"), warn = FALSE), collapse = "\n")

test_that("the artifact's table list is the dashboard's table list", {
  m <- regmatches(dash_js, regexpr("export const TABLES = \\[[^]]*\\]", dash_js))
  m <- gsub("//[^\n]*", "", m)   # comments inside the list
  js_tables <- regmatches(m, gregexpr('"[a-z_]+"', m))[[1]]
  js_tables <- gsub('"', "", js_tables)
  expect_setequal(ARTIFACT_TABLES, js_tables)
})

test_that("a table becomes columns, with one row, NA as null, and refuses what it cannot hold", {
  df <- data.frame(a = c(1, NA), b = c("x", "y"), c = c(TRUE, FALSE))
  j <- jsonlite::fromJSON(jsonlite::toJSON(artifact_table_json(df), na = "null"), simplifyVector = FALSE)
  expect_equal(j$n, 2)
  expect_null(j$columns$a[[2]])
  one <- jsonlite::toJSON(artifact_table_json(df[1, ]), na = "null", auto_unbox = FALSE)
  expect_match(as.character(one), '"a":\\[1\\]')
  expect_error(artifact_table_json(data.frame(d = as.Date("2026-01-01"))), "no JSON form")
  expect_error(artifact_table_json(data.frame(x = 2^60)), "cannot hold exactly")
})

make_lc_fixture <- function() {
  d <- withr::local_tempdir(.local_envir = parent.frame())
  cad <- rbind(
    data.frame(tic_id = 11, time = 3990 + (0:4) * 0.007, flux = 100 + (0:4) / 7),
    data.frame(tic_id = 22, time = 3991 + (0:2) * 0.007, flux = 50 + (0:2) / 3),
    data.frame(tic_id = 33, time = 3992 + (0:3) * 0.007, flux = 70 + (0:3) / 5))
  pq <- file.path(d, "lc.parquet")
  nanoparquet::write_parquet(cad, pq)
  list(dir = d, pq = pq, cad = cad, out = file.path(d, "data"))
}

test_that("light curves pack into chunk files and read back faithfully", {
  fx <- make_lc_fixture()
  res <- artifact_pack_lightcurves(fx$pq, fx$out, tics = c(11, 22, 33), bin_minutes = 10, chunk_bytes = 80)
  expect_equal(res$n_stars, 3)
  expect_gt(length(res$index$chunks), 1)   # the small chunk size forces a split
  got <- artifact_read_star(fx$out, 22)
  expect_equal(got$time, fx$cad$time[fx$cad$tic_id == 22], tolerance = 1e-5)
  expect_equal(got$flux, fx$cad$flux[fx$cad$tic_id == 22], tolerance = 1e-6)
  expect_length(artifact_lightcurve_problems(fx$pq, fx$out), 0)
  expect_error(artifact_read_star(fx$out, 999), "no light curve")
  expect_error(artifact_pack_lightcurves(fx$pq, fx$out, tics = 999, bin_minutes = 10), "No light-curve rows")
})

test_that("the packing check fails when a chunk is corrupted (planted fault)", {
  fx <- make_lc_fixture()
  artifact_pack_lightcurves(fx$pq, fx$out, tics = c(11, 22, 33), bin_minutes = 10)
  f <- file.path(fx$out, "lc_001.json")
  j <- jsonlite::read_json(f)
  packed <- jsonlite::base64_dec(j$data)
  packed[5:8] <- as.raw(c(0, 0, 0x80, 0x7f))   # one time value replaced by infinity
  j$data <- jsonlite::base64_enc(packed)
  writeBin(charToRaw(jsonlite::toJSON(j, auto_unbox = TRUE)), f)
  p <- artifact_lightcurve_problems(fx$pq, fx$out)
  expect_gt(length(p), 0)
})

test_that("a chunk is served-type JSON whose decoded length is checked (planted truncation)", {
  fx <- make_lc_fixture()
  res <- artifact_pack_lightcurves(fx$pq, fx$out, tics = c(11, 22, 33), bin_minutes = 10)
  f <- file.path(fx$out, res$index$chunks[[1]]$file)
  expect_match(basename(f), "\\.json$")
  expect_length(artifact_read_chunk(f), res$index$chunks[[1]]$bytes)
  j <- jsonlite::read_json(f)
  j$data <- substr(j$data, 1, 8)
  writeBin(charToRaw(jsonlite::toJSON(j, auto_unbox = TRUE)), f)
  expect_error(artifact_read_chunk(f), "decodes to")
})

test_that("the chunk budget is a base64 text budget and the chunk count follows from it", {
  b <- artifact_lc_chunk_budget(6e6)
  expect_lte(4 * ceiling(b / 3) + ARTIFACT_LC_ENVELOPE_BYTES, 6e6)
  expect_gt(4 * ceiling((b + 3) / 3) + ARTIFACT_LC_ENVELOPE_BYTES, 6e6)   # one more triple would not fit
  fx <- make_lc_fixture()
  expect_error(artifact_pack_lightcurves(fx$pq, fx$out, tics = 11, bin_minutes = 10, chunk_bytes = 1e6, max_file_bytes = 1e5), "over the per-file limit")
})

test_that("the file-type check passes served types and fails a planted .bin", {
  d <- withr::local_tempdir()
  dir.create(file.path(d, "data"))
  for (n in c("index.html", "data/a.json", "lib/x.js")) {
    dir.create(dirname(file.path(d, n)), showWarnings = FALSE)
    writeLines("x", file.path(d, n))
  }
  expect_length(artifact_extension_problems(d), 0)
  writeLines("x", file.path(d, "data", "lc_001.bin"))
  expect_match(artifact_extension_problems(d), "lc_001.bin.*does not serve")
  file.remove(file.path(d, "data", "lc_001.bin"))
  writeLines("x", file.path(d, "noext"))
  expect_length(artifact_extension_problems(d), 1)
  expect_true(all(c("json", "html", "js", "css", "csv") %in% ARTIFACT_SERVED_EXT))
  expect_false("bin" %in% ARTIFACT_SERVED_EXT)
})

test_that("the nav gives the pages in order and links become fragments", {
  nav_lines <- c('<a class="brand" href="index.html">x</a>',
                 '<a class="pill" href="index.html">Sector</a>',
                 '<a class="pill" href="star.html">Star</a>',
                 '<a class="pill" href="details.html" data-internal>Details</a>')
  nav <- artifact_nav(nav_lines)
  expect_equal(nav$page, c("sector", "star", "details"))
  expect_equal(nav$internal, c(FALSE, FALSE, TRUE))
  html <- artifact_nav_html(nav_lines, nav)
  expect_match(html, 'data-page="star" href="#star"', fixed = TRUE)
  expect_match(html, 'class="brand" href="#sector"', fixed = TRUE)
  expect_false(grepl(".html", html, fixed = TRUE))
  expect_error(artifact_nav("no links here"), "no pill links")
})

test_that("a page's markup loses file links and gets unique ids", {
  h <- '<a href="glossary.html#term-bls">x</a><a href="star.html">s</a><div id="tabs"></div><div id="chips"></div>'
  out <- artifact_rewrite_page(h, "star", c("sector", "star", "glossary"))
  expect_match(out, 'href="#term-bls"', fixed = TRUE)
  expect_match(out, 'href="#star"', fixed = TRUE)
  expect_match(out, 'id="tabs-star"', fixed = TRUE)
  expect_match(out, 'id="picker-star"', fixed = TRUE)
  expect_false(grepl("glossary.html|star.html", out))
})

test_that("the html blocks of a qmd are found in order, and a missing or unclosed one is refused", {
  expect_equal(qmd_html_blocks(c("a", "```{=html}", "<p>x</p>", "```", "b")), "<p>x</p>")
  expect_equal(qmd_html_blocks(c("```{=html}", "<p>x</p>", "```", "", "```{=html}", "<p>y</p>", "```")), c("<p>x</p>", "<p>y</p>"))
  expect_error(qmd_html_blocks(c("a", "b")), "at least one")
  expect_error(qmd_html_blocks(c("```{=html}", "<p>")), "not closed")
})

test_that("a page is expanded as Quarto does: nested includes, then meta values with escapes removed", {
  d <- withr::local_tempdir()
  writeLines(c("<h1>{{< meta title >}}</h1>", "{{< include _b.qmd >}}"), file.path(d, "_a.qmd"))
  writeLines("<p>{{< meta question >}}</p>", file.path(d, "_b.qmd"))
  page <- c("---", 'title: "Star"', 'question: "Is this star\\\\\'s dip real?"', "---", "{{< include _a.qmd >}}", "<p>own</p>")
  out <- qmd_expand(page, d)
  expect_equal(out[5:7], c("<h1>Star</h1>", "<p>Is this star's dip real?</p>", "<p>own</p>"))
  expect_false(any(grepl("{{<", out, fixed = TRUE)))
  expect_error(qmd_expand(c("---", 'title: "x"', "---", "{{< meta question >}}"), d), "no text value")
  expect_error(qmd_expand("{{< include _missing.qmd >}}", d), "does not exist")
  writeLines("{{< include _loop.qmd >}}", file.path(d, "_loop.qmd"))
  expect_error(qmd_expand("{{< include _loop.qmd >}}", d), "five deep")
})

test_that("every chart page expands to one shell with its own title, question and page id", {
  dir <- file.path(project_root, "dashboard")
  for (p in names(DASHBOARD_PAGES)) {
    lines <- readLines(file.path(dir, DASHBOARD_PAGES[[p]]$file), warn = FALSE)
    fm <- qmd_front_matter(lines)
    html <- paste(qmd_html_blocks(qmd_expand(lines, dir)), collapse = "\n")
    expect_false(grepl("{{<", html, fixed = TRUE))
    expect_equal(lengths(regmatches(html, gregexpr('<div class="wrap">', html, fixed = TRUE))), 1L)
    expect_match(html, sprintf("<h1>%s</h1>", fm$title), fixed = TRUE)
    expect_match(html, sprintf('aria-label="%s charts"', fm$title), fixed = TRUE)
    expect_match(html, sprintf('<p class="question">%s</p>', gsub("\\\\(.)", "\\1", fm$question)), fixed = TRUE)
    expect_equal(grepl('id="chips"', html, fixed = TRUE), p != "calibration")
    expect_match(paste(lines, collapse = "\n"), sprintf('mountPage("%s"', p), fixed = TRUE)
  }
})

test_that("the markup check passes on a good page and fails on each planted fault", {
  good <- paste0("<title>", ARTIFACT_TITLE, '</title>\n<meta name="claude:viewport-fit-sides" content="cover">\n',
                 "<style>.shell{padding-left:max(16px, env(safe-area-inset-left, 0px));",
                 "padding-right:max(16px, env(safe-area-inset-right, 0px))}</style><div class=\"shell\"></div>")
  expect_length(artifact_markup_problems(good), 0)
  expect_gt(length(artifact_markup_problems(paste0("<html>", good))), 0)
  expect_gt(length(artifact_markup_problems(sub("<title>.*</title>", "", good))), 0)
  expect_gt(length(artifact_markup_problems(paste(good, "<iframe src=x></iframe>"))), 0)
  expect_gt(length(artifact_markup_problems(paste(good, "<script>alert(1)</script>"))), 0)
  expect_gt(length(artifact_markup_problems(sub("padding-left", "margin-left", good, fixed = TRUE))), 0)
})

test_that("the id and link checks pass on a good page and fail on planted faults", {
  good <- '<section id="page-sector"></section><a href="#sector">s</a><a href="#term-x">t</a><article id="term-x"></article>'
  expect_length(artifact_duplicate_ids(good), 0)
  expect_equal(artifact_duplicate_ids(paste(good, '<p id="term-x"></p>')), "term-x")
  expect_length(artifact_link_problems(good, "sector", "x"), 0)
  expect_match(artifact_link_problems(paste(good, '<a href="glossary.html#term-x">g</a>'), "sector", "x"), "link to a file")
  expect_match(artifact_link_problems(paste(good, '<a href="#term-nope">g</a>'), "sector", "x"), "no entry")
  expect_match(artifact_link_problems(paste(good, '<a href="#star">g</a>'), "sector", "x"), "no page")
  expect_match(artifact_link_problems(good, "sector", "other"), "not in glossary.json")
})

test_that("the host check lets the CDN and listed links through and stops others", {
  expect_length(artifact_js_host_problems('import("https://cdn.jsdelivr.net/npm/x@1/x.js")'), 0)
  expect_length(artifact_js_host_problems('const ns = "http://www.w3.org/2000/svg";'), 0)
  expect_gt(length(artifact_js_host_problems('fetch("https://evil.example.com/a")')), 0)
  expect_gt(length(artifact_js_host_problems('const u = "https://huggingface.co/x/resolve/main/a"')), 0)
})

test_that("the import check stops an import of a file the folder lacks", {
  files <- c("a.js", "b.js")
  expect_length(artifact_import_problems(files, list(a.js = 'import { x } from "./b.js";')), 0)
  expect_match(artifact_import_problems(files, list(a.js = 'import { x } from "./c.js";')), "c.js")
  expect_match(artifact_import_problems(files, list(a.js = 'await import("./d.js")')), "d.js")
})

test_that("the size check passes small folders and fails over-limit ones", {
  d <- withr::local_tempdir()
  writeLines("x", file.path(d, "a.txt"))
  expect_length(artifact_size_problems(d), 0)
  lim <- list(total_bytes = 1e6, text_file_bytes = 10, binary_file_bytes = 10, files = 255)
  expect_match(artifact_size_problems(d, lim, margin = 0.1)[1], "a.txt")
  expect_match(artifact_size_problems(d, list(total_bytes = 1e6, text_file_bytes = 1e6, binary_file_bytes = 1e6, files = 1), margin = 0.5), "files")
})

test_that("the px font size finder sees declarations and ignores comments and other properties", {
  expect_length(find_px_font_sizes("a{font-size:1.2em} /* font-size: 12px */ b{line-height:12px}"), 0)
  expect_length(find_px_font_sizes("a{font-size: 12px}"), 1)
  expect_length(find_px_font_sizes(":root{--fs-base:19px} a{font-size:var(--fs-base)}"), 0)
})

test_that("the manifest check agrees with files and fails on a planted change", {
  d <- withr::local_tempdir()
  dir.create(file.path(d, "data"))
  writeLines('{"n":2,"columns":{}}', file.path(d, "data", "t.json"))
  f <- file.path(d, "data", "t.json")
  mf <- data.frame(file = "data/t.json", bytes = file.size(f), rows = 2, sha256 = file_sha256(f), source = "s",
                   source_sha256 = NA_character_, hub_match = "yes")
  utils::write.csv(mf, file.path(d, "data", "MANIFEST.csv"), row.names = FALSE)
  expect_length(artifact_manifest_problems(d), 0)
  writeLines('{"n":3,"columns":{}}', f)
  expect_gt(length(artifact_manifest_problems(d)), 0)
  writeLines("extra", file.path(d, "data", "stray.json"))
  expect_match(paste(artifact_manifest_problems(d), collapse = "|"), "not in the manifest")
  expect_equal(artifact_manifest_problems(withr::local_tempdir()), "data/MANIFEST.csv is missing")
})

test_that("the glossary fragment links each term back to the pages that use it", {
  g <- read_glossary(file.path(project_root, GLOSSARY_TERMS_PATH))
  ex <- read_glossary_examples(file.path(project_root, GLOSSARY_EXAMPLES_PATH))
  id <- g$terms[[1]]$id
  with <- glossary_fragment(g, ex, dashboard_links = FALSE, usage = stats::setNames(list(list(list(href = "#sector", label = "Sector"))), id))
  without <- glossary_fragment(g, ex, dashboard_links = FALSE)
  expect_match(with, '<p class="used-on"><strong>Used on:</strong> <a href="#sector">Sector</a></p>', fixed = TRUE)
  expect_false(grepl("used-on", without, fixed = TRUE))
})

test_that("the whole built folder passes, and fails when a link is planted back to the old form", {
  skip_if_not(file.exists(file.path(art_dir, "index.html")), "the artifact is not built (scripts/build_dashboard_artifact.R)")
  expect_equal(nrow(artifact_problems(art_dir, allow_path)), 0, info = paste(artifact_problems(art_dir, allow_path)$detail, collapse = "\n"))
  d <- withr::local_tempdir()
  for (f in c("index.html", "glossary.json")) file.copy(file.path(art_dir, f), file.path(d, f))
  file.copy(file.path(art_dir, "lib"), d, recursive = TRUE)
  html <- readLines(file.path(d, "index.html"), warn = FALSE, encoding = "UTF-8")
  html <- sub('href="#sector"', 'href="glossary.html#term-bls"', html, fixed = TRUE)
  writeLines(html, file.path(d, "index.html"))
  found <- artifact_problems(d, allow_path)
  expect_true(any(found$check == "link"))
  # a missing allow list is a problem row, not a skipped check (roborev 15341)
  miss <- artifact_problems(d, file.path(d, "nowhere.json"))
  expect_true("label allow list not found" %in% miss$check)
})

test_that("a missing page does not hide a missing allow list (roborev 15391)", {
  d <- withr::local_tempdir()
  none <- artifact_problems(d, file.path(d, "nowhere.json"))
  expect_true(all(c("label allow list not found", "page") %in% none$check))
  expect_equal(nrow(none), 2L)
  # with the allow list present, only the missing page is reported
  ok_allow <- file.path(d, "allow.json")
  writeLines('{"schema": 1, "labels": {"Metric": "a plain word"}}', ok_allow)
  page_only <- artifact_problems(d, ok_allow)
  expect_identical(page_only$check, "page")
})

test_that("the artifact node tests pass", {
  skip_if(!nzchar(Sys.which("node")), "node is not available")
  out <- suppressWarnings(system2("node", c("--test", shQuote(file.path(project_root, "dashboard", "tests", "artifact.test.mjs"))), stdout = TRUE, stderr = TRUE))
  expect_null(attr(out, "status"), info = paste(out, collapse = "\n"))
  expect_true(any(grepl("fail 0$", out)))
})
