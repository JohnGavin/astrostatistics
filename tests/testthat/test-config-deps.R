testthat::local_edition(3)

test_that("snapshot tests run under testthat edition 3", {
  expect_equal(testthat::edition_get(), 3)
})

test_that("no function in R/ reads the global CONFIG", {
  # targets hashes every global a function uses. A function that mentions
  # CONFIG (even in a default argument) makes every target that calls it
  # depend on ALL settings. Pipeline functions take their settings as args.
  r_files <- list.files(file.path(project_root, "R"), pattern = "\\.R$",
                        full.names = TRUE)
  env <- new.env()
  for (f in r_files) sys.source(f, envir = env)
  own <- Filter(is.function, mget(ls(env), envir = env))
  expect_gt(length(own), 20)
  uses <- vapply(own, function(fn) {
    any(c("CONFIG", "CONFIG_STAGES") %in% codetools::findGlobals(fn, merge = FALSE)$variables)
  }, logical(1))
  expect_identical(names(own)[uses], character(0))
})

test_that("the dependency check can fail: a function using CONFIG is caught", {
  bad <- function(x, n = CONFIG$n_stars) x + n
  expect_true("CONFIG" %in% codetools::findGlobals(bad, merge = FALSE)$variables)
})

test_that("every CONFIG key belongs to a stage or is declared unused by targets", {
  covered <- c(unlist(CONFIG_STAGES, use.names = FALSE), CONFIG_NOT_IN_TARGETS)
  expect_identical(setdiff(names(CONFIG), covered), character(0))
  expect_identical(setdiff(unlist(CONFIG_STAGES, use.names = FALSE), names(CONFIG)),
                   character(0))
  # schema drift: any added, removed or renamed setting shows up in review
  expect_snapshot(names(CONFIG))
})

test_that("stage_cfg returns only the stage's settings and rejects a typo", {
  s <- stage_cfg(CONFIG, CONFIG_STAGES$fetch)
  expect_setequal(names(s), CONFIG_STAGES$fetch)
  expect_false("bls_max_period" %in% names(s))
  expect_error(stage_cfg(CONFIG, c("sector", "no_such_setting")), "no_such_setting")
  expect_snapshot(error = TRUE, stage_cfg(CONFIG, c("sector", "no_such_setting")))
})

test_that("search settings never reach the fetch stage; n_stars does not either", {
  expect_length(intersect(CONFIG_STAGES$fetch, CONFIG_STAGES$search), 0)
  expect_false("n_stars" %in% CONFIG_STAGES$fetch)
  expect_false("bls_max_period" %in% CONFIG_STAGES$fetch)
  expect_true("bls_max_period" %in% CONFIG_STAGES$search)
  # calibration runs the search too, so it must see the search settings
  expect_true(all(CONFIG_STAGES$search %in% CONFIG_STAGES$calibrate))
  # which settings each stage sees, written out so a change is reviewed
  expect_snapshot(print(CONFIG_STAGES))
})
