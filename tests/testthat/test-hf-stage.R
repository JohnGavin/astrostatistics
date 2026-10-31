testthat::local_edition(3)

test_that("is_private_text flags paths, user names and emails, and nothing else", {
  expect_true(is_private_text(planted_path()))
  expect_true(is_private_text(paste("see", planted_path(), "for it")))
  expect_true(is_private_text(planted_user()))
  expect_true(is_private_text(planted_email()))
  expect_true(is_private_text("C:\\Windows\\x"))
  expect_true(is_private_text("~/notes.txt"))
  expect_true(is_private_text("/tmp/x.parquet"))
  # public strings that look a little like paths
  expect_false(is_private_text("https://archive.stsci.edu/hlsps/qlp/target_lists/s0098.csv"))
  expect_false(is_private_text("hf://datasets/owner/name/cadences.parquet"))
  expect_false(any(is_private_text(c("ok", "download_failed", "no_good_rows", NA))))
})

test_that("drop_private_columns removes only the column holding a path", {
  df <- data.frame(tic_id = 1:2, status = "ok",
                   file = c(planted_path(), "fine"), note = c("a", NA),
                   stringsAsFactors = FALSE)
  d <- drop_private_columns(df)
  expect_identical(d$dropped, "file")
  expect_identical(names(d$data), c("tic_id", "status", "note"))
  clean <- drop_private_columns(df[, c("tic_id", "status", "note")])
  expect_identical(clean$dropped, character())
  expect_equal(clean$data, df[, c("tic_id", "status", "note")])
})

test_that("parquet_info sums each numeric column; col_sums round-trip", {
  p <- withr::local_tempfile(fileext = ".parquet")
  df <- data.frame(a = c(1, 2, NaN, Inf), b = 1:4, s = letters[1:4])
  write_parquet_ordered(df, p, row_group_size = 2048L)
  i <- parquet_info(p)
  expect_equal(i$rows, 4)
  expect_equal(i$row_groups, 1)
  expect_equal(i$col_sums[["a"]], 3) # NaN and Inf skipped
  expect_equal(i$col_sums[["b"]], 10)
  expect_false("s" %in% names(i$col_sums))
  back <- parse_col_sums(format_col_sums(i$col_sums))
  expect_equal(back, i$col_sums)
  expect_length(parse_col_sums(NA_character_), 0)
})

test_that("scan_parquet_private finds a planted string inside a compressed column", {
  dir <- withr::local_tempdir()
  clean <- file.path(dir, "clean.parquet")
  dirty <- file.path(dir, "dirty.parquet")
  named <- file.path(dir, "named.parquet")
  write_parquet_ordered(data.frame(id = 1:3, s = c("a", "b", "c")), clean, row_group_size = 2048L)
  write_parquet_ordered(data.frame(id = 1:3, s = c("a", planted_path(), "c")), dirty,
                        row_group_size = 2048L)
  bad_name <- stats::setNames(data.frame(1:3), paste0("x_", planted_user()))
  write_parquet_ordered(bad_name, named, row_group_size = 2048L)
  expect_equal(nrow(scan_parquet_private(clean)), 0)
  hit <- scan_parquet_private(dirty)
  expect_equal(hit$where, "column s")
  expect_equal(hit$n, 1)
  expect_true("column name" %in% scan_parquet_private(named)$where)
  expect_snapshot(names(hit)) # schema drift (the values would echo a planted string)
})

test_that("stage_hf writes the agreed files, sorted, with the row-group size", {
  skip_if_not_installed("duckdb")
  root <- withr::local_tempdir()
  s <- make_hf_stage(root)
  files <- list.files(s$out)
  expect_setequal(files, c(paste0(c(HF_SMALL_TABLES, "cadences", "cadences_10min"), ".parquet"),
                           STAR_BLOB_NAME, "README.md", "MANIFEST.csv"))
  expect_false(any(grepl("quality_cadences|30min", files)))
  expect_snapshot(sort(files, method = "radix")) # the agreed file set
  # sorted by tic_id then time, although the input was not in id order
  cad <- as.data.frame(nanoparquet::read_parquet(file.path(s$out, "cadences.parquet")))
  expect_equal(nrow(cad), 600)
  expect_false(is.unsorted(cad$tic_id))
  expect_false(is.unsorted(cad$time[cad$tic_id == 1001]))
  expect_identical(cad$tic_id[1], 1001L) # INTEGER since plans/0012
  bin <- as.data.frame(nanoparquet::read_parquet(file.path(s$out, "cadences_10min.parquet")))
  expect_false(is.unsorted(bin$tic_id))
  expect_equal(sum(bin$n_points), 600)
  expect_lt(nrow(bin), nrow(cad))
  # row groups never exceed the requested size
  g <- parquet_row_groups(file.path(s$out, "cadences.parquet"))
  expect_lte(max(g$rows), 2048)
  # compression is zstd
  con <- DBI::dbConnect(duckdb::duckdb())
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  comp <- DBI::dbGetQuery(con, sprintf(
    "SELECT DISTINCT compression FROM parquet_metadata('%s')",
    file.path(s$out, "cadences.parquet")))$compression
  expect_identical(comp, "ZSTD")
})

