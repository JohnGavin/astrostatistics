testthat::local_edition(3)

# scripts/serve_browser.py serves /data/<file> with byte ranges so the page can
# read a local copy of the dataset like Hugging Face. 127.0.0.1 only; curl talks to it.

start_data_server <- function(data_dir, log, frame = parent.frame()) {
  results_dir <- withr::local_tempdir(.local_envir = frame)
  p <- processx::process$new(
    "python3", c("-I", file.path(project_root, "scripts", "serve_browser.py"), "0",
                 "--results-dir", results_dir, "--data-dir", data_dir, "--request-log", log),
    stdout = "|", stderr = "|"
  )
  withr::defer(p$kill(), envir = frame)
  line <- character()
  for (i in 1:100) {
    p$poll_io(100)
    line <- c(line, p$read_output_lines())
    if (any(grepl("Serving .* on 127\\.0\\.0\\.1:[0-9]+", line))) break
  }
  sub(".* on 127\\.0\\.0\\.1:([0-9]+);.*", "\\1", grep("Serving", line, value = TRUE)[1])
}

# GET (or HEAD) a path; returns status, headers (lower-case names) and body bytes
# (curl -I writes the headers to -o as well, so a HEAD's body is reported as empty;
# the request log below shows the server sent 0 body bytes).
fetch_path <- function(port, path, range = NULL, head = FALSE) {
  hdr <- withr::local_tempfile()
  body <- withr::local_tempfile()
  args <- c("-s", "--path-as-is", "-D", hdr, "-o", body,
            if (head) "-I", if (!is.null(range)) c("-H", paste0("Range: ", range)),
            sprintf("http://127.0.0.1:%s%s", port, path))
  processx::run("curl", args, error_on_status = FALSE)
  lines <- readLines(hdr, warn = FALSE)
  kv <- strsplit(lines[grepl(":", lines)], ":[ ]*")
  h <- stats::setNames(vapply(kv, function(x) sub("\r$", "", paste(x[-1], collapse = ":")), character(1)),
                       tolower(vapply(kv, `[`, character(1), 1)))
  list(status = as.integer(sub("^HTTP/[0-9.]+ ([0-9]+).*", "\\1", lines[1])), headers = h,
       body = if (!head && file.exists(body)) readBin(body, "raw", file.size(body)) else raw())
}

