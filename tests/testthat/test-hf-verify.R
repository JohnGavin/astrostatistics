testthat::local_edition(3)

staged <- function() {
  root <- withr::local_tempdir(.local_envir = parent.frame())
  s <- make_hf_stage(root)
  s$manifest <- read_hf_manifest(file.path(s$out, "MANIFEST.csv"))
  s
}

test_that("a hosted copy identical to the manifest passes", {
  s <- staged()
  r <- verify_hosted(s$out, s$manifest, s$out)
  expect_identical(r$status, "PASS")
  expect_true(all(r$table$state == "PASS"))
  expect_setequal(r$table$file, c(grep("parquet$", s$manifest$file, value = TRUE),
                                  "README.md", "MANIFEST.csv", STAR_BLOB_NAME,
                                  paste0(STAR_BLOB_NAME, " range, star ", c(1001, 2002))))
  expect_snapshot(print(r$table[order(r$table$file, method = "radix"), c("file", "state")], row.names = FALSE))
})

test_that("a wrong row count is a FAIL naming the file", {
  s <- staged()
  m <- s$manifest
  m$rows[m$file == "cadences.parquet"] <- 601
  r <- verify_hosted(s$out, m, s$out)
  expect_identical(r$status, "FAIL")
  bad <- r$table[r$table$state == "FAIL", ]
  expect_identical(bad$file, "cadences.parquet")
  expect_match(bad$detail, "rows 600, manifest 601")
  expect_snapshot(print(bad, row.names = FALSE)) # the exact wording of the failure
})

test_that("a change in ONE numeric column is caught even next to a huge column", {
  s <- staged()
  m <- s$manifest
  i <- which(m$file == "cadences.parquet")
  sums <- parse_col_sums(m$col_sums[i])
  expect_gt(sums[["tic_id"]], 1e5) # the large column that would hide a small change in a pooled sum
  sums[["flux"]] <- sums[["flux"]] + 5
  m$col_sums[i] <- format_col_sums(sums)
  r <- verify_hosted(s$out, m, s$out)
  expect_identical(r$status, "FAIL")
  expect_match(r$table$detail[r$table$file == "cadences.parquet"], "sum of flux")
})

test_that("a hosted file with other content fails; the row-group count is compared", {
  s <- staged()
  other <- withr::local_tempdir()
  file.copy(list.files(s$out, full.names = TRUE), other)
  cad <- as.data.frame(nanoparquet::read_parquet(file.path(other, "cadences.parquet")))
  cad$flux[1] <- cad$flux[1] + 100
  write_parquet_ordered(cad, file.path(other, "cadences.parquet"), "tic_id, time", 2048L)
  r <- verify_hosted(other, s$manifest, s$out)
  expect_identical(r$status, "FAIL")
  expect_match(r$table$detail[r$table$file == "cadences.parquet"], "sum of flux")
  m <- s$manifest
  m$row_groups[m$file == "stars.parquet"] <- 7
  r2 <- verify_hosted(s$out, m, s$out)
  expect_match(r2$table$detail[r2$table$file == "stars.parquet"], "row groups 1, manifest 7")
})

test_that("an unreachable base is INDETERMINATE, not FAIL and not PASS", {
  s <- staged()
  r <- verify_hosted(file.path(withr::local_tempdir(), "no", "such", "place"), s$manifest, s$out)
  expect_identical(r$status, "INDETERMINATE")
  expect_false(any(r$table$state == "PASS"))
  # an empty manifest cannot certify anything either
  empty <- verify_hosted(s$out, s$manifest[0, ], s$out)
  expect_identical(empty$status, "INDETERMINATE")
})

test_that("a mismatch outranks an unreachable file", {
  s <- staged()
  other <- withr::local_tempdir()
  file.copy(file.path(s$out, c("stars.parquet", "README.md", "MANIFEST.csv")), other)
  m <- s$manifest
  m$rows[m$file == "stars.parquet"] <- 99
  r <- verify_hosted(other, m, s$out) # the other parquet files are absent here
  expect_identical(r$status, "FAIL")
  expect_true("INDETERMINATE" %in% r$table$state)
  expect_snapshot(print(table(r$table$state)))
})

