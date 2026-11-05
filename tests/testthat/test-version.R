# The VERSION file is the project version's only home (R/version.R).

test_that("the real VERSION file is one major.minor.patch version", {
  v <- read_version(project_root)
  expect_true(is_semver(v))
  expect_match(v, "^[0-9]+\\.[0-9]+\\.[0-9]+$")
})

test_that("is_semver accepts three numbers and nothing else", {
  expect_true(is_semver("1.2.3"))
  expect_true(is_semver("10.20.30"))
  for (bad in c("1.2", "1.2.3.4", "v1.2.3", "1.2.3-rc1", "01.2.3", "a.b.c", "1.2.x", "", " 1.2.3", "1.2.3\n")) {
    expect_false(is_semver(bad), info = bad)
  }
  expect_false(is_semver(NA_character_))
  expect_false(is_semver(NULL))
  expect_false(is_semver(123))
  expect_false(is_semver(c("1.2.3", "1.2.4")))
})

test_that("read_version refuses a bad, empty, doubled or missing file", {
  write_v <- function(text) {
    f <- withr::local_tempfile(fileext = ".txt", .local_envir = parent.frame())
    writeLines(text, f)
    f
  }
  expect_equal(read_version(file = write_v("4.5.6")), "4.5.6")
  expect_error(read_version(file = write_v("1.2")), "major.minor.patch")
  expect_error(read_version(file = write_v("v1.2.3")), "major.minor.patch")
  expect_error(read_version(file = write_v("")), "major.minor.patch")
  expect_error(read_version(file = write_v(c("1.2.3", "1.2.4"))), "major.minor.patch")
  expect_error(read_version(file = file.path(tempdir(), "no-such-VERSION")), "does not exist")
})
