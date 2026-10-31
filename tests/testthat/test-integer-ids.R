testthat::local_edition(3)

# Whole-number columns are stored as integers, not DOUBLE (ISSUES.md #8,
# plans/0012-integer-ids.md). The types live in WHOLE_NUMBER_TYPES.

# column -> DuckDB type name of one parquet file
types_of <- function(path) {
  i <- parquet_info(path)
  stats::setNames(i$types, i$columns)
}

# (file, column, type) of every parquet file in a directory
schema_of <- function(dir) {
  files <- sort(list.files(dir, pattern = "\\.parquet$"))
  do.call(rbind, lapply(files, function(f) {
    t <- types_of(file.path(dir, f))
    data.frame(file = f, column = names(t), type = unname(t), stringsAsFactors = FALSE)
  }))
}

# The mapped columns a table has, as a named type vector
mapped_in <- function(t) t[intersect(names(t), names(WHOLE_NUMBER_TYPES))]

test_that("the type table is the single home of the integer columns", {
  expect_snapshot(print(WHOLE_NUMBER_TYPES))
  expect_true(all(WHOLE_NUMBER_TYPES %in% c("INTEGER", "BIGINT")))
  # only a byte position in the whole-sector file needs 64 bits
  expect_identical(names(WHOLE_NUMBER_TYPES)[WHOLE_NUMBER_TYPES == "BIGINT"], "cad_offset")
})

test_that("as_whole_integer converts whole numbers and keeps NA", {
  x <- as_whole_integer(c(1, 4, NA, 806269899), "tic_id")
  expect_type(x, "integer")
  expect_identical(x, c(1L, 4L, NA, 806269899L))
  expect_identical(as_whole_integer(integer(), "x"), integer())
  expect_identical(as_whole_integer(3L, "x"), 3L)
})

test_that("as_whole_integer refuses what an integer cannot hold", {
  expect_error(as_whole_integer(c(1, 2.5), "camera"), "camera")
  expect_error(as_whole_integer(c(1, NaN), "camera"), "camera")
  expect_error(as_whole_integer(c(1, Inf), "camera"), "camera")
  expect_error(as_whole_integer(2^31, "tic_id"), "tic_id")
  expect_snapshot(error = TRUE, as_whole_integer(c(1, 2^31), "tic_id"))
  expect_snapshot(error = TRUE, as_whole_integer(c(1, 2.5), "camera"))
})

test_that("write_parquet_file writes the mapped columns as 32-bit integers", {
  dir <- withr::local_tempdir()
  df <- tibble::tibble(tic_id = c(10, 20, 30), camera = c(1, NA, 4), ccd = c(2, 3, NA),
                       bytes = c(1460160, 1460160, 0), flux = c(1.5, NA, 2.5))
  p <- write_parquet_file(df, "t.parquet", dir)
  t <- types_of(p)
  expect_identical(t[["tic_id"]], "INTEGER")
  expect_identical(t[["camera"]], "INTEGER")
  expect_identical(t[["ccd"]], "INTEGER")
  expect_identical(t[["bytes"]], "INTEGER")
  expect_identical(t[["flux"]], "DOUBLE") # a real measurement stays DOUBLE
  back <- as.data.frame(nanoparquet::read_parquet(p))
  expect_equal(back$tic_id, df$tic_id)
  expect_equal(back$camera, df$camera)
  expect_equal(back$flux, df$flux)
})

test_that("write_parquet_file stops on an id that does not fit, naming the column", {
  dir <- withr::local_tempdir()
  expect_error(write_parquet_file(data.frame(tic_id = 2^31 + 5), "t.parquet", dir), "tic_id")
  expect_false(file.exists(file.path(dir, "t.parquet")))
})

test_that("staged tables carry the mapped columns with the chosen types", {
  root <- withr::local_tempdir()
  st <- make_hf_stage(root)
  files <- sort(list.files(st$out, pattern = "\\.parquet$"))
  expect_true(length(files) >= 10L)
  seen <- character()
  for (f in files) {
    m <- mapped_in(types_of(file.path(st$out, f)))
    for (col in names(m)) {
      expect_identical(unname(m[[col]]), unname(WHOLE_NUMBER_TYPES[[col]]),
                       label = paste(f, col))
    }
    seen <- c(seen, names(m))
  }
  # every mapped column was seen in a staged table (the type table has no dead entry)
  expect_setequal(unique(seen), names(WHOLE_NUMBER_TYPES))
})

test_that("schema of the staged tables does not drift", {
  root <- withr::local_tempdir()
  st <- make_hf_stage(root)
  expect_snapshot(print(schema_of(st$out), row.names = FALSE))
})

test_that("staging changes types only: every value is numerically equal", {
  root <- withr::local_tempdir()
  st <- make_hf_stage(root)
  for (f in c("stars", "manifest", "signals", "events", "cadences")) {
    old <- as.data.frame(nanoparquet::read_parquet(file.path(st$input, paste0(f, ".parquet"))))
    new <- as.data.frame(nanoparquet::read_parquet(file.path(st$out, paste0(f, ".parquet"))))
    if (f == "cadences") old <- old[order(old$tic_id, old$time), ] # staging sorts them
    for (col in intersect(names(old), names(WHOLE_NUMBER_TYPES))) {
      expect_equal(as.numeric(new[[col]]), as.numeric(old[[col]]), label = paste(f, col))
    }
  }
  # the index added at staging: byte positions are exact and end to end
  s <- as.data.frame(nanoparquet::read_parquet(file.path(st$out, "stars.parquet")))
  ix <- s[!is.na(s$cad_offset), ]
  expect_equal(ix$cad_offset[order(ix$cad_offset)][1], 0)
  expect_equal(sum(ix$cad_bytes), file.size(file.path(st$out, STAR_BLOB_NAME)))
})

test_that("the per-star index still reads the right bytes after the type change", {
  root <- withr::local_tempdir()
  st <- make_hf_stage(root)
  s <- as.data.frame(nanoparquet::read_parquet(file.path(st$out, "stars.parquet")))
  r <- verify_star_blob(file.path(st$out, STAR_BLOB_NAME), s[!is.na(s$cad_offset), ],
                        file.path(st$out, "cadences.parquet"))
  expect_identical(r$status, "PASS")
})

test_that("the pipeline output and the staged files on disk hold no DOUBLE id", {
  dirs <- file.path(project_root, "data", c("", "hf_stage"))
  have <- dirs[file.exists(file.path(dirs, "stars.parquet"))]
  skip_if(length(have) == 0, "run tar_make() first")
  for (d in have) {
    for (f in list.files(d, pattern = "\\.parquet$")) {
      m <- mapped_in(types_of(file.path(d, f)))
      expect_false(any(m == "DOUBLE"), label = paste(basename(d), f))
    }
  }
})
