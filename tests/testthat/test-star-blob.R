testthat::local_edition(3)

# Five stars of very different sizes (1 row up to 2,065), written in shuffled
# order, so "first" and "last" are by tic_id, not by position in the file.
make_blob_cadences <- function(dir) {
  sizes <- c("5005" = 50L, "1001" = 1L, "4004" = 2065L, "2002" = 300L, "3003" = 7L)
  one <- function(id, n) {
    withr::with_seed(as.integer(id), data.frame(
      tic_id = as.numeric(id), time = 3988.5 + sort(stats::runif(n)) * 27,
      flux = 1000 + stats::rnorm(n), flux_err = stats::runif(n, 0.5, 1.5), quality = 0L))
  }
  cad <- do.call(rbind, Map(one, names(sizes), sizes))
  cad <- cad[sample.int(nrow(cad)), ]
  path <- file.path(dir, "cadences.parquet")
  nanoparquet::write_parquet(cad, path)
  list(path = path, cad = cad, ids = sort(as.numeric(names(sizes))))
}

make_blob <- function(frame = parent.frame()) {
  dir <- withr::local_tempdir(.local_envir = frame)
  src <- make_blob_cadences(dir)
  blob <- file.path(dir, STAR_BLOB_NAME)
  index <- build_star_blob(src$path, blob, batch = 2L) # batches of 2 force three batches
  c(src, list(blob = blob, index = index, dir = dir))
}

test_that("every star's byte range decodes to exactly its source rows, first and last included", {
  b <- make_blob()
  expect_identical(b$index$tic_id, b$ids) # ascending, one row per star
  expect_identical(b$index$cad_rows, as.numeric(table(b$cad$tic_id)[as.character(b$ids)]))
  for (id in c(min(b$ids), 3003, max(b$ids), b$ids)) {
    ix <- b$index[b$index$tic_id == id, ]
    got <- decode_star_bytes(read_star_bytes(b$blob, ix$cad_offset, ix$cad_bytes))
    want <- b$cad[b$cad$tic_id == id, STAR_BLOB_COLUMNS]
    want <- want[order(want$time), ]
    rownames(want) <- NULL
    expect_identical(as.list(got), as.list(want), info = id)
  }
  # laid end to end, and the blob is exactly the sum of the stars
  expect_identical(b$index$cad_offset[1], 0)
  expect_identical(b$index$cad_offset[-1], utils::head(b$index$cad_offset + b$index$cad_bytes, -1L))
  expect_identical(as.numeric(file.size(b$blob)), sum(b$index$cad_bytes))
  v <- verify_star_blob(b$blob, b$index, b$path, batch = 2L)
  expect_identical(v$status, "PASS")
  expect_identical(v$n_rows, as.numeric(nrow(b$cad)))
  expect_snapshot(print(names(b$index)))
  expect_snapshot(print(STAR_BLOB_COLUMNS))
})

test_that("the verifier fails when an offset, a length, a count or a byte is wrong", {
  b <- make_blob()
  failing <- function(index = b$index, blob = b$blob) {
    verify_star_blob(blob, index, b$path, batch = 2L)
  }
  expect_identical(failing()$status, "PASS") # the control: red must be reachable
  # offset moved by one byte: the star's file no longer starts with PAR1
  i <- which(b$index$tic_id == 2002)
  moved <- b$index
  moved$cad_offset[i] <- moved$cad_offset[i] + 1
  r <- failing(moved)
  expect_identical(r$status, "FAIL")
  expect_true(2002 %in% r$bad$tic_id)
  expect_match(paste(r$bad$reason[r$bad$tic_id == 2002], collapse = " | "), "cannot read it")
  # length too short, count wrong, star missing from the index
  short <- b$index
  short$cad_bytes[i] <- short$cad_bytes[i] - 1
  expect_identical(failing(short)$status, "FAIL")
  count <- b$index
  count$cad_rows[i] <- count$cad_rows[i] + 1
  r_count <- failing(count)
  expect_identical(r_count$status, "FAIL")
  expect_match(r_count$bad$reason, "cad_rows")
  expect_identical(failing(b$index[-1, ])$status, "FAIL")
  # one flipped byte inside a star's data (the blob is a copy, the original stays)
  copy <- file.path(b$dir, "copy.bin")
  file.copy(b$blob, copy)
  ix <- b$index[b$index$tic_id == 4004, ]
  old <- read_star_bytes(copy, ix$cad_offset + 60, 1)
  con <- file(copy, "r+b")
  seek(con, ix$cad_offset + 60, rw = "write")
  writeBin(as.raw(bitwXor(as.integer(old), 0xFFL)), con)
  close(con)
  expect_false(identical(read_star_bytes(copy, ix$cad_offset + 60, 1), old))
  expect_identical(failing(blob = copy)$status, "FAIL")
  expect_identical(failing()$status, "PASS") # restored
  # the moved offset breaks its own star and the star that now starts in the wrong place
  expect_snapshot(print(sort(unique(r$bad$tic_id))))
})

