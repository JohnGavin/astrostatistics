testthat::local_edition(3)

# plans/0028-prereg-redownload.md: one download of the pre-registered record's ZIP, kept, read offline. No test touches the
# network: the ZIP is a small local file reached by a file:// address.
cfg_z <- stage_cfg(CONFIG, CONFIG_STAGES$prereg_zip)
JSON <- paste0('{"A": {"P": 3.18, "T0": 4000.5, "P_err": 0.00001, "epochs": [',
               '{"epoch": 109, "tc_btjd": 4345.5, "tc_utc_calendar": "2026-11-01 03:46:50.716", "tc_err": 0.002}]},',
               ' "B": {"P": 11.13, "T0": 4001.5, "epochs": [{"epoch": 31, "tc_btjd": 4350.5, "tc_utc_calendar": "2026-11-06 00:00:00"}]}}')

# a ZIP holding the member, in a temporary directory; returns the pieces a test needs
make_zip <- function(member = cfg_z$prereg_member, text = JSON) {
  skip_if(!nzchar(Sys.which("zip")), "no zip program")
  dir <- withr::local_tempdir(.local_envir = parent.frame())
  full <- file.path(dir, "src", member)
  dir.create(dirname(full), recursive = TRUE)
  writeLines(text, full)
  withr::with_dir(file.path(dir, "src"), utils::zip(file.path(dir, "rec.zip"), member, extras = "-q", zip = Sys.which("zip")))
  data_dir <- file.path(dir, "data")
  cfg <- utils::modifyList(cfg_z, list(data_dir = data_dir, run_log_csv = file.path(dir, "run_log.csv"),
                                       prereg_file_key = "rec.zip"))
  list(dir = dir, zip = file.path(dir, "rec.zip"), cfg = cfg, url = paste0("file://", file.path(dir, "rec.zip")))
}

test_that("the file's address is the record's own, with no metadata request, and the kept copy lives in the data tree", {
  expect_identical(prereg_zip_url(cfg_z), paste0(CONFIG$prereg_record_url, "/files/", CONFIG$prereg_file_key, "/content"))
  expect_match(prereg_zip_url(cfg_z), "^https://")
  expect_identical(prereg_zip_path(cfg_z), file.path(CONFIG$data_dir, "prereg", CONFIG$prereg_file_key))
})

test_that("one download, kept: cached afterwards, logged with sha256 and md5, never deleted, a failure not repeated", {
  z <- make_zip()
  f1 <- prereg_zip_fetch(z$cfg, z$url, git_sha = "abc123")
  expect_identical(f1$status, "fetched")
  expect_true(file.exists(f1$path))
  expect_equal(f1$sha256, file_sha256(z$zip))
  expect_equal(f1$md5, unname(tools::md5sum(z$zip)))
  expect_equal(f1$bytes, as.numeric(file.size(z$zip)))
  log <- utils::read.csv(z$cfg$run_log_csv, stringsAsFactors = FALSE)
  expect_equal(nrow(log), 1L)
  expect_identical(log$stage, z$cfg$prereg_zip_log_stage)
  expect_match(log$step, f1$sha256, fixed = TRUE)
  expect_match(log$step, f1$md5, fixed = TRUE)
  # the source is gone: a second call reads the kept copy and requests nothing, and adds no log row
  file.remove(z$zip)
  f2 <- prereg_zip_fetch(z$cfg, z$url, git_sha = "abc123")
  expect_identical(f2$status, "cached")
  expect_equal(f2$sha256, f1$sha256)
  expect_equal(nrow(utils::read.csv(z$cfg$run_log_csv)), 1L)
  expect_true(file.exists(f1$path))                                    # kept
  # the member can still be read from the kept copy
  expect_identical(prereg_zip_member_text(f2, z$cfg$prereg_member)$status, "ok")
  # a failed request writes nothing to the cache and is not repeated, even with a good address afterwards
  z2 <- make_zip()
  bad <- prereg_zip_fetch(z2$cfg, paste0("file://", file.path(z2$dir, "missing.zip")))
  expect_identical(bad$status, "request_failed")
  expect_false(file.exists(prereg_zip_path(z2$cfg)))
  expect_identical(prereg_zip_fetch(z2$cfg, z2$url)$status, "earlier_failure")
})

test_that("a non-https address and a reply over the size limit are refused, and nothing is kept", {
  z <- make_zip()
  expect_identical(prereg_zip_fetch(z$cfg, "http://example.org/x.zip")$status, "refused")
  expect_false(file.exists(prereg_zip_path(z$cfg)))
  small <- z$cfg
  small$prereg_zip_max_bytes <- 10
  r <- prereg_zip_fetch(small, z$url)
  expect_true(r$status %in% c("refused", "request_failed"))
  expect_false(file.exists(prereg_zip_path(small)))
})

