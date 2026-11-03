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
  # a fake `curl` for the prefix check: prints the HTTP status in FAKE_CURL_CODE
  # (default 404 = the folder is new) and records the URL it was asked
  writeLines(c(
    "#!/usr/bin/env bash",
    "for a in \"$@\"; do case \"$a\" in http*) echo \"$a\" >> \"$FAKE_HF_LOG.curl\";; esac; done",
    # a folder LISTING call (append mode; asked with -w '\n%{http_code}') gets the body in
    # FAKE_CURL_BODY, a newline and the code; the prefix check gets the code alone
    "listing=0; for a in \"$@\"; do case \"$a\" in *'%{http_code}'*) case \"$a\" in '\\n'*) listing=1;; esac;; esac; done",
    "if [ \"$listing\" = 1 ]; then printf '%s\\n%s' \"${FAKE_CURL_BODY:-[]}\" \"${FAKE_LIST_CODE:-${FAKE_CURL_CODE:-404}}\"; exit 0; fi",
    "printf '%s' \"${FAKE_CURL_CODE:-404}\""
  ), file.path(bin, "curl"))
  Sys.chmod(file.path(bin, "curl"), "755")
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

# ---- uploading into a NEW folder (ASTRO_HF_PREFIX, plans/0019-ccd-slice.md) -------

test_that("a prefix: the dry run lists every path under it, asks the Hub, and uploads nothing", {
  fake <- fake_hf()
  stage <- new_stage()
  r <- run_upload(stage, fake, env = c(ASTRO_HF_PREFIX = "ccd/s0098-cam1-ccd3-5k"))
  expect_identical(r$status, 0L)
  expect_match(r$stdout, "DRY RUN")
  expect_match(r$stdout, " ccd/s0098-cam1-ccd3-5k --repo-type dataset")
  expect_match(r$stdout, "remote check: prefix is new")
  written <- sub("^would write: ", "", grep("^would write: ", strsplit(r$stdout, "\n")[[1]], value = TRUE))
  staged <- list.files(stage, recursive = TRUE)
  expect_setequal(written, paste0("ccd/s0098-cam1-ccd3-5k/", staged))
  expect_true(all(startsWith(written, "ccd/s0098-cam1-ccd3-5k/")))
  expect_match(r$stdout, sprintf("%d paths, all under ccd/s0098-cam1-ccd3-5k/", length(staged)))
  expect_false(any(grepl("^upload", calls(fake))))
  # the Hub was asked about THIS folder of THIS repo
  asked <- readLines(paste0(fake$log, ".curl"))
  expect_identical(asked, "https://huggingface.co/api/datasets/JohnGavin/tess-qlp-s0098-prototype/tree/main/ccd/s0098-cam1-ccd3-5k")
})

test_that("APPLY=1 with a prefix uploads once, to that folder, when it is new", {
  fake <- fake_hf()
  stage <- new_stage()
  r <- run_upload(c(stage, "slice"), fake, env = c(APPLY = "1", ASTRO_HF_PREFIX = "ccd/x-5k"))
  expect_identical(r$status, 0L)
  up <- grep("^upload", calls(fake), value = TRUE)
  expect_length(up, 1L)
  expect_match(up, " ccd/x-5k --repo-type dataset --commit-message slice$")
})

test_that("a prefix that already exists on the Hub is refused (1), before any upload", {
  fake <- fake_hf()
  stage <- new_stage()
  for (apply in c("1", "0")) {
    r <- run_upload(stage, fake, env = c(APPLY = apply, ASTRO_HF_PREFIX = "ccd/x-5k", FAKE_CURL_CODE = "200"))
    expect_identical(r$status, 1L)
    expect_match(r$stderr, "already exists")
  }
  expect_false(any(grepl("^upload", calls(fake))))
})

test_that("a prefix that cannot be checked is INDETERMINATE (3) on APPLY=1 and a note on a dry run", {
  fake <- fake_hf()
  stage <- new_stage()
  r <- run_upload(stage, fake, env = c(APPLY = "1", ASTRO_HF_PREFIX = "ccd/x-5k", FAKE_CURL_CODE = "000"))
  expect_identical(r$status, 3L)
  expect_match(r$stderr, "INDETERMINATE")
  expect_false(any(grepl("^upload", calls(fake))))
  d <- run_upload(stage, fake, env = c(ASTRO_HF_PREFIX = "ccd/x-5k", FAKE_CURL_CODE = "503"))
  expect_identical(d$status, 0L)
  expect_match(d$stdout, "remote check: could not tell \\(HTTP 503\\)")
})

test_that("an unsafe prefix is a usage error (2): absolute, parent, empty part, odd characters", {
  fake <- fake_hf()
  stage <- new_stage()
  for (bad in c("/ccd/x", "ccd/", "../x", "ccd/../x", "ccd//x", ".", "..", "a b", "ccd/x;rm", "ccd/./x")) {
    r <- run_upload(stage, fake, env = c(ASTRO_HF_PREFIX = bad))
    expect_identical(r$status, 2L, info = bad)
  }
  # the same safe prefix passes
  expect_identical(run_upload(stage, fake, env = c(ASTRO_HF_PREFIX = "ccd/ok_1.2-x"))$status, 0L)
  expect_false(any(grepl("^upload", calls(fake))))
})

