testthat::local_edition(3)

# Plan 0037 (GitHub #11 item 1): the Sector 110 scoring of signal A, built before any Sector 110 data exists. No test touches
# the network and none reads Sector 110 data: the observations below are invented, or the committed frozen files are read.

cfg_fc <- function() stage_cfg(CONFIG, CONFIG_STAGES$forecast)
cfg_s1 <- function(...) utils::modifyList(stage_cfg(CONFIG, CONFIG_STAGES$s110), list(...))
plan_file <- function(...) file.path(project_root, "plans", ...)

# the committed sources of record, read as the pipeline reads them
real_sources <- function() {
  amended <- forecast_read_frozen(plan_file("forecast_s110_amended.csv"), plan_file("forecast_s110_amended.sha256"))
  exofop <- forecast_read_frozen(plan_file("forecast_s110_exofop.csv"), plan_file("forecast_s110_exofop.sha256"))
  unc <- list(epochs = utils::read.csv(plan_file("prereg_uncertainty_epochs.csv"), stringsAsFactors = FALSE))
  s110_sources(amended, exofop, unc, cfg_fc())
}
real_period <- function() {
  e <- utils::read.csv(plan_file("transit_epoch_ephemeris.csv"), stringsAsFactors = FALSE)
  e$period[e$fit == "all"]
}
one_epoch_obs <- function(cycle, t_obs, sigma_obs = 0.002) {
  tibble::tibble(example = "s110_forward", star = 4206066, signal = "A", kind = "epoch", sector = 110L, t_obs = t_obs,
                 sigma_obs = sigma_obs, status = "stacked", cycle = as.integer(cycle))
}

# ---- 1. a prereg row with no bounds and one component gets a CDF and a log score ---------------------------------------

test_that("1. a pre-registered row (no bounds, one stated-sigma component) gets a finite cdf_at_obs and log score", {
  src <- real_sources()
  pre <- src$forecasts[src$forecasts$source == "prereg", , drop = FALSE]
  expect_identical(nrow(pre), 9L)
  # bounds filled from the single component by forecast_interval_row(); the median stays their time
  expect_true(all(is.finite(pre$lo68) & is.finite(pre$hi95)))
  expect_true(all(pre$bounds_filled))
  frozen <- utils::read.csv(plan_file("forecast_s110_amended.csv"), stringsAsFactors = FALSE)
  fz <- frozen[frozen$row_type == "forecast" & frozen$source == "prereg", , drop = FALSE]
  expect_equal(pre$median[order(pre$cycle)], fz$median_btjd[order(fz$cycle)])
  # an observation 2 minutes after their time of cycle 903, with a small sigma_obs
  t903 <- pre$median[pre$cycle == 903L]
  sc <- s110_score(src, list(status = "observed", reason = NA_character_, obs = one_epoch_obs(903L, t903 + 2 / 1440)),
                   real_period(), cfg_fc())
  p <- sc$scores[sc$scores$source == "prereg", , drop = FALSE]
  expect_identical(nrow(p), 1L)
  expect_true(is.finite(p$cdf_at_obs))
  expect_true(is.finite(p$log_score))
  expect_true(p$inside_95)
  # the contrast: the unchanged path alone, on the frozen (unfilled) rows, treats the prereg row as a point forecast
  raw <- src$forecasts
  raw[raw$source == "prereg", c("lo68", "hi68", "lo95", "hi95")] <- NA_real_
  old <- forecast_score_all(raw, src$components, one_epoch_obs(903L, t903 + 2 / 1440), cfg_fc(), real_period())
  expect_true(is.na(old$cdf_at_obs[old$source == "prereg"]))
})

test_that("1b. a prereg row without a matching component stays a point forecast (absolute error only)", {
  fc <- tibble::tibble(example = "s110_forward", star = 1, signal = "A", source = "prereg", sector = 110L, cycle = 5L,
                       median = 10, lo68 = NA_real_, hi68 = NA_real_, lo95 = NA_real_, hi95 = NA_real_, scale_s = NA_real_,
                       n_alias = NA_integer_)
  out <- s110_prereg_fill_bounds(fc, tibble::tibble(source = character(), cycle = integer(), alias = integer(), weight = numeric(),
                                                    mean = numeric(), sd = numeric()), cfg_fc())
  expect_true(is.na(out$lo95))
  expect_false(out$bounds_filled)
  # a row that already has bounds is left as it is
  fc2 <- fc
  fc2$lo68 <- 9; fc2$hi68 <- 11; fc2$lo95 <- 8; fc2$hi95 <- 12
  cm <- tibble::tibble(source = "prereg", cycle = 5L, alias = 1L, weight = 1, mean = 10, sd = 0.001)
  out2 <- s110_prereg_fill_bounds(fc2, cm, cfg_fc())
  expect_identical(out2$lo95, 8)
  expect_false(out2$bounds_filled)
  out3 <- s110_prereg_fill_bounds(fc, cm, cfg_fc())
  expect_equal(out3$hi95 - out3$lo95, 2 * stats::qnorm(0.975) * 0.001, tolerance = 1e-6)
})

# ---- 2. the observation builder -------------------------------------------------------------------------------------

timed_fixture <- function(epoch_status = "stacked") {
  times <- tibble::tibble(variant = "real", sector = 110L, k = 0:2, centre = c(100, 103, 106),
                          status = c("timed", "no_dip", "timed"), mid = c(100.01, NA, 106.02), sigma_d = c(0.004, NA, 0.005))
  epoch <- tibble::tibble(sector = 110L, status = epoch_status, k_ref = 1L, centre = 103, mid = 103.015, sigma_d = 0.003)
  list(status = "timed", reason = NA_character_, times = times, epoch = epoch)
}
eph_fixture <- function() list(ok = TRUE, t0 = 1, period = 3)

test_that("2. timed transits and a stacked epoch become per-cycle observations, cycles by the fit's rule", {
  ob <- s110_observations(timed_fixture(), eph_fixture(), 4206066, "A", cfg_fc(), "s110_forward")
  expect_identical(ob$status, "observed")
  o <- ob$obs
  expect_identical(sort(o$kind), c("epoch", "transit", "transit"))
  expect_true(all(o$example == "s110_forward"))
  expect_identical(o$cycle[o$kind == "transit"], as.integer(round((c(100.01, 106.02) - 1) / 3)))
  expect_identical(o$cycle[o$kind == "epoch"], as.integer(round((103.015 - 1) / 3)))
  expect_equal(o$sigma_obs[o$kind == "epoch"], 0.003)
  # an epoch that did not stack: the epoch row stays, with no time and the stack status as the reason
  ob2 <- s110_observations(timed_fixture("no_dip"), eph_fixture(), 4206066, "A", cfg_fc(), "s110_forward")
  e <- ob2$obs[ob2$obs$kind == "epoch", , drop = FALSE]
  expect_true(is.na(e$t_obs))
  expect_identical(e$status, "no_dip")
})

