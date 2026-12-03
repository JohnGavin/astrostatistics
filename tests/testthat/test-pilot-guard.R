# The prefix guard of the GitHub Actions shard pilot (plans/0038-actions-shard-pilot.md): the pilot must never write to
# the production dataset or to a folder the project already publishes or reads. Offline: the Hub is a fake function.
testthat::local_edition(3)

all_configs <- function() {
  nm <- grep("^CONFIG", ls(globalenv()), value = TRUE)
  Filter(is.list, mget(nm, envir = globalenv()))
}
published <- function() pilot_published_prefixes(all_configs(), file.path(project_root, c("R", "scripts")))
production <- function() pilot_production_repos(all_configs())
good_prefix <- function() paste0(CONFIG_PILOT$pilot_prefix_root, "/s0098-cam4-ccd4-p1")
# a fake Hub: repo status and prefix status
hub <- function(repo = 200L, prefix = 404L) {
  function(path) if (grepl("/tree/main/", path, fixed = TRUE)) prefix else repo
}
check <- function(repo = CONFIG_PILOT$pilot_hf_repo, prefix = good_prefix(), mode = "shard", hub_fn = NULL) {
  pilot_guard_check(repo, prefix, CONFIG_PILOT$pilot_prefix_root, production(), published(), mode = mode, hub_fn = hub_fn)
}

test_that("the published prefixes are derived from config.R and the code, not typed", {
  p <- published()
  # every hf_prefix / hf_source_prefix of every CONFIG* object is in the list
  for (cfg in all_configs()) {
    for (key in c("hf_prefix", "hf_source_prefix")) {
      if (!is.null(cfg[[key]])) expect_true(cfg[[key]] %in% p, info = paste(key, cfg[[key]]))
    }
  }
  expect_true(CONFIG_CCD_FULL$hf_prefix %in% p)
  # and a path literal that only the code holds is found there
  d <- withr::local_tempdir()
  writeLines('x <- "hf://datasets/o/n/ccd/only-in-code-1/cadences"', file.path(d, "a.R"))
  expect_true("ccd/only-in-code-1/cadences" %in% pilot_published_prefixes(list(), file.path(d, "a.R")))
})

test_that("the pilot config names no production dataset or folder of its own", {
  expect_null(CONFIG_PILOT$hf_repo)
  expect_null(CONFIG_PILOT$hf_prefix)
  expect_null(CONFIG_PILOT$hf_source_prefix)
  expect_false(CONFIG_PILOT$pilot_hf_repo %in% production())
  expect_false(any(startsWith(published(), paste0(CONFIG_PILOT$pilot_prefix_root, "/"))))
})

test_that("a good pilot prefix in the pilot dataset passes", {
  expect_identical(check()$state, "PASS")
})

test_that("it refuses the production dataset, whichever prefix goes with it", {
  r <- check(repo = CONFIG$hf_repo)
  expect_identical(r$state, "REFUSE")
  expect_match(paste(r$reasons, collapse = " "), "production dataset")
  expect_identical(check(repo = CONFIG$hf_repo, prefix = "ccd/s0098-cam1-ccd3-full")$state, "REFUSE")
})

test_that("it refuses a missing or empty dataset name", {
  expect_identical(check(repo = NULL)$state, "REFUSE")
  expect_identical(check(repo = "")$state, "REFUSE")
  expect_identical(check(repo = NA_character_)$state, "REFUSE")
})

test_that("it refuses an empty prefix, a prefix outside the pilot folder and a malformed one", {
  for (bad in c("", "ccd", "pilot", "pilot/", "/pilot/x", "pilot/x/", "pilot//x", "pilot/../ccd", "pilot/.", "pilot/x/y",
                "other/x", "pilot/has space", "Pilot/x")) {
    r <- check(prefix = bad)
    expect_identical(r$state, "REFUSE", info = paste0("prefix '", bad, "'"))
  }
  expect_identical(check(prefix = NA_character_)$state, "REFUSE")
})

