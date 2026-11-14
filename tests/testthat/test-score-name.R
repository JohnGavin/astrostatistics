# plans/0029-forecast-history.md, Part 1 and test 7: the score is `cdf_at_obs`; the old name appears nowhere in code,
# tests, dashboard sources or settings.

test_that("no tracked source file uses the old score name", {
  files <- score_name_scope_files()
  expect_gt(length(files), 50L)    # the scan is not vacuous: it really looked at the source tree
  hits <- old_score_name_uses(files)
  expect_equal(nrow(hits), 0L, info = paste(sprintf("%s:%d", sub(paste0(project_root, "/"), "", hits$path, fixed = TRUE), hits$line), collapse = "\n"))
})

test_that("the scan reports a planted file holding the old setting name, whole-word and underscore-joined, any case", {
  dir <- withr::local_tempdir()
  tok <- score_name_old_token()
  planted <- file.path(dir, "planted.R")
  writeLines(c("ok <- 1", paste0("forecast_", tok, "_lo = 0.025"), paste0("# the ", toupper(tok), " of an observation"),
               paste0("x$", tok), "capital <- split(1, 1)"), planted)
  hits <- old_score_name_uses(planted)
  expect_equal(hits$line, c(2L, 3L, 4L))   # `capital` and `split` contain the letters but are not the token
  clean <- file.path(dir, "clean.R")
  writeLines("cdf_at_obs <- 0.5", clean)
  expect_equal(nrow(old_score_name_uses(clean)), 0L)
})
