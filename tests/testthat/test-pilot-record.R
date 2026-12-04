# Ingestion and verdict of the GitHub Actions pilot (plans/0038-actions-shard-pilot.md and its Amendment 1): the job
# logs are parsed by committed code, never by hand, and the verdict follows the plan's rules. Offline, on synthetic logs.
testthat::local_edition(3)

baseline <- function() {
  pilot_baseline(utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_baseline_branches)),
                 utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_baseline_search)),
                 utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_baseline_shards)))
}

# the fields of one shard's compute, upload and readback lines, as a healthy run would print them
compute_fields <- function(shard, fetch = 600, write = 10, rss = 9e8, n_ok = 250L, f429 = 0L, search = 100,
                           search_ok = 145L, search_err = 0L, setup_rss = 3e8) {
  list(phase = "compute", shard = shard, n_stars = 250L, n_ok = n_ok, n_usable = 145L, rows_kept = 1150000,
       bytes = 2.5e7, fetch_seconds = fetch, write_seconds = write, download_seconds = 300, manifest_seconds = 590,
       search_seconds = search, n_search_ok = search_ok, n_search_error = search_err, n_download_failed = 250L - n_ok,
       n_failed_429 = f429, setup_seconds = 40, setup_rss_bytes = setup_rss, peak_rss_bytes = rss,
       started_utc = "2026-12-03T10:00:00Z", finished_utc = "2026-12-03T10:15:00Z")
}
upload_fields <- function(shard, status = "uploaded", attempts = 1L, rss = 5e8, n429 = 0L) {
  list(phase = "upload", shard = shard, upload_status = status, upload_attempts = attempts, upload_seconds = 12,
       verify_seconds = 1, n_files = 4L, bytes = 2.5e7, n_429_hf = n429, peak_rss_bytes = rss,
       finished_utc = "2026-12-03T10:16:00Z")
}
readback_fields <- function(shard, state = "PASS", rss = 4e8) {
  list(phase = "readback", shard = shard, readback_state = state, readback_seconds = 3, peak_rss_bytes = rss,
       finished_utc = "2026-12-03T10:17:00Z")
}
gh_line <- function(fields, job = "shard (1)") {
  paste0(job, "\tUnknown step\t2026-12-03T10:00:01.1234567Z ", pilot_json_line(fields))
}
plan_fields <- function(n = 4L) list(phase = "plan", n_shards = n, label = "p1", detector = "4-4")
good_log <- function(n = 4L) {
  c("noise before", gh_line(plan_fields(n), "preflight"),
    unlist(lapply(seq_len(n), function(k) c(gh_line(compute_fields(k)), "more noise", gh_line(upload_fields(k)),
                                            gh_line(readback_fields(k))))),
    "noise after")
}
# a whole log from three functions that each map one shard's fields (defaults: the healthy run)
mutated_log <- function(f_compute = identity, f_upload = identity, f_readback = identity, n = 4L) {
  c(gh_line(plan_fields(n), "p"),
    unlist(lapply(seq_len(n), function(k) c(gh_line(f_compute(compute_fields(k))), gh_line(f_upload(upload_fields(k))),
                                            gh_line(f_readback(readback_fields(k)))))))
}
verdict_of <- function(lines = good_log(), n = 4L, cfg = CONFIG_PILOT) {
  p <- pilot_parse_log(lines)
  pilot_verdict(pilot_shards_table(p), n, baseline(), cfg, sector_shards = 2520)
}
state_of <- function(v, check) v$state[v$check == check]
set <- function(...) {
  args <- list(...)
  function(x) modifyList(x, args)
}

test_that("the log lines are found behind a gh prefix, with CRLF endings, among other lines", {
  p <- pilot_parse_log(sub("$", "\r", good_log()))
  expect_identical(p$plan$n_shards, 4L)
  expect_identical(nrow(p$compute), 4L)
  expect_identical(nrow(p$upload), 4L)
  expect_identical(nrow(p$readback), 4L)
  expect_identical(p$compute$shard, 1:4)
  expect_equal(p$compute$fetch_seconds, rep(600, 4))
  expect_equal(p$compute$setup_rss_bytes, rep(3e8, 4))
  expect_identical(p$upload$upload_status, rep("uploaded", 4))
  expect_identical(p$readback$readback_state, rep("PASS", 4))
  expect_identical(pilot_parse_log(c("nothing", "here"))$plan, NULL)
  expect_identical(nrow(pilot_parse_log("nothing")$compute), 0L)
})

