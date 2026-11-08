testthat::local_edition(3)

autometric_line <- function(pid, worker, epoch, core, cpu, rss, task, status = 0) {
  paste("__AUTOMETRIC__", "0.1.2", pid, worker, status, epoch, core, cpu, rss,
        "446945837056", task, "__AUTOMETRIC__", sep = "|")
}

test_that("crew worker logs are parsed; damaged lines are dropped and counted", {
  d <- withr::local_tempdir()
  writeLines(c(
    "some other log line",
    autometric_line(11, "crew_log_a", "1793723245.5", "6.3", "0.5", "313065472", "t1"),
    autometric_line(11, "crew_log_a", "1793723250.5", "0.0", "0.0", "400000000", "t2"),
    "__AUTOMETRIC__|0.1.2|11|crew_log_a|0|179372", # cut off by a killed worker
    autometric_line(11, "crew_log_a", "1793723251.5", "0.0", "0.0", "1", "t2", status = 1)
  ), file.path(d, "crew_log_a.log"))
  m <- read_crew_metrics(d)
  expect_equal(nrow(m), 2L)
  expect_equal(attr(m, "n_bad"), 2L)
  expect_equal(m$rss_bytes, c(313065472, 400000000))
  expect_equal(m$task, c("t1", "t2"))
  expect_equal(m$worker, c("crew_log_a", "crew_log_a"))
  expect_equal(as.numeric(m$time[1]), 1793723245.5)
  # since drops older samples
  expect_equal(nrow(read_crew_metrics(d, since = as.POSIXct(1793723248, tz = "UTC"))), 1L)
  # a missing directory is an empty table, not an error
  expect_equal(nrow(read_crew_metrics(file.path(d, "nope"))), 0L)
})

fake_meta <- function() {
  t_end <- as.POSIXct("2026-11-03 12:00:20", tz = "UTC")
  tibble::tibble(
    name = c("x", "y_aaa", "y_bbb", "y", "w", "old"),
    type = c("stem", "branch", "branch", "pattern", "stem", "stem"),
    parent = c(NA, "y", "y", NA, NA, NA),
    time = as.POSIXct(c("2026-11-03 12:00:01", "2026-11-03 12:00:10",
                        "2026-11-03 12:00:20", NA, "2026-11-03 12:00:21",
                        "2026-10-01 00:00:00"), tz = "UTC"),
    seconds = c(0.5, 8, 9, 17, 0.2, 3),
    bytes = c(10, 100, 200, 300, 5, 7),
    warnings = c(NA, NA, "careful", NA, NA, NA),
    error = c(NA, NA, NA, NA, "boom", NA)
  )
}

test_that("target rows: status, branches, memory attributed by task name and window", {
  progress <- tibble::tibble(
    name = c("x", "y_aaa", "y_bbb", "y", "w", "old", "unfinished"),
    progress = c("completed", "completed", "completed", "completed", "errored",
                 "skipped", "started")
  )
  meta <- fake_meta()
  crew <- tibble::tibble(
    worker = c("wA", "wA", "wA", "wB", "wB"), pid = c(1L, 1L, 1L, 2L, 2L),
    time = as.POSIXct(c("2026-11-03 12:00:04", "2026-11-03 12:00:08",
                        "2026-11-03 12:00:09", "2026-11-03 12:00:14",
                        "2026-11-03 12:00:19"), tz = "UTC"),
    rss_bytes = c(5e8, 7e8, 6e8, 3e8, 3.5e8),
    core_pct = c(100, 100, 50, 90, 90), cpu_pct = 1,
    task = c("y_aaa", "y_aaa", "y_aaa", "y_bbb", "y_bbb")
  )
  deployment <- tibble::tibble(name = c("x", "w"), deployment = c("main", "worker"))
  r <- build_target_rows("run1", meta, progress, deployment, crew, since = as.POSIXct("2026-11-03 12:00:00", tz = "UTC"))
  # skipped target and the pattern parent are not rows; the unfinished one is
  expect_setequal(r$target, c("x", "y_aaa", "y_bbb", "w", "unfinished"))
  row <- function(t) r[r$target == t, ]
  expect_equal(row("y_aaa")$worker, "wA")
  expect_equal(row("y_aaa")$worker_rss_peak_bytes, 7e8)
  expect_equal(row("y_aaa")$n_samples, 3L)
  expect_equal(row("y_aaa")$family, "y")
  expect_equal(row("y_aaa")$seconds, 8)
  expect_equal(row("y_aaa")$bytes, 100)
  expect_equal(row("y_bbb")$worker, "wB")
  expect_equal(row("y_bbb")$worker_rss_peak_bytes, 3.5e8)
  expect_equal(row("y_bbb")$warnings, "careful")
  expect_equal(as.numeric(row("y_aaa")$start_utc), as.numeric(row("y_aaa")$end_utc) - 8)
  # no sample for the task: NA memory, never a made-up number; main deployment is labelled
  expect_true(is.na(row("w")$worker_rss_peak_bytes))
  expect_equal(row("w")$status, "errored")
  expect_equal(row("w")$error, "boom")
  expect_true(is.na(row("w")$worker))
  expect_equal(row("x")$worker, "main")
  # a target still running when the run stopped carries no old-build numbers
  expect_equal(row("unfinished")$status, "started")
  expect_true(is.na(row("unfinished")$seconds))
  expect_true(is.na(row("unfinished")$bytes))
  expect_snapshot(print(as.data.frame(r[order(r$target), c("target", "family", "status", "worker", "worker_rss_peak_bytes", "n_samples")])))
})

