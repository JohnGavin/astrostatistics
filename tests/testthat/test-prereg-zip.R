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

# ---- the uncertainty the file states (ISSUES.md #30) -----------------------------------------------------------------------
# A fixture in the real file's structure: A has epochs with sigma_pred_min and a 2x2 covariance from which the sigma follows;
# B has epochs with sigma_pred_min and no covariance. Values synthetic: V = [[4e-6, 1e-9], [1e-9, 2e-11]], n = 100 gives
# sqrt(4e-6 + 2*100*1e-9 + 100^2*2e-11) days.
V <- matrix(c(4e-6, 1e-9, 1e-9, 2e-11), 2, byrow = TRUE)
sig_cov_min <- function(n) sqrt(V[1, 1] + 2 * n * V[1, 2] + n^2 * V[2, 2]) * cfg_z$prereg_minutes_per_day
unc_json <- function(sig_a = sig_cov_min(c(100, 101)), sig_b = c(4.0, 4.1), cov = list(list(V[1, 1], V[1, 2]), list(V[2, 1], V[2, 2]))) {
  as.character(jsonlite::toJSON(list(
    A = list(P = 3.18, T0 = 4000, cov_T0_P = cov,
             epochs = list(list(epoch = 100L, tc_btjd = 4318, sigma_pred_min = sig_a[1]),
                           list(epoch = 101L, tc_btjd = 4321.18, sigma_pred_min = sig_a[2]))),
    B = list(P = 11.1, T0 = 4001, epochs = list(list(epoch = 30L, tc_btjd = 4334, sigma_pred_min = sig_b[1]),
                                                list(epoch = 31L, tc_btjd = 4345.1, sigma_pred_min = sig_b[2])))), auto_unbox = TRUE, null = "null"))
}

test_that("the stated uncertainty is kept: per-epoch sigma for both signals in days, A's covariance, and the sigma recomputed from it agrees", {
  u <- parse_prereg_uncertainty(unc_json(), cfg_z)
  expect_identical(u$status, "ok")
  expect_equal(nrow(u$epochs), 4L)
  expect_equal(u$epochs$sigma_d[u$epochs$signal == "B"], c(4.0, 4.1) / 1440)
  expect_equal(u$cov$v_T0, c(4e-6, 1e-9))
  expect_equal(u$cov$v_P, c(1e-9, 2e-11))
  expect_identical(u$check$verdict, c("CONSISTENT", "CONSISTENT"))
  expect_identical(u$outcome$outcome, c("FOUND", "FOUND"))
  expect_identical(u$outcome$n_sigma, c(2L, 2L))
})

test_that("NONE_STATED when no epoch has a sigma, INCONSISTENT when the stated sigma disagrees with the covariance, a bad file is a status", {
  none <- parse_prereg_uncertainty(unc_json(sig_a = c(NA, NA), sig_b = c(NA, NA)), cfg_z)
  expect_identical(none$outcome$outcome, c("NONE_STATED", "NONE_STATED"))
  expect_match(none$outcome$reason[1], "no epoch has a finite")
  expect_identical(none$check$verdict, c("INDETERMINATE", "INDETERMINATE"))          # nothing stated, so nothing to agree with
  bad <- parse_prereg_uncertainty(unc_json(sig_a = sig_cov_min(c(100, 101)) + 1), cfg_z)
  expect_identical(bad$check$verdict, c("INCONSISTENT", "INCONSISTENT"))
  expect_gt(min(bad$check$abs_diff_min), 0.9)
  nocov <- parse_prereg_uncertainty(unc_json(cov = NULL), cfg_z)
  expect_equal(nrow(nocov$check), 0L)                                                # no covariance: no check, and sigma is still kept
  expect_identical(nocov$outcome$outcome, c("FOUND", "FOUND"))
  notjson <- parse_prereg_uncertainty("not json", cfg_z)
  expect_identical(notjson$status, "bad_reply")
  expect_equal(nrow(notjson$epochs), 0L)
  nosig <- parse_prereg_uncertainty('{"A": {"P": 3, "T0": 1, "epochs": []}}', cfg_z)
  expect_identical(nosig$outcome$outcome, c("NONE_STATED", "NONE_STATED"))           # a signal with no epochs is not FOUND
})

