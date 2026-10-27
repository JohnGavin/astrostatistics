testthat::local_edition(3)

synthetic_cad <- function(n_stars = 20, per_star = 100) {
  tibble::tibble(
    tic_id = rep(seq_len(n_stars) * 1000, each = per_star),
    time = rep((seq_len(per_star) - 1) * (200 / 86400), n_stars),
    flux = rep(seq_len(per_star), n_stars) * 1.0,
    flux_err = 1, quality = 0L
  )
}

test_that("bin_cadences averages flux and counts points per bin", {
  cad <- synthetic_cad(2, 90) # 90 cadences of 200 s = 5 h
  b <- bin_cadences(cad, minutes = 30) # 9 cadences per 30-min bin
  one <- b[b$tic_id == 1000, ]
  # bin edges fall on floating-point ties, so a bin holds 8 to 10 points
  expect_equal(sum(one$n_points), 90L)
  expect_true(all(one$n_points %in% 8:10))
  expect_true(nrow(one) %in% 9:11)
  n1 <- one$n_points[1]
  expect_equal(one$flux[1], mean(seq_len(n1))) # first bin averages flux 1..n1
  expect_equal(one$flux_err[1], sqrt(n1) / n1) # sqrt(sum err^2) / n
  expect_false(is.unsorted(b$tic_id))
  expect_snapshot(names(b)) # schema drift
})

# DuckDB cuts row groups in whole 2,048-row vectors, so the toy files use
# 2,048 rows per star and row_group_size = 2,048.
test_that("sorted file lets a reader skip row groups; a shuffled copy does not", {
  skip_if_not_installed("duckdb")
  cad <- synthetic_cad(20, 2048) # 40,960 rows, row groups of 2,048 -> 20 groups
  dir <- withr::local_tempdir()
  sorted <- file.path(dir, "sorted.parquet")
  shuf <- file.path(dir, "shuf.parquet")
  write_parquet_ordered(cad, sorted, "tic_id, time", row_group_size = 2048L)
  write_parquet_ordered(cad, shuf, "random()", row_group_size = 2048L)
  s <- row_groups_touched(sorted, 5000)
  r <- row_groups_touched(shuf, 5000)
  expect_equal(s$row_groups_total, 20)
  expect_equal(s$row_groups_touched, 1)
  # the falsification: the same query on shuffled rows touches many groups
  expect_gt(r$row_groups_touched, 10)
  expect_gt(r$bytes_touched, 5 * s$bytes_touched)
  # content is unchanged by the shuffle
  con <- DBI::dbConnect(duckdb::duckdb())
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  q <- function(p) DBI::dbGetQuery(con, sprintf(
    "SELECT count(*) n, sum(flux) f FROM read_parquet('%s') WHERE tic_id = 5000", p))
  expect_equal(q(sorted), q(shuf))
})

test_that("row-group size is the one requested", {
  cad <- synthetic_cad(10, 2048)
  p <- withr::local_tempfile(fileext = ".parquet")
  write_parquet_ordered(cad, p, "tic_id, time", row_group_size = 4096L)
  g <- parquet_row_groups(p)
  expect_equal(sum(g$rows), 10 * 2048)
  expect_equal(max(g$rows), 4096)
  expect_equal(nrow(g), 5)
  # 10 x 2048 rows in groups of 4096; compressed bytes depend on the zstd build
  expect_snapshot(print(g[, c("row_group_id", "rows", "min_tic", "max_tic")]))
})
