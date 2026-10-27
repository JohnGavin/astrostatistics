testthat::local_edition(3)

ok_tables <- function() {
  ids <- c(10, 20, 30)
  list(
    ids = ids,
    manifest = tibble::tibble(tic_id = ids, status = "ok"),
    stars = tibble::tibble(tic_id = ids),
    signals = tibble::tibble(tic_id = c(10, 10, 20)),
    events = tibble::tibble(tic_id = c(10, 20))
  )
}

test_that("consistent tables pass", {
  x <- ok_tables()
  expect_true(check_integrity(x$ids, x$manifest, x$stars, x$signals, x$events))
})

test_that("a sampled star missing from the manifest fails", {
  x <- ok_tables()
  x$manifest <- x$manifest[-3, ]
  expect_error(check_integrity(x$ids, x$manifest, x$stars, x$signals, x$events))
  expect_snapshot(error = TRUE,
                  check_integrity(x$ids, x$manifest, x$stars, x$signals, x$events))
})

test_that("an orphan tic_id in signals or events fails", {
  x <- ok_tables()
  x$signals <- tibble::tibble(tic_id = c(10, 99))
  expect_error(check_integrity(x$ids, x$manifest, x$stars, x$signals, x$events),
               "signals")
  x <- ok_tables()
  x$events <- tibble::tibble(tic_id = 99)
  expect_error(check_integrity(x$ids, x$manifest, x$stars, x$signals, x$events),
               "events")
  expect_snapshot(error = TRUE,
                  check_integrity(x$ids, x$manifest, x$stars, x$signals, x$events))
  x$signals <- tibble::tibble(tic_id = c(10, 99, 98))
  x$events <- tibble::tibble(tic_id = 10)
  expect_snapshot(error = TRUE,
                  check_integrity(x$ids, x$manifest, x$stars, x$signals, x$events))
})

test_that("pipeline outputs on disk are referentially consistent", {
  skip_if_not(file.exists(file.path(project_root, "data", "stars.parquet")),
              "run tar_make() first")
  rd <- function(n) nanoparquet::read_parquet(
    file.path(project_root, "data", paste0(n, ".parquet")))
  stars <- rd("stars"); signals <- rd("signals"); events <- rd("events")
  manifest <- rd("manifest"); cad <- rd("cadences")
  expect_true(all(signals$tic_id %in% stars$tic_id))
  expect_true(all(events$tic_id %in% stars$tic_id))
  expect_true(all(stars$tic_id %in% manifest$tic_id))
  expect_equal(nrow(cad), sum(manifest$rows_kept, na.rm = TRUE))
  expect_identical(order(cad$tic_id, cad$time), seq_len(nrow(cad)))
})
