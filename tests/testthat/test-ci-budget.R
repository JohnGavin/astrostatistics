# Guard against GitHub-hosted Actions minutes (astrostatistics#39, llm#1873). The checker is
# ci_budget_check() in helper-ci-budget.R; the rules are listed there. Offline: no network, no data/.

fx <- function(name) file.path(project_root, "tests", "testthat", "fixtures", "ci-budget", name)

test_that("every workflow in .github/workflows follows the hosted-minutes rules", {
  wf_dir <- file.path(project_root, ".github", "workflows")
  files <- list.files(wf_dir, pattern = "\\.ya?ml$", full.names = TRUE)
  expect_gt(length(files), 0L)
  for (f in files) {
    v <- ci_budget_check(f)
    expect_equal(nrow(v), 0L, info = ci_budget_report(v))
  }
})

test_that("the fixtures that follow the rules pass", {
  for (name in c("pass-baseline.yml", "pass-quoted-on-key.yml", "pass-dispatch-only.yml", "pass-hosted-ok-public.yml",
               "pass-schedule-ok.yml")) {
    v <- ci_budget_check(fx(name))
    expect_equal(nrow(v), 0L, info = paste(name, ci_budget_report(v), sep = ": "))
  }
})

test_that("the unquoted `on:` key (read by YAML 1.1 as TRUE) and the quoted one are both seen as the trigger block", {
  expect_true(ci_budget_trigger_block(yaml::read_yaml(fx("pass-baseline.yml")))$found)
  expect_true(ci_budget_trigger_block(yaml::read_yaml(fx("pass-quoted-on-key.yml")))$found)
  expect_identical(ci_budget_trigger_block(yaml::read_yaml(fx("pass-dispatch-only.yml")))$names, "workflow_dispatch")
})

test_that("each failing fixture breaks exactly its one rule", {
  expected <- c(
    "fail-runs-on-hosted.yml" = "runs-on",
    "fail-hosted-ok-wrong-reason.yml" = "runs-on",
    "fail-no-timeout.yml" = "timeout-minutes",
    "fail-push-all-branches.yml" = "triggers",
    "fail-push-no-branches.yml" = "triggers",
    "fail-schedule.yml" = "triggers",
    "fail-schedule-ok-empty-reason.yml" = "triggers",
    "fail-schedule-ok-blank-reason.yml" = "triggers",
    "fail-schedule-ok-placeholder-reason.yml" = "triggers",
    "fail-schedule-ok-short-reason.yml" = "triggers",
    "fail-schedule-ok-elsewhere.yml" = "triggers",
    "fail-no-concurrency.yml" = "concurrency",
    "fail-concurrency-no-cancel.yml" = "concurrency",
    "fail-two-jobs-one-hosted.yml" = "runs-on"
  )
  for (name in names(expected)) {
    v <- ci_budget_check(fx(name))
    expect_identical(unique(v$rule), unname(expected[[name]]), info = paste(name, ci_budget_report(v), sep = ": "))
    expect_equal(nrow(v), 1L, info = paste(name, ci_budget_report(v), sep = ": "))
  }
})

test_that("a hosted-ok line covers only its own job, and failures name the file, job and rule", {
  v <- ci_budget_check(fx("fail-two-jobs-one-hosted.yml"))
  expect_identical(v$job, "second")
  expect_identical(v$file, "fail-two-jobs-one-hosted.yml")
  expect_match(ci_budget_report(v), "fail-two-jobs-one-hosted.yml / job second / rule runs-on", fixed = TRUE)
  w <- ci_budget_check(fx("fail-hosted-ok-wrong-reason.yml"))
  expect_match(w$message, "hosted-ok: public repo", fixed = TRUE)
  expect_match(w$message, "hosted-ok: cheap", fixed = TRUE)
})

test_that("a workflow with no trigger block or no jobs is reported, not passed", {
  f <- withr::local_tempfile(fileext = ".yml")
  writeLines(c("name: x", "jobs:", "  a:", "    runs-on: self-hosted", "    timeout-minutes: 5"), f)
  v <- ci_budget_check(f)
  expect_true("triggers" %in% v$rule)
  writeLines(c("name: x", "on:", "  workflow_dispatch:"), f)
  expect_true("runs-on" %in% ci_budget_check(f)$rule)
})

test_that("a schedule trigger is allowed only with a `# schedule-ok: <reason>` comment line that has a reason", {
  expect_equal(nrow(ci_budget_check(fx("pass-schedule-ok.yml"))), 0L)
  none <- ci_budget_check(fx("fail-schedule.yml"))
  expect_match(none$message, "schedule", fixed = TRUE)
  expect_match(none$message, "# schedule-ok: <reason>", fixed = TRUE)
  f <- withr::local_tempfile(fileext = ".yml")
  txt <- readLines(fx("pass-schedule-ok.yml"))
  # the other rules still apply to a scheduled workflow: no timeout, a push to every branch
  writeLines(sub("    timeout-minutes: 10\n", "", paste(txt, collapse = "\n")), f)
  expect_true("timeout-minutes" %in% ci_budget_check(f)$rule)
  writeLines(sub("workflow_dispatch:", "workflow_dispatch:\n  push:", paste(txt, collapse = "\n")), f)
  expect_true("triggers" %in% ci_budget_check(f)$rule)
})