test_that("hosted README text must match the staged one", {
  s <- staged()
  other <- withr::local_tempdir()
  file.copy(list.files(s$out, full.names = TRUE), other)
  writeLines("changed", file.path(other, "README.md"))
  r <- verify_hosted(other, s$manifest, s$out)
  expect_identical(r$status, "FAIL")
  expect_identical(r$table$file[r$table$state == "FAIL"], "README.md")
})

test_that("read errors are classified as unreachable only for network-like messages", {
  expect_true(hf_error_is_unreachable("HTTP Error: Unable to connect to URL (404 Not Found)"))
  expect_true(hf_error_is_unreachable("IO Error: Could not resolve host"))
  expect_true(hf_error_is_unreachable("IO Error: No files found that match the pattern"))
  expect_false(hf_error_is_unreachable("Invalid Input Error: Invalid magic number in parquet file"))
})

test_that("time_hosted_reads reads stars and one star's cadences", {
  s <- staged()
  t <- time_hosted_reads(s$out)
  expect_identical(t$step, c("hf_read:stars", "hf_read:one_star_full", "hf_read:one_star_10min"))
  expect_equal(t$n[1], 3)
  expect_equal(t$n[2], 300) # median-position star 2002 has 300 cadences
  expect_gt(t$n[3], 0)
  expect_lt(t$n[3], t$n[2])
  expect_true(all(t$seconds >= 0))
  expect_equal(t$tic_id[2:3], c(2002, 2002))
  expect_snapshot(names(t)) # schema drift
})

test_that("time_hosted_reads with blob = TRUE adds the per-star reads, with the same rows", {
  s <- staged()
  t <- time_hosted_reads(s$out, blob = TRUE, bin_minutes = 10)
  expect_identical(t$step, c("hf_read:stars", "hf_read:one_star_full", "hf_read:one_star_10min",
                             "hf_read:one_star_blob", "hf_read:one_star_10min_blob"))
  expect_equal(t$n[4], t$n[2]) # the same star, the same rows as the parquet query
  expect_equal(t$n[5], t$n[3]) # binned client-side: as many bins as the hosted 10-minute file
  expect_true(all(t$seconds >= 0))
  expect_identical(t$tic_id[4:5], t$tic_id[2:3])
})

run_verify <- function(args, env = character(), wd = project_root) {
  processx::run(file.path(R.home("bin"), "Rscript"),
                c("--vanilla", file.path(project_root, "scripts", "verify_hf.R"), args),
                wd = wd, env = c("current", ASTRO_VERIFY_NOLOG = "1", env),
                error_on_status = FALSE)
}

test_that("verify_hf.R exits 0 on PASS, 1 on a mismatch, 3 when unreachable", {
  s <- staged()
  ok <- run_verify(c(s$out, s$out))
  expect_identical(ok$status, 0L)
  expect_match(ok$stdout, "STATUS: PASS")
  # tampered expected manifest -> 1
  m <- utils::read.csv(file.path(s$out, "MANIFEST.csv"), stringsAsFactors = FALSE,
                       colClasses = "character")
  m$rows[m$file == "stars.parquet"] <- "4"
  tampered <- withr::local_tempdir()
  file.copy(list.files(s$out, full.names = TRUE), tampered)
  utils::write.csv(m, file.path(tampered, "MANIFEST.csv"), row.names = FALSE,
                   quote = FALSE, na = "")
  bad <- run_verify(c(s$out, tampered))
  expect_identical(bad$status, 1L)
  expect_match(bad$stdout, "STATUS: FAIL")
  # nothing at the base -> 3, distinct from 1
  gone <- run_verify(c(file.path(withr::local_tempdir(), "missing"), s$out))
  expect_identical(gone$status, 3L)
  expect_match(gone$stdout, "STATUS: INDETERMINATE")
  # too many arguments is a usage error (2), with its own message
  usage <- run_verify(c("a", "b", "c", "d"))
  expect_identical(usage$status, 2L)
  expect_snapshot(cat(usage$stderr))
})

test_that("verify_hf.R gives the same answer from any working directory", {
  s <- staged()
  elsewhere <- withr::local_tempdir()
  ok <- run_verify(c(s$out, s$out), wd = elsewhere)
  expect_identical(ok$status, 0L)
  expect_match(ok$stdout, "STATUS: PASS")
  # relative arguments are relative to the caller's directory, not the project
  rel <- run_verify(c("stage", "stage"), wd = dirname(s$out))
  expect_identical(rel$status, 0L)
  expect_match(rel$stdout, "STATUS: PASS")
})