test_that("a sample outside the target's own window is not attributed to it", {
  progress <- tibble::tibble(name = "y_aaa", progress = "completed")
  meta <- fake_meta()[2, ]
  crew <- tibble::tibble(
    worker = "wA", pid = 1L,
    time = as.POSIXct(c("2026-11-03 11:00:00", "2026-11-03 12:00:08"), tz = "UTC"),
    rss_bytes = c(9e9, 7e8), core_pct = 1, cpu_pct = 1, task = "y_aaa"
  )
  r <- build_target_rows("run1", meta, progress, NULL, crew)
  expect_equal(r$worker_rss_peak_bytes, 7e8) # the 9 GB sample an hour earlier is excluded
})

test_that("rows left over from a run that never started are dropped by `since`", {
  progress <- tibble::tibble(name = c("x", "old"), progress = c("completed", "completed"))
  r <- build_target_rows("run1", fake_meta(), progress, since = as.POSIXct("2026-11-03 12:00:00", tz = "UTC"))
  expect_equal(r$target, "x")
})

test_that("worker rows and the summary roll up the target rows", {
  progress <- tibble::tibble(name = c("x", "y_aaa", "y_bbb"),
                             progress = "completed")
  crew <- tibble::tibble(
    worker = c("wA", "wA", "wB"), pid = c(1L, 1L, 2L),
    time = as.POSIXct(c("2026-11-03 12:00:04", "2026-11-03 12:00:08",
                        "2026-11-03 12:00:19"), tz = "UTC"),
    rss_bytes = c(5e8, 7e8, 3e8), core_pct = c(100, 50, 90), cpu_pct = 1,
    task = c("y_aaa", "y_aaa", "y_bbb")
  )
  tr <- build_target_rows("run1", fake_meta(), progress, NULL, crew)
  wk <- build_worker_rows("run1", crew, tr)
  expect_equal(wk$rss_peak_bytes[wk$worker == "wA"], 7e8)
  expect_equal(wk$n_samples[wk$worker == "wA"], 2L)
  expect_equal(wk$cpu_core_pct_mean[wk$worker == "wA"], 75)
  expect_equal(wk$n_targets[wk$worker == "wA"], 1L)
  sm <- build_summary_rows(tr, "run1", "S", "abc", "2026-11-03T12:00:00Z")
  expect_equal(sm$family, c("(all)", "x", "y"))
  expect_equal(sm$n_built[sm$family == "y"], 2L)
  expect_equal(sm$seconds_sum[sm$family == "y"], 17)
  expect_equal(sm$bytes_sum[sm$family == "(all)"], 10 + 100 + 200)
  expect_equal(sm$peak_rss_mb_max[sm$family == "y"], 700)
  expect_true(is.na(sm$peak_rss_mb_max[sm$family == "x"]))
  expect_equal(sm$n_warned[sm$family == "y"], 1L)
  expect_snapshot(names(sm)) # schema drift
})

