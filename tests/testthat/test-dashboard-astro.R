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
  charts <- paste(readLines(file.path(project_root, "dashboard", "lib", "charts.js"), warn = FALSE), collapse = " ")
  imported <- regmatches(charts, regexpr('import \\{[^}]*\\} from "\\./astro\\.js"', charts))
  names_used <- trimws(strsplit(gsub('import \\{|\\} from "\\./astro\\.js"', "", imported), ",")[[1]])
  names_used <- names_used[nzchar(names_used)]
  expect_gt(length(names_used), 5)
  expect_true(all(names_used %in% exports), info = paste(setdiff(names_used, exports), collapse = ", "))
})
