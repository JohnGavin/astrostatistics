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

test_that("every file of R/ sources without CONFIG (scripts/archive/storage_1c.R and check_single_reader.R do that)", {
  # a fresh environment whose parent is base R: neither CONFIG nor INSPECT is visible
  env <- new.env(parent = baseenv())
  for (f in list.files(file.path(project_root, "R"), pattern = "\\.R$", full.names = TRUE)) {
    sys.source(f, envir = env) # an error here names the file's top-level CONFIG read
  }
  expect_false(exists("INSPECT", envir = env, inherits = FALSE))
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

# --- issue 10: a setting edit must only outdate the stage that uses it -------
# targets hashes each global a target command mentions. If every cfg_* command
# mentions CONFIG, any edit to config.R changes all nine cfg_* targets. Each
# must mention exactly ONE per-stage global instead, and no two the same one.
cfg_command_globals <- function() {
  skip_if_not_installed("targets")
  skip_if_not_installed("callr")
  man <- withr::with_dir(project_root, targets::tar_manifest(
    fields = c("name", "command"), callr_function = callr::r
  ))
  man <- man[startsWith(man$name, "cfg_"), ]
  stats::setNames(lapply(man$command, function(cmd) {
    fn <- as.function(c(alist(), parse(text = cmd)[[1]]))
    codetools::findGlobals(fn, merge = FALSE)$variables
  }), man$name)
}

test_that("each cfg_* target reads its own per-stage global, never CONFIG", {
  g <- cfg_command_globals()
  expect_setequal(names(g), paste0("cfg_", names(CONFIG_STAGES)))
  expect_false(any(vapply(g, function(v) any(c("CONFIG", "CONFIG_STAGES") %in% v),
                          logical(1))))
  expect_true(all(lengths(g) == 1L))
  expect_false(anyDuplicated(unlist(g, use.names = FALSE)) > 0)
  expect_snapshot(print(g[order(names(g))]))
})

test_that("stage_cfg_globals names one list per stage and keeps stage membership", {
  gl <- stage_cfg_globals(CONFIG, CONFIG_STAGES)
  expect_identical(names(gl), paste0("CFG_", toupper(names(CONFIG_STAGES))))
  expect_identical(gl$CFG_FETCH, stage_cfg(CONFIG, CONFIG_STAGES$fetch))
  expect_error(stage_cfg_globals(CONFIG, list(x = "no_such_setting")), "no_such_setting")
})

test_that("editing a search-only setting outdates search-side targets, not fetch", {
  skip_if_not_installed("targets")
  skip_if_not_installed("callr")
  scratch <- withr::local_tempdir()
  file.copy(file.path(project_root, "config.R"), scratch)
  dir.create(file.path(scratch, "R"))
  file.copy(file.path(project_root, "R", "config_stage.R"), file.path(scratch, "R"))
  writeLines(c(
    "library(targets)",
    'source("config.R")',
    'tar_source("R")',
    "list2env(stage_cfg_globals(CONFIG, CONFIG_STAGES), envir = globalenv())",
    "list(",
    "  tar_target(cfg_fetch, CFG_FETCH),",
    "  tar_target(cfg_search, CFG_SEARCH),",
    "  tar_target(fetched, cfg_fetch$sector),",
    "  tar_target(searched, list(fetched, cfg_search$bls_max_period))",
    ")"
  ), file.path(scratch, "_targets.R"))
  withr::with_dir(scratch, {
    targets::tar_make(callr_function = callr::r, reporter = "silent")
    expect_identical(targets::tar_outdated(callr_function = callr::r), character(0))
  })
  txt <- readLines(file.path(scratch, "config.R"))
  expect_true(any(grepl("bls_max_period = 28,", txt, fixed = TRUE)))
  writeLines(sub("bls_max_period = 28,", "bls_max_period = 27,", txt, fixed = TRUE),
             file.path(scratch, "config.R"))
  out <- withr::with_dir(scratch, targets::tar_outdated(callr_function = callr::r))
  expect_setequal(out, c("cfg_search", "searched"))
  expect_false("fetched" %in% out)
})