test_that("the staged manifest matches the files: sha256, rows, and it detects a change", {
  root <- withr::local_tempdir()
  s <- make_hf_stage(root)
  m <- read_hf_manifest(file.path(s$out, "MANIFEST.csv"))
  expect_identical(sort(m$file), sort(setdiff(list.files(s$out), "MANIFEST.csv")))
  # independent sha256 via the system tool
  sys <- vapply(m$file, function(f) {
    substr(system2("shasum", c("-a", "256", shQuote(file.path(s$out, f))), stdout = TRUE), 1, 64)
  }, character(1))
  expect_identical(unname(sys), m$sha256)
  expect_equal(m$rows[m$file == "stars.parquet"], 3)
  expect_equal(m$rows[m$file == "cadences.parquet"], 600)
  expect_snapshot(names(m)) # manifest schema
  # the check can fail: change a byte and the manifest no longer matches
  cat("x", file = file.path(s$out, "README.md"), append = TRUE)
  now <- build_hf_manifest(s$out)
  expect_false(identical(now$sha256[now$file == "README.md"], m$sha256[m$file == "README.md"]))
})

test_that("the dataset card is generated from the data and carries no private text", {
  root <- withr::local_tempdir()
  s <- make_hf_stage(root)
  card <- readLines(file.path(s$out, "README.md"))
  txt <- paste(card, collapse = "\n")
  expect_false(any(is_private_text(card)))
  expect_match(txt, "prototype", ignore.case = TRUE)
  expect_match(txt, "| `cadences.parquet` | 600 | 1 |", fixed = TRUE)
  expect_match(txt, "| `stars.parquet` | 3 | 1 |", fixed = TRUE)
  expect_match(txt, "2 of the 3 stars were searched; 1 had no usable rows", fixed = TRUE)
  expect_match(txt, "hf://datasets/owner/name/cadences.parquet", fixed = TRUE)
  expect_match(txt, "WHERE tic_id = 2002", fixed = TRUE) # median-position star
  expect_match(txt, "10.17909/t9-r086-e880", fixed = TRUE)
  expect_match(txt, "https://archive.stsci.edu/hlsp/qlp", fixed = TRUE)
  expect_match(txt, "No column held a local file path", fixed = TRUE)
  expect_false(grepl("detection[s]? (of|found)", txt)) # no detection claim
})

test_that("a column holding a path is dropped, reported, and absent from the staged file", {
  root <- withr::local_tempdir()
  s <- make_hf_stage(root, manifest_message = c(planted_path(), NA, NA))
  expect_identical(s$res$dropped, "manifest.message")
  staged <- as.data.frame(nanoparquet::read_parquet(file.path(s$out, "manifest.parquet")))
  expect_false("message" %in% names(staged))
  expect_identical(nrow(staged), 3L)
  expect_match(paste(readLines(file.path(s$out, "README.md")), collapse = "\n"),
               "manifest.message", fixed = TRUE)
  # nothing private anywhere in the staged parquet once decoded
  for (f in list.files(s$out, pattern = "\\.parquet$", full.names = TRUE)) {
    expect_equal(nrow(scan_parquet_private(f)), 0, info = f)
  }
})

test_that("stage_hf refuses a missing input and re-staging replaces old files", {
  root <- withr::local_tempdir()
  expect_error(stage_hf(file.path(root, "nope"), file.path(root, "o"), "a/b", 98L),
               "Missing input")
  # relative paths keep the temp directory out of the snapshot
  withr::local_dir(root)
  expect_snapshot(error = TRUE, stage_hf("nope", "o", "a/b", 98L))
  s <- make_hf_stage(root)
  writeLines("stale", file.path(s$out, "README.md"))
  again <- stage_hf(s$input, s$out, repo = "owner/name", sector = 98L, row_group = 2048L)
  expect_match(readLines(file.path(s$out, "README.md"))[1], "^---$")
  expect_identical(nrow(again$manifest), length(HF_SMALL_TABLES) + 4L) # + 2 cadences, blob, card
  # a missing input must leave the existing stage untouched
  before <- tools::md5sum(list.files(s$out, full.names = TRUE))
  expect_error(stage_hf("nope", s$out, "a/b", 98L), "Missing input")
  expect_identical(tools::md5sum(list.files(s$out, full.names = TRUE)), before)
})