test_that("signal B's pre-registered times become point-forecast rows with a note; without them, or outside the window, nothing is added", {
  cfg_f <- stage_cfg(CONFIG, CONFIG_STAGES$forecast)
  cfg_b <- stage_cfg(CONFIG, CONFIG_STAGES$signal_b)
  start <- forecast_utc_to_btjd(cfg_f$forecast_s110_start_utc, cfg_f)
  pb <- list(status = "ok", present = TRUE, epochs_b = tibble::tibble(epoch = c(5L, 6L, 7L), tc_btjd = c(start - 5, start + 1, start + 12),
                                                                      tc_utc_calendar = c("a", "b", "c")))
  r <- forecast_prereg_b_rows(pb, 4206066, cfg_f, cfg_b, no_b_forecast = TRUE)
  expect_equal(nrow(r), 2L)                                                          # the one before the window is not a Sector 110 time
  expect_identical(unique(r$source), "prereg")
  expect_identical(unique(r$signal), cfg_b$signal_b_signal)
  expect_identical(unique(r$example), cfg_b$signal_b_example)
  expect_equal(r$cycle, c(6L, 7L))
  expect_true(all(is.na(c(r$lo68, r$hi68, r$lo95, r$hi95))))                         # a point forecast
  expect_identical(unique(r$note), cfg_b$signal_b_prereg_note_none)
  expect_match(r$note[1], "no forecast of ours exists for signal B")
  # with a B forecast of ours the note does not say there is none
  expect_identical(unique(forecast_prereg_b_rows(pb, 4206066, cfg_f, cfg_b, no_b_forecast = FALSE)$note), cfg_b$signal_b_prereg_note)
  expect_false(grepl("no forecast of ours", cfg_b$signal_b_prereg_note))
  # nothing: NULL, a failed read, no B in the record, or no time in the window
  expect_null(forecast_prereg_b_rows(NULL, 1, cfg_f, cfg_b, TRUE))
  expect_null(forecast_prereg_b_rows(list(status = "no_zip", present = NA), 1, cfg_f, cfg_b, TRUE))
  expect_null(forecast_prereg_b_rows(utils::modifyList(pb, list(present = FALSE)), 1, cfg_f, cfg_b, TRUE))
  expect_null(forecast_prereg_b_rows(utils::modifyList(pb, list(epochs_b = pb$epochs_b[1, ])), 1, cfg_f, cfg_b, TRUE))
})

test_that("forecast_tables carries the B rows and a note column (NA on every other row); the frozen rows are untouched", {
  cfg_f <- stage_cfg(CONFIG, CONFIG_STAGES$forecast)
  cfg_b <- stage_cfg(CONFIG, CONFIG_STAGES$signal_b)
  start <- forecast_utc_to_btjd(cfg_f$forecast_s110_start_utc, cfg_f)
  fa <- list(forecasts = tibble::tibble(example = "s110_forward", star = 1, signal = "A", source = "ours", sector = 110L, cycle = 1L,
                                        median = start + 2, lo68 = start + 1.9, hi68 = start + 2.1, lo95 = start + 1.8, hi95 = start + 2.2,
                                        scale_s = 1, n_alias = 2L),
             components = tibble::tibble(source = "ours", cycle = 1L, alias = 1L, weight = 1, mean = start + 2, sd = 0.1), sha256 = "abc")
  bt <- list(forecasts = tibble::tibble(), components = tibble::tibble(), observations = tibble::tibble(), scores = tibble::tibble())
  pb <- list(status = "ok", present = TRUE, epochs_b = tibble::tibble(epoch = 6L, tc_btjd = start + 1, tc_utc_calendar = "b"))
  base <- forecast_tables(fa, bt, 1, "A", cfg_f)
  with_b <- forecast_tables(fa, bt, 1, "A", cfg_f, NULL, cfg_b, prereg_b = pb)
  expect_true("note" %in% names(base$forecasts))
  expect_true(all(is.na(base$forecasts$note)))
  expect_equal(nrow(with_b$forecasts), nrow(base$forecasts) + 1L)
  b <- with_b$forecasts[with_b$forecasts$signal == cfg_b$signal_b_signal, ]
  expect_equal(nrow(b), 1L)
  expect_identical(b$source, "prereg")
  expect_match(b$note, "no forecast of ours exists for signal B")
  expect_true(is.na(b$median_utc) == FALSE)                                          # the calendar reading is derived for it too
  expect_true(all(is.na(with_b$forecasts$note[with_b$forecasts$signal == "A"])))
  expect_identical(with_b$forecasts[with_b$forecasts$signal == "A", ], base$forecasts)
})
