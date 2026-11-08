testthat::local_edition(3)

# The claim "the same dips appear in other years" (ISSUES.md #9, plans/0011
# amendment). All data below is invented; no test touches the network.

mast_reply <- function(status = "COMPLETE", rows = NULL) {
  if (is.null(rows)) {
    rows <- list(
      list(sequence_number = 32, obs_collection = "HLSP", provenance_name = "QLP",
           t_exptime = 600, t_min = 59173.7),
      list(sequence_number = 32, obs_collection = "TESS", provenance_name = "SPOC",
           t_exptime = 120, t_min = 59173.7),
      list(sequence_number = 6, obs_collection = "HLSP", provenance_name = "QLP",
           t_exptime = 1800, t_min = 58467.8),
      list(sequence_number = 6, obs_collection = "HLSP", provenance_name = "TARS",
           t_exptime = 1800, t_min = 58467.8),
      list(sequence_number = 98, obs_collection = "HLSP", provenance_name = "QLP",
           t_exptime = 200, t_min = 61100.5)
    )
  }
  as.character(jsonlite::toJSON(list(status = status, msg = "", data = rows), auto_unbox = TRUE))
}

claims_oy <- function(years = "2018;2020") {
  tibble::tibble(tic_id = 111, sector = 98L, claimed_period_days = 3.18,
                 claimed_radius_earth = 1.4, other_years = years, n_tests = 74L,
                 prediction_start = as.Date("2026-10-31"), prediction_end = as.Date("2026-11-26"),
                 source_url = "https://example.org/a", date_read = as.Date("2026-10-21"))
}

test_that("a calendar year comes from the MJD start date, with the boundary exact", {
  expect_identical(mjd_year(58467.78), 2018L)
  expect_identical(mjd_year(59173.73), 2020L)
  # MJD 58849 is 2020-01-01 00:00
  expect_identical(mjd_year(58849), 2020L)
  expect_identical(mjd_year(58848.999), 2019L)
})

test_that("the years of a claim are read from its text", {
  expect_identical(parse_claim_years("2018;2020"), c(2018L, 2020L))
  expect_identical(parse_claim_years("2020, 2018 and 2020"), c(2018L, 2020L))
  expect_identical(parse_claim_years("sector 6"), integer())
  expect_identical(parse_claim_years("12018"), integer())
  expect_identical(parse_claim_years(NA_character_), integer())
})

test_that("the MAST reply is parsed into sectors, products and years", {
  p <- parse_mast_sectors(mast_reply(), 111)
  expect_identical(p$status, "ok")
  expect_identical(names(p$sectors), OTHER_YEARS_COLUMNS)
  expect_identical(p$sectors$sector, c(6L, 6L, 32L, 32L, 98L))
  qlp <- p$sectors[p$sectors$provenance == "QLP", ]
  expect_identical(qlp$year, c(2018L, 2020L, 2026L))
  expect_identical(qlp$exptime_s, c(1800, 600, 200))
  empty <- parse_mast_sectors(mast_reply(rows = list()), 111)
  expect_identical(empty$status, "ok")
  expect_identical(nrow(empty$sectors), 0L)
})

test_that("a MAST reply that is not the expected one is bad_reply with its reason", {
  junk <- parse_mast_sectors("<html>oops</html>", 111)
  expect_identical(junk$status, "bad_reply")
  expect_true(nzchar(junk$message))
  err <- parse_mast_sectors(mast_reply(status = "ERROR"), 111)
  expect_identical(err$status, "bad_reply")
  expect_match(err$message, "ERROR")
  expect_identical(nrow(err$sectors), 0L)
})

test_that("a query that cannot connect is request_failed with its reason, not 'no sectors'", {
  cfg <- list(tic_api_url = "http://127.0.0.1:9/", download_tries = 1L, download_timeout_s = 2)
  r <- fetch_mast_sectors(111, cfg)
  expect_identical(r$status, "request_failed")
  expect_true(nzchar(r$message))
  all <- fetch_mast_sectors_claims(claims_oy(), cfg)
  expect_identical(all$status, "request_failed")
})

