testthat::local_edition(3)

# plans/0033-faq-page.md tests 4 to 7: the held-data statistics, the cadence, the time systems, and the sector checks.

test_that("4. light-curve statistics on a fixture with known counts: quartiles, spans, total, the star count", {
  cfg <- faq_fix_cfg()
  held <- faq_held_stats(faq_held_tables(faq_fix_cadences(), 98L), cfg$search$seg_gap_days, cfg$faq$faq_spread_probs, cfg$faq$faq_quantile_type)
  expect_identical(sort(held$per_star$tic_id), c(11, 22, 33))
  expect_identical(held$per_star$n_points[order(held$per_star$tic_id)], c(10L, 20L, 5L))
  lc <- faq_lc_stats(held, cfg$faq)
  p <- lc$points
  expect_identical(p$stars, 3L) # a dropped star changes this
  expect_identical(p$total, 35L)
  expect_equal(unlist(p[1, c("min", "q1", "median", "q3", "max")], use.names = FALSE), c(5, 7.5, 10, 15, 20))
  step <- 30 / 1440
  expect_equal(lc$spans$min, 4 * step)
  expect_equal(lc$spans$max, 9 * step + 0.66 + 9 * step)
  expect_equal(lc$spans$median, 9 * step)
  # the median, not the mean: stars of flux (1,...,1,10), (2,...), (1, 2, 3, 4, 100) have medians 1, 2, 3 (means 1.9, 2, 22)
  expect_equal(sort(held$per_star$flux_median), c(1, 2, 3))
  expect_equal(lc$brightness$flux_median_max_dev, 2)
  expect_equal(lc$brightness$tic_spread_hi, 33) # the star whose flux spreads most
  expect_equal(lc$brightness$flux_err_ppm, stats::median(faq_fix_cadences()$flux_err) * cfg$faq$faq_scales[["ppm"]])
})

test_that("4. the planted 0.66-day gap is found with its start and end by the configured threshold; an ordinary step is not flagged", {
  cfg <- faq_fix_cfg()
  step <- 30 / 1440
  g <- faq_held_stats(faq_held_tables(faq_fix_cadences(), 98L), cfg$search$seg_gap_days, cfg$faq$faq_spread_probs, cfg$faq$faq_quantile_type)$gaps
  expect_identical(nrow(g), 1L)
  expect_equal(g$start, 100 + 9 * step)
  expect_equal(g$end, 100 + 9 * step + 0.66)
  expect_equal(g$length_d, 0.66)
  # the threshold is the argument, not a typed value: a tighter one flags a 0.3-day gap the configured one does not
  small <- data.frame(tic_id = 1, time = c(1, 1 + step, 1.3 + step, 1.3 + 2 * step), flux = 1, flux_err = 0.001, quality = 0L)
  at <- function(gap) nrow(faq_held_stats(faq_held_tables(small, 98L), gap, cfg$faq$faq_spread_probs, cfg$faq$faq_quantile_type)$gaps)
  expect_identical(at(cfg$search$seg_gap_days), 0L)
  expect_identical(at(0.1), 1L)
})

test_that("4. the quality values and the columns of the held table are reported as found", {
  cfg <- faq_fix_cfg()
  cad <- faq_fix_cadences()
  cad$quality[1] <- 8L
  held <- faq_held_stats(faq_held_tables(cad, 98L), cfg$search$seg_gap_days, cfg$faq$faq_spread_probs, cfg$faq$faq_quantile_type)
  expect_identical(held$quality$quality, c("0", "8"))
  expect_identical(held$quality$n, c(34, 1))
  expect_identical(held$columns$column, c("tic_id", "time", "flux", "flux_err", "quality"))
})

test_that("5. the cadence is the median step to the nearest second: a step just under 200 s reports 200", {
  cfg <- faq_fix_cfg()
  step <- 199.99999 / 86400
  cad <- data.frame(tic_id = rep(c(1, 2), each = 21), time = rep(100 + (0:20) * step, 2), flux = 1, flux_err = 0.001, quality = 0L)
  held <- faq_held_stats(faq_held_tables(cad, 98L), cfg$search$seg_gap_days, cfg$faq$faq_spread_probs, cfg$faq$faq_quantile_type)
  cd <- faq_cadence_table(held, faq_fix_other_sectors(), cfg$other$other_years_provenance)
  expect_identical(cd$status, "ok")
  expect_identical(cd$table$held_step_s[cd$table$sector == 98L], 200) # not 199.99999
  expect_identical(cd$table$mast_exptime_s, c(1800, 600, 200)) # the product's exposure of Sectors 6, 32 and 98
  expect_identical(cd$table$agrees[cd$table$sector == 98L], "yes")
  expect_true(is.na(cd$table$held_step_s[cd$table$sector == 6L])) # no held series: nothing inferred
  expect_identical(cd$table$stars_measured[cd$table$sector == 98L], 2L)
  # MAST not reached is INDETERMINATE for its half, and the held half is still reported
  down <- faq_cadence_table(held, list(status = "bad_reply", message = "status ERROR", sectors = NULL), cfg$other$other_years_provenance)
  expect_identical(down$status, "INDETERMINATE")
  expect_identical(down$table$held_step_s, 200)
})

