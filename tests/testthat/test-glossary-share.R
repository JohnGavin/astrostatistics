testthat::local_edition(3)

# ISSUES.md #21. The shareable glossary page is a build output (no hand edits), the
# page name has one home, chart captions link glossary terms, and every reference
# link is classed reachable, broken or could not tell.

gl_root <- project_root
gl <- read_glossary(file.path(gl_root, GLOSSARY_TERMS_PATH))
gl_ex <- read_glossary_examples(file.path(gl_root, GLOSSARY_EXAMPLES_PATH))
gl_ids <- vapply(gl$terms, function(t) t$id, character(1))
rd_lines <- function(p) paste(readLines(file.path(gl_root, p), warn = FALSE, encoding = "UTF-8"), collapse = "\n")
share_html <- function() rd_lines(GLOSSARY_SHARE_PATH)
# a scratch copy of every input and output of the glossary build
glossary_copy <- function() {
  tmp <- withr::local_tempdir(.local_envir = parent.frame())
  for (p in c(GLOSSARY_TERMS_PATH, GLOSSARY_EXAMPLES_PATH, "dashboard/css/dashboard.css",
              "dashboard/lib/glossary-popups.js", "dashboard/lib/glossary-page.js",
              GLOSSARY_JSON_PATH, GLOSSARY_PAGE_PATH, GLOSSARY_STANDALONE_PATH, GLOSSARY_SHARE_PATH)) {
    dir.create(file.path(tmp, dirname(p)), recursive = TRUE, showWarnings = FALSE)
    file.copy(file.path(gl_root, p), file.path(tmp, p))
  }
  tmp
}

# ---- the share page ---------------------------------------------------------------------------
test_that("the share page is a build output: it exists, is fresh, and comes from the standalone page's renderer", {
  expect_true(file.exists(file.path(gl_root, GLOSSARY_SHARE_PATH)))
  expect_false(GLOSSARY_SHARE_PATH %in% glossary_stale(gl_root))
  args <- list(gl, gl_ex, rd_lines("dashboard/css/dashboard.css"), rd_lines("dashboard/lib/glossary-popups.js"),
               rd_lines("dashboard/lib/glossary-page.js"))
  full <- do.call(glossary_standalone_text, args)
  share <- do.call(glossary_standalone_text, c(args, list(share = TRUE)))
  expect_identical(share, paste0(share_html(), "\n"))
  # the share text after its style block is the standalone body without the dashboard footer link
  inner <- sub("(?s)^.*?<body>\n", "", full, perl = TRUE)
  inner <- sub("</body>\n</html>\n$", "", inner)
  inner <- sub("<p class=\"site-foot\">[^\n]*</p>\n", "", inner)
  expect_identical(sub("(?s)^.*</style>\n", "", share, perl = TRUE), inner)
})

test_that("the share page has no wrapper tag and no dashboard-only link, and each planted fault is named", {
  html <- share_html()
  expect_identical(glossary_share_problems(html), character(0))
  expect_false(grepl("<html", html, fixed = TRUE))
  expect_false(grepl("<!doctype", html, ignore.case = TRUE))
  expect_true(grepl("<header class=\"topnav\">", html, fixed = TRUE)) # a <header> element is not a <head> tag
  for (bad in c("<!doctype html>", "<html lang=\"en\">", "<head>", "<body>", "</body>", "<meta charset=\"utf-8\">")) {
    expect_match(glossary_share_problems(paste(html, bad)), "wrapper tag", all = FALSE, info = bad)
  }
  expect_match(glossary_share_problems(paste(html, "<a href=\"details.html\">x</a>")), "dashboard-only page", all = FALSE)
  # the standalone page keeps its wrapper, so the check does see one
  expect_match(glossary_share_problems(rd_lines(GLOSSARY_STANDALONE_PATH)), "wrapper tag", all = FALSE)
  expect_match(glossary_share_problems(rd_lines(GLOSSARY_STANDALONE_PATH)), "dashboard-only page", all = FALSE)
})

test_that("the share page has the name, tokens with dark overrides, an explicit background and the side gutter", {
  html <- share_html()
  expect_match(html, paste0("<title>", gl_h(gl$title), "</title>"), fixed = TRUE)
  expect_match(html, paste0("<span class=\"brand\">", gl_h(gl$title), "</span>"), fixed = TRUE)
  expect_match(html, ":root {", fixed = TRUE)
  expect_match(html, "prefers-color-scheme: dark", fixed = TRUE)
  expect_match(html, ":root:not([data-theme=\"light\"])", fixed = TRUE)
  expect_match(html, ":root[data-theme=\"dark\"]", fixed = TRUE)
  expect_match(html, "background: var(--bg)", fixed = TRUE)
  expect_match(html, "padding-left: max(16px, env(safe-area-inset-left))", fixed = TRUE)
  expect_match(html, "padding-right: max(16px, env(safe-area-inset-right))", fixed = TRUE)
  css <- sub("(?s)^.*?<style>\n(.*)\n</style>.*$", "\\1", html, perl = TRUE)
  expect_identical(css_token_problems(css), character(0))
  for (id in gl_ids) expect_true(grepl(paste0("id=\"term-", id, "\""), html, fixed = TRUE), info = id)
  expect_match(html, "id=\"glossary-data\"", fixed = TRUE)
  expect_identical(find_external_hosts(html), character(0))
})

