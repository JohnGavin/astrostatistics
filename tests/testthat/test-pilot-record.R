# Ingestion and verdict of the GitHub Actions pilot (plans/0038-actions-shard-pilot.md): the job logs are parsed by
# committed code, never by hand, and the verdict follows the plan's rules. Offline, on synthetic logs.
testthat::local_edition(3)

baseline <- function() {
  pilot_baseline(utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_baseline_branches)),
                 utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_baseline_search)),
                 utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_baseline_shards)))
}

# the fields of one shard's compute and upload lines, as a healthy run would print them
compute_fields <- function(shard, fetch = 600, write = 10, rss = 9e8, n_ok = 250L, f429 = 0L, search = 100) {
  list(phase = "compute", shard = shard, n_stars = 250L, n_ok = n_ok, n_usable = 145L, rows_kept = 1150000,
       bytes = 2.5e7, fetch_seconds = fetch, write_seconds = write, download_seconds = 300, manifest_seconds = 590,
       search_seconds = search, n_search_ok = 145L, n_search_error = 0L, n_download_failed = 250L - n_ok,
       n_failed_429 = f429, setup_seconds = 40, peak_rss_bytes = rss, started_utc = "2026-12-03T10:00:00Z",
       finished_utc = "2026-12-03T10:15:00Z")
}
upload_fields <- function(shard, status = "uploaded", readback = "PASS", attempts = 1L, rss = 5e8, n429 = 0L) {
  list(phase = "upload", shard = shard, upload_status = status, upload_attempts = attempts, upload_seconds = 12,
       verify_seconds = 1, n_files = 4L, bytes = 2.5e7, n_429_hf = n429, readback_state = readback, readback_seconds = 3,
       peak_rss_bytes = rss, finished_utc = "2026-12-03T10:16:00Z")
}
gh_line <- function(fields, job = "shard (1)") {
  paste0(job, "\tUnknown step\t2026-12-03T10:00:01.1234567Z ", pilot_json_line(fields))
}
plan_fields <- function(n = 4L) list(phase = "plan", n_shards = n, label = "p1", detector = "4-4")
good_log <- function(n = 4L) {
  c("noise before", gh_line(plan_fields(n), "preflight"),
    unlist(lapply(seq_len(n), function(k) c(gh_line(compute_fields(k)), "more noise", gh_line(upload_fields(k))))),
    "noise after")
}
verdict_of <- function(lines = good_log(), n = 4L, cfg = CONFIG_PILOT) {
  p <- pilot_parse_log(lines)
  pilot_verdict(pilot_shards_table(p), n, baseline(), cfg, sector_shards = 2520)
}
state_of <- function(v, check) v$state[v$check == check]

test_that("the log lines are found behind a gh prefix, with CRLF endings, among other lines", {
  p <- pilot_parse_log(sub("$", "\r", good_log()))
  expect_identical(p$plan$n_shards, 4L)
  expect_identical(nrow(p$compute), 4L)
  expect_identical(nrow(p$upload), 4L)
  expect_identical(p$compute$shard, 1:4)
  expect_equal(p$compute$fetch_seconds, rep(600, 4))
  expect_identical(p$upload$upload_status, rep("uploaded", 4))
  expect_identical(pilot_parse_log(c("nothing", "here"))$plan, NULL)
  expect_identical(nrow(pilot_parse_log("nothing")$compute), 0L)
})

test_that("a null is read as NA, and the shard table has one row per shard with the upload fields renamed", {
  l <- c(gh_line(compute_fields(1L, rss = NA_real_)), gh_line(upload_fields(1L)), gh_line(compute_fields(2L)))
  t <- pilot_shards_table(pilot_parse_log(l))
  expect_identical(t$shard, 1:2)
  expect_true(is.na(t$peak_rss_bytes[1]))
  expect_equal(t$upload_peak_rss_bytes[1], 5e8)
  expect_true(is.na(t$upload_status[2])) # shard 2 never reported its upload
  expect_true(all(c("upload_finished_utc", "started_utc", "finished_utc") %in% names(t)))
  expect_identical(anyDuplicated(names(t)), 0L)
})

test_that("a bad line stops the parse and names the line: bad JSON, a missing field, an unknown phase, a repeat", {
  expect_error(pilot_parse_log(c("a", paste0("x PILOT_TIMING {not json"))), "Log line 2")
  short <- compute_fields(1L)
  short$n_ok <- NULL
  expect_error(pilot_parse_log(gh_line(short)), "lacks")
  expect_error(pilot_parse_log(gh_line(list(phase = "dance", shard = 1L))), "unknown phase")
  expect_error(pilot_parse_log(c(gh_line(compute_fields(1L)), gh_line(compute_fields(1L)))), "second compute line")
  expect_error(pilot_parse_log(c(gh_line(plan_fields()), gh_line(plan_fields()))), "second plan line")
})