test_that("the plan lists the QLP sectors of the claimed years, not the searched sector", {
  q <- parse_mast_sectors(mast_reply(), 111)
  plan <- other_years_plan(claims_oy(), q, "QLP")
  expect_identical(plan$sector, c(6L, 32L))
  expect_identical(plan$year, c(2018L, 2020L))
  # only the years named in the claim
  expect_identical(other_years_plan(claims_oy("2020"), q, "QLP")$sector, 32L)
  # the product is a setting: nothing for a product with no light curve
  expect_identical(nrow(other_years_plan(claims_oy(), q, "NOPE")), 0L)
  # a failed query plans nothing
  failed <- list(status = "request_failed", message = "timeout", sectors = empty_sectors())
  expect_identical(nrow(other_years_plan(claims_oy(), failed, "QLP")), 0L)
})

# ---- the per-sector rows and the claim ------------------------------------------------------
cfg_oy <- list(inj_tolerance = 0.01, control_alias_factors = c(1, 0.5, 2),
               control_cutoff_metric = "flipped_q99")
threshold_oy <- tibble::tibble(metric = "flipped_q99", value = 52)

fake_fetched <- function(status = "ok", rows = 1000L) {
  list(manifest = tibble::tibble(tic_id = 111, status = status, rows_kept = rows))
}
fake_searched <- function(periods = c(3.181, 11, 9.9), status = "ok") {
  if (!identical(status, "ok")) {
    return(empty_search(111, status))
  }
  sig <- tibble::tibble(tic_id = 111, rank = seq_along(periods), period = periods, t0 = 1,
                        duration = 0.08, depth = 4e-4, depth_err = 5e-5, snr = c(8, 7, 6)[seq_along(periods)])
  list(summary = tibble::tibble(tic_id = 111, search_status = "ok", n_binned = 3000L, noise_ppm = 400,
                                flipped_best_snr = 5),
       signals = sig,
       events = tibble::tibble(tic_id = 111, rank = 1L, time = c(1, 4.18), depth = 4e-4,
                               n_in = c(5L, 0L), snr = 3))
}
plan_oy <- function(sectors = c(6L, 32L), years = c(2018L, 2020L)) {
  tibble::tibble(tic_id = 111, sector = sectors, year = years, exptime_s = c(1800, 600)[seq_along(sectors)])
}
no_query <- list(status = "ok", message = NA_character_, sectors = empty_sectors())

test_that("a recovered sector, a missed sector and an unsearched sector get the control's verdicts", {
  tbl <- other_years_table(plan_oy(), claims_oy(),
                           list(fake_fetched(), fake_fetched()),
                           list(fake_searched(), fake_searched(c(7, 11, 9.9))),
                           no_query, threshold_oy, cfg_oy, "QLP")
  expect_identical(tbl$verdict, c("RECOVERED", "NOT RECOVERED"))
  expect_identical(tbl$match_factor[1], 1)
  expect_identical(tbl$n_events_with_data[1], 1L)
  expect_false(tbl$above_cutoff[1])
  unsearched <- other_years_table(plan_oy(6L, 2018L), claims_oy("2018"), list(fake_fetched("download_failed")),
                                  list(fake_searched(status = "no_data")), no_query, threshold_oy, cfg_oy, "QLP")
  expect_identical(unsearched$verdict, "INDETERMINATE")
  expect_match(unsearched$verdict_reason, "not searched")
})

test_that("a claimed year with no searched sector gets a row that says why", {
  # the query worked and lists SPOC only for 2020
  q <- parse_mast_sectors(mast_reply(rows = list(
    list(sequence_number = 32, provenance_name = "SPOC", t_exptime = 120, t_min = 59173.7))), 111)
  tbl <- other_years_table(plan_oy(integer(), integer()), claims_oy("2020"), list(), list(), q,
                           threshold_oy, cfg_oy, "QLP")
  expect_identical(tbl$verdict, "INDETERMINATE")
  expect_match(tbl$verdict_reason, "no QLP light curve of the star in 2020")
  expect_match(tbl$verdict_reason, "SPOC sector 32")
  failed <- list(status = "request_failed", message = "timeout", sectors = empty_sectors())
  tbl2 <- other_years_table(plan_oy(integer(), integer()), claims_oy(), list(), list(), failed,
                            threshold_oy, cfg_oy, "QLP")
  expect_identical(tbl2$year, c(2018L, 2020L))
  expect_match(tbl2$verdict_reason, "request_failed: timeout", fixed = TRUE)
})