test_that("2b. switched off and no data pass through the builder as themselves, with no rows", {
  off <- s110_observations(list(status = "off", reason = "switched off"), eph_fixture(), 1, "A", cfg_fc(), "s110_forward")
  expect_identical(off$status, "off")
  expect_identical(nrow(off$obs), 0L)
  nd <- s110_observations(list(status = "no_data", reason = "no Sector 110 data: x"), eph_fixture(), 1, "A", cfg_fc(), "s110_forward")
  expect_identical(nd$status, "no_data")
  expect_identical(nrow(nd$obs), 0L)
})

# ---- 3. scoring every source; no data is INDETERMINATE; switched off writes nothing --------------------------------------

test_that("3. every source of the cycle is scored through forecast_score_all(); only ours carries the outcome", {
  src <- real_sources()
  t903 <- src$forecasts$median[src$forecasts$source == "ours" & src$forecasts$cycle == 903L]
  sc <- s110_score(src, list(status = "observed", reason = NA_character_, obs = one_epoch_obs(903L, t903)), real_period(), cfg_fc())
  expect_identical(sc$status, "scored")
  expect_setequal(sc$scores$source, c("ours", "ours_naive", "prereg", "exofop"))
  expect_false(anyNA(sc$scores$log_score))
  expect_true(all(is.finite(sc$scores$cdf_at_obs)))
  # a sharp forecast on the other cycle count: the direct log score (forecast_logscore()) underflows to -Inf (the prereg time is
  # more than 100 of its sd from ours' median); the log score of record is the exact one, finite (plan 0037, dated note of
  # 2026-12-03, item 1), and the direct value stays beside it as a labelled check
  expect_identical(sc$scores$log_score_direct_check[sc$scores$source == "prereg"], -Inf)
  expect_true(all(is.finite(sc$scores$log_score)))
  fin <- is.finite(sc$scores$log_score_direct_check)
  expect_true(any(fin))
  expect_equal(sc$scores$log_score[fin], sc$scores$log_score_direct_check[fin], tolerance = 1e-10)
  expect_identical(sum(!is.na(sc$scores$outcome)), 1L)
  expect_identical(sc$scores$source[!is.na(sc$scores$outcome)], "ours")
})

test_that("3b. no Sector 110 data is INDETERMINATE with its reason, never FAIL; switched off scores and writes nothing", {
  src <- real_sources()
  nd <- s110_score(src, list(status = "no_data", reason = "no Sector 110 data: download_failed (HTTP 404)",
                             obs = tibble::tibble()), real_period(), cfg_fc())
  expect_identical(nd$status, "no_data")
  expect_identical(nd$scores$outcome, "INDETERMINATE")
  expect_identical(nd$scores$source, "ours")
  expect_match(nd$scores$reason, "^no Sector 110 data")
  expect_false(any(nd$scores$outcome %in% c("FAIL", "PASS")))
  off <- s110_score(src, list(status = "off", reason = "switched off", obs = tibble::tibble()), real_period(), cfg_fc())
  expect_identical(off$status, "off")
  expect_identical(nrow(off$scores), 0L)
  d <- withr::local_tempdir()
  expect_identical(s110_write_tables(list(scored = off, observed = list(status = "off"), reweight = NULL, sensitivity = NULL),
                                     d, cfg_s1()), character(0))
  expect_identical(list.files(d), character(0))
})

test_that("3c. an epoch that did not stack gives ours INDETERMINATE with the stack status", {
  src <- real_sources()
  o <- one_epoch_obs(903L, NA_real_)
  o$status <- "no_dip"
  o$sigma_obs <- NA_real_
  sc <- s110_score(src, list(status = "observed", reason = NA_character_, obs = o), real_period(), cfg_fc())
  e <- sc$scores[sc$scores$kind == "epoch" & sc$scores$source == "ours", , drop = FALSE]
  expect_identical(e$outcome, "INDETERMINATE")
  expect_match(e$reason, "no_dip")
})

# a probe log whose rows have these outcomes (the columns of the committed log)
watch_log <- function(outcomes) {
  csv <- withr::local_tempfile(fileext = ".csv", .local_envir = parent.frame())
  committed <- utils::read.csv(plan_file(paste0(CONFIG$s110_watch_stem, ".csv")), stringsAsFactors = FALSE)
  x <- committed[rep(1L, length(outcomes)), , drop = FALSE]
  x$outcome <- outcomes
  utils::write.csv(x, csv, row.names = FALSE)
  csv
}

test_that("3d. the switch: s110_fetch() fetches nothing while s110_score is FALSE, and fetches Sector 110 QLP when TRUE", {
  calls <- 0L
  fake <- function(tic, sector, cfg) {
    calls <<- calls + 1L
    list(manifest = list(status = "ok", sector = sector), cadences = NULL)
  }
  present <- watch_log(c("absent", "present"))
  off <- s110_fetch(4206066, cfg_s1(s110_score = FALSE), stage_cfg(CONFIG, CONFIG_STAGES$fetch), cfg_fc(), present, fetch_fn = fake)
  expect_identical(off$status, "off")
  expect_identical(calls, 0L)
  expect_false(isTRUE(CONFIG$s110_score)) # the committed value
  on <- s110_fetch(4206066, cfg_s1(s110_score = TRUE), stage_cfg(CONFIG, CONFIG_STAGES$fetch), cfg_fc(), present, fetch_fn = fake)
  expect_identical(calls, 1L)
  expect_identical(on$item$manifest$sector, as.integer(CONFIG$forecast_s110_sector))
})

test_that("3f. switched on, s110_fetch() refuses (INDETERMINATE, nothing fetched) unless the probe log's last row says present", {
  calls <- 0L
  fake <- function(tic, sector, cfg) {
    calls <<- calls + 1L
    list(manifest = list(status = "ok", sector = sector), cadences = NULL)
  }
  go <- function(csv) s110_fetch(4206066, cfg_s1(s110_score = TRUE), stage_cfg(CONFIG, CONFIG_STAGES$fetch), cfg_fc(), csv, fetch_fn = fake)
  for (csv in list(watch_log(c("present", "absent")), watch_log("INDETERMINATE"), file.path(withr::local_tempdir(), "none.csv"))) {
    r <- go(csv)
    expect_identical(r$status, "not_released")
    expect_match(r$reason, "^INDETERMINATE")
    expect_null(r$item)
  }
  expect_identical(calls, 0L)
  # it reaches the score as ours INDETERMINATE with that reason, never FAIL
  tm <- s110_time(go(watch_log("absent")), list(cadences = tibble::tibble(time = c(0, 200 / 86400))), 3.18, 0.01, 110L,
                  stage_cfg(CONFIG, CONFIG_STAGES$search), stage_cfg(CONFIG, CONFIG_STAGES$timing),
                  stage_cfg(CONFIG, CONFIG_STAGES$timing_epoch))
  expect_identical(tm$status, "no_data")
  expect_match(tm$reason, "present")
  sc <- s110_score(real_sources(), s110_observations(tm, eph_fixture(), 1, "A", cfg_fc(), "s110_forward"), real_period(), cfg_fc())
  expect_identical(sc$scores$outcome, "INDETERMINATE")
  expect_match(sc$scores$reason, "present")
})

