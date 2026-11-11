testthat::local_edition(3)

# plans/0027-exofop-request.md: the request, the parser and the outcomes. No test touches the network: replies are
# synthetic text, and the fetch tests read a file:// address of a temporary file.
cfg_x <- stage_cfg(CONFIG, CONFIG_STAGES$exofop)
cfg_x$exofop_target_ext <- "csv"
cfg_f <- stage_cfg(CONFIG, CONFIG_STAGES$forecast)
OFFSET <- cfg_f$forecast_btjd_offset
TIC <- 4206066
CLAIM <- 3.18
TOL <- 0.01
ok_fetch <- list(status = "cached", http = NA_integer_, bytes = 1, sha256 = NA_character_, fetched_utc = NA_character_,
                 path = "x", message = NA_character_)

toi_csv <- function(rows) {
  paste(c("TIC ID,TOI,Epoch (BJD),Epoch (BJD) err,Period (days),Period (days) err,Duration (hours),Depth (ppm),TFOPWG Disposition",
          rows), collapse = "\n")
}
# one TOI row for the star: epoch as a BJD (OFFSET + 4300), period 3.18 d
star_row <- sprintf("%.0f,9999.01,%.5f,0.00120,3.18000,0.00001,2.5,1500,PC", TIC, OFFSET + 4300)
classify <- function(text, kind = "toi_table", fetch = ok_fetch, claim = CLAIM, cfg = cfg_x) {
  exofop_classify(fetch, text, kind, TIC, claim, TOL, cfg, OFFSET)
}

test_that("FOUND: the star's row gives its period, epoch (BJD converted to BTJD and labelled) and errors", {
  r <- classify(toi_csv(c("111,1.01,2459000.1,0.1,1.5,0.1,1,10,CP", star_row)))
  expect_identical(r$outcome, "FOUND")
  expect_equal(nrow(r$rows), 1L)                        # the other star's row is not kept
  expect_equal(r$chosen$period_d, 3.18)
  expect_equal(r$chosen$period_err_d, 1e-5)
  expect_equal(r$chosen$epoch_btjd, 4300)
  expect_identical(r$chosen$epoch_scale, "BJD")
  expect_equal(r$chosen$epoch_input, OFFSET + 4300)
  expect_equal(r$chosen$epoch_err_d, 0.0012)
  expect_equal(r$chosen$duration_h, 2.5)
  expect_equal(r$chosen$depth, 1500)
  expect_identical(r$chosen$disposition, "PC")
  expect_identical(r$chosen$source, "toi_table")
})

test_that("an epoch already in BTJD is kept and labelled BTJD", {
  r <- classify(toi_csv(sprintf("%.0f,9999.01,4300.5,0.001,3.18,0.00001,2.5,1500,PC", TIC)))
  expect_identical(r$outcome, "FOUND")
  expect_equal(r$chosen$epoch_btjd, 4300.5)
  expect_identical(r$chosen$epoch_scale, "BTJD")
})

test_that("NOT_A_TOI is a well-formed table with other stars and none for this one; an ERROR is never that outcome", {
  nt <- classify(toi_csv(c("111,1.01,2459000.1,0.1,1.5,0.1,1,10,CP", "222,2.01,2459000.2,0.1,2.5,0.1,1,10,CP")))
  expect_identical(nt$outcome, "NOT_A_TOI")
  expect_equal(nrow(nt$rows), 0L)
  # the error and the negative-result paths never share an outcome: each of these is INDETERMINATE, with its reason
  errors <- list(
    html = classify("<!DOCTYPE html><html><body>Service unavailable</body></html>"),
    empty = classify(""),
    na_text = classify(NA_character_),
    one_column = classify("just one column\nvalue"),
    # a complete ephemeris row, but the table has no TIC column: it must not be taken for our star's
    no_tic_column = classify("TOI,Epoch (BJD),Epoch (BJD) err,Period (days),Period (days) err\n1.01,2457004300,0.1,3.18,0.001"),
    header_only = classify(toi_csv(character())),
    failed_request = classify("ignored", fetch = utils::modifyList(ok_fetch, list(status = "request_failed", message = "HTTP 503"))),
    refused = classify("ignored", fetch = utils::modifyList(ok_fetch, list(status = "refused", message = "no documented URL for this request")))
  )
  for (nm in names(errors)) {
    expect_identical(errors[[nm]]$outcome, "INDETERMINATE", info = nm)
    expect_true(nzchar(errors[[nm]]$reason), info = nm)
  }
  expect_match(errors$failed_request$reason, "HTTP 503")
  expect_match(errors$refused$reason, "no documented URL")
  expect_false(identical(nt$outcome, errors$html$outcome))
})

