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
  # a sharp forecast on the other cycle count: the unchanged log score underflows to -Inf (the prereg time is more than 100 of
  # its sd from ours' median) -- recorded, not hidden: the per-source comparison must say so (plan 0037 dated note)
  expect_identical(sc$scores$log_score[sc$scores$source == "prereg"], -Inf)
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

test_that("3d. the switch: s110_fetch() fetches nothing while s110_score is FALSE, and fetches Sector 110 QLP when TRUE", {
  calls <- 0L
  fake <- function(tic, sector, cfg) {
    calls <<- calls + 1L
    list(manifest = list(status = "ok", sector = sector), cadences = NULL)
  }
  off <- s110_fetch(4206066, cfg_s1(s110_score = FALSE), stage_cfg(CONFIG, CONFIG_STAGES$fetch), cfg_fc(), fetch_fn = fake)
  expect_identical(off$status, "off")
  expect_identical(calls, 0L)
  expect_false(isTRUE(CONFIG$s110_score)) # the committed value
  on <- s110_fetch(4206066, cfg_s1(s110_score = TRUE), stage_cfg(CONFIG, CONFIG_STAGES$fetch), cfg_fc(), fetch_fn = fake)
  expect_identical(calls, 1L)
  expect_identical(on$item$manifest$sector, as.integer(CONFIG$forecast_s110_sector))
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
  rw <- s110_reweight(synthetic_src(), list(status = "observed", obs = one_epoch_obs(7L, 100.5, 0.01)), cfg_fc())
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
  rw1 <- s110_reweight(synthetic_src(), list(status = "observed", obs = one_epoch_obs(7L, 100.0, 0.01)), cfg_fc())
  expect_identical(rw1$top_alias, 1L)
  # when the pre-registered time is nearest alias 1, it is "ours and theirs"
  rw2 <- s110_reweight(synthetic_src(prereg_time = 100.02), list(status = "observed", obs = one_epoch_obs(7L, 100.0, 0.01)), cfg_fc())
  expect_identical(rw2$table$label, c("ours and theirs", "another"))
})

test_that("6b. no sector epoch, or no frozen components for its cycle, is INDETERMINATE", {
  o <- one_epoch_obs(7L, NA_real_)
  expect_identical(s110_reweight(synthetic_src(), list(status = "observed", obs = o), cfg_fc())$status, "INDETERMINATE")
  expect_identical(s110_reweight(synthetic_src(), list(status = "observed", obs = one_epoch_obs(8L, 100)), cfg_fc())$status,
                   "INDETERMINATE")
  expect_identical(s110_reweight(synthetic_src(), list(status = "off", obs = tibble::tibble()), cfg_fc())$status, "off")
})

test_that("6c. the sigma_obs sensitivity rescores the epoch at factor 1 and at the frozen scale s, labelled unjudged", {
  src <- real_sources()
  t <- src$forecasts$median[src$forecasts$source == "ours" & src$forecasts$cycle == 903L]
  s <- s110_sensitivity(src, list(status = "observed", obs = one_epoch_obs(903L, t)), real_period(), cfg_fc())
  frozen_s <- unique(src$forecasts$scale_s[src$forecasts$source == "ours"])
  expect_setequal(unique(s$sigma_obs_factor), c(1, frozen_s))
  expect_true(all(s$label == "unjudged"))
  expect_setequal(unique(s$source), c("ours", "ours_naive", "prereg", "exofop"))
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
  skip_if_not(file.exists(file.path(project_root, "_targets.R")))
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
  skip_if_not(file.exists(file.path(project_root, "_targets.R")))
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
  skip_if_not(file.exists(file.path(project_root, "_targets.R")))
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
                                  reweight = s110_reweight(src, ob, cfg_fc()),
                                  sensitivity = s110_sensitivity(src, ob, real_period(), cfg_fc())), d, cfg_s1())
  expect_setequal(basename(paths), paste0(CONFIG$s110_stem, "_", c("observations", "scores", "reweight", "sensitivity"), ".csv"))
  expect_true(all(file.exists(paths)))
})

# ---- 10. guards --------------------------------------------------------------------------------------------------------

test_that("10. the switches are committed FALSE, and the protected files are unchanged against origin/main", {
  expect_false(CONFIG$s110_score)
  expect_false(CONFIG$s110_b_posthoc_score)
  expect_identical(file_sha256(file.path(project_root, "R", "signal_b.R")), SIGNAL_B_R_SHA256)
  skip_if(!nzchar(Sys.which("git")), "no git")
  has_main <- system2("git", c("-C", shQuote(project_root), "rev-parse", "--verify", "--quiet", "origin/main"), stdout = FALSE,
                      stderr = FALSE) == 0L
  skip_if(!has_main, "no origin/main in this checkout")
  protected <- c("R/fetch.R", "R/bin.R", "R/confirm.R", "R/confirm_fresh.R", "R/signal_b.R")
  d <- system2("git", c("-C", shQuote(project_root), "diff", "--no-ext-diff", "--name-only", "origin/main", "--", protected,
                        "'R/forecast*.R'", "'plans/forecast_s110*'"), stdout = TRUE)
  expect_identical(d, character(0))
})