test_that("3g. only the preparation's known no-data refusals are no data; no trial period near A's is INDETERMINATE; others stop", {
  args <- list(list(status = "fetched", item = list(manifest = list(status = "ok"), cadences = tibble::tibble(time = 1:5))),
               list(cadences = tibble::tibble(time = c(0, 200 / 86400))), 3.18, 0.01, 110L,
               stage_cfg(CONFIG, CONFIG_STAGES$search), stage_cfg(CONFIG, CONFIG_STAGES$timing),
               stage_cfg(CONFIG, CONFIG_STAGES$timing_epoch))
  run <- function() do.call(s110_time, args)
  local_override("timing_prepare_sector", function(item, sector, cfg_search, ref) cli::cli_abort("Sector {sector} has 3 binned points, fewer than 50."))
  expect_identical(run()$status, "no_data")
  local_override("timing_prepare_sector", function(item, sector, cfg_search, ref) cli::cli_abort("Sector {sector} has no cadences to time."))
  expect_identical(run()$status, "no_data")
  local_override("timing_prepare_sector", function(item, sector, cfg_search, ref) stop("an unrelated bug"))
  expect_error(run(), "an unrelated bug")
  # the spectrum has no trial period near the claimed one: the real timing_seed() -> spectrum_at() abort is INDETERMINATE
  local_override("timing_prepare_sector", function(item, sector, cfg_search, ref) {
    list(sector = sector, exptime_s = 200, time = 1:10, flux = rep(1, 10), err = rep(1, 10), width = 0.01, sigma = 1,
         spec = tibble::tibble(period = c(1.1, 11.13), power = c(1, 2), t0 = 1, duration = 0.1, depth = 1e-3, snr = 5))
  })
  r <- run()
  expect_identical(r$status, "no_seed")
  expect_match(r$reason, "^INDETERMINATE.*no trial period")
  ob <- s110_observations(r, eph_fixture(), 1, "A", cfg_fc(), "s110_forward")
  sc <- s110_score(real_sources(), ob, real_period(), cfg_fc())
  expect_identical(sc$scores$outcome, "INDETERMINATE")
  expect_match(sc$scores$reason, "no trial period")
})

test_that("3e. s110_time(): a failed fetch is no data; a timed sector keeps times, epoch and seed but never the spectrum", {
  nd <- s110_time(list(status = "fetched", item = list(manifest = list(status = "download_failed", message = "HTTP 404"))),
                  list(cadences = tibble::tibble(time = c(0, 200 / 86400))), 3.18, 0.01, 110L,
                  stage_cfg(CONFIG, CONFIG_STAGES$search), stage_cfg(CONFIG, CONFIG_STAGES$timing),
                  stage_cfg(CONFIG, CONFIG_STAGES$timing_epoch))
  expect_identical(nd$status, "no_data")
  expect_match(nd$reason, "^no Sector 110 data.*download_failed")
  seen <- new.env()
  local_override("timing_prepare_sector", function(item, sector, cfg_search, ref) {
    seen$ref <- ref
    list(sector = sector, exptime_s = 200, time = 1:10, flux = rep(1, 10), err = rep(1, 10), width = 0.01, sigma = 1,
         spec = tibble::tibble(period = c(3.18, 11.13), power = c(1, 2)))
  })
  local_override("timing_seed", function(prep, claimed_period, tol) {
    seen$claimed <- claimed_period
    list(sector = prep$sector, t0 = 1, period = claimed_period, duration = 0.08, depth = 1e-3, snr = 9)
  })
  local_override("timing_sector_times", function(lc, seed, cfg, variant_index = 1L, sector_index = 1L) {
    tibble::tibble(sector = lc$sector, k = 0L, centre = 1, status = "timed", mid = 1.001, sigma_d = 0.003)
  })
  local_override("forecast_sector_epoch", function(prepared, claimed_period, tol, sector, cfg_timing, cfg_epoch) {
    seen$n_prepared <- length(prepared)
    tibble::tibble(sector = sector, status = "stacked", k_ref = 0L, centre = 1, mid = 1.001, sigma_d = 0.002)
  })
  ok <- s110_time(list(status = "fetched", item = list(manifest = list(status = "ok"), cadences = tibble::tibble(time = 1:5))),
                  list(cadences = tibble::tibble(time = c(0, 200 / 86400))), 3.18, 0.01, 110L,
                  stage_cfg(CONFIG, CONFIG_STAGES$search), stage_cfg(CONFIG, CONFIG_STAGES$timing),
                  stage_cfg(CONFIG, CONFIG_STAGES$timing_epoch))
  expect_identical(ok$status, "timed")
  expect_equal(seen$ref, 200)
  expect_identical(seen$claimed, 3.18)
  expect_identical(seen$n_prepared, 1L) # the epoch is computed on a list holding Sector 110 only
  expect_identical(ok$times$variant, "real")
  expect_false("spec" %in% names(ok))
  expect_false(any(vapply(ok, function(x) is.list(x) && "spec" %in% names(x), logical(1))))
})

# ---- 4. our outcome is already INDETERMINATE (too wide) ---------------------------------------------------------------

test_that("4. every ours row of the amended file is wider than the too-wide limit, so ours is INDETERMINATE at any epoch", {
  frozen <- utils::read.csv(plan_file("forecast_s110_amended.csv"), stringsAsFactors = FALSE)
  ours <- frozen[frozen$row_type == "forecast" & frozen$source == "ours", , drop = FALSE]
  expect_identical(nrow(ours), 9L)
  width <- ours$hi95_btjd - ours$lo95_btjd
  limit <- CONFIG$forecast_wide_period_share * real_period()
  expect_true(all(width > limit))
  src <- real_sources()
  for (cy in ours$cycle) {
    t <- src$forecasts$median[src$forecasts$source == "ours" & src$forecasts$cycle == cy]
    sc <- s110_score(src, list(status = "observed", reason = NA_character_, obs = one_epoch_obs(cy, t)), real_period(), cfg_fc())
    r <- sc$scores[sc$scores$source == "ours", , drop = FALSE]
    expect_identical(r$outcome, "INDETERMINATE", info = cy)
    expect_match(r$reason, "^too wide", info = cy)
  }
})

# ---- 5. the pre-registered record's four-outcome rule (quoted in plan 0037) ---------------------------------------------

prereg_q <- function(...) {
  utils::modifyList(list(d = 500, d_det = 300, d_lo = 400, d_hi = 700, timing_consistent = TRUE, S = 0.97, n = 9L,
                         usable_cadences = 1000L, flux_column_ok = TRUE, pool_windows = 500L), list(...))
}