# ---- an empty plan must not stop the pipeline (roborev 14931) --------------------------------
test_that("a sector with no number is never planned", {
  q <- parse_mast_sectors(mast_reply(rows = list(
    list(provenance_name = "QLP", t_exptime = 600, t_min = 59173.7),
    list(sequence_number = 32, provenance_name = "QLP", t_exptime = 600, t_min = 59173.7))), 111)
  expect_identical(other_years_plan(claims_oy("2020"), q, "QLP")$sector, 32L)
})

test_that("branch inputs are padded to one placeholder when the plan is empty, and only then", {
  expect_identical(other_years_branch_input(integer()), NA_integer_)
  expect_identical(other_years_branch_input(numeric()), NA_real_)
  expect_identical(other_years_branch_input(c(6L, 32L)), c(6L, 32L))
})

test_that("the placeholder branch fetches and searches nothing, and the table says INDETERMINATE", {
  # cfg is NULL and no function touches the network: any attempt would error
  fetched <- fetch_reduce_sector_or_skip(NA_real_, NA_integer_, NULL)
  expect_true(isTRUE(fetched$skipped))
  expect_true(isTRUE(search_one_or_skip(fetched, NULL)$skipped))
  expect_true(isTRUE(search_sector_scaled_or_skip(fetched, NA_real_, NA_real_, NULL)$skipped))
  failed <- list(status = "request_failed", message = "timeout", sectors = empty_sectors())
  tbl <- other_years_table(plan_oy(integer(), integer()), claims_oy(), list(fetched),
                           list(search_one_or_skip(fetched, NULL)), failed,
                           threshold_oy, cfg_oy, "QLP")
  expect_identical(tbl$verdict, c("INDETERMINATE", "INDETERMINATE"))
  expect_match(tbl$verdict_reason, "request_failed: timeout", fixed = TRUE)
})

test_that("targets can branch over an empty plan through the padded inputs", {
  skip_if_not_installed("targets")
  dir <- withr::local_tempdir()
  script <- file.path(dir, "_targets.R")
  writeLines(c(
    "library(targets)",
    sprintf("source(%s)", deparse(file.path(project_root, "R", "other_years.R"))),
    "list(",
    "  tar_target(plan, tibble::tibble(tic_id = numeric(), sector = integer())),",
    "  tar_target(tic, other_years_branch_input(plan$tic_id)),",
    "  tar_target(sec, other_years_branch_input(plan$sector)),",
    "  tar_target(f, fetch_reduce_sector_or_skip(tic, sec, NULL),",
    "             pattern = map(tic, sec), iteration = 'list'),",
    "  tar_target(s, search_one_or_skip(f, NULL), pattern = map(f), iteration = 'list'),",
    "  tar_target(n, length(s))",
    ")"), script)
  store <- file.path(dir, "store")
  targets::tar_make(script = script, store = store, callr_function = NULL, reporter = "silent")
  expect_identical(targets::tar_read(n, store = store), 1L)
})

test_that("_targets.R feeds the other-years branches through the padding helpers", {
  txt <- paste(readLines(file.path(project_root, "_targets.R")), collapse = "\n")
  for (nm in c("other_tic", "other_sector", "other_exptime", "other_ref_exptime")) {
    expect_match(txt, sprintf("tar_target\\(%s, other_years_branch_input\\(", nm))
  }
  expect_match(txt, "fetch_reduce_sector_or_skip\\(other_tic")
  expect_match(txt, "search_one_or_skip\\(other_fetched")
  expect_match(txt, "search_sector_scaled_or_skip\\(other_fetched")
})

