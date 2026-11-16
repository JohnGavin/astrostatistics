# Fixtures of the FAQ page tests (plans/0033-faq-page.md). Small committed-by-construction tables: the layout of the sector
# table of MIT (a sector of two orbits that are each split in two at the downlink, a sector of four orbits, a future sector),
# held cadences with known counts, steps and one planted gap, and the MAST reply. A fixture with a planted fault is a copy
# with one change. The user name in the table's comment line is made up; it must not be found anywhere after parsing.

FAQ_FIX_USER <- "zelda_madeup_user"

faq_fix_orbit_lines <- function(created = "2018-03-29", user = FAQ_FIX_USER, extra = character(), swap = FALSE) {
  s1 <- c("1,9,2018-01-01 00:00:00,2018-01-07 00:00:00", "1,9,2018-01-07 05:00:00,2018-01-13 00:00:00",
          "1,10,2018-01-14 00:00:00,2018-01-20 00:00:00", "1,10,2018-01-20 05:00:00,2018-01-27 00:00:00")
  s2 <- c("2,11,2018-02-01 00:00:00,2018-02-14 00:00:00", "2,12,2018-02-15 00:00:00,2018-02-28 00:00:00",
          "2,13,2018-03-01 00:00:00,2018-03-14 00:00:00", "2,14,2018-03-15 00:00:00,2018-03-28 00:00:00")
  if (swap) { # the same times under swapped sector numbers
    s1 <- sub("^1,", "2,", s1)
    s2 <- sub("^2,", "1,", s2)
  }
  c("Sector,Orbit,Start of Orbit,End of Orbit", s1, s2,
    "3,15,2018-06-01 00:00:00,2018-06-14 00:00:00", "3,16,2018-06-15 00:00:00,2018-06-28 00:00:00", extra,
    sprintf("# Created %s by %s", created, user))
}

faq_fix_cfg <- function() {
  list(faq = stage_cfg(CONFIG, CONFIG_STAGES$faq), forecast = stage_cfg(CONFIG, CONFIG_STAGES$forecast),
       search = stage_cfg(CONFIG, CONFIG_STAGES$search), other = stage_cfg(CONFIG, CONFIG_STAGES$other_years))
}

faq_fix_orbit_times <- function(lines = faq_fix_orbit_lines(), cfg_forecast = faq_fix_cfg()$forecast) {
  tmp <- tempfile(fileext = ".csv")
  on.exit(unlink(tmp))
  writeLines(lines, tmp)
  faq_read_orbit_times(tmp, cfg_forecast)
}

# Three stars, 30-minute steps, known counts (10, 20, 5), known medians (flux medians 1, 2, 3; their means differ), and one
# 0.66-day gap in the union of times (inside the second star's series, where no other star has points).
faq_fix_cadences <- function(step = 30 / 1440) {
  t1 <- 100 + (0:9) * step
  t2 <- c(100 + (0:9) * step, 100 + 9 * step + 0.66 + (0:9) * step)
  t3 <- 100 + (0:4) * step
  data.frame(tic_id = rep(c(11, 22, 33), c(length(t1), length(t2), length(t3))), time = c(t1, t2, t3),
             flux = c(c(rep(1, 9), 10), rep(2, 20), c(1, 2, 3, 4, 100)),
             flux_err = rep(c(0.001, 0.002, 0.003), c(length(t1), length(t2), length(t3))), quality = 0L)
}

# One star whose cadence data lie in a sector's window from `first` to `last` (BTJD), with one gap of `gap` days after
# `block` days of 0.25-day steps: the shape of the held Sector 98 table in the plan (late start, one internal gap).
faq_fix_window_cadences <- function(first, last = NA_real_, gap = 0.66, block = 10, step = 0.25) {
  n1 <- floor(block / step)
  t1 <- first + (0:n1) * step
  start2 <- max(t1) + gap
  n2 <- if (is.na(last)) n1 else floor((last - start2) / step)
  t2 <- start2 + (0:n2) * step
  t <- c(t1, t2)
  data.frame(tic_id = 11, time = t, flux = 1, flux_err = 0.001, quality = 0L)
}

faq_fix_other_sectors <- function(extra = FALSE) {
  s <- data.frame(tic_id = 4206066, sector = c(6L, 6L, 32L, 98L), provenance = c("QLP", "TESS-SPOC", "QLP", "QLP"),
                  exptime_s = c(1800, 1800, 600, 200), t_min_mjd = c(58468.25, 58468.25, 59174.5, 60988.5), stringsAsFactors = FALSE)
  if (extra) {
    s <- rbind(s, data.frame(tic_id = 4206066, sector = 110L, provenance = "QLP", exptime_s = 200, t_min_mjd = 61343.5, stringsAsFactors = FALSE))
  }
  list(status = "ok", message = NA_character_, sectors = s)
}

# The whole chain on the fixtures: the values of a page. `extra_sector` adds a sector to the orbit table, `extra_star_sector` a
# sector to the MAST reply; neither changes any other input.
faq_fix_values <- function(extra_sector = FALSE, extra_star_sector = FALSE, held_sector = 1L) {
  cfg <- faq_fix_cfg()
  more <- if (extra_sector) c("4,17,2018-07-01 00:00:00,2018-07-14 00:00:00", "4,18,2018-07-15 00:00:00,2018-07-28 00:00:00") else character()
  ot <- faq_fix_orbit_times(faq_fix_orbit_lines(extra = more), cfg$forecast)
  sectors <- faq_sectors_from(ot)
  s0 <- min(ot$orbits$start_btjd[ot$orbits$sector == held_sector])
  cad <- faq_fix_window_cadences(s0 + 4.86, s0 + 26)
  held <- faq_held_stats(faq_held_tables(cad, held_sector), cfg$search$seg_gap_days, cfg$faq$faq_spread_probs, cfg$faq$faq_quantile_type)
  lc <- faq_lc_stats(held, cfg$faq)
  os <- faq_fix_other_sectors(extra_star_sector)
  chk <- faq_sector_checks(ot, sectors, held, os, "QLP", cfg$forecast, cfg$faq)
  faq_build_values(ot, sectors, held, lc, faq_cadence_table(held, os, "QLP"), faq_time_system_table(cfg$forecast, sectors),
                   faq_star_sectors_table(os, "QLP", cfg$forecast, cfg$faq), chk, cfg$search, cfg$faq, cfg$forecast)
}

# Values read back as the build reads them: through the JSON text (a table's rows become lists, NA becomes null).
faq_fix_roundtrip <- function(values, commit = "abc123def456") {
  tmp <- tempfile(fileext = ".json")
  on.exit(unlink(tmp))
  writeLines(faq_values_json(values, commit), tmp)
  faq_read_values(tmp)
}
