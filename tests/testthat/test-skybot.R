# plans/0022-flipped-tail.md, Amendment 1: the functions of R/skybot.R, each check made to fail once.
# No test reaches the network: the HTTP call is the argument `fetch_fn`, and the response bodies are
# fixtures in the format of the service documentation (output = basic, mime = json).
# Every parameter is read from CONFIG_FLIPPED_TAIL (config.R), the single home of the #24 settings.
SV <- CONFIG_FLIPPED_TAIL$ft_service
A1 <- CONFIG_FLIPPED_TAIL$ft_a1
RAD <- ft_aperture_radius(SV)
mk_url <- function(jd, ra, dec, radius = SV$cone_radius_arcsec, observer = SV$observer, filter = SV$pos_err_filter_arcsec) {
  sb_request_url(jd, ra, dec, radius = radius, observer = observer, base = SV$skybot_url, filter = filter,
                 obj_filter = SV$obj_filter, refsys = SV$refsys, from = SV$from)
}
fetch_c <- function(url, path, fetch_fn, sleep_fn, accept = function(b) TRUE) {
  sb_fetch_cached(url, path, fetch_fn, waits = SV$retry_waits_s, note_max = SV$note_max_chars, http_ok = SV$http_ok, http_empty = SV$http_empty, sleep_fn = sleep_fn, accept = accept)
}

sb_fixture_body <- function(rows) {
  as.character(jsonlite::toJSON(rows, auto_unbox = TRUE))
}
sb_row <- function(name = "Testia", ra = "05 28 00.00", dec = "+14 00 00.0", vmag = 14.2, err = 0.5,
                   dra = 30, ddec = -5, num = 1234) {
  list(Num = num, Name = name, `RA (hour)` = ra, `DEC (deg)` = dec, Class = "MB>Middle", `VMag (mag)` = vmag,
       `Err (arcsec)` = err, `dRA (arcsec/h)` = dra, `dDEC (arcsec/h)` = ddec, `dg (ua)` = 1.8, `dh (ua)` = 2.6)
}

test_that("sb_btjd_to_jd: BTJD to JD in UTC; a wrong sign is detected", {
  jd <- sb_btjd_to_jd(4027, SV$tt_minus_utc_s)
  expect_equal(jd, 2461027 - SV$tt_minus_utc_s / 86400, tolerance = 1e-12)
  wrong <- 2461027 + SV$tt_minus_utc_s / 86400
  expect_gt(abs(wrong - jd), 1e-3) # the two differ by 0.0016 d, so a test at 1e-9 tells them apart
  expect_equal(sb_btjd_to_jd(c(4027, 4028), SV$tt_minus_utc_s), c(jd, jd + 1))
})

test_that("sb_v_limit: the magnitude rule of the plan", {
  vl <- function(m, d) sb_v_limit(m, d, SV$margin_mag, SV$vmag_cap)
  expect_equal(vl(12, 0.1), 12 + 2.5 + SV$margin_mag)
  expect_equal(vl(12, 1), 12 + SV$margin_mag)
  expect_equal(vl(12, 1e-5), SV$vmag_cap) # capped
  expect_equal(vl(12, 0), SV$vmag_cap) # no depth: the cap
  expect_equal(vl(12, NA_real_), SV$vmag_cap)
  expect_equal(vl(12, -0.2), SV$vmag_cap)
  expect_equal(vl(c(12, 11), c(0.1, 1)), c(12 + 2.5 + SV$margin_mag, 11 + SV$margin_mag))
})