test_that("a null is read as NA, and the shard table has one row per shard with the later phases' fields renamed", {
  l <- c(gh_line(compute_fields(1L, rss = NA_real_)), gh_line(upload_fields(1L)), gh_line(readback_fields(1L)),
         gh_line(compute_fields(2L)))
  t <- pilot_shards_table(pilot_parse_log(l))
  expect_identical(t$shard, 1:2)
  expect_true(is.na(t$peak_rss_bytes[1]))
  expect_equal(t$upload_peak_rss_bytes[1], 5e8)
  expect_equal(t$readback_peak_rss_bytes[1], 4e8)
  expect_true(is.na(t$upload_status[2])) # shard 2 never reported its upload
  expect_true(is.na(t$readback_state[2]))
  expect_true(all(c("upload_finished_utc", "readback_finished_utc", "started_utc", "finished_utc") %in% names(t)))
  expect_identical(anyDuplicated(names(t)), 0L)
})

test_that("a bad line stops the parse and names the line: bad JSON, a missing field, an unknown phase, a repeat", {
  expect_error(pilot_parse_log(c("a", paste0("x PILOT_TIMING {not json"))), "Log line 2")
  short <- compute_fields(1L)
  short$n_ok <- NULL
  expect_error(pilot_parse_log(gh_line(short)), "lacks")
  noset <- compute_fields(1L)
  noset$setup_rss_bytes <- NULL
  expect_error(pilot_parse_log(gh_line(noset)), "setup_rss_bytes")
  expect_error(pilot_parse_log(gh_line(list(phase = "dance", shard = 1L))), "unknown phase")
  expect_error(pilot_parse_log(c(gh_line(compute_fields(1L)), gh_line(compute_fields(1L)))), "second compute line")
  expect_error(pilot_parse_log(c(gh_line(readback_fields(1L)), gh_line(readback_fields(1L)))), "second readback line")
  expect_error(pilot_parse_log(c(gh_line(plan_fields()), gh_line(plan_fields()))), "second plan line")
})

test_that("the baseline is derived from the committed laptop tables, and a missing column is named", {
  b <- baseline()
  br <- utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_baseline_branches))
  expect_equal(b$fetch_seconds, stats::median(br$seconds))
  expect_gt(b$search_seconds, 0)
  expect_true(b$usable_share > 0 && b$usable_share < 1)
  expect_gt(b$rows_per_usable, 1000)
  expect_error(pilot_baseline(data.frame(x = 1), data.frame(search_seconds = 1), data.frame(n_stars = 1, n_usable = 1, rows_kept = 1)),
               "seconds")
  expect_error(pilot_baseline(data.frame(seconds = 1), data.frame(search_seconds = 1), data.frame(n_stars = 1, n_usable = 1)),
               "rows_kept")
})

test_that("a healthy 4-shard run is GO, and every judged check passes", {
  v <- verdict_of()
  expect_identical(state_of(v, "verdict"), "GO")
  for (ck in c("reported", "nonok_share", "failed_429_share", "search_error_share", "upload", "readback", "peak_rss_bytes",
               "fetch_ratio")) {
    expect_identical(state_of(v, ck), "PASS", info = ck)
  }
  expect_identical(utils::tail(v$check, 1L), "verdict")
  # reported numbers are shown and never judged
  expect_true(all(v$state[startsWith(v$check, "projected_sector_hours")] == "REPORTED"))
  expect_identical(state_of(v, "shard_rss_increment_bytes"), "REPORTED")
  expect_equal(v$value[v$check == "shard_rss_increment_bytes"], 9e8 - 3e8)
  expect_equal(v$value[v$check == "setup_rss_bytes"], 3e8)
})

test_that("each NO-GO rule can fail the verdict on its own (the checks can go red)", {
  cases <- list(
    readback_fail = list(l = mutated_log(f_readback = set(readback_state = "FAIL")), check = "readback"),
    listing_mismatch = list(l = mutated_log(f_upload = set(upload_status = "listing_mismatch")), check = "upload"),
    upload_failed = list(l = mutated_log(f_upload = set(upload_status = "upload_failed")), check = "upload"),
    nonok = list(l = mutated_log(f_compute = set(n_ok = 240L)), check = "nonok_share"),
    f429 = list(l = mutated_log(f_compute = set(n_failed_429 = 3L)), check = "failed_429_share"),
    search_broken = list(l = mutated_log(f_compute = set(n_search_ok = 0L, n_search_error = 145L)), check = "search_error_share"),
    rss_compute = list(l = mutated_log(f_compute = set(peak_rss_bytes = 2.5e9)), check = "peak_rss_bytes"),
    rss_upload = list(l = mutated_log(f_upload = set(peak_rss_bytes = 2.5e9)), check = "peak_rss_bytes"),
    rss_readback = list(l = mutated_log(f_readback = set(peak_rss_bytes = 2.5e9)), check = "peak_rss_bytes"),
    slow = list(l = mutated_log(f_compute = set(fetch_seconds = 5000)), check = "fetch_ratio")
  )
  for (nm in names(cases)) {
    v <- verdict_of(cases[[nm]]$l)
    expect_identical(state_of(v, cases[[nm]]$check), "FAIL", info = nm)
    expect_identical(state_of(v, "verdict"), "NO-GO", info = nm)
  }
})

