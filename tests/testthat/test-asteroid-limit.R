# plans/0022-flipped-tail.md, Amendment 2: the brightness limit derived from the physics of one
# event (R/asteroid_limit.R). Each check was made to fail once (the way is named in the test).

test_that("ab_crossing_days: the time an object takes to cross the aperture", {
  # 42 arcsec radius, so 84 arcsec across; at 42 arcsec per hour that is 2 hours
  expect_equal(ab_crossing_days(42, radius = 42), 2 / 24)
  expect_equal(ab_crossing_days(c(42, 84), radius = 42), c(2, 1) / 24)
  expect_equal(ab_crossing_days(0, radius = 42), Inf) # a stationary object never leaves
  expect_true(is.na(ab_crossing_days(NA_real_, radius = 42)))
  # red when the radius is used instead of the diameter: that would give 1 hour
  expect_false(isTRUE(all.equal(ab_crossing_days(42, radius = 42), 1 / 24)))
})

test_that("ab_event_points: binned points inside the event, at least one, never more than the box", {
  # a 2 h crossing with 10 minute bins is 12 points
  expect_equal(ab_event_points(rate = 42, box_days = 0.5, bin_minutes = 10, radius = 42), 12)
  # a slow object is cut by the box, not by the crossing time
  expect_equal(ab_event_points(rate = 1, box_days = 0.1, bin_minutes = 10, radius = 42), 0.1 * 144)
  # a very fast object still fills one point
  expect_equal(ab_event_points(rate = 1e5, box_days = 0.5, bin_minutes = 10, radius = 42), 1)
  # no rate: the box
  expect_equal(ab_event_points(rate = NA_real_, box_days = 0.1, bin_minutes = 10, radius = 42), 0.1 * 144)
})

test_that("ab_limit_vmag: the faintest object that reaches the signal-to-noise ratio", {
  # snr 100, relative noise 0.01 per point, 100 points: needs a flux ratio 100 * 0.01 / 10 = 0.1,
  # which is 2.5 magnitudes fainter than the star
  expect_equal(ab_limit_vmag(12, sigma = 0.01, n_in = 100, snr = 100, v_minus_t = 0, cap = 99), 14.5)
  # V is T plus the colour term
  expect_equal(ab_limit_vmag(12, 0.01, 100, 100, v_minus_t = 0.7, cap = 99), 15.2)
  # noisier star: brighter limit; more points: fainter; higher snr asked: brighter
  expect_lt(ab_limit_vmag(12, 0.02, 100, 100, 0, 99), ab_limit_vmag(12, 0.01, 100, 100, 0, 99))
  expect_gt(ab_limit_vmag(12, 0.01, 400, 100, 0, 99), ab_limit_vmag(12, 0.01, 100, 100, 0, 99))
  expect_lt(ab_limit_vmag(12, 0.01, 100, 200, 0, 99), ab_limit_vmag(12, 0.01, 100, 100, 0, 99))
  # capped, and an unusable input gives NA (not the cap, and not a bright limit)
  expect_equal(ab_limit_vmag(12, 1e-6, 100, 100, 0, cap = 20), 20)
  expect_true(is.na(ab_limit_vmag(12, NA_real_, 100, 100, 0, 99)))
  expect_true(is.na(ab_limit_vmag(12, 0, 100, 100, 0, 99)))
  expect_true(is.na(ab_limit_vmag(12, 0.01, 0, 100, 0, 99)))
  expect_true(is.na(ab_limit_vmag(NA_real_, 0.01, 100, 100, 0, 99)))
  # red if n_in were used where sqrt(n_in) belongs: 2.5 log10(10) = 2.5 magnitudes of difference
  expect_gt(abs(ab_limit_vmag(12, 0.01, 100, 100, 0, 99) - (12 - 2.5 * log10(100 * 0.01 / 100))), 2)
})