test_that("verify_hf.R with no manifest exits 3 (not 1) and says why", {
  elsewhere <- withr::local_tempdir()
  empty <- withr::local_tempdir()
  r <- run_verify(c(empty, empty), wd = elsewhere)
  expect_identical(r$status, 3L)
  expect_match(r$stderr, "MANIFEST.csv")
  expect_no_match(r$stderr, "argument is of length zero")
})

# ---- hf_object_size content-length handling (issue 12) ------------------------
test_that("hf_object_size reads a content-length and errors clearly without a usable one", {
  fake <- function(headers, status = 200L) function(url, range = NULL, head = FALSE) {
    list(status = status, headers = headers, body = raw())
  }
  local_override("hf_http", fake(c("content-length" = "12345")))
  expect_identical(hf_object_size("https://example.org/x"), 12345)
  local_override("hf_http", fake(c("content-length" = "not-a-number")))
  expect_error(hf_object_size("https://example.org/x"), "no content-length")
  local_override("hf_http", fake(c("content-type" = "text/plain")))
  expect_error(hf_object_size("https://example.org/x"), "no content-length")
  local_override("hf_http", fake(c("content-length" = "1"), status = 404L))
  expect_error(hf_object_size("https://example.org/x"), "HTTP 404")
})

# ---- run log: stage and verify must not collide (issue 11) --------------------
# A scratch copy of the project, so the scripts append to a scratch run log.
scratch_project <- function() {
  root <- withr::local_tempdir(.local_envir = parent.frame())
  file.copy(file.path(project_root, "config.R"), root)
  file.copy(file.path(project_root, "R"), root, recursive = TRUE)
  dir.create(file.path(root, "scripts"))
  file.copy(file.path(project_root, "scripts", c("stage_hf.R", "verify_hf.R")),
            file.path(root, "scripts"))
  root
}
run_script <- function(root, script, args) {
  processx::run(file.path(R.home("bin"), "Rscript"),
                c("--vanilla", file.path(root, "scripts", script), args),
                wd = root, env = c("current", ASTRO_VERIFY_NOLOG = ""),
                error_on_status = FALSE)
}
read_scratch_log <- function(root) {
  utils::read.csv(file.path(root, "plans", "run_log.csv"), stringsAsFactors = FALSE)
}

test_that("verify after stage with the same run label still exits 0", {
  root <- scratch_project()
  input <- file.path(root, "in")
  make_hf_input(input)
  out <- file.path(root, "stage")
  st <- run_script(root, "stage_hf.R", c(input, out, "same-label"))
  expect_identical(st$status, 0L, info = st$stderr)
  ve <- run_script(root, "verify_hf.R", c(out, out, "same-label"))
  expect_identical(ve$status, 0L, info = ve$stderr)
  expect_match(ve$stdout, "STATUS: PASS")
  log <- read_scratch_log(root)
  expect_identical(sort(unique(log$stage)),
                   sort(c(HF_STAGE_LOG_STAGE, HF_VERIFY_LOG_STAGE)))
  expect_false(identical(HF_STAGE_LOG_STAGE, HF_VERIFY_LOG_STAGE))
})

test_that("a run-log write failure after a PASS exits 3, never the FAIL code 1", {
  root <- scratch_project()
  s <- make_hf_stage(withr::local_tempdir())
  first <- run_script(root, "verify_hf.R", c(s$out, s$out, "dup"))
  expect_identical(first$status, 0L, info = first$stderr)
  # the same label again: append_run_log refuses; the PASS is still reported
  again <- run_script(root, "verify_hf.R", c(s$out, s$out, "dup"))
  expect_identical(again$status, 3L)
  expect_match(again$stdout, "STATUS: PASS")
  expect_match(again$stderr, "INDETERMINATE: .*run log")
  # first run's rows only: stars, two parquet queries, two per-star reads
  expect_identical(sum(read_scratch_log(root)$run == "dup"), 5L)
  expect_true(all(c("hf_read:one_star_blob", "hf_read:one_star_10min_blob") %in%
                    read_scratch_log(root)$step))
})

# ---- cadences_by_star.bin ----------------------------------------------------

blob_state <- function(r) r$table[grepl("^cadences_by_star", r$table$file), c("file", "state")]

