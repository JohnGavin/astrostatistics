testthat::local_edition(3)

# The Amendment 4 probe (plans/0022-flipped-tail.md): window choice, the five-request sequence, the
# classification of a response and the outcome. No test reaches the network.
P <- CONFIG_FLIPPED_TAIL
PR <- P$ft_probe
SV <- P$ft_service
A4 <- P$ft_a4

obj <- function(name, err, num = "") {
  list(Num = num, Name = name, `RA (hms)` = "05 36 06.0", `DEC (dms)` = "+16 32 39.0", Class = "MB>Middle",
       `VMag (mag)` = 15, `Err (arcsec)` = err, `dRA (arcsec/h)` = 1, `dDEC (arcsec/h)` = 1)
}
body_of <- function(...) as.character(jsonlite::toJSON(list(...), auto_unbox = TRUE))
classify <- function(status, body, error = "") fp_classify(status, body, error, SV, SV$note_max_chars)

test_that("the windows are chosen by the rule: most objects, then the error spread, ties to the lower tic_id", {
  win <- tibble::tibble(tic_id = c(30, 10, 20, 5), ra = 1, dec = 1, jd = 1, n_response = c(3L, 3L, 2L, 2L))
  errs <- list(c(1, 2, 3), c(1, 2, 3), c(0.5, PR$filter_tight_arcsec + 9), c(0.4, PR$filter_tight_arcsec + 1))
  w <- fp_pick_windows(win, errs, PR$filter_tight_arcsec)
  expect_identical(win$tic_id[w$x], 10) # 3 objects, tie 30 v 10: the lower tic_id
  expect_identical(win$tic_id[w$y], 5) # both of the last two have a spread; the lower tic_id
  # an error exactly at the tight filter is "at or below", not above
  w2 <- fp_pick_windows(win[3, ], list(c(PR$filter_tight_arcsec, PR$filter_tight_arcsec)), PR$filter_tight_arcsec)
  expect_true(is.na(w2$y))
  expect_true(is.na(fp_pick_windows(win[0, ], list(), PR$filter_tight_arcsec)$x))
  expect_error(fp_pick_windows(win, errs[1:2], PR$filter_tight_arcsec), "rows")
})

test_that("the first four requests and the fifth follow the rule, and there is never a sixth", {
  x <- tibble::tibble(tic_id = 1, ra = 10, dec = 20, jd = 2461000)
  y <- tibble::tibble(tic_id = 2, ra = 11, dec = 21, jd = 2461001)
  plan <- fp_plan(x, y, PR, A4$filter_arcsec, SV$cone_radius_arcsec)
  expect_identical(plan$label, c("P1", "P2", "P3", "P4"))
  expect_identical(plan$window, c("X", "Y", "Y", "X"))
  expect_identical(plan$filter, c(A4$filter_arcsec, A4$filter_arcsec, PR$filter_tight_arcsec, A4$filter_arcsec))
  expect_identical(plan$radius, c(rep(SV$cone_radius_arcsec, 3), PR$radius_wide_arcsec))
  expect_lte(nrow(plan) + 1L, PR$n_requests_max)
  # all four usable: the very large filter, wide cone, on X
  p5 <- fp_fifth(plan, rep(TRUE, 4), x, PR)
  expect_identical(p5$label, "P5")
  expect_identical(p5$filter, PR$filter_large_arcsec)
  expect_identical(p5$radius, PR$radius_wide_arcsec)
  expect_identical(p5$tic_id, 1)
  # otherwise the first failure is repeated, once
  p5b <- fp_fifth(plan, c(TRUE, FALSE, FALSE, TRUE), x, PR)
  expect_identical(p5b$label, "P5")
  expect_identical(p5b$tic_id, 2) # P2 is the first failure
  expect_identical(p5b$filter, A4$filter_arcsec)
  expect_identical(fp_fifth(plan, c(FALSE, TRUE, TRUE, TRUE), x, PR)$window, "X")
  expect_identical(fp_fifth(plan, c(TRUE, TRUE, NA, TRUE), x, PR)$filter, PR$filter_tight_arcsec) # NA is not usable
  expect_error(fp_fifth(plan, c(TRUE, TRUE), x, PR), "all 4")
})