test_that("/data/ answers byte ranges, HEAD and errors, and logs each request", {
  skip_if(!nzchar(Sys.which("python3")) || !nzchar(Sys.which("curl")), "python3 or curl is not available")
  data_dir <- withr::local_tempdir()
  payload <- as.raw(c(0:255, 255:0, 0:255)) # 768 bytes, every value, easy to slice
  writeBin(payload, file.path(data_dir, "blob.bin"))
  dir.create(file.path(data_dir, "sub"))
  writeBin(as.raw(1:5), file.path(data_dir, "sub", "five.bin"))
  secret <- withr::local_tempfile()
  writeBin(as.raw(9), secret)
  file.symlink(secret, file.path(data_dir, "link.bin")) # points outside the data dir
  log <- withr::local_tempfile()
  port <- start_data_server(data_dir, log)
  expect_match(port, "^[0-9]+$")

  mid <- fetch_path(port, "/data/blob.bin", "bytes=100-199")
  expect_identical(mid$status, 206L)
  expect_identical(mid$body, payload[101:200]) # bytes are 0-based, R is 1-based
  expect_identical(mid$headers[["content-range"]], "bytes 100-199/768")
  expect_identical(mid$headers[["content-length"]], "100")
  expect_identical(mid$headers[["accept-ranges"]], "bytes")
  expect_identical(mid$headers[["cache-control"]], "no-store")
  expect_identical(fetch_path(port, "/data/blob.bin", "bytes=700-")$body, payload[701:768])
  expect_identical(fetch_path(port, "/data/blob.bin", "bytes=-4")$body, payload[765:768])
  expect_identical(fetch_path(port, "/data/blob.bin", "bytes=0-0")$body, payload[1])
  expect_identical(fetch_path(port, "/data/blob.bin", "bytes=760-9999")$body, payload[761:768]) # end clipped
  whole <- fetch_path(port, "/data/blob.bin")
  expect_identical(c(whole$status, length(whole$body)), c(200L, 768L))
  expect_identical(fetch_path(port, "/data/blob.bin", "items=1-2")$status, 200L) # unknown unit: ignored
  expect_identical(fetch_path(port, "/data/sub/five.bin", "bytes=1-2")$body, as.raw(2:3))

  h <- fetch_path(port, "/data/blob.bin", head = TRUE)
  expect_identical(h$status, 200L)
  expect_identical(h$headers[["content-length"]], "768")
  expect_length(h$body, 0L)

  past <- fetch_path(port, "/data/blob.bin", "bytes=768-")
  expect_identical(past$status, 416L)
  expect_identical(past$headers[["content-range"]], "bytes */768")

  # nothing outside the data directory, whatever the spelling
  for (bad in c("/data/nope.bin", "/data/../serve_browser.py", "/data/%2e%2e/serve_browser.py",
                "/data/sub/../../x", "/data/link.bin", "/data/sub", "/data/")) {
    expect_identical(fetch_path(port, bad)$status, 404L, info = bad)
  }

  lines <- readLines(log)
  expect_identical(length(lines), 17L) # every /data/ request above, errors included
  cols <- strsplit(lines, "\t")
  expect_true(all(lengths(cols) == 5L))
  expect_identical(cols[[1]], c("GET", "/data/blob.bin", "bytes=100-199", "206", "100"))
  expect_identical(cols[[9]][c(1, 4, 5)], c("HEAD", "200", "0")) # a HEAD sends no body
  expect_snapshot(cat(vapply(cols[c(1, 3, 6, 9, 11)], paste, character(1), collapse = " | "), sep = "\n"))
})

test_that("/data/ does not change the other routes", {
  skip_if(!nzchar(Sys.which("python3")) || !nzchar(Sys.which("curl")), "python3 or curl is not available")
  data_dir <- withr::local_tempdir()
  port <- start_data_server(data_dir, withr::local_tempfile())
  page <- fetch_path(port, "/read_timing.html")
  expect_identical(page$status, 200L)
  expect_match(rawToChar(page$body), "Hosted read timing", fixed = TRUE)
  expect_identical(fetch_path(port, "/data")$status, 404L) # no trailing slash: not the data route
  expect_snapshot(cat(page$status, fetch_path(port, "/data/x")$status, "\n"))
})

test_that("--static-dir serves another site (the rendered dashboard) beside /data/", {
  skip_if(!nzchar(Sys.which("python3")) || !nzchar(Sys.which("curl")), "python3 or curl is not available")
  site <- withr::local_tempdir()
  writeLines("<!doctype html><title>control</title>", file.path(site, "control.html"))
  data_dir <- withr::local_tempdir()
  writeBin(as.raw(1:9), file.path(data_dir, "controls.parquet"))
  results_dir <- withr::local_tempdir()
  p <- processx::process$new(
    "python3", c("-I", file.path(project_root, "scripts", "serve_browser.py"), "0",
                 "--results-dir", results_dir, "--data-dir", data_dir, "--static-dir", site),
    stdout = "|", stderr = "|")
  withr::defer(p$kill())
  line <- character()
  for (i in 1:100) {
    p$poll_io(100)
    line <- c(line, p$read_output_lines())
    if (any(grepl("Serving .* on 127\\.0\\.0\\.1:[0-9]+", line))) break
  }
  port <- sub(".* on 127\\.0\\.0\\.1:([0-9]+);.*", "\\1", grep("Serving", line, value = TRUE)[1])
  page <- fetch_path(port, "/control.html")
  expect_identical(page$status, 200L)
  expect_match(page$headers[["content-type"]], "text/html")
  expect_identical(fetch_path(port, "/data/controls.parquet")$body, as.raw(1:9))
  # the default site (browser/) is not served when another is chosen
  expect_identical(fetch_path(port, "/read_timing.html")$status, 404L)
})
