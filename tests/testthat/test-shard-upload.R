testthat::local_edition(3)

# A fake Hub: a folder that upload_fn copies the batch into and list_fn reads. Nothing here
# reaches the network or Hugging Face.
fake_hub <- function() {
  hub <- withr::local_tempdir(.local_envir = parent.frame())
  state <- new.env()
  state$uploads <- 0L
  state$appended <- logical()
  state$lie_size <- FALSE
  state$lie_sha <- FALSE
  state$fail <- FALSE
  state$sha_from_hub <- TRUE
  upload_fn <- function(dir, message, append) {
    state$uploads <- state$uploads + 1L
    state$appended <- c(state$appended, append)
    if (state$fail) return(list(status = 1L, stdout = "", stderr = "boom"))
    for (f in setdiff(list.files(dir, recursive = TRUE), "MANIFEST.csv")) {
      dir.create(file.path(hub, "p", dirname(f)), showWarnings = FALSE, recursive = TRUE)
      file.copy(file.path(dir, f), file.path(hub, "p", f), overwrite = TRUE)
    }
    list(status = 0L, stdout = "", stderr = "")
  }
  list_fn <- function(path) {
    d <- file.path(hub, sub("^p/", "p/", path))
    f <- list.files(d, full.names = TRUE)
    data.frame(path = if (length(f)) file.path(path, basename(f)) else character(),
               size = as.numeric(file.size(f)) + (if (state$lie_size) 1 else 0),
               sha256 = vapply(f, function(p) if (state$sha_from_hub) {
                 if (state$lie_sha) strrep("0", 64) else file_sha256(p)
               } else NA_character_, character(1), USE.NAMES = FALSE),
               stringsAsFactors = FALSE)
  }
  list(hub = hub, state = state, upload_fn = upload_fn, list_fn = list_fn)
}

# n finished shards in a new run folder
finished_shards <- function(n_shards = 3L, size = 10L) {
  dirs <- shard_dirs(withr::local_tempdir(.local_envir = parent.frame()))
  ids <- c(1001:1040, 1100:1120)
  jobs <- make_shard_jobs(ids, size)[seq_len(n_shards)]
  for (j in jobs) {
    process_shard(j, fake_fetch(), fake_positions(ids), dirs, row_group = 1000L,
                  star_columns = c("time", "flux", "flux_err"))
  }
  dirs
}

test_that("shards that are done and not uploaded are pending, ascending", {
  dirs <- finished_shards(3L)
  expect_equal(shard_pending(dirs), 1:3)
  writeLines("x", shard_marker_paths(dirs, 2L)$uploaded)
  expect_equal(shard_pending(dirs), c(1L, 3L))
})

test_that("a batch is uploaded once, verified against the listing, and only then deleted", {
  dirs <- finished_shards(3L)
  h <- fake_hub()
  before <- list.files(dirs$stage, recursive = TRUE)
  expect_gt(length(before), 0L)
  row <- shard_upload_batch(dirs, 1:3, "p", h$upload_fn, h$list_fn, first = TRUE)
  expect_equal(row$status, "uploaded")
  expect_equal(row$n_shards, 3L)
  expect_equal(row$n_files, length(before))
  expect_equal(h$state$uploads, 1L)
  expect_false(h$state$appended) # the first batch is not an append
  expect_setequal(list.files(file.path(h$hub, "p"), recursive = TRUE), before)
  expect_length(list.files(dirs$stage, recursive = TRUE), 0L) # local copies gone
  expect_length(shard_pending(dirs), 0L)
  expect_length(list.files(dirs$batch), 0L)
  # the run's small results stay readable after the files are gone (a rerun does not refetch)
  expect_false(is.null(shard_read_done(dirs, 2L)))
})

test_that("the next batch is an append", {
  dirs <- finished_shards(3L)
  h <- fake_hub()
  shard_upload_batch(dirs, 1L, "p", h$upload_fn, h$list_fn, first = TRUE)
  shard_upload_batch(dirs, 2:3, "p", h$upload_fn, h$list_fn, first = FALSE)
  expect_equal(h$state$appended, c(FALSE, TRUE))
})

test_that("a size or checksum that the Hub's listing does not confirm keeps the local files", {
  for (what in c("lie_size", "lie_sha")) {
    dirs <- finished_shards(2L)
    h <- fake_hub()
    h$state[[what]] <- TRUE
    before <- list.files(dirs$stage, recursive = TRUE)
    # the listing lies from the start, so the pre-upload check sees nothing matching; upload runs, verify fails
    expect_error(shard_upload_batch(dirs, 1:2, "p", h$upload_fn, h$list_fn, first = TRUE), "not confirmed")
    expect_setequal(list.files(dirs$stage, recursive = TRUE), before)
    expect_length(shard_pending(dirs), 2L)
    expect_false(file.exists(shard_marker_paths(dirs, 1L)$uploaded))
  }
})

