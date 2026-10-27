testthat::local_edition(3)

test_that("FITS header cards parse to stellar values; absent cards give NA", {
  pad <- function(x) formatC(x, width = -80, flag = "-")
  cards <- c(
    pad("TESSMAG =              13.1518 / [mag] TESS magnitude"),
    pad("RADIUS  =              1.33856 / [solar radii] stellar radius"),
    pad("OBJECT  = 'TIC 589323'         / string version of TICID"),
    pad("COMMENT not a card")
  )
  p <- parse_fits_cards(cards)
  expect_equal(p$OBJECT, "TIC 589323")
  s <- header_stellar(p)
  expect_equal(s$tessmag, 13.1518)
  expect_equal(s$radius, 1.33856)
  expect_true(is.na(s$teff)) # no TEFF card
  expect_snapshot(print(s))
})

test_that("QLP sentinel -1 radius/teff becomes NA", {
  pad <- function(x) formatC(x, width = -80, flag = "-")
  p <- parse_fits_cards(c(pad("RADIUS  =                 -1.0 / unknown"),
                          pad("TEFF    =                 -1.0 / unknown")))
  s <- header_stellar(p)
  expect_true(is.na(s$radius))
  expect_true(is.na(s$teff))
})

test_that("reduce_cadences drops flagged and non-finite rows", {
  d <- tibble::tibble(
    time = c(1, 2, 3, 4, NA), flux = c(1, 1, NA, 1, 1),
    flux_err = c(1, 1, 1, Inf, 1), quality = c(0L, 32L, 0L, 0L, 0L)
  )
  out <- reduce_cadences(d)
  expect_equal(out$time, 1) # row 2 flagged, 3 NA flux, 4 Inf err, 5 NA time
})

test_that("a failed download is recorded, not skipped", {
  local_override(
    "download_with_retry", function(url, dest, ...) {
      list(ok = FALSE, bytes = 0, message = "HTTP 404")
    }
  )
  r <- fetch_reduce_star(123456, CONFIG)
  expect_equal(r$manifest$status, "download_failed")
  expect_equal(r$manifest$message, "HTTP 404")
  expect_null(r$cadences)
  expect_snapshot(names(r$manifest)) # schema drift
})

test_that("an unreadable file is recorded as parse_failed", {
  local_override(
    "download_with_retry", function(url, dest, ...) {
      writeLines("not a fits file", dest)
      list(ok = TRUE, bytes = file.size(dest), message = NA_character_)
    }
  )
  r <- fetch_reduce_star(123456, CONFIG)
  expect_equal(r$manifest$status, "parse_failed")
  expect_null(r$cadences)
})
