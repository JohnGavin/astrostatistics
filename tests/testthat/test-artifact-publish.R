testthat::local_edition(3)

# scripts/stage_artifact_publish.R and R/artifact_publish.R: check the built
# artifact folder, say what changed since the last publish, copy it to a folder the
# Artifact tool can publish, and write the files map. A fixture folder in tempdir
# stands in for the real build; artifact_problems() (tested on its own) is stubbed
# to "no problems" so each test isolates the check it names.

no_problems <- function(dir, allow_path) data.frame(check = character(), file = character(), detail = character(), stringsAsFactors = FALSE)

# A project root holding a tiny built folder: index.html, a script, a table, packed
# light-curve chunks (the real packer, tiny budget -> several chunks) and lc_index.json.
make_publish_fixture <- function() {
  root <- withr::local_tempdir(.local_envir = parent.frame())
  folder <- file.path(root, ARTIFACT_DIR)
  dir.create(file.path(folder, "lib"), recursive = TRUE)
  dir.create(file.path(folder, "data"))
  writeLines("<p>page</p>", file.path(folder, "index.html"))
  writeLines("export const a = 1;", file.path(folder, "lib", "a.js"))
  writeLines('{"n":1,"columns":{"x":[1]}}', file.path(folder, "data", "stars.json"))
  cad <- rbind(
    data.frame(tic_id = 11, time = 3990 + (0:4) * 0.007, flux = 100 + (0:4) / 7),
    data.frame(tic_id = 22, time = 3991 + (0:2) * 0.007, flux = 50 + (0:2) / 3),
    data.frame(tic_id = 33, time = 3992 + (0:3) * 0.007, flux = 70 + (0:3) / 5))
  pq <- file.path(root, "lc.parquet")
  nanoparquet::write_parquet(cad, pq)
  artifact_pack_lightcurves(pq, file.path(folder, "data"), tics = c(11, 22, 33), bin_minutes = 10, chunk_bytes = 80)
  list(root = root, folder = folder, dest = file.path(withr::local_tempdir(.local_envir = parent.frame()), "publish"),
       record = file.path(root, ARTIFACT_RECORD_CSV))
}

stage <- function(fx, ..., dest = fx$dest) {
  stage_artifact_publish(fx$root, dest, folder = fx$folder, record_csv = fx$record, problems_fn = no_problems, quiet = TRUE, ...)
}

read_map <- function(dest) jsonlite::fromJSON(file.path(dest, "files_map.json"), simplifyVector = FALSE)

rewrite_chunk <- function(fx, name, fn) {
  f <- file.path(fx$folder, "data", name)
  j <- jsonlite::read_json(f)
  j <- fn(j)
  writeBin(charToRaw(sprintf('{"encoding":"%s","bytes":%d,"data":"%s"}', j$encoding, as.integer(j$bytes), j$data)), f)
}

test_that("a clean folder exits 0, is copied, and the files map names every file but index.html", {
  fx <- make_publish_fixture()
  r <- stage(fx)
  expect_identical(r$status, 0L)
  all_files <- list.files(fx$folder, recursive = TRUE, all.files = TRUE)
  expect_true(file.exists(file.path(fx$dest, "index.html")))
  expect_true(all(file.exists(file.path(fx$dest, all_files))))
  m <- read_map(fx$dest)
  expect_setequal(names(m), setdiff(all_files, "index.html"))
  expect_true(all(vapply(m, identical, logical(1), "") == FALSE))
  expect_identical(unlist(m, use.names = FALSE), names(m))   # published path = path under dest
  expect_true("data/lc_001.json" %in% names(m))
  expect_setequal(r$new, all_files)                          # no record yet: everything is new
  expect_length(r$changed, 0)
  expect_length(r$removed, 0)
})

test_that("a planted .bin fails the stage (exit 1) and nothing is copied", {
  fx <- make_publish_fixture()
  writeLines("x", file.path(fx$folder, "data", "lc_099.bin"))
  r <- stage(fx)
  expect_identical(r$status, 1L)
  expect_match(paste(r$problems, collapse = "\n"), "lc_099.bin")
  expect_false(dir.exists(fx$dest))
})

