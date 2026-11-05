testthat::local_edition(3)

# A synthetic ephemeris with the schema of the source file (invented numbers).
prereg_json <- function(p = 3.1827, dates = c("2026-11-01 03:46:50.716",
                                              "2026-11-04 08:10:03.292",
                                              "2026-11-26 14:52:31.327")) {
  ep <- lapply(seq_along(dates), function(i) {
    list(epoch = 100L + i, tc_btjd = 4300 + i, tc_utc_calendar = dates[i],
         sigma_pred_min = 4.1)
  })
  as.character(jsonlite::toJSON(list(
    note = "synthetic", A = list(P = p, T0 = 3998.7, T14 = 0.07, epochs = ep),
    B = list(P = 11.1, T0 = 4000.8, epochs = list())
  ), auto_unbox = TRUE))
}

claims_fixture <- function(period = 3.18, start = "2026-10-31", end = "2026-11-26") {
  tibble::tibble(
    tic_id = 4206066, sector = 98L, claimed_period_days = period,
    claimed_radius_earth = 1.4, other_years = "2018;2020", n_tests = 74L,
    prediction_start = as.Date(start), prediction_end = as.Date(end),
    source_url = "https://example.org/a", date_read = as.Date("2026-10-21")
  )
}

src_fixture <- function(...) {
  c(list(status = "ok", message = NA_character_,
         title = "A test of two signals in TIC 4206066", md5 = "x"),
    parse_prereg_ephemeris(prereg_json(...)))
}

test_that("the ephemeris JSON is parsed, and a file without signal A is refused", {
  e <- parse_prereg_ephemeris(prereg_json())
  expect_equal(e$period_a, 3.1827)
  expect_equal(e$epochs_a$epoch, 101:103)
  expect_equal(e$epochs_a$tc_utc_calendar[3], "2026-11-26 14:52:31.327")
  expect_error(parse_prereg_ephemeris('{"B": {"P": 1}}'), "no usable signal A")
  expect_error(parse_prereg_ephemeris('{"A": {"P": 1, "T0": 2, "epochs": []}}'),
               "no usable signal A")
})

test_that("a claim's decimals set the agreement limit", {
  expect_equal(claim_decimals(3.18), 2L)
  expect_equal(claim_decimals(3), 0L)
  expect_equal(claim_decimals(11.1327), 4L)
})

test_that("claims_vs_source agrees, disagrees, and says what it did not check", {
  ok <- claims_vs_source(claims_fixture(), src_fixture())
  expect_equal(ok$verdict[ok$check %in% c("record names the star", "period",
                                          "predicted dates inside the window")],
               rep("AGREES", 3))
  expect_equal(ok$verdict[ok$check %in% c("radius (Earth radii)", "other years")],
               rep("NOT CHECKED", 2))
  # the number of tests has no machine-readable source: DROPPED, with the reason
  nt <- ok[ok$check == "number of tests", ]
  expect_equal(nt$verdict, N_TESTS_VERDICT)
  expect_equal(nt$verdict, "DROPPED")
  expect_equal(nt$reason, N_TESTS_REASON)
  expect_true(is.na(nt$source))
  expect_snapshot(print(as.data.frame(ok[, c("check", "claimed", "source", "verdict")])))
  # period off by more than half the claim's last digit (3.25 has two decimals)
  bad_p <- claims_vs_source(claims_fixture(period = 3.25), src_fixture())
  expect_equal(bad_p$verdict[bad_p$check == "period"], "DISAGREES")
  # one predicted date after the claimed window
  bad_w <- claims_vs_source(claims_fixture(end = "2026-11-20"), src_fixture())
  expect_equal(bad_w$verdict[bad_w$check == "predicted dates inside the window"],
               "DISAGREES")
  expect_match(bad_w$reason[bad_w$check == "predicted dates inside the window"],
               "2 of 3")
  # the record names another star
  src <- src_fixture()
  src$title <- "A test of two signals in TIC 999"
  other <- claims_vs_source(claims_fixture(), src)
  expect_equal(other$verdict[other$check == "record names the star"], "DISAGREES")
})

test_that("a source that could not be read is INDETERMINATE with its reason", {
  r <- claims_vs_source(claims_fixture(), prereg_failed("request_failed", "timeout"))
  expect_equal(r$verdict[1:3], rep("INDETERMINATE", 3))
  expect_match(r$reason[1], "request_failed: timeout")
  expect_false(any(r$verdict == "AGREES"))
})

