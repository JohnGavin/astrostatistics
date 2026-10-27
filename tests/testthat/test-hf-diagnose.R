testthat::local_edition(3)

# A log shaped like DuckDB's HTTP log for one cold one-star query on the hosted
# 10-minute file: durations, ranges and sizes are the ones seen on 2026-10-27;
# the start times are illustrative (each request starts 5 ms after the last
# one ends).
log_fixture <- function() {
  d <- c(388, 758, 546, 529, 572, 465, 488)
  start <- cumsum(c(0, head(d, -1) / 1000 + 0.005))
  data.frame(
    type = c("HEAD", rep("GET", 6)),
    start_s = 1000 + start,
    duration_ms = d,
    range = c(NA, "bytes=37825166-37890701", "bytes=20421198-20421451",
              "bytes=20421452-21108490", "bytes=21108491-21471950",
              "bytes=21471951-21491097", "bytes=21491098-21495687"),
    content_length = c("37890702", "65536", "254", "687039", "363460", "19147", "4590"),
    content_range = c(NA, "bytes 37825166-37890701/37890702", "bytes 20421198-20421451/37890702",
                      "bytes 20421452-21108490/37890702", "bytes 21108491-21471950/37890702",
                      "bytes 21471951-21491097/37890702", "bytes 21491098-21495687/37890702"),
    status = c("OK_200", rep("PartialContent_206", 6)),
    stringsAsFactors = FALSE
  )
}

test_that("requests are labelled head, footer (ends at the last byte) or data", {
  tab <- diag_classify(log_fixture())
  expect_identical(tab$role, c("head", "footer", rep("data", 5)))
  expect_equal(tab$bytes[1], 0) # a HEAD has no body
  expect_equal(sum(tab$bytes), 65536 + 254 + 687039 + 363460 + 19147 + 4590)
  expect_snapshot(print(tab, digits = 6, row.names = FALSE))
})

test_that("the file size comes from Content-Range when there is no HEAD", {
  no_head <- log_fixture()[-1, ]
  expect_identical(diag_classify(no_head)$role, c("footer", rep("data", 5)))
})

test_that("with no size at all a ranged GET is unclassified, never guessed as footer", {
  blind <- log_fixture()[-1, ]
  blind$content_range <- NA_character_
  blind$content_length <- NA_character_
  expect_identical(diag_classify(blind)$role, rep("get_unclassified", 6))
  # an open-ended range runs to the end of the file, so it is the footer
  open <- log_fixture()
  open$range[2] <- "bytes=37825166-"
  expect_identical(diag_classify(open)$role[2], "footer")
})

test_that("a log missing a column is refused with the column named", {
  bad <- log_fixture()[, c("type", "start_s", "duration_ms")]
  expect_snapshot(diag_classify(bad), error = TRUE)
})

test_that("a query summary counts requests, bytes and seconds by role", {
  s <- diag_summarise(diag_classify(log_fixture()), wall_s = 3.76)
  expect_identical(c(s$n_requests, s$n_head, s$n_footer, s$n_data), c(7L, 1L, 1L, 5L))
  expect_true(s$sequential)
  expect_equal(s$request_s, sum(c(388, 758, 546, 529, 572, 465, 488)) / 1000)
  expect_equal(s$head_s + s$footer_s + s$data_s, s$request_s)
  expect_lt(s$outside_s, 0.2) # nearly all the wall time is inside the requests
  expect_snapshot(print(t(s), digits = 6))
  # overlapping requests are not "sequential"
  par <- log_fixture()
  par$start_s[3] <- par$start_s[2]
  expect_false(diag_summarise(diag_classify(par), 3)$sequential)
})

test_that("a query that made no request (a cache hit) summarises to zeros, not an error", {
  empty <- log_fixture()[0, ]
  s <- diag_summarise(diag_classify(empty), wall_s = 0.006)
  expect_identical(s$n_requests, 0L)
  expect_equal(s$bytes, 0)
  expect_true(is.na(s$sequential))
  expect_equal(s$outside_s, 0.006)
})