test_that("a chunk with a character outside base64 fails", {
  fx <- make_publish_fixture()
  rewrite_chunk(fx, "lc_001.json", function(j) {
    j$data <- paste0(substr(j$data, 1, 4), "!", substr(j$data, 6, nchar(j$data)))
    j
  })
  r <- stage(fx)
  expect_identical(r$status, 1L)
  expect_match(paste(r$problems, collapse = "\n"), "lc_001.json.*base64")
})

test_that("a chunk whose bytes disagrees with its data, or with lc_index.json, fails", {
  fx <- make_publish_fixture()
  rewrite_chunk(fx, "lc_001.json", function(j) {
    j$bytes <- j$bytes + 4L
    j
  })
  r <- stage(fx)
  expect_identical(r$status, 1L)
  expect_match(paste(r$problems, collapse = "\n"), "lc_001.json")
  # data and bytes agree with each other but not with the index
  fx2 <- make_publish_fixture()
  idx <- file.path(fx2$folder, "data", "lc_index.json")
  txt <- paste(readLines(idx, warn = FALSE), collapse = "")
  j <- jsonlite::read_json(idx)
  b <- j$chunks[[1]]$bytes
  txt <- sub(sprintf('"bytes":%s', format(b, scientific = FALSE)), sprintf('"bytes":%s', format(b + 8, scientific = FALSE)), txt, fixed = TRUE)
  writeLines(txt, idx)
  r2 <- stage(fx2)
  expect_identical(r2$status, 1L)
  expect_match(paste(r2$problems, collapse = "\n"), "lc_index.json")
})

test_that("a chunk with extra or missing keys fails", {
  fx <- make_publish_fixture()
  f <- file.path(fx$folder, "data", "lc_001.json")
  j <- jsonlite::read_json(f)
  writeBin(charToRaw(sprintf('{"encoding":"%s","bytes":%d,"data":"%s","note":"x"}', j$encoding, j$bytes, j$data)), f)
  r <- stage(fx)
  expect_identical(r$status, 1L)
  expect_match(paste(r$problems, collapse = "\n"), "lc_001.json.*keys")
})

test_that("a file over 16 MB, or more than 255 files, fails; the limits are the host's own", {
  fx <- make_publish_fixture()
  r <- stage(fx, limits = list(total_bytes = 64e6, text_file_bytes = 20, binary_file_bytes = 15e6, files = 255))
  expect_identical(r$status, 1L)
  expect_match(paste(r$problems, collapse = "\n"), "over the .*file limit")
  fx2 <- make_publish_fixture()
  r2 <- stage(fx2, limits = list(total_bytes = 64e6, text_file_bytes = 16e6, binary_file_bytes = 15e6, files = 3))
  expect_identical(r2$status, 1L)
  expect_match(paste(r2$problems, collapse = "\n"), "files")
})

test_that("artifact_problems() findings fail the stage and are listed", {
  fx <- make_publish_fixture()
  one <- function(dir, allow_path) data.frame(check = "link", file = "index.html", detail = "a planted link fault", stringsAsFactors = FALSE)
  r <- stage_artifact_publish(fx$root, fx$dest, folder = fx$folder, record_csv = fx$record, problems_fn = one, quiet = TRUE)
  expect_identical(r$status, 1L)
  expect_match(paste(r$problems, collapse = "\n"), "a planted link fault")
})

test_that("a file changed since the record is CHANGED, a new one NEW, the rest UNCHANGED", {
  fx <- make_publish_fixture()
  rec <- record_artifact_publish("v-one", fx$folder, fx$record, source = "live")
  expect_identical(rec$status, 0L)
  writeLines("export const a = 2;", file.path(fx$folder, "lib", "a.js"))
  writeLines("export const b = 1;", file.path(fx$folder, "lib", "b.js"))
  r <- stage(fx)
  expect_identical(r$status, 0L)
  expect_identical(r$changed, "lib/a.js")
  expect_identical(r$new, "lib/b.js")
  expect_true(all(c("index.html", "data/stars.json", "data/lc_001.json") %in% r$unchanged))
  expect_false("lib/a.js" %in% r$unchanged)
  expect_length(r$removed, 0)
})