test_that("a stale share page is caught, and a title is required", {
  tmp <- glossary_copy()
  expect_identical(glossary_stale(tmp), character(0))
  expect_identical(glossary_check_problems(tmp), character(0))
  writeLines(c(readLines(file.path(tmp, GLOSSARY_SHARE_PATH), warn = FALSE), "<p>edited</p>"), file.path(tmp, GLOSSARY_SHARE_PATH))
  expect_identical(glossary_stale(tmp), GLOSSARY_SHARE_PATH)
  expect_match(glossary_check_problems(tmp), "stale or missing: glossary/glossary_share.html", all = FALSE)
  unlink(file.path(tmp, GLOSSARY_SHARE_PATH))
  expect_identical(glossary_stale(tmp), GLOSSARY_SHARE_PATH) # a missing share page is stale too
  g <- gl
  g$title <- NULL
  expect_match(validate_glossary(g, gl_ex), "needs a top-level 'title'", all = FALSE)
  g$title <- "  "
  expect_match(validate_glossary(g, gl_ex), "needs a top-level 'title'", all = FALSE)
})

test_that("the share check also fails when the file on disk holds a wrapper tag", {
  tmp <- glossary_copy()
  p <- file.path(tmp, GLOSSARY_SHARE_PATH)
  writeLines(paste0("<html>\n", paste(readLines(p, warn = FALSE), collapse = "\n")), p)
  problems <- glossary_check_problems(tmp)
  expect_match(problems, "wrapper tag <html", all = FALSE)
  expect_match(problems, "stale or missing", all = FALSE)
})

test_that("the page name has one home; a typed copy anywhere else is named", {
  expect_identical(glossary_name_literals(gl_root, gl$title), character(0))
  expect_gt(length(glossary_name_literals(gl_root, "glossary_standalone_text")), 0L) # the scan does see files
  tmp <- glossary_copy()
  dir.create(file.path(tmp, "R"))
  writeLines(paste0("brand <- \"", gl$title, "\""), file.path(tmp, "R", "x.R"))
  expect_identical(glossary_name_literals(tmp, gl$title), file.path("R", "x.R"))
  expect_match(glossary_check_problems(tmp), "the page name is typed in R/x.R", all = FALSE)
  # a different title makes both page outputs stale: the name is read from the one home
  txt <- readLines(file.path(tmp, GLOSSARY_TERMS_PATH), warn = FALSE, encoding = "UTF-8")
  i <- grep("^title:", txt)
  expect_length(i, 1L)
  txt[i] <- "title: \"Another Name\""
  writeLines(txt, file.path(tmp, GLOSSARY_TERMS_PATH))
  expect_true(all(c(GLOSSARY_STANDALONE_PATH, GLOSSARY_SHARE_PATH) %in% glossary_stale(tmp)))
})

# ---- links in chart captions -------------------------------------------------------------------
test_that("glossary term references are found in prose links and in gl() calls", {
  lines <- c("<a class=\"gl\" href=\"glossary.html#term-bls\">x</a>", "el(\"span\", {}, gl(\"snr\", \"SNR\"), gl( \"tic\", \"TIC\"))",
             "const gl = (id, text) => el(\"a\", { href: `glossary.html#term-${id}` }, text);", "x.gl(\"nope\", 1)")
  expect_identical(find_glossary_term_refs(lines), c("bls", "snr", "tic"))
})

test_that("chart captions link glossary terms, every id exists, and an unknown id fails the dashboard checks", {
  js <- unlist(lapply(chart_sources(file.path(gl_root, "dashboard")), readLines, warn = FALSE))   # charts.js and the modules split out of it
  ids <- find_glossary_term_refs(js)
  expect_gte(length(ids), 20L)
  expect_identical(setdiff(ids, gl_ids), character(0))
  d <- withr::local_tempdir()
  dash <- file.path(gl_root, "dashboard")
  file.copy(list.files(dash, full.names = TRUE, pattern = "\\.(qmd|html|csv|json)$"), d)
  dir.create(file.path(d, "lib"))
  dir.create(file.path(d, "css"))
  file.copy(list.files(file.path(dash, "lib"), full.names = TRUE), file.path(d, "lib"))
  file.copy(file.path(dash, "css", "dashboard.css"), file.path(d, "css"))
  expect_identical(nrow(check_dashboard(d, site = NULL)), 0L)
  charts <- file.path(d, "lib", "charts.js")
  writeLines(c(readLines(charts, warn = FALSE), "const bad = gl(\"no-such-term\", \"x\");"), charts)
  found <- check_dashboard(d, site = NULL)
  expect_identical(found$check, "unknown glossary term")
  expect_identical(found$detail, "no-such-term")
  expect_identical(found$file, file.path("lib", "charts.js"))
  # without the built popup data the check cannot run: that is reported, not skipped
  file.remove(file.path(d, "glossary.json"))
  expect_true("glossary data" %in% check_dashboard(d, site = NULL)$check)
})