test_that("rows that do not fit the schema are rejected, not coerced", {
  tpl <- metrics_schema()$disk
  expect_error(conform_rows(tibble::tibble(run_id = "r"), tpl), "lack")
  expect_error(
    conform_rows(tibble::tibble(run_id = "r", time_utc = Sys.time(),
                                free_bytes = "lots", main_rss_bytes = 1), tpl)
  )
})

test_that("metrics are appended per run id, and a duplicate run id is refused", {
  d <- withr::local_tempdir()
  db <- file.path(d, "m.duckdb")
  tpl <- metrics_schema()
  mk_run <- function(id) {
    tibble::tibble(
      run_id = id, stage = "S", git_sha = "abc", started_utc = Sys.time(),
      ended_utc = Sys.time(), wall_seconds = 1, n_workers = 2L, n_built = 1L,
      n_errored = 0L, n_unfinished = 0L, n_skipped = 0L, exit_status = "ok",
      stop_reason = NA_character_, free_start_bytes = 1e10, free_end_bytes = 9e9,
      free_min_bytes = 9e9, store_start_bytes = 0, store_end_bytes = 10,
      min_free_gib = 40, hard_floor_gib = 15, projected_bytes = NA_real_,
      projected_basis = "none", guard_decision = "ok", metrics_seconds = 5
    )
  }
  disk <- function(id) tibble::tibble(run_id = id, time_utc = Sys.time(),
                                      free_bytes = 1e10, main_rss_bytes = NA_real_)
  con <- metrics_connect(db)
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  metrics_append_run(con, mk_run("r1"), tpl$targets, tpl$workers, disk("r1"))
  metrics_append_run(con, mk_run("r2"), tpl$targets, tpl$workers, disk("r2"))
  expect_equal(DBI::dbReadTable(con, "runs")$run_id, c("r1", "r2"))
  expect_equal(nrow(DBI::dbReadTable(con, "disk")), 2L)
  expect_error(metrics_append_run(con, mk_run("r1"), tpl$targets, tpl$workers, disk("r1")),
               "already hold run")
  expect_equal(nrow(DBI::dbReadTable(con, "runs")), 2L) # the refusal added nothing
  # a bad table in the set adds nothing at all (no half-recorded run)
  bad_disk <- disk("r3")[, c("run_id", "time_utc")]
  expect_error(metrics_append_run(con, mk_run("r3"), tpl$targets, tpl$workers, bad_disk))
  expect_equal(nrow(DBI::dbReadTable(con, "runs")), 2L)
  expect_error(metrics_append_run(con, dplyr::bind_rows(mk_run("a"), mk_run("b")),
                                  tpl$targets, tpl$workers, disk("a")), "exactly one")
})

test_that("the committed summary CSV is appended, and a duplicate run id is refused", {
  d <- withr::local_tempdir()
  csv <- file.path(d, "plans", "pipeline_metrics.csv")
  progress <- tibble::tibble(name = "x", progress = "completed")
  tr <- build_target_rows("r1", fake_meta(), progress)
  a <- build_summary_rows(tr, "r1", "S", "abc", "2026-11-03T12:00:00Z")
  b <- build_summary_rows(tr, "r2", "S", "abc", "2026-11-03T13:00:00Z")
  append_metrics_summary(a, csv)
  all <- append_metrics_summary(b, csv)
  expect_equal(nrow(all), nrow(a) + nrow(b))
  expect_equal(unique(all$run_id), c("r1", "r2"))
  expect_error(append_metrics_summary(a, csv), "never overwritten")
  expect_equal(nrow(utils::read.csv(csv)), nrow(a) + nrow(b))
})