test_that("sb_request_url holds the fixed parameters of the plan", {
  u <- mk_url(2461027.25, 82.5, 14.25)
  expect_true(startsWith(u, paste0(SV$skybot_url, "?")))
  for (p in c("-ep=2461027.25", "-ra=82.5", "-dec=14.25", paste0("-rs=", SV$cone_radius_arcsec), "-mime=json", "-output=basic",
              "-observer=%40tess", paste0("-filter=", SV$pos_err_filter_arcsec), paste0("-objFilter=", SV$obj_filter),
              paste0("-refsys=", SV$refsys), paste0("-from=", SV$from))) {
    expect_true(grepl(p, u, fixed = TRUE), info = p)
  }
  # the values of the plan, written out once here so that a change of the home is reviewed
  expect_match(u, "-observer=%40tess&-filter=120&-objFilter=100&-refsys=EQJ2000&-from=flipcheck", fixed = TRUE)
  expect_true(grepl("-observer=500", mk_url(1, 1, 1, observer = "500"), fixed = TRUE))
  expect_true(grepl("-rs=600", mk_url(1, 1, 1, radius = 600), fixed = TRUE))
  # the epoch keeps its digits: a JD like 2461027.123456 must not be rounded to 7 significant digits
  expect_true(grepl("-ep=2461027.123456", mk_url(2461027.123456, 1, 1), fixed = TRUE))
})

test_that("sb_sexagesimal: hours and degrees, signs kept, -00 degrees negative", {
  expect_equal(sb_sexagesimal("05 28 00.00", 15), (5 + 28 / 60) * 15)
  expect_equal(sb_sexagesimal("+14 30 36.0", 1), 14 + 30 / 60 + 36 / 3600)
  expect_equal(sb_sexagesimal("-00 30 00.0", 1), -0.5)
  expect_equal(sb_sexagesimal("-14:30:36", 1), -(14 + 30 / 60 + 36 / 3600))
  expect_true(is.na(sb_sexagesimal("not a number", 1)))
})

test_that("sb_parse_response: documented fields; empty is no object; garbage is a failure", {
  p <- sb_parse_response(sb_fixture_body(list(sb_row(), sb_row(name = "Other", vmag = 18, num = ""))))
  expect_true(p$ok)
  expect_equal(nrow(p$objects), 2L)
  expect_equal(p$objects$name, c("Testia", "Other"))
  expect_equal(p$objects$vmag, c(14.2, 18))
  expect_equal(p$objects$ra_deg[1], (5 + 28 / 60) * 15)
  expect_equal(p$objects$dec_deg[1], 14)
  expect_equal(p$objects$dra_arcsec_h[1], 30)
  expect_equal(p$objects$ddec_arcsec_h[1], -5)
  expect_equal(p$objects$err_arcsec[1], 0.5)
  # no object
  for (b in c("", "  \n", "[]")) {
    e <- sb_parse_response(b)
    expect_true(e$ok, info = b)
    expect_equal(nrow(e$objects), 0L, info = b)
  }
  # a failure is not "no object"
  for (b in c("<html><body>Error 500</body></html>", "{not json", "{\"error\": \"bad epoch\"}", "42")) {
    g <- sb_parse_response(b)
    expect_false(g$ok, info = b)
    expect_equal(nrow(g$objects), 0L, info = b)
    expect_true(nzchar(g$note), info = b)
  }
  # a list whose rows lack the required fields is also a failure
  expect_false(sb_parse_response("[{\"Name\": \"x\"}]")$ok)
  # a service message is cut to note_max (roborev 15317); uncut by default; red if the cut were removed
  long <- as.character(jsonlite::toJSON(list(flag = -1, message = strrep("m", 500)), auto_unbox = TRUE))
  expect_identical(nchar(sb_parse_response(long, note_max = 50L)$note), 50L)
  expect_gt(nchar(sb_parse_response(long)$note), 500L)
})

star_ra <- 82
star_dec <- 14
# an object's sexagesimal position at an offset (arcsec east, arcsec north) of the star
sb_at <- function(dx, dy, ...) {
  ra <- star_ra + dx / 3600 / cos(star_dec * pi / 180)
  dec <- star_dec + dy / 3600
  h <- ra / 15
  hh <- floor(h)
  mm <- floor((h - hh) * 60)
  ss <- ((h - hh) * 60 - mm) * 60
  dd <- floor(dec)
  dm <- floor((dec - dd) * 60)
  ds <- ((dec - dd) * 60 - dm) * 60
  sb_row(ra = sprintf("%02d %02d %07.4f", hh, mm, ss), dec = sprintf("+%02d %02d %07.4f", dd, dm, ds), ...)
}