test_that("5. O1 recovered: d above d_det, inside [d_lo, d_hi], timing consistent", {
  expect_identical(s110_prereg_outcome(prereg_q(), cfg_s1())$outcome, "O1 recovered")
  # O1 does not depend on the sensitivity
  expect_identical(s110_prereg_outcome(prereg_q(S = 0.1), cfg_s1())$outcome, "O1 recovered")
  # the band is closed: d equal to d_lo or d_hi is inside
  expect_identical(s110_prereg_outcome(prereg_q(d = 400), cfg_s1())$outcome, "O1 recovered")
  expect_identical(s110_prereg_outcome(prereg_q(d = 700), cfg_s1())$outcome, "O1 recovered")
})

test_that("5. O2 inconsistent: d above d_det and below d_lo, above d_hi, or timing inconsistent (the failed condition recorded)", {
  a <- s110_prereg_outcome(prereg_q(d = 350), cfg_s1())
  expect_identical(a$outcome, "O2 inconsistent")
  expect_match(a$reason, "d < d_lo")
  b <- s110_prereg_outcome(prereg_q(d = 800), cfg_s1())
  expect_identical(b$outcome, "O2 inconsistent")
  expect_match(b$reason, "d > d_hi")
  c_ <- s110_prereg_outcome(prereg_q(timing_consistent = FALSE), cfg_s1())
  expect_identical(c_$outcome, "O2 inconsistent")
  expect_match(c_$reason, "timing")
})

test_that("5. O3 excluded: d at or below d_det, below d_lo, and S at or above the registered sensitivity", {
  expect_identical(s110_prereg_outcome(prereg_q(d = 100, S = 0.95), cfg_s1())$outcome, "O3 excluded")
  expect_identical(s110_prereg_outcome(prereg_q(d = 300, d_lo = 350, S = 0.99), cfg_s1())$outcome, "O3 excluded")
})

test_that("5. O4 insufficient: each 'anything else' case", {
  o4 <- function(...) s110_prereg_outcome(prereg_q(...), cfg_s1())$outcome
  expect_identical(o4(usable_cadences = 9L), "O4 insufficient")
  expect_identical(o4(flux_column_ok = FALSE), "O4 insufficient")
  expect_identical(o4(n = 0L), "O4 insufficient")
  expect_identical(o4(pool_windows = 99L), "O4 insufficient")
  expect_identical(o4(d = 300, d_lo = 250), "O4 insufficient") # d <= d_det and d >= d_lo
  expect_identical(o4(d = 100, S = 0.94), "O4 insufficient")   # d <= d_det, d < d_lo, S < 0.95
  expect_identical(o4(d = NA_real_), "O4 insufficient")
  # S not available: O4, and the reason says so rather than "S < 0.95"
  na_s <- s110_prereg_outcome(prereg_q(d = 100, S = NA_real_), cfg_s1())
  expect_identical(na_s$outcome, "O4 insufficient")
  expect_match(na_s$reason, "S unavailable")
  expect_no_match(na_s$reason, "S <")
  # at the registered minimum the data are usable
  expect_identical(o4(usable_cadences = 10L, pool_windows = 100L), "O1 recovered")
})

test_that("5. the timing rule: |dt| <= k sqrt(sigma_pred^2 + sigma_meas^2), checked only when d > d_det", {
  cfg <- cfg_s1()
  tol <- cfg$s110_prereg_timing_k * sqrt(4^2 + 3^2)
  expect_true(s110_prereg_timing_consistent(tol, 4, 3, cfg))
  expect_true(s110_prereg_timing_consistent(-tol, 4, 3, cfg))
  expect_false(s110_prereg_timing_consistent(tol + 0.01, 4, 3, cfg))
  expect_true(is.na(s110_prereg_timing_consistent(NA_real_, 4, 3, cfg)))
  # a timing that is not known cannot give O1
  expect_identical(s110_prereg_outcome(prereg_q(timing_consistent = NA), cfg)$outcome, "O4 insufficient")
})

test_that("5. the rule's settings are the values of the quote in plan 0037 (read back from the plan, not retyped)", {
  txt <- paste(readLines(plan_file("0037-s110-scoring.md"), warn = FALSE), collapse = "\n")
  num <- function(pattern) as.numeric(regmatches(txt, regexec(pattern, txt, perl = TRUE))[[1]][2])
  expect_identical(num("S ≥ ([0-9.]+)  "), CONFIG$s110_prereg_min_sensitivity)
  expect_identical(num("fewer than ([0-9]+) usable cadences"), as.numeric(CONFIG$s110_prereg_min_cadences))
  expect_identical(num("noise pool of fewer than ([0-9]+) windows"), as.numeric(CONFIG$s110_prereg_min_pool_windows))
  expect_identical(num("≤ ([0-9]+) √"), CONFIG$s110_prereg_timing_k)
})

# ---- 6. the alias reweight -----------------------------------------------------------------------------------------------

synthetic_src <- function(prereg_time = 100.49) {
  fc <- tibble::tibble(example = "s110_forward", star = 1, signal = "A", source = c("ours", "prereg"), sector = 110L, cycle = 7L,
                       median = c(100.1, prereg_time), lo68 = NA_real_, hi68 = NA_real_, lo95 = NA_real_, hi95 = NA_real_,
                       scale_s = c(2, NA), n_alias = c(2L, NA))
  cm <- tibble::tibble(source = c("ours", "ours", "prereg"), cycle = 7L, alias = c(1L, 2L, 1L), weight = c(0.7, 0.3, 1),
                       mean = c(100.0, 100.5, prereg_time), sd = c(0.05, 0.05, 0.003))
  list(forecasts = fc, components = cm)
}

test_that("6. an observation at one alias moves the weight to it; the labels say ours and theirs", {
  rw <- s110_reweight(synthetic_src(), list(status = "observed", obs = one_epoch_obs(7L, 100.5, 0.01)), cfg_fc(), cfg_s1())
  expect_identical(rw$status, "ok")
  t <- rw$table
  expect_equal(sum(t$weight_posterior), 1)
  expect_equal(t$weight_prior, c(0.7, 0.3))
  expect_gt(t$weight_posterior[t$alias == 2L], 0.99)
  expect_identical(t$label, c("ours", "theirs"))
  expect_identical(rw$top_alias, 2L)
  expect_identical(rw$top_label, "theirs")
  expect_equal(t$dist_prereg_min[t$alias == 2L], abs(100.5 - 100.49) * 24 * 60)
  # the observation at alias 1 keeps the weight there
  rw1 <- s110_reweight(synthetic_src(), list(status = "observed", obs = one_epoch_obs(7L, 100.0, 0.01)), cfg_fc(), cfg_s1())
  expect_identical(rw1$top_alias, 1L)
  # when the pre-registered time is nearest alias 1, it is "ours and theirs"
  rw2 <- s110_reweight(synthetic_src(prereg_time = 100.02), list(status = "observed", obs = one_epoch_obs(7L, 100.0, 0.01)), cfg_fc(), cfg_s1())
  expect_identical(rw2$table$label, c("ours and theirs", "another"))
})