test_that("a row without errors, or with a period away from the claim, is INDETERMINATE and says which", {
  no_err <- classify(toi_csv(sprintf("%.0f,9999.01,%.5f,,3.18000,,2.5,1500,PC", TIC, OFFSET + 4300)))
  expect_identical(no_err$outcome, "INDETERMINATE")
  expect_match(no_err$reason, "both errors")
  expect_equal(nrow(no_err$rows), 1L)                    # the row is still kept
  far <- classify(toi_csv(sprintf("%.0f,9999.01,%.5f,0.001,5.00000,0.00001,2.5,1500,PC", TIC, OFFSET + 4300)))
  expect_identical(far$outcome, "INDETERMINATE")
  expect_match(far$reason, "within")
  # just inside and just outside the tolerance
  edge <- function(p) classify(toi_csv(sprintf("%.0f,9.01,%.5f,0.001,%.6f,0.00001,2.5,1500,PC", TIC, OFFSET + 4300, p)))$outcome
  expect_identical(edge(CLAIM * (1 + 0.9 * TOL)), "FOUND")
  expect_identical(edge(CLAIM * (1 + 1.1 * TOL)), "INDETERMINATE")
})

test_that("a target record in JSON: FOUND from its planet rows; named with no TOI is NOT_A_TOI; mentioning a TOI without a row is INDETERMINATE", {
  cfg_j <- utils::modifyList(cfg_x, list(exofop_target_ext = "json"))
  found <- jsonlite::toJSON(list(basic_info = list(tic_id = TIC),
    planet_parameters = list(list(toi = "9999.01", per = 3.18, per_e = 1e-5, epoch = OFFSET + 4300, epoch_e = 0.0012,
                                  disposition = "PC"))), auto_unbox = TRUE, digits = NA)
  r <- classify(as.character(found), "target", cfg = cfg_j)
  expect_identical(r$outcome, "FOUND")
  expect_equal(r$chosen$epoch_btjd, 4300)
  expect_identical(r$chosen$source, "target")
  none <- jsonlite::toJSON(list(basic_info = list(tic_id = TIC, tmag = 12.3), magnitudes = list(list(band = "V", value = 13))),
                           auto_unbox = TRUE)
  expect_identical(classify(as.character(none), "target", cfg = cfg_j)$outcome, "NOT_A_TOI")
  mention <- jsonlite::toJSON(list(basic_info = list(tic_id = TIC), note = "TOI alert pending"), auto_unbox = TRUE)
  expect_identical(classify(as.character(mention), "target", cfg = cfg_j)$outcome, "INDETERMINATE")
  other <- jsonlite::toJSON(list(basic_info = list(tic_id = 1234567)), auto_unbox = TRUE)
  expect_identical(classify(as.character(other), "target", cfg = cfg_j)$outcome, "INDETERMINATE")  # does not name our star
  expect_identical(classify("{not json", "target", cfg = cfg_j)$outcome, "INDETERMINATE")
})

test_that("column names are matched after dropping case and punctuation, first candidate wins; unrelated tables are not read as TOIs", {
  expect_identical(exofop_norm("Period (days) err"), "perioddayserr")
  df <- data.frame(`TIC ID` = "1", `Period (days)` = "3", check.names = FALSE)
  expect_identical(exofop_pick_columns(df, cfg_x)[["period"]], "Period (days)")
  expect_true(is.na(exofop_pick_columns(df, cfg_x)[["epoch"]]))
  blocks <- list(data.frame(band = "V", value = "13"))
  expect_equal(nrow(exofop_rows(blocks, TIC, "target", cfg_x, OFFSET)$rows), 0L)
})