test_that("sb_window_match: a track within the radius is a hit, a distant one is not, and a track is not a point", {
  half <- 1 # hours
  one <- function(row, v_lim = 20) {
    o <- sb_parse_response(sb_fixture_body(list(row)))$objects
    sb_window_match(o, star_ra, star_dec, half, v_lim, radius = RAD)
  }
  near <- one(sb_at(0, 20, dra = 0, ddec = 0))
  expect_true(near$hit)
  expect_equal(near$dist_arcsec, 20, tolerance = 0.01)
  far <- one(sb_at(0, 200, dra = 0, ddec = 0))
  expect_false(far$hit)
  expect_equal(far$dist_arcsec, 200, tolerance = 0.01)
  # 100 arcsec away at the mid-time, moving straight at the star at 80 arcsec/h: at the window's end
  # it is 20 arcsec away, so a track test hits where a test at the mid-time alone (100) would not
  mover <- one(sb_at(100, 0, dra = -80, ddec = 0))
  expect_true(mover$hit)
  expect_equal(mover$dist_arcsec, 20, tolerance = 0.01)
  # the window is two-sided: the same object moving away was 20 arcsec from the star at the window's start
  away <- one(sb_at(100, 0, dra = 80, ddec = 0))
  expect_true(away$hit)
  expect_equal(away$dist_arcsec, 20, tolerance = 0.01)
  # 300 arcsec out and moving away: the closest point is the window's start, 220 arcsec
  gone <- one(sb_at(300, 0, dra = 80, ddec = 0))
  expect_false(gone$hit)
  expect_equal(gone$dist_arcsec, 220, tolerance = 0.01)
  # a track that passes at 30 arcsec from the star, but whose closest approach is outside the window
  late <- one(sb_at(300, 30, dra = -80, ddec = 0)) # at +1 h it is still 220 away
  expect_false(late$hit)
})

test_that("sb_window_match: the magnitude rule, exactly at the limit and 0.1 mag fainter", {
  o <- sb_parse_response(sb_fixture_body(list(sb_at(0, 10, vmag = 16, dra = 0, ddec = 0))))$objects
  expect_true(sb_window_match(o, star_ra, star_dec, 1, v_lim = 16, radius = RAD)$hit)
  expect_false(sb_window_match(o, star_ra, star_dec, 1, v_lim = 15.9, radius = RAD)$hit)
  expect_true(sb_window_match(o, star_ra, star_dec, 1, v_lim = 15.9, radius = RAD)$near) # near but too faint
  # no objects: a zero-row table with the same columns
  z <- sb_window_match(sb_parse_response("[]")$objects, star_ra, star_dec, 1, 16, RAD)
  expect_equal(nrow(z), 0L)
  expect_true(all(c("dist_arcsec", "hit", "near") %in% names(z)))
  # wrap-around of right ascension: a star at RA 0.001 and an object at RA 359.999
  o2 <- sb_parse_response(sb_fixture_body(list(sb_row(ra = "23 59 59.9760", dec = "+14 00 00.0", dra = 0, ddec = 0))))$objects
  m <- sb_window_match(o2, 0.001, 14, 1, 20, RAD)
  expect_lt(m$dist_arcsec, 10)
})

