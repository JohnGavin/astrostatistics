# plans/0022-flipped-tail.md, Amendment 4: tests of the poor-orbit check (R/flipped_poor_orbit.R).
# No test reaches the network. Each check was made to fail once on purpose (the way is named in the test).

# Star at (100, 10); window of 0.1 d; bins of 10 minutes; sigma 0.002; TESS magnitude 11.
STAR <- list(ra = 100, dec = 10, box = 0.1, tess = 11, sigma = 0.002, bin = 10, snr = 52.04)

PFL <- function(new_err, old_err) po_filter_live(new_err, old_err, FT_SVC$pos_err_filter_arcsec)
PFP <- function(n, try_fn, exhausted_fn, order = seq_len(n), probe_n = FT$ft_a4$fail_probe_n, is_cached = function(i) FALSE) {
  po_fetch_passes(n, try_fn, exhausted_fn, order = order, probe_n = probe_n, is_cached = is_cached, max_passes = FT$ft_a4$max_passes)
}

po_obj <- function(name, num = "", dec_off_arcsec = 10, vmag = 12, err = 5, dra = 30, ddec = 0) {
  tibble::tibble(num = num, name = name, ra_deg = 100, dec_deg = 10 + dec_off_arcsec / 3600, class = "MB>Middle",
                 vmag = vmag, err_arcsec = err, dra_arcsec_h = dra, ddec_arcsec_h = ddec)
}

po_match <- function(old, new) {
  po_new_match(old, new, STAR$ra, STAR$dec, STAR$box, STAR$tess, STAR$sigma, STAR$bin, STAR$snr, FT_SVC$v_minus_t, FT_SVC$vmag_cap, FT_RADIUS)
}

test_that("sb_request_url: the filter is an argument and nothing else changes with it", {
  mk <- function(f) sb_request_url(2461027.25, 82.5, 14.25, FT_SVC$cone_radius_arcsec, FT_SVC$observer, FT_SVC$skybot_url,
                                   f, FT_SVC$obj_filter, FT_SVC$refsys, FT_SVC$from)
  u0 <- mk(FT_SVC$pos_err_filter_arcsec)
  expect_true(grepl(paste0("-filter=", FT_SVC$pos_err_filter_arcsec), u0, fixed = TRUE))
  u3 <- mk(FT$ft_a4$filter_arcsec)
  expect_true(grepl(paste0("-filter=", FT$ft_a4$filter_arcsec), u3, fixed = TRUE))
  expect_false(grepl(paste0("-filter=", FT_SVC$pos_err_filter_arcsec), u3, fixed = TRUE))
  # nothing else changes: swapping the value back gives the old URL byte for byte (red if another parameter moved)
  expect_identical(sub(paste0("-filter=", FT$ft_a4$filter_arcsec), paste0("-filter=", FT_SVC$pos_err_filter_arcsec), u3, fixed = TRUE), u0)
  # a filter that is not one positive finite number is refused (roborev 15317; red if the validation were removed)
  for (bad in list(0, -5, NA, "x", c(1, 2), Inf)) {
    expect_error(mk(bad), "filter", info = deparse(bad))
  }
})

test_that("po_object_key: number and name together; an unnumbered object is keyed by its name", {
  k <- po_object_key(tibble::tibble(num = c("1", "", "1"), name = c("Ceres", "2020 AB", "Other")))
  expect_equal(length(unique(k)), 3L)
  expect_equal(po_object_key(po_obj("A", num = "7"))[1], po_object_key(po_obj("A", num = "7", vmag = 20))[1])
  expect_equal(length(po_object_key(po_obj("A")[0, ])), 0L)
})

test_that("po_new_match: only an object absent from the old response, near the star and bright enough", {
  old <- po_obj("Old", num = "1")
  # a new bright object 10 arcsec away is a new match
  m <- po_match(old, dplyr::bind_rows(old, po_obj("New", num = "2")))
  expect_equal(m$new_hit[m$name == "New"], TRUE)
  # the object that is in both responses is never new, even though it is a hit (red if the key were ignored)
  expect_equal(m$hit[m$name == "Old"], TRUE)
  expect_equal(m$new_hit[m$name == "Old"], FALSE)
  # new but faint: not a match (red if the magnitude limit were dropped)
  m2 <- po_match(old, dplyr::bind_rows(old, po_obj("Faint", num = "3", vmag = 19)))
  expect_false(m2$new_hit[m2$name == "Faint"])
  # new but far (200 arcsec, a rate of 0): not a match (red if the radius were ignored)
  m3 <- po_match(old, dplyr::bind_rows(old, po_obj("Far", num = "4", dec_off_arcsec = 200, dra = 0)))
  expect_false(m3$new_hit[m3$name == "Far"])
  # same name, different number is a different object (red if only the name were the key)
  m4 <- po_match(old, dplyr::bind_rows(old, po_obj("Old", num = "99")))
  expect_equal(sum(m4$new_hit), 1L)
  # no old response (no object): every object is new
  m5 <- po_match(old[0, ], po_obj("Solo", num = "5"))
  expect_true(m5$new_hit)
  # no new objects: an empty table, no error
  expect_equal(nrow(po_match(old, old[0, ])), 0L)
})