test_that("without a prefix nothing changes: the upload goes to the repo root and the Hub is not asked", {
  fake <- fake_hf()
  stage <- new_stage()
  r <- run_upload(stage, fake)
  expect_match(r$stdout, " \\. --repo-type dataset")
  expect_false(grepl("would write", r$stdout))
  expect_false(file.exists(paste0(fake$log, ".curl")))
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

# ---- append mode for sharded batches (ASTRO_HF_APPEND, ASTRO_HF_EXCLUDE_MANIFEST; plans/0020) ----

# A nested batch folder: by_star/shard-00001.bin, cadences/shard-00001.parquet and a MANIFEST.csv
new_batch <- function() {
  root <- withr::local_tempdir(.local_envir = parent.frame())
  files <- c("by_star/shard-00001.bin", "cadences/shard-00001.parquet")
  for (f in files) {
    dir.create(file.path(root, dirname(f)), showWarnings = FALSE, recursive = TRUE)
    writeBin(as.raw(1:50), file.path(root, f))
  }
  writeLines(c("file,sha256", paste0(files, ",", vapply(files, function(f) file_sha256(file.path(root, f)), ""))),
             file.path(root, "MANIFEST.csv"))
  root
}

test_that("append and exclude-manifest need a prefix (usage error 2)", {
  fake <- fake_hf()
  b <- new_batch()
  expect_identical(run_upload(b, fake, env = c(ASTRO_HF_APPEND = "1"))$status, 2L)
  expect_identical(run_upload(b, fake, env = c(ASTRO_HF_EXCLUDE_MANIFEST = "1"))$status, 2L)
  expect_false(any(grepl("^upload", calls(fake))))
})

test_that("without append an existing prefix is still refused", {
  fake <- fake_hf()
  b <- new_batch()
  r <- run_upload(b, fake, env = c(APPLY = "1", ASTRO_HF_PREFIX = "ccd/x", FAKE_CURL_CODE = "200"))
  expect_identical(r$status, 1L)
  expect_match(r$stderr, "already exists")
})

test_that("append: an existing prefix is accepted, the commit leaves the manifest out, only new paths are written", {
  fake <- fake_hf()
  b <- new_batch()
  env <- c(APPLY = "1", ASTRO_HF_PREFIX = "ccd/x", ASTRO_HF_APPEND = "1",
           ASTRO_HF_EXCLUDE_MANIFEST = "1", FAKE_CURL_CODE = "200",
           FAKE_CURL_BODY = "[{\"type\":\"file\",\"path\":\"ccd/x/cadences/shard-00000.parquet\",\"size\":5}]")
  r <- run_upload(c(b, "batch"), fake, env = env)
  expect_identical(r$status, 0L)
  up <- grep("^upload", calls(fake), value = TRUE)
  expect_length(up, 1L)
  expect_match(up, " ccd/x --repo-type dataset --commit-message batch --exclude MANIFEST.csv$")
  # the dry run lists the data files only
  d <- run_upload(b, fake, env = env[names(env) != "APPLY"])
  expect_identical(d$status, 0L)
  written <- sub("^would write: ", "", grep("^would write: ", strsplit(d$stdout, "\n")[[1]], value = TRUE))
  expect_setequal(written, c("ccd/x/by_star/shard-00001.bin", "ccd/x/cadences/shard-00001.parquet"))
  expect_match(d$stdout, "2 paths, all under ccd/x/")
  expect_match(d$stdout, "remote check: prefix exists \\(append mode")
})

test_that("append: a path that is already on the Hub refuses the whole upload (1), before any upload", {
  fake <- fake_hf()
  b <- new_batch()
  env <- c(APPLY = "1", ASTRO_HF_PREFIX = "ccd/x", ASTRO_HF_APPEND = "1", FAKE_CURL_CODE = "200",
           FAKE_CURL_BODY = "[{\"type\":\"file\",\"path\":\"ccd/x/by_star/shard-00001.bin\",\"size\":50}]")
  r <- run_upload(b, fake, env = env)
  expect_identical(r$status, 1L)
  expect_match(r$stderr, "ccd/x/by_star/shard-00001.bin already exists")
  expect_false(any(grepl("^upload", calls(fake))))
  # the same name in ANOTHER folder is not a clash
  env2 <- env
  env2[["FAKE_CURL_BODY"]] <- "[{\"type\":\"file\",\"path\":\"ccd/x/cadences/shard-00001.bin\",\"size\":50}]"
  expect_identical(run_upload(b, fake, env = env2)$status, 0L)
})

test_that("append: a listing that cannot be read is INDETERMINATE (3) on APPLY=1", {
  fake <- fake_hf()
  b <- new_batch()
  r <- run_upload(b, fake, env = c(APPLY = "1", ASTRO_HF_PREFIX = "ccd/x", ASTRO_HF_APPEND = "1",
                                   FAKE_CURL_CODE = "200", FAKE_LIST_CODE = "503"))
  expect_identical(r$status, 3L)
  expect_match(r$stderr, "could not list")
  expect_false(any(grepl("^upload", calls(fake))))
})

test_that("append: a new folder (404 on the listing) is fine", {
  fake <- fake_hf()
  b <- new_batch()
  r <- run_upload(b, fake, env = c(APPLY = "1", ASTRO_HF_PREFIX = "ccd/x", ASTRO_HF_APPEND = "1",
                                   FAKE_CURL_CODE = "200", FAKE_LIST_CODE = "404"))
  expect_identical(r$status, 0L)
})
