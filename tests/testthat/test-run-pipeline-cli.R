# --names and --offline of scripts/run_pipeline.R (run_pipeline_cli in R/run_pipeline.R).
# The runner and the outdated-target lookup are stand-ins: nothing is built and no request is made.

fake_runner <- function(exit_code = 0L) {
  calls <- new.env()
  calls$n <- 0L
  fn <- function(root, cfg, stage, git_sha, script, store, names = NULL) {
    calls$n <- calls$n + 1L
    calls$names <- names
    calls$stage <- stage
    calls$script <- script
    list(exit_code = exit_code)
  }
  list(fn = fn, calls = calls)
}

# a lookup that returns the given targets as "would run", whatever the names
fake_outdated <- function(would_run) {
  function(root, script, store, names = NULL) would_run
}

cli_args <- function(args, would_run = character(), network = list(main = c("fetched", "followup_tic")),
                     runner = fake_runner()) {
  code <- suppressMessages(run_pipeline_cli(
    args, root = project_root, network = network, run_fn = runner$fn,
    outdated_fn = fake_outdated(would_run)
  ))
  code
}

test_that("parse_pipeline_args reads --names, --offline, --project and the stage", {
  a <- parse_pipeline_args(c("s1", "--project=ccd", "--names=a, b,,a", "--offline"), PIPELINE_PROJECTS)
  expect_true(a$ok)
  expect_identical(a$project, "ccd")
  expect_identical(a$stage, "s1")
  expect_identical(a$names, c("a", "b"))
  expect_true(a$offline)
  d <- parse_pipeline_args(character(), PIPELINE_PROJECTS)
  expect_true(d$ok)
  expect_null(d$names)
  expect_false(d$offline)
  expect_null(d$stage)
  # usage errors: empty names, an unknown flag, two stages, an unknown project
  expect_false(parse_pipeline_args("--names=", PIPELINE_PROJECTS)$ok)
  expect_false(parse_pipeline_args("--names=,,", PIPELINE_PROJECTS)$ok)
  expect_false(parse_pipeline_args("--bogus", PIPELINE_PROJECTS)$ok)
  expect_false(parse_pipeline_args(c("a", "b"), PIPELINE_PROJECTS)$ok)
  expect_false(parse_pipeline_args("--project=nope", PIPELINE_PROJECTS)$ok)
})

test_that("offline_decision: a network target that would run refuses, none passes, no list is indeterminate", {
  expect_identical(offline_decision(c("a", "fetched"), c("fetched", "x"))$decision, "refuse")
  expect_identical(offline_decision(c("a", "fetched"), c("fetched", "x"))$blocked, "fetched")
  expect_identical(offline_decision(c("a", "b"), c("fetched", "x"))$decision, "ok")
  expect_identical(offline_decision(character(), c("fetched"))$decision, "ok")
  expect_identical(offline_decision(c("a", "fetched"), NULL)$decision, "indeterminate")
  # an empty list (a project that makes no request) lets everything through
  expect_identical(offline_decision(c("a", "fetched"), character())$decision, "ok")
})

test_that("--offline refuses (2, naming them) a subset whose ancestors include a network target, and does not run", {
  r <- fake_runner()
  msgs <- testthat::capture_messages(
    code <- run_pipeline_cli(c("--names=eb_stars", "--offline"), root = project_root,
                             network = list(main = c("fetched", "followup_tic")), run_fn = r$fn,
                             outdated_fn = fake_outdated(c("eb_stars", "fetched")))
  )
  expect_identical(code, 2L)
  expect_identical(r$calls$n, 0L)
  expect_match(paste(msgs, collapse = ""), "fetched")
  expect_match(paste(msgs, collapse = ""), "refusing to run")
})

test_that("--offline lets a subset with no network target through, with its names", {
  r <- fake_runner(exit_code = 0L)
  code <- cli_args(c("--names=eb_stars,eb_checks", "--offline"), would_run = c("eb_stars", "eb_checks"), runner = r)
  expect_identical(code, 0L)
  expect_identical(r$calls$n, 1L)
  expect_identical(r$calls$names, c("eb_stars", "eb_checks"))
  expect_identical(r$calls$script, "_targets.R")
  # the runner's exit code is the script's
  r2 <- fake_runner(exit_code = 1L)
  expect_identical(cli_args("--offline", would_run = "a", runner = r2), 1L)
})

