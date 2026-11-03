testthat::local_edition(3)

# A hosted-dataset stand-in in a temp directory: cadences.parquet for three stars
# (sizes 1, 300 and 2,065 rows, 200 s cadence), the per-star file and a stars.parquet
# carrying the index columns. Star 5005 has no rows, so its index entries are NA.
make_read_fixture <- function(frame = parent.frame()) {
  dir <- withr::local_tempdir(.local_envir = frame)
  sizes <- c("1001" = 1L, "2002" = 300L, "4004" = 2065L)
  one <- function(id, n) {
    withr::with_seed(as.integer(id), data.frame(
      tic_id = as.numeric(id), time = 3988.5 + (seq_len(n) - 1) * (200 / 86400),
      flux = 1000 + stats::rnorm(n), flux_err = stats::runif(n, 0.5, 1.5), quality = 0L))
  }
  cad <- do.call(rbind, Map(one, names(sizes), sizes))
  nanoparquet::write_parquet(cad, file.path(dir, "cadences.parquet"))
  index <- build_star_blob(file.path(dir, "cadences.parquet"), file.path(dir, STAR_BLOB_NAME))
  stars <- data.frame(tic_id = c(1001, 2002, 4004, 5005), tessmag = c(10, 11, 12, 13))
  nanoparquet::write_parquet(add_star_index(stars, index), file.path(dir, "stars.parquet"))
  list(dir = dir, cad = cad, index = index)
}

test_that("read_hf_star returns exactly the source rows of one star, from one byte range", {
  f <- make_read_fixture()
  for (id in c(1001, 2002, 4004)) {
    got <- read_hf_star(f$dir, id)
    want <- f$cad[f$cad$tic_id == id, c("tic_id", STAR_BLOB_COLUMNS)]
    rownames(want) <- NULL
    expect_identical(as.list(got), as.list(want), info = id)
  }
})

test_that("read_hf_star bins to the same rows as bin_cadences on the source", {
  f <- make_read_fixture()
  idx <- read_hf_star_index(f$dir)
  got <- read_hf_star(f$dir, 4004, idx, bin_minutes = 10)
  want <- as.data.frame(bin_cadences(f$cad[f$cad$tic_id == 4004, ], 10))
  expect_identical(names(got), c("tic_id", "time", "flux", "flux_err", "n_points"))
  expect_gt(nrow(got), 1L)
  expect_lt(nrow(got), 2065L)
  expect_equal(got, want, ignore_attr = TRUE)
})

test_that("the index is read from stars.parquet and keeps the four index columns as numbers", {
  f <- make_read_fixture()
  idx <- read_hf_star_index(f$dir)
  expect_identical(names(idx), STAR_INDEX_COLUMNS)
  expect_identical(idx$tic_id, c(1001, 2002, 4004, 5005))
  expect_true(all(vapply(idx, is.double, logical(1))))
  expect_true(all(is.na(idx[idx$tic_id == 5005, -1])))
  expect_equal(idx$cad_rows[1:3], c(1, 300, 2065))
})

test_that("a star without a per-star file, an unknown star and a bad id are errors", {
  f <- make_read_fixture()
  idx <- read_hf_star_index(f$dir)
  expect_error(read_hf_star(f$dir, 5005, idx), "no per-star file")
  expect_error(read_hf_star(f$dir, 9999, idx), "0 times")
  expect_error(read_hf_star(f$dir, c(1001, 2002), idx), "one finite number")
  expect_error(read_hf_star(f$dir, NA_real_, idx), "one finite number")
})

test_that("a stars table staged before the per-star file is a clear error, not a wrong read", {
  f <- make_read_fixture()
  nanoparquet::write_parquet(data.frame(tic_id = c(1001, 2002), tessmag = c(10, 11)),
                             file.path(f$dir, "stars.parquet"))
  expect_error(read_hf_star_index(f$dir), "lacks column")
})