test_that("it refuses a prefix that equals, contains or lies inside a published one (derived list)", {
  p <- published()
  expect_gt(length(p), 0L)
  for (q in p) {
    expect_true(length(pilot_prefix_conflicts(q, p)) > 0L, info = q)
    expect_true(length(pilot_prefix_conflicts(paste0(q, "/shard-00001"), p)) > 0L, info = q)
  }
  expect_length(pilot_prefix_conflicts(good_prefix(), p), 0L)
  # a published folder that sits under the pilot root would be a conflict from the other side
  expect_true(length(pilot_prefix_conflicts("pilot", c("pilot/s0098-cam4-ccd4-p1"))) > 0L)
  # the guard itself, with a pilot root that a published prefix lies under
  r <- pilot_guard_check("o/pilot-set", "ccd/x", "ccd", character(), c("ccd/x"), mode = "shard")
  expect_identical(r$state, "REFUSE")
  expect_match(paste(r$reasons, collapse = " "), "published")
})

test_that("preflight needs the dataset to exist and the prefix to be absent", {
  expect_identical(check(mode = "preflight", hub_fn = hub(repo = 200L, prefix = 404L))$state, "PASS")
  used <- check(mode = "preflight", hub_fn = hub(repo = 200L, prefix = 200L))
  expect_identical(used$state, "REFUSE")
  expect_match(paste(used$reasons, collapse = " "), "already exists")
  nodata <- check(mode = "preflight", hub_fn = hub(repo = 404L, prefix = 404L))
  expect_identical(nodata$state, "REFUSE")
  expect_match(paste(nodata$reasons, collapse = " "), "does not exist")
})

test_that("preflight is INDETERMINATE, never a pass, when the Hub cannot say", {
  expect_identical(check(mode = "preflight", hub_fn = hub(repo = 200L, prefix = 503L))$state, "INDETERMINATE")
  expect_identical(check(mode = "preflight", hub_fn = hub(repo = NA_integer_, prefix = 404L))$state, "INDETERMINATE")
  expect_identical(check(mode = "preflight", hub_fn = NULL)$state, "INDETERMINATE")
  boom <- function(path) stop("no network")
  expect_identical(check(mode = "preflight", hub_fn = boom)$state, "INDETERMINATE")
})

test_that("a refusal outranks an INDETERMINATE answer, and the shard mode asks the Hub nothing", {
  r <- check(repo = CONFIG$hf_repo, mode = "preflight", hub_fn = hub(repo = NA_integer_))
  expect_identical(r$state, "REFUSE")
  asked <- FALSE
  spy <- function(path) {
    asked <<- TRUE
    200L
  }
  expect_identical(check(mode = "shard", hub_fn = spy)$state, "PASS")
  expect_false(asked)
})

test_that("pilot_assert_guard aborts with a class on a refusal or an indeterminate answer, and returns on a pass", {
  expect_invisible(pilot_assert_guard(check()))
  expect_error(pilot_assert_guard(check(repo = CONFIG$hf_repo)), class = "pilot_guard_refused")
  expect_error(pilot_assert_guard(check(mode = "preflight", hub_fn = NULL)), class = "pilot_guard_indeterminate")
  expect_error(pilot_assert_guard(check(repo = CONFIG$hf_repo)), "production dataset")
})

test_that("the Hub status function maps an answer to a code and an error to NA", {
  expect_identical(pilot_hub_status("a/b", get_fn = function(url) 200L), 200L)
  expect_identical(pilot_hub_status("a/b/tree/main/p", get_fn = function(url) {
    expect_match(url, "^https://huggingface.co/api/datasets/a/b/tree/main/p$")
    404L
  }), 404L)
  expect_identical(pilot_hub_status("a/b", get_fn = function(url) stop("offline")), NA_integer_)
})

test_that("a run label is lower case letters, digits and hyphens, and the prefix is built from the detector", {
  expect_true(pilot_label_ok("p1"))
  expect_true(pilot_label_ok("run-2"))
  for (bad in c("", "P1", "a b", "-a", "a/b", "a_b", strrep("a", 40), NA_character_)) expect_false(pilot_label_ok(bad), info = bad)
  expect_identical(pilot_prefix_for(98L, 4L, 4L, "p1", "pilot"), "pilot/s0098-cam4-ccd4-p1")
  expect_error(pilot_prefix_for(98L, 4L, 4L, "Bad Label", "pilot"), "label")
})
