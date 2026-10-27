testthat::local_edition(3)

# Starts scripts/serve_browser.py on a free port of 127.0.0.1 with its results
# directory in a temp dir, and talks to it with curl. Nothing leaves the machine.

start_results_server <- function(frame = parent.frame()) {
  results_dir <- withr::local_tempdir(.local_envir = frame)
  p <- processx::process$new(
    "python3", c("-I", file.path(project_root, "scripts", "serve_browser.py"), "0",
                 "--results-dir", results_dir),
    stdout = "|", stderr = "|"
  )
  withr::defer(p$kill(), envir = frame)
  line <- character()
  for (i in 1:100) {
    p$poll_io(100)
    line <- c(line, p$read_output_lines())
    if (any(grepl("Serving .* on 127\\.0\\.0\\.1:[0-9]+", line))) break
  }
  port <- sub(".* on 127\\.0\\.0\\.1:([0-9]+);.*", "\\1", grep("Serving", line, value = TRUE)[1])
  list(port = port, dir = results_dir)
}

post <- function(srv, body_file, path = "/results", extra = character(), method = "POST") {
  out <- withr::local_tempfile()
  args <- c("-s", "-o", out, "-w", "%{http_code}", "-X", method,
            "-H", "Content-Type: application/json", extra,
            "--data-binary", paste0("@", body_file),
            sprintf("http://127.0.0.1:%s%s", srv$port, path))
  r <- processx::run("curl", args, error_on_status = FALSE)
  list(code = r$stdout, body = paste(readLines(out, warn = FALSE), collapse = ""))
}

body_of <- function(text) {
  f <- withr::local_tempfile(fileext = ".json", .local_envir = parent.frame())
  writeLines(text, f)
  f
}

fixture_file <- function() testthat::test_path("fixtures", "read_timing_results.json")

test_that("POST /results stores a clean results file and refuses everything else", {
  skip_if(!nzchar(Sys.which("python3")) || !nzchar(Sys.which("curl")), "python3 or curl is not available")
  srv <- start_results_server()
  expect_match(srv$port, "^[0-9]+$")

  ok <- post(srv, fixture_file())
  expect_identical(ok$code, "200")
  saved <- jsonlite::fromJSON(ok$body)$saved
  expect_match(saved, "^[0-9]{8}T[0-9]{6}Z-[0-9a-f]{8}\\.json$")
  expect_identical(list.files(srv$dir), saved)
  expect_identical(readLines(file.path(srv$dir, saved), warn = FALSE), readLines(fixture_file(), warn = FALSE))

  # a second post makes a second file, never an overwrite
  post(srv, fixture_file())
  expect_length(list.files(srv$dir), 2L)

  n_before <- length(list.files(srv$dir))
  refused <- function(text, ...) {
    r <- post(srv, body_of(text), ...)
    expect_identical(length(list.files(srv$dir)), n_before) # nothing was written
    r
  }
  # a signed URL, as the page's un-scrubbed output would carry it
  signed <- refused('{"schema":1,"notes":["x https://cdn.example.test/a/b?X-Amz-Signature=abc&Expires=1"]}')
  expect_identical(signed$code, "422")
  expect_match(signed$body, "signature or expiry marker")
  # a query string with no marker; and a url-named field holding a "?"
  expect_identical(refused('{"schema":1,"notes":["see https://cdn.example.test/a?page=2"]}')$code, "422")
  expect_identical(refused('{"schema":1,"final_url":"/a?b"}')$code, "422")
  # not JSON, wrong schema, wrong path, wrong method, cross-origin
  expect_identical(refused("not json")$code, "400")
  expect_identical(refused('{"schema":2}')$code, "400")
  expect_identical(refused('{"schema":1}', path = "/other")$code, "404")
  expect_identical(refused('{"schema":1}', method = "PUT")$code, "405")
  expect_identical(refused('{"schema":1}', extra = c("-H", "Origin: http://evil.example.test"))$code, "403")
  # more than 1 MB
  big <- body_of(paste0('{"schema":1,"pad":"', strrep("a", 1024 * 1024), '"}'))
  r_big <- post(srv, big)
  expect_identical(r_big$code, "413")
  expect_length(list.files(srv$dir), n_before)
  expect_snapshot(cat(ok$code, signed$code, r_big$code, "\n"))
})