test_that("the per-star file is checked: size from the manifest, up to three stars by byte range", {
  s <- staged()
  r <- verify_hosted(s$out, s$manifest, s$out)
  b <- blob_state(r)
  expect_true(all(b$state == "PASS"))
  # the tiny fixture has 2 stars with a range, so both are read
  expect_identical(b$file, c("cadences_by_star.bin", "cadences_by_star.bin range, star 1001",
                             "cadences_by_star.bin range, star 2002"))
  expect_snapshot(print(b, row.names = FALSE))
})

test_that("stars are picked first, middle and last by cad_offset, skipping stars with no range", {
  idx <- data.frame(tic_id = c(5, 4, 3, 2, 1, 9), cad_offset = c(40, 30, 20, 10, 0, NA),
                    cad_bytes = 10, cad_rows = 1)
  expect_identical(pick_blob_stars(idx)$tic_id, c(1, 3, 5))
  expect_identical(nrow(pick_blob_stars(idx[idx$tic_id == 9, ])), 0L)
  expect_identical(pick_blob_stars(idx[1:2, ])$tic_id, c(4, 5))
})

test_that("a wrong offset is a FAIL; a valid range for another star is a FAIL too (falsification)", {
  s <- staged()
  idx <- as.data.frame(nanoparquet::read_parquet(file.path(s$out, "stars.parquet")))
  a <- idx[idx$tic_id == 1001, ]
  b <- idx[idx$tic_id == 2002, ]
  expect_identical(check_blob_star(s$out, a)$state, "PASS") # the control: the right range passes
  shifted <- a
  shifted$cad_offset <- shifted$cad_offset + 7
  wrong <- check_blob_star(s$out, shifted)
  expect_identical(wrong$state, "FAIL")
  expect_match(wrong$detail, "not a parquet file")
  # the other star's bytes are a valid parquet file with the same row count: rows must still differ
  other <- a
  other[c("cad_offset", "cad_bytes", "cad_rows")] <- b[c("cad_offset", "cad_bytes", "cad_rows")]
  swapped <- check_blob_star(s$out, other)
  expect_identical(swapped$state, "FAIL")
  expect_match(swapped$detail, "differ from hosted cadences.parquet")
  # a wrong row count in the index
  rows <- a
  rows$cad_rows <- rows$cad_rows + 1
  off_by_one <- check_blob_star(s$out, rows)
  expect_match(off_by_one$detail, "range holds 300 rows, cad_rows is 301")
  expect_snapshot(print(data.frame(case = c("offset+7", "other star", "cad_rows+1"),
                                   state = c(wrong$state, swapped$state, off_by_one$state))))
})

test_that("a hosted size that differs from the manifest is a FAIL; a missing file is INDETERMINATE", {
  s <- staged()
  m <- s$manifest
  m$bytes[m$file == STAR_BLOB_NAME] <- m$bytes[m$file == STAR_BLOB_NAME] + 1
  r <- verify_hosted(s$out, m, s$out)
  expect_identical(r$status, "FAIL")
  expect_match(r$table$detail[r$table$file == STAR_BLOB_NAME], "hosted \\d+ bytes, manifest \\d+")
  # truncated hosted copy
  other <- withr::local_tempdir()
  file.copy(list.files(s$out, full.names = TRUE), other)
  full <- readBin(file.path(other, STAR_BLOB_NAME), "raw", n = 1e6)
  writeBin(full[seq_len(length(full) - 5L)], file.path(other, STAR_BLOB_NAME))
  r2 <- verify_hosted(other, s$manifest, s$out)
  expect_identical(r2$status, "FAIL")
  expect_identical(r2$table$state[r2$table$file == STAR_BLOB_NAME], "FAIL")
  # absent: nothing can be said, so INDETERMINATE and never FAIL
  unlink(file.path(other, STAR_BLOB_NAME))
  r3 <- verify_hosted(other, s$manifest, s$out)
  expect_identical(r3$table$state[r3$table$file == STAR_BLOB_NAME], "INDETERMINATE")
  expect_false("FAIL" %in% r3$table$state[grepl("^cadences_by_star", r3$table$file)])
})

