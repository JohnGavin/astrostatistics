testthat::local_edition(3)

run_one_shard <- function(job, dirs, fetch = fake_fetch()) {
  process_shard(job, fetch, fake_positions(fake_ids()), dirs, row_group = 1000L,
                star_columns = c("time", "flux", "flux_err"))
}

test_that("shard_plan cuts sorted ids into runs of the size, with their ranges", {
  p <- shard_plan(c(30, 10, 20, 50, 40), 2)
  expect_equal(p$shard, 1:3)
  expect_equal(p$tic_min, c(10, 30, 50))
  expect_equal(p$tic_max, c(20, 40, 50))
  expect_equal(p$n_stars, c(2L, 2L, 1L))
  expect_error(shard_plan(1:3, 0), "shard_size")
  expect_error(shard_plan(c(1, 1), 1), "distinct")
  expect_error(shard_plan(c(1, NA), 1), "distinct")
  expect_error(shard_plan(numeric(), 1), "distinct")
})

test_that("make_shard_jobs covers every star exactly once; max_shards keeps the first ones", {
  jobs <- make_shard_jobs(fake_ids(), 25)
  expect_length(jobs, 3L)
  expect_setequal(unlist(lapply(jobs, `[[`, "tic_ids")), fake_ids())
  expect_false(anyDuplicated(unlist(lapply(jobs, `[[`, "tic_ids"))) > 0)
  # ranges do not overlap and ascend
  rng <- t(vapply(jobs, function(j) range(j$tic_ids), numeric(2)))
  expect_true(all(rng[-1, 1] > rng[-nrow(rng), 2]))
  expect_length(make_shard_jobs(fake_ids(), 25, max_shards = 2L), 2L)
  expect_equal(vapply(jobs, `[[`, integer(1), "shard"), 1:3)
})

test_that("one shard writes its four files in the hosted layout, with markers and a small result", {
  dirs <- shard_dirs(withr::local_tempdir())
  job <- make_shard_jobs(fake_ids(), 25)[[1]]
  r <- run_one_shard(job, dirs)
  for (f in c("cadences/shard-00001.parquet", "cadences_10min/shard-00001.parquet",
              "cadences_30min/shard-00001.parquet", "by_star/shard-00001.bin")) {
    expect_true(file.exists(file.path(dirs$stage, f)), info = f)
  }
  expect_equal(sort(r$files$layer), sort(names(SHARD_LAYERS)))
  expect_equal(r$files$bytes, as.numeric(file.size(file.path(dirs$stage, r$files$file))))
  expect_equal(unname(vapply(r$files$file, function(f) file_sha256(file.path(dirs$stage, f)), "")), r$files$sha256)
  expect_true(shard_is_done(dirs, 1L))
  expect_false(dir.exists(file.path(dirs$work, "shard-00001")))
  # the small tables: every star of the job once; failed and empty stars are in the tables
  expect_setequal(r$stars$tic_id, job$tic_ids)
  expect_equal(unique(r$stars$shard), 1L)
  expect_equal(r$summary$n_stars, 25L)
  expect_equal(r$summary$n_ok, sum(job$tic_ids %% 7 != 0))
  expect_equal(r$summary$n_usable, sum(job$tic_ids %% 7 != 0 & job$tic_ids %% 5 != 0))
  expect_equal(r$stars$search_status[r$stars$tic_id %% 7 == 0], rep("no_good_rows", sum(job$tic_ids %% 7 == 0)))
  # the cadences file holds exactly the usable stars' rows
  n_rows <- parquet_info(file.path(dirs$stage, "cadences/shard-00001.parquet"))$rows
  expect_equal(n_rows, sum(r$stars$cad_rows, na.rm = TRUE))
  expect_equal(r$summary$rows_kept, n_rows)
})

test_that("a finished shard is skipped on a rerun; a missing file or marker rebuilds it", {
  dirs <- shard_dirs(withr::local_tempdir())
  job <- make_shard_jobs(fake_ids(), 25)[[1]]
  cnt <- new.env()
  cnt$n <- 0L
  r1 <- run_one_shard(job, dirs, fake_fetch(cnt))
  expect_equal(cnt$n, 25L)
  r2 <- run_one_shard(job, dirs, fake_fetch(cnt))
  expect_equal(cnt$n, 25L) # no fetch
  expect_identical(r2, r1)
  # a lost stage file: the marker no longer holds, the shard is rebuilt
  unlink(file.path(dirs$stage, "by_star/shard-00001.bin"))
  expect_false(shard_is_done(dirs, 1L))
  run_one_shard(job, dirs, fake_fetch(cnt))
  expect_equal(cnt$n, 50L)
  expect_true(shard_is_done(dirs, 1L))
  # same bytes the second time (the build is deterministic)
  r3 <- shard_read_done(dirs, 1L)
  expect_equal(r3$files$sha256, r1$files$sha256)
})