test_that("the baseline is derived from the committed laptop tables", {
  b <- baseline()
  br <- utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_baseline_branches))
  expect_equal(b$fetch_seconds, stats::median(br$seconds))
  expect_gt(b$search_seconds, 0)
  expect_true(b$usable_share > 0 && b$usable_share < 1)
  expect_gt(b$rows_per_usable, 1000)
})

test_that("a healthy 4-shard run is GO, and every judged check passes", {
  v <- verdict_of()
  expect_identical(state_of(v, "verdict"), "GO")
  for (ck in c("reported", "nonok_share", "failed_429_share", "upload", "readback", "peak_rss_bytes", "fetch_ratio")) {
    expect_identical(state_of(v, ck), "PASS", info = ck)
  }
  expect_identical(utils::tail(v$check, 1L), "verdict")
  # reported numbers are shown and never judged
  expect_true(all(v$state[startsWith(v$check, "projected_sector_hours")] == "REPORTED"))
})

test_that("each NO-GO rule can fail the verdict on its own (the checks can go red)", {
  mutate <- function(f_compute = identity, f_upload = identity, n = 4L) {
    lines <- c(gh_line(plan_fields(n), "p"),
               unlist(lapply(seq_len(n), function(k) c(gh_line(f_compute(compute_fields(k))), gh_line(f_upload(upload_fields(k)))))))
    verdict_of(lines, n)
  }
  cases <- list(
    readback_fail = list(v = mutate(f_upload = function(x) modifyList(x, list(readback_state = "FAIL"))), check = "readback"),
    listing_mismatch = list(v = mutate(f_upload = function(x) modifyList(x, list(upload_status = "listing_mismatch"))), check = "upload"),
    upload_failed = list(v = mutate(f_upload = function(x) modifyList(x, list(upload_status = "upload_failed"))), check = "upload"),
    nonok = list(v = mutate(f_compute = function(x) modifyList(x, list(n_ok = 240L))), check = "nonok_share"),
    f429 = list(v = mutate(f_compute = function(x) modifyList(x, list(n_failed_429 = 3L))), check = "failed_429_share"),
    rss_compute = list(v = mutate(f_compute = function(x) modifyList(x, list(peak_rss_bytes = 2.5e9))), check = "peak_rss_bytes"),
    rss_upload = list(v = mutate(f_upload = function(x) modifyList(x, list(peak_rss_bytes = 2.5e9))), check = "peak_rss_bytes"),
    slow = list(v = mutate(f_compute = function(x) modifyList(x, list(fetch_seconds = 5000))), check = "fetch_ratio")
  )
  for (nm in names(cases)) {
    expect_identical(state_of(cases[[nm]]$v, cases[[nm]]$check), "FAIL", info = nm)
    expect_identical(state_of(cases[[nm]]$v, "verdict"), "NO-GO", info = nm)
  }
})

test_that("the bounds sit where the plan says: the non-ok and 429 bounds are strict, the memory and go-ratio bounds inclusive", {
  b <- baseline()
  at <- function(f) verdict_of(c(gh_line(plan_fields()), unlist(lapply(1:4, function(k) c(gh_line(f(k)), gh_line(upload_fields(k)))))))
  # exactly the go ratio is a pass
  go <- at(function(k) compute_fields(k, fetch = CONFIG_PILOT$pilot_fetch_ratio_go * b$fetch_seconds, write = 0))
  expect_identical(state_of(go, "fetch_ratio"), "PASS")
  # between the go and the no-go bound is neither a go nor a no-go
  mid <- at(function(k) compute_fields(k, fetch = 3 * b$fetch_seconds, write = 0))
  expect_identical(state_of(mid, "fetch_ratio"), "INDETERMINATE")
  expect_identical(state_of(mid, "verdict"), "INDETERMINATE")
  # exactly the no-go ratio is still INDETERMINATE, one second over is a FAIL
  edge <- at(function(k) compute_fields(k, fetch = CONFIG_PILOT$pilot_fetch_ratio_nogo * b$fetch_seconds, write = 0))
  expect_identical(state_of(edge, "fetch_ratio"), "INDETERMINATE")
  over <- at(function(k) compute_fields(k, fetch = CONFIG_PILOT$pilot_fetch_ratio_nogo * b$fetch_seconds + 1, write = 0))
  expect_identical(state_of(over, "fetch_ratio"), "FAIL")
  # the memory bound is inclusive
  rss <- at(function(k) compute_fields(k, rss = CONFIG_PILOT$pilot_rss_max_gb * 1e9))
  expect_identical(state_of(rss, "peak_rss_bytes"), "PASS")
  # the non-ok share must be UNDER the bound: exactly 2 % of 1,000 stars is a fail
  n20 <- at(function(k) compute_fields(k, n_ok = if (k == 1L) 230L else 250L)) # 20 of 1,000
  expect_identical(state_of(n20, "nonok_share"), "FAIL")
  n19 <- at(function(k) compute_fields(k, n_ok = if (k == 1L) 231L else 250L))
  expect_identical(state_of(n19, "nonok_share"), "PASS")
})