test_that("the claim AGREES, DISAGREES or is INDETERMINATE by the rule written before the run", {
  rec <- function(sector, year, verdict) {
    tibble::tibble(tic_id = 111, year = year, sector = sector, verdict = verdict, verdict_reason = verdict)
  }
  gap <- function(year) {
    tibble::tibble(tic_id = 111, year = year, sector = NA_integer_, verdict = "INDETERMINATE",
                   verdict_reason = "MAST lists no QLP light curve")
  }
  cl <- claims_oy()
  both <- other_years_claim_row(cl, dplyr::bind_rows(rec(6L, 2018L, "RECOVERED"), rec(32L, 2020L, "RECOVERED")))
  expect_identical(both$verdict, "AGREES")
  # one year with a searched sector and no recovery: DISAGREES
  miss <- other_years_claim_row(cl, dplyr::bind_rows(rec(6L, 2018L, "NOT RECOVERED"), rec(32L, 2020L, "RECOVERED")))
  expect_identical(miss$verdict, "DISAGREES")
  expect_match(miss$source, "2018: sector 6 NOT RECOVERED")
  # DISAGREES wins over a year that could not be judged
  mixed <- other_years_claim_row(cl, dplyr::bind_rows(rec(6L, 2018L, "NOT RECOVERED"), gap(2020L)))
  expect_identical(mixed$verdict, "DISAGREES")
  # a year that could not be judged and nothing negative: INDETERMINATE with the reason
  ind <- other_years_claim_row(cl, dplyr::bind_rows(rec(6L, 2018L, "RECOVERED"), gap(2020L)))
  expect_identical(ind$verdict, "INDETERMINATE")
  expect_match(ind$reason, "2020: MAST lists no QLP light curve")
  # one recovered sector is enough for its year; an unsearched sibling does not undo it
  sib <- other_years_claim_row(cl, dplyr::bind_rows(
    rec(6L, 2018L, "RECOVERED"), rec(7L, 2018L, "INDETERMINATE"), rec(32L, 2020L, "RECOVERED")))
  expect_identical(sib$verdict, "AGREES")
  none <- other_years_claim_row(claims_oy("sector 6"), both)
  expect_identical(none$verdict, "NOT CHECKED")
})

test_that("claims_vs_source carries the years verdict, and says NOT CHECKED without a search", {
  ephemeris <- as.character(jsonlite::toJSON(list(A = list(P = 3.1827, T0 = 3998.7, epochs = list(
    list(epoch = 101L, tc_btjd = 4301, tc_utc_calendar = "2026-11-01 03:46:50.716")))), auto_unbox = TRUE))
  src <- c(list(status = "ok", message = NA_character_, title = "TIC 111 test", md5 = "x"),
           parse_prereg_ephemeris(ephemeris))
  none <- claims_vs_source(claims_oy(), src)
  expect_identical(none$verdict[none$check == "other years"], "NOT CHECKED")
  tbl <- tibble::tibble(tic_id = 111, year = c(2018L, 2020L), sector = c(6L, 32L),
                        verdict = "RECOVERED", verdict_reason = "x")
  with <- claims_vs_source(claims_oy(), src, years_src = tbl)
  expect_identical(with$verdict[with$check == "other years"], "AGREES")
})

test_that("the segment minimum is rescaled to the cadence, and nothing else changes", {
  cfg <- list(seg_min_points = 720L, seg_gap_days = 0.5, bin_minutes = 10)
  s <- scale_search_cfg(cfg, 1800, 200)
  expect_identical(s$seg_min_points, 80L) # one day at 30 minutes
  expect_identical(scale_search_cfg(cfg, 600, 200)$seg_min_points, 240L)
  expect_identical(scale_search_cfg(cfg, 200, 200)$seg_min_points, 720L)
  # rounded up, so a segment of exactly one day is kept
  expect_identical(scale_search_cfg(cfg, 700, 200)$seg_min_points, 206L)
  expect_identical(s[setdiff(names(s), "seg_min_points")], cfg[setdiff(names(cfg), "seg_min_points")])
  # an unknown cadence leaves the settings alone
  expect_identical(scale_search_cfg(cfg, NA_real_, 200), cfg)
  expect_identical(scale_search_cfg(cfg, 600, NA_real_), cfg)
  expect_identical(scale_search_cfg(cfg, 0, 200), cfg)
  seen <- NULL
  local_override("search_one", function(item, cfg) {
    seen <<- cfg
    "searched"
  })
  expect_identical(search_sector_scaled(list(), 1800, 200, cfg), "searched")
  expect_identical(seen$seg_min_points, 80L)
})

test_that("the plan carries the cadence of the searched sector, from the MAST reply", {
  q <- parse_mast_sectors(mast_reply(), 111)
  plan <- other_years_plan(claims_oy(), q, "QLP")
  expect_identical(plan$ref_exptime_s, c(200, 200))
  expect_identical(plan$exptime_s, c(1800, 600))
  # a reply without the searched sector gives NA, so the scaling leaves the settings alone
  no98 <- parse_mast_sectors(mast_reply(rows = list(
    list(sequence_number = 6, provenance_name = "QLP", t_exptime = 1800, t_min = 58467.8))), 111)
  expect_true(is.na(other_years_plan(claims_oy(), no98, "QLP")$ref_exptime_s))
})

