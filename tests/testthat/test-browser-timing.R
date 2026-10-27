testthat::local_edition(3)

# The fixture is the output of the page's own result-shaping code
# (scripts/read_timing_fixture.mjs runs the SANITISER block of
# browser/read_timing.html on synthetic steps and requests that carry signed
# redirect URLs). It is committed; the first test regenerates it with node and
# compares, so it cannot drift from the page.
fixture_path <- function() testthat::test_path("fixtures", "read_timing_results.json")
page_file <- function() file.path(project_root, "browser", "read_timing.html")
fixture_script <- function() file.path(project_root, "scripts", "read_timing_fixture.mjs")
node_fixture <- function(...) {
  processx::run("node", c(fixture_script(), page_file(), ...), error_on_status = FALSE)
}
fixture_res <- function() read_browser_results(fixture_path())
write_json_file <- function(x) {
  p <- withr::local_tempfile(fileext = ".json", .local_envir = parent.frame())
  writeLines(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null", digits = NA), p)
  p
}

test_that("the committed fixture is what the page's code emits", {
  skip_if(!nzchar(Sys.which("node")), "node is not available")
  out <- node_fixture()
  expect_identical(out$status, 0L)
  expect_identical(jsonlite::fromJSON(out$stdout, simplifyVector = FALSE),
                   jsonlite::fromJSON(fixture_path(), simplifyVector = FALSE))
})

test_that("a signed URL never reaches the page's output (positive control, then check)", {
  skip_if(!nzchar(Sys.which("node")), "node is not available")
  # the input really carried a signature, so a clean output means something
  raw <- node_fixture("--raw")$stdout
  expect_match(raw, "X-Amz-Signature=0123fake4567", fixed = TRUE)
  out <- node_fixture()$stdout
  expect_no_match(out, "X-Amz|Signature|Expires=", ignore.case = TRUE)
  expect_no_match(out, "[?]")
  expect_no_match(out, "#frag", fixed = TRUE)
  # the note that quoted the address keeps scheme, host and path only
  expect_match(out, "https://cdn-lfs.example.test/repos/ab/cd/stars.parquet and continues",
               fixed = TRUE)
  # requests carry a host class, not a host
  expect_no_match(out, "cdn-lfs.example.test/repos/ab/cd/stars.parquet\"", fixed = TRUE)
  expect_match(out, '"host_class": "cdn"', fixed = TRUE)
})

test_that("a results file is refused when it still holds a signature or a query string", {
  skip_if(!nzchar(Sys.which("node")), "node is not available")
  raw <- withr::local_tempfile(fileext = ".json")
  writeLines(node_fixture("--raw")$stdout, raw)
  expect_error(read_browser_results(raw), "signature or expiry")
  expect_snapshot(browser_assert_clean("see https://x.test/a?X-Amz-Signature=abc"), error = TRUE)
  expect_snapshot(browser_assert_clean("see https://x.test/a?page=2"), error = TRUE)
  expect_true(browser_assert_clean("see https://x.test/a/b.parquet and bytes=0-99"))
})

test_that("schema 1 is required and missing fields are named", {
  res <- jsonlite::fromJSON(fixture_path(), simplifyVector = FALSE)
  bad_schema <- res
  bad_schema$schema <- 2L
  expect_snapshot(read_browser_results(write_json_file(bad_schema)), error = TRUE)
  no_steps <- res
  no_steps$steps <- list()
  expect_error(read_browser_results(write_json_file(no_steps)), "no steps")
  res$overall <- NULL
  expect_error(read_browser_results(write_json_file(res)), "overall")
  expect_error(read_browser_results(file.path(tempdir(), "no-such-file.json")), "No results file")
})

test_that("steps and the run label are read from the file, not retyped", {
  res <- fixture_res()
  expect_identical(browser_run_label(res), "browser-20261027T214512")
  st <- browser_steps_table(res)
  expect_identical(nrow(st), 8L)
  expect_identical(st$verdict[st$step == "full_cold"], "FAIL")
  expect_identical(res$overall, "FAIL")
  expect_snapshot(print(as.data.frame(st[, c("step", "ms", "rows", "limit_ms", "verdict", "requests", "body_bytes")]),
                        row.names = FALSE))
})

test_that("per-request rows split the Range header and keep host classes only", {
  tab <- browser_requests_table(fixture_res())
  expect_identical(names(tab), BROWSER_REQUEST_COLUMNS)
  expect_identical(nrow(tab), 7L) # 1 wasm fetch + 2 requests x 3 cold steps
  expect_identical(browser_parse_range("bytes=65536-70000"), c(65536, 70000))
  expect_identical(browser_parse_range("bytes=7-"), c(7, NA_real_))
  expect_identical(browser_parse_range(NULL), c(NA_real_, NA_real_))
  expect_error(browser_parse_range("items=1-2"), "Cannot read the Range")
  expect_true(all(tab$host_class %in% BROWSER_HOST_CLASSES))
  expect_snapshot(print(tab[tab$step == "stars_cold" | tab$step == "instantiate",
                            c("step", "host_class", "requested_host_class", "range_start",
                              "range_end", "status", "bytes", "ms")], row.names = FALSE))
  res <- fixture_res()
  res$steps[[3]]$request_list[[1]]$host_class <- "cdn-lfs.example.test"
  expect_error(browser_requests_table(res), "Unknown host class")
})

test_that("run-log rows map each step to seconds, stars and body bytes", {
  res <- fixture_res()
  r <- browser_run_log_rows(res, git_sha = "abc123", timestamp_utc = "2026-10-27T22:00:00Z")
  expect_identical(names(r), RUN_LOG_COLUMNS)
  expect_true(all(r$stage == "1c-hf" & r$run == "browser-20261027T214512"))
  s <- function(step, col) r[[col]][r$step == step]
  expect_equal(s("browser:stars_cold", "seconds_sum"), 3.2007)
  expect_equal(s("browser:stars_cold", "n_stars"), 100L) # the stars table: one row per star
  expect_equal(s("browser:full_cold", "n_stars"), 1L)    # one star, whatever its row count
  expect_true(is.na(s("browser:instantiate", "n_stars")))
  expect_equal(s("browser:full_cold", "bytes_in"), 69001)
  expect_true(all(is.na(r$bytes_out)))
  # a step that errored has no time worth recording
  res$steps[[5]]$error <- "boom"
  r2 <- browser_run_log_rows(res, "abc123", "2026-10-27T22:00:00Z")
  expect_true(is.na(r2$seconds_sum[r2$step == "browser:full_cold"]))
  expect_equal(r2$seconds_sum[r2$step == "browser:min10_cold"], 1.5008)
  expect_snapshot(print(as.data.frame(r[, c("step", "n_stars", "seconds_sum", "bytes_in")]), row.names = FALSE))
})

test_that("recording appends to both tables and refuses to record a run twice", {
  d <- withr::local_tempdir()
  res <- fixture_res()
  rows <- browser_run_log_rows(res, "abc123", "2026-10-27T22:00:00Z")
  reqs <- browser_requests_table(res)
  run_csv <- file.path(d, "run_log.csv")
  req_csv <- file.path(d, "browser_read_timing.csv")
  append_run_log(rows, run_csv, d)
  append_browser_requests(reqs, req_csv)
  expect_equal(nrow(utils::read.csv(run_csv)), nrow(rows))
  back <- utils::read.csv(req_csv, stringsAsFactors = FALSE)
  expect_equal(nrow(back), nrow(reqs))
  expect_identical(names(back), BROWSER_REQUEST_COLUMNS)
  expect_error(append_browser_requests(reqs, req_csv), "never overwritten|already holds")
  expect_error(append_run_log(rows, run_csv, d), "never overwritten")
  # nothing written to disk contains a query string or a signature marker
  on_disk <- paste(readLines(req_csv), readLines(run_csv), collapse = "\n")
  expect_no_match(on_disk, "[?]|X-Amz|Signature|Expires=")
})

test_that("the summary names the verdict and says when fewer than three criteria were judged", {
  res <- fixture_res()
  expect_snapshot(cat(browser_summary_lines(res), sep = "\n"))
  res$steps[[3]]$error <- "query failed"
  res$overall <- "INDETERMINATE"
  lines <- browser_summary_lines(res)
  expect_match(lines[1], "INDETERMINATE")
  expect_match(paste(lines, collapse = "\n"), "stars_cold.*INDETERMINATE \\(query failed\\)")
  res$steps <- res$steps[1:4]
  expect_match(tail(browser_summary_lines(res), 1), "1 of 3 criteria were judged")
})

test_that("scripts/record_browser_timing.R prints the summary, refuses unsafe files, checks usage", {
  skip_if(!nzchar(Sys.which("node")), "node is not available")
  script <- file.path(project_root, "scripts", "record_browser_timing.R")
  rscript <- file.path(R.home("bin"), "Rscript")
  run <- function(args) {
    processx::run(rscript, c("--vanilla", script, args), error_on_status = FALSE,
                  env = c("current", ASTRO_BROWSER_NOLOG = "1"))
  }
  ok <- run(fixture_path())
  expect_identical(ok$status, 0L)
  expect_match(ok$stdout, "Browser read timing browser-20261027T214512: FAIL")
  raw <- withr::local_tempfile(fileext = ".json")
  writeLines(node_fixture("--raw")$stdout, raw)
  refused <- run(raw)
  expect_identical(refused$status, 3L)
  expect_match(refused$stderr, "INDETERMINATE")
  expect_identical(run(character())$status, 2L)
})