test_that("a file removed since the record is null in the files map and listed REMOVED", {
  fx <- make_publish_fixture()
  record_artifact_publish("v-one", fx$folder, fx$record, source = "live")
  file.remove(file.path(fx$folder, "lib", "a.js"))
  r <- stage(fx)
  expect_identical(r$status, 0L)
  expect_identical(r$removed, "lib/a.js")
  m <- read_map(fx$dest)
  expect_true("lib/a.js" %in% names(m))
  expect_null(m[["lib/a.js"]])
  expect_match(paste(readLines(file.path(fx$dest, "files_map.json"), warn = FALSE), collapse = "\n"), '"lib/a.js": null', fixed = TRUE)
  expect_false(file.exists(file.path(fx$dest, "lib", "a.js")))
})

test_that("after a record, an unchanged folder is all UNCHANGED", {
  fx <- make_publish_fixture()
  record_artifact_publish("v-one", fx$folder, fx$record, source = "live")
  r <- stage(fx)
  expect_identical(r$status, 0L)
  expect_length(r$changed, 0)
  expect_length(r$new, 0)
  expect_length(r$removed, 0)
  expect_setequal(r$unchanged, list.files(fx$folder, recursive = TRUE, all.files = TRUE))
})

test_that("the comparison is with the latest recorded version, not an older one", {
  fx <- make_publish_fixture()
  record_artifact_publish("v-one", fx$folder, fx$record, source = "live")
  writeLines("export const a = 2;", file.path(fx$folder, "lib", "a.js"))
  record_artifact_publish("v-two", fx$folder, fx$record, source = "live")
  r <- stage(fx)
  expect_length(r$changed, 0)
  rec <- utils::read.csv(fx$record, stringsAsFactors = FALSE, colClasses = "character")
  expect_identical(names(rec), c("file", "bytes", "sha256", "published_utc", "version_id"))
  expect_setequal(unique(rec$version_id), c("v-one", "v-two"))
})

test_that("a version id recorded twice is refused (exit 2) and nothing is appended", {
  fx <- make_publish_fixture()
  record_artifact_publish("v-one", fx$folder, fx$record, source = "live")
  n <- nrow(utils::read.csv(fx$record))
  again <- record_artifact_publish("v-one", fx$folder, fx$record, source = "live")
  expect_identical(again$status, 2L)
  expect_identical(nrow(utils::read.csv(fx$record)), n)
  expect_identical(record_artifact_publish("", fx$folder, fx$record, source = "live")$status, 2L)
})

test_that("--dest inside the repo, or a non-empty --dest, exits 2 and writes nothing", {
  fx <- make_publish_fixture()
  inside <- file.path(fx$root, "out")
  r <- stage(fx, dest = inside)
  expect_identical(r$status, 2L)
  expect_false(dir.exists(inside))
  full <- withr::local_tempdir()
  writeLines("x", file.path(full, "keep.txt"))
  r2 <- stage(fx, dest = full)
  expect_identical(r2$status, 2L)
  expect_identical(list.files(full), "keep.txt")
  # an empty existing folder is fine
  empty <- withr::local_tempdir()
  expect_identical(stage(fx, dest = empty)$status, 0L)
})

test_that("a missing folder, or no way to compute sha256, exits 3 (could not decide)", {
  fx <- make_publish_fixture()
  r <- stage_artifact_publish(fx$root, fx$dest, folder = file.path(fx$root, "nowhere"), record_csv = fx$record, problems_fn = no_problems, quiet = TRUE)
  expect_identical(r$status, 3L)
  broken <- function(path) stop("no sha256 tool")
  r2 <- stage(fx, sha_fn = broken)
  expect_identical(r2$status, 3L)
  expect_false(dir.exists(fx$dest))
  expect_identical(record_artifact_publish("v-x", fx$folder, fx$record, source = "live", sha_fn = broken)$status, 3L)
  expect_identical(record_artifact_publish("v-x", file.path(fx$root, "nowhere"), fx$record, source = "live")$status, 3L)
})