test_that("the kept copy is compared with the earlier record: SAME, DIFFERENT (the record may have changed) or INDETERMINATE", {
  z <- make_zip()
  f <- prereg_zip_fetch(z$cfg, z$url, git_sha = "abc123")
  cfg_same <- utils::modifyList(z$cfg, list(prereg_zip_expected_bytes = f$bytes, prereg_zip_earlier_md5 = f$md5))
  same <- prereg_zip_check(f, cfg_same)
  expect_identical(same$verdict, c("SAME", "SAME"))
  expect_identical(same$check, c("bytes", "md5"))
  cfg_diff <- utils::modifyList(z$cfg, list(prereg_zip_expected_bytes = f$bytes + 1, prereg_zip_earlier_md5 = strrep("0", 32)))
  diff <- prereg_zip_check(f, cfg_diff)
  expect_identical(diff$verdict, c("DIFFERENT", "DIFFERENT"))
  expect_identical(diff$earlier[2], strrep("0", 32))
  expect_identical(diff$now[2], f$md5)
  # no copy: neither SAME nor DIFFERENT
  none <- prereg_zip_check(list(status = "request_failed", message = "HTTP 503", sha256 = NA_character_, md5 = NA_character_,
                                bytes = NA_real_), cfg_same)
  expect_identical(none$verdict, c("INDETERMINATE", "INDETERMINATE"))
  expect_match(none$reason[1], "HTTP 503")
  expect_false(any(none$verdict %in% c("SAME", "DIFFERENT")))
})

test_that("a member is read from the kept ZIP as text; a missing member, a missing copy and a path that escapes are statuses", {
  z <- make_zip()
  f <- prereg_zip_fetch(z$cfg, z$url, git_sha = "abc123")
  ok <- prereg_zip_member_text(f, z$cfg$prereg_member)
  expect_identical(ok$status, "ok")
  expect_match(ok$text, "\"B\"", fixed = TRUE)
  expect_identical(prereg_zip_member_text(f, "no/such/member.json")$status, "no_member")
  expect_identical(prereg_zip_member_text(f, "../x.json")$status, "bad_member")
  expect_identical(prereg_zip_member_text(f, "/etc/passwd")$status, "bad_member")
  nocopy <- prereg_zip_member_text(list(status = "request_failed", path = "x", message = "HTTP 503"), "m")
  expect_identical(nocopy$status, "no_zip")
  expect_true(is.na(nocopy$text))
})

test_that("the field table lists every key path per signal, so an uncertainty field can be seen (or its absence)", {
  fl <- prereg_json_fields(JSON)
  expect_setequal(unique(fl$signal), c("A", "B"))
  expect_true(all(c("P", "T0", "P_err", "epochs", "epochs[]", "epochs[].tc_btjd", "epochs[].tc_err") %in% fl$path[fl$signal == "A"]))
  expect_false("tc_err" %in% sub("^epochs\\[\\]\\.", "", fl$path[fl$signal == "B"]))     # B has none in this fixture
  expect_identical(fl$class[fl$signal == "A" & fl$path == "P"], "numeric")
  expect_equal(nrow(prereg_json_fields("not json")), 0L)
  expect_equal(nrow(prereg_json_fields(NA_character_)), 0L)
})

test_that("signal B's times are read from the kept copy with no request; a failed read is a status with its reason", {
  z <- make_zip()
  f <- prereg_zip_fetch(z$cfg, z$url, git_sha = "abc123")
  b <- prereg_b_from_text(prereg_zip_member_text(f, z$cfg$prereg_member))
  expect_identical(b$status, "ok")
  expect_true(b$present)
  expect_equal(b$period_b, 11.13)
  expect_equal(b$epochs_b$tc_btjd, 4350.5)
  expect_equal(b$epochs_b$epoch, 31L)
  failed <- prereg_b_from_text(prereg_zip_member_text(list(status = "earlier_failure", path = "x", message = "x"), "m"))
  expect_identical(failed$status, "no_zip")
  expect_true(is.na(failed$present))
  expect_equal(nrow(failed$epochs_b), 0L)
  expect_identical(prereg_b_from_text(list(status = "ok", text = "not json", message = NA_character_))$status, "bad_reply")
})

test_that("the ZIP's settings are one home: the stage lists them, and the fetch is a network target", {
  keys <- grep("^prereg_zip_", names(CONFIG), value = TRUE)
  expect_setequal(keys, grep("^prereg_zip_", CONFIG_STAGES$prereg_zip, value = TRUE))
  expect_true("prereg_zip_file" %in% PIPELINE_NETWORK_TARGETS$main)
  expect_false("prereg_ephemeris_b" %in% PIPELINE_NETWORK_TARGETS$main)    # it now reads the kept copy
  expect_match(CONFIG$prereg_zip_earlier_md5, "^[0-9a-f]{32}$")
})