test_that("sb_fetch_cached: a cached response is never requested again; errors are not cached", {
  d <- withr::local_tempdir()
  path <- file.path(d, "a.json")
  calls <- 0L
  ok_fetch <- function(url) {
    calls <<- calls + 1L
    list(status = 200L, body = "[]")
  }
  nosleep <- function(s) invisible(NULL)
  a <- fetch_c("u", path, ok_fetch, nosleep)
  expect_true(a$ok)
  expect_false(a$from_cache)
  expect_equal(calls, 1L)
  b <- fetch_c("u", path, ok_fetch, nosleep)
  expect_true(b$ok)
  expect_true(b$from_cache)
  expect_equal(calls, 1L) # not requested again
  expect_identical(a$body, b$body)

  # failing: three attempts (the original and two retries), waits of 5 and 15 s, nothing cached
  bad_path <- file.path(d, "b.json")
  calls <- 0L
  waits <- numeric()
  bad <- function(url) {
    calls <<- calls + 1L
    list(status = 500L, body = "boom")
  }
  g <- fetch_c("u", bad_path, bad, function(s) waits <<- c(waits, s))
  expect_false(g$ok)
  expect_equal(calls, length(SV$retry_waits_s) + 1L)
  expect_equal(waits, SV$retry_waits_s)
  expect_equal(g$status, 500L)
  expect_false(file.exists(bad_path))

  # an error thrown by the fetch (no network) is a failure too, with the message kept short
  calls <- 0L
  thrower <- function(url) {
    calls <<- calls + 1L
    stop("could not resolve host")
  }
  h <- fetch_c("u", bad_path, thrower, nosleep)
  expect_false(h$ok)
  expect_equal(calls, length(SV$retry_waits_s) + 1L)
  expect_match(h$note, "could not resolve")

  # a failure on the first try and success on the second is a success, cached
  calls <- 0L
  flaky <- function(url) {
    calls <<- calls + 1L
    if (calls == 1L) list(status = 503L, body = "") else list(status = 200L, body = "[]")
  }
  f <- fetch_c("u", file.path(d, "c.json"), flaky, nosleep)
  expect_true(f$ok)
  expect_equal(f$attempts, 2L)
  expect_true(file.exists(file.path(d, "c.json")))
})

test_that("sb_decide: PASS, FAIL, INDETERMINATE (separation) and INDETERMINATE (service)", {
  sb_decide_a1 <- function(counts) sb_decide(counts, A1)
  cnt <- function(top, ctrl, shift) {
    # each a c(requests, failed, hits)
    data.frame(condition = c("TOP", "CTRL", "SHIFT"),
               n_requests = c(top[1], ctrl[1], shift[1]),
               n_failed = c(top[2], ctrl[2], shift[2]),
               n_hit = c(top[3], ctrl[3], shift[3]))
  }
  # H7 holds: 80 of 100 against 6 of 200 and 4 of 100
  pass <- sb_decide_a1(cnt(c(100, 0, 80), c(200, 0, 6), c(100, 0, 4)))
  expect_equal(pass$verdict, "PASS")
  expect_equal(pass$q_TOP, 0.8)
  expect_lt(pass$p_top_vs_ctrl, 0.001)
  # H7 false: the same low rate everywhere
  fail <- sb_decide_a1(cnt(c(100, 0, 5), c(200, 0, 8), c(100, 0, 4)))
  expect_equal(fail$verdict, "FAIL")
  # TOP not above CTRL although 30 percent: p >= 0.05 against SHIFT at 28 percent
  fail2 <- sb_decide_a1(cnt(c(100, 0, 30), c(200, 0, 40), c(100, 0, 28)))
  expect_equal(fail2$verdict, "FAIL")
  # match too loose: TOP 80 percent but CTRL 40 percent
  loose <- sb_decide_a1(cnt(c(100, 0, 80), c(200, 0, 80), c(100, 0, 4)))
  expect_equal(loose$verdict, "INDETERMINATE (separation)")
  # middle ground: TOP 40 percent against 5 percent controls (not 0.50, not below 0.25)
  mid <- sb_decide_a1(cnt(c(100, 0, 40), c(200, 0, 10), c(100, 0, 5)))
  expect_equal(mid$verdict, "INDETERMINATE (separation)")
  # service: 11 percent of all requests failed (44 of 400)
  svc <- sb_decide_a1(cnt(c(100, 11, 70), c(200, 22, 6), c(100, 11, 4)))
  expect_equal(svc$verdict, "INDETERMINATE (service)")
  # service: TOP failures over 10 percent although the overall share is low
  svc2 <- sb_decide_a1(cnt(c(100, 11, 70), c(200, 0, 6), c(100, 0, 4)))
  expect_equal(svc2$verdict, "INDETERMINATE (service)")
  # service: everything failed
  svc3 <- sb_decide_a1(cnt(c(100, 100, 0), c(200, 200, 0), c(100, 100, 0)))
  expect_equal(svc3$verdict, "INDETERMINATE (service)")
  # exactly 10 percent failed is still usable
  edge <- sb_decide_a1(cnt(c(100, 10, 72), c(200, 20, 5), c(100, 10, 3)))
  expect_equal(edge$verdict, "PASS")
  # missing conditions are an error, not a verdict
  expect_error(sb_decide_a1(cnt(c(100, 0, 80), c(200, 0, 6), c(100, 0, 4))[1:2, ]), "condition")
})