test_that("the limit is the flux ratio whose event reaches the signal-to-noise ratio, measured on a light curve", {
  # synthetic curve: noise 1e-3 per 10 minute point; an object of the limit magnitude brightens
  # 8 points (80 minutes). transit_events() on the flipped curve is what the search measures.
  lc <- synthetic_lc(depth = 0, sd = 1e-3, seed = 11)
  n_in <- 8
  snr <- 52
  tess_star <- 12
  t_lim <- ab_limit_vmag(tess_star, sigma = 1e-3, n_in = n_in, snr = snr, v_minus_t = 0, cap = 99)
  f <- 10^(-0.4 * (t_lim - tess_star))
  centre <- mean(lc$time[4000:4001]) # between two points, so 8 points lie within 4 bins of it
  sel <- abs(lc$time - centre) < n_in / 2 * 10 / 1440
  expect_equal(sum(sel), n_in)
  flux <- lc$flux
  flux[sel] <- flux[sel] + f
  ev <- transit_events(lc$time, 2 - flux, period = 1000, t0 = centre, duration = n_in * 10 / 1440)
  got <- max(ev$snr, na.rm = TRUE)
  expect_equal(got, snr, tolerance = 0.15)
  # and an object 1 magnitude fainter than the limit falls clearly short of it
  f2 <- f * 10^(-0.4)
  flux2 <- lc$flux
  flux2[sel] <- flux2[sel] + f2
  ev2 <- transit_events(lc$time, 2 - flux2, period = 1000, t0 = centre, duration = n_in * 10 / 1440)
  expect_lt(max(ev2$snr, na.rm = TRUE), 0.8 * snr)
})

test_that("ab_object_limits: one limit per object, from its own rate", {
  ob <- tibble::tibble(dra_arcsec_h = c(42, 5, NA), ddec_arcsec_h = c(0, 0, NA))
  v <- ab_object_limits(ob, tessmag = 12, sigma = 0.01, box_days = 0.5, bin_minutes = 10, snr = 100,
                        v_minus_t = 0, cap = 99, radius = 42)
  expect_length(v, 3)
  # the slow object (5 arcsec per hour) stays in the aperture longer, so more points, fainter limit
  expect_gt(v[2], v[1])
  expect_equal(v[1], ab_limit_vmag(12, 0.01, 12, 100, 0, 99))
  expect_equal(v[3], ab_limit_vmag(12, 0.01, 0.5 * 144, 100, 0, 99)) # no rate: the box
  expect_length(ab_object_limits(ob[0, ], 12, 0.01, 0.5, 10, 100, 0, 99, 42), 0)
})

ab_obj <- function(ra, dec, vmag, dra = 30, ddec = 0) {
  tibble::tibble(num = "1", name = "Testia", ra_deg = ra, dec_deg = dec, class = "", vmag = vmag,
                 err_arcsec = 1, dra_arcsec_h = dra, ddec_arcsec_h = ddec)
}

test_that("ab_window_match: near and bright enough by the object's own limit", {
  lim <- ab_limit_vmag(12, 0.01, ab_event_points(30, 0.1, 10, 42), 100, 0, 99)
  args <- list(star_ra = 80, star_dec = 14, box_days = 0.1, tessmag = 12, sigma = 0.01, bin_minutes = 10,
               snr = 100, v_minus_t = 0, cap = 99, radius = 42)
  m <- function(o) do.call(ab_window_match, c(list(objects = o), args))
  near_ra <- 80 + 20 / 3600 / cos(14 * pi / 180) # 20 arcsec east
  expect_true(m(ab_obj(near_ra, 14, lim - 0.01))$hit)
  expect_false(m(ab_obj(near_ra, 14, lim + 0.1))$hit) # 0.1 mag fainter: not a hit
  expect_true(m(ab_obj(near_ra, 14, lim - 0.01))$near)
  far_ra <- 80 + 200 / 3600 / cos(14 * pi / 180)
  expect_false(m(ab_obj(far_ra, 14, lim - 3))$hit) # bright but 200 arcsec away: not a hit
  expect_equal(nrow(m(ab_obj(1, 1, 10)[0, ])), 0L)
  expect_true("v_lim" %in% names(m(ab_obj(near_ra, 14, 10))))
})