test_that("a stage appends one run-log row with the folder's size", {
  fx <- make_publish_fixture()
  csv <- file.path(fx$root, "plans", "run_log.csv")
  r <- stage(fx, run_log_csv = csv, run_log_dir = file.path(fx$root, "data"))
  expect_identical(r$status, 0L)
  log <- utils::read.csv(csv, stringsAsFactors = FALSE)
  expect_identical(log$stage, ARTIFACT_PUBLISH_LOG_STAGE)
  expect_identical(log$step, "stage")
  expect_equal(log$bytes_out, sum(file.size(list.files(fx$folder, recursive = TRUE, all.files = TRUE, full.names = TRUE))))
  expect_gte(log$seconds_sum, 0)
})

# ---- --record hashes the staged copy, not the live folder (GitHub issue #1, review 15222) ------------
rec_files <- function(fx) utils::read.csv(fx$record, stringsAsFactors = FALSE, colClasses = "character")

test_that("record with a staged copy records the copy's hashes, exit 0, and names the source", {
  fx <- make_publish_fixture()
  expect_identical(stage(fx)$status, 0L)
  expect_true(file.exists(file.path(fx$dest, ARTIFACT_STAGED_MANIFEST)))
  rec <- record_artifact_publish("v-one", fx$folder, fx$record, staged = fx$dest, quiet = TRUE)
  expect_identical(rec$status, 0L)
  expect_match(rec$message, "from the staged copy")
  expect_no_match(rec$message, "WARNING")
  got <- rec_files(fx)
  want <- artifact_hash_table(fx$dest)
  want <- want[!want$file %in% ARTIFACT_DEST_NON_ARTIFACT, ]
  expect_setequal(got$file, want$file)
  expect_identical(got$sha256[match(want$file, got$file)], want$sha256)
  expect_identical(got$bytes[match(want$file, got$file)], format(want$bytes, scientific = FALSE, trim = TRUE))
  expect_identical(unique(got$version_id), "v-one")
})

test_that("record has no silent default: no staged folder is exit 2; the live folder needs source = 'live' and is named", {
  fx <- make_publish_fixture()
  r <- record_artifact_publish("v-one", fx$folder, fx$record, quiet = TRUE)
  expect_identical(r$status, 2L)
  expect_match(r$message, "needs the staged folder")
  expect_false(file.exists(fx$record))
  stage(fx)
  expect_identical(record_artifact_publish("v-one", fx$folder, fx$record, source = "live", staged = fx$dest, quiet = TRUE)$status, 2L)
  expect_identical(record_artifact_publish("v-one", fx$folder, fx$record, source = "nowhere", quiet = TRUE)$status, 2L)
  live <- record_artifact_publish("v-one", fx$folder, fx$record, source = "live", quiet = TRUE)
  expect_identical(live$status, 0L)
  expect_match(live$message, "from the live folder")
})

test_that("a live folder that moved on after staging does not block the record: the copy is recorded, the message has a note", {
  fx <- make_publish_fixture()
  expect_identical(stage(fx)$status, 0L)
  writeLines("export const a = 999;", file.path(fx$folder, "lib", "a.js"))
  writeLines("x", file.path(fx$folder, "lib", "extra.js"))
  file.remove(file.path(fx$folder, "data", "stars.json"))
  rec <- record_artifact_publish("v-one", fx$folder, fx$record, staged = fx$dest, quiet = TRUE)
  expect_identical(rec$status, 0L)
  expect_match(rec$message, "\nWARNING: the live folder differs from what was published")
  expect_match(rec$message, "lib/a.js differs")
  expect_match(rec$message, "lib/extra.js is in the live folder")
  got <- rec_files(fx)
  expect_true("data/stars.json" %in% got$file)
  expect_false("lib/extra.js" %in% got$file)
  expect_identical(got$sha256[got$file == "lib/a.js"], file_sha256(file.path(fx$dest, "lib", "a.js")))
  # the next stage sees the moved-on live folder as changed since this publish
  r <- stage(fx, dest = file.path(withr::local_tempdir(), "p2"))
  expect_true("lib/a.js" %in% r$changed)
})