test_that("the exofop forecast: one component per transit, weight 1, unscaled, inside the window", {
  chosen <- tibble::tibble(id = "9999.01", period_d = 3.18, period_err_d = 1e-5, epoch_btjd = 4300, epoch_err_d = 0.0012)
  eph <- list(ok = TRUE, t0 = 4300.2, period = 3.18)
  f <- exofop_forward(chosen, eph, TIC, "A", cfg_f)
  expect_true(f$ok)
  start <- forecast_utc_to_btjd(cfg_f$forecast_s110_start_utc, cfg_f)
  end <- forecast_utc_to_btjd(cfg_f$forecast_s110_end_utc, cfg_f)
  want_n <- Filter(function(n) 4300 + n * 3.18 >= start && 4300 + n * 3.18 <= end, seq(0, 1000))
  expect_equal(nrow(f$components), length(want_n))
  expect_equal(f$components$mean, 4300 + want_n * 3.18)
  expect_equal(f$components$sd, sqrt(0.0012^2 + want_n^2 * 1e-5^2))   # unscaled
  expect_true(all(f$components$weight == 1))
  expect_true(all(f$components$alias == 1L))
  expect_true(all(f$forecasts$source == "exofop"))
  expect_equal(f$forecasts$median, f$components$mean, tolerance = 1e-6)
  expect_true(all(f$forecasts$lo95 < f$forecasts$lo68 & f$forecasts$lo68 < f$forecasts$median &
                    f$forecasts$median < f$forecasts$hi68 & f$forecasts$hi68 < f$forecasts$hi95))
  expect_true(all(f$forecasts$median >= start & f$forecasts$median <= end))
  # the 68 % half-width is the sd of one normal (one component, no scaling)
  expect_equal((f$forecasts$hi68 - f$forecasts$lo68) / 2, f$components$sd * stats::qnorm(0.5 + cfg_f$forecast_inner / 2),
               tolerance = 1e-6)
  # the labels are the cycles of our fit nearest in time, and the rows are the shape plan 0026's frozen table reads
  expect_equal(f$forecasts$cycle, as.integer(round((f$forecasts$median - eph$t0) / eph$period)))
  frozen <- forecast_frozen_table(utils::modifyList(f, list()), TIC, "A", cfg_f)
  expect_true(all(frozen$source == "exofop"))
  expect_equal(sum(frozen$row_type == "forecast"), length(want_n))
})

test_that("no forecast without an ephemeris row, and none when no transit falls in the window", {
  expect_false(exofop_forward(NULL, list(ok = FALSE), TIC, "A", cfg_f)$ok)
  bad <- tibble::tibble(id = "x", period_d = NA_real_, period_err_d = 1, epoch_btjd = 1, epoch_err_d = 1)
  expect_false(exofop_forward(bad, list(ok = FALSE), TIC, "A", cfg_f)$ok)
  # a 100 d period whose transits miss the 27 d window
  start <- forecast_utc_to_btjd(cfg_f$forecast_s110_start_utc, cfg_f)
  miss <- tibble::tibble(id = "x", period_d = 100, period_err_d = 0.001, epoch_btjd = start + 30, epoch_err_d = 0.01)
  r <- exofop_forward(miss, list(ok = FALSE), TIC, "A", cfg_f)
  expect_false(r$ok)
  expect_match(r$reason, "window")
})

test_that("request 2 is made only after a reply that settled nothing; the result takes the table's answer then", {
  r_found <- list(outcome = "FOUND", reason = "a", rows = exofop_empty_rows(), chosen = NULL)
  r_not <- list(outcome = "NOT_A_TOI", reason = "b", rows = exofop_empty_rows(), chosen = NULL)
  r_ind <- list(outcome = "INDETERMINATE", reason = "c", rows = exofop_empty_rows(), chosen = NULL)
  expect_false(exofop_need_toi_table(ok_fetch, r_found))
  expect_false(exofop_need_toi_table(ok_fetch, r_not))
  expect_true(exofop_need_toi_table(ok_fetch, r_ind))
  expect_true(exofop_need_toi_table(utils::modifyList(ok_fetch, list(status = "fetched")), r_ind))
  # a failed or refused request 1 is not escalated
  expect_false(exofop_need_toi_table(utils::modifyList(ok_fetch, list(status = "request_failed")), r_ind))
  expect_false(exofop_need_toi_table(utils::modifyList(ok_fetch, list(status = "refused")), r_ind))
  expect_identical(exofop_combine(r_found, NULL)$from, "target_record")
  expect_identical(exofop_combine(r_not, r_found)$outcome, "NOT_A_TOI")      # request 1 settled it
  r2 <- exofop_combine(r_ind, r_not)
  expect_identical(r2$outcome, "NOT_A_TOI")
  expect_identical(r2$from, "toi_table")
  both <- exofop_combine(r_ind, r_ind)
  expect_identical(both$outcome, "INDETERMINATE")
  expect_match(both$reason, "target record: c")
  expect_identical(exofop_combine(r_ind, NULL)$outcome, "INDETERMINATE")
})