test_that("po_new_match: the band edge is Amendment 2's limit for each object (red if the limit were 1 mag looser)", {
  vl <- ab_limit_vmag(STAR$tess, STAR$sigma, ab_event_points(30, STAR$box, STAR$bin, FT_RADIUS), STAR$snr, FT_SVC$v_minus_t, FT_SVC$vmag_cap)
  old <- po_obj("Old", num = "1", vmag = 25)
  at <- po_match(old, dplyr::bind_rows(old, po_obj("At", num = "2", vmag = vl - 0.01)))
  past <- po_match(old, dplyr::bind_rows(old, po_obj("Past", num = "3", vmag = vl + 0.2)))
  expect_true(at$new_hit[at$name == "At"])
  expect_false(past$new_hit[past$name == "Past"])
})

test_that("po_window_flag: a window carries a new match if any object does; an empty table is FALSE", {
  expect_true(po_window_flag(data.frame(new_hit = c(FALSE, TRUE))))
  expect_false(po_window_flag(data.frame(new_hit = c(FALSE, FALSE))))
  expect_false(po_window_flag(data.frame(new_hit = logical())))
  # a missing value is not a match (red if NA counted)
  expect_false(po_window_flag(data.frame(new_hit = NA)))
})

test_that("po_superset: every cached object must be in the new response", {
  a <- po_obj("A", num = "1")
  b <- po_obj("B", num = "2")
  expect_true(po_superset(a, dplyr::bind_rows(a, b)))
  expect_true(po_superset(a, a))
  expect_true(po_superset(a[0, ], a))
  expect_false(po_superset(dplyr::bind_rows(a, b), a)) # red if the comparison were the other way round
  expect_false(po_superset(a, b))
})

test_that("po_filter_live: needs an object above the old filter in the new responses and none in the old", {
  expect_true(PFL(new_err = c(3, 200, 50), old_err = c(3, 50, 119)))
  # the new responses have nothing above 120: the filter changed nothing (red if this returned TRUE)
  expect_false(PFL(new_err = c(3, 50, 120), old_err = c(3, 50)))
  # the old responses already held one: the old filter did not do what it says
  expect_false(PFL(new_err = c(3, 200), old_err = c(3, 130)))
  # nothing at all
  expect_false(PFL(numeric(), numeric()))
  expect_false(PFL(NA_real_, numeric()))
})

test_that("po_controls: a fixed draw, reproducible, seed-dependent, never outside the eligible ids", {
  ids <- c(900, 5:100)
  a <- po_controls(ids, 48, 24101)
  expect_equal(length(a), 48L)
  expect_equal(a, po_controls(ids, 48, 24101))
  expect_equal(a, po_controls(rev(ids), 48, 24101)) # the order of the input does not matter (sorted inside)
  expect_false(identical(a, po_controls(ids, 48, 24102))) # red if the seed were ignored
  expect_true(all(a %in% ids))
  expect_equal(anyDuplicated(a), 0L)
  expect_error(po_controls(ids[1:10], 48, 24101), "eligible")
})

