testthat::local_edition(3)

test_that("TIC id builds the documented MAST URL", {
  expect_identical(
    tic_to_url(589323, CONFIG$sector, CONFIG$mast_base),
    paste0(
      "https://mast.stsci.edu/api/v0.1/Download/file/?uri=mast:HLSP/qlp/s0098/",
      "0000/0000/0058/9323/",
      "hlsp_qlp_tess_ffi_s0098-0000000000589323_tess_v01_llc.fits"
    )
  )
})

test_that("URL builder is vectorised and rejects bad ids", {
  u <- tic_to_url(c(589323, 4206066), CONFIG$sector, CONFIG$mast_base)
  expect_length(u, 2)
  expect_match(u[2], "0000/0000/0420/6066/", fixed = TRUE)
  expect_error(tic_to_url(NA_real_, CONFIG$sector, CONFIG$mast_base))
  expect_error(tic_to_url(-5, CONFIG$sector, CONFIG$mast_base))
  # the full user-facing message, not a partial match
  expect_snapshot(error = TRUE, tic_to_url(NA_real_, CONFIG$sector, CONFIG$mast_base))
  expect_snapshot(error = TRUE, tic_to_url(-5, CONFIG$sector, CONFIG$mast_base))
})