test_that("run-log rows carry the run totals under pm: steps", {
  progress <- tibble::tibble(name = c("x", "w"), progress = c("completed", "errored"))
  tr <- build_target_rows("r1", fake_meta(), progress)
  r <- build_pm_run_log_rows("r1", "S", 8L, tr, wall_seconds = 42, store_end_bytes = 1234,
                             free_min_bytes = 5e9, timestamp_utc = "2026-11-03T12:00:00Z",
                             git_sha = "abc")
  expect_setequal(r$step, c("pm:total_wall", "pm:targets_built", "pm:store_bytes",
                            "pm:free_min_bytes"))
  expect_equal(r$seconds_sum[r$step == "pm:total_wall"], 42)
  expect_equal(r$n_stars[r$step == "pm:targets_built"], 1L)
  expect_equal(r$bytes_out[r$step == "pm:store_bytes"], 1234)
  expect_true(all(names(r) %in% RUN_LOG_COLUMNS))
  d <- withr::local_tempdir()
  append_run_log(r, file.path(d, "run_log.csv"), d)
  expect_error(append_run_log(r, file.path(d, "run_log.csv"), d), "never overwritten")
})

test_that("the run id names the UTC second and the commit", {
  expect_equal(metrics_run_id(as.POSIXct("2026-11-03 12:00:05", tz = "UTC"), "a1b2c3"),
               "20261103T120005Z-a1b2c3")
  expect_equal(metrics_run_id(as.POSIXct("2026-11-03 12:00:05", tz = "UTC"), NA),
               "20261103T120005Z-nosha")
})

test_that("a run of a scratch pipeline records per-target time, bytes, memory and status", {
  skip_if_not_installed("crew")
  skip_if_not_installed("autometric")
  dir <- local_scratch_project(SLOW_BRANCHES)
  cfg <- scratch_cfg()
  res <- quiet_run(dir, cfg, "scratch", git_sha = "abc123")
  expect_equal(res$exit_code, 0L)
  runs <- metrics_table(dir, "runs")
  expect_equal(nrow(runs), 1L)
  expect_equal(runs$run_id, res$run_id)
  expect_equal(runs$exit_status, "ok")
  expect_equal(runs$git_sha, "abc123")
  expect_equal(runs$n_built, 5L) # x, z and three y branches
  expect_equal(runs$n_errored, 0L)
  expect_gt(runs$wall_seconds, 2.5)
  expect_equal(runs$n_workers, 2L)
  expect_gt(runs$store_end_bytes, runs$store_start_bytes)
  expect_true(is.finite(runs$free_start_bytes) && is.finite(runs$free_min_bytes))
  expect_lte(runs$free_min_bytes, runs$free_start_bytes)
  tg <- metrics_table(dir, "targets")
  expect_setequal(tg$target[tg$family == "x"], "x")
  y <- tg[tg$family == "y", ]
  expect_equal(nrow(y), 3L)
  expect_true(all(y$status == "completed"))
  expect_true(all(y$seconds > 2.4))
  expect_true(all(y$bytes > 0))
  # each 2.5 s branch spans at least one 1 s sample: its worker and memory are known
  expect_false(anyNA(y$worker_rss_peak_bytes))
  expect_true(all(y$worker_rss_peak_bytes > 50e6)) # an R process is well over 50 MB
  expect_true(all(startsWith(y$worker, "crew_log_")))
  wk <- metrics_table(dir, "workers")
  expect_true(all(y$worker %in% wk$worker))
  expect_gt(nrow(metrics_table(dir, "disk")), 2L)
  # committed summaries
  sm <- utils::read.csv(file.path(dir, cfg$metrics_csv))
  expect_equal(sm$n_built[sm$family == "y"], 3L)
  rl <- utils::read.csv(file.path(dir, cfg$run_log_csv))
  expect_equal(rl$run, rep(res$run_id, 4L))
  expect_true("pm:total_wall" %in% rl$step)

  # a second run finds nothing to build and is recorded as its own run
  Sys.sleep(1.1) # run ids name the second
  res2 <- quiet_run(dir, cfg, "scratch", git_sha = "abc123")
  expect_equal(res2$exit_code, 0L)
  runs2 <- metrics_table(dir, "runs")
  expect_equal(nrow(runs2), 2L)
  expect_equal(runs2$n_built[2], 0L)
  expect_gte(runs2$n_skipped[2], 5L)
  expect_equal(nrow(metrics_table(dir, "targets")), nrow(tg)) # no rows for skipped targets
})

