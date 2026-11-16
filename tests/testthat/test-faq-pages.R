testthat::local_edition(3)

# plans/0033-faq-page.md test 11: both dashboard builds carry the same page. Each test reads a built output (the artifact folder
# or the rendered site) and is skipped, with the reason stated, when that output is not built in this checkout: a skipped test
# is not a pass, and scripts/build_dashboard_artifact.R and scripts/build_dashboard.R run the same checks at build time.

page_values <- function() {
  v <- faq_read_values(file.path(project_root, FAQ_VALUES_PATH))
  shown <- vapply(v$scalars, function(s) faq_scalar_text(s), character(1))
  list(values = v, shown = unname(shown[names(shown) != "commit_at_rebuild"]))
}

test_that("11. the artifact has the FAQ page: a nav pill, a static section, every filled value, and no page link with no page", {
  index <- file.path(project_root, ARTIFACT_DIR, "index.html")
  skip_if(!file.exists(index), "dashboard/_artifact is not built here (run scripts/build_dashboard_artifact.R); not a pass")
  html <- paste(readLines(index, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  expect_match(html, '<a class="pill" data-page="faq" href="#faq"', fixed = TRUE)
  expect_match(html, '<section class="page" id="page-faq" data-page="faq" data-static="1">', fixed = TRUE)
  # the page runs to the next page section (it holds inner sections of its own)
  section <- sub("(?s)^.*(<section class=\"page\" id=\"page-faq\".*?)<section class=\"page\".*$", "\\1", html, perl = TRUE)
  expect_gt(nchar(section), 1000L)
  for (s in page_values()$shown) expect_match(section, s, fixed = TRUE)
  # the page's text is the text of the include file read by both builds
  md <- paste(readLines(file.path(project_root, FAQ_PAGE_PATH), warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  expect_match(md, "<h1>Frequently asked questions</h1>", fixed = TRUE)
  expect_match(section, "<h1>Frequently asked questions</h1>", fixed = TRUE)
  # details is still drawn by the script, not marked static
  expect_false(grepl('id="page-details" data-page="details" data-static', html, fixed = TRUE))
  # the glossary is static too, and no #faq-... fragment is left (the router knows pages, not anchors)
  expect_false(grepl('href="#faq-', html, fixed = TRUE))
})

test_that("11. the artifact's link check and the typed-number check treat the FAQ as a page, and still catch a typed number elsewhere", {
  expect_true("faq" %in% names(DASHBOARD_STATIC_PAGES))
  expect_true(all(c("glossary", "faq") %in% ARTIFACT_NUMBER_EXEMPT_PAGES))
  expect_false("details" %in% ARTIFACT_NUMBER_EXEMPT_PAGES) # a page that is not exempt still has its digits found
  sec <- function(page, body) artifact_section(page, body)
  expect_match(sec("faq", "x"), 'data-static="1"', fixed = TRUE)
  expect_false(grepl("data-static", sec("details", "x"), fixed = TRUE))
  expect_false(grepl("data-static", sec("sector", "x"), fixed = TRUE))
  pages <- c("sector", "faq", "glossary")
  expect_identical(artifact_link_problems('<a href="#faq">x</a><section class="page" id="page-faq">', pages, character()), character(0))
  expect_match(artifact_link_problems('<a href="#faq-sector-length">x</a>', pages, character()), "a page link with no page: #faq-sector-length", fixed = TRUE)
})

test_that("11. the rendered site's FAQ page holds the same value strings as the artifact's", {
  site <- file.path(project_root, "dashboard", "_site", "faq.html")
  skip_if(!file.exists(site), "dashboard/_site is not rendered here (run scripts/build_dashboard.R); not a pass")
  html <- paste(readLines(site, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  for (s in page_values()$shown) expect_match(html, s, fixed = TRUE)
  expect_match(html, '<a class="pill" href="faq.html"', fixed = TRUE)
})

test_that("11. the nav lists the FAQ before the glossary, and the build scripts build the page first", {
  nav <- readLines(file.path(project_root, "dashboard", "_nav.html"), warn = FALSE)
  pills <- sub('^.*<a class="pill" href="([a-z]+)\\.html".*$', "\\1", nav[grepl('<a class="pill" href="[a-z]+\\.html"', nav)])
  expect_true(match("faq", pills) < match("glossary", pills))
  for (s in c("build_dashboard.R", "build_dashboard_artifact.R")) {
    expect_true(any(grepl("build_faq_files", readLines(file.path(project_root, "scripts", s), warn = FALSE), fixed = TRUE)), info = s)
  }
})