# ---- the link check ----------------------------------------------------------------------------
test_that("each answer is classed reachable, broken or could not tell, with a reason", {
  cl <- function(status, error = NA_character_, he = NA) classify_link_answer(status, error, he)
  expect_identical(cl(200L)$verdict, "reachable")
  expect_identical(cl(301L)$verdict, "reachable")
  expect_identical(cl(404L)$verdict, "broken")
  expect_identical(cl(410L)$verdict, "broken")
  for (s in c(401L, 403L, 429L, 500L, 503L, 418L)) {
    expect_identical(cl(s)$verdict, "could not tell", info = s)
    expect_match(cl(s)$reason, paste0("HTTP ", s), info = s)
  }
  expect_match(cl(403L)$reason, "refuse scripts")
  expect_identical(cl(NA_integer_, "Timeout was reached")$verdict, "could not tell")
  expect_match(cl(NA_integer_, "Timeout was reached")$reason, "Timeout")
  expect_identical(cl(NA_integer_, "SSL certificate problem")$verdict, "could not tell")
  # a name that does not resolve is broken only when a control host resolves and the name does not
  dns <- "Could not resolve host: nowhere.invalid"
  expect_identical(cl(NA_integer_, dns, FALSE)$verdict, "broken")
  expect_identical(cl(NA_integer_, dns, NA)$verdict, "could not tell")
  expect_match(cl(NA_integer_, dns, NA)$reason, "network down")
  expect_identical(cl(NA_integer_, dns, TRUE)$verdict, "could not tell")
})

test_that("a link is tried with HEAD, then GET; a definite HEAD answer is not retried", {
  calls <- character()
  mk <- function(by_method) {
    function(url, method) {
      calls <<- c(calls, method)
      by_method[[method]]
    }
  }
  ans <- function(s, e = NA_character_) list(status = s, error = e, final_url = "https://x.test/")
  r1 <- check_glossary_link("https://x.test/a", mk(list(HEAD = ans(200L))), function(h) TRUE)
  expect_identical(c(r1$verdict, r1$method), c("reachable", "HEAD"))
  expect_identical(calls, "HEAD")
  calls <- character()
  r2 <- check_glossary_link("https://x.test/a", mk(list(HEAD = ans(405L), GET = ans(200L))), function(h) TRUE)
  expect_identical(c(r2$verdict, r2$method), c("reachable", "GET"))
  expect_identical(calls, c("HEAD", "GET"))
  calls <- character()
  r3 <- check_glossary_link("https://x.test/a", mk(list(HEAD = ans(404L))), function(h) TRUE)
  expect_identical(r3$verdict, "broken")
  expect_identical(calls, "HEAD")
  calls <- character()
  r4 <- check_glossary_link("https://x.test/a", mk(list(HEAD = ans(403L), GET = ans(403L))), function(h) TRUE)
  expect_identical(r4$verdict, "could not tell")
  expect_match(r4$reason, "403")
  calls <- character()
  r5 <- check_glossary_link("https://x.test/a", mk(list(HEAD = ans(NA_integer_, "Could not resolve host: x.test"))), function(h) FALSE)
  expect_identical(r5$verdict, "broken")
  expect_identical(calls, "HEAD")
})

test_that("the link check covers every distinct reference address, and its exit code is 0, 1 or 3", {
  tab <- glossary_link_table(gl)
  all_urls <- unique(unlist(lapply(gl$terms, function(t) vapply(t$links, function(l) l$url, character(1)))))
  expect_setequal(tab$url, all_urls)
  expect_false(anyDuplicated(tab$url) > 0)
  g <- list(terms = list(
    list(id = "a", links = list(list(label = "A", url = "https://ok.test/"), list(label = "B", url = "https://gone.test/"))),
    list(id = "b", links = list(list(label = "A2", url = "https://ok.test/"), list(label = "C", url = "https://shy.test/")))))
  fetch <- function(url, method) {
    s <- c("https://ok.test/" = 200L, "https://gone.test/" = 404L, "https://shy.test/" = 403L)[[url]]
    list(status = s, error = NA_character_, final_url = url)
  }
  res <- check_glossary_links(g, date = as.Date("2026-11-02"), fetch = fetch, host_exists = function(h) TRUE, pause_s = 0)
  expect_identical(res$url, c("https://ok.test/", "https://gone.test/", "https://shy.test/"))
  expect_identical(res$verdict, c("reachable", "broken", "could not tell"))
  expect_identical(res$terms[1], "a;b")
  expect_identical(unique(res$date), "2026-11-02")
  expect_identical(glossary_link_exit_code(res), 1L)
  expect_identical(glossary_link_exit_code(res[res$verdict != "broken", ]), 3L)
  expect_identical(glossary_link_exit_code(res[res$verdict == "reachable", ]), 0L)
  expect_identical(glossary_link_csv_path(as.Date("2026-11-02")), file.path("plans", "glossary_links_2026-11-02.csv"))
})
