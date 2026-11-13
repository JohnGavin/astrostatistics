testthat::local_edition(3)

# ISSUES.md #33 / plan 0026: the Predictions page draws our forecast as its weighted peaks, never as one interval, and no
# value on the chart is typed. The pure module is dashboard/lib/peaks.js; its node test is dashboard/tests/peaks.test.mjs.
peaks_js <- file.path(project_root, "dashboard", "lib", "peaks.js")
peaks_test <- file.path(project_root, "dashboard", "tests", "peaks.test.mjs")
chart_files <- chart_sources(file.path(project_root, "dashboard"))   # lib/charts.js and the modules split out of it
# the chart source that holds the Predictions page's peak chart (the planted faults below go there)
holds_peaks <- function(files) files[vapply(files, function(f) any(grepl("function renderPredictionIntervals(", readLines(f, warn = FALSE), fixed = TRUE)), logical(1))]

run_node <- function(file) suppressWarnings(system2("node", c("--test", shQuote(file)), stdout = TRUE, stderr = TRUE))

# the node test run against a copy of peaks.js changed by `edit` (a planted fault)
node_with_fault <- function(edit) {
  d <- withr::local_tempdir(.local_envir = parent.frame())
  dir.create(file.path(d, "lib"))
  dir.create(file.path(d, "tests"))
  writeLines(edit(readLines(peaks_js, warn = FALSE)), file.path(d, "lib", "peaks.js"))
  file.copy(peaks_test, file.path(d, "tests", "peaks.test.mjs"))
  run_node(file.path(d, "tests", "peaks.test.mjs"))
}

test_that("the peak chart data passes its node tests", {
  skip_if(!nzchar(Sys.which("node")), "node is not available")
  out <- run_node(peaks_test)
  expect_null(attr(out, "status"), info = paste(out, collapse = "\n"))
  expect_true(any(grepl("fail 0$", out)))
  expect_true(any(grepl("pass [1-9][0-9]*$", out)))
})

test_that("drawing a multi-peak forecast as a single mark fails the node test (planted fault)", {
  skip_if(!nzchar(Sys.which("node")), "node is not available")
  out <- node_with_fault(function(x) sub("for (const c of ours) {", "for (const c of ours.slice(0, 1)) {", x, fixed = TRUE))
  expect_false(is.null(attr(out, "status")))
  expect_false(any(grepl("fail 0$", out)))
})

test_that("a typed value in the marks fails the node test (planted fault)", {
  skip_if(!nzchar(Sys.which("node")), "node is not available")
  out <- node_with_fault(function(x) sub("x: hours(c.mean - ref)", "x: 12.5", x, fixed = TRUE))
  expect_false(is.null(attr(out, "status")))
})

test_that("the renderer never reads an interval column: the real one passes, a planted interval bar is found", {
  expect_length(holds_peaks(chart_files), 1L)
  lines <- readLines(holds_peaks(chart_files), warn = FALSE)
  expect_equal(nrow(find_interval_draw_js(lines)), 0L)
  expect_true(any(grepl("function renderPredictionIntervals\\(", lines)))   # the check found something to look at
  planted <- sub("const { panels, marks } = peakMarks", "const wide = fwd.map((r) => r.hi95); const { panels, marks } = peakMarks", lines, fixed = TRUE)
  hits <- find_interval_draw_js(planted)
  expect_equal(nrow(hits), 1L)
  expect_match(hits$text, "hi95")
})

test_that("peaks.js holds no typed number: the real file passes, planted ones are found, a marked unit passes", {
  lines <- readLines(peaks_js, warn = FALSE)
  expect_equal(nrow(find_literal_numbers_js(lines)), 0L)
  expect_gt(length(grep("// (unit|design):", lines)), 0L)                    # the allowed constants are the marked ones
  expect_equal(find_literal_numbers_js("const x = a * 12.5;")$line, 1L)
  expect_equal(nrow(find_literal_numbers_js("const HOURS = 24; // unit: days to hours")), 0L)
  expect_equal(nrow(find_literal_numbers_js(c("const s = `a 99 inside a string`;", "// 42 in a comment", "const a = b + 1 - 0;"))), 0L)
})

test_that("the dashboard build refuses a page that draws one interval", {
  d <- withr::local_tempdir()
  dash <- file.path(project_root, "dashboard")
  file.copy(list.files(dash, full.names = TRUE, pattern = "\\.(qmd|html|csv|json|md)$"), d)
  dir.create(file.path(d, "lib"))
  dir.create(file.path(d, "css"))
  file.copy(list.files(file.path(dash, "lib"), full.names = TRUE), file.path(d, "lib"))
  file.copy(list.files(file.path(dash, "css"), full.names = TRUE), file.path(d, "css"))
  clean <- check_dashboard(d, site = NULL)
  expect_false(any(clean$check %in% c("a forecast drawn as one interval", "typed value in the peak chart data")))
  target <- holds_peaks(chart_sources(d))
  charts <- readLines(target, warn = FALSE)
  writeLines(sub("const { panels, marks } = peakMarks", "const wide = fwd.map((r) => r.hi95); const { panels, marks } = peakMarks", charts, fixed = TRUE),
             target)
  found <- check_dashboard(d, site = NULL)
  expect_true("a forecast drawn as one interval" %in% found$check)
  expect_identical(found$file[found$check == "a forecast drawn as one interval"], file.path("lib", basename(target)))
})