test_that("a broken search cannot be a GO: all stars erroring fails, and the bound is strict at the share", {
  # the first version of the verdict never read n_search_error: this log would have been GO
  v <- verdict_of(mutated_log(f_compute = set(n_search_ok = 0L, n_search_error = 145L)))
  expect_identical(state_of(v, "search_error_share"), "FAIL")
  expect_equal(v$value[v$check == "search_error_share"], 1)
  expect_equal(v$bound[v$check == "search_error_share"], CONFIG_PILOT$pilot_search_error_max_share)
  at <- function(ok, err) verdict_of(mutated_log(f_compute = set(n_search_ok = ok, n_search_error = err)))
  # 4 shards x 250 handled stars = 1,000: exactly 2 % (20) is a fail, 16 is a pass
  expect_identical(state_of(at(245L, 5L), "search_error_share"), "FAIL")
  expect_identical(state_of(at(246L, 4L), "search_error_share"), "PASS")
  # a search that handled no star at all is not a result
  none <- at(0L, 0L)
  expect_identical(state_of(none, "search_error_share"), "INDETERMINATE")
  expect_identical(state_of(none, "verdict"), "INDETERMINATE")
  # the bound is the config's
  strict <- modifyList(CONFIG_PILOT, list(pilot_search_error_max_share = 0.001))
  expect_identical(state_of(verdict_of(mutated_log(f_compute = set(n_search_error = 1L)), cfg = strict), "search_error_share"), "FAIL")
})

test_that("the bounds sit where the plan says: the non-ok and 429 bounds are strict, the memory and go-ratio bounds inclusive", {
  b <- baseline()
  at <- function(f) verdict_of(c(gh_line(plan_fields()), unlist(lapply(1:4, function(k) c(gh_line(f(k)), gh_line(upload_fields(k)),
                                                                                           gh_line(readback_fields(k)))))))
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
  rss <- at(function(k) compute_fields(k, rss = CONFIG_PILOT$pilot_rss_max_gb * PILOT_BYTES_PER_GB))
  expect_identical(state_of(rss, "peak_rss_bytes"), "PASS")
  # the non-ok share must be UNDER the bound: exactly 2 % of 1,000 stars is a fail
  n20 <- at(function(k) compute_fields(k, n_ok = if (k == 1L) 230L else 250L)) # 20 of 1,000
  expect_identical(state_of(n20, "nonok_share"), "FAIL")
  n19 <- at(function(k) compute_fields(k, n_ok = if (k == 1L) 231L else 250L))
  expect_identical(state_of(n19, "nonok_share"), "PASS")
})

test_that("a gigabyte is 10^9 bytes, named once", {
  expect_identical(PILOT_BYTES_PER_GB, 1e9)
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
  # the token or the Hub could not be used, and the read back therefore never ran for that shard
  lines3 <- c(gh_line(plan_fields()), unlist(lapply(1:4, function(k) c(
    gh_line(compute_fields(k)), gh_line(upload_fields(k, status = if (k == 2L) "indeterminate" else "uploaded")),
    if (k != 2L) gh_line(readback_fields(k))))))
  ind <- verdict_of(lines3)
  expect_identical(state_of(ind, "upload"), "INDETERMINATE")
  expect_identical(state_of(ind, "readback"), "INDETERMINATE")
  expect_identical(state_of(ind, "verdict"), "INDETERMINATE")
  # a read back that could not be made
  expect_identical(state_of(verdict_of(mutated_log(f_readback = set(readback_state = "INDETERMINATE"))), "readback"), "INDETERMINATE")
  # a shard with no usable star has nothing to upload or read back: not a pass
  nous <- verdict_of(c(gh_line(plan_fields()), unlist(lapply(1:4, function(k) c(
    gh_line(compute_fields(k)), gh_line(upload_fields(k, status = if (k == 3L) "no_usable_star" else "uploaded")),
    if (k != 3L) gh_line(readback_fields(k)))))))
  expect_identical(state_of(nous, "upload"), "INDETERMINATE")
  expect_match(nous$reason[nous$check == "upload"], "no_usable_star")
  expect_identical(state_of(nous, "verdict"), "INDETERMINATE")
  # a log with nothing in it decides nothing, and is not a GO
  empty <- verdict_of("nothing")
  expect_identical(state_of(empty, "verdict"), "INDETERMINATE")
  expect_false("GO" %in% empty$state)
})