test_that("an edited staged copy, or a file added to it, is exit 3, with the reason, and nothing is recorded", {
  fx <- make_publish_fixture()
  stage(fx)
  writeLines("tampered", file.path(fx$dest, "lib", "a.js"))
  r <- record_artifact_publish("v-1", fx$folder, fx$record, staged = fx$dest, quiet = TRUE)
  expect_identical(r$status, 3L)
  expect_match(r$message, "INDETERMINATE: the staged copy no longer matches its manifest.*stage and publish again.*lib/a.js differs")
  fx2 <- make_publish_fixture()
  stage(fx2)
  writeLines("x", file.path(fx2$dest, "lib", "added.js"))
  r2 <- record_artifact_publish("v-2", fx2$folder, fx2$record, staged = fx2$dest, quiet = TRUE)
  expect_identical(r2$status, 3L)
  expect_match(r2$message, "lib/added.js is in the staged copy but not in the manifest")
  expect_false(file.exists(fx$record))
  expect_false(file.exists(fx2$record))
})

test_that("a staged folder with no manifest, or a missing one, is exit 3 with the reason and no record", {
  fx <- make_publish_fixture()
  stage(fx)
  file.remove(file.path(fx$dest, ARTIFACT_STAGED_MANIFEST))
  r <- record_artifact_publish("v-1", fx$folder, fx$record, staged = fx$dest, quiet = TRUE)
  expect_identical(r$status, 3L)
  expect_match(r$message, "INDETERMINATE: .* has no staged_hashes.csv; stage and publish again")
  r2 <- record_artifact_publish("v-1", fx$folder, fx$record, staged = file.path(fx$root, "nowhere"), quiet = TRUE)
  expect_identical(r2$status, 3L)
  expect_match(r2$message, "the staged folder .* does not exist")
  expect_false(file.exists(fx$record))
})

test_that("a malformed manifest (wrong columns, unreadable, a file listed twice) is exit 3 with the reason", {
  fx <- make_publish_fixture()
  stage(fx)
  m <- file.path(fx$dest, ARTIFACT_STAGED_MANIFEST)
  good <- readLines(m)
  writeLines(c("name,size,hash", "a,1,x"), m)
  r <- record_artifact_publish("v-1", fx$folder, fx$record, staged = fx$dest, quiet = TRUE)
  expect_identical(r$status, 3L)
  expect_match(r$message, "cannot be read as a hash manifest")
  writeLines(character(), m)
  expect_match(record_artifact_publish("v-1", fx$folder, fx$record, staged = fx$dest, quiet = TRUE)$message, "cannot be read as a hash manifest")
  writeLines(c(good, good[2]), m)
  r3 <- record_artifact_publish("v-1", fx$folder, fx$record, staged = fx$dest, quiet = TRUE)
  expect_identical(r3$status, 3L)
  expect_match(r3$message, "lists the same file more than once")
  expect_false(file.exists(fx$record))
})

test_that("odd bytes in the manifest do not reach the record: the rows come from the freshly hashed copy", {
  fx <- make_publish_fixture()
  stage(fx)
  m <- file.path(fx$dest, ARTIFACT_STAGED_MANIFEST)
  man <- utils::read.csv(m, colClasses = "character")
  man$bytes <- "not-a-number"
  utils::write.csv(man, m, row.names = FALSE)
  r <- record_artifact_publish("v-1", fx$folder, fx$record, staged = fx$dest, quiet = TRUE)
  expect_identical(r$status, 0L)
  got <- rec_files(fx)
  expect_false(anyNA(suppressWarnings(as.numeric(got$bytes))))
  expect_identical(got$bytes[got$file == "index.html"], as.character(file.size(file.path(fx$dest, "index.html"))))
})

test_that("an empty staged copy with a header-only manifest is exit 3 (nothing to record), not a crash", {
  fx <- make_publish_fixture()
  dir.create(fx$dest)
  writeLines("\"file\",\"bytes\",\"sha256\"", file.path(fx$dest, ARTIFACT_STAGED_MANIFEST))
  r <- record_artifact_publish("v-1", fx$folder, fx$record, staged = fx$dest, quiet = TRUE)
  expect_identical(r$status, 3L)
  expect_match(r$message, "holds no files, so there is nothing to record")
  expect_false(file.exists(fx$record))
})