test_that("stage_hf stages the per-star file and gives the stars table its byte ranges", {
  root <- withr::local_tempdir()
  s <- make_hf_stage(root)
  stars <- as.data.frame(nanoparquet::read_parquet(file.path(s$out, "stars.parquet")))
  expect_identical(tail(names(stars), 3L), c("cad_offset", "cad_bytes", "cad_rows"))
  expect_identical(stars$cad_rows, c(300L, 300L, NA)) # 3003 has no cadences: no range
  expect_true(all(is.na(stars[3, c("cad_offset", "cad_bytes")])))
  blob <- file.path(s$out, STAR_BLOB_NAME)
  expect_identical(as.numeric(file.size(blob)), as.numeric(sum(stars$cad_bytes, na.rm = TRUE)))
  # the range the stars table gives for one star returns that star's rows
  i <- which(stars$tic_id == 2002)
  got <- decode_star_bytes(read_star_bytes(blob, stars$cad_offset[i], stars$cad_bytes[i]))
  cad <- as.data.frame(nanoparquet::read_parquet(file.path(s$out, "cadences.parquet")))
  want <- cad[cad$tic_id == 2002, STAR_BLOB_COLUMNS]
  rownames(want) <- NULL
  expect_identical(as.list(got), as.list(want))
  expect_identical(s$res$blob$n_stars, 2L)
  expect_identical(s$res$blob$bytes, as.numeric(file.size(blob)))
  # the manifest lists it (so the upload check covers it) and the card describes it
  m <- read_hf_manifest(file.path(s$out, "MANIFEST.csv"))
  expect_true(STAR_BLOB_NAME %in% m$file)
  card <- paste(readLines(file.path(s$out, "README.md")), collapse = "\n")
  expect_match(card, "Read one star in a single request", fixed = TRUE)
  expect_match(card, sprintf("the file is %s bytes", format(s$res$blob$bytes, big.mark = ",")),
               fixed = TRUE)
  expect_false(any(is_private_text(readLines(file.path(s$out, "README.md")))))
  # no private string inside the binary either (the same grep upload_hf.sh runs; 0 = found)
  found <- vapply(HF_FORBIDDEN, function(p) {
    system2("grep", c("-aqF", "--", shQuote(p), shQuote(blob))) == 0L
  }, logical(1))
  expect_false(any(found))
  expect_snapshot(names(stars))
})

test_that("every hosted column has one meaning and no meaning lacks a column", {
  root <- withr::local_tempdir()
  s <- make_hf_stage(root)
  stems <- c(HF_SMALL_TABLES, "cadences", "cadences_10min")
  info <- stats::setNames(lapply(stems, function(t) {
    parquet_info(file.path(s$out, paste0(t, ".parquet")))
  }), stems)
  gaps <- schema_meaning_gaps(info)
  expect_identical(nrow(gaps), 0L)
  expect_setequal(names(HF_COLUMN_MEANINGS), stems)
  for (t in stems) {
    expect_false(anyDuplicated(names(HF_COLUMN_MEANINGS[[t]])) > 0, info = t)
    expect_true(all(nzchar(HF_COLUMN_MEANINGS[[t]])), info = t)
  }
  # falsification: a column without a meaning, and a meaning without a column, are both reported
  less <- HF_COLUMN_MEANINGS
  less$stars <- less$stars[setdiff(names(less$stars), "ra")]
  less$threshold <- c(less$threshold, nonexistent = "no such column")
  g <- schema_meaning_gaps(info, less)
  expect_identical(g$problem[g$column == "ra"], "missing")
  expect_identical(g$problem[g$column == "nonexistent"], "extra")
  expect_error(schema_card_lines(info, data.frame(search_status = "ok"), meanings = less),
               "stars.ra")
  expect_snapshot(print(g, row.names = FALSE))
})

test_that("the card's Schema section lists every table with types read from the files", {
  root <- withr::local_tempdir()
  s <- make_hf_stage(root)
  card <- readLines(file.path(s$out, "README.md"))
  txt <- paste(card, collapse = "\n")
  expect_match(txt, "## Schema", fixed = TRUE)
  for (t in c(HF_SMALL_TABLES, "cadences", "cadences_10min")) {
    expect_match(txt, sprintf("### `%s.parquet`", t), fixed = TRUE)
    f <- as.data.frame(nanoparquet::read_parquet(file.path(s$out, paste0(t, ".parquet"))))
    for (col in names(f)) {
      expect_match(txt, sprintf("| `%s` |", col), fixed = TRUE, info = paste(t, col))
    }
  }
  # types: INTEGER and DOUBLE as the files hold them, not as a list in the code says
  expect_match(txt, "| `n_signals` | INTEGER |", fixed = TRUE)
  expect_match(txt, "| `tessmag` | DOUBLE |", fixed = TRUE)
  expect_match(txt, "| `search_status` | VARCHAR |", fixed = TRUE)
  expect_match(txt, "| `recovered` | BOOLEAN |", fixed = TRUE)
  # control: the type shown follows the data (change one type in `info`, the card changes)
  info <- list(threshold = parquet_info(file.path(s$out, "threshold.parquet")))
  info$threshold$types[info$threshold$columns == "value"] <- "HUGEINT"
  shown <- schema_card_lines(info, data.frame(search_status = "ok"),
                             meanings = HF_COLUMN_MEANINGS["threshold"])
  expect_match(paste(shown, collapse = "\n"), "| `value` | HUGEINT |", fixed = TRUE)
  expect_snapshot(cat(shown, sep = "\n"))
  # the per-star file's layout
  expect_match(txt, "### `cadences_by_star.bin`", fixed = TRUE)
  expect_match(txt, "each star is its own zstd-compressed parquet file", fixed = TRUE)
  expect_match(txt, "the 1 stars with `search_status` `no_good_rows` have no range", fixed = TRUE)
  expect_match(txt, "| `flux_err` | DOUBLE |", fixed = TRUE)
  expect_identical(s$res$blob$types[["time"]], "DOUBLE")
  expect_false(any(is_private_text(card)))
})