test_that("a failing target is recorded with its error, and the exit code is 1", {
  skip_if_not_installed("crew")
  dir <- local_scratch_project(paste(
    "tar_option_set(error = 'continue')",
    "list(tar_target(good, 1), tar_target(warned, { warning('careful'); 2 }),",
    "     tar_target(bad, stop('boom')))", sep = "\n"
  ))
  res <- quiet_run(dir, scratch_cfg(), "scratch", git_sha = "abc")
  expect_equal(res$exit_code, 1L)
  runs <- metrics_table(dir, "runs")
  expect_equal(runs$exit_status, "failed")
  tg <- metrics_table(dir, "targets")
  expect_equal(tg$status[tg$target == "bad"], "errored")
  expect_match(tg$error[tg$target == "bad"], "boom")
  expect_equal(tg$status[tg$target == "good"], "completed")
  expect_match(tg$warnings[tg$target == "warned"], "careful")
})

test_that("the guard refuses a run before tar_make starts, and says so in the metrics", {
  dir <- local_scratch_project(SLOW_BRANCHES)
  # 10 GiB free, 40 GiB floor
  res <- quiet_run(dir, scratch_cfg(disk_min_free_gib = 40), "scratch",
                   git_sha = "abc", free_fn = function(path) 10 * GIB)
  expect_equal(res$exit_code, 1L)
  expect_false(dir.exists(file.path(dir, "_targets"))) # tar_make never ran
  runs <- metrics_table(dir, "runs")
  expect_equal(runs$exit_status, "refused_for_space")
  expect_equal(runs$guard_decision, "refuse")
  expect_equal(runs$n_built, 0L)
  # free space unreadable: cannot tell -> exit 3, not started
  dir2 <- local_scratch_project(SLOW_BRANCHES)
  res2 <- quiet_run(dir2, scratch_cfg(), "scratch", git_sha = "abc",
                    free_fn = function(path) NA_real_)
  expect_equal(res2$exit_code, 3L)
  expect_false(dir.exists(file.path(dir2, "_targets")))
  expect_equal(metrics_table(dir2, "runs")$exit_status, "indeterminate")
})

test_that("a run stopped for space is recorded as such and the next run resumes", {
  skip_if_not_installed("crew")
  dir <- local_scratch_project(paste(
    "list(tar_target(a, 1), tar_target(slow, { Sys.sleep(120); a + 1 }))", sep = "\n"
  ))
  # plenty of space for the start check and the first ~7 s of watching (long
  # enough for crew to start and dispatch `slow`), then almost none
  n <- 0L
  fake_free <- function(path) {
    n <<- n + 1L
    if (n <= 8L) 100 * GIB else 1 * GIB
  }
  res <- quiet_run(dir, scratch_cfg(disk_min_free_gib = 40, disk_hard_floor_gib = 15),
                   "scratch", git_sha = "abc", free_fn = fake_free, grace_s = 30)
  expect_equal(res$exit_code, 1L)
  runs <- metrics_table(dir, "runs")
  expect_equal(runs$exit_status, "stopped_for_space")
  expect_match(runs$stop_reason, "below the hard floor")
  expect_lte(runs$free_min_bytes, 1 * GIB)
  # the target that was running is on record as unfinished, with no invented numbers
  tg <- metrics_table(dir, "targets")
  expect_true(tg$status[tg$target == "slow"] %in% c("started", "dispatched", "canceled"))
  expect_true(is.na(tg$seconds[tg$target == "slow"]))
})

test_that("globals defined in _targets.R reach the workers, as under a plain tar_make()", {
  skip_if_not_installed("crew")
  # the real _targets.R builds one global list per stage (CFG_*) this way
  dir <- local_scratch_project(paste(
    "G <- list(v = 5)",
    "list(tar_target(a, G$v), tar_target(b, a + 1))", sep = "\n"
  ))
  res <- quiet_run(dir, scratch_cfg(), "scratch", git_sha = "abc")
  expect_equal(res$exit_code, 0L)
  expect_equal(metrics_table(dir, "runs")$exit_status, "ok")
  expect_equal(metrics_table(dir, "runs")$n_built, 2L)
})