# ---- the fetch, against a local record and ZIP (file:// addresses) ----
local_record <- function(member_text = prereg_json(), member = "pkg/ephemeris_final.json",
                         md5_override = NULL, frame = parent.frame()) {
  skip_if(!nzchar(Sys.which("zip")), "no zip program")
  dir <- withr::local_tempdir(.local_envir = frame)
  dir.create(file.path(dir, "pkg"))
  writeLines(member_text, file.path(dir, member))
  withr::with_dir(dir, utils::zip("rec.zip", member, extras = "-q", zip = Sys.which("zip")))
  zip_path <- file.path(dir, "rec.zip")
  md5 <- if (is.null(md5_override)) unname(tools::md5sum(zip_path)) else md5_override
  rec <- list(
    metadata = list(title = "Pre-registered test, TIC 4206066"),
    files = list(list(key = "rec.zip", checksum = paste0("md5:", md5),
                      links = list(self = paste0("file://", zip_path))))
  )
  jpath <- file.path(dir, "record.json")
  writeLines(as.character(jsonlite::toJSON(rec, auto_unbox = TRUE)), jpath)
  list(cfg = list(prereg_record_url = paste0("file://", jpath), prereg_file_key = "rec.zip",
                  prereg_member = "pkg/ephemeris_final.json", download_tries = 1L,
                  download_timeout_s = 20), dir = dir)
}

test_that("fetch_prereg_ephemeris reads the member after checking the md5", {
  r <- local_record()
  e <- fetch_prereg_ephemeris(r$cfg)
  expect_equal(e$status, "ok")
  expect_equal(e$period_a, 3.1827)
  expect_equal(nrow(e$epochs_a), 3L)
  expect_match(e$title, "TIC 4206066")
})

test_that("fetch_prereg_ephemeris reports each failure instead of raising", {
  bad_md5 <- local_record(md5_override = strrep("0", 32))
  expect_equal(fetch_prereg_ephemeris(bad_md5$cfg)$status, "checksum_mismatch")
  wrong_member <- local_record()
  cfg <- wrong_member$cfg
  cfg$prereg_member <- "pkg/absent.json"
  expect_equal(fetch_prereg_ephemeris(cfg)$status, "bad_reply")
  wrong_key <- local_record()
  cfg <- wrong_key$cfg
  cfg$prereg_file_key <- "other.zip"
  expect_equal(fetch_prereg_ephemeris(cfg)$status, "bad_reply")
  cfg$prereg_record_url <- paste0("file://", file.path(wrong_key$dir, "nothing.json"))
  expect_equal(fetch_prereg_ephemeris(cfg)$status, "request_failed")
  not_json <- local_record(member_text = "not json")
  expect_equal(fetch_prereg_ephemeris(not_json$cfg)$status, "bad_reply")
})

test_that("prereg settings are their own stage", {
  expect_setequal(CONFIG_STAGES$prereg,
                  c("prereg_record_url", "prereg_file_key", "prereg_member",
                    "download_tries", "download_timeout_s"))
})

# ---- the radius claim (ISSUES.md #9) ----
# A small invented file with the shape of r03_derived.json: [radius, error]
# entries (Earth radii) under named keys, plus entries of another shape.
radius_json <- function(r = 1.385, e = 0.08) {
  as.character(jsonlite::toJSON(list(
    C058_template_T14_h = 1.88,
    `Rp_k0.0204_0.0010` = c(r, e),
    `Rp_k0.0195` = c(1.32, 0.06),
    S6_drop = list(S6_32_98_raw = list(Rp = list(all = 1.42)))
  ), auto_unbox = TRUE, digits = NA))
}

radius_src_fixture <- function(r = 1.385, e = 0.08) {
  c(list(status = "ok", message = NA_character_, title = "Supporting data (test)",
         zip_key = "part1.zip", zip_bytes = 100, md5 = "x"),
    parse_prereg_radius(radius_json(r, e), "Rp_k0.0204_0.0010"))
}