test_that("6b. no sector epoch, or no frozen components for its cycle, is INDETERMINATE", {
  o <- one_epoch_obs(7L, NA_real_)
  expect_identical(s110_reweight(synthetic_src(), list(status = "observed", obs = o), cfg_fc(), cfg_s1())$status, "INDETERMINATE")
  expect_identical(s110_reweight(synthetic_src(), list(status = "observed", obs = one_epoch_obs(8L, 100)), cfg_fc(), cfg_s1())$status,
                   "INDETERMINATE")
  expect_identical(s110_reweight(synthetic_src(), list(status = "off", obs = tibble::tibble()), cfg_fc(), cfg_s1())$status, "off")
})

test_that("6d. the table gives each alias's z-distance, against its frozen component and against the transit used", {
  rw <- s110_reweight(synthetic_src(), list(status = "observed", obs = one_epoch_obs(7L, 100.5, 0.01)), cfg_fc(), cfg_s1())
  t <- rw$table
  expect_equal(t$z_frozen, (100.5 - c(100.0, 100.5)) / sqrt(0.05^2 + 0.01^2))
  # one frozen cycle: the alias period is unknown, so the transit used is the frozen one (k = 0)
  expect_true(all(is.na(t$period_alias)))
  expect_identical(t$k_shift, c(0L, 0L))
  expect_equal(t$z, t$z_frozen)
})

test_that("6e. wrap-around: each alias is scored at its own transit nearest the epoch (epoch 4346.6 vs alias 6's next transit)", {
  src <- real_sources()
  cm <- src$components[src$components$source == "ours", , drop = FALSE]
  a6 <- cm[cm$alias == 6L, , drop = FALSE]
  a6 <- a6[order(a6$cycle), , drop = FALSE]
  p6 <- (a6$mean[nrow(a6)] - a6$mean[1]) / (a6$cycle[nrow(a6)] - a6$cycle[1])
  rw <- s110_reweight(src, list(status = "observed", obs = one_epoch_obs(903L, 4346.6)), cfg_fc(), cfg_s1())
  expect_identical(rw$status, "ok")
  t <- rw$table
  r6 <- t[t$alias == 6L, , drop = FALSE]
  expect_equal(r6$period_alias, p6)
  expect_identical(r6$k_shift, 1L)
  # the transit used is that alias's next transit: its frozen component of cycle 904, up to the period's rounding
  expect_equal(r6$t_used, a6$mean[a6$cycle == 904L], tolerance = 1e-6)
  expect_gt(abs(r6$z_frozen), 50)
  expect_lt(abs(r6$z), abs(r6$z_frozen) / 10)
  # with the wrap the top alias is 6; scored only at the cycle-903 components it would be another alias
  expect_identical(rw$top_alias, 6L)
  c903 <- cm[cm$cycle == 903L, , drop = FALSE]
  lw <- log(c903$weight) + stats::dnorm(4346.6, c903$mean, sqrt(c903$sd^2 + 0.002^2), log = TRUE)
  expect_false(c903$alias[which.max(lw)] == 6L)
  expect_equal(sum(t$weight_posterior), 1)
})

test_that("6f. the reweight is repeated at sigma_obs times the frozen scale s, labelled unjudged; the top alias is factor 1's", {
  src <- real_sources()
  rw <- s110_reweight(src, list(status = "observed", obs = one_epoch_obs(903L, 4346.6)), cfg_fc(), cfg_s1())
  s <- unique(src$forecasts$scale_s[src$forecasts$source == "ours" & src$forecasts$cycle == 903L])
  expect_true(all(rw$table$sigma_obs_factor == 1))
  expect_true(all(rw$table$judged))
  sens <- rw$sensitivity
  expect_identical(nrow(sens), nrow(rw$table))
  expect_true(all(sens$sigma_obs_factor == s))
  expect_false(any(sens$judged))
  expect_equal(sum(sens$weight_posterior), 1)
  d <- withr::local_tempdir()
  ob <- list(status = "observed", reason = NA_character_, obs = one_epoch_obs(903L, 4346.6))
  paths <- s110_write_tables(list(scored = s110_score(src, ob, real_period(), cfg_fc()), observed = ob, reweight = rw,
                                  sensitivity = s110_sensitivity(src, ob, real_period(), cfg_fc())), d, cfg_s1())
  back <- utils::read.csv(paths[grepl("_reweight\\.csv$", paths)], stringsAsFactors = FALSE)
  expect_setequal(unique(back$sigma_obs_factor), c(1, s))
  expect_identical(sum(back$top), 1L)
  expect_true(back$sigma_obs_factor[back$top] == 1)
})

test_that("6g. the alias period is read from the steps between the frozen cycles; the steps of the amended file are equal (N1)", {
  src <- real_sources()
  ours <- src$components[src$components$source == "ours", , drop = FALSE]
  chk <- s110_alias_period_check(ours, cfg_s1()$s110_alias_step_tol)
  expect_true(chk$ok)
  expect_identical(nrow(chk$table), length(unique(ours$alias)))
  # computed here from the file by consecutive differences, not by the function's formula
  for (a in unique(ours$alias)) {
    x <- ours[ours$alias == a, , drop = FALSE]
    x <- x[order(x$cycle), , drop = FALSE]
    steps <- diff(x$mean) / diff(x$cycle)
    expect_lt(max(abs(steps - steps[1])), cfg_s1()$s110_alias_step_tol, label = paste("alias", a))
    expect_equal(chk$table$period[chk$table$alias == a], steps[1], tolerance = cfg_s1()$s110_alias_step_tol)
  }
  # the tolerance is tight enough to see a 10-minute shift of one cycle of one alias
  expect_gt(10 / 1440 / diff(range(ours$cycle)), cfg_s1()$s110_alias_step_tol)
})

test_that("6h. an alias whose per-cycle step changes across the frozen cycles makes the reweight INDETERMINATE, not a wrong period (N1)", {
  src <- real_sources()
  bad <- src
  i <- which(bad$components$source == "ours" & bad$components$alias == 3L & bad$components$cycle == 907L)
  expect_length(i, 1L)
  bad$components$mean[i] <- bad$components$mean[i] + 10 / 1440 # one cycle of one alias shifted by 10 minutes
  # first-to-last cycles alone (the old reading) would not see it: the first and last means are untouched
  ours <- bad$components[bad$components$source == "ours" & bad$components$alias == 3L, , drop = FALSE]
  ours <- ours[order(ours$cycle), , drop = FALSE]
  expect_true(is.finite((ours$mean[nrow(ours)] - ours$mean[1]) / (ours$cycle[nrow(ours)] - ours$cycle[1])))
  chk <- s110_alias_period_check(bad$components[bad$components$source == "ours", , drop = FALSE], cfg_s1()$s110_alias_step_tol)
  expect_false(chk$ok)
  expect_match(chk$reason, "alias 3")
  rw <- s110_reweight(bad, list(status = "observed", obs = one_epoch_obs(903L, 4346.6)), cfg_fc(), cfg_s1())
  expect_identical(rw$status, "INDETERMINATE")
  expect_match(rw$reason, "step")
  # the unchanged amended file is not refused
  expect_identical(s110_reweight(src, list(status = "observed", obs = one_epoch_obs(903L, 4346.6)), cfg_fc(), cfg_s1())$status, "ok")
})

