# The two-builds cost table (R/two_builds_cost.R) on a small fake git log and run log.
fake_log <- c(
  "@@aaaaaaa1\t2026-11-10T10:00:00+00:00",
  "",
  "10\t2\tR/dashboard_artifact.R",
  "3\t1\tdashboard/lib/charts.js",
  "5\t0\tdashboard/_quarto.yml",
  "7\t7\tR/fetch.R",
  "@@bbbbbbb2\t2026-11-09T09:00:00+00:00",
  "",
  "-\t-\tdashboard/img.png",
  "4\t4\tdashboard/lib/{old.js => route.js}",
  "@@ccccccc3\t2026-11-08T08:00:00+00:00",
  "",
  "1\t1\tREADME.md"
)
sets <- list(artifact = c("^R/dashboard_artifact\\.R$", "^dashboard/lib/route\\.js$"),
             site = "^dashboard/_quarto\\.yml$",
             shared = "^dashboard/")

test_that("numstat lines are parsed per commit; binary files count no lines; a rename counts under its new path", {
  n <- parse_numstat_log(fake_log)
  expect_identical(nrow(n), 7L)
  expect_identical(unique(n$sha), c("aaaaaaa1", "bbbbbbb2", "ccccccc3"))
  expect_identical(n$date[1], "2026-11-10")
  expect_identical(n$path[n$sha == "bbbbbbb2"], c("dashboard/img.png", "dashboard/lib/route.js"))
  expect_identical(n$added[n$path == "dashboard/img.png"], 0)
  expect_identical(nrow(parse_numstat_log(character())), 0L)
})

test_that("each path goes to the first set that matches, in order; other paths are not dashboard files", {
  expect_identical(classify_dashboard_path(c("R/dashboard_artifact.R", "dashboard/lib/route.js", "dashboard/_quarto.yml",
                                             "dashboard/lib/charts.js", "R/fetch.R"), sets),
                   c("artifact", "artifact", "site", "shared", NA))
})

test_that("one row per dashboard commit with lines by set and the artifact share", {
  b <- two_builds_cost_by_commit(parse_numstat_log(fake_log), sets)
  expect_identical(b$sha, c("aaaaaaa1", "bbbbbbb2"))
  expect_identical(b$artifact_lines, c(12, 8))
  expect_identical(b$shared_lines, c(4, 0))
  expect_identical(b$site_lines, c(5, 0))
  expect_equal(b$artifact_share, c(12 / 21, 1))
})

test_that("seconds by build come from the named run-log stages and steps; the summary totals both", {
  rl <- data.frame(stage = c("dashboard", "dashboard", "dashboard", "artifact-publish", "1b"),
                   run = c("d1", "d1", "d1", "p1", "x"), step = c("dashboard:render", "dashboard:site", "dashboard:checks", "stage", "download"),
                   seconds_sum = c(10, 50, 2, 6, 100), stringsAsFactors = FALSE)
  st <- list(artifact = list(stage = c("artifact-build", "artifact-publish"), steps = NULL),
             site = list(stage = "dashboard", steps = c("dashboard:render", "dashboard:checks")))
  s <- two_builds_seconds(rl, st)
  expect_identical(s$seconds, c(6, 12))
  expect_identical(s$runs, c(1L, 1L))
  b <- two_builds_cost_by_commit(parse_numstat_log(fake_log), sets)
  sm <- two_builds_summary(b, s, scopes = list(all = b$sha, recent = "aaaaaaa1"))
  expect_identical(sm$artifact[sm$scope == "all"], 20)
  expect_equal(sm$artifact_share[sm$scope == "all"], 20 / 29)
  expect_equal(sm$artifact_share[sm$scope == "recent"], 12 / 21)
  expect_equal(sm$artifact_share[sm$measure == "build and check seconds"], 6 / 18)
})

test_that("the shipped file sets put known files where the rule says (config.R DASHBOARD_COST)", {
  known <- c("R/dashboard_artifact.R", "dashboard/css/artifact.css", "dashboard/lib/backend-snapshot.js", "scripts/check_artifact_browser.mjs",
             "dashboard/_quarto.yml", "dashboard/lib/backend-live.js", "scripts/build_dashboard.R",
             "dashboard/lib/charts.js", "dashboard/signal.qmd", "R/dashboard_checks.R", "tests/testthat/test-dashboard-checks.R",
             "R/fetch.R", "README.md")
  expect_identical(classify_dashboard_path(known, DASHBOARD_COST$file_sets),
                   c("artifact", "artifact", "artifact", "artifact", "site", "site", "site", "shared", "shared", "shared", "shared", NA, NA))
  # every pattern of the artifact-only and site-only sets still names a file of the repository
  tracked <- suppressWarnings(system2("git", c("-C", shQuote(project_root), "ls-files"), stdout = TRUE))
  skip_if(length(tracked) == 0L, "no git file list")
  for (nm in c("artifact", "site")) {
    for (p in DASHBOARD_COST$file_sets[[nm]]) expect_true(any(grepl(p, tracked, perl = TRUE)), info = paste(nm, p))
  }
})

test_that("an artifact build writes three run-log rows in stage dashboard-artifact, and the cost table counts them", {
  r <- artifact_run_log_rows("run1", 2.5, 0.5, 1000, "abc", "2026-11-13T00:00:00Z")
  expect_identical(r$step, c("artifact:build", "artifact:folder", "artifact:checks"))
  expect_identical(unique(r$stage), "dashboard-artifact")
  expect_identical(r$bytes_out, c(NA, 1000, NA))
  s <- two_builds_seconds(as.data.frame(r), DASHBOARD_COST$stages)
  expect_identical(s$seconds[s$build == "artifact"], 3)
})