test_that("a fetch is made once: cached afterwards, logged with its sha256, refused with no URL, a failure not repeated", {
  d <- withr::local_tempdir()
  src <- file.path(d, "reply.csv")
  writeLines("a,b\n1,2", src)
  cfg <- utils::modifyList(cfg_x, list(data_dir = d, run_log_csv = file.path(d, "run_log.csv"), exofop_min_gap_s = 0))
  path <- file.path(d, "exofop", "target.csv")
  url <- paste0("file://", src)
  f1 <- exofop_fetch_cached(url, path, cfg, "target", git_sha = "abc123")
  expect_identical(f1$status, "fetched")
  expect_true(file.exists(path))
  expect_equal(f1$sha256, file_sha256(src))
  expect_equal(f1$bytes, as.numeric(file.size(src)))
  log <- utils::read.csv(cfg$run_log_csv, stringsAsFactors = FALSE)
  expect_equal(nrow(log), 1L)
  expect_identical(log$stage, cfg$exofop_log_stage)
  expect_match(log$step, f1$sha256, fixed = TRUE)
  expect_match(log$timestamp_utc, "^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}Z$")
  # the source is gone: a second call must read the cache, never request again
  file.remove(src)
  f2 <- exofop_fetch_cached(url, path, cfg, "target", git_sha = "abc123")
  expect_identical(f2$status, "cached")
  expect_equal(f2$sha256, f1$sha256)
  expect_equal(nrow(utils::read.csv(cfg$run_log_csv)), 1L)                 # no second log row
  # no URL, no request
  r <- exofop_fetch_cached(NA_character_, file.path(d, "exofop", "none.csv"), cfg, "none")
  expect_identical(r$status, "refused")
  expect_match(r$message, "no documented URL")
  expect_false(file.exists(file.path(d, "exofop", "none.csv")))
  # a request that fails writes nothing to the cache and is not repeated
  bad_path <- file.path(d, "exofop", "bad.csv")
  bad <- exofop_fetch_cached(paste0("file://", file.path(d, "missing.csv")), bad_path, cfg, "bad")
  expect_identical(bad$status, "request_failed")
  expect_false(file.exists(bad_path))
  again <- exofop_fetch_cached(paste0("file://", src), bad_path, cfg, "bad")     # even with a good address now
  expect_identical(again$status, "earlier_failure")
  # a non-https address is refused
  expect_identical(exofop_fetch_cached("http://example.org/x", file.path(d, "exofop", "h.csv"), cfg, "h")$status, "refused")
})

test_that("two requests are at least exofop_min_gap_s apart", {
  d <- withr::local_tempdir()
  src <- file.path(d, "r.csv")
  writeLines("a,b\n1,2", src)
  cfg <- utils::modifyList(cfg_x, list(data_dir = d, run_log_csv = file.path(d, "run_log.csv"), exofop_min_gap_s = 1.2))
  t0 <- Sys.time()
  exofop_fetch_cached(paste0("file://", src), file.path(d, "exofop", "one.csv"), cfg, "one")
  exofop_fetch_cached(paste0("file://", src), file.path(d, "exofop", "two.csv"), cfg, "two")
  expect_gte(as.numeric(difftime(Sys.time(), t0, units = "secs")), 1.2)
})