test_that("a response is classified: usable, filter error, other service error, HTTP error, transport error", {
  ok <- classify(SV$http_ok, body_of(obj("a", 3), obj("b", 150)))
  expect_true(ok$usable)
  expect_identical(ok$n_objects, 2L)
  expect_equal(ok$max_err, 150)
  expect_false(ok$filter_error)
  empty <- classify(SV$http_empty, "")
  expect_true(empty$usable)
  expect_identical(empty$n_objects, 0L)
  fe <- classify(SV$http_ok, '{"flag":-1,"message":"The value of the parameter -filter is not valid"}')
  expect_false(fe$usable)
  expect_true(fe$filter_error)
  ns <- classify(SV$http_ok, '{"flag":-1,"message":"Epoch 2461040.5 not spanned by SkyBoT database"}')
  expect_false(ns$usable)
  expect_false(ns$filter_error) # not every service error names the filter
  expect_match(ns$message, "not spanned")
  # an HTML error page that echoes the request (and so the word filter) is not a service error of the filter
  html <- classify(500L, "<html>error for -filter=300</html>")
  expect_false(html$usable)
  expect_false(html$filter_error)
  expect_match(html$message, "HTTP 500")
  tr <- classify(NA_integer_, NA_character_, "Timeout was reached")
  expect_false(tr$usable)
  expect_false(tr$filter_error)
  expect_match(tr$message, "Timeout")
  # the message is cut
  long <- classify(SV$http_ok, paste0('{"flag":-1,"message":"', strrep("x", SV$note_max_chars + 50L), '"}'))
  expect_lte(nchar(long$message), SV$note_max_chars)
})

test_that("a long service message that names the filter after the cut is still a filter error", {
  m <- paste0(strrep("x", SV$note_max_chars + 20L), " filter")
  r <- classify(SV$http_ok, paste0('{"flag":-1,"message":"', m, '"}'))
  expect_true(r$filter_error)
})

mk_res <- function(label, filter, usable = TRUE, filter_error = FALSE, max_err = NA_real_) {
  tibble::tibble(label = label, filter = filter, usable = usable, filter_error = filter_error, max_err = max_err)
}
outcome <- function(res) fp_outcome(res, A4$filter_arcsec, SV$pos_err_filter_arcsec)$outcome

test_that("each outcome is reachable, and an error exactly at the bar is not above it", {
  f <- A4$filter_arcsec
  bar <- SV$pos_err_filter_arcsec
  expect_identical(outcome(rbind(mk_res("P1", f, max_err = 3), mk_res("P2", f, FALSE, TRUE))), "REJECTED")
  expect_identical(outcome(rbind(mk_res("P1", f, max_err = 3), mk_res("P4", f, max_err = bar + 1))), "ACCEPTED-AND-WORKS")
  expect_identical(outcome(rbind(mk_res("P1", f, max_err = 3), mk_res("P3", PR$filter_tight_arcsec, max_err = 2))), "ACCEPTED-NO-EFFECT")
  expect_identical(outcome(mk_res("P1", f, max_err = bar)), "ACCEPTED-NO-EFFECT") # exactly at the bar: not above
  expect_identical(outcome(rbind(mk_res("P1", f, FALSE), mk_res("P3", PR$filter_tight_arcsec, max_err = 2))), "INDETERMINATE")
  expect_identical(outcome(mk_res("P1", f, FALSE)), "INDETERMINATE")
  # a filter error at ANOTHER value (the tight one) is not a rejection of 300
  expect_identical(outcome(rbind(mk_res("P1", f, max_err = 3), mk_res("P3", PR$filter_tight_arcsec, FALSE, TRUE))), "ACCEPTED-NO-EFFECT")
  # an error above the bar only at the very large filter: works, but 300 itself is not shown
  r <- fp_outcome(rbind(mk_res("P1", f, max_err = 3), mk_res("P5", PR$filter_large_arcsec, max_err = bar + 5)),
                  f, bar)
  expect_identical(r$outcome, "ACCEPTED-AND-WORKS")
  expect_match(r$why, "not shown")
  # an unusable request never counts as a body above the bar
  expect_identical(outcome(rbind(mk_res("P1", f, max_err = 3), mk_res("P2", f, FALSE, max_err = bar + 50))), "ACCEPTED-NO-EFFECT")
})

test_that("two bodies hold the same objects or not; the tight filter is live only when it drops an object", {
  a <- body_of(obj("a", 3, "1"), obj("b", 30, "2"))
  expect_true(fp_same_objects(a, body_of(obj("b", 30, "2"), obj("a", 3, "1")))) # order does not matter
  expect_false(fp_same_objects(a, body_of(obj("a", 3, "1"))))
  expect_false(fp_same_objects(a, "not json"))
  old <- sb_parse_response(a)$objects
  tight <- PR$filter_tight_arcsec
  new_live <- sb_parse_response(body_of(obj("a", 3, "1")))$objects
  expect_true(fp_liveness(old, new_live, tight, TRUE))
  expect_false(fp_liveness(old, old, tight, TRUE)) # the object above the tight value is still there: not live
  expect_true(is.na(fp_liveness(old, new_live, tight, FALSE)))
})