test_that("a sha256 failure on the staged copy shows the real error text, not a flattened data frame", {
  fx <- make_publish_fixture()
  stage(fx)
  boom_on_copy <- function(path) if (startsWith(path, fx$dest)) stop("copy hash boom") else file_sha256(path)
  r <- record_artifact_publish("v-1", fx$folder, fx$record, staged = fx$dest, sha_fn = boom_on_copy, quiet = TRUE)
  expect_identical(r$status, 3L)
  expect_match(r$message, "could not take sha256 of the staged copy: .*copy hash boom")
  boom_on_live <- function(path) if (startsWith(path, fx$folder)) stop("live hash boom") else file_sha256(path)
  r2 <- record_artifact_publish("v-2", fx$folder, fx$record, staged = fx$dest, sha_fn = boom_on_live, quiet = TRUE)
  expect_identical(r2$status, 0L)   # the live folder is only compared
  expect_match(r2$message, "\nWARNING: the live folder could not be hashed to compare it: .*live hash boom")
})

test_that("a live file that changes while it is copied is exit 3 and names it; an unhashable staged copy is exit 3", {
  fx <- make_publish_fixture()
  seen <- 0L
  racy <- function(path) {
    if (basename(path) == "a.js") {
      seen <<- seen + 1L
      if (seen == 2L) return(strrep("0", 64))
    }
    file_sha256(path)
  }
  r <- stage(fx, sha_fn = racy)
  expect_identical(r$status, 3L)
  expect_match(r$problems, "the live folder changed while it was copied: .*lib/a.js differs between the live folder and the staged copy")
  expect_false(file.exists(file.path(fx$dest, ARTIFACT_STAGED_MANIFEST)))
  fx2 <- make_publish_fixture()
  no_copy <- function(path) if (startsWith(path, fx2$dest)) stop("copy boom") else file_sha256(path)
  r2 <- stage(fx2, sha_fn = no_copy)
  expect_identical(r2$status, 3L)
  expect_match(r2$problems, "could not take sha256 of the staged copy: .*copy boom")
})

test_that("a manifest or map that cannot be written is exit 3, not an uncaught error", {
  skip_if(identical(Sys.info()[["user"]], "root"), "a read-only folder does not stop root")
  fx <- make_publish_fixture()
  lock <- function(path) {
    if (startsWith(path, fx$dest)) Sys.chmod(fx$dest, "555")
    file_sha256(path)
  }
  withr::defer(Sys.chmod(fx$dest, "755"))
  r <- stage(fx, sha_fn = lock)
  expect_identical(r$status, 3L)
  expect_match(r$problems, "could not write the manifest or the files map into")
})

test_that("a build folder that holds staged_hashes.csv or files_map.json is refused (exit 1, a definite finding) and nothing is copied", {
  for (name in ARTIFACT_DEST_NON_ARTIFACT) {
    fx <- make_publish_fixture()
    writeLines("planted", file.path(fx$folder, name))
    r <- stage(fx)
    expect_identical(r$status, 1L)
    expect_match(r$problems, paste0("holds ", name, ", a name the stage writes itself"), fixed = FALSE)
    expect_false(dir.exists(fx$dest))
  }
})

# ---- the script: exit codes through a real Rscript ----------------------------------------------------
# A scratch copy of the project (config, R/, the script) so nothing real is touched.
scratch_publish_project <- function(env = parent.frame()) {
  root <- withr::local_tempdir(.local_envir = env)
  file.copy(file.path(project_root, "config.R"), root)
  file.copy(file.path(project_root, "R"), root, recursive = TRUE)
  dir.create(file.path(root, "scripts"))
  file.copy(file.path(project_root, "scripts", "stage_artifact_publish.R"), file.path(root, "scripts"))
  root
}
run_stage_script <- function(root, args) {
  processx::run(file.path(R.home("bin"), "Rscript"), c("--vanilla", file.path(root, "scripts", "stage_artifact_publish.R"), args),
                wd = root, error_on_status = FALSE)
}
# The scratch project plus a small built folder, and a file sourced last that replaces
# artifact_problems() with "no problems" (the checks are tested on their own).
scratch_project_with_artifact <- function(env = parent.frame()) {
  root <- scratch_publish_project(env)
  writeLines("artifact_problems <- function(dir, allow_path) data.frame(check = character(), file = character(), detail = character())",
             file.path(root, "R", "zz_no_problems.R"))
  folder <- file.path(root, ARTIFACT_DIR)
  dir.create(file.path(folder, "lib"), recursive = TRUE)
  writeLines("<p>page</p>", file.path(folder, "index.html"))
  writeLines("export const a = 1;", file.path(folder, "lib", "a.js"))
  root
}

