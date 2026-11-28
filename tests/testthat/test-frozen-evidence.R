testthat::local_edition(3)

# issues/0005: the quality-flag target overwrote the stage 1b evidence that plan 0007 quotes. A past stage's
# committed evidence must stay as it was, so no target may write to a path in FROZEN_EVIDENCE (config.R).

# Every path a target command builds with rec_path(<plans_dir>, <stem>): the call is found in the command's
# syntax tree and evaluated with the settings lists the pipeline passes. Writers that do not use rec_path()
# (the control and follow-up tables) are not covered here.
target_output_paths <- function(commands, env) {
  walk <- function(e) {
    if (is.call(e)) {
      if (identical(e[[1]], as.name("rec_path"))) {
        return(eval(e, env))
      }
      return(unlist(lapply(as.list(e), walk), use.names = FALSE))
    }
    character(0)
  }
  unlist(lapply(commands, function(cmd) walk(parse(text = cmd)[[1]])), use.names = FALSE)
}

pipeline_commands <- function() {
  skip_if_not_installed("targets")
  skip_if_not_installed("callr")
  man <- withr::with_dir(project_root, targets::tar_manifest(
    fields = c("name", "command"), callr_function = callr::r
  ))
  stats::setNames(man$command, man$name)
}

pipeline_env <- function() {
  gl <- stage_cfg_globals(CONFIG, CONFIG_STAGES)
  env <- list2env(list(cfg_plans = gl$CFG_PLANS, cfg_quality_findings = gl$CFG_QUALITY_FINDINGS,
                       cfg_forecast_history = gl$CFG_FORECAST_HISTORY, cfg_b_posthoc = gl$CFG_B_POSTHOC,
                       rec_path = rec_path), parent = baseenv())
  env
}

test_that("the frozen evidence files exist and are committed", {
  expect_gt(length(FROZEN_EVIDENCE), 1)
  for (f in FROZEN_EVIDENCE) expect_true(file.exists(file.path(project_root, f)), info = f)
})

test_that("no target writes to a frozen past-stage evidence file", {
  cmds <- pipeline_commands()
  env <- pipeline_env()
  written <- lapply(cmds, target_output_paths, env = env)
  # positive control: the extraction does see the quality-flag outputs (an empty result would pass vacuously)
  expect_gt(length(written[["out_quality_flag_findings_findings"]]), 0)
  expect_gt(length(unlist(written)), 10)
  hit <- names(written)[vapply(written, function(p) any(p %in% FROZEN_EVIDENCE), logical(1))]
  expect_identical(hit, character(0))
})

test_that("the quality-flag outputs are named by the stage set in config.R", {
  cmds <- pipeline_commands()
  env <- pipeline_env()
  st <- CONFIG$quality_flag_stage
  expect_true(is.character(st) && length(st) == 1 && nzchar(st))
  expect_identical(target_output_paths(cmds[["out_quality_flag_findings_findings"]], env),
                   file.path("plans", paste0("quality_flag_findings_", st, ".csv")))
  expect_identical(target_output_paths(cmds[["out_quality_flag_findings_by_camera"]], env),
                   file.path("plans", paste0("quality_flag_by_camera_", st, ".csv")))
})

test_that("the guard can fail: a stage name that is empty maps back onto a frozen path", {
  # an invented setting for the check only; rec_path() of the unsuffixed stem is exactly the frozen file
  p <- rec_path("plans", "quality_flag_findings")
  expect_true(p %in% FROZEN_EVIDENCE)
})
