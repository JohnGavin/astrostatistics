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
  expect_equal(ok$verdict[ok$check %in% c("radius (Earth radii)", "number of tests",
                                          "other years")], rep("NOT CHECKED", 3))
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
