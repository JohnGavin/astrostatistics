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
                                  "README.md", "MANIFEST.csv"))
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