test_that("each INDETERMINATE rule keeps the verdict from being a pass", {
  # a shard job that never reported its upload
  lines <- good_log()
  lines <- lines[!grepl('"phase":"upload","shard":4', lines, fixed = TRUE) & !grepl('"shard":4,"upload_status"', lines, fixed = TRUE)]
  v <- verdict_of(lines)
  expect_identical(state_of(v, "reported"), "INDETERMINATE")
  expect_identical(state_of(v, "verdict"), "INDETERMINATE")
  # fewer shards than planned
  v2 <- verdict_of(good_log(3L), n = 4L)
  expect_identical(state_of(v2, "reported"), "INDETERMINATE")
  # the token or the Hub could not be used
  ind <- verdict_of(c(gh_line(plan_fields()), unlist(lapply(1:4, function(k) c(gh_line(compute_fields(k)),
           gh_line(upload_fields(k, status = if (k == 2L) "indeterminate" else "uploaded", readback = if (k == 2L) NA_character_ else "PASS")))))))
  expect_identical(state_of(ind, "upload"), "INDETERMINATE")
  expect_identical(state_of(ind, "readback"), "INDETERMINATE")
  expect_identical(state_of(ind, "verdict"), "INDETERMINATE")
  # no memory figure at all
  nomem <- verdict_of(c(gh_line(plan_fields()), unlist(lapply(1:4, function(k) c(gh_line(compute_fields(k, rss = NA_real_)),
             gh_line(upload_fields(k, rss = NA_real_)))))))
  expect_identical(state_of(nomem, "peak_rss_bytes"), "INDETERMINATE")
  # a log with nothing in it decides nothing, and is not a GO
  empty <- verdict_of("nothing")
  expect_identical(state_of(empty, "verdict"), "INDETERMINATE")
  expect_false("GO" %in% empty$state)
})

test_that("a FAIL outranks an INDETERMINATE answer in the verdict", {
  l <- c(gh_line(plan_fields()), unlist(lapply(1:4, function(k) c(gh_line(compute_fields(k, f429 = if (k == 1L) 12L else 0L)),
          gh_line(upload_fields(k, status = if (k == 2L) "indeterminate" else "uploaded"))))))
  v <- verdict_of(l)
  expect_identical(state_of(v, "failed_429_share"), "FAIL")
  expect_identical(state_of(v, "upload"), "INDETERMINATE")
  expect_identical(state_of(v, "verdict"), "NO-GO")
  expect_match(v$reason[v$check == "verdict"], "failed_429_share")
})

test_that("the thresholds come from the config handed in: a stricter config turns a pass into a fail", {
  strict <- modifyList(CONFIG_PILOT, list(pilot_rss_max_gb = 0.1))
  expect_identical(state_of(verdict_of(cfg = strict), "peak_rss_bytes"), "FAIL")
  expect_identical(state_of(verdict_of(), "peak_rss_bytes"), "PASS")
})

test_that("the projection is derived: shards of the sector over the jobs, times the median job", {
  sel <- utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_selection_csv))
  n <- pilot_sector_shards(sel, CONFIG_CCD_FULL$shard_size)
  expect_equal(n, sum(ceiling(sel$n_stars / CONFIG_CCD_FULL$shard_size)))
  expect_gt(n, sum(sel$n_stars) / CONFIG_CCD_FULL$shard_size - 1)
  v <- verdict_of()
  job <- v$value[v$check == "job_seconds_median"]
  expect_equal(job, 40 + 610 + 100 + 12 + 1 + 3)
  for (j in CONFIG_PILOT$pilot_projection_jobs) {
    h <- v$value[v$check == sprintf("projected_sector_hours_at_%d_jobs", j)]
    expect_equal(h, ceiling(2520 / j) * job / 3600)
  }
})

test_that("the records are written once, pass the structural checks of plan tables, and are never overwritten", {
  d <- withr::local_tempdir()
  p <- pilot_parse_log(good_log())
  paths <- pilot_write_records(pilot_shards_table(p), verdict_of(), d, run_id = "123456")
  expect_identical(basename(paths), c("actions_pilot_shards.csv", "actions_pilot_verdict.csv"))
  for (f in paths) expect_identical(plan_csv_problems(f), character(0))
  s <- utils::read.csv(paths[1])
  expect_identical(nrow(s), 4L)
  expect_identical(unique(as.character(s$run_id)), "123456")
  expect_error(pilot_write_records(pilot_shards_table(p), verdict_of(), d, run_id = "9"), "Refusing to overwrite")
  tagged <- pilot_write_records(pilot_shards_table(p), verdict_of(), d, run_id = "9", tag = "second")
  expect_identical(basename(tagged), c("actions_pilot_second_shards.csv", "actions_pilot_second_verdict.csv"))
  # the first run's files are as they were
  expect_identical(as.character(utils::read.csv(paths[1])$run_id[1]), "123456")
})