test_that("the radius entry is parsed, and an entry of the wrong shape is refused", {
  p <- parse_prereg_radius(radius_json(), "Rp_k0.0204_0.0010")
  expect_equal(p$radius_earth, 1.385)
  expect_equal(p$radius_err_earth, 0.08)
  expect_error(parse_prereg_radius(radius_json(), "no_such_key"), "no usable entry")
  expect_error(parse_prereg_radius(radius_json(), "C058_template_T14_h"), "no usable entry")
  expect_error(parse_prereg_radius(radius_json(), "S6_drop"), "no usable entry")
  expect_error(parse_prereg_radius('{"Rp": ["a", "b"]}', "Rp"), "no usable entry")
  expect_error(parse_prereg_radius('{"Rp": [1.4, null]}', "Rp"), "no usable entry")
})

test_that("the radius claim AGREES within half its last digit, DISAGREES beyond it", {
  ok <- claims_vs_source(claims_fixture(), src_fixture(), radius_src_fixture(1.385))
  r <- ok[ok$check == "radius (Earth radii)", ]
  expect_equal(r$verdict, "AGREES")
  expect_match(r$source, "1.385 +/- 0.08", fixed = TRUE)
  expect_match(r$reason, "limit 0.05")
  # 1.4 against 1.30 differs by 0.1, more than half of 0.1
  far <- claims_vs_source(claims_fixture(), src_fixture(), radius_src_fixture(1.30))
  expect_equal(far$verdict[far$check == "radius (Earth radii)"], "DISAGREES")
  # the other years row is unchanged, the number of tests stays DROPPED
  expect_equal(ok$verdict[ok$check == "other years"], "NOT CHECKED")
  expect_equal(ok$verdict[ok$check == "number of tests"], "DROPPED")
})

test_that("the number of tests is DROPPED whatever the ephemeris fetch did, and the reason is pinned", {
  expect_identical(N_TESTS_REASON, "no machine-readable source; not transcribed from the article")
  failed <- claims_vs_source(claims_fixture(), prereg_failed("request_failed", "HTTP 502"))
  expect_equal(failed$verdict[failed$check == "number of tests"], "DROPPED")
  expect_equal(failed$reason[failed$check == "number of tests"], N_TESTS_REASON)
  # the other checks still say INDETERMINATE: DROPPED did not absorb them
  expect_equal(failed$verdict[failed$check == "period"], "INDETERMINATE")
  # a claim without a number is still DROPPED, never AGREES or DISAGREES
  none <- claims_fixture()
  none$n_tests <- NA_integer_
  nn <- claims_vs_source(none, src_fixture())
  expect_equal(nn$verdict[nn$check == "number of tests"], "DROPPED")
})

test_that("an unread radius source is NOT CHECKED, a failed one INDETERMINATE with its reason", {
  none <- claims_vs_source(claims_fixture(), src_fixture())
  expect_equal(none$verdict[none$check == "radius (Earth radii)"], "NOT CHECKED")
  failed <- claims_vs_source(claims_fixture(), src_fixture(),
                             prereg_radius_failed("too_large", "the ZIP is 5 bytes, over the limit"))
  r <- failed[failed$check == "radius (Earth radii)", ]
  expect_equal(r$verdict, "INDETERMINATE")
  expect_match(r$reason, "too_large: the ZIP is 5 bytes")
  no_claim <- claims_fixture()
  no_claim$claimed_radius_earth <- NA_real_
  nc <- claims_vs_source(no_claim, src_fixture(), radius_src_fixture())
  expect_equal(nc$verdict[nc$check == "radius (Earth radii)"], "NOT CHECKED")
})

# a local record with one ZIP; `size` is what the record says (it may differ from the file's)
local_radius_record <- function(member_text = radius_json(), member = "pkg/out/r03_derived.json",
                                md5_override = NULL, size_override = NULL, frame = parent.frame()) {
  skip_if(!nzchar(Sys.which("zip")), "no zip program")
  dir <- withr::local_tempdir(.local_envir = frame)
  dir.create(file.path(dir, "pkg", "out"), recursive = TRUE)
  writeLines(member_text, file.path(dir, member))
  withr::with_dir(dir, utils::zip("rec.zip", member, extras = "-q", zip = Sys.which("zip")))
  zip_path <- file.path(dir, "rec.zip")
  md5 <- if (is.null(md5_override)) unname(tools::md5sum(zip_path)) else md5_override
  size <- if (is.null(size_override)) file.size(zip_path) else size_override
  rec <- list(
    metadata = list(title = "Supporting data (test)"),
    files = list(list(key = "rec.zip", size = size, checksum = paste0("md5:", md5),
                      links = list(self = paste0("file://", zip_path))))
  )
  jpath <- file.path(dir, "record.json")
  writeLines(as.character(jsonlite::toJSON(rec, auto_unbox = TRUE)), jpath)
  data_dir <- file.path(dir, "data")
  list(cfg = list(prereg_radius_record_url = paste0("file://", jpath), prereg_radius_zip_key = "rec.zip",
                  prereg_radius_member = member, prereg_radius_json_key = "Rp_k0.0204_0.0010",
                  prereg_radius_max_zip_bytes = 1e6, data_dir = data_dir,
                  download_tries = 1L, download_timeout_s = 20),
       dir = dir, data_dir = data_dir)
}

