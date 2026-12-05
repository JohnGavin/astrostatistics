testthat::local_edition(3)

# Plan 0037, release watch: is a QLP Sector 110 light curve of the star on MAST? Tests use fixtures and stubs, never live HTTP.
# mast_absent.json is a real MAST catalogue reply for the star, saved when this test was written (no Sector 110 product).
# The "present" reply is that reply with one invented row added.

fixture <- function(...) file.path(project_root, "tests", "testthat", "fixtures", "s110_watch", ...)
absent_text <- function() paste(readLines(fixture("mast_absent.json"), warn = FALSE), collapse = "\n")
claims_w <- function() read_control_claims(file.path(project_root, CONFIG$control_claims_file))
tic_w <- function() claims_w()$tic_id[1]
# the positive control's sector: the sector the pipeline searched, read from the claims file (never typed here)
control_w <- function() claims_w()$sector[1]
# rows added to a reply keep its paging consistent (an invented row is part of a complete reply)
with_rows <- function(text, rows) {
  j <- jsonlite::fromJSON(text, simplifyVector = FALSE)
  j$data <- c(j$data, rows)
  j$paging$rows <- length(j$data)
  j$paging$rowsFiltered <- length(j$data)
  j$paging$rowsTotal <- length(j$data)
  as.character(jsonlite::toJSON(j, auto_unbox = TRUE, digits = NA))
}
set_paging <- function(text, ...) {
  j <- jsonlite::fromJSON(text, simplifyVector = FALSE)
  j$paging <- utils::modifyList(j$paging, list(...))
  as.character(jsonlite::toJSON(j, auto_unbox = TRUE, digits = NA, null = "null"))
}
s110_row <- function(provenance, exptime) {
  list(dataproduct_type = "timeseries", obs_collection = "HLSP", provenance_name = provenance, sequence_number = 110,
       t_exptime = exptime, t_min = 61344.5, target_name = sprintf("%.0f", tic_w()))
}
decide <- function(text, http = 404L) {
  s110_watch_decide(parse_mast_sectors(text, tic_w()), http, tic_w(), CONFIG$forecast_s110_sector, CONFIG$other_years_provenance,
                    control_w(), s110_watch_paging(text))
}

test_that("the real reply lists the star's earlier sectors and no Sector 110 product: absent", {
  q <- parse_mast_sectors(absent_text(), tic_w())
  expect_identical(q$status, "ok")
  expect_true(all(c(6L, 32L, 98L) %in% q$sectors$sector)) # the parser read real rows (an empty parse would also say absent)
  r <- decide(absent_text())
  expect_identical(r$outcome, "absent")
  expect_identical(r$n_product, 0L)
  expect_identical(r$target_list, "absent")
  expect_identical(s110_watch_exit_status(r$outcome), 1L)
})

test_that("a QLP Sector 110 row of the star: present (exit 0); a non-QLP row alone stays absent and is reported", {
  p <- decide(with_rows(absent_text(), list(s110_row(CONFIG$other_years_provenance, 200))), http = 200L)
  expect_identical(p$outcome, "present")
  expect_identical(p$n_product, 1L)
  expect_identical(p$target_list, "present")
  expect_identical(s110_watch_exit_status(p$outcome), 0L)
  s <- decide(with_rows(absent_text(), list(s110_row("SPOC", 120))))
  expect_identical(s$outcome, "absent")
  expect_match(s$other_products, "SPOC")
})

test_that("a failed or unreadable reply is INDETERMINATE (exit 3), never absent", {
  junk <- decide("<html>Service unavailable</html>")
  expect_identical(junk$outcome, "INDETERMINATE")
  expect_identical(s110_watch_exit_status(junk$outcome), 3L)
  err <- s110_watch_decide(list(status = "request_failed", message = "HTTP 503", sectors = empty_sectors()), 404L, tic_w(),
                           CONFIG$forecast_s110_sector, CONFIG$other_years_provenance, control_w(), s110_watch_paging(NA_character_))
  expect_identical(err$outcome, "INDETERMINATE")
  expect_match(err$reason, "HTTP 503")
  bad <- with_rows(absent_text(), list())
  bad <- sub('"status":"COMPLETE"', '"status":"ERROR"', bad, fixed = TRUE)
  expect_identical(decide(bad)$outcome, "INDETERMINATE")
})

test_that("the target list status: 200 present, 404 absent, anything else INDETERMINATE; it never decides the outcome", {
  expect_identical(s110_watch_list_status(200L), "present")
  expect_identical(s110_watch_list_status(404L), "absent")
  expect_identical(s110_watch_list_status(503L), "INDETERMINATE")
  expect_identical(s110_watch_list_status(NA_integer_), "INDETERMINATE")
  expect_identical(decide(absent_text(), http = 200L)$outcome, "absent")
  expect_identical(s110_watch_exit_status("something else"), 3L)
})