test_that("po_decide: the rule on synthetic counts", {
  d <- function(k_u, n_u, k_c, n_c, ...) po_decide(k_u, n_u, k_c, n_c, n_u_asked = 31L, n_c_asked = 48L, ...)
  ok <- list(superset_share = 1, filter_live = TRUE, probe_failed = FALSE, par_a4 = FT$ft_a4, par_bars = FT$ft_bars)
  run <- function(k_u, n_u, k_c, n_c, o = ok) do.call(d, c(list(k_u, n_u, k_c, n_c), o))
  # SUPPORTED: excess 0.4, clearly separate
  s <- run(16, 30, 2, 46)
  expect_equal(s$verdict, "SUPPORTED")
  expect_lt(s$p, 0.05)
  expect_gte(s$excess, 0.25)
  # REFUTED: no excess
  expect_equal(run(0, 30, 0, 46)$verdict, "REFUTED")
  expect_equal(run(1, 30, 2, 46)$verdict, "REFUTED") # negative excess
  # excess 0.083 is below 0.10: REFUTED even though the p value is small (red if the refute bar were 0.05 or 0.15)
  small <- po_decide(5, 60, 0, 60, n_u_asked = 60L, n_c_asked = 60L, superset_share = 1, filter_live = TRUE, probe_failed = FALSE, par_a4 = FT$ft_a4, par_bars = FT$ft_bars)
  expect_lt(small$excess, 0.10)
  expect_lt(small$p, 0.05)
  expect_equal(small$verdict, "REFUTED")
  # a large excess whose p value is above 0.05 is not SUPPORTED (red if the p value were not used): 3 of 4 against 1 of 4
  big <- po_decide(3, 4, 1, 4, n_u_asked = 4L, n_c_asked = 4L, superset_share = 1, filter_live = TRUE, probe_failed = FALSE, par_a4 = FT$ft_a4, par_bars = FT$ft_bars)
  expect_gte(big$excess, 0.25)
  expect_gt(big$p, 0.05)
  expect_equal(big$verdict, "REFUTED")
  # excess between 0.10 and 0.25 with a small p value: INDETERMINATE (excess 0.2, p about 0.003)
  mid <- run(6, 30, 0, 46)
  expect_lt(mid$excess, 0.25)
  expect_gte(mid$excess, 0.10)
  expect_lt(mid$p, 0.05)
  expect_equal(mid$verdict, "INDETERMINATE")
  # excess 0.133 (8 of 60 against 0 of 60) is above the refute bar of 0.10: INDETERMINATE, not REFUTED
  # (red if the refute bar were 0.15), and exactly 0.10 is not below it
  low <- po_decide(8, 60, 0, 60, n_u_asked = 60L, n_c_asked = 60L, superset_share = 1, filter_live = TRUE, probe_failed = FALSE, par_a4 = FT$ft_a4, par_bars = FT$ft_bars)
  expect_lt(low$p, 0.05)
  expect_equal(low$verdict, "INDETERMINATE")
  on_bar <- po_decide(6, 60, 0, 60, n_u_asked = 60L, n_c_asked = 60L, superset_share = 1, filter_live = TRUE, probe_failed = FALSE, par_a4 = FT$ft_a4, par_bars = FT$ft_bars)
  expect_equal(on_bar$excess, 0.1)
  expect_equal(on_bar$verdict, "INDETERMINATE")
  # the bar of 0.25 is inclusive at the edge (excess exactly 0.25 with p < 0.05)
  edge <- po_decide(10, 40, 0, 40, n_u_asked = 40L, n_c_asked = 40L, superset_share = 1, filter_live = TRUE, probe_failed = FALSE, par_a4 = FT$ft_a4, par_bars = FT$ft_bars)
  expect_equal(edge$excess, 0.25)
  expect_equal(edge$verdict, "SUPPORTED")
})

test_that("po_decide: the data checks come before the rule, each with its own reason", {
  base <- function(...) {
    a <- list(k_u = 16, n_u = 30, k_c = 2, n_c = 46, n_u_asked = 31L, n_c_asked = 48L, superset_share = 1, filter_live = TRUE, probe_failed = FALSE, par_a4 = FT$ft_a4, par_bars = FT$ft_bars)
    a[names(list(...))] <- list(...)
    do.call(po_decide, a)
  }
  expect_equal(base()$verdict, "SUPPORTED")
  # too few answered: 24 of 31 is under 80 percent (25 is the least), 38 of 48 is under 39
  expect_equal(base(n_u = 24)$verdict, "INDETERMINATE (service)")
  expect_equal(base(n_u = 25, k_u = 14)$verdict, "SUPPORTED")
  expect_equal(base(n_c = 38)$verdict, "INDETERMINATE (service)")
  expect_equal(base(n_c = 39)$verdict, "SUPPORTED")
  # a window set with nothing answered
  expect_equal(base(n_u = 0, k_u = 0)$verdict, "INDETERMINATE (service)")
  # the two responses are not comparable
  expect_equal(base(superset_share = 0.89)$verdict, "INDETERMINATE (service)")
  expect_equal(base(superset_share = 0.90)$verdict, "SUPPORTED")
  # the probe failed
  expect_equal(base(probe_failed = TRUE)$verdict, "INDETERMINATE (service)")
  # the filter changed nothing: not a REFUTED (red if the verdict were REFUTED here)
  expect_equal(base(filter_live = FALSE, k_u = 0, k_c = 0)$verdict, "INDETERMINATE (filter)")
  # a missing number is INDETERMINATE and says so, never a quiet FALSE
  expect_equal(base(k_u = NA_real_)$verdict, "INDETERMINATE")
})

test_that("the combined share and the mask bar: 29 new U windows reach 0.80, 28 do not", {
  expect_true(fu_mask_justified(fu_combined_share(51, 99, 29), FT$ft_bars$share_mask))
  expect_false(fu_mask_justified(fu_combined_share(51, 99, 28), FT$ft_bars$share_mask))
  expect_equal(fu_combined_share(51, 99, 29), 80 / 99)
  expect_equal(po_n_new_needed(51, 99, FT$ft_bars$share_mask, FT$ft_bars$float_tol), 29)
  expect_equal(po_n_new_needed(51, 99, threshold = 0.9, tol = FT$ft_bars$float_tol), 39)
})

