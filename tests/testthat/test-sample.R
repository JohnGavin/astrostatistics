testthat::local_edition(3)

fake_targets <- function(n = 5000) {
  tibble::tibble(tic_id = seq_len(n) * 7, ra = 1, dec = 2)
}

test_that("sampler is deterministic", {
  tl <- fake_targets()
  expect_identical(sample_ids(tl, 10, 42), sample_ids(tl, 10, 42))
})

test_that("stage n = 100 is a superset (prefix) of stage n = 10", {
  tl <- fake_targets()
  s10 <- sample_ids(tl, 10, 42)$tic_id
  s100 <- sample_ids(tl, 100, 42)$tic_id
  expect_identical(s100[1:10], s10)
  expect_length(unique(s100), 100)
})

test_that("different seeds give different samples; oversampling errors", {
  tl <- fake_targets()
  expect_false(identical(sample_ids(tl, 10, 1)$tic_id,
                         sample_ids(tl, 10, 2)$tic_id))
  expect_error(sample_ids(tl, 10000, 1))
  expect_snapshot(error = TRUE, sample_ids(tl, 10000, 1))
  expect_snapshot(names(sample_ids(tl, 10, 1))) # schema drift
})