test_that("6. the BTJD offset is the config's, and the calendar date of the offset is computed from it", {
  cfg <- faq_fix_cfg()
  sectors <- faq_sectors_from(faq_fix_orbit_times())
  ts <- faq_time_system_table(cfg$forecast, sectors)
  expect_identical(ts$offset, cfg$forecast$forecast_btjd_offset)
  expect_identical(ts$offset_date, as.Date("2014-12-08")) # JD 2457000.0 is noon of that day
  expect_identical(ts$first_sector_start, as.Date("2018-01-01"))
  expect_identical(ts$years_before, 3L)
  shifted <- cfg$forecast
  shifted$forecast_btjd_offset <- cfg$forecast$forecast_btjd_offset + 0.5 # midnight of the next day
  expect_identical(faq_time_system_table(shifted, sectors)$offset_date, as.Date("2014-12-09"))
})

test_that("6. a UTC instant converts to BTJD through the epoch's Julian date and the TDB shift", {
  cfg <- faq_fix_cfg()$forecast
  j2000 <- as.POSIXct("2000-01-01 12:00:00", tz = "UTC") # Julian date 2451545.0 by definition of the Julian day
  want <- 2451545 + cfg$forecast_tdb_minus_utc_s / 86400 - cfg$forecast_btjd_offset
  got <- faq_utc_to_btjd(j2000, cfg$forecast_unix_epoch_jd, cfg$forecast_tdb_minus_utc_s, cfg$forecast_btjd_offset)
  expect_equal(got, want, tolerance = 1e-9)
  without <- faq_utc_to_btjd(j2000, cfg$forecast_unix_epoch_jd, 0, cfg$forecast_btjd_offset)
  expect_gt(abs(got - without), 0.0007) # the shift is about 0.0008 d: a tolerance of 0.0001 d would see it
})

test_that("6. the tolerance is at least the size of the UTC to TDB bookkeeping and below one day (it cannot pass everything)", {
  tol <- CONFIG$faq_btjd_tolerance_d
  expect_gte(tol, 0.006)
  expect_lt(tol, 1)
})

test_that("F18. the year of an MJD through the config's Julian dates equals R/other_years.R mjd_year()", {
  cfg <- faq_fix_cfg()
  x <- c(58468.25, 59174.5, 60988.5, 40587, 58848.5, 58849, 51544)
  via_config <- faq_mjd_year(x, cfg$faq$faq_mjd_jd_offset, cfg$forecast$forecast_unix_epoch_jd)
  expect_identical(via_config, mjd_year(x))
  # the two homes agree: the Julian date of the Unix epoch minus the Julian date of MJD zero is the typed Unix epoch in MJD
  expect_equal(cfg$forecast$forecast_unix_epoch_jd - cfg$faq$faq_mjd_jd_offset, 40587)
  # the check can fail: a Julian date of MJD zero one day off changes the year of the last second of 2019
  expect_false(identical(faq_mjd_year(58848.5, cfg$faq$faq_mjd_jd_offset + 1, cfg$forecast$forecast_unix_epoch_jd), mjd_year(58848.5)))
})

# ---- 7. the span and the sector checks ----------------------------------------------------------------------------------------
check_fixture <- function(first_late = 4.86, last = NA_real_, gap = 0.66, lines = faq_fix_orbit_lines(), os = faq_fix_other_sectors(),
                          cfg_forecast = faq_fix_cfg()$forecast) {
  cfg <- faq_fix_cfg()
  ot <- faq_fix_orbit_times(lines, cfg_forecast)
  sectors <- faq_sectors_from(ot)
  s0 <- min(ot$orbits$start_btjd[ot$orbits$sector == 1])
  cad <- faq_fix_window_cadences(s0 + first_late, if (is.na(last)) s0 + 26 else s0 + last, gap = gap)
  held <- faq_held_stats(faq_held_tables(cad, 1L), cfg$search$seg_gap_days, cfg$faq$faq_spread_probs, cfg$faq$faq_quantile_type)
  list(ot = ot, sectors = sectors, held = held, s0 = s0,
       out = faq_sector_checks(ot, sectors, held, os, "QLP", cfg_forecast, cfg$faq))
}
result_of <- function(x, i) x$out$checks$result[i]