test_that("an unknown peak memory of any reported job is INDETERMINATE, not dropped (the first version dropped it)", {
  # no memory figure at all
  nomem <- verdict_of(mutated_log(f_compute = set(peak_rss_bytes = NA_real_), f_upload = set(peak_rss_bytes = NA_real_),
                                  f_readback = set(peak_rss_bytes = NA_real_)))
  expect_identical(state_of(nomem, "peak_rss_bytes"), "INDETERMINATE")
  # ONE missing peak among many good ones: the compute phase of shard 3, then the upload phase of shard 2, then a read back
  one <- function(phase, shard) {
    lines <- c(gh_line(plan_fields()), unlist(lapply(1:4, function(k) c(
      gh_line(if (phase == "compute" && k == shard) compute_fields(k, rss = NA_real_) else compute_fields(k)),
      gh_line(if (phase == "upload" && k == shard) upload_fields(k, rss = NA_real_) else upload_fields(k)),
      gh_line(if (phase == "readback" && k == shard) readback_fields(k, rss = NA_real_) else readback_fields(k))))))
    verdict_of(lines)
  }
  for (ph in c("compute", "upload", "readback")) {
    v <- one(ph, 3L)
    expect_identical(state_of(v, "peak_rss_bytes"), "INDETERMINATE", info = ph)
    expect_match(v$reason[v$check == "peak_rss_bytes"], "no peak", info = ph)
    expect_identical(state_of(v, "verdict"), "INDETERMINATE", info = ph)
  }
  # a phase that did not report at all is not a missing peak (that is the `reported` check's business)
  lines <- good_log()
  lines <- lines[!grepl('"phase":"readback","shard":4', lines, fixed = TRUE)]
  expect_identical(state_of(verdict_of(lines), "peak_rss_bytes"), "PASS")
  # an over-the-bound peak is a FAIL even when another peak is unknown
  both <- verdict_of(mutated_log(f_compute = function(x) if (x$shard == 1L) modifyList(x, list(peak_rss_bytes = 2.5e9)) else x,
                                 f_upload = function(x) if (x$shard == 2L) modifyList(x, list(peak_rss_bytes = NA_real_)) else x))
  expect_identical(state_of(both, "peak_rss_bytes"), "FAIL")
})

test_that("a FAIL outranks an INDETERMINATE answer in the verdict", {
  l <- c(gh_line(plan_fields()), unlist(lapply(1:4, function(k) c(gh_line(compute_fields(k, f429 = if (k == 1L) 12L else 0L)),
          gh_line(upload_fields(k, status = if (k == 2L) "indeterminate" else "uploaded")), gh_line(readback_fields(k))))))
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

test_that("the verdict raises no warning, and a value that is text but not a number is refused, not turned into NA", {
  expect_no_warning(verdict_of())
  expect_no_warning(verdict_of("nothing"))
  expect_no_warning(verdict_of(mutated_log(f_compute = set(peak_rss_bytes = NA_real_), f_upload = set(peak_rss_bytes = NA_real_),
                                           f_readback = set(peak_rss_bytes = NA_real_))))
  expect_identical(pilot_num(c(1, 2.5)), c(1, 2.5))
  expect_identical(pilot_num(c("1e3", "-2.5", NA)), c(1000, -2.5, NA))
  expect_identical(pilot_num(c(NA, NA)), c(NA_real_, NA_real_))
  expect_error(pilot_num(c("12", "twelve")), "twelve")
  bad <- pilot_shards_table(pilot_parse_log(c(gh_line(compute_fields(1L)), gh_line(upload_fields(1L)), gh_line(readback_fields(1L)))))
  bad$peak_rss_bytes <- "a lot"
  expect_error(pilot_verdict(bad, 1L, baseline(), CONFIG_PILOT), "not a number")
})

test_that("the reports of the HTTP 429s say what they are: the MAST count is exact, the hf count is reported only", {
  v <- verdict_of()
  expect_match(v$reason[v$check == "mast_failed_429_stars"], "exact")
  expect_match(v$reason[v$check == "hf_429_text_count"], "reported only")
  expect_match(v$reason[v$check == "hf_429_text_count"], "over-count")
  expect_identical(state_of(v, "hf_429_text_count"), "REPORTED")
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

test_that("the projection's job counts: the pilot's own number comes from pilot_shards, and the two typed figures say they are manual", {
  expect_identical(CONFIG_PILOT$pilot_projection_jobs[1], CONFIG_PILOT$pilot_shards)
  src <- readLines(file.path(project_root, "config.R"), warn = FALSE)
  line <- grep("^CONFIG_PILOT\\$pilot_projection_jobs", src, value = TRUE)
  expect_length(line, 1L)
  expect_match(line, "CONFIG_PILOT$pilot_shards", fixed = TRUE) # no second typed copy of the 4
  expect_match(line, "MANUAL: no machine-readable source", fixed = TRUE)
  expect_match(line, "#51", fixed = TRUE)
  expect_false(any(grepl("pilot_projection_jobs = c\\(", src))) # the old typed list inside the config object is gone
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