test_that("a run killed inside a shard leaves no marker and no partial stage file; the rerun is clean", {
  dirs <- shard_dirs(withr::local_tempdir())
  job <- make_shard_jobs(fake_ids(), 25)[[1]]
  calls <- 0L
  dying <- function(tic) {
    calls <<- calls + 1L
    if (calls == 12L) stop("killed")
    fake_fetch()(tic)
  }
  expect_error(run_one_shard(job, dirs, dying), "killed")
  expect_false(shard_is_done(dirs, 1L))
  expect_length(list.files(dirs$stage, recursive = TRUE), 0L)
  expect_length(list.files(dirs$state), 0L)
  expect_false(dir.exists(file.path(dirs$work, "shard-00001")))
  r <- run_one_shard(job, dirs)
  expect_true(shard_is_done(dirs, 1L))
  expect_equal(r$summary$n_stars, 25L)
})

test_that("a shard with no usable row writes no data file and is still done", {
  dirs <- shard_dirs(withr::local_tempdir())
  # 1005, 1010, 1015: files with no row; 1035: divisible by 7, its download fails
  job <- list(shard = 9L, tic_ids = c(1005, 1010, 1015, 1035))
  r <- run_one_shard(job, dirs)
  expect_equal(nrow(r$files), 0L)
  expect_length(list.files(dirs$stage, recursive = TRUE), 0L)
  expect_true(shard_is_done(dirs, 9L))
  expect_equal(r$summary$n_usable, 0L)
  expect_true(all(is.na(r$stars$cad_rows)))
})

test_that("the detector's tables combine the shards and the integrity check catches a missing star", {
  dirs <- shard_dirs(withr::local_tempdir())
  jobs <- make_shard_jobs(fake_ids(), 25)
  res <- lapply(jobs, run_one_shard, dirs = dirs)
  tabs <- shard_bind(res)
  expect_true(check_shard_integrity(fake_ids(), tabs))
  expect_equal(nrow(tabs$stars), length(fake_ids()))
  tabs$stars <- tabs$stars[-1, ]
  expect_error(check_shard_integrity(fake_ids(), tabs), "exactly once")
  st <- shards_table(shard_bind(res))
  expect_equal(st$shard, 1:3)
  expect_true(all(c("bytes_cadences", "sha256_by_star") %in% names(st)))
  expect_equal(sum(st$n_stars), length(fake_ids()))
})

test_that("top-level files and read helpers: a star is read back from its shard by one range", {
  dirs <- shard_dirs(withr::local_tempdir())
  jobs <- make_shard_jobs(fake_ids(), 25)
  res <- lapply(jobs, run_one_shard, dirs = dirs)
  tabs <- shard_bind(res)
  # a "hosted" folder = the stage tree plus the top-level files
  top <- shard_write_top_level(tabs, dirs$final, "owner/repo", "ccd/x", 98, 25, 1000L, "A test detector.")
  expect_setequal(top$file, c("stars.parquet", "star_index.parquet", "manifest.parquet",
                              "quality_bits.parquet", "shards.parquet", "README.md"))
  file.copy(list.files(dirs$final, full.names = TRUE), dirs$stage)
  idx <- read_shard_index(dirs$stage)
  expect_equal(nrow(idx), length(fake_ids()))
  usable <- idx$tic_id[!is.na(idx$cad_rows)]
  for (tic in c(min(usable), usable[length(usable) %/% 2], max(usable))) {
    got <- read_shard_star(dirs$stage, tic, idx)
    want <- fake_fetch()(tic)$cadences
    expect_equal(got$time, want$time)
    expect_equal(got$flux, want$flux)
    expect_equal(nrow(got), idx$cad_rows[idx$tic_id == tic])
  }
  # the stars table works as an index too, and a star with no file is an error, not a guess
  expect_equal(nrow(read_shard_index(dirs$stage, "stars.parquet")), length(fake_ids()))
  expect_error(read_shard_star(dirs$stage, 1005, idx), "no per-star file")
  expect_error(read_shard_star(dirs$stage, 999999, idx), "not once")
  # the shard of a star from the ranges
  sh <- as.data.frame(nanoparquet::read_parquet(file.path(dirs$stage, "shards.parquet")))
  expect_equal(shard_of_star(sh, 1100), idx$shard[idx$tic_id == 1100])
  expect_true(is.na(shard_of_star(sh, 5)))
  # the card is clean and names the shard layout
  card <- readLines(file.path(dirs$final, "README.md"))
  expect_true(any(grepl("by_star/shard-", card, fixed = TRUE)))
  expect_false(any(is_private_text(card)))
})

test_that("the per-shard star file index equals what the single-file builder gives for the same rows", {
  dirs <- shard_dirs(withr::local_tempdir())
  r <- run_one_shard(make_shard_jobs(fake_ids(), 25)[[2]], dirs)
  blob <- file.path(dirs$stage, "by_star/shard-00002.bin")
  idx <- r$stars[!is.na(r$stars$cad_offset), c("tic_id", "cad_offset", "cad_bytes", "cad_rows")]
  expect_equal(max(idx$cad_offset + idx$cad_bytes), as.numeric(file.size(blob)))
  chk <- verify_star_blob(blob, idx, file.path(dirs$stage, "cadences/shard-00002.parquet"))
  expect_equal(chk$status, "PASS")
})