test_that("transport helpers: the hf:// address, redirect headers and a local range", {
  expect_identical(hf_object_url("hf://datasets/o/n", "a.bin"),
                   "https://huggingface.co/datasets/o/n/resolve/main/a.bin")
  expect_identical(hf_object_url("/tmp/x/", "a.bin"), "/tmp/x/a.bin")
  # a folder of the repo: the revision goes after the repo id, before the folder
  expect_identical(hf_object_url("hf://datasets/o/n/ccd/s1-5k", "a.bin"),
                   "https://huggingface.co/datasets/o/n/resolve/main/ccd/s1-5k/a.bin")
  expect_identical(hf_object_url("hf://datasets/o/n/ccd/s1-5k/", "a.bin"),
                   "https://huggingface.co/datasets/o/n/resolve/main/ccd/s1-5k/a.bin")
  raw <- charToRaw(paste0("HTTP/2 302 \r\nlocation: https://cdn.example.test/x\r\ncontent-length: 0\r\n\r\n",
                          "HTTP/2 206 \r\nContent-Length: 97657\r\ncontent-range: bytes 0-97656/80988209\r\n\r\n"))
  h <- hf_final_headers(raw)
  expect_identical(h[["content-length"]], "97657") # the last hop, not the redirect
  expect_false("location" %in% names(h))
  s <- staged()
  r <- hf_object_range(file.path(s$out, STAR_BLOB_NAME), 0, 4)
  expect_identical(r$status, 206L)
  expect_identical(r$bytes, charToRaw("PAR1"))
  expect_error(hf_object_range(file.path(s$out, "nope.bin"), 0, 4), "No such file")
})

test_that("the HTTP path reads size by HEAD and a star by one Range request (local server)", {
  skip_if(!nzchar(Sys.which("python3")), "python3 is not available")
  s <- staged()
  port <- sample(41000:59000, 1)
  log <- withr::local_tempfile()
  srv <- processx::process$new("python3", c("-I", file.path(project_root, "scripts", "range_server.py"),
                                            s$out, as.character(port), log), stderr = "|")
  withr::defer(srv$kill())
  base <- sprintf("http://127.0.0.1:%d", port)
  up <- FALSE
  for (i in 1:50) {
    up <- !inherits(try(hf_http(paste0(base, "/README.md"), head = TRUE), silent = TRUE), "try-error")
    if (up) break
    Sys.sleep(0.1)
  }
  skip_if(!up, "the local range server did not start")
  m <- s$manifest
  expect_equal(hf_object_size(hf_object_url(base, STAR_BLOB_NAME)), m$bytes[m$file == STAR_BLOB_NAME])
  r <- verify_hosted(base, m, s$out)
  expect_true(all(blob_state(r)$state == "PASS"))
  # exactly one ranged GET per star, and a HEAD for the size
  entries <- strsplit(readLines(log), "\t")
  ranged <- Filter(function(e) e[2] == paste0("/", STAR_BLOB_NAME) && e[1] == "GET", entries)
  expect_length(ranged, 2L)
  expect_true(all(vapply(ranged, function(e) grepl("^bytes=[0-9]+-[0-9]+$", e[3]) && e[4] == "206", logical(1))))
  expect_true(any(vapply(entries, function(e) e[1] == "HEAD" && e[2] == paste0("/", STAR_BLOB_NAME), logical(1))))
  # a 404 from the server says nothing about the data: INDETERMINATE
  unlink(file.path(s$out, STAR_BLOB_NAME))
  r2 <- verify_hosted(base, m, s$out)
  expect_identical(r2$table$state[r2$table$file == STAR_BLOB_NAME], "INDETERMINATE")
  # nobody listening: a network error is INDETERMINATE, never FAIL
  srv$kill()
  srv$wait()
  r3 <- verify_hosted(base, m, s$out)
  expect_identical(r3$status, "INDETERMINATE")
  expect_false("FAIL" %in% r3$table$state)
})

test_that("verify_hf.R exits 1 on a tampered per-star file and 3 when it is missing", {
  s <- staged()
  other <- withr::local_tempdir()
  file.copy(list.files(s$out, full.names = TRUE), other)
  blob <- file.path(other, STAR_BLOB_NAME)
  raw <- readBin(blob, "raw", n = 1e6)
  raw[20] <- as.raw(bitwXor(as.integer(raw[20]), 255L)) # one byte inside the first star
  writeBin(raw, blob)
  bad <- run_verify(c(other, s$out))
  expect_identical(bad$status, 1L)
  expect_match(bad$stdout, "cadences_by_star.bin")
  unlink(blob)
  gone <- run_verify(c(other, s$out))
  expect_identical(gone$status, 3L)
  expect_match(gone$stdout, "STATUS: INDETERMINATE")
})