test_that("bad columns, a missing file and an empty source are refused with a reason", {
  d <- withr::local_tempdir()
  src <- make_blob_cadences(d)
  expect_error(build_star_blob(file.path(d, "nope.parquet"), file.path(d, "x.bin")), "No cadences file")
  expect_error(build_star_blob(src$path, file.path(d, "x.bin"), columns = "tic_id"), "Cannot build")
  expect_error(build_star_blob(src$path, file.path(d, "x.bin"), columns = c("time", "nope")), "Cannot build")
  expect_error(build_star_blob(src$path, file.path(d, "x.bin"), columns = character()), "Cannot build")
  empty <- file.path(d, "empty.parquet")
  write_parquet_ordered(src$cad[0, ], empty, row_group_size = 2048L)
  expect_error(build_star_blob(empty, file.path(d, "x.bin")), "no star")
  expect_error(decode_star_bytes(as.raw(1:20)), "not one parquet file")
  expect_error(read_star_bytes(file.path(d, "x.bin"), NA_real_, NA_real_), "NA")
})

test_that("each star's file is really zstd-compressed (the nanoparquet default is not)", {
  d <- withr::local_tempdir()
  n <- 5000L
  cad <- data.frame(tic_id = 7, time = seq_len(n) / 100, flux = rep(c(1000, 1001), length.out = n),
                    flux_err = 1, quality = 0L)
  nanoparquet::write_parquet(cad, file.path(d, "c.parquet"))
  ix <- build_star_blob(file.path(d, "c.parquet"), file.path(d, "b.bin"))
  expect_lt(ix$cad_bytes, 0.5 * n * length(STAR_BLOB_COLUMNS) * 8) # time is incompressible; flux and flux_err are not
  # the same star with the compression level left at the nanoparquet default is not smaller
  plain <- length(nanoparquet::write_parquet(cad[STAR_BLOB_COLUMNS], ":raw:", compression = "zstd"))
  expect_lt(ix$cad_bytes, plain)
})

test_that("add_star_index puts the byte range on the stars table, NA where a star has no rows", {
  b <- make_blob()
  stars <- data.frame(tic_id = c(3003, 9999, 1001), tessmag = c(10, 11, 12))
  s <- add_star_index(stars, b$index)
  expect_identical(names(s), c("tic_id", "tessmag", "cad_offset", "cad_bytes", "cad_rows"))
  expect_true(all(is.na(s[2, c("cad_offset", "cad_bytes", "cad_rows")])))
  expect_identical(s$cad_rows[c(1, 3)], c(7, 1))
  expect_identical(s$tessmag, stars$tessmag)
})

test_that("write_star_files writes the same bytes the range request returns", {
  b <- make_blob()
  out <- write_star_files(b$blob, b$index, file.path(b$dir, "perstar"), c(1001, 4004))
  expect_identical(basename(out), c("1001.parquet", "4004.parquet"))
  ix <- b$index[b$index$tic_id == 4004, ]
  expect_identical(readBin(out[2], "raw", file.size(out[2])),
                   read_star_bytes(b$blob, ix$cad_offset, ix$cad_bytes))
  expect_error(write_star_files(b$blob, b$index, file.path(b$dir, "p"), 12345), "not in the index")
})

test_that("scripts/verify_star_blob.R exits 0 pass, 1 fail, 2 usage, 3 indeterminate", {
  b <- make_blob()
  stage <- file.path(b$dir, "stage")
  dir.create(stage)
  file.copy(b$blob, file.path(stage, STAR_BLOB_NAME))
  stars <- add_star_index(data.frame(tic_id = c(b$ids, 6006)), b$index)
  nanoparquet::write_parquet(stars, file.path(stage, "stars.parquet"))
  script <- file.path(project_root, "scripts", "verify_star_blob.R")
  run <- function(args) {
    processx::run(file.path(R.home("bin"), "Rscript"), c("--vanilla", script, args),
                  error_on_status = FALSE)
  }
  ok <- run(c(stage, b$path))
  expect_identical(ok$status, 0L)
  expect_match(ok$stdout, "PASS: 5 stars")
  bad <- stars
  bad$cad_offset[2] <- bad$cad_offset[2] + 3
  nanoparquet::write_parquet(bad, file.path(stage, "stars.parquet"))
  fail <- run(c(stage, b$path))
  expect_identical(fail$status, 1L)
  expect_match(fail$stdout, "FAIL")
  expect_identical(run(character())$status, 2L)
  expect_identical(run(c(stage, b$path, "extra"))$status, 2L)
  expect_identical(run(c(file.path(b$dir, "nowhere"), b$path))$status, 3L)
  expect_snapshot(cat(sub("[0-9]+", "N", strsplit(fail$stdout, "\n")[[1]][1])))
  expect_snapshot(cat(sub("[0-9,]+ rows", "N rows", sub("[0-9]+ stars", "N stars", ok$stdout))))
})