test_that("a server that ignores Range (status 200) or a wrong length is refused", {
  f <- make_read_fixture()
  idx <- read_hf_star_index(f$dir)
  real <- hf_object_range
  local_override("hf_object_range", function(url, start, length) {
    r <- real(url, start, length)
    r$status <- 200L
    r
  })
  expect_error(read_hf_star(f$dir, 2002, idx), "expected 206")
  local_override("hf_object_range", function(url, start, length) {
    real(url, start, length - 1)
  })
  expect_error(read_hf_star(f$dir, 2002, idx), "bytes, the index says")
  # control: the unpatched function reads the same star
  local_override("hf_object_range", real)
  expect_identical(nrow(read_hf_star(f$dir, 2002, idx)), 300L)
})

test_that("a wrong offset in the index is caught by the PAR1 check", {
  f <- make_read_fixture()
  idx <- read_hf_star_index(f$dir)
  idx$cad_offset[idx$tic_id == 2002] <- idx$cad_offset[idx$tic_id == 2002] + 1
  expect_error(read_hf_star(f$dir, 2002, idx), "not one parquet file")
})

test_that("hf_object_bytes reads a local file whole and refuses a missing one", {
  f <- make_read_fixture()
  expect_identical(hf_object_bytes(file.path(f$dir, "stars.parquet")),
                   readBin(file.path(f$dir, "stars.parquet"), "raw", n = 1e6))
  expect_error(hf_object_bytes(file.path(f$dir, "nope.parquet")), "No such file")
})

test_that("hf_set_option fails when the setting did not take", {
  con <- DBI::dbConnect(duckdb::duckdb())
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  expect_true(hf_set_option(con, "enable_http_metadata_cache", "true"))
  expect_error(hf_set_option(con, "threads", "0"), "Setting|Invalid|Out of Range")
})

# ---- summarising ----------------------------------------------------------------
make_runs <- function() {
  data.frame(
    variant = rep(c("baseline", "fast", "slow"), each = 5),
    file = "full", rep = rep(1:5, 3),
    seconds = c(3.1, 3.0, 3.2, 3.0, 9.0,   # one outlier: the median ignores it
                0.4, 0.5, 0.4, 0.5, 0.4,
                2.0, 2.0, 2.0, 2.0, 2.0)
  )
}

test_that("the summary is the median, min and max per variant and file", {
  s <- read_speed_summary(make_runs())
  expect_identical(s$variant, c("baseline", "fast", "slow"))
  expect_equal(s$median_s, c(3.1, 0.4, 2.0))
  expect_equal(s$min_s, c(3.0, 0.4, 2.0))
  expect_equal(s$max_s, c(9.0, 0.5, 2.0))
  expect_identical(s$n, rep(5L, 3))
})

test_that("the verdict is PASS under the target, FAIL at or over it, INDETERMINATE with few reads", {
  s <- read_speed_verdict(read_speed_summary(make_runs()), "baseline", target_s = 2)
  expect_identical(s$verdict, c("FAIL", "PASS", "FAIL")) # a median of exactly 2 is not under 2
  expect_equal(s$speedup, c(1, 3.1 / 0.4, 1.55))
  few <- read_speed_summary(make_runs()[c(1:4, 6:9), ])
  expect_identical(read_speed_verdict(few, "baseline", 2)$verdict, c("INDETERMINATE", "INDETERMINATE"))
})

test_that("a missing baseline, a bad target or a failed read is an error, not an NA", {
  s <- read_speed_summary(make_runs())
  expect_error(read_speed_verdict(s, "nope", 2), "No baseline variant")
  expect_error(read_speed_verdict(s, "baseline", 0), "positive number")
  expect_error(read_speed_verdict(s, "baseline", NA_real_), "positive number")
  bad <- make_runs()
  bad$seconds[3] <- NA_real_
  expect_error(read_speed_summary(bad), "non-finite")
  expect_error(read_speed_summary(make_runs()[0, ]), "must have rows")
})

# ---- settings -------------------------------------------------------------------
test_that("the 2 s target has one home: the page's millisecond limit equals CONFIG", {
  page <- readLines(file.path(project_root, "browser", "read_timing.html"), warn = FALSE)
  line <- grep("^const ONE_STAR_LIMIT_MS = ", page, value = TRUE)
  expect_length(line, 1L)
  ms <- as.numeric(sub("^const ONE_STAR_LIMIT_MS = ([0-9]+);.*$", "\\1", line))
  expect_equal(ms, CONFIG$read_one_star_target_s * 1000)
  expect_gte(CONFIG$read_speed_reps, READ_SPEED_MIN_REPS)
})