test_that("fp_liveness is NA unless P2 is usable and holds an object above the tight filter (roborev 15318, 15316)", {
  tight <- PR$filter_tight_arcsec
  p2 <- sb_parse_response(body_of(obj("a", 3, "1"), obj("b", 30, "2")))$objects
  p3 <- sb_parse_response(body_of(obj("a", 3, "1")))$objects
  expect_true(fp_liveness(p2, p3, tight, TRUE, old_usable = TRUE))
  # P2 unusable: the absence at P3 says nothing (red if old_usable were ignored: it would be TRUE)
  expect_true(is.na(fp_liveness(p2, p3, tight, TRUE, old_usable = FALSE)))
  # P2 reproduces no object above the tight filter: nothing to drop, so not shown, not FALSE and not TRUE
  low <- sb_parse_response(body_of(obj("a", 3, "1")))$objects
  expect_true(is.na(fp_liveness(low, low[0, ], tight, TRUE, old_usable = TRUE)))
})

test_that("fp_guard_fresh refuses a second run and writes nothing (roborev 15318)", {
  d <- withr::local_tempdir()
  log <- file.path(d, "requests.csv")
  expect_true(fp_guard_fresh(d, log))
  # one logged request is an earlier run
  writeLines(c("timestamp_utc", "2026-11-05T10:00:00Z"), log)
  expect_error(fp_guard_fresh(d, log), "earlier probe run")
  # a header line alone is not a request
  writeLines("timestamp_utc", log)
  expect_true(fp_guard_fresh(d, log))
  # a saved status alone is an earlier run
  writeLines("200", file.path(d, "P1.status.txt"))
  before <- sort(list.files(d))
  expect_error(fp_guard_fresh(d, log), "earlier probe run")
  expect_identical(sort(list.files(d)), before)
  expect_identical(readLines(file.path(d, "P1.status.txt")), "200")
})

test_that("fp_classify cuts a service error note to note_max (roborev 15317)", {
  long <- paste(rep("x", 500), collapse = "")
  body <- as.character(jsonlite::toJSON(list(flag = -1, message = long), auto_unbox = TRUE))
  r <- fp_classify(SV$http_ok, body, "", SV, 50L)
  expect_identical(nchar(r$message), 50L)
})

test_that("the budget refuses the sixth request even across runs, and never calls the fetch", {
  log <- withr::local_tempfile(fileext = ".csv")
  calls <- 0L
  fetch <- function(url) {
    calls <<- calls + 1L
    list(status = 200L, body = "")
  }
  b1 <- ab_budget(PR$n_requests_max, log = log)
  f1 <- ab_budgeted_fetch(fetch, b1, min_gap = 0, sleep_fn = function(s) NULL)
  for (i in seq_len(PR$n_requests_max)) f1("u")
  expect_identical(calls, PR$n_requests_max)
  expect_error(f1("u"), "spent")
  # a new process reads the log back: still spent
  b2 <- ab_budget(PR$n_requests_max, log = log)
  f2 <- ab_budgeted_fetch(fetch, b2, min_gap = 0, sleep_fn = function(s) NULL)
  expect_error(f2("u"), "spent")
  expect_identical(calls, PR$n_requests_max)
})

test_that("the probe's requests are the requests of Amendment 4 with only the named changes", {
  x <- tibble::tibble(tic_id = 1, ra = 84.02, dec = 16.54, jd = 2461016.1665)
  y <- x
  plan <- fp_plan(x, y, PR, A4$filter_arcsec, SV$cone_radius_arcsec)
  u <- function(i) sb_request_url(plan$jd[i], plan$ra[i], plan$dec[i], radius = plan$radius[i], observer = SV$observer,
                                  base = SV$skybot_url, filter = plan$filter[i], obj_filter = SV$obj_filter,
                                  refsys = SV$refsys, from = SV$from)
  expect_match(u(1), sprintf("-filter=%s&", A4$filter_arcsec), fixed = TRUE)
  expect_match(u(1), sprintf("-rs=%s&", SV$cone_radius_arcsec), fixed = TRUE)
  expect_match(u(3), sprintf("-filter=%s&", PR$filter_tight_arcsec), fixed = TRUE)
  expect_match(u(4), sprintf("-rs=%s&", PR$radius_wide_arcsec), fixed = TRUE)
  expect_identical(sub("-rs=[0-9]+", "", u(1)), sub("-rs=[0-9]+", "", u(4))) # P4 differs from P1 in the radius only
})