test_that("6i. an alias with two or more cycles and a step that cannot be computed (an NA middle mean, a duplicated cycle) is INDETERMINATE, not ok (S6)", {
  src <- real_sources()
  ours_of <- function(comp) comp[comp$source == "ours", , drop = FALSE]
  tol <- cfg_s1()$s110_alias_step_tol
  # an NA mean in a middle cycle: the first and last means are finite, so the old reading saw nothing wrong
  na_mid <- src
  i <- which(na_mid$components$source == "ours" & na_mid$components$alias == 3L & na_mid$components$cycle == 907L)
  expect_length(i, 1L)
  na_mid$components$mean[i] <- NA_real_
  chk <- s110_alias_period_check(ours_of(na_mid$components), tol)
  expect_false(chk$ok)
  expect_match(chk$reason, "alias 3")
  expect_match(chk$reason, "cannot be computed")
  rw <- s110_reweight(na_mid, list(status = "observed", obs = one_epoch_obs(903L, 4346.6)), cfg_fc(), cfg_s1())
  expect_identical(rw$status, "INDETERMINATE")
  # a cycle listed twice for one alias: a step with a zero cycle difference
  dup <- src
  dup$components <- rbind(dup$components, dup$components[i, , drop = FALSE])
  chk2 <- s110_alias_period_check(ours_of(dup$components), tol)
  expect_false(chk2$ok)
  expect_match(chk2$reason, "alias 3")
  expect_identical(s110_reweight(dup, list(status = "observed", obs = one_epoch_obs(903L, 4346.6)), cfg_fc(), cfg_s1())$status,
                   "INDETERMINATE")
  # one frozen cycle only: no step to compare, still ok (the period is NA and the shift is 0), as before
  one <- ours_of(src$components)
  one <- one[one$cycle == one$cycle[1], , drop = FALSE]
  chk3 <- s110_alias_period_check(one, tol)
  expect_true(chk3$ok)
  expect_true(all(is.na(chk3$table$period)))
})

test_that("6c. the sigma_obs sensitivity rescores the epoch at factor 1 and at the frozen scale s, labelled unjudged", {
  src <- real_sources()
  t <- src$forecasts$median[src$forecasts$source == "ours" & src$forecasts$cycle == 903L]
  s <- s110_sensitivity(src, list(status = "observed", obs = one_epoch_obs(903L, t)), real_period(), cfg_fc())
  frozen_s <- unique(src$forecasts$scale_s[src$forecasts$source == "ours"])
  expect_setequal(unique(s$sigma_obs_factor), c(1, frozen_s))
  expect_true(all(s$label == "unjudged"))
  expect_setequal(unique(s$source), c("ours", "ours_naive", "prereg", "exofop"))
  # the sensitivity rows carry the exact log score of record too, the direct one as the check
  expect_true(all(is.finite(s$log_score)))
  expect_true("log_score_direct_check" %in% names(s))
  # row by row (N2): each sensitivity row's log score is the exact value for its own source, cycle and sigma_obs
  o <- one_epoch_obs(903L, t)
  for (i in seq_len(nrow(s))) {
    cm <- src$components[src$components$source == s$source[i] & src$components$cycle == s$cycle[i], , drop = FALSE]
    expect_gt(nrow(cm), 0L)
    expect_equal(s$log_score[i], s110_logscore_exact(o$t_obs, o$sigma_obs * s$sigma_obs_factor[i], cm),
                 info = paste(s$source[i], s$sigma_obs_factor[i]))
  }
})

# ---- 7. the post hoc B scoring ------------------------------------------------------------------------------------------

test_that("7. the post hoc B scoring refuses with its switch off, and with the switch on but no plan 0032 step-3 result", {
  d <- withr::local_tempdir()
  f <- file.path(d, CONFIG$s110_b110_result_file)
  expect_false(isTRUE(CONFIG$s110_b_posthoc_score)) # the committed value
  expect_error(s110_b_posthoc_check(cfg_s1(s110_b_posthoc_score = FALSE), f), "switched off")
  writeLines("x", f)
  expect_error(s110_b_posthoc_check(cfg_s1(s110_b_posthoc_score = FALSE), f), "switched off")
  unlink(f)
  expect_error(s110_b_posthoc_check(cfg_s1(s110_b_posthoc_score = TRUE), f), "step 3")
  writeLines("x", f)
  expect_true(s110_b_posthoc_check(cfg_s1(s110_b_posthoc_score = TRUE), f))
})

test_that("7b. the result file name is the one plan 0032 step 3 writes (_targets.R, b110_result_path)", {
  man <- withr::with_dir(project_root, targets::tar_manifest(fields = c("name", "command")))
  cmd <- man$command[man$name == "b110_result_path"]
  expect_match(cmd, CONFIG$s110_b110_result_file, fixed = TRUE)
})

test_that("7c. every post hoc B score row is labelled post hoc, matched to the plan 0036 transit number", {
  cfg_p <- stage_cfg(CONFIG, CONFIG_STAGES$b_posthoc)
  cfg_b <- stage_cfg(CONFIG, CONFIG_STAGES$signal_b)
  ph <- list(
    forecasts = tibble::tibble(example = cfg_p$b_posthoc_example, star = 1, signal = "B", source = c("exofop", "exofop", "prereg"),
                               sector = 110L, cycle = c(28L, 29L, 31L), median = c(200, 211.13, 200.001),
                               lo68 = c(199.99, 211.12, 199.99), hi68 = c(200.01, 211.14, 200.01),
                               lo95 = c(199.98, 211.11, 199.98), hi95 = c(200.02, 211.15, 200.02), scale_s = NA_real_,
                               n_alias = 1L, transit = c(1L, 2L, 1L), label = cfg_p$b_posthoc_label),
    components = tibble::tibble(source = c("exofop", "exofop", "prereg"), cycle = c(28L, 29L, 31L), alias = 1L, weight = 1,
                                mean = c(200, 211.13, 200.001), sd = 0.005, transit = c(1L, 2L, 1L), label = cfg_p$b_posthoc_label)
  )
  timed <- list(status = "timed", reason = NA_character_,
                times = tibble::tibble(variant = "real", sector = 110L, k = 0:1, centre = c(200, 211.13), status = "timed",
                                       mid = c(200.004, 211.2), sigma_d = 0.004),
                epoch = tibble::tibble(sector = 110L, status = "no_dip", k_ref = NA_integer_, centre = NA_real_, mid = NA_real_,
                                       sigma_d = NA_real_))
  sc <- s110_bph_score(timed, ph, cfg_fc(), cfg_b, cfg_p)
  expect_true(nrow(sc$scores) >= 3L)
  expect_true(all(sc$scores$label == cfg_p$b_posthoc_label))
  expect_true(all(sc$scores$example == cfg_p$b_posthoc_example))
  expect_setequal(sc$scores$transit[sc$scores$source == "prereg"], 1L)
  expect_setequal(sc$scores$transit[sc$scores$source == "exofop"], c(1L, 2L))
  expect_true(all(is.finite(sc$scores$log_score)))
  expect_true("log_score_direct_check" %in% names(sc$scores))
  # row by row (N2): each post hoc B row's log score is the exact value for its own source, transit and observation
  for (i in seq_len(nrow(sc$scores))) {
    r <- sc$scores[i, , drop = FALSE]
    cm <- ph$components[ph$components$source == r$source & ph$components$transit == r$transit, , drop = FALSE]
    expect_gt(nrow(cm), 0L)
    expect_equal(r$log_score, s110_logscore_exact(timed$times$mid[r$transit], timed$times$sigma_d[r$transit], cm),
                 info = paste(r$source, r$transit))
  }
})