test_that("the probe (stubbed HTTP) returns one dated row; the log is appended, never rewritten", {
  cfg <- list(tic_api_url = "https://example.invalid/api", download_tries = 1L, download_timeout_s = 1,
              confirm_target_list_pattern = CONFIG$confirm_target_list_pattern, forecast_s110_sector = CONFIG$forecast_s110_sector,
              other_years_provenance = CONFIG$other_years_provenance)
  seen <- new.env()
  row <- s110_watch_probe(tic_w(), control_w(), cfg,
                          fetch_text = function(tic, cfg) list(status = "ok", message = NA_character_, text = absent_text()),
                          http_status = function(url, timeout_s) {
                            seen$url <- url
                            list(code = 404L, message = NA_character_)
                          },
                          now = as.POSIXct("2026-12-03 10:00:00", tz = "UTC"))
  expect_identical(seen$url, sprintf(CONFIG$confirm_target_list_pattern, CONFIG$forecast_s110_sector))
  expect_identical(row$checked_utc, "2026-12-03T10:00:00Z")
  expect_identical(row$outcome, "absent")
  csv <- withr::local_tempfile(fileext = ".csv")
  s110_watch_append(row, csv)
  s110_watch_append(row, csv)
  back <- utils::read.csv(csv, stringsAsFactors = FALSE)
  expect_identical(nrow(back), 2L)
  expect_identical(names(back), names(row))
  # a log with other columns is not appended to
  writeLines("a,b", csv)
  expect_error(s110_watch_append(row, csv), "columns")
})