test_that("the script exits 2 on usage errors and on a --dest inside the repo, 3 on a missing folder", {
  root <- scratch_publish_project()
  expect_identical(run_stage_script(root, character())$status, 2L)
  expect_identical(run_stage_script(root, c("--dest"))$status, 2L)
  expect_identical(run_stage_script(root, c("--dest", file.path(withr::local_tempdir(), "p"), "--bogus"))$status, 2L)
  inside <- run_stage_script(root, c("--dest", file.path(root, "out")))
  expect_identical(inside$status, 2L)
  missing <- run_stage_script(root, c("--dest", file.path(withr::local_tempdir(), "p")))
  expect_identical(missing$status, 3L, info = missing$stderr)
  expect_match(paste(missing$stdout, missing$stderr), "INDETERMINATE")
  expect_identical(run_stage_script(root, c("--record"))$status, 2L)
})

test_that("the script: --record with --dest records the staged copy (exit 0); a tampered copy is exit 3 and writes no record; no --dest is exit 2", {
  root <- scratch_project_with_artifact()
  dest <- file.path(withr::local_tempdir(), "publish")
  staged <- run_stage_script(root, c("--dest", dest))
  expect_identical(staged$status, 0L, info = paste(staged$stdout, staged$stderr))
  record <- file.path(root, ARTIFACT_RECORD_CSV)

  no_dest <- run_stage_script(root, c("--record", "v"))
  expect_identical(no_dest$status, 2L)
  expect_match(no_dest$stderr, "--dest is needed")
  expect_false(file.exists(record))

  # the live folder moves on after staging: recorded from the copy, with a note
  writeLines("export const a = 2;", file.path(root, ARTIFACT_DIR, "lib", "a.js"))
  # the staged copy is edited after staging: refused
  writeLines("tampered", file.path(dest, "lib", "a.js"))
  bad <- run_stage_script(root, c("--record", "v", "--dest", dest))
  expect_identical(bad$status, 3L, info = paste(bad$stdout, bad$stderr))
  expect_match(paste(bad$stdout, bad$stderr), "the staged copy no longer matches its manifest")
  expect_false(file.exists(record))

  writeLines("export const a = 1;", file.path(dest, "lib", "a.js"))
  ok <- run_stage_script(root, c("--record", "v", "--dest", dest))
  expect_identical(ok$status, 0L, info = paste(ok$stdout, ok$stderr))
  expect_match(ok$stdout, "from the staged copy")
  expect_match(ok$stdout, "\nWARNING: the live folder differs from what was published")
  expect_match(ok$stderr, "WARNING: the live folder differs from what was published")
  got <- utils::read.csv(record, stringsAsFactors = FALSE, colClasses = "character")
  expect_identical(got$sha256[got$file == "lib/a.js"], file_sha256(file.path(dest, "lib", "a.js")))
})

test_that("a differing live folder prints a WARNING line on stderr as well as in the message", {
  fx <- make_publish_fixture()
  stage(fx)
  writeLines("export const a = 999;", file.path(fx$folder, "lib", "a.js"))
  msgs <- testthat::capture_messages(rec <- record_artifact_publish("v-1", fx$folder, fx$record, staged = fx$dest, quiet = FALSE))
  expect_identical(rec$status, 0L)
  expect_true(any(grepl("^WARNING: the live folder differs", msgs)))
  expect_true(any(grepl("^WARNING: the live folder differs", strsplit(rec$message, "\n")[[1]])))
})