test_that("the exofop forecast freezes in its own write-once file, apart from plan 0026's", {
  d <- withr::local_tempdir()
  chosen <- tibble::tibble(id = "9999.01", period_d = 3.18, period_err_d = 1e-5, epoch_btjd = 4300, epoch_err_d = 0.0012)
  f <- exofop_forward(chosen, list(ok = TRUE, t0 = 4300.2, period = 3.18), TIC, "A", cfg_f)
  tab <- forecast_frozen_table(f, TIC, "A", cfg_f)
  csv <- file.path(d, paste0(cfg_x$exofop_frozen_stem, ".csv"))
  sha <- file.path(d, paste0(cfg_x$exofop_frozen_stem, ".sha256"))
  expect_false(identical(cfg_x$exofop_frozen_stem, cfg_f$forecast_frozen_stem))
  w <- forecast_freeze(tab, csv, sha, cfg_f, today = as.Date("2026-11-10"))
  expect_identical(w$status, "written")
  expect_identical(forecast_freeze(tab, csv, sha, cfg_f, today = as.Date("2026-11-10"))$status, "verified")
  # a changed byte stops it
  writeLines(c(readLines(csv), "tampered"), csv)
  expect_error(forecast_freeze(tab, csv, sha, cfg_f, today = as.Date("2026-11-10")), "does not match its hash")
})

test_that("the exofop settings are one home: the stage lists every exofop_ key, and the help URL is https", {
  keys <- grep("^exofop_", names(CONFIG), value = TRUE)
  followup_keys <- c("exofop_toi_url", "exofop_ctoi_url")               # the older follow-up stage's
  expect_setequal(setdiff(keys, followup_keys), grep("^exofop_", CONFIG_STAGES$exofop, value = TRUE))
  expect_match(CONFIG$exofop_help_url, "^https://")
  expect_false(grepl("@|mailto", CONFIG$exofop_user_agent))
  expect_gte(CONFIG$exofop_min_gap_s, 5)
})

test_that("a cached reply is read as text; no reply gives NA, never an empty string that parses as nothing", {
  d <- withr::local_tempdir()
  p <- file.path(d, "r.csv")
  writeLines("a,b\n1,2", p)
  expect_identical(exofop_read_reply(utils::modifyList(ok_fetch, list(path = p))), "a,b\n1,2\n")
  expect_true(is.na(exofop_read_reply(utils::modifyList(ok_fetch, list(status = "refused", path = p)))))
  expect_true(is.na(exofop_read_reply(utils::modifyList(ok_fetch, list(path = file.path(d, "none"))))))
})

test_that("forecast_tables adds the exofop rows with their own hash, and leaves the frozen rows as they were", {
  chosen <- tibble::tibble(id = "9999.01", period_d = 3.18, period_err_d = 1e-5, epoch_btjd = 4300, epoch_err_d = 0.0012)
  f <- exofop_forward(chosen, list(ok = TRUE, t0 = 4300.2, period = 3.18), TIC, "A", cfg_f)
  ours <- list(forecasts = tibble::tibble(example = "s110_forward", star = TIC, signal = "A", source = "ours", sector = 110L,
                                          cycle = 1L, median = 4350, lo68 = 4349, hi68 = 4351, lo95 = 4348, hi95 = 4352,
                                          scale_s = 6.5, n_alias = 2L),
               components = tibble::tibble(source = "ours", cycle = 1L, alias = 1L, weight = 1, mean = 4350, sd = 1),
               sha256 = strrep("a", 64))
  ex <- list(forecasts = tibble::as_tibble(f$forecasts), components = f$components, sha256 = strrep("b", 64))
  bt <- list(forecasts = tibble::tibble(), components = tibble::tibble(), observations = tibble::tibble(), scores = tibble::tibble())
  without <- forecast_tables(ours, bt, TIC, "A", cfg_f)
  with <- forecast_tables(ours, bt, TIC, "A", cfg_f, extra = ex)
  expect_identical(without$forecasts$source, "ours")
  expect_equal(with$forecasts[with$forecasts$source == "ours", ], without$forecasts)
  e <- with$forecasts[with$forecasts$source == "exofop", ]
  expect_equal(nrow(e), nrow(f$forecasts))
  expect_true(all(e$frozen_sha256 == strrep("b", 64)))
  expect_true(all(with$forecasts$frozen_sha256[with$forecasts$source == "ours"] == strrep("a", 64)))
  expect_equal(sum(with$forecast_components$source == "exofop"), nrow(f$components))
  expect_true(all(!is.na(e$median_utc)))
})