test_that("jpl_window_match takes one limit per object", {
  ob <- dplyr::bind_rows(ab_obj(80, 14, 15), ab_obj(80, 14, 15), ab_obj(80, 14, 15, dra = NA_real_, ddec = NA_real_))
  r <- jpl_window_match(ob, 80, 14, half_hours = 1, v_lim = c(14, 16, 16), radius = 42, radius_no_rates = FT_SVC$no_rates_radius_arcsec)
  expect_equal(nrow(r), 3L)
  expect_equal(r$hit[!r$no_rates], c(FALSE, TRUE)) # 15 against limits 14 and 16, in the objects' order
  expect_equal(r$hit[r$no_rates], TRUE) # 15 is brighter than 16
  expect_equal(r$v_lim, c(14, 16, 16)) # the limit each row was tested against, in the returned order
  # a scalar limit still works as before
  r2 <- jpl_window_match(ob, 80, 14, half_hours = 1, v_lim = 20, radius = 42, radius_no_rates = FT_SVC$no_rates_radius_arcsec)
  expect_true(all(r2$hit))
})

# ---- cohorts ------------------------------------------------------------------------------------

ab_results <- function(n = 600) {
  tibble::tibble(tic_id = seq_len(n) * 10, search_status = "ok",
                 flipped_best_snr = rev(seq_len(n)) + 0.5, noise_ppm = 1000)
}

test_that("ab_cohorts: ranks 101 to 200, a fresh control set that overlaps nothing seen", {
  res <- ab_results()
  old <- c(res$tic_id[1:100], res$tic_id[300:310]) # stand-ins for the first top set and old controls
  co <- ab_cohorts(res, skip = 100, n_top = 100, n_ctrl = 200, seed = 7, exclude = old)
  top <- co$tic_id[co$cohort == "TOP"]
  ctrl <- co$tic_id[co$cohort == "CTRL"]
  ord <- res$tic_id[order(-res$flipped_best_snr, res$tic_id)]
  expect_identical(top, ord[101:200])
  expect_length(ctrl, 200)
  expect_length(intersect(ctrl, top), 0)
  expect_length(intersect(c(ctrl, top), old), 0)
  expect_identical(ab_cohorts(res, 100, 100, 200, 7, old), co) # same seed, same set
  other <- ab_cohorts(res, 100, 100, 200, 8, old)
  expect_false(identical(other$tic_id[other$cohort == "CTRL"], ctrl)) # red if the seed were ignored
  # a star of the first controls that sits in ranks 101 to 200 is skipped, and the next rank takes its place
  old2 <- c(old, ord[150], ord[151])
  co3 <- ab_cohorts(res, 100, 100, 200, 7, old2)
  top3 <- co3$tic_id[co3$cohort == "TOP"]
  expect_identical(top3, ord[c(101:149, 152:202)]) # red if the excluded star were kept
  expect_length(intersect(co3$tic_id[co3$cohort == "CTRL"], c(ord[1:202], old2)), 0)
  # not enough stars left
  expect_error(ab_cohorts(res[1:250, ], 100, 100, 200, 7, old), "needed")
  # a star with no usable status is never taken
  res$search_status[res$tic_id == ord[150]] <- "search_error"
  co2 <- ab_cohorts(res, 100, 100, 200, 7, old)
  expect_false(ord[150] %in% co2$tic_id)
})

# ---- budget -------------------------------------------------------------------------------------