test_that("another targets project runs under the same guard: its own script and store, the main ones untouched", {
  skip_if_not_installed("crew")
  # the default script is broken on purpose: a run that used it would fail
  dir <- local_scratch_project("stop('the main script must not be used')")
  alt <- local_scratch_project(paste(
    "list(tar_target(a, 1:3), tar_target(b, a * 2, pattern = map(a)))", sep = "\n"
  ))
  file.copy(file.path(alt, "_targets.R"), file.path(dir, "_targets_alt.R"))
  res <- quiet_run(dir, scratch_cfg(), "alt-run", git_sha = "abc",
                   script = "_targets_alt.R", store = "_targets_alt")
  expect_equal(res$exit_code, 0L)
  runs <- metrics_table(dir, "runs")
  expect_equal(runs$exit_status, "ok")
  expect_equal(runs$stage, "alt-run")
  expect_equal(runs$n_built, 4L) # a, b_1..b_3 (the pattern parent is not counted)
  expect_true(dir.exists(file.path(dir, "_targets_alt", "objects")))
  expect_false(dir.exists(file.path(dir, "_targets")))
  # a script that is not there is refused before anything starts
  expect_error(quiet_run(dir, scratch_cfg(), "alt-run-2", script = "_nope.R", store = "_nope"),
               "no targets script")
  expect_equal(nrow(metrics_table(dir, "runs")), 1L)
})

test_that("scripts/run_pipeline.R reads --project and refuses an unknown one with usage (2)", {
  rs <- file.path(project_root, "scripts", "run_pipeline.R")
  r <- processx::run("Rscript", c("--vanilla", rs, "--project=nope"), error_on_status = FALSE)
  expect_identical(r$status, 2L)
  expect_match(r$stderr, "usage: run_pipeline.R \\[stage\\] \\[--project=main\\|ccd\\|ccd_full\\|ccd_full_smoke\\|ccd_full_resume\\|ccd_search\\|ccd_search_smoke\\|flipped_tail\\] \\[--names=a,b,...\\] \\[--offline\\]")
  # an empty --names is a usage error too
  r1 <- processx::run("Rscript", c("--vanilla", rs, "--names="), error_on_status = FALSE)
  expect_identical(r1$status, 2L)
  r2 <- processx::run("Rscript", c("--vanilla", rs, "--bogus"), error_on_status = FALSE)
  expect_identical(r2$status, 2L)
  r3 <- processx::run("Rscript", c("--vanilla", rs, "a", "b"), error_on_status = FALSE)
  expect_identical(r3$status, 2L)
  # both registered projects point at files that exist and at distinct stores
  for (p in PIPELINE_PROJECTS) {
    expect_true(file.exists(file.path(project_root, p$script)))
    expect_true(exists(p$config, envir = globalenv()))
  }
})

test_that("a pipeline that cannot start is a failed run, not an ok one with no rows", {
  skip_if_not_installed("crew")
  dir <- local_scratch_project("stop('script is broken')")
  expect_warning(
    res <- quiet_run(dir, scratch_cfg(), "scratch", git_sha = "abc"),
    "tar_manifest failed"
  )
  expect_equal(res$exit_code, 1L)
  runs <- metrics_table(dir, "runs")
  expect_equal(runs$exit_status, "failed")
  expect_match(runs$stop_reason, "script is broken")
  expect_equal(runs$n_built, 0L)
})

test_that("the usage line in the header of scripts/run_pipeline.R lists every project of PIPELINE_PROJECTS", {
  hdr <- readLines(file.path(project_root, "scripts", "run_pipeline.R"), n = 30L)
  usage <- grep("--project=", hdr, value = TRUE, fixed = TRUE)[1]
  listed <- strsplit(sub("^.*--project=([^]]*)].*$", "\\1", usage), "|", fixed = TRUE)[[1]]
  expect_setequal(listed, names(PIPELINE_PROJECTS))
  # the same line names the two options of the command line
  expect_match(usage, "[--names=a,b,...] [--offline]", fixed = TRUE)
  # the check can fail: a line that lacks a project is not equal to the list
  expect_false(setequal(c("main", "ccd"), names(PIPELINE_PROJECTS)))
})