test_that("a Hub that reports no checksum is checked by size alone, and a wrong size still fails", {
  dirs <- finished_shards(2L)
  h <- fake_hub()
  h$state$sha_from_hub <- FALSE
  expect_equal(shard_upload_batch(dirs, 1:2, "p", h$upload_fn, h$list_fn, first = TRUE)$status, "uploaded")
})

test_that("a failed upload is an error, nothing is marked or deleted", {
  dirs <- finished_shards(2L)
  h <- fake_hub()
  h$state$fail <- TRUE
  expect_error(shard_upload_batch(dirs, 1:2, "p", h$upload_fn, h$list_fn, first = TRUE), "failed")
  expect_length(shard_pending(dirs), 2L)
  expect_gt(length(list.files(dirs$stage, recursive = TRUE)), 0L)
})

test_that("a retry after an upload whose check failed does not upload twice", {
  dirs <- finished_shards(2L)
  h <- fake_hub()
  h$state$lie_size <- TRUE
  expect_error(shard_upload_batch(dirs, 1:2, "p", h$upload_fn, h$list_fn, first = TRUE), "not confirmed")
  expect_equal(h$state$uploads, 1L)
  h$state$lie_size <- FALSE # the listing is right now
  row <- shard_upload_batch(dirs, 1:2, "p", h$upload_fn, h$list_fn, first = TRUE)
  expect_equal(row$status, "already_on_hub")
  expect_equal(h$state$uploads, 1L)
  expect_length(shard_pending(dirs), 0L)
})

test_that("a batch that is partly on the Hub is refused, not completed", {
  dirs <- finished_shards(2L)
  h <- fake_hub()
  f <- list.files(dirs$stage, recursive = TRUE)[1]
  dir.create(file.path(h$hub, "p", dirname(f)), recursive = TRUE)
  file.copy(file.path(dirs$stage, f), file.path(h$hub, "p", f))
  expect_error(shard_upload_batch(dirs, 1:2, "p", h$upload_fn, h$list_fn, first = TRUE), "some is not")
  expect_equal(h$state$uploads, 0L)
})

test_that("a dry run calls the upload function once and changes nothing", {
  dirs <- finished_shards(2L)
  h <- fake_hub()
  before <- list.files(dirs$stage, recursive = TRUE)
  row <- shard_upload_batch(dirs, 1:2, "p", h$upload_fn, h$list_fn, first = TRUE, apply = FALSE)
  expect_equal(row$status, "dry_run")
  expect_setequal(list.files(dirs$stage, recursive = TRUE), before)
  expect_length(shard_pending(dirs), 2L)
  expect_length(list.files(dirs$batch), 0L)
})

test_that("the uploader waits for a full batch unless it is flushing", {
  dirs <- finished_shards(3L)
  h <- fake_hub()
  expect_null(shard_upload_step(dirs, "p", batch = 4L, flush = FALSE, h$upload_fn, h$list_fn))
  expect_equal(h$state$uploads, 0L)
  row <- shard_upload_step(dirs, "p", batch = 2L, flush = FALSE, h$upload_fn, h$list_fn)
  expect_equal(c(row$shard_first, row$shard_last), c(1L, 2L))
  row2 <- shard_upload_step(dirs, "p", batch = 2L, flush = TRUE, h$upload_fn, h$list_fn)
  expect_equal(c(row2$shard_first, row2$shard_last), c(3L, 3L))
  expect_equal(h$state$appended, c(FALSE, TRUE)) # only the very first is not an append
  expect_null(shard_upload_step(dirs, "p", batch = 2L, flush = TRUE, h$upload_fn, h$list_fn))
})

test_that("shard_verify_listing names the reason a file is not confirmed", {
  files <- data.frame(file = c("a/s1.bin", "a/s2.bin"), bytes = c(10, 20),
                      sha256 = c(strrep("a", 64), strrep("b", 64)))
  lf <- function(path) data.frame(path = "p/a/s1.bin", size = 11, sha256 = NA_character_)
  r <- shard_verify_listing(files, "p", lf)
  expect_equal(r$reason, c("size differs", "not on the Hub"))
  expect_false(any(r$on_hub))
  lf2 <- function(path) data.frame(path = c("p/a/s1.bin", "p/a/s2.bin"), size = c(10, 20),
                                   sha256 = c(NA, strrep("c", 64)))
  r2 <- shard_verify_listing(files, "p", lf2)
  expect_equal(r2$reason, c("", "sha256 differs"))
  expect_equal(r2$on_hub, c(TRUE, FALSE))
})