test_that("ab_budget: counts requests in code and refuses past the cap", {
  b <- ab_budget(cap = 3L)
  taken <- vapply(1:5, function(i) ab_budget_take(b), logical(1))
  expect_identical(taken, c(TRUE, TRUE, TRUE, FALSE, FALSE))
  expect_equal(ab_budget_used(b), 3L) # red if the cap were off by one
  expect_true(ab_budget_exhausted(b))
  b2 <- ab_budget(cap = 3L, used = 2L)
  expect_true(ab_budget_take(b2))
  expect_false(ab_budget_take(b2))
  expect_error(ab_budget(cap = 0L), "cap")
  expect_error(ab_budget(cap = 5L, used = 6L), "used")
})

test_that("ab_budgeted_fetch: the real fetch is not called once the budget is spent", {
  calls <- 0L
  fake <- function(url) {
    calls <<- calls + 1L
    list(status = 200L, body = "x")
  }
  b <- ab_budget(cap = 2L)
  f <- ab_budgeted_fetch(fake, b, min_gap = 0, sleep_fn = function(s) NULL)
  f("u1")
  f("u2")
  expect_error(f("u3"), "budget")
  expect_equal(calls, 2L)
  expect_equal(ab_budget_used(b), 2L)
  # the request log of a run is a count that can be read back as the starting point of the next
  p <- withr::local_tempfile(fileext = ".csv")
  b3 <- ab_budget(cap = 5L, log = p)
  f3 <- ab_budgeted_fetch(fake, b3, min_gap = 0, sleep_fn = function(s) NULL)
  f3("a")
  f3("b")
  expect_equal(ab_budget_used(ab_budget(cap = 5L, log = p)), 2L)
})

# ---- decision -----------------------------------------------------------------------------------

test_that("ab_decide: SUPPORTED, REFUTED, INDETERMINATE (separation), INDETERMINATE (service)", {
  cnt <- function(top, ctrl, shift, fail_top = 0, fail_ctrl = 0, n = 100) {
    tibble::tibble(condition = c("TOP", "CTRL", "SHIFT"), n_requests = c(n, 2 * n, n),
                   n_failed = c(fail_top, fail_ctrl, 0), n_hit = c(top, ctrl, shift))
  }
  ab_decide_c <- function(counts) ab_decide(counts, FT$ft_a1, FT$ft_a2)
  sb_decide_c <- function(counts) sb_decide(counts, FT$ft_a1)
  expect_equal(ab_decide_c(cnt(75, 8, 3))$verdict, "SUPPORTED")
  expect_equal(ab_decide_c(cnt(10, 8, 3))$verdict, "REFUTED") # q_TOP < 0.25
  # q_CTRL 0.11 is above the Amendment 2 limit of 0.10: not SUPPORTED, though it would pass at 0.15
  d <- ab_decide_c(cnt(75, 22, 3))
  expect_equal(d$verdict, "INDETERMINATE (separation)")
  expect_equal(sb_decide_c(cnt(75, 22, 3))$verdict, "PASS")
  # q_TOP 0.55 is under the Amendment 2 bar of 0.60 but over the earlier 0.50
  expect_equal(ab_decide_c(cnt(55, 8, 3))$verdict, "INDETERMINATE (separation)")
  expect_equal(sb_decide_c(cnt(55, 8, 3))$verdict, "PASS")
  # more than 10 percent failed
  expect_equal(ab_decide_c(cnt(75, 8, 3, fail_top = 20))$verdict, "INDETERMINATE (service)")
  expect_equal(ab_decide_c(cnt(75, 8, 3, fail_ctrl = 60))$verdict, "INDETERMINATE (service)")
})

test_that("sb_decide reads its thresholds from the settings and takes others by argument", {
  cnt <- tibble::tibble(condition = c("TOP", "CTRL", "SHIFT"), n_requests = c(100, 200, 100),
                        n_failed = c(0, 1, 0), n_hit = c(83, 30, 0)) # 30 of 199 = 0.1508
  expect_equal(sb_decide(cnt, FT$ft_a1)$verdict, "INDETERMINATE (separation)") # the recorded Amendment 1 result
  expect_equal(sb_decide(cnt, utils::modifyList(FT$ft_a1, list(ctrl_max = 0.16)))$verdict, "PASS")
})
