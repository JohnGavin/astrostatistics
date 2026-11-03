testthat::local_edition(3)

stub_df <- function(dir, body) {
  p <- file.path(dir, "df_stub.sh")
  writeLines(c("#!/bin/sh", body), p)
  Sys.chmod(p, "0755")
  p
}

test_that("free_disk_bytes reads df, and returns NA when df cannot be read", {
  d <- withr::local_tempdir()
  real <- free_disk_bytes(d)
  expect_true(is.numeric(real) && real > 0)
  # a stub that prints a df table: Available is the 4th field, in KiB
  ok <- stub_df(d, c(
    "echo 'Filesystem 1024-blocks Used Available Capacity Mounted on'",
    "echo '/dev/x 1000000 400000 2048 40% /'"
  ))
  expect_equal(free_disk_bytes(d, df_cmd = ok), 2048 * 1024)
  # unreadable: nonsense output, a failing df, a missing df
  expect_true(is.na(free_disk_bytes(d, df_cmd = stub_df(d, "echo nonsense"))))
  expect_true(is.na(free_disk_bytes(d, df_cmd = stub_df(d, "exit 1"))))
  expect_true(is.na(free_disk_bytes(d, df_cmd = file.path(d, "no_such_df"))))
  expect_true(is.na(free_disk_bytes(d, df_cmd = stub_df(d, c(
    "echo header", "echo '/dev/x 1 1 notanumber 1% /'"
  )))))
})

test_that("the guard decides ok / refuse / indeterminate on fake free space", {
  g <- function(free_gib, proj_gib, floor) {
    disk_guard_decision(free_gib * GIB, proj_gib * GIB, floor)
  }
  expect_equal(g(100, 10, 40)$decision, "ok")
  expect_equal(g(100, 10, 40)$exit_code, 0L)
  # the boundary: exactly the floor is ok, one byte under is refused
  expect_equal(g(50, 10, 40)$decision, "ok")
  expect_equal(disk_guard_decision(50 * GIB - 1 - 10 * GIB, 0, 40)$decision, "refuse")
  expect_equal(g(45, 10, 40)$decision, "refuse")
  expect_equal(g(45, 10, 40)$exit_code, 1L)
  expect_match(g(45, 10, 40)$reason, "below the 40.0 GiB floor")
  # projected growth alone can refuse
  expect_equal(g(100, 70, 40)$decision, "refuse")
  # unreadable free space: cannot tell, never "ok"
  r <- disk_guard_decision(NA_real_, 10 * GIB, 40)
  expect_equal(r$decision, "indeterminate")
  expect_equal(r$exit_code, 3L)
  expect_false(identical(r$decision, "ok"))
  # no measured projection: decided on free space alone, and the reason says so
  np <- disk_guard_decision(100 * GIB, NA_real_, 40)
  expect_equal(np$decision, "ok")
  expect_match(np$reason, "no projection")
  expect_equal(disk_guard_decision(30 * GIB, NA_real_, 40)$decision, "refuse")
  # a bad floor is an error, not a silent pass
  expect_error(disk_guard_decision(1, 1, -1), "non-negative")
  expect_error(disk_guard_decision(1, 1, NA_real_), "non-negative")
})

test_that("projected growth is mean branch bytes times the branches still missing", {
  meta <- tibble::tibble(
    parent = c("y", "y", "y", "w", NA, "other"),
    bytes = c(100, 200, 300, 10, 999, 5000)
  )
  # y: mean 200, 3 present, 10 planned -> 7 missing = 1400; w: mean 10, 1 present -> 9 missing = 90
  p <- project_new_bytes(meta, c("y", "w"), 10)
  expect_equal(p$bytes, 1400 + 90)
  expect_equal(p$basis, "y,w")
  # nothing missing -> zero growth, but still a measured basis
  expect_equal(project_new_bytes(meta, "y", 3)$bytes, 0)
  expect_equal(project_new_bytes(meta, "y", 2)$bytes, 0)
  # a parent with no branches contributes nothing; none at all -> NA, basis "none"
  none <- project_new_bytes(meta, "absent", 10)
  expect_true(is.na(none$bytes))
  expect_equal(none$basis, "none")
})

test_that("the watcher stops below the hard floor, tolerates one bad reading, stops on five", {
  hard <- 15 * GIB
  expect_equal(disk_watch_step(100 * GIB, hard)$action, "ok")
  expect_equal(disk_watch_step(15 * GIB, hard)$action, "ok")
  s <- disk_watch_step(15 * GIB - 1, hard)
  expect_equal(s$action, "stop")
  expect_match(s$reason, "below the hard floor")
  one <- disk_watch_step(NA_real_, hard, unreadable = 0L)
  expect_equal(one$action, "ok")
  expect_equal(one$unreadable, 1L)
  expect_equal(disk_watch_step(100 * GIB, hard, unreadable = 4L)$unreadable, 0L)
  five <- disk_watch_step(NA_real_, hard, unreadable = 4L)
  expect_equal(five$action, "stop")
  expect_match(five$reason, "unreadable 5 times")
})

test_that("the watcher stops a long-running scratch pipeline when the floor is above free space", {
  skip_if_not_installed("crew")
  skip_if_not_installed("callr")
  dir <- local_scratch_project(paste(
    "list(tar_target(slow, { Sys.sleep(120); 1 }))", sep = "\n"
  ))
  t0 <- Sys.time()
  w <- watch_tar_make(
    dir, hard_floor_bytes = 1e9 * GIB, poll_s = 1, grace_s = 30,
    log_file = file.path(dir, "tar_make.log")
  )
  took <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
  expect_true(w$stopped)
  expect_match(w$stop_reason, "below the hard floor")
  expect_lt(took, 90) # the 120 s target was cut short
  expect_gte(nrow(w$samples), 2L)
  expect_true(all(is.finite(w$samples$free_bytes)))
  # the interrupted store is resumable: a normal run now completes the target
  writeLines(c(
    "library(targets)",
    "list(tar_target(slow, { Sys.sleep(0.1); 1 }))"
  ), file.path(dir, "_targets.R"))
  w2 <- watch_tar_make(dir, hard_floor_bytes = 0, poll_s = 1,
                       log_file = file.path(dir, "tar_make2.log"))
  expect_false(w2$stopped)
  expect_equal(w2$exit_status, 0L)
})

test_that("the watcher stops a run when free space is unreadable five times", {
  skip_if_not_installed("crew")
  dir <- local_scratch_project("list(tar_target(slow, { Sys.sleep(120); 1 }))")
  w <- watch_tar_make(
    dir, hard_floor_bytes = 0, poll_s = 0.5, grace_s = 30,
    free_fn = function(path) NA_real_, max_unreadable = 3L,
    log_file = file.path(dir, "tar_make.log")
  )
  expect_true(w$stopped)
  expect_match(w$stop_reason, "unreadable 3 times")
})
