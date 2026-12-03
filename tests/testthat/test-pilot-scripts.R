# The command-line scripts of the GitHub Actions shard pilot (plans/0038-actions-shard-pilot.md), run as a process:
# their exit codes and what they write. Offline: only the paths that need no network are run (usage errors, and the
# recorder on a synthetic log). The preflight with valid arguments asks the Hub and is not run here.
testthat::local_edition(3)

run_script <- function(script, args = character()) {
  out <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"),
                                  c("--vanilla", shQuote(file.path(project_root, "scripts", script)), args),
                                  stdout = TRUE, stderr = TRUE))
  list(status = if (is.null(attr(out, "status"))) 0L else attr(out, "status"), out = paste(out, collapse = "\n"))
}

log_lines <- function(n_started = 2L, shards = 1:2, with_plan = TRUE, extra = character()) {
  fields_c <- function(k) list(phase = "compute", shard = k, n_stars = 250L, n_ok = 250L, n_usable = 145L, rows_kept = 1150000,
                               bytes = 2.5e7, fetch_seconds = 500, write_seconds = 10, download_seconds = 300,
                               manifest_seconds = 490, search_seconds = 100, n_search_ok = 145L, n_search_error = 0L,
                               n_download_failed = 0L, n_failed_429 = 0L, setup_seconds = 40, setup_rss_bytes = 3e8,
                               peak_rss_bytes = 9e8,
                               started_utc = "2026-12-03T10:00:00Z", finished_utc = "2026-12-03T10:15:00Z")
  fields_u <- function(k) list(phase = "upload", shard = k, upload_status = "uploaded", upload_attempts = 1L, upload_seconds = 12,
                               verify_seconds = 1, n_files = 4L, n_429_hf = 0L, peak_rss_bytes = 5e8,
                               finished_utc = "2026-12-03T10:16:00Z")
  fields_r <- function(k) list(phase = "readback", shard = k, readback_state = "PASS", readback_seconds = 3, peak_rss_bytes = 4e8,
                               finished_utc = "2026-12-03T10:17:00Z")
  c(if (with_plan) paste0("preflight\tplan\t2026-12-03T09:00:00Z ", pilot_json_line(list(phase = "plan", n_shards = n_started,
                                                                                       label = "p1", detector = "4-4"))),
    unlist(lapply(shards, function(k) c(paste0("shard (", k, ")\tc\tZ ", pilot_json_line(fields_c(k))),
                                         paste0("shard (", k, ")\tu\tZ ", pilot_json_line(fields_u(k))),
                                         paste0("shard (", k, ")\tr\tZ ", pilot_json_line(fields_r(k)))))), extra)
}

test_that("every pilot script parses", {
  for (s in c("pilot_preflight.R", "pilot_shard.R", "record_actions_pilot.R")) {
    expect_no_error(parse(file.path(project_root, "scripts", s)))
  }
})

test_that("the recorder writes the two tables once, prints the verdict, and refuses to overwrite them", {
  d <- withr::local_tempdir()
  lg <- file.path(d, "run.log")
  writeLines(log_lines(), lg)
  out_dir <- file.path(d, "plans")
  dir.create(out_dir)
  r <- run_script("record_actions_pilot.R", c(shQuote(lg), "987654", paste0("--out=", shQuote(out_dir))))
  expect_identical(r$status, 0L, info = r$out)
  expect_match(r$out, "VERDICT: ")
  expect_setequal(list.files(out_dir), c("actions_pilot_shards.csv", "actions_pilot_verdict.csv"))
  s <- utils::read.csv(file.path(out_dir, "actions_pilot_shards.csv"))
  expect_identical(nrow(s), 2L)
  expect_identical(as.character(unique(s$run_id)), "987654")
  v <- utils::read.csv(file.path(out_dir, "actions_pilot_verdict.csv"))
  expect_identical(utils::tail(v$check, 1L), "verdict")
  # a second run into the same folder is refused, and the first result is untouched
  before <- unname(tools::md5sum(list.files(out_dir, full.names = TRUE)))
  r2 <- run_script("record_actions_pilot.R", c(shQuote(lg), "1", paste0("--out=", shQuote(out_dir))))
  expect_identical(r2$status, 1L)
  expect_match(r2$out, "Refusing to overwrite")
  expect_identical(unname(tools::md5sum(list.files(out_dir, full.names = TRUE))), before)
  # a tag gives a second run its own files
  r3 <- run_script("record_actions_pilot.R", c(shQuote(lg), "2", "--tag=second", paste0("--out=", shQuote(out_dir))))
  expect_identical(r3$status, 0L, info = r3$out)
  expect_true(file.exists(file.path(out_dir, "actions_pilot_second_verdict.csv")))
})