test_that("7d. a post hoc B light curve with no manifest is no data with an explicit reason", {
  r <- s110_bph_time(TRUE, list(cadences = NULL), NULL, NULL, 0.01, NULL, NULL, NULL, NULL, list(forecast_s110_sector = 110L))
  expect_identical(r$status, "no_data")
  expect_length(r$reason, 1L)
  expect_match(r$reason, "no manifest")
  r2 <- s110_bph_time(TRUE, list(manifest = list(status = "download_failed")), NULL, NULL, 0.01, NULL, NULL, NULL, NULL,
                      list(forecast_s110_sector = 110L))
  expect_match(r2$reason, "download_failed")
})

# ---- 8. the graph: Sector 110 of A stays out of timing_prepared; nothing at B's period is downstream of it ---------------

targets_graph <- function() {
  net <- withr::with_dir(project_root, targets::tar_network(targets_only = TRUE, outdated = FALSE))
  net$edges
}
walk_graph <- function(ed, nodes, dir = c("up", "down")) {
  dir <- match.arg(dir)
  seen <- character()
  todo <- nodes
  while (length(todo) > 0) {
    nxt <- if (dir == "up") ed$from[ed$to %in% todo] else ed$to[ed$from %in% todo]
    nxt <- setdiff(nxt, seen)
    seen <- c(seen, nxt)
    todo <- nxt
  }
  seen
}
s110_a_targets <- function(names) {
  a <- grep("^(out_)?s110_", names, value = TRUE)
  a[!grepl("^(out_)?s110_bph", a)]
}

test_that("8. no B-period target is downstream of a Sector 110 target of A", {
  skip_if_not_installed("targets")
  ed <- targets_graph()
  nodes <- unique(c(ed$from, ed$to))
  a <- s110_a_targets(nodes)
  expect_true(all(c("s110_lc", "s110_timed", "s110_observed", "s110_scored") %in% a))
  down <- walk_graph(ed, a, "down")
  bper <- "^(signal_b_|bph_|(out_)?b110_|(out_)?s110_bph)"
  expect_identical(grep(bper, down, value = TRUE), character(0))
  # the post hoc B targets exist, and they do not read the Sector 110 targets of A
  expect_true(all(c("s110_bph_gate", "s110_bph_timed", "s110_bph_scored") %in% nodes))
  expect_identical(intersect(a, walk_graph(ed, "s110_bph_scored", "up")), character(0))
  expect_true("b110_b_lc" %in% walk_graph(ed, "s110_bph_timed", "up"))
})

# the command of a tar_target(<name>, <command>) call in R source text, deparsed; NULL when absent
find_command <- function(exprs, name) {
  hit <- NULL
  walk <- function(e) {
    if (!is.null(hit) || !is.call(e)) return(invisible())
    if (identical(e[[1]], as.name("tar_target")) && length(e) >= 3L && identical(e[[2]], as.name(name))) {
      hit <<- paste(deparse(e[[3]], width.cutoff = 500L), collapse = " ")
      return(invisible())
    }
    for (i in seq_along(e)) if (is.call(e[[i]])) walk(e[[i]]) # empty arguments (x[1, ]) are not calls
  }
  for (e in exprs) walk(e)
  hit
}

test_that("8b. timing_prepared and other_plan read no Sector 110 target, and their commands equal origin/main's", {
  skip_if_not_installed("targets")
  ed <- targets_graph()
  for (t in c("timing_prepared", "other_plan", "forecast_fit_all")) {
    expect_identical(grep("^(out_)?s110_", walk_graph(ed, t, "up"), value = TRUE), character(0), info = t)
  }
  here <- parse(file.path(project_root, "_targets.R"))
  expect_false(is.null(find_command(here, "timing_prepared")))
  skip_if(!nzchar(Sys.which("git")), "no git")
  main_txt <- suppressWarnings(system2("git", c("-C", shQuote(project_root), "show", "origin/main:_targets.R"), stdout = TRUE,
                                       stderr = FALSE))
  skip_if(!is.null(attr(main_txt, "status")) || length(main_txt) == 0L, "no origin/main in this checkout")
  main <- parse(text = main_txt)
  for (t in c("timing_prepared", "other_plan")) {
    expect_identical(find_command(here, t), find_command(main, t), info = t)
  }
})

test_that("8c. the probe log is a tracked file target upstream of s110_lc, so a new row invalidates it (S6)", {
  skip_if_not_installed("targets")
  ed <- targets_graph()
  expect_true("s110_watch_file" %in% unique(c(ed$from, ed$to)))
  expect_true("s110_watch_file" %in% walk_graph(ed, "s110_lc", "up"))
  expect_true("s110_lc" %in% walk_graph(ed, "s110_watch_file", "down"))
  # it is a file target, and what it tracks is the committed log
  here <- parse(file.path(project_root, "_targets.R"))
  expect_match(find_command(here, "s110_watch_file"), "s110_watch_stem", fixed = TRUE)
  man <- withr::with_dir(project_root, targets::tar_manifest(names = "s110_watch_file", fields = c("name", "format")))
  expect_identical(man$format, "file")
  expect_true(file.exists(file.path(project_root, "plans", paste0(CONFIG$s110_watch_stem, ".csv"))))
  # s110_lc reads the log only through that target (no second path built inside its command)
  cmd <- find_command(here, "s110_lc")
  expect_match(cmd, "s110_watch_file", fixed = TRUE)
  expect_false(grepl("s110_watch_stem", cmd, fixed = TRUE))
})

# ---- 9. the database rows ------------------------------------------------------------------------------------------------

