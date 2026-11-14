testthat::local_edition(3)

# plans/0029 Part 3: the History tab's arithmetic is dashboard/lib/history.js; its node test is
# dashboard/tests/history.test.mjs (CI also runs every dashboard/tests/*.test.mjs directly).
history_js <- file.path(project_root, "dashboard", "lib", "history.js")
history_test <- file.path(project_root, "dashboard", "tests", "history.test.mjs")
run_node_h <- function(file) suppressWarnings(system2("node", c("--test", shQuote(file)), stdout = TRUE, stderr = TRUE))

test_that("the history helpers pass their node tests", {
  skip_if(!nzchar(Sys.which("node")), "node is not available")
  out <- run_node_h(history_test)
  expect_null(attr(out, "status"), info = paste(out, collapse = "\n"))
  expect_true(any(grepl("fail 0$", out)))
  expect_true(any(grepl("pass [1-9][0-9]*$", out)))
})

test_that("the node tests fail on a helper that draws against a made-up zero when the frozen median is missing", {
  skip_if(!nzchar(Sys.which("node")), "node is not available")
  d <- withr::local_tempdir()
  dir.create(file.path(d, "lib"))
  dir.create(file.path(d, "tests"))
  src <- readLines(history_js, warn = FALSE)
  planted <- sub("const f = frozen.get(r.cycle);", "const f = frozen.get(r.cycle) ?? 0;", src, fixed = TRUE)
  planted <- sub("if (f === undefined) throw", "if (false) throw", planted, fixed = TRUE)
  expect_false(identical(planted, src))
  writeLines(planted, file.path(d, "lib", "history.js"))
  file.copy(history_test, file.path(d, "tests", "history.test.mjs"))
  out <- run_node_h(file.path(d, "tests", "history.test.mjs"))
  expect_false(is.null(attr(out, "status")))
  expect_true(any(grepl("fail [1-9]", out)))
})

test_that("the History tab is in the catalogue, the registry and the table list, and the helper is imported by the renderer", {
  cat_ <- read_catalogue(file.path(project_root, "dashboard", "catalogue.csv"))
  row <- cat_[cat_$chart_name == "predictions_history", ]
  expect_equal(nrow(row), 1L)
  expect_equal(row$viz_type, "line")
  expect_equal(row$tab_term, "forecast-history")
  expect_equal(row$tab_label, "History")
  src <- paste(readLines(file.path(project_root, "dashboard", "lib", "charts-predictions.js"), warn = FALSE), collapse = "\n")
  expect_match(src, "from \"./history.js\"", fixed = TRUE)
  expect_match(src, "renderPredictionHistory", fixed = TRUE)
})