test_that("without --offline the network list is not consulted and the names pass through", {
  r <- fake_runner()
  called <- FALSE
  code <- suppressMessages(run_pipeline_cli(
    "--names=fetched", root = project_root, run_fn = r$fn,
    outdated_fn = function(...) { called <<- TRUE; "fetched" }
  ))
  expect_identical(code, 0L)
  expect_false(called)
  expect_identical(r$calls$names, "fetched")
  # no --names: the runner gets NULL (everything outdated)
  r2 <- fake_runner()
  cli_args(character(), runner = r2)
  expect_null(r2$calls$names)
})

test_that("--offline on a project with no network list, or a failed lookup, is 3 (could not tell), not a pass", {
  r <- fake_runner()
  code <- cli_args(c("--project=ccd_full", "--offline"), would_run = "a", runner = r,
                   network = list(main = "fetched"))
  expect_identical(code, 3L)
  expect_identical(r$calls$n, 0L)
  boom <- function(...) stop("store unreadable")
  msgs <- testthat::capture_messages(
    code2 <- run_pipeline_cli("--offline", root = project_root, network = list(main = "fetched"),
                              run_fn = r$fn, outdated_fn = boom)
  )
  expect_identical(code2, 3L)
  expect_match(paste(msgs, collapse = ""), "store unreadable")
  expect_identical(r$calls$n, 0L)
})

test_that("a usage error is 2 and runs nothing", {
  r <- fake_runner()
  expect_identical(cli_args("--names=", runner = r), 2L)
  expect_identical(cli_args("--nope", runner = r), 2L)
  expect_identical(r$calls$n, 0L)
})

test_that("every name in PIPELINE_NETWORK_TARGETS is a target of its project's script", {
  skip_if_not_installed("crew")
  for (p in names(PIPELINE_NETWORK_TARGETS)) {
    sc <- PIPELINE_PROJECTS[[p]]$script
    withr::local_envvar(ASTRO_PROJECT = p)
    mf <- withr::with_dir(project_root, targets::tar_manifest(fields = "name", script = sc))
    expect_true(all(PIPELINE_NETWORK_TARGETS[[p]] %in% mf$name), info = p)
  }
  expect_true("main" %in% names(PIPELINE_NETWORK_TARGETS))
  expect_true("flipped_tail" %in% names(PIPELINE_NETWORK_TARGETS))
  # the check can fail: a name that is not a target is not found
  expect_false("no_such_target" %in% withr::with_dir(project_root,
    targets::tar_manifest(fields = "name", script = "_targets.R"))$name)
})

test_that("pipeline_would_run gives the named targets and their outdated ancestors", {
  skip_if_not_installed("crew")
  dir <- local_scratch_project(paste(
    "list(tar_target(a, 1), tar_target(b, a + 1), tar_target(c, 2))", sep = "\n"
  ))
  all_out <- pipeline_would_run(dir, "_targets.R", "_targets")
  expect_setequal(all_out, c("a", "b", "c"))
  expect_setequal(pipeline_would_run(dir, "_targets.R", "_targets", names = "b"), c("a", "b"))
  expect_setequal(pipeline_would_run(dir, "_targets.R", "_targets", names = "c"), "c")
})

test_that("run_pipeline_with_metrics(names=) builds only those targets", {
  skip_if_not_installed("crew")
  dir <- local_scratch_project(paste(
    "list(tar_target(a, 1), tar_target(b, a + 1), tar_target(c, 2))", sep = "\n"
  ))
  res <- quiet_run(dir, scratch_cfg(), "names-run", git_sha = "abc", names = "b")
  expect_equal(res$exit_code, 0L)
  tg <- metrics_table(dir, "targets")
  built <- tg$target[tg$status == "completed"]
  expect_setequal(built, c("a", "b"))
  expect_false("c" %in% tg$target)
})