test_that("the committed probe record exists and every row's outcome is one of the three", {
  csv <- file.path(project_root, "plans", paste0(CONFIG$s110_watch_stem, ".csv"))
  expect_true(file.exists(csv))
  x <- utils::read.csv(csv, stringsAsFactors = FALSE)
  expect_gte(nrow(x), 1L)
  expect_true(all(x$outcome %in% c("present", "absent", "INDETERMINATE")))
  expect_true(all(grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$", x$checked_utc)))
})

# ---- positive control (plan 0037, dated note of 2026-12-03, item 6) --------------------------------------------------------

test_that("the saved reply passes the positive control: it lists the star's searched QLP sector and is complete", {
  pg <- s110_watch_paging(absent_text())
  expect_identical(pg$rows_total, pg$rows_returned)
  expect_gt(pg$rows_returned, 0L)
  r <- decide(absent_text())
  expect_identical(r$outcome, "absent")
  expect_match(r$reason, sprintf("positive control.*sector %d", as.integer(control_w())))
})

test_that("an empty COMPLETE reply is INDETERMINATE (the control's sector is missing), never absent", {
  empty <- '{"status":"COMPLETE","msg":"","data":[],"fields":[],"paging":{"page":1,"pageSize":0,"pagesFiltered":0,"rows":0,"rowsFiltered":0,"rowsTotal":0}}'
  expect_identical(parse_mast_sectors(empty, tic_w())$status, "ok") # the parser alone would call it a valid reply
  r <- decide(empty)
  expect_identical(r$outcome, "INDETERMINATE")
  expect_match(r$reason, sprintf("positive control.*sector %d", as.integer(control_w())))
  expect_identical(s110_watch_exit_status(r$outcome), 3L)
})

test_that("a truncated reply (paging.rowsTotal above the rows returned), or one without paging, is INDETERMINATE", {
  n <- s110_watch_paging(absent_text())$rows_returned
  r <- decide(set_paging(absent_text(), rowsTotal = n + 50L))
  expect_identical(r$outcome, "INDETERMINATE")
  expect_match(r$reason, "truncated")
  j <- jsonlite::fromJSON(absent_text(), simplifyVector = FALSE)
  j$paging <- NULL
  r2 <- decide(as.character(jsonlite::toJSON(j, auto_unbox = TRUE, digits = NA)))
  expect_identical(r2$outcome, "INDETERMINATE")
  expect_match(r2$reason, "paging")
  # a truncated reply that does list a Sector 110 QLP row is still INDETERMINATE: the control decides first
  p <- decide(set_paging(with_rows(absent_text(), list(s110_row(CONFIG$other_years_provenance, 200))), rowsTotal = 99L), http = 200L)
  expect_identical(p$outcome, "INDETERMINATE")
})

# ---- the script never says "absent" on an error (dated note item 6) -----------------------------------------------------------

test_that("s110_watch_run(): an error (a log with other columns) is INDETERMINATE, exit 3, and the log is untouched", {
  csv <- withr::local_tempfile(fileext = ".csv")
  writeLines("a,b", csv)
  row_fn <- function(tic_id, control_sector, cfg) {
    s110_watch_probe(tic_id, control_sector, cfg,
                     fetch_text = function(tic, cfg) list(status = "ok", message = NA_character_, text = absent_text()),
                     http_status = function(url, timeout_s) list(code = 404L, message = NA_character_),
                     now = as.POSIXct("2026-12-03 10:00:00", tz = "UTC"))
  }
  expect_identical(suppressMessages(s110_watch_run(tic_w(), control_w(), CONFIG, csv, probe = row_fn)), 3L)
  expect_identical(readLines(csv), "a,b")
  expect_message(s110_watch_run(tic_w(), control_w(), CONFIG, csv, probe = row_fn), "INDETERMINATE")
  # the same run on a good log appends and returns the outcome's status
  ok <- withr::local_tempfile(fileext = ".csv")
  expect_identical(suppressMessages(s110_watch_run(tic_w(), control_w(), CONFIG, ok, probe = row_fn)), 1L)
  expect_identical(nrow(utils::read.csv(ok)), 1L)
})

test_that("scripts/s110_watch.R: an error before the probe (a broken config.R) exits 3, never 1", {
  root <- withr::local_tempdir()
  dir.create(file.path(root, "scripts"))
  file.copy(file.path(project_root, "scripts", "s110_watch.R"), file.path(root, "scripts", "s110_watch.R"))
  writeLines('stop("a broken config for the test")', file.path(root, "config.R"))
  rscript <- file.path(R.home("bin"), "Rscript")
  out <- suppressWarnings(system2(rscript, c("--vanilla", shQuote(file.path(root, "scripts", "s110_watch.R"))), stdout = TRUE,
                                  stderr = TRUE))
  expect_identical(attr(out, "status"), 3L)
  expect_true(any(grepl("INDETERMINATE", out)))
  expect_false(file.exists(file.path(root, "plans")))
})

# ---- the weekly workflow (.github/workflows/s110-watch.yml) and the issue it opens (plan 0037, dated note of 2026-12-04) --------

# a probe row with this outcome: the committed log's first row with its outcome (and the fields that follow from it) replaced
present_row <- function(outcome = "present") {
  r <- utils::read.csv(file.path(project_root, "plans", paste0(CONFIG$s110_watch_stem, ".csv")), stringsAsFactors = FALSE)[1, ]
  r$outcome <- outcome
  r$n_product <- if (outcome == "present") 1L else 0L
  r$reason <- if (outcome == "present") "MAST lists 1 QLP light curve of TIC in the sector" else "no product"
  r
}

log_rel <- function() paste0("plans/", CONFIG$s110_watch_stem, ".csv")

test_that("the issue text names the star, sector and product in its title (the dedupe key) and says the next step", {
  r <- present_row()
  it <- s110_watch_issue_text(r, log_rel())
  expect_match(it$title, sprintf("%d", r$sector), fixed = TRUE)
  expect_match(it$title, sprintf("%.0f", r$tic_id), fixed = TRUE)
  expect_match(it$title, r$provenance, fixed = TRUE)
  # the same star, sector and product give the same title on another day: the title carries no date
  r2 <- r
  r2$checked_utc <- "2031-01-02T03:04:05Z"
  expect_identical(s110_watch_issue_text(r2, log_rel())$title, it$title)
  expect_match(it$body, r$reason, fixed = TRUE)
  expect_match(it$body, "scripts/s110_watch.R", fixed = TRUE)
  expect_match(it$body, paste0("plans/", CONFIG$s110_watch_stem, ".csv"), fixed = TRUE)
  expect_match(it$body, "s110_score", fixed = TRUE)
  expect_match(it$body, "pull request", ignore.case = TRUE)
  # the workflow has nothing left to watch once the scoring is on: the issue says to disable it
  expect_match(it$body, "disable the s110-watch workflow", fixed = TRUE)
  # an issue text never closes or resolves anything by number
  expect_false(grepl("(fix|fixes|fixed|close|closes|closed|resolve|resolves|resolved)\\s+#[0-9]+", it$body, ignore.case = TRUE))
})

test_that("the other products of the sector are in backticks in the issue body (they are text from MAST), 'none' when there are none", {
  r <- present_row()
  r$other_products <- "SPOC (120 s); a `tick` product"
  body <- s110_watch_issue_text(r, log_rel())$body
  expect_match(body, "unjudged: `SPOC (120 s); a 'tick' product`", fixed = TRUE)
  r$other_products <- ""
  expect_match(s110_watch_issue_text(r, log_rel())$body, "unjudged: none", fixed = TRUE)
})

test_that("no issue text exists for a row that is not present: absent and INDETERMINATE stop with the row's outcome", {
  for (o in c("absent", "INDETERMINATE")) {
    expect_error(s110_watch_issue_text(present_row(o), log_rel()), o, fixed = TRUE)
  }
  expect_error(s110_watch_issue_text(present_row()[0, ], log_rel()), "no probe row")
})

run_issue_script <- function(csv, title_file, body_file) {
  rscript <- file.path(R.home("bin"), "Rscript")
  out <- suppressWarnings(system2(rscript, c("--vanilla", shQuote(file.path(project_root, "scripts", "s110_watch_issue.R")),
                                             shQuote(title_file), shQuote(body_file), shQuote(csv)), stdout = TRUE, stderr = TRUE))
  list(status = if (is.null(attr(out, "status"))) 0L else attr(out, "status"), out = out)
}

test_that("scripts/s110_watch_issue.R writes the title and body of the last row when present, and exits 3 with no files otherwise", {
  d <- withr::local_tempdir()
  tf <- file.path(d, "title.txt")
  bf <- file.path(d, "body.md")
  committed <- file.path(project_root, "plans", paste0(CONFIG$s110_watch_stem, ".csv"))
  expect_identical(utils::tail(utils::read.csv(committed, stringsAsFactors = FALSE)$outcome, 1L), "absent") # the committed log today
  r <- run_issue_script(committed, tf, bf)
  expect_identical(r$status, 3L)
  expect_false(file.exists(tf))
  expect_false(file.exists(bf))
  csv <- file.path(d, "log.csv")
  utils::write.csv(rbind(present_row("absent"), present_row()), csv, row.names = FALSE)
  ok <- run_issue_script(csv, tf, bf)
  expect_identical(ok$status, 0L)
  expect_identical(readLines(tf), s110_watch_issue_text(present_row(), log_rel())$title)
  expect_match(paste(readLines(bf), collapse = "\n"), "s110_score", fixed = TRUE)
  # a log whose last row is absent after a present one: no issue (the last row decides)
  utils::write.csv(rbind(present_row(), present_row("absent")), csv, row.names = FALSE)
  unlink(c(tf, bf))
  expect_identical(run_issue_script(csv, tf, bf)$status, 3L)
  # a missing log is an error, exit 3, never an issue
  expect_identical(run_issue_script(file.path(d, "none.csv"), tf, bf)$status, 3L)
})

ci_script <- function() file.path(project_root, "scripts", "s110_watch_ci.sh")

# The job's shell script (modes `probe` and `issue`) run with stub Rscript and gh first on PATH.
#   probe:       the exit status the probe (scripts/s110_watch.R) gives; issue_fail: scripts/s110_watch_issue.R exits 3
#   issues:      the stub repository's issues, as "<state>\t<title>" lines; the stub gh answers `issue list` like the real one for the
#                arguments it gets (only the --state asked for, at most --limit rows, 30 without --limit) and REFUSES --search
#   create:      the exit status of `gh issue create`; list_fail: `gh issue list` fails
#   files:       the title and body files the probe step leaves in RUNNER_TEMP for the issue step (NULL: not there)
run_ci <- function(mode, probe = 0L, issue_fail = FALSE, issues = character(), create = 0L, list_fail = FALSE,
                   files = list(title = "A title", body = "A body")) {
  stubs <- withr::local_tempdir(.local_envir = parent.frame())
  tmp <- file.path(stubs, "runner_tmp")
  dir.create(tmp)
  log <- file.path(stubs, "gh.log")
  gh_out <- file.path(stubs, "github_output")
  file.create(gh_out)
  writeLines(issues, file.path(stubs, "issues.tsv"))
  if (!is.null(files$title)) writeLines(files$title, file.path(tmp, "s110_title.txt"))
  if (!is.null(files$body)) writeLines(files$body, file.path(tmp, "s110_body.md"))
  writeLines(c("#!/bin/sh",
               "case \"$*\" in",
               "  *s110_watch_issue.R*)",
               "    [ \"$STUB_ISSUE_FAIL\" = 1 ] && exit 3",
               "    printf 'A title\\n' > \"$3\"; printf 'A body\\n' > \"$4\"; exit 0 ;;",
               "  *s110_watch.R*) exit \"$STUB_PROBE\" ;;",
               "esac", "exit 99"), file.path(stubs, "Rscript"))
  writeLines(c("#!/bin/sh", "echo \"$*\" >> \"$STUB_LOG\"",
               "case \"$*\" in",
               "  *--search*) echo 'stub gh: --search is not answered' >&2; exit 98 ;;",
               "  'issue list'*)",
               "    [ \"$STUB_LIST_FAIL\" = 1 ] && exit 1",
               "    limit=30; state=open; prev=",
               "    for a in \"$@\"; do",
               "      [ \"$prev\" = --limit ] && limit=$a",
               "      [ \"$prev\" = --state ] && state=$a",
               "      prev=$a",
               "    done",
               "    awk -F'\\t' -v s=\"$state\" 's == \"all\" || $1 == s { print $2 }' \"$STUB_ISSUES\" | head -n \"$limit\"",
               "    exit 0 ;;",
               "  'issue create'*) echo https://example.invalid/issues/1; exit \"$STUB_CREATE\" ;;",
               "esac", "exit 98"), file.path(stubs, "gh"))
  Sys.chmod(file.path(stubs, c("Rscript", "gh")), "0755")
  out <- suppressWarnings(system2("bash", c(shQuote(ci_script()), mode), stdout = TRUE, stderr = TRUE,
                                  env = c(paste0("PATH=", stubs, ":", Sys.getenv("PATH")), paste0("STUB_PROBE=", probe),
                                          paste0("STUB_ISSUES=", file.path(stubs, "issues.tsv")),
                                          paste0("STUB_ISSUE_FAIL=", as.integer(issue_fail)),
                                          paste0("STUB_LIST_FAIL=", as.integer(list_fail)), paste0("STUB_CREATE=", create),
                                          paste0("STUB_LOG=", log), paste0("RUNNER_TEMP=", tmp), paste0("GITHUB_OUTPUT=", gh_out))))
  calls <- if (file.exists(log)) readLines(log) else character()
  list(status = if (is.null(attr(out, "status"))) 0L else attr(out, "status"), out = out, calls = calls,
       output = readLines(gh_out), title_file = file.path(tmp, "s110_title.txt"), body_file = file.path(tmp, "s110_body.md"))
}
issue_rows <- function(state, titles) if (length(titles) == 0L) character() else paste0(state, "\t", titles)

test_that("the job script has no unset-variable, pipe or error escape: set -euo pipefail", {
  expect_true(any(grepl("^set -euo pipefail$", readLines(ci_script()))))
})

test_that("probe: exit 1 (absent) is a green step with result=absent, no issue files and no gh call", {
  r <- run_ci("probe", probe = 1L, files = list())
  expect_identical(r$status, 0L)
  expect_identical(r$output, "result=absent")
  expect_false(file.exists(r$title_file))
  expect_identical(r$calls, character())
})

test_that("probe: exit 3 (INDETERMINATE), any other status, and a script error are red (exit 3), never result=present or absent", {
  for (p in c(3L, 2L, 137L, 99L)) {
    r <- run_ci("probe", probe = p, files = list())
    expect_identical(r$status, 3L, info = paste("probe", p))
    expect_false(any(grepl("result=(present|absent)", r$output)), info = paste("probe", p))
    expect_identical(r$calls, character(), info = paste("probe", p))
  }
})

test_that("probe: present writes result=present and the title and body files, and calls gh never (the step has no token)", {
  r <- run_ci("probe", probe = 0L, files = list())
  expect_identical(r$status, 0L)
  expect_identical(r$output, "result=present")
  expect_identical(readLines(r$title_file), "A title")
  expect_identical(readLines(r$body_file), "A body")
  expect_identical(r$calls, character())
  # the issue text could not be written: red, and no result=present
  bad <- run_ci("probe", probe = 0L, issue_fail = TRUE, files = list())
  expect_identical(bad$status, 3L)
  expect_false(any(grepl("result=present", bad$output)))
})

test_that("probe: an unknown mode and no mode are usage errors (exit 2)", {
  expect_identical(run_ci("nonsense")$status, 2L)
  expect_identical(run_ci(character())$status, 2L) # stubs on PATH: a missing mode check must never reach the real probe
})

test_that("issue: no match opens ONE issue with the title and body file; the list asks for every state and never uses --search", {
  r <- run_ci("issue", issues = issue_rows("open", c("Another issue", "A title (copy)")))
  expect_identical(r$status, 0L)
  create <- grep("^issue create", r$calls, value = TRUE)
  expect_length(create, 1L)
  expect_match(create, "--title A title", fixed = TRUE)
  expect_match(create, "--body-file", fixed = TRUE)
  lst <- grep("^issue list", r$calls, value = TRUE)
  expect_length(lst, 1L)
  expect_match(lst, "--state all", fixed = TRUE)
  expect_match(lst, "--limit", fixed = TRUE)
  expect_false(grepl("--search", lst, fixed = TRUE))
})

test_that("issue: an issue with that exact title, open or closed, and anywhere in a long list, means no second issue", {
  closed <- run_ci("issue", issues = c(issue_rows("open", "A title (copy)"), issue_rows("closed", "A title")))
  expect_identical(closed$status, 0L)
  expect_identical(grep("^issue create", closed$calls), integer())
  open <- run_ci("issue", issues = issue_rows("open", "A title"))
  expect_identical(grep("^issue create", open$calls), integer())
  # 149 other issues first: beyond gh's default of 30 rows and beyond a limit of 100
  long <- run_ci("issue", issues = c(issue_rows("open", paste("other", 1:149)), issue_rows("closed", "A title")))
  expect_identical(long$status, 0L)
  expect_identical(grep("^issue create", long$calls), integer())
})

test_that("issue: a list that fills the limit cannot show the title is absent: exit 3, no issue opened", {
  many <- run_ci("issue", issues = issue_rows("open", paste("other", 1:5000)))
  expect_identical(many$status, 3L)
  expect_identical(grep("^issue create", many$calls), integer())
  expect_match(paste(many$out, collapse = "\n"), "limit")
})

test_that("issue: an unreadable list, missing or empty title and body files, and a failed create are all exit 3, never a pass", {
  r1 <- run_ci("issue", list_fail = TRUE)
  expect_identical(r1$status, 3L)
  expect_identical(grep("^issue create", r1$calls), integer())
  r2 <- run_ci("issue", files = list())
  expect_identical(r2$status, 3L)
  expect_identical(r2$calls, character())
  r3 <- run_ci("issue", files = list(title = "", body = "A body"))
  expect_identical(r3$status, 3L)
  expect_identical(r3$calls, character())
  r4 <- run_ci("issue", create = 1L)
  expect_identical(r4$status, 3L)
  expect_match(paste(r4$out, collapse = "\n"), "could not open the issue", fixed = TRUE)
})

wf_path <- function() file.path(project_root, ".github", "workflows", "s110-watch.yml")

test_that("the workflow: weekly schedule plus workflow_dispatch, a stated reason, hosted-ok, small timeout, cancel-in-progress", {
  wf <- yaml::read_yaml(wf_path())
  trig <- ci_budget_trigger_block(wf)
  expect_setequal(trig$names, c("schedule", "workflow_dispatch"))
  cron <- trig$block$schedule[[1]]$cron
  expect_match(cron, "^[0-9]+ [0-9]+ \\* \\* [0-6]$") # one fixed minute, hour and weekday: weekly
  lines <- readLines(wf_path())
  expect_true(ci_budget_schedule_ok(lines))
  expect_equal(nrow(ci_budget_check(wf_path())), 0L)
  job <- wf$jobs[[1]]
  expect_lte(job[["timeout-minutes"]], 10)
  expect_true(isTRUE(wf$concurrency[["cancel-in-progress"]]))
})

test_that("the workflow: read-only contents, issues write only, every action pinned by a full SHA, no stored credentials, no Nix", {
  wf <- yaml::read_yaml(wf_path())
  txt <- paste(readLines(wf_path()), collapse = "\n")
  expect_identical(wf$permissions, list(contents = "read"))
  job <- wf$jobs[[1]]
  expect_identical(job$permissions, list(contents = "read", issues = "write"))
  expect_false(grepl("contents:\\s*write", txt))
  uses <- unlist(lapply(job$steps, function(s) s$uses))
  expect_gt(length(uses), 1L)
  expect_true(all(grepl("^[A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+@[0-9a-f]{40}$", uses)), info = paste(uses, collapse = ", "))
  checkout <- Filter(function(s) !is.null(s$uses) && grepl("^actions/checkout@", s$uses), job$steps)
  expect_length(checkout, 1L)
  expect_identical(checkout[[1]]$with[["persist-credentials"]], FALSE)
  # it runs the repository's own probe code, on plain R (a cold Nix build takes about an hour)
  expect_false(grepl("install-nix|nix-shell|cachix|cache-nix", txt, ignore.case = TRUE))
  expect_match(txt, "scripts/s110_watch_ci.sh", fixed = TRUE)
  expect_true(file.exists(ci_script()))
  expect_identical(system2("bash", c("-n", shQuote(ci_script()))), 0L)
})

token_pattern <- "GH_TOKEN|GITHUB_TOKEN|github\\.token|secrets\\."

test_that("the workflow: the probe step has no token; only the issue step has GH_TOKEN, and it runs only when the probe said present", {
  wf <- yaml::read_yaml(wf_path())
  job <- wf$jobs[[1]]
  steps <- job$steps
  ids <- vapply(steps, function(s) if (is.null(s$id)) "" else s$id, character(1))
  expect_identical(sum(ids == "probe"), 1L)
  probe <- steps[[which(ids == "probe")]]
  expect_match(probe$run, "s110_watch_ci.sh probe", fixed = TRUE)
  expect_false(grepl("\\bgh\\b", probe$run))
  has_token <- vapply(steps, function(s) grepl(token_pattern, yaml::as.yaml(s)), logical(1))
  expect_identical(sum(has_token), 1L)
  issue <- steps[[which(has_token)]]
  expect_match(issue$run, "s110_watch_ci.sh issue", fixed = TRUE)
  expect_identical(issue[["if"]], "steps.probe.outputs.result == 'present'")
  expect_gt(which(has_token), which(ids == "probe"))
  # no token at the workflow or job level either (the job's `permissions` make one available only where a step asks for it)
  expect_false(grepl(token_pattern, yaml::as.yaml(wf$env)))
  expect_false(grepl(token_pattern, yaml::as.yaml(job$env)))
})

watch_packages <- c("jsonlite", "curl", "tibble", "dplyr", "cli")

# the install step of the workflow (its R code)
install_step <- function() {
  steps <- yaml::read_yaml(wf_path())$jobs[[1]]$steps
  hit <- Filter(function(s) !is.null(s$run) && grepl("install.packages", s$run, fixed = TRUE), steps)
  expect_length(hit, 1L)
  hit[[1]]
}
# the package list the install step names: the right-hand side of its `pkgs <- c(...)` line
install_list <- function(run) {
  m <- regmatches(run, regexpr("pkgs <- c\\([^)]*\\)", run))
  expect_length(m, 1L)
  eval(parse(text = sub("^pkgs <- ", "", m)))
}

test_that("the workflow installs exactly the packages the probe may use, from a dated package snapshot, and runs plain R (no Nix)", {
  run <- paste(unlist(lapply(yaml::read_yaml(wf_path())$jobs[[1]]$steps, function(s) s$run)), collapse = "\n")
  expect_setequal(install_list(run), watch_packages)
  expect_identical(anyDuplicated(install_list(run)), 0L)
  expect_match(run, "packagemanager.posit.co/cran/__linux__/noble/[0-9]{4}-[0-9]{2}-[0-9]{2}")
  expect_false(grepl("install-nix|nix-shell|cachix|cache-nix", paste(readLines(wf_path()), collapse = "\n"), ignore.case = TRUE))
})

test_that("the install step fails clearly (exit 1, names the package) when a package did not install, and passes when all are there", {
  run <- install_step()$run
  # the install call itself is not run here (no network); the check after it is, against the packages of this environment
  checked <- gsub("install\\.packages\\([^\n]*\\)\n", "", run)
  expect_false(grepl("install.packages", checked, fixed = TRUE))
  run_r <- function(txt) {
    f <- withr::local_tempfile(fileext = ".R", .local_envir = parent.frame())
    writeLines(txt, f)
    out <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"), c("--vanilla", shQuote(f)), stdout = TRUE, stderr = TRUE))
    list(status = if (is.null(attr(out, "status"))) 0L else attr(out, "status"), out = paste(out, collapse = "\n"))
  }
  ok <- run_r(checked)
  expect_identical(ok$status, 0L, info = ok$out)
  broken <- run_r(sub("pkgs <- c\\([^)]*\\)", "pkgs <- c(\"jsonlite\", \"notapackage.s110test\")", checked))
  expect_identical(broken$status, 1L, info = broken$out)
  expect_match(broken$out, "notapackage.s110test", fixed = TRUE)
  expect_match(broken$out, "::error::", fixed = TRUE)
})

test_that("the probe's code path loads no package beyond the ones the workflow installs and their dependencies", {
  # a fresh R process runs what scripts/s110_watch.R runs, with the two network calls stubbed from the saved reply, then lists
  # every namespace it loaded
  d <- withr::local_tempdir()
  script <- file.path(d, "probe.R")
  writeLines(c(
    sprintf("setwd(%s)", deparse(project_root)),
    "source('config.R')",
    "for (f in c('R/other_years.R', 'R/control.R', 'R/s110_watch.R')) source(f)",
    "claims <- read_control_claims(CONFIG$control_claims_file)",
    sprintf("txt <- paste(readLines(%s, warn = FALSE), collapse = '\\n')", deparse(fixture("mast_absent.json"))),
    "ft <- function(tic, cfg) list(status = 'ok', message = NA_character_, text = txt)",
    "hs <- function(url, t) list(code = 404L, message = NA_character_)",
    "row <- s110_watch_probe(claims$tic_id[1], claims$sector[1], CONFIG, fetch_text = ft, http_status = hs)",
    "s110_watch_append(row, file.path(tempdir(), 'log.csv'))",
    "stopifnot(identical(row$outcome, 'absent'))",
    "cat(paste0('NS:', loadedNamespaces()), sep = '\\n')"), script)
  out <- system2(file.path(R.home("bin"), "Rscript"), c("--vanilla", shQuote(script)), stdout = TRUE, stderr = TRUE)
  expect_null(attr(out, "status"), info = paste(out, collapse = "\n"))
  loaded <- sub("^NS:", "", grep("^NS:", out, value = TRUE))
  expect_gt(length(loaded), 5L)
  base <- rownames(utils::installed.packages(priority = "base"))
  deps <- unique(unlist(tools::package_dependencies(watch_packages, db = utils::installed.packages(), which = c("Depends", "Imports", "LinkingTo"),
                              recursive = TRUE)))
  expect_identical(setdiff(loaded, c(base, watch_packages, deps)), character(0))
  # curl is stubbed out here (the real requests need it) and cli loads only on an error path; the others the probe loads itself
  expect_true(all(c("jsonlite", "tibble", "dplyr") %in% loaded))
})

# ---- static: the namespaces the probe's functions use (S4) ---------------------------------------------------------------------

# Every function defined at the top level of the R/ files: name -> list of list(file, text), the text being the deparsed definition
# (so its default arguments are in it, and its comments are not).
r_function_table <- function(dir = file.path(project_root, "R")) {
  tab <- list()
  for (f in list.files(dir, pattern = "\\.R$", full.names = TRUE)) {
    for (e in parse(f, keep.source = FALSE)) {
      is_assign <- is.call(e) && (identical(e[[1]], as.name("<-")) || identical(e[[1]], as.name("="))) && is.name(e[[2]])
      if (is_assign && is.call(e[[3]]) && identical(e[[3]][[1]], as.name("function"))) {
        nm <- as.character(e[[2]])
        tab[[nm]] <- c(tab[[nm]], list(list(file = basename(f), text = paste(deparse(e[[3]]), collapse = "\n"))))
      }
    }
  }
  tab
}

# From `start`, every function of the table the walk reaches (a name that appears in a definition's text and is a function of the
# table; an over-approximation, so a miss cannot hide a package), and the `pkg::` namespaces and files of those definitions.
reached_by <- function(tab, start) {
  reached <- character()
  queue <- start
  while (length(queue) > 0L) {
    f <- queue[[1L]]
    queue <- queue[-1L]
    if (f %in% reached) next
    reached <- c(reached, f)
    for (d in tab[[f]]) {
      words <- unique(unlist(regmatches(d$text, gregexpr("[A-Za-z.][A-Za-z0-9._]*", d$text))))
      queue <- c(queue, setdiff(intersect(words, names(tab)), reached))
    }
  }
  defs <- unlist(lapply(reached, function(f) tab[[f]]), recursive = FALSE)
  ns <- unlist(lapply(defs, function(d) regmatches(d$text, gregexpr("[A-Za-z][A-Za-z0-9.]*(?=:::?)", d$text, perl = TRUE))[[1]]))
  list(functions = reached, namespaces = sort(unique(ns)), files = sort(unique(vapply(defs, function(d) d$file, character(1)))))
}

test_that("the walker finds the namespaces of the functions a start function reaches, and only those", {
  d <- withr::local_tempdir()
  writeLines(c("start <- function(x, f = helper_default) { mid(x); jsonlite::fromJSON(x) }",
               "mid <- function(x) withr::local_tempfile(x)",
               "helper_default <- function() utils::head(1)",
               "unrelated <- function() purrr::map(1, 2)"), file.path(d, "a.R"))
  r <- reached_by(r_function_table(d), "start")
  expect_setequal(r$functions, c("start", "mid", "helper_default"))
  expect_identical(r$namespaces, c("jsonlite", "utils", "withr"))
  expect_identical(r$files, "a.R")
})

test_that("every namespace the probe's functions use is one of the five packages, base or utils (static, from the script's own calls)", {
  tab <- r_function_table()
  script <- paste(readLines(file.path(project_root, "scripts", "s110_watch.R")), collapse = "\n")
  # the start: every project function the script names (s110_watch_run, read_control_claims)
  start <- intersect(unique(unlist(regmatches(script, gregexpr("[A-Za-z.][A-Za-z0-9._]*", script)))), names(tab))
  expect_true("s110_watch_run" %in% start)
  r <- reached_by(tab, start)
  expect_gt(length(r$functions), 5L) # the walk reached the probe's functions, not just the start
  expect_true(all(c("s110_watch_probe", "s110_watch_decide", "parse_mast_sectors", "read_control_claims") %in% r$functions))
  expect_identical(setdiff(r$namespaces, c(watch_packages, "base", "utils")), character(0))
  # the files the walk reached are the files the script sources (read from the script, not typed here)
  sourced <- eval(parse(text = regmatches(script, regexpr("c\\(\"R/[^)]*\\)", script))))
  expect_identical(setdiff(r$files, basename(sourced)), character(0))
})