# ---- request 0b: the "ExoFOP Download Functions" page (plan 0027, dated note 2026-11-11) -----------------------------------
BASE <- "https://exofop.ipac.caltech.edu/tess/"
# the shape of ExoFOP's front page: a menu whose last anchor is not closed (the text runs to the next tag)
menu <- paste0('<ul><li><a href="view_toi.php">TOI table</a></li>\n',
               '<li><a href="Introduction_to_ExoFOP_php_functions.php">ExoFOP Download Functions</li></ul>')

test_that("the link's address is read from the reply and resolved against the front page; nothing is typed", {
  r <- exofop_link_url(menu, "ExoFOP Download Functions", BASE)
  expect_identical(r$url, "https://exofop.ipac.caltech.edu/tess/Introduction_to_ExoFOP_php_functions.php")
  expect_true(is.na(r$reason))
  # case and spacing of the link text do not matter
  expect_identical(exofop_link_url(menu, "  exofop   download FUNCTIONS ", BASE)$url, r$url)
  # a root-relative and an absolute address on the same site
  expect_identical(exofop_link_url('<a href="/tess/f.php">F</a>', "F", BASE)$url, "https://exofop.ipac.caltech.edu/tess/f.php")
  expect_identical(exofop_link_url('<a href="https://exofop.ipac.caltech.edu/x/f.php">F</a>', "F", BASE)$url,
                   "https://exofop.ipac.caltech.edu/x/f.php")
})

test_that("a missing link, two different targets, another site or a non-https address give NA with a reason, never a URL", {
  bad <- list(
    missing = exofop_link_url(menu, "No Such Link", BASE),
    no_links = exofop_link_url("plain text", "x", BASE),
    na_reply = exofop_link_url(NA_character_, "x", BASE),
    two = exofop_link_url('<a href="a.php">F</a><a href="b.php">F</a>', "F", BASE),
    other_site = exofop_link_url('<a href="https://evil.example.org/f.php">F</a>', "F", BASE),
    http = exofop_link_url('<a href="http://exofop.ipac.caltech.edu/tess/f.php">F</a>', "F", BASE),
    script = exofop_link_url('<a href="javascript:void(0)">F</a>', "F", BASE),
    up = exofop_link_url('<a href="../../etc/f.php">F</a>', "F", BASE),
    scheme_relative_other = exofop_link_url('<a href="//evil.example.org/f.php">F</a>', "F", BASE)
  )
  for (nm in names(bad)) {
    expect_true(is.na(bad[[nm]]$url), info = nm)
    expect_true(nzchar(bad[[nm]]$reason), info = nm)
  }
  # the same link twice with the same target is one link
  expect_identical(exofop_link_url('<a href="a.php">F</a> <a href="a.php">F</a>', "F", BASE)$url, "https://exofop.ipac.caltech.edu/tess/a.php")
})

test_that("a link that cannot be resolved means no request: the fetch is refused and writes nothing", {
  d <- withr::local_tempdir()
  cfg <- utils::modifyList(cfg_x, list(data_dir = d, run_log_csv = file.path(d, "run_log.csv"), exofop_min_gap_s = 0))
  link <- exofop_link_url(menu, "No Such Link", BASE)
  f <- exofop_fetch_cached(link$url, exofop_paths(cfg)$functions, cfg, "functions", max_bytes = cfg$exofop_max_bytes)
  expect_identical(f$status, "refused")
  expect_false(file.exists(exofop_paths(cfg)$functions))
  expect_false(file.exists(cfg$run_log_csv))
})

test_that("documented addresses are listed from hrefs and from text, only on the page's own site, and nothing is judged", {
  page <- paste0('<html><body><p>Get the TOI table: download_toi.php?sort=toi&amp;output=csv (CSV) or ',
                 'https://exofop.ipac.caltech.edu/tess/download_target.php?id=TICID&output=json.</p>',
                 '<a href="view_toi.php">view</a> <a href="https://evil.example.org/x.php">other site</a>',
                 '<p>see https://evil.example.org/y.csv</p></body></html>')
  u <- exofop_documented_urls(page, "https://exofop.ipac.caltech.edu/tess/Introduction.php")
  expect_true(all(startsWith(u$url, "https://exofop.ipac.caltech.edu/")))
  expect_true("https://exofop.ipac.caltech.edu/tess/view_toi.php" %in% u$url)
  expect_true(any(grepl("download_toi.php?sort=toi&output=csv", u$url, fixed = TRUE)))
  expect_true(any(grepl("download_target.php?id=TICID&output=json", u$url, fixed = TRUE)))
  expect_false(any(grepl("evil", u$url)))
  expect_setequal(names(u), c("url", "found_as", "context"))
  expect_equal(nrow(exofop_documented_urls(NA_character_, BASE)), 0L)
  expect_equal(nrow(exofop_documented_urls("no links here", BASE)), 0L)
})

