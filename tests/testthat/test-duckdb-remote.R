testthat::local_edition(3)

# ISSUES #25: remote duckdb reads must not depend on httpfs having been installed
# by hand. These tests pin the explicit INSTALL + LOAD and the INDETERMINATE
# reading of a failure to get it.

staged_for_remote <- function() {
  root <- withr::local_tempdir(.local_envir = parent.frame())
  s <- make_hf_stage(root)
  s$manifest <- read_hf_manifest(file.path(s$out, "MANIFEST.csv"))
  s
}

# A broken extension directory: INSTALL cannot write there and LOAD finds nothing,
# whatever the network does. The real helper then fails for real.
with_broken_extension_dir <- function(frame = parent.frame()) {
  # no pinned directory: the INSTALL path is the one under test
  withr::local_envvar(ASTRO_DUCKDB_EXTENSION_DIR = NA, .local_envir = frame)
  real <- duckdb_enable_httpfs
  local_override("duckdb_enable_httpfs", function(con) {
    DBI::dbExecute(con, "SET extension_directory = '/dev/null/no-extensions'")
    real(con)
  }, frame = frame)
}

test_that("is_remote_location recognises http, https and hf addresses only", {
  expect_identical(is_remote_location(c("http://a/b", "https://a/b", "hf://datasets/o/n/x.parquet",
                                        "/tmp/https_notes/x.parquet", "x.parquet")),
                   c(TRUE, TRUE, TRUE, FALSE, FALSE))
  expect_true(is_remote_location("SELECT * FROM read_parquet('https://h/x.parquet')"))
  expect_false(is_remote_location("SELECT * FROM read_parquet('/tmp/x.parquet')"))
})

test_that("duckdb_enable_httpfs installs and loads httpfs explicitly", {
  con <- DBI::dbConnect(duckdb::duckdb())
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  expect_invisible(duckdb_enable_httpfs(con))
  ext <- DBI::dbGetQuery(con, "SELECT loaded, installed FROM duckdb_extensions() WHERE extension_name = 'httpfs'")
  expect_identical(nrow(ext), 1L)
  expect_true(ext$loaded)
  expect_true(ext$installed)
})
# The Nix shell pins httpfs (default.R) and exports its directory. Outside Nix the
# variable is empty and these two tests have nothing to pin, so they skip.
pinned_extension_dir <- function() {
  d <- Sys.getenv("ASTRO_DUCKDB_EXTENSION_DIR")
  skip_if(!nzchar(d), "ASTRO_DUCKDB_EXTENSION_DIR is not set (not in the project Nix shell)")
  d
}

test_that("a pinned extension directory loads httpfs with no download and no HOME writes", {
  pinned <- pinned_extension_dir()
  home <- withr::local_tempdir()
  withr::local_envvar(HOME = home, ASTRO_DUCKDB_EXTENSION_DIR = pinned)
  con <- DBI::dbConnect(duckdb::duckdb())
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  expect_invisible(duckdb_enable_httpfs(con))
  ext <- DBI::dbGetQuery(con, "SELECT loaded, installed, install_path FROM duckdb_extensions() WHERE extension_name = 'httpfs'")
  expect_true(ext$loaded)
  # the file loaded is the pinned one, not a copy fetched into the (empty) HOME
  expect_true(startsWith(normalizePath(ext$install_path), normalizePath(pinned)))
  expect_length(list.files(home, all.files = TRUE, no.. = TRUE, recursive = TRUE), 0L)
})

test_that("a pinned directory without the file is an httpfs error, with no fallback to a download", {
  empty <- withr::local_tempdir()
  withr::local_envvar(HOME = withr::local_tempdir(), ASTRO_DUCKDB_EXTENSION_DIR = empty)
  con <- DBI::dbConnect(duckdb::duckdb())
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  expect_error(duckdb_enable_httpfs(con), "httpfs extension could not be installed or loaded")
  expect_error(duckdb_enable_httpfs(con), "ASTRO_DUCKDB_EXTENSION_DIR")
  # nothing was downloaded into the directory or into HOME
  expect_length(list.files(empty, recursive = TRUE), 0L)
  expect_length(list.files(Sys.getenv("HOME"), all.files = TRUE, no.. = TRUE, recursive = TRUE), 0L)
})


test_that("duckdb_connect loads httpfs for a remote location and not for a local one", {
  loaded <- function(con) {
    DBI::dbGetQuery(con, "SELECT loaded FROM duckdb_extensions() WHERE extension_name = 'httpfs'")$loaded
  }
  local_con <- duckdb_connect("/tmp/x.parquet")
  withr::defer(DBI::dbDisconnect(local_con, shutdown = TRUE))
  expect_false(loaded(local_con))
  remote_con <- duckdb_connect("hf://datasets/o/n/x.parquet")
  withr::defer(DBI::dbDisconnect(remote_con, shutdown = TRUE))
  expect_true(loaded(remote_con))
})

test_that("a failing INSTALL/LOAD is an error that says httpfs could not be installed or loaded", {
  with_broken_extension_dir()
  expect_error(duckdb_connect("https://example.test/x.parquet"),
               "httpfs extension could not be installed or loaded")
  expect_error(duckdb_connect("https://example.test/x.parquet"), "not inspected")
  # a local read still needs no extension, so the broken directory does not matter
  con <- duckdb_connect("/tmp/x.parquet")
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  expect_identical(DBI::dbGetQuery(con, "SELECT 1 AS one")$one, 1L)
})

test_that("the verifier reports a missing httpfs as INDETERMINATE, never FAIL or PASS", {
  skip_if(!nzchar(Sys.which("python3")), "python3 is not available")
  s <- staged_for_remote()
  port <- sample(41000:59000, 1)
  log <- withr::local_tempfile()
  srv <- processx::process$new("python3", c("-I", file.path(project_root, "scripts", "range_server.py"),
                                            s$out, as.character(port), log), stderr = "|")
  withr::defer(srv$kill())
  base <- sprintf("http://127.0.0.1:%d", port)
  up <- FALSE
  for (i in 1:50) {
    up <- !inherits(try(hf_http(paste0(base, "/README.md"), head = TRUE), silent = TRUE), "try-error")
    if (up) break
    Sys.sleep(0.1)
  }
  skip_if(!up, "the local range server did not start")
  with_broken_extension_dir()
  r <- verify_hosted(base, s$manifest, s$out)
  expect_false("FAIL" %in% r$table$state)
  expect_false(identical(r$status, "PASS"))
  expect_identical(r$status, "INDETERMINATE")
  # the server is up and serves the per-star file, so the size check is not what failed:
  # the reads that went through duckdb are INDETERMINATE and say why
  stars <- r$table$detail[r$table$file == paste0(STAR_BLOB_NAME, " ranges")]
  expect_match(stars, "httpfs extension could not be installed or loaded")
  expect_identical(r$table$state[r$table$file == STAR_BLOB_NAME], "PASS")
})