test_that("the recorder: 2 shards started and both reported is not a pass of the plan's rules by itself, and a shard missing is INDETERMINATE", {
  d <- withr::local_tempdir()
  lg <- file.path(d, "run.log")
  writeLines(log_lines(n_started = 4L, shards = 1:2), lg) # 4 started, 2 reported
  r <- run_script("record_actions_pilot.R", c(shQuote(lg), "5", paste0("--out=", shQuote(d))))
  expect_identical(r$status, 0L, info = r$out)
  expect_match(r$out, "VERDICT: INDETERMINATE")
})

test_that("the recorder exits 3 for a log with no plan line, 1 for a malformed line, 2 for bad usage", {
  d <- withr::local_tempdir()
  lg <- file.path(d, "noplan.log")
  writeLines(log_lines(with_plan = FALSE), lg)
  r <- run_script("record_actions_pilot.R", c(shQuote(lg), "5", paste0("--out=", shQuote(d))))
  expect_identical(r$status, 3L)
  expect_match(r$out, "no plan line")
  expect_length(list.files(d, pattern = "^actions_pilot"), 0L) # nothing was written
  bad <- file.path(d, "bad.log")
  writeLines(c(log_lines(), "x PILOT_TIMING {broken"), bad)
  rb <- run_script("record_actions_pilot.R", c(shQuote(bad), "5", paste0("--out=", shQuote(d))))
  expect_identical(rb$status, 1L)
  expect_match(rb$out, "not a JSON object")
  expect_identical(run_script("record_actions_pilot.R")$status, 2L)
  expect_identical(run_script("record_actions_pilot.R", c(shQuote(file.path(d, "none.log")), "1"))$status, 2L)
  expect_identical(run_script("record_actions_pilot.R", c(shQuote(lg), "1", "--bogus"))$status, 2L)
})

test_that("the preflight and the shard script refuse bad arguments before any request", {
  for (a in list("--label=Bad_Label", "--label=-x", "--shards=0", "--shards=99", "--shards=2.5", "--shards=abc", "--nonsense")) {
    expect_identical(run_script("pilot_preflight.R", a)$status, 2L, info = paste("preflight", a))
  }
  for (a in list(character(), "--phase=compute", "--shard=1", "--shard=0 --phase=compute", "--shard=1 --phase=both",
                 "--shard=x --phase=upload", "--shard=1 --phase=upload --label=Bad", "--shard=1 --phase=upload --extra",
                 "--shard=1.5 --phase=upload", "--shard=-2 --phase=upload", "--shard=1 --phase=readback --dry-run")) {
    expect_identical(run_script("pilot_shard.R", a)$status, 2L, info = paste("shard", paste(a, collapse = " ")))
  }
})

# ---- the guard is wired into the scripts: a process test -----------------------------------------------------
# The scripts run as a copy of the project whose config.R names a production dataset or folder. The guard must stop
# them with exit 3 and its reasons, before any request: nothing past the guard prints, and nothing is fetched (a
# script that got past it would try the network and end 1, or hang, never 3 with a REFUSE line).