# issue 12: column types are read from the parquet schema, not by a query. The
# labels must be the ones DuckDB's DESCRIBE gives (the card shows them).
test_that("parquet_schema_types gives DuckDB's labels and refuses types it does not know", {
  p <- withr::local_tempfile(fileext = ".parquet")
  nanoparquet::write_parquet(
    data.frame(a = 1.5, b = 2L, c = TRUE, d = "x", e = 2^40), p)
  got <- parquet_schema_types(p)
  con <- DBI::dbConnect(duckdb::duckdb())
  withr::defer(DBI::dbDisconnect(con, shutdown = TRUE))
  want <- DBI::dbGetQuery(con, sprintf("DESCRIBE SELECT * FROM read_parquet('%s')", p))
  expect_identical(got, stats::setNames(want$column_type, want$column_name))
  expect_identical(unname(got), c("DOUBLE", "INTEGER", "BOOLEAN", "VARCHAR", "DOUBLE"))
  # a Date is INT32 with a DATE logical type: not a label this function knows
  d <- withr::local_tempfile(fileext = ".parquet")
  nanoparquet::write_parquet(data.frame(day = as.Date("2026-01-01")), d)
  expect_error(parquet_schema_types(d), "day")
})

test_that("star_blob_types reads the types of the first star's file", {
  s <- make_hf_stage(withr::local_tempdir())
  stars <- as.data.frame(nanoparquet::read_parquet(file.path(s$out, "stars.parquet")))
  types <- star_blob_types(file.path(s$out, STAR_BLOB_NAME), stars)
  expect_identical(types, c(time = "DOUBLE", flux = "DOUBLE", flux_err = "DOUBLE"))
})

test_that("config, R and the upload script agree on repo and forbidden strings", {
  script <- file.path(project_root, "scripts", "upload_hf.sh")
  line <- grep('^DEFAULT_REPO=', readLines(script), value = TRUE)
  expect_match(line, sprintf('"%s"', CONFIG$hf_repo), fixed = TRUE)
  out <- system2("bash", c("-c", shQuote(sprintf(
    'eval "$(grep -E \'^P[123]=\' %s)"; printf "%%s\\n" "$P1" "$P2" "$P3"', shQuote(script)))),
    stdout = TRUE)
  expect_identical(out, HF_FORBIDDEN)
  expect_identical(CONFIG$hf_row_group, 98304L)
  expect_identical(CONFIG$hf_star_columns, STAR_BLOB_COLUMNS)
})

test_that("the positive-control tables are staged, described, and their meanings match the pipeline", {
  expect_true(all(HF_CONTROL_TABLES %in% HF_SMALL_TABLES))
  # the controls table's columns are set in one place (R/control.R); the card follows them
  expect_identical(names(HF_COLUMN_MEANINGS$controls), CONTROL_COLUMNS)
  expect_identical(names(HF_COLUMN_MEANINGS$control_signals), names(HF_COLUMN_MEANINGS$signals))
  root <- withr::local_tempdir()
  s <- make_hf_stage(root)
  m <- read_hf_manifest(file.path(s$out, "MANIFEST.csv"))
  expect_true(all(paste0(HF_CONTROL_TABLES, ".parquet") %in% m$file))
  card <- paste(readLines(file.path(s$out, "README.md")), collapse = "\n")
  expect_match(card, "positive control", fixed = TRUE)
  expect_match(card, "### `controls.parquet`", fixed = TRUE)
  # a staging input without the control tables is refused, not staged without them
  file.remove(file.path(s$input, "controls.parquet"))
  expect_error(stage_hf(s$input, file.path(root, "o2"), "owner/name", 98L, row_group = 2048L),
               "controls.parquet")
})
