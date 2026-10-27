testthat::local_edition(3)

# Exit codes of scripts/upload_hf.sh, driven with a FAKE `hf` on PATH that only
# records its calls. Nothing here can reach Hugging Face.
upload_script <- function() file.path(project_root, "scripts", "upload_hf.sh")

# A directory holding a fake `hf`; returns list(bin, log).
fake_hf <- function() {
  root <- withr::local_tempdir(.local_envir = parent.frame())
  bin <- file.path(root, "bin")
  dir.create(bin)
  log <- file.path(root, "hf_calls.log")
  writeLines(c(
    "#!/usr/bin/env bash",
    "echo \"$@\" >> \"$FAKE_HF_LOG\"",
    "if [ \"$1\" = \"auth\" ] && [ \"$2\" = \"whoami\" ]; then exit \"${FAKE_WHOAMI_RC:-0}\"; fi",
    "if [ \"$1\" = \"upload\" ]; then exit \"${FAKE_UPLOAD_RC:-0}\"; fi",
    "exit 0"
  ), file.path(bin, "hf"))
  Sys.chmod(file.path(bin, "hf"), "755")
  list(bin = bin, log = log)
}

# Run the script. `with_hf = FALSE` leaves hf off PATH entirely.
run_upload <- function(args, fake, env = character(), with_hf = TRUE) {
  path <- if (with_hf) paste(fake$bin, "/usr/bin:/bin", sep = ":") else "/usr/bin:/bin"
  processx::run("bash", c(upload_script(), args),
                env = c("current", PATH = path, FAKE_HF_LOG = fake$log, env),
                error_on_status = FALSE)
}

calls <- function(fake) if (file.exists(fake$log)) readLines(fake$log) else character()

new_stage <- function() {
  root <- withr::local_tempdir(.local_envir = parent.frame())
  make_hf_stage(root)$out
}

test_that("usage errors exit 2", {
  fake <- fake_hf()
  expect_identical(run_upload(character(), fake)$status, 2L)
  expect_identical(run_upload(c("a", "b", "c"), fake)$status, 2L)
  expect_identical(length(calls(fake)), 0L)
  expect_snapshot(cat(run_upload(character(), fake)$stderr))
})

test_that("the default is a DRY RUN: exit 0, whoami checked, no upload call", {
  fake <- fake_hf()
  stage <- new_stage()
  r <- run_upload(stage, fake)
  expect_identical(r$status, 0L)
  expect_match(r$stdout, "DRY RUN")
  expect_match(r$stdout, "hf upload JohnGavin/tess-qlp-s0098-prototype")
  expect_match(r$stdout, "--repo-type dataset")
  expect_identical(calls(fake), "auth whoami")
  # APPLY other than 1 is still a dry run
  r2 <- run_upload(stage, fake, env = c(APPLY = "yes"))
  expect_identical(r2$status, 0L)
  expect_false(any(grepl("^upload", calls(fake))))
})

test_that("APPLY=1 uploads the whole directory once, in one commit, to the chosen repo", {
  fake <- fake_hf()
  stage <- new_stage()
  r <- run_upload(c(stage, "my message"), fake, env = c(APPLY = "1", ASTRO_HF_REPO = "someone/else"))
  expect_identical(r$status, 0L)
  up <- grep("^upload", calls(fake), value = TRUE)
  expect_length(up, 1L)
  expect_match(up, sprintf("^upload someone/else %s \\. --repo-type dataset --commit-message my message$",
                           gsub("([.])", "\\\\\\1", stage)))
  expect_identical(calls(fake)[1], "auth whoami") # whoami BEFORE the upload
})

test_that("a failing upload exits 1, not 0", {
  fake <- fake_hf()
  r <- run_upload(new_stage(), fake, env = c(APPLY = "1", FAKE_UPLOAD_RC = "1"))
  expect_identical(r$status, 1L)
})