test_that("9. the database wrapper adds the Sector 110 rows, and nothing while switched off", {
  base <- list(
    forecasts = tibble::tibble(example = "s110_forward"),
    forecast_components = tibble::tibble(example = "s110_forward"),
    observations = tibble::tibble(example = character(), star = numeric(), signal = character(), kind = character(),
                                  sector = integer(), cycle = integer(), t_obs = numeric(), sigma_obs = numeric(),
                                  status = character(), t_obs_utc = character()),
    scores = tibble::tibble(example = character(), source = character(), kind = character(), sector = integer(),
                            cycle = integer(), cdf_at_obs = numeric(), log_score = numeric(), abs_error = numeric(),
                            inside_68 = logical(), inside_95 = logical(), outcome = character(), reason = character(),
                            post_hoc = logical(), cdf_at_obs_lo = numeric(), cdf_at_obs_hi = numeric()))
  off <- s110_add_tables(base, list(status = "off", scores = tibble::tibble()), list(status = "off", obs = tibble::tibble()), cfg_fc())
  expect_identical(off, base)
  src <- real_sources()
  t <- src$forecasts$median[src$forecasts$source == "ours" & src$forecasts$cycle == 903L]
  ob <- list(status = "observed", reason = NA_character_, obs = one_epoch_obs(903L, t))
  sc <- s110_score(src, ob, real_period(), cfg_fc())
  out <- s110_add_tables(base, sc, ob, cfg_fc())
  expect_identical(nrow(out$observations), 1L)
  expect_identical(out$observations$t_obs_utc, forecast_utc_text(t, cfg_fc()))
  expect_identical(nrow(out$scores), nrow(sc$scores))
  expect_true(all(out$scores$cdf_at_obs_lo == CONFIG$forecast_cdf_at_obs_lo))
  # a table column the new rows lack stops it (forecast_tables() changed without this wrapper)
  bad <- base
  bad$scores$extra <- character()
  expect_error(s110_add_tables(bad, sc, ob, cfg_fc()), "s110_add_tables")
})

test_that("9b. switched on, the tables are written to plans/s110_*.csv", {
  src <- real_sources()
  t <- src$forecasts$median[src$forecasts$source == "ours" & src$forecasts$cycle == 903L]
  ob <- list(status = "observed", reason = NA_character_, obs = one_epoch_obs(903L, t))
  d <- withr::local_tempdir()
  paths <- s110_write_tables(list(scored = s110_score(src, ob, real_period(), cfg_fc()), observed = ob,
                                  reweight = s110_reweight(src, ob, cfg_fc(), cfg_s1()),
                                  sensitivity = s110_sensitivity(src, ob, real_period(), cfg_fc())), d, cfg_s1())
  expect_setequal(basename(paths), paste0(CONFIG$s110_stem, "_", c("observations", "scores", "reweight", "sensitivity"), ".csv"))
  expect_true(all(file.exists(paths)))
})

# ---- 10. guards --------------------------------------------------------------------------------------------------------

# The protected code files (R/forecast*.R, R/fetch.R, R/bin.R, R/confirm*.R) are checked against origin/main by
# test-quiz-pages.R test 18 and test-signal-b-posthoc.R; a second copy of that diff here would be duplicative, so this test
# checks the pinned hashes instead: R/signal_b.R's (helper-protected-files.R) and each frozen file's own .sha256.
test_that("10. the switches are committed FALSE; R/signal_b.R and every frozen plans/forecast_s110* file match their pinned hash", {
  expect_false(CONFIG$s110_score)
  expect_false(CONFIG$s110_b_posthoc_score)
  expect_identical(file_sha256(file.path(project_root, "R", "signal_b.R")), SIGNAL_B_R_SHA256)
  frozen <- list.files(file.path(project_root, "plans"), pattern = "^forecast_s110.*\\.csv$", full.names = TRUE)
  expect_gte(length(frozen), 4L)
  for (f in frozen) {
    pin <- forecast_read_hash(sub("\\.csv$", ".sha256", f))
    expect_false(is.na(pin), info = basename(f))
    expect_identical(file_sha256(f), pin, info = basename(f))
  }
})

# ---- 11. the exact log score of record (plan 0037, dated note of 2026-12-03, item 1; owner decision 2026-12-03) ----------

test_that("11. the exact log score equals forecast_logscore() where that is finite, and is finite where that is -Inf", {
  cm <- tibble::tibble(weight = c(0.6, 0.4), mean = c(100, 100.3), sd = c(0.01, 0.02))
  for (x in c(100, 100.005, 100.15, 100.31, 100.4)) {
    for (so in c(0, 0.003, 0.05)) {
      ref <- forecast_logscore(x, so, cm)
      expect_true(is.finite(ref), info = paste(x, so))
      expect_equal(s110_logscore_exact(x, so, cm), ref, tolerance = 1e-12, info = paste(x, so))
      # the same value as the mixture density with each sd widened by sigma_obs (R/forecast.R:25-27)
      expect_equal(s110_logscore_exact(x, so, cm), forecast_mixture_logpdf(x, cm$mean, sqrt(cm$sd^2 + so^2), cm$weight),
                   tolerance = 1e-12)
    }
  }
  # 50 sd from the nearer component: the direct sum underflows to -Inf; the exact value is finite and correct
  one <- tibble::tibble(weight = 1, mean = 100, sd = 0.01)
  expect_identical(forecast_logscore(100.5, 0, one), -Inf)
  expect_equal(s110_logscore_exact(100.5, 0, one), -0.5 * 50^2 - log(0.01) - 0.5 * log(2 * pi), tolerance = 1e-12)
  expect_identical(forecast_logscore(99.5, 0, cm), -Inf)
  v <- s110_logscore_exact(99.5, 0, cm)
  expect_true(is.finite(v))
  # 40 sd from the second component and 50 from the first: the second dominates by far more than double precision resolves
  expect_equal(v, log(0.4) + stats::dnorm(99.5, 100.3, 0.02, log = TRUE), tolerance = 1e-12)
  # with sigma_obs added the same way
  expect_equal(s110_logscore_exact(100.5, 0.002, one), stats::dnorm(100.5, 100, sqrt(0.01^2 + 0.002^2), log = TRUE),
               tolerance = 1e-12)
  # what forecast_logscore() returns as NA stays NA
  expect_true(is.na(s110_logscore_exact(NA_real_, 0, cm)))
  expect_true(is.na(s110_logscore_exact(100, NA_real_, cm)))
  expect_true(is.na(s110_logscore_exact(100, 0, cm[0, ])))
})

test_that("11b. every Sector 110 score row: log_score is the exact value, log_score_direct_check the direct one", {
  src <- real_sources()
  for (cy in c(903L, 907L)) {
    t <- src$forecasts$median[src$forecasts$source == "ours" & src$forecasts$cycle == cy]
    obs <- one_epoch_obs(cy, t + 0.3)
    sc <- s110_score(src, list(status = "observed", reason = NA_character_, obs = obs), real_period(), cfg_fc())$scores
    direct <- forecast_score_all(src$forecasts, src$components, obs, cfg_fc(), real_period())
    expect_identical(sc$log_score_direct_check, direct$log_score)
    for (i in seq_len(nrow(sc))) {
      cm <- src$components[src$components$source == sc$source[i] & src$components$cycle == sc$cycle[i], , drop = FALSE]
      expect_equal(sc$log_score[i], s110_logscore_exact(obs$t_obs, obs$sigma_obs, cm), info = sc$source[i])
    }
    # the rest of the row is forecast_score_all()'s, unchanged
    expect_identical(sc[, setdiff(names(direct), "log_score")], direct[, setdiff(names(direct), "log_score")])
  }
})