test_that("the latency fit separates a fixed cost per request from a cost per byte", {
  g <- diag_classify(log_fixture())
  # request time that does not depend on size: intercept is the whole cost
  g$duration_s[g$role != "head"] <- 0.5
  flat <- diag_latency_fit(g)
  expect_identical(flat$state, "MEASURED")
  expect_equal(flat$intercept_s, 0.5, tolerance = 1e-9)
  expect_equal(flat$slope_s_per_mb, 0, tolerance = 1e-9)
  expect_equal(flat$latency_share, 1, tolerance = 1e-9)
  # request time that is only bytes (1 s per MB, no fixed cost): small latency share
  g2 <- g
  g2$duration_s[g2$role != "head"] <- g2$bytes[g2$role != "head"] / 1e6
  size_only <- diag_latency_fit(g2)
  expect_equal(size_only$slope_s_per_mb, 1, tolerance = 1e-9)
  expect_equal(size_only$intercept_s, 0, tolerance = 1e-9)
  expect_lt(size_only$latency_share, 0.01)
  # nothing varies, or too few points: INDETERMINATE with a reason
  same <- g
  same$bytes[same$role != "head"] <- 100
  expect_identical(diag_latency_fit(same)$state, "INDETERMINATE")
  expect_identical(diag_latency_fit(g[1:3, ])$state, "INDETERMINATE")
})

test_that("medians are taken per combination of keys across repeats", {
  runs <- data.frame(
    form = rep(c("hf", "cdn"), each = 3), query = "cold",
    wall_s = c(3.5, 3.3, 3.4, 2.1, 2.3, 2.2),
    footer_s = c(0.5, NA, 0.6, 0.3, 0.3, 0.3)
  )
  m <- diag_medians(runs, c("form", "query"), c("wall_s", "footer_s"))
  expect_identical(m$form, c("hf", "cdn"))
  expect_equal(m$wall_s, c(3.4, 2.2))
  expect_true(is.na(m$footer_s[1])) # a missing repeat is not silently dropped
  expect_identical(m$reps, c(3L, 3L))
  expect_snapshot(print(m, row.names = FALSE))
  expect_snapshot(diag_medians(runs[0, ], c("form", "query"), "wall_s"), error = TRUE)
})

test_that("a curl timing line is parsed, and a malformed line is an error", {
  ok <- diag_parse_curl_w("code=302 connect=0.0075 tls=0.0162 ttfb=0.1226 total=0.1227 redirects=0 bytes=0")
  expect_identical(names(ok), CURL_FIELDS)
  expect_equal(unname(ok[["ttfb"]]), 0.1226)
  expect_snapshot(diag_parse_curl_w("code=302 connect=oops"), error = TRUE)
})

page_path <- function() file.path(project_root, "browser", "read_timing.html")
page_text <- function() paste(readLines(page_path(), warn = FALSE), collapse = "\n")

test_that("the browser page pins its versions, names the hosted dataset and states the criteria", {
  html <- page_text()
  expect_match(html, 'const DUCKDB_WASM_VERSION = "[0-9]+\\.[0-9]+\\.[0-9]+";')
  expect_no_match(html, "duckdb-wasm@(latest|[0-9]+(\\.[0-9]+)?[\"/`])")
  expect_match(html, sprintf('const HF_REPO = "%s";', CONFIG$hf_repo), fixed = TRUE)
  expect_match(html, "STARS_LIMIT_MS = 5000", fixed = TRUE)
  expect_match(html, "ONE_STAR_LIMIT_MS = 2000", fixed = TRUE)
  expect_match(html, 'params.get("tic")', fixed = TRUE)
  expect_match(html, 'console.log("READ_TIMING_JSON " + ', fixed = TRUE)
  expect_match(html, '<pre id="results">', fixed = TRUE)
  expect_match(html, "prefers-color-scheme: dark", fixed = TRUE)
  expect_match(html, 'name="viewport"', fixed = TRUE)
  expect_match(html, '<table id="table"', fixed = TRUE)
})

test_that("the page's script parses and its request recorder records ranges and bytes", {
  skip_if(!nzchar(Sys.which("node")), "node is not available")
  html <- page_text()
  js <- sub("</script>.*$", "", sub("^.*<script type=\"module\">", "", html))
  mjs <- withr::local_tempfile(fileext = ".mjs")
  writeLines(js, mjs)
  chk <- processx::run("node", c("--check", mjs), error_on_status = FALSE)
  expect_identical(chk$status, 0L)
  hook <- processx::run("node", c(file.path(project_root, "scripts", "check_read_timing_hook.mjs"),
                                  page_path()), error_on_status = FALSE)
  expect_identical(hook$status, 0L)
  ev <- jsonlite::fromJSON(hook$stdout)
  expect_identical(ev$kind, c("xhr", "xhr", "fetch"))
  expect_identical(ev$range, c("bytes=0-99", NA, NA)) # the Range header is captured
  expect_identical(ev$bytes, c(100L, 100L, 123L))
  expect_true(all(ev$hasMs))
})