test_that("fetch_prereg_radius reads the member after the size and md5 checks, and cleans up", {
  r <- local_radius_record()
  e <- fetch_prereg_radius(r$cfg)
  expect_equal(e$status, "ok")
  expect_equal(e$radius_earth, 1.385)
  expect_equal(e$radius_err_earth, 0.08)
  expect_equal(e$zip_key, "rec.zip")
  expect_match(e$title, "Supporting data")
  # the extraction directory (under data_dir) is gone
  expect_identical(list.files(r$data_dir), character(0))
})

test_that("a ZIP over the size limit is not downloaded", {
  r <- local_radius_record()
  # make a download impossible: if it were attempted, the status would be request_failed
  rec <- jsonlite::fromJSON(sub("^file://", "", r$cfg$prereg_radius_record_url), simplifyVector = FALSE)
  rec$files[[1]]$links$self <- paste0("file://", file.path(r$dir, "never_downloaded.zip"))
  writeLines(as.character(jsonlite::toJSON(rec, auto_unbox = TRUE)),
             sub("^file://", "", r$cfg$prereg_radius_record_url))
  cfg <- r$cfg
  cfg$prereg_radius_max_zip_bytes <- 10
  big <- fetch_prereg_radius(cfg)
  expect_equal(big$status, "too_large")
  expect_match(big$message, "not downloaded")
  expect_true(is.na(big$radius_earth))
  # the same record under the limit is attempted, and the missing file is a request failure
  expect_equal(fetch_prereg_radius(r$cfg)$status, "request_failed")
})

test_that("fetch_prereg_radius reports each failure instead of raising", {
  expect_equal(fetch_prereg_radius(local_radius_record(md5_override = strrep("0", 32))$cfg)$status,
               "checksum_mismatch")
  wrong_member <- local_radius_record()
  cfg <- wrong_member$cfg
  cfg$prereg_radius_member <- "pkg/out/absent.json"
  expect_equal(fetch_prereg_radius(cfg)$status, "bad_reply")
  wrong_key <- local_radius_record()
  cfg <- wrong_key$cfg
  cfg$prereg_radius_zip_key <- "other.zip"
  expect_equal(fetch_prereg_radius(cfg)$status, "bad_reply")
  cfg <- wrong_key$cfg
  cfg$prereg_radius_json_key <- "Rp_missing"
  bad_key <- fetch_prereg_radius(cfg)
  expect_equal(bad_key$status, "bad_reply")
  expect_match(bad_key$message, "no usable entry")
  cfg$prereg_radius_record_url <- paste0("file://", file.path(wrong_key$dir, "nothing.json"))
  expect_equal(fetch_prereg_radius(cfg)$status, "request_failed")
  expect_equal(fetch_prereg_radius(local_radius_record(member_text = "not json")$cfg)$status, "bad_reply")
  no_size <- local_radius_record(size_override = "big")
  expect_equal(fetch_prereg_radius(no_size$cfg)$status, "bad_reply")
})

test_that("a member path that leaves the extraction directory is refused", {
  r <- local_radius_record()
  cfg <- r$cfg
  cfg$prereg_radius_member <- "../outside.json"
  expect_error(fetch_prereg_radius(cfg), "leaves the extraction directory")
  cfg$prereg_radius_member <- "/etc/passwd"
  expect_error(fetch_prereg_radius(cfg), "leaves the extraction directory")
})

test_that("the radius settings are their own stage", {
  expect_setequal(CONFIG_STAGES$prereg_radius,
                  c("prereg_radius_record_url", "prereg_radius_zip_key", "prereg_radius_member",
                    "prereg_radius_json_key", "prereg_radius_max_zip_bytes", "data_dir",
                    "download_tries", "download_timeout_s"))
})