test_that("7. a held sector that starts late is reported as late start, early end and gaps, never one merged shortfall", {
  fx <- check_fixture()
  a <- fx$out$accounting
  expect_equal(a$table_length_d, 26)
  expect_equal(a$late_start_d, 4.86, tolerance = 1e-9) # not 5.5: the 0.66-day gap is its own quantity
  expect_equal(a$gaps_n, 1L)
  expect_equal(a$gaps_total_d, 0.66, tolerance = 1e-9)
  expect_gte(a$early_end_d, 0)
  expect_equal(a$data_span_d + a$late_start_d + a$early_end_d, a$table_length_d, tolerance = 1e-9)
  expect_identical(fx$out$checks$result[c(1, 4)], c("PASS", "PASS"))
  expect_match(fx$out$checks$detail[4], "late start 4.860", fixed = TRUE)
  expect_match(fx$out$checks$detail[4], "1 internal gap over", fixed = TRUE)
})

test_that("7. data longer than the table's sector is FAIL with both numbers; data outside the window is FAIL", {
  fx <- check_fixture(first_late = 0, last = 30)
  expect_identical(result_of(fx, 4), "FAIL")
  expect_match(fx$out$checks$detail[4], "of 26.000", fixed = TRUE)
  expect_identical(result_of(fx, 1), "FAIL")
  before <- check_fixture(first_late = -2, last = 20) # starts before the window opens
  expect_identical(result_of(before, 1), "FAIL")
  expect_gte(CONFIG$faq_btjd_tolerance_d, 0.006) # the margin the window test allows
})

test_that("7. the sector numbering check fails on two swapped sectors; MAST not reached is INDETERMINATE; a wrong MAST start is FAIL", {
  expect_identical(result_of(check_fixture(), 3), "PASS")
  expect_identical(result_of(check_fixture(lines = faq_fix_orbit_lines(swap = TRUE)), 3), "FAIL")
  gapped <- faq_fix_orbit_lines()
  gapped[grep("^2,12,", gapped)] <- "2,13,2018-02-15 00:00:00,2018-02-28 00:00:00" # an orbit number that does not rise by one
  expect_identical(result_of(check_fixture(lines = gapped), 3), "FAIL")
  down <- list(status = "bad_reply", message = "status ERROR", sectors = NULL)
  expect_identical(result_of(check_fixture(os = down), 2), "INDETERMINATE")
  expect_match(check_fixture(os = down)$out$checks$detail[2], "MAST was not reached")
  # the table's start is no later than MAST's: here MAST's start is the table's start plus half a day (PASS), or minus three days (FAIL)
  ot <- faq_fix_orbit_times()
  s1 <- min(ot$orbits$start_btjd[ot$orbits$sector == 1])
  cfg <- faq_fix_cfg()
  mjd_for <- function(btjd) btjd - cfg$faq$faq_mjd_jd_offset + cfg$forecast$forecast_btjd_offset
  mk <- function(btjd) list(status = "ok", message = NA, sectors = data.frame(tic_id = 1, sector = 1L, provenance = "QLP", exptime_s = 1800, t_min_mjd = mjd_for(btjd)))
  expect_identical(result_of(check_fixture(os = mk(s1 + 0.5)), 2), "PASS")
  expect_identical(result_of(check_fixture(os = mk(s1 - 3)), 2), "FAIL")
  expect_identical(result_of(check_fixture(os = mk(s1 + CONFIG$faq_btjd_tolerance_d / 2)), 2), "PASS") # inside the tolerance
})

test_that("7. check 5: a config window that contains the table's passes with both differences; a table window starting before it fails; none is INDETERMINATE", {
  win <- function(s, e, sector = 2L) {
    f <- faq_fix_cfg()$forecast
    f$forecast_s110_sector <- sector
    f$forecast_s110_start_utc <- s
    f$forecast_s110_end_utc <- e
    f
  }
  ok <- check_fixture(cfg_forecast = win("2018-01-31 00:00:00", "2018-03-29 12:00:00"))
  expect_identical(result_of(ok, 5), "PASS")
  expect_match(ok$out$checks$detail[5], "starts 1.000 days after and ends 1.500 days before", fixed = TRUE)
  early <- check_fixture(cfg_forecast = win("2018-02-02 00:00:00", "2018-03-29 00:00:00")) # the table opens a day before the config's window
  expect_identical(result_of(early, 5), "FAIL")
  expect_identical(result_of(check_fixture(cfg_forecast = win("2018-01-31 00:00:00", "2018-03-29 00:00:00", sector = 110L)), 5), "INDETERMINATE")
})

test_that("7. an INDETERMINATE orbit table makes every check INDETERMINATE with the reason, never PASS", {
  cfg <- faq_fix_cfg()
  bad <- faq_fix_orbit_times("not a table")
  held <- faq_held_stats(faq_held_tables(faq_fix_cadences(), 98L), cfg$search$seg_gap_days, cfg$faq$faq_spread_probs, cfg$faq$faq_quantile_type)
  out <- faq_sector_checks(bad, NULL, held, faq_fix_other_sectors(), "QLP", cfg$forecast, cfg$faq)
  expect_identical(unique(out$checks$result), "INDETERMINATE")
  expect_identical(nrow(out$checks), 5L)
  expect_match(out$checks$detail[1], "INDETERMINATE")
})
