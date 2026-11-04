# The Jupiter radius in solar radii has one home, R/followup.R: it is derived
# from the IAU 2015 nominal radii, never typed (ISSUES.md #20).

# Files whose text is written by hand. The generated glossary outputs show the
# derived value to five digits, so they are not sources and are left out.
typed_sources <- function(root) {
  generated <- c(GLOSSARY_EXAMPLES_PATH, GLOSSARY_JSON_PATH, GLOSSARY_PAGE_PATH,
                 GLOSSARY_STANDALONE_PATH, GLOSSARY_SHARE_PATH)
  dirs <- file.path(root, c("R", "scripts", "dashboard", "glossary"))
  files <- unlist(lapply(dirs[dir.exists(dirs)], list.files, recursive = TRUE,
                         full.names = TRUE, pattern = "\\.(R|qmd|js|mjs|py|sh|yml|yaml|md|html|json|csv)$"))
  files <- c(files, file.path(root, "config.R"))
  files <- files[file.exists(files)]
  rel <- substring(files, nchar(root) + 2L)
  # the rendered site, its figure folders and the artifact folder are build output (gitignored)
  rendered <- startsWith(rel, "dashboard/_site/") | startsWith(rel, "dashboard/_artifact/") |
    grepl("^dashboard/[^/]*_files/", rel)
  files[!(rel %in% generated) & !rendered]
}

# Lines holding the old typed ratio (mean-radius value) or a typed copy of the
# equatorial one (the first four digits, then anything). The patterns are built
# from pieces so that this file does not hold the literals either.
typed_rjup_hits <- function(root) {
  pat <- paste0("0\\.1004", "5|0\\.1027", "[0-9]*")
  hits <- character()
  for (f in typed_sources(root)) {
    txt <- readLines(f, warn = FALSE, encoding = "UTF-8")
    i <- grep(pat, txt, perl = TRUE)
    if (length(i) > 0) hits <- c(hits, paste0(substring(f, nchar(root) + 2L), ":", i))
  }
  hits
}

test_that("the ratio is derived from the IAU nominal radii, with one home", {
  expect_equal(RJUP_IN_RSUN, R_JUP_M / R_SUN_M)
  expect_equal(R_JUP_M, 7.1492e7)
  expect_equal(R_SUN_M, 6.957e8)
})

test_that("the derived ratio agrees with astropy's R_jup / R_sun to 1e-6 relative", {
  skip_if_not(reticulate::py_module_available("astropy"), "astropy is not available here")
  rj <- astropy_constant("R_jup")
  rs <- astropy_constant("R_sun")
  expect_identical(rj$unit, "m")
  expect_lt(abs(RJUP_IN_RSUN - rj$value / rs$value) / (rj$value / rs$value), 1e-6)
  expect_lt(abs(R_JUP_M - rj$value) / rj$value, 1e-6)
})

test_that("the cross-check is able to fail: a wrong ratio is outside 1e-6", {
  skip_if_not(reticulate::py_module_available("astropy"), "astropy is not available here")
  ref <- astropy_constant("R_jup")$value / astropy_constant("R_sun")$value
  mean_radius_ratio <- 6.9911e7 / R_SUN_M
  expect_gt(abs(mean_radius_ratio - ref) / ref, 1e-6)
})

test_that("no hand-written source types the Jupiter radius ratio", {
  root <- project_root
  expect_gt(length(typed_sources(root)), 30L)
  expect_identical(typed_rjup_hits(root), character(0))
})

test_that("the literal scan is able to fail: a planted literal is found in a scratch copy", {
  tmp <- withr::local_tempdir()
  dir.create(file.path(tmp, "R"))
  writeLines(paste0("RJUP_IN_RSUN <- 0.1004", "5"), file.path(tmp, "R", "planted.R"))
  writeLines(paste0("x <- 0.1027", "6"), file.path(tmp, "config.R"))
  expect_identical(typed_rjup_hits(tmp), c("R/planted.R:1", "config.R:1"))
  # a generated output is not a source, even if it shows the value
  dir.create(file.path(tmp, "glossary"))
  writeLines(paste0("0.1027", "6"), file.path(tmp, GLOSSARY_EXAMPLES_PATH))
  expect_identical(typed_rjup_hits(tmp), c("R/planted.R:1", "config.R:1"))
})

# ---- Earth radii per solar radius (ISSUES.md #22) ------------------------------
# SOLAR_TO_EARTH_RADII = R_SUN_M / R_EARTH_M, both IAU 2015 B3 nominal values,
# with one home in R/followup.R. Patterns are built from pieces so that this
# file does not hold the literals either.
typed_earth_hits <- function(root) {
  pat <- paste0("695", "700|6378", "\\.1|109\\.0", "[0-9]*")
  hits <- character()
  for (f in typed_sources(root)) {
    txt <- readLines(f, warn = FALSE, encoding = "UTF-8")
    i <- grep(pat, txt, perl = TRUE)
    if (length(i) > 0) hits <- c(hits, paste0(substring(f, nchar(root) + 2L), ":", i))
  }
  hits
}

test_that("the Earth-radius ratio is derived from the IAU nominal radii", {
  expect_equal(SOLAR_TO_EARTH_RADII, R_SUN_M / R_EARTH_M)
  expect_equal(R_EARTH_M, 6.3781e6)
})

test_that("the derived Earth-radius ratio agrees with astropy's R_sun / R_earth to 1e-6 relative", {
  skip_if_not(reticulate::py_module_available("astropy"), "astropy is not available here")
  re <- astropy_constant("R_earth")
  rs <- astropy_constant("R_sun")
  expect_identical(re$unit, "m")
  ref <- rs$value / re$value
  expect_lt(abs(SOLAR_TO_EARTH_RADII - ref) / ref, 1e-6)
  expect_lt(abs(R_EARTH_M - re$value) / re$value, 1e-6)
})

test_that("the Earth cross-check is able to fail: the mean Earth radius is outside 1e-6", {
  skip_if_not(reticulate::py_module_available("astropy"), "astropy is not available here")
  ref <- astropy_constant("R_sun")$value / astropy_constant("R_earth")$value
  mean_radius_ratio <- R_SUN_M / 6.371e6
  expect_gt(abs(mean_radius_ratio - ref) / ref, 1e-6)
})

test_that("no hand-written source types the Earth radius ratio", {
  expect_identical(typed_earth_hits(project_root), character(0))
})

test_that("the Earth literal scan is able to fail: planted literals are found in a scratch copy", {
  tmp <- withr::local_tempdir()
  dir.create(file.path(tmp, "R"))
  writeLines(paste0("SOLAR_TO_EARTH_RADII <- 695", "700 / 6378", ".1"), file.path(tmp, "R", "planted.R"))
  writeLines(paste0("x <- 109.0", "8"), file.path(tmp, "config.R"))
  expect_identical(typed_earth_hits(tmp), c("R/planted.R:1", "config.R:1"))
})