project_copy <- function(edit = identity, frame = parent.frame()) {
  d <- withr::local_tempdir(.local_envir = frame)
  dir.create(file.path(d, "scripts"))
  dir.create(file.path(d, "plans"))
  file.copy(file.path(project_root, "R"), d, recursive = TRUE)
  file.copy(file.path(project_root, "scripts", c("pilot_shard.R", "pilot_preflight.R")), file.path(d, "scripts"))
  file.copy(file.path(project_root, "plans", "ccd_slice_selection.csv"), file.path(d, "plans"))
  src <- readLines(file.path(project_root, "config.R"), warn = FALSE)
  new <- edit(src)
  stopifnot(!identical(new, src)) # the edit must have changed the config, or the test would be about nothing
  writeLines(new, file.path(d, "config.R"))
  d
}
run_copy <- function(d, script, args = character()) {
  out <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"),
                                  c("--vanilla", shQuote(file.path(d, "scripts", script)), args), stdout = TRUE, stderr = TRUE))
  list(status = if (is.null(attr(out, "status"))) 0L else attr(out, "status"), out = paste(out, collapse = "\n"))
}
production_dataset <- function(src) sub('pilot_hf_repo = "[^"]*"', "pilot_hf_repo = CONFIG$hf_repo", src)
production_folder <- function(src) {
  src <- sub('pilot_prefix_root = "[^"]*"', 'pilot_prefix_root = "ccd"', src)
  sub("pilot_detector_rank = [0-9]+L", "pilot_detector_rank = 1L", src)
}

test_that("the production folder used below really is the published one (the test is about the guard, not a typo)", {
  sel <- utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_selection_csv))
  top <- sel[order(-sel$n_stars, sel$camera, sel$ccd), ][1, ]
  label <- sub("^.*-", "", CONFIG_CCD_FULL$hf_prefix)
  expect_identical(pilot_prefix_for(CONFIG_PILOT$sector, top$camera, top$ccd, label, "ccd"), CONFIG_CCD_FULL$hf_prefix)
})

test_that("both phases of the shard script exit 3 on the production dataset, before any request", {
  d <- project_copy(production_dataset)
  for (phase in c("compute", "upload")) {
    r <- run_copy(d, "pilot_shard.R", c("--shard=1", paste0("--phase=", phase)))
    expect_identical(r$status, 3L, info = paste(phase, r$out))
    expect_match(r$out, "REFUSE: the pilot dataset is a production dataset", info = phase)
    expect_false(grepl("detector|compute phase failed|upload phase failed|PILOT_TIMING", r$out), info = r$out)
  }
})

test_that("the shard script exits 3 on a production folder, in either phase, before any request", {
  d <- project_copy(production_folder)
  label <- sub("^.*-", "", CONFIG_CCD_FULL$hf_prefix)
  for (phase in c("compute", "upload")) {
    r <- run_copy(d, "pilot_shard.R", c("--shard=1", paste0("--phase=", phase), paste0("--label=", label)))
    expect_identical(r$status, 3L, info = paste(phase, r$out))
    expect_match(r$out, "REFUSE: the prefix equals, contains or lies inside a published folder", info = phase)
    expect_false(grepl("detector|compute phase failed|upload phase failed|PILOT_TIMING", r$out), info = r$out)
  }
})

test_that("the preflight exits 3 on the production dataset and on a production folder, before it asks the Hub anything", {
  r <- run_copy(project_copy(production_dataset), "pilot_preflight.R")
  expect_identical(r$status, 3L, info = r$out)
  expect_match(r$out, "REFUSE: the pilot dataset is a production dataset")
  expect_match(r$out, "guard:\\s+REFUSE")
  expect_false(grepl("PILOT_TIMING", r$out))
  label <- sub("^.*-", "", CONFIG_CCD_FULL$hf_prefix)
  r2 <- run_copy(project_copy(production_folder), "pilot_preflight.R", paste0("--label=", label))
  expect_identical(r2$status, 3L, info = r2$out)
  expect_match(r2$out, "REFUSE: the prefix equals, contains or lies inside a published folder")
  expect_false(grepl("PILOT_TIMING", r2$out))
})