test_that("the variant is its own row in claims_vs_source and never changes the rule's row", {
  ephemeris <- as.character(jsonlite::toJSON(list(A = list(P = 3.1827, T0 = 3998.7, epochs = list(
    list(epoch = 101L, tc_btjd = 4301, tc_utc_calendar = "2026-11-01 03:46:50.716")))), auto_unbox = TRUE))
  src <- c(list(status = "ok", message = NA_character_, title = "TIC 111 test", md5 = "x"),
           parse_prereg_ephemeris(ephemeris))
  rule <- tibble::tibble(tic_id = 111, year = c(2018L, 2020L), sector = c(6L, 32L),
                         verdict = c("INDETERMINATE", "RECOVERED"), verdict_reason = c("not searched", "x"))
  variant <- rule
  variant$verdict <- "RECOVERED"
  out <- claims_vs_source(claims_oy(), src, years_src = rule, years_scaled_src = variant)
  expect_identical(out$verdict[out$check == "other years"], "INDETERMINATE")
  expect_identical(out$verdict[out$check == OTHER_YEARS_VARIANT_CHECK], "AGREES")
  expect_match(OTHER_YEARS_VARIANT_CHECK, "post hoc")
  without <- claims_vs_source(claims_oy(), src, years_src = rule)
  expect_false(OTHER_YEARS_VARIANT_CHECK %in% without$check)
})

test_that("the run-log rows name each step and keep the NA of a step that did not run", {
  manifest <- tibble::tibble(tic_id = 111, status = c("ok", "download_failed"),
                             download_seconds = c(1, 2), reduce_seconds = c(0.5, NA), bytes = c(100, 0))
  summary <- tibble::tibble(search_status = c("ok", "no_data"), bin_seconds = c(0.1, NA),
                            bls_seconds = c(3, NA), flipped_seconds = c(2, NA))
  pq <- withr::local_tempfile(fileext = ".parquet")
  writeLines("x", pq)
  rows <- other_years_run_log_rows("sources", "r1", 2L, 0.4, manifest, summary,
                                   c(other_years = pq), 9, "abc", "2026-11-02T00:00:00Z")
  expect_true(all(c("other_years:mast_query", "other_years:download", "other_years:bls_real",
                    "total_wall") %in% rows$step))
  expect_equal(rows$seconds_sum[rows$step == "other_years:download"], 3)
  expect_equal(rows$n_stars[rows$step == "other_years:bls_real"], 1L)
})

test_that("the other-years stage reads only its own settings, and no function mentions CONFIG", {
  expect_setequal(CONFIG_STAGES$other_years,
                  c("tic_api_url", "other_years_provenance", "download_tries", "download_timeout_s"))
  expect_identical(CONFIG$other_years_provenance, "QLP")
})

# ---- the older QLP column names ---------------------------------------------------------------
# A small FITS file with the layout of a QLP light curve, written by astropy
# (invented numbers): the flux pair is DET_FLUX / DET_FLUX_ERR (sector-98 files)
# or KSPSAP_FLUX / KSPSAP_FLUX_ERR (older sectors).
write_qlp_fixture <- function(path, pair) {
  skip_if_not(reticulate::py_module_available("astropy"), "astropy is not available here")
  fits <- reticulate::import("astropy.io.fits", convert = FALSE)
  np <- reticulate::import("numpy", convert = FALSE)
  n <- 6L
  col <- function(name, x, fmt, dtype) fits$Column(name = name, format = fmt, array = np$array(x, dtype = dtype))
  cols <- list(
    col("TIME", seq(1, by = 0.1, length.out = n), "D", "float64"),
    col("CADENCENO", 1:n, "J", "int32"),
    col(pair[1], c(1.001, 0.999, 1, 1.002, 1, 1), "D", "float64"),
    col(pair[2], rep(0.0005, n), "D", "float64"),
    col("QUALITY", c(0L, 0L, 8L, 0L, 0L, 0L), "J", "int32"),
    col("ORBITID", c(1L, 1L, 1L, 1L, 2L, 2L), "J", "int32")
  )
  primary <- fits$PrimaryHDU()
  for (k in list(list("TESSMAG", 9.7), list("RADIUS", 0.65), list("TEFF", 4010.0),
                 list("CAMERA", 1L), list("CCD", 2L))) {
    primary$header$set(k[[1]], k[[2]])
  }
  tbl <- fits$BinTableHDU$from_columns(cols)
  fits$HDUList(list(primary, tbl))$writeto(path, overwrite = TRUE)
  invisible(path)
}