test_that("po_fetch_passes: one attempt per window per pass, retries only on failed windows, never past the cap", {
  calls <- integer()
  scripted <- list(c("fail", "ok"), c("ok"), c("ok", "ok"), c("fail", "fail", "ok")) # outcomes by attempt for windows 1..4
  seen <- integer(4)
  try_fn <- function(i) {
    calls <<- c(calls, i)
    seen[i] <<- seen[i] + 1L
    out <- scripted[[i]][min(seen[i], length(scripted[[i]]))]
    out
  }
  used <- function() length(calls)
  r <- PFP(4L, try_fn, exhausted_fn = function() used() >= FT$ft_a4$request_cap, order = c(1L, 2L, 3L, 4L))
  expect_equal(r$answered, rep(TRUE, 4))
  # pass 1: 1,2,3,4; pass 2: windows 1 and 4 failed; pass 3: window 4 again
  expect_equal(calls, c(1L, 2L, 3L, 4L, 1L, 4L, 4L))
  expect_false(r$probe_failed)
  expect_equal(r$attempts, c(2L, 1L, 1L, 3L))
  # the order given is the order tried (interleaved by the caller)
  calls <- integer()
  seen[] <- 0L
  PFP(4L, try_fn, exhausted_fn = function() used() >= FT$ft_a4$request_cap, order = c(4L, 3L, 2L, 1L))
  expect_equal(calls[1:4], c(4L, 3L, 2L, 1L))
})

test_that("po_fetch_passes: stops at the cap and leaves the rest unanswered; a cached answer costs nothing", {
  calls <- 0L
  try_fn <- function(i) {
    calls <<- calls + 1L
    "fail"
  }
  # cap of 7 requests, 4 windows that always fail: 7 attempts then stop (red if the loop ignored the cap)
  r <- PFP(4L, try_fn, exhausted_fn = function() calls >= 7L, order = 1:4, probe_n = 100L)
  expect_equal(calls, 7L)
  expect_equal(r$answered, rep(FALSE, 4))
  expect_equal(r$attempts, c(2L, 2L, 2L, 1L))
  # windows already in the cache are answered without a request
  calls <- 0L
  try_cached <- function(i) {
    if (i %in% c(1L, 3L)) return("cached")
    calls <<- calls + 1L
    "ok"
  }
  r2 <- PFP(4L, try_cached, exhausted_fn = function() FALSE, order = 1:4, is_cached = function(i) i %in% c(1L, 3L))
  expect_equal(r2$answered, rep(TRUE, 4))
  expect_equal(calls, 2L)
  expect_equal(r2$attempts, c(0L, 1L, 0L, 1L))
  # with the budget spent, a cached window is still read and an uncached one is not tried (red if the cap check came first)
  calls <- 0L
  r3 <- PFP(4L, try_cached, exhausted_fn = function() TRUE, order = 1:4, is_cached = function(i) i %in% c(1L, 3L))
  expect_equal(r3$answered, c(TRUE, FALSE, TRUE, FALSE))
  expect_equal(calls, 0L)
})

test_that("po_fetch_passes: the probe stops the run when the first requests all fail", {
  calls <- 0L
  try_fn <- function(i) {
    calls <<- calls + 1L
    "fail"
  }
  r <- PFP(10L, try_fn, exhausted_fn = function() FALSE, order = 1:10, probe_n = 5L)
  expect_true(r$probe_failed)
  expect_equal(calls, 5L) # red if the probe were not applied
  # one answer among the first 5 is enough to go on
  calls <- 0L
  try2 <- function(i) {
    calls <<- calls + 1L
    if (calls == 3L) "ok" else "fail"
  }
  r2 <- PFP(6L, try2, exhausted_fn = function() calls >= 12L, order = 1:6, probe_n = 5L)
  expect_false(r2$probe_failed)
  expect_gt(calls, 5L)
})

test_that("the request cap of this amendment is 100 and the 101st request is refused before the network", {
  expect_equal(FT$ft_a4$request_cap, 100L)
  expect_equal(FT$ft_a4$request_planned, 79L)
  n_net <- 0L
  b <- ab_budget(FT$ft_a4$request_cap)
  f <- ab_budgeted_fetch(function(url) {
    n_net <<- n_net + 1L
    list(status = 200L, body = "[]")
  }, b, min_gap = 0, sleep_fn = function(s) NULL)
  for (k in seq_len(FT$ft_a4$request_cap)) f("u")
  expect_equal(n_net, 100L)
  expect_error(f("u"), "budget")
  expect_equal(n_net, 100L) # the 101st never reached the fetch function
})