test_that("a missing live folder does not refuse a staged record: it is a WARNING note; source = 'live' still exits 3", {
  fx <- make_publish_fixture()
  stage(fx)
  unlink(fx$folder, recursive = TRUE)
  rec <- record_artifact_publish("v-1", fx$folder, fx$record, staged = fx$dest, quiet = TRUE)
  expect_identical(rec$status, 0L)
  expect_match(rec$message, "\nWARNING: the live folder .* does not exist")
  expect_true(file.exists(fx$record))
  live <- record_artifact_publish("v-2", fx$folder, fx$record, source = "live", quiet = TRUE)
  expect_identical(live$status, 3L)
  expect_match(live$message, "the folder .* does not exist")
})

test_that("a record file that cannot be written is exit 3 with a message and leaves no partial record", {
  skip_on_os("windows")
  skip_if(identical(Sys.info()[["user"]], "root"), "a read-only folder does not stop root")
  fx <- make_publish_fixture()
  stage(fx)
  dir.create(dirname(fx$record))
  Sys.chmod(dirname(fx$record), "555")
  withr::defer(Sys.chmod(dirname(fx$record), "755"))
  r <- record_artifact_publish("v-1", fx$folder, fx$record, staged = fx$dest, quiet = TRUE)
  expect_identical(r$status, 3L)
  expect_match(r$message, "INDETERMINATE: could not write the record")
  expect_identical(list.files(dirname(fx$record), all.files = TRUE, no.. = TRUE), character())
})

test_that("staged must be one non-empty string, else exit 2", {
  fx <- make_publish_fixture()
  for (bad in list("", NA_character_, c("a", "b"), 3, character())) {
    r <- record_artifact_publish("v-1", fx$folder, fx$record, staged = bad, quiet = TRUE)
    expect_identical(r$status, 2L)
    expect_match(r$message, "staged folder")
  }
  expect_false(file.exists(fx$record))
})

test_that("a literal NA hash in the manifest is named as a missing hash, exit 3", {
  fx <- make_publish_fixture()
  stage(fx)
  m <- file.path(fx$dest, ARTIFACT_STAGED_MANIFEST)
  man <- utils::read.csv(m, colClasses = "character")
  man$sha256[man$file == "lib/a.js"] <- NA
  utils::write.csv(man, m, row.names = FALSE)
  r <- record_artifact_publish("v-1", fx$folder, fx$record, staged = fx$dest, quiet = TRUE)
  expect_identical(r$status, 3L)
  expect_match(r$message, "manifest has a missing hash for lib/a.js")
  expect_false(file.exists(fx$record))
})

test_that("a .DS_Store in --dest or in the live build is ignored when comparing, and never recorded", {
  fx <- make_publish_fixture()
  expect_identical(stage(fx)$status, 0L)
  writeLines("junk", file.path(fx$folder, ".DS_Store"))   # Finder adds it to the live build after staging
  writeLines("finder", file.path(fx$dest, ".DS_Store"))
  writeLines("finder", file.path(fx$dest, "lib", ".DS_Store"))
  rec <- record_artifact_publish("v-1", fx$folder, fx$record, staged = fx$dest, quiet = TRUE)
  expect_identical(rec$status, 0L, info = rec$message)
  expect_no_match(rec$message, "WARNING")
  expect_false(any(grepl("DS_Store", rec_files(fx)$file)))
})

test_that("the script: --record with --dest and --build is exit 2", {
  root <- scratch_project_with_artifact()
  r <- run_stage_script(root, c("--record", "v", "--dest", file.path(withr::local_tempdir(), "p"), "--build"))
  expect_identical(r$status, 2L)
  expect_match(r$stderr, "--build goes with staging")
})

test_that("the script maps any uncaught R error to exit 3, never 1", {
  root <- scratch_project_with_artifact()
  writeLines("stage_artifact_publish <- function(...) stop(\"boom\")", file.path(root, "R", "zz_boom.R"))
  r <- run_stage_script(root, c("--dest", file.path(withr::local_tempdir(), "p")))
  expect_identical(r$status, 3L, info = r$stderr)
  expect_match(r$stderr, "boom")
})
