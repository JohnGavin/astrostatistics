testthat::local_edition(3)

# plans/0035-faq-quiz.md test 17: the pure module of the quiz page, run by node on inputs whose answer is known by construction.
test_that("17. dashboard/tests/quiz.test.mjs passes (scoring, baseline, bounds, anchors per build, no randomness and no network)", {
  node <- Sys.which("node")
  skip_if(!nzchar(node), "node is not on the PATH; not a pass")
  out <- suppressWarnings(system2(node, c("--test", shQuote(file.path(project_root, "dashboard", "tests", "quiz.test.mjs"))), stdout = TRUE, stderr = TRUE))
  status <- attr(out, "status")
  expect_true(is.null(status) || identical(status, 0L), info = paste(utils::tail(out, 30L), collapse = "\n"))
  expect_true(any(grepl("pass [1-9]", out)), info = "no pass line: the test run did not run")
})