test_that("whoami runs even when HF_TOKEN is set; an invalid credential is exit 3, token never shown", {
  fake <- fake_hf()
  stage <- new_stage()
  token <- "tok_not_a_real_token_12345"
  r <- run_upload(stage, fake, env = c(HF_TOKEN = token, FAKE_WHOAMI_RC = "1", APPLY = "1"))
  expect_identical(r$status, 3L)
  expect_identical(calls(fake), "auth whoami")
  expect_false(grepl(token, paste(r$stdout, r$stderr), fixed = TRUE))
  expect_match(r$stderr, "INDETERMINATE")
  # the same token with a working whoami: dry run, and the token is still not echoed
  ok <- run_upload(stage, fake, env = c(HF_TOKEN = token))
  expect_identical(ok$status, 0L)
  expect_false(grepl(token, paste(ok$stdout, ok$stderr), fixed = TRUE))
  expect_gte(sum(calls(fake) == "auth whoami"), 2L)
})

test_that("no hf CLI is exit 3 (never 0)", {
  fake <- fake_hf()
  r <- run_upload(new_stage(), fake, with_hf = FALSE)
  expect_identical(r$status, 3L)
  expect_match(r$stderr, "hf CLI")
  expect_snapshot(cat(r$stderr))
})

test_that("a staged file that no longer matches MANIFEST.csv is refused (1), without an upload", {
  fake <- fake_hf()
  stage <- new_stage()
  con <- file(file.path(stage, "stars.parquet"), "ab")
  writeBin(as.raw(0), con)
  close(con)
  r <- run_upload(stage, fake, env = c(APPLY = "1"))
  expect_identical(r$status, 1L)
  expect_match(r$stderr, "sha256 of stars.parquet")
  expect_snapshot(cat(r$stderr))
  expect_false(any(grepl("^upload", calls(fake))))
  # local failures do not wait for credentials: still 1 when whoami would fail
  expect_identical(run_upload(stage, fake, env = c(FAKE_WHOAMI_RC = "1"))$status, 1L)
})

test_that("a missing manifest, a missing file and an unlisted file are all refused (1)", {
  fake <- fake_hf()
  stage <- new_stage()
  file.remove(file.path(stage, "threshold.parquet"))
  r <- run_upload(stage, fake)
  expect_identical(r$status, 1L)
  expect_match(r$stderr, "threshold.parquet but it is not staged")
  stage2 <- new_stage()
  writeLines("extra", file.path(stage2, "notes.txt"))
  r2 <- run_upload(stage2, fake)
  expect_identical(r2$status, 1L)
  expect_match(r2$stderr, "notes.txt is staged but not listed")
  expect_snapshot(cat(r$stderr, r2$stderr))
  file.remove(file.path(stage2, "notes.txt"))
  file.remove(file.path(stage2, "MANIFEST.csv"))
  expect_identical(run_upload(stage2, fake)$status, 1L)
  expect_identical(run_upload(file.path(stage2, "nope"), fake)$status, 1L)
})

test_that("a staged file holding a path, user name or email is refused even with a matching manifest", {
  fake <- fake_hf()
  clean <- new_stage()
  expect_identical(run_upload(clean, fake)$status, 0L) # control: the clean stage passes
  for (planted in list(planted_path(), planted_user(), planted_email())) {
    stage <- new_stage()
    cat("\n", planted, "\n", file = file.path(stage, "README.md"), append = TRUE)
    refresh_manifest(stage) # hashes now match, so only the string scan can refuse
    r <- run_upload(stage, fake, env = c(APPLY = "1"))
    expect_identical(r$status, 1L)
    expect_match(r$stderr, "README.md contains a forbidden string")
    expect_false(grepl(planted, paste(r$stdout, r$stderr), fixed = TRUE)) # the string is not echoed
  }
  expect_false(any(grepl("^upload", calls(fake))))
})

test_that("the string scan reads parquet bytes too (an uncompressed column)", {
  fake <- fake_hf()
  stage <- new_stage()
  extra <- file.path(stage, "extra.parquet")
  write_parquet_ordered(data.frame(s = rep(planted_path(), 5)), extra,
                        row_group_size = 2048L, compression = "uncompressed")
  refresh_manifest(stage)
  r <- run_upload(stage, fake)
  expect_identical(r$status, 1L)
  expect_match(r$stderr, "extra.parquet contains a forbidden string")
})