test_that("sb_fetch_cached: a 200 body the caller does not accept is retried and not cached" , {
  d <- withr::local_tempdir()
  calls <- 0L
  junk <- function(url) {
    calls <<- calls + 1L
    list(status = 200L, body = "<html>maintenance</html>")
  }
  r <- fetch_c("u", file.path(d, "j.json"), junk, function(s) NULL, accept = function(b) sb_parse_response(b)$ok)
  expect_false(r$ok)
  expect_equal(calls, length(SV$retry_waits_s) + 1L)
  expect_false(file.exists(file.path(d, "j.json")))
  expect_match(r$note, "not usable")
})

test_that("sb_parse_response: the responses the service really sent (recorded 2026-11-04)", {
  fx <- function(f) paste(readLines(testthat::test_path("fixtures", f), warn = FALSE), collapse = "\n")
  # real keys are "RA (hms)" and "DEC (dms)", not the documented "RA (hour)" and "DEC (deg)"; Num is absent when unnumbered
  p <- sb_parse_response(fx("skybot_geocentre_response.json"))
  expect_true(p$ok)
  expect_equal(p$objects$name, c("2015 RR152", "Sappho"))
  expect_equal(p$objects$num, c("", "80"))
  expect_equal(p$objects$vmag, c(22.1, 10.6))
  expect_equal(p$objects$ra_deg[2], (5 + 40 / 60 + 30.3781 / 3600) * 15)
  expect_equal(p$objects$dec_deg[2], 11 + 52 / 60 + 13.901 / 3600)
  expect_equal(p$objects$dra_arcsec_h[2], -41.1997)
  expect_equal(p$objects$err_arcsec[1], 0.255)
  # the service answers an error as an object with flag -1 and HTTP 200: a failure that carries its message
  e <- sb_parse_response(fx("skybot_tess_error_response.json"))
  expect_false(e$ok)
  expect_match(e$note, "not spanned by SkyBoT database")
})

test_that("sb_as_number: plain numbers parse, anything else is NA and no warning is raised", {
  expect_no_warning(r <- sb_as_number(c("12.5", " 3 ", "-0.5", "1e3", ".5", "abc", "", NA, "1.2.3", "12abc")))
  expect_equal(r, c(12.5, 3, -0.5, 1000, 0.5, NA, NA, NA, NA, NA))
})

test_that("sb_fetch_cached: HTTP 204 is an answer (no object), cached as an empty body, not a failure", {
  d <- withr::local_tempdir()
  calls <- 0L
  none <- function(url) {
    calls <<- calls + 1L
    list(status = 204L, body = "")
  }
  p <- file.path(d, "n.json")
  a <- fetch_c("u", p, none, function(s) NULL, accept = function(b) sb_parse_response(b)$ok)
  expect_true(a$ok)
  expect_equal(a$status, 204L)
  expect_equal(calls, 1L)
  expect_equal(nrow(sb_parse_response(a$body)$objects), 0L)
  b <- fetch_c("u", p, none, function(s) NULL)
  expect_true(b$from_cache)
  expect_equal(calls, 1L)
  expect_identical(b$body, "")
  # other 2xx and any 4xx or 5xx stay failures
  odd <- function(url) list(status = 202L, body = "")
  expect_false(fetch_c("u", file.path(d, "o.json"), odd, function(s) NULL)$ok)
})
