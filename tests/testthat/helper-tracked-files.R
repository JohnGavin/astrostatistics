# A file that git tracks is there in every checkout, so its absence is a FAILURE, not a skip (plan 0034, finding 5).
# `skip_if_not(file.exists(<tracked file>))` turned a deleted or renamed committed table into a quiet skip; the
# test below it then never ran. expect_tracked() records one failed expectation naming the missing files and
# returns TRUE when every file is there, so a test continues only if its input exists:
#
#   if (!expect_tracked(path)) return(invisible())     # in a test_that block
#   if (!expect_tracked(path)) next                    # in a loop inside one
#
# Skips stay for things git does not track (data/, the _targets store, a browser): those are on the allow-list
# tests/expected_skips.csv that scripts/run_tests.R judges.
expect_tracked <- function(paths) {
  ok <- file.exists(paths)
  testthat::expect_true(
    all(ok),
    info = paste0(paste(paths[!ok], collapse = ", "), " is tracked by git and must be present in every checkout")
  )
  invisible(all(ok))
}