test_that("read_qlp_fits, the one reader, reads either flux pair", {
  det <- write_qlp_fixture(withr::local_tempfile(fileext = ".fits"), c("DET_FLUX", "DET_FLUX_ERR"))
  old <- write_qlp_fixture(withr::local_tempfile(fileext = ".fits"), c("KSPSAP_FLUX", "KSPSAP_FLUX_ERR"))
  a <- read_qlp_fits(det, 1)
  expect_identical(a$flux_column, "DET_FLUX")
  expect_equal(a$data$flux, c(1.001, 0.999, 1, 1.002, 1, 1))
  expect_equal(a$data$quality, c(0, 0, 8, 0, 0, 0))
  b <- read_qlp_fits(old, 1)
  expect_identical(b$flux_column, "KSPSAP_FLUX")
  expect_identical(b$data, a$data)
  expect_equal(b$data$flux_err, rep(0.0005, 6))
  expect_equal(b$stellar$radius, 0.65)
  neither <- write_qlp_fixture(withr::local_tempfile(fileext = ".fits"), c("SAP_FLUX", "SAP_FLUX_ERR"))
  expect_error(read_qlp_fits(neither, 1), "lacks the expected columns")
})

test_that("there is one FITS reader: no read_qlp_fits_any anywhere in R/", {
  src <- unlist(lapply(list.files(testthat::test_path("..", "..", "R"), full.names = TRUE), readLines))
  expect_false(any(grepl("read_qlp_fits_any", src, fixed = TRUE)))
  expect_equal(sum(grepl("^read_qlp_fits <- function", src)), 1)
})

test_that("fetch_reduce_sector gives fetch_reduce_star's result, plus the sector and the flux column", {
  det <- write_qlp_fixture(withr::local_tempfile(fileext = ".fits"), c("DET_FLUX", "DET_FLUX_ERR"))
  old <- write_qlp_fixture(withr::local_tempfile(fileext = ".fits"), c("KSPSAP_FLUX", "KSPSAP_FLUX_ERR"))
  asked <- character()
  serve <- function(path) {
    function(url, dest, ...) {
      asked <<- c(asked, url)
      file.copy(path, dest, overwrite = TRUE)
      list(ok = TRUE, bytes = file.size(dest), message = NA_character_)
    }
  }
  cfg <- list(sector = 98L, mast_base = "https://example.org/", download_tries = 1L,
              download_timeout_s = 1, orbit_gap_days = 1)
  local_override("download_with_retry", serve(det))
  s <- fetch_reduce_sector(111, 98L, cfg)
  r <- fetch_reduce_star(111, cfg)
  expect_equal(s$cadences, r$cadences)
  expect_equal(s$quality_bits, r$quality_bits)
  expect_equal(s$quality_cadences, r$quality_cadences)
  # the fetch functions return finite as logical; the 0/1 integer is made at the file write
  # (quality_cadences_for_file(), tests/testthat/test-parquet-logical.R)
  expect_type(r$quality_cadences$finite, "logical")
  expect_type(s$quality_cadences$finite, "logical")
  expect_identical(s$manifest$flux_column, "DET_FLUX")
  expect_identical(s$manifest$sector, 98L)
  expect_equal(nrow(s$cadences), 5L) # the cadence with QUALITY 8 is dropped
  # an older sector: the settings' sector is replaced by the asked one, in the address
  local_override("download_with_retry", serve(old))
  o <- fetch_reduce_sector(111, 6L, cfg)
  expect_identical(o$manifest$status, "ok")
  expect_identical(o$manifest$flux_column, "KSPSAP_FLUX")
  expect_match(tail(asked, 1), "s0006", fixed = TRUE)
  # failures keep the sector and say why
  local_override("download_with_retry", function(url, dest, ...) list(ok = FALSE, bytes = 0, message = "HTTP 404"))
  f <- fetch_reduce_sector(111, 6L, cfg)
  expect_identical(f$manifest$status, "download_failed")
  expect_identical(f$manifest$sector, 6L)
  expect_identical(f$manifest$message, "HTTP 404")
  local_override("download_with_retry", function(url, dest, ...) {
    writeLines("not a fits file", dest)
    list(ok = TRUE, bytes = file.size(dest), message = NA_character_)
  })
  p <- fetch_reduce_sector(111, 6L, cfg)
  expect_identical(p$manifest$status, "parse_failed")
  expect_null(p$cadences)
})