test_that("request 0b is one of the exofop requests: its file is in the cache paths, and its target is a network target", {
  expect_match(exofop_paths(cfg_x)$functions, "functions\\.html$")
  expect_true("exofop_functions_file" %in% PIPELINE_NETWORK_TARGETS$main)
})

test_that("an address written in HTML has its &amp; read as &, so the listed address is the one to request", {
  expect_identical(exofop_resolve_href("target.php?id=1&amp;json", BASE), "https://exofop.ipac.caltech.edu/tess/target.php?id=1&json")
  expect_identical(exofop_resolve_href("a.php?x=1&#38;y=2", BASE), "https://exofop.ipac.caltech.edu/tess/a.php?x=1&y=2")
  u <- exofop_documented_urls('<a href="t.php?id=1&amp;json">t</a> t.php?id=2&amp;json', BASE)
  expect_false(any(grepl("&amp;", u$url, fixed = TRUE)))
  expect_true(all(c("https://exofop.ipac.caltech.edu/tess/t.php?id=1&json", "https://exofop.ipac.caltech.edu/tess/t.php?id=2&json") %in% u$url))
})

test_that("the addresses of requests 1 and 2 are ones the Download Functions page documents (plans/exofop_urls.csv), not typed guesses", {
  skip_if_not(file.exists("plans/exofop_urls.csv") || file.exists("../../plans/exofop_urls.csv"), "no recorded table of documented addresses")
  path <- if (file.exists("plans/exofop_urls.csv")) "plans/exofop_urls.csv" else "../../plans/exofop_urls.csv"
  doc <- utils::read.csv(path, stringsAsFactors = FALSE)
  expect_gt(nrow(doc), 0L)
  expect_true(all(startsWith(doc$url, "https://exofop.ipac.caltech.edu/")))
  # request 1: the documented template, with the page's own sample id in place of ours, must be listed
  sample_id <- regmatches(doc$url, regexpr("target\\.php\\?id=[0-9]+&json", doc$url))
  expect_gt(length(sample_id), 0L)
  template <- sub("\\{id\\}", "[nnnnnnnnn]", CONFIG$exofop_target_url)
  expect_true(any(sub("[0-9]+", "[nnnnnnnnn]", doc$url) == template))
  expect_identical(CONFIG$exofop_target_ext, "json")                      # the template ends in &json
  # request 2: listed exactly
  expect_true(CONFIG$exofop_toi_table_url %in% doc$url)
  expect_match(CONFIG$exofop_toi_table_url, "^https://")
})

cfg_json <- utils::modifyList(cfg_x, list(exofop_target_ext = "json"))

# ---- the shape of the real target record (target.php?id=<TIC>&json, plan 0027 request 1) ----------------------------------
# Synthetic values in the real structure: basic_info, tois (rows with the dispositions), planet_parameters (a provenance row
# of empty fields, then one row per TOI with per, per_e, epoch (BJD), epoch_e, dur (hours), dep_p (ppm), disp, pdate).
real_shape <- function(params) {
  jsonlite::toJSON(list(basic_info = list(tic_id = sprintf("%.0f", TIC)),
                        tois = list(list(toi = "TOI 1.01", disp_tess = "PC")), planet_units = list(per = "days"),
                        planet_parameters = params, stellar_parameters = list(list(prov = "x", teff = "5000"))),
                   auto_unbox = TRUE, null = "null")
}
prov <- list(prov = "toi", prov_title = "TOIs (TESS Project)", prov_num = "2")
toi_a <- list(name = "TIC 1.02", toi = "TOI 1.02", disp = "", epoch = sprintf("%.1f", OFFSET + 4300.5), epoch_e = ".0021", per = "3.18", per_e = ".000004",
              dur = "1.8", dep_p = "460", pdate = "2026-11-07 12:03:49")
