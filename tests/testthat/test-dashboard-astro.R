testthat::local_edition(3)

astro_js <- file.path(project_root, "dashboard", "lib", "astro.js")
node_test <- file.path(project_root, "dashboard", "tests", "astro.test.mjs")

run_node_tests <- function(file) {
  suppressWarnings(system2("node", c("--test", shQuote(file)), stdout = TRUE, stderr = TRUE))
}

test_that("the pure dashboard functions pass their node tests", {
  skip_if(!nzchar(Sys.which("node")), "node is not available")
  out <- run_node_tests(node_test)
  expect_null(attr(out, "status"), info = paste(out, collapse = "\n"))
  expect_true(any(grepl("fail 0$", out)))
  expect_true(any(grepl("pass [1-9][0-9]*$", out)))
})

test_that("the node test can fail: a wrong expectation is reported as a failure", {
  skip_if(!nzchar(Sys.which("node")), "node is not available")
  d <- withr::local_tempdir()
  dir.create(file.path(d, "lib"))
  file.copy(astro_js, file.path(d, "lib", "astro.js"))
  dir.create(file.path(d, "tests"))
  writeLines(c(
    'import test from "node:test";', 'import assert from "node:assert/strict";',
    'import { median } from "../lib/astro.js";',
    'test("planted wrong answer", () => { assert.equal(median([1, 2, 3]), 99); });'
  ), file.path(d, "tests", "bad.test.mjs"))
  out <- run_node_tests(file.path(d, "tests", "bad.test.mjs"))
  expect_false(is.null(attr(out, "status")))
  expect_true(any(grepl("fail 1", out)))
})

test_that("the pure module exports what the pages use", {
  exports <- sort(sub("^export (async )?(function|const) ([A-Za-z0-9_]+).*$", "\\3",
                      grep("^export ", readLines(astro_js, warn = FALSE), value = TRUE)))
  # a renamed or removed function shows up here and in the charts that import it
  expect_snapshot(print(exports))
  # every chart source that imports from astro.js (chart_sources(): lib/charts.js and the modules split out of it)
  charts <- vapply(chart_sources(file.path(project_root, "dashboard")),
                   function(f) paste(readLines(f, warn = FALSE), collapse = " "), character(1))
  imported <- unlist(regmatches(charts, regexpr('import \\{[^}]*\\} from "\\./astro\\.js"', charts)))
  names_used <- trimws(unlist(strsplit(gsub('import \\{|\\} from "\\./astro\\.js"', "", imported), ",")))
  names_used <- unique(names_used[nzchar(names_used)])
  expect_gt(length(names_used), 5)
  expect_true(all(names_used %in% exports), info = paste(setdiff(names_used, exports), collapse = ", "))
})

test_that("the radii the page's sentence uses are the pipeline's own (one value, two languages)", {
  js <- paste(readLines(astro_js, warn = FALSE), collapse = "\n")
  num <- function(name) as.numeric(sub(sprintf("^.*export const %s = ([0-9.e+-]+);.*$", name), "\\1", regmatches(js, regexpr(sprintf("export const %s = [0-9.e+-]+;", name), js))))
  expect_identical(num("R_SUN_M"), R_SUN_M)
  expect_identical(num("R_JUP_M"), R_JUP_M)
  # and the check can fail: a changed radius is not equal
  expect_false(identical(num("R_JUP_M") * 1.01, R_JUP_M))
})