toi_b <- list(name = "TIC 1.01", toi = "TOI 1.01", disp = "", epoch = sprintf("%.1f", OFFSET + 4310.5), epoch_e = ".0019", per = "11.13", per_e = ".000013",
              dur = "1.5", dep_p = "910", pdate = "2026-11-07 12:03:49")

test_that("the real target record's shape: the provenance row is dropped, the row nearest the claimed period is chosen, all fields are read", {
  r <- classify(real_shape(list(prov, toi_a, toi_b)), kind = "target", cfg = cfg_json)
  expect_identical(r$outcome, "FOUND")
  expect_equal(nrow(r$rows), 2L)                                  # the provenance row (no period, no epoch) is not a TOI row
  expect_false(any(is.na(r$rows$id)))
  expect_identical(r$chosen$id, "TOI 1.02")                       # 3.18 d is the claim; the 11.13 d row is the other signal
  expect_equal(r$chosen$period_d, 3.18)
  expect_equal(r$chosen$period_err_d, 4e-6)
  expect_equal(r$chosen$epoch_btjd, 4300.5)
  expect_identical(r$chosen$epoch_scale, "BJD")
  expect_equal(r$chosen$epoch_err_d, 0.0021)
  expect_equal(r$chosen$duration_h, 1.8)
  expect_equal(r$chosen$depth, 460)
  expect_identical(r$chosen$source_date, "2026-11-07 12:03:49")
  # the 11.13 d row is chosen when that is the claim
  expect_identical(classify(real_shape(list(prov, toi_a, toi_b)), kind = "target", claim = 11.13, cfg = cfg_json)$chosen$id, "TOI 1.01")
})

test_that("a record with only the provenance row is never FOUND: no TOI row means INDETERMINATE with a reason", {
  r <- classify(real_shape(list(prov)), kind = "target", cfg = cfg_json)
  expect_identical(r$outcome, "INDETERMINATE")
  expect_equal(nrow(r$rows), 0L)
  expect_true(nzchar(r$reason))
})

test_that("the run log is the record of every request: the outcome counts them, and a cached reply gets its logged HTTP status and time", {
  d <- withr::local_tempdir()
  src <- file.path(d, "r.html")
  writeLines("<html>x</html>", src)
  cfg <- utils::modifyList(cfg_x, list(data_dir = d, run_log_csv = file.path(d, "run_log.csv"), exofop_min_gap_s = 0))
  expect_equal(nrow(exofop_logged_fetches(cfg)), 0L)                                 # no log yet: none, not an error
  path <- file.path(d, "exofop", "help.html")
  f1 <- exofop_fetch_cached(paste0("file://", src), path, cfg, "help", git_sha = "abc123")
  f2 <- exofop_fetch_cached(paste0("file://", src), path, cfg, "help", git_sha = "abc123")      # now cached: no fetch time of its own
  expect_identical(f2$status, "cached")
  expect_true(is.na(f2$fetched_utc))
  lg <- exofop_logged_fetches(cfg)
  expect_equal(nrow(lg), 1L)
  expect_identical(lg$label, "help")
  expect_identical(lg$sha256, f1$sha256)
  expect_equal(lg$bytes, f1$bytes)
  expect_identical(lg$fetched_utc, f1$fetched_utc)
  tab <- exofop_request_table(list(help = f2), list(help = "u"), lg)
  expect_identical(tab$fetched_utc, f1$fetched_utc)                                   # the time of the real request, from the log
  expect_equal(tab$http, lg$http)                                                     # (a file:// request logs status 0)
  # a cached file that is not the one that was logged keeps NA: the log is not claimed for another file
  other <- utils::modifyList(f2, list(sha256 = strrep("0", 64)))
  expect_true(is.na(exofop_request_table(list(help = other), list(help = "u"), lg)$fetched_utc))
  # requests_made is the number ever made (logged), not the number of this build
  res <- list(outcome = "INDETERMINATE", reason = "r", from = "target_record", chosen = NULL)
  expect_equal(exofop_outcome_table(res, list(f2), lg)$requests_made, 1L)
  expect_equal(exofop_outcome_table(res, list(f2))$requests_made, 0L)                 # without the log, this build fetched none
})
