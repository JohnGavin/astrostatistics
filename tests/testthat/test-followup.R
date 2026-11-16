testthat::local_edition(3)

# plans/0016: stellar radius and verdict for one star. Every catalogue reply
# below is invented (the 19-digit ids included); the network is never touched
# except through a file:// address.

fcfg <- function() {
  cfg <- stage_cfg(CONFIG, CONFIG_STAGES$followup)
  cfg$followup_tries <- 1L
  cfg$followup_retry_wait_s <- 0
  cfg
}

ok_resp <- function(text, code = 200L) list(ok = TRUE, http_status = code, text = text, message = NA_character_)
fail_resp <- function(code = 503L, msg = paste("HTTP", code)) {
  list(ok = FALSE, http_status = code, text = NA_character_, message = msg)
}

# Replace the HTTP layer for the calling test; `reply(url, post)` returns a response.
stub_http <- function(reply, frame = parent.frame()) {
  local_override("followup_http", function(url, post = NULL, cfg) reply(url, post), frame = frame)
}

csv_text <- function(df) {
  paste(c(paste(names(df), collapse = ","),
          vapply(seq_len(nrow(df)), function(i) paste(vapply(df[i, ], function(v) if (is.na(v)) "" else as.character(v), ""), collapse = ","), "")),
        collapse = "\n")
}

DR3 <- "1234567890123456789"
DR2 <- "1234567890123456781"

ids_ok <- function() list(data = tibble::tibble(dr2_source_id = DR2, dr3_source_id = DR3, n_candidates = 1L,
                                                 angular_distance_mas = 2.5, status = "ok", message = NA_character_),
                          queries = query_row("Gaia DR3 id", "u", status = "ok"))

# parameters of a star: FLAME radius 1.1 (+/- 0.1), GSP-Phot absent unless given
params_csv <- function(...) {
  base <- list(source_id = DR3, ruwe = 1.1, parallax = 5, parallax_error = 0.05, phot_g_mean_mag = 9,
               non_single_star = 0, ap_source_id = DR3, teff_gspphot = 5800, logg_gspphot = 4.4,
               distance_gspphot = 200, radius_gspphot = NA, radius_gspphot_lower = NA,
               radius_gspphot_upper = NA, radius_flame = 1.1, radius_flame_lower = 1.0,
               radius_flame_upper = 1.2, mass_flame = 1.0)
  mod <- list(...)
  base[names(mod)] <- mod
  csv_text(tibble::as_tibble(base))
}

tic_fixture <- function(rad = NA_real_, e_rad = NA_real_, contratio = NA_real_, status = "ok") {
  tic_row(111, status, version = "20190415", rad = rad, e_rad = e_rad, teff = NA_real_, tmag = 8.2,
          contratio = contratio, gaia_dr2_id = DR2)
}

signal_fixture <- function(depth = 0.025, depth_err = 0.0005, duration = 0.081, period = 2.5262) {
  tibble::tibble(tic_id = 111, rank = 1L, period_d = period, t0_btjd = 3995.86, duration_d = duration,
                 depth = depth, depth_err = depth_err, snr = 46.8, n_events_data = 11L)
}

# the data parts the fetch functions would return
params_of <- function(..., status = "ok") {
  stub_http(function(url, post) ok_resp(params_csv(...)), frame = parent.frame())
  fetch_gaia_params(ids_ok()$data, fcfg())$data
}
vari_rows <- function(eb = 0L, status = "ok") {
  tibble::tibble(table = c("vari_eclipsing_binary", "vari_classifier_result"),
                 status = c(if (status == "ok") (if (eb > 0) "ok" else "not_found") else status, "not_found"),
                 message = NA_character_, n_rows = c(eb, 0L), class_name = NA_character_)
}
exofop_rows <- function(toi = FALSE, ctoi = FALSE, status = "ok") {
  tibble::tibble(list = c("TOI", "CTOI"), status = status, message = NA_character_,
                 table_rows = 100L, in_list = c(toi, ctoi), disposition = c(if (toi) "PC" else NA, if (ctoi) "CP" else NA),
                 name = c(if (toi) "123.01" else NA, if (ctoi) "9.01" else NA))
}

row_of <- function(signal = signal_fixture(), tic = tic_fixture(), params = NULL, vari = vari_rows(),
                   exofop = exofop_rows(), ids = ids_ok()$data) {
  if (is.null(params)) params <- params_of()
  build_followup_row(signal, tic, ids, params, vari, exofop)
}

# ---- the shared radius formula: the control's numbers do not move ----------------------------
test_that("implied_radius gives exactly the numbers of its earlier version", {
  # the function as it was before radius_from_depth() was split out (R/control.R, 2026-11-01)
  old_implied_radius <- function(depth, depth_err, rstar, rstar_err) {
    if (!all(is.finite(c(depth, depth_err, rstar, rstar_err))) || depth <= 0 || rstar <= 0) {
      return(list(radius_earth = NA_real_, radius_err = NA_real_))
    }
    r <- rstar * sqrt(depth) * SOLAR_TO_EARTH_RADII
    rel <- sqrt((rstar_err / rstar)^2 + (0.5 * depth_err / depth)^2)
    list(radius_earth = r, radius_err = r * rel)
  }
  grid <- expand.grid(depth = c(1e-5, 3.3e-4, 0.0249, 0.2, 0, -1e-3, NA),
                      depth_err = c(1e-6, 2.1e-5, 5e-4, NA),
                      rstar = c(0.31, 0.987, 1.5, 4.2, 0, NA),
                      rstar_err = c(0.01, 0.123, NA))
  for (i in seq_len(nrow(grid))) {
    a <- grid[i, ]
    expect_identical(implied_radius(a$depth, a$depth_err, a$rstar, a$rstar_err),
                     old_implied_radius(a$depth, a$depth_err, a$rstar, a$rstar_err))
  }
  # the shared core: R* sqrt(depth) in solar radii
  expect_equal(radius_from_depth(0.04, 0.001, 2, 0.1)$radius_rsun, 0.4)
})

# ---- the HTTP layer and the reply parsers ---------------------------------------------------
test_that("followup_http reads a file:// address and reports a missing one instead of raising", {
  f <- withr::local_tempfile(fileext = ".csv")
  writeLines("a,b\n1,2", f)
  r <- followup_http(paste0("file://", f), NULL, fcfg())
  expect_true(r$ok)
  expect_match(r$text, "a,b")
  gone <- followup_http(paste0("file://", f, ".absent"), NULL, fcfg())
  expect_false(gone$ok)
  expect_true(nzchar(gone$message))
})

test_that("parse_csv_reply separates a table, an empty table and an error page", {
  p <- parse_csv_reply("a,b\n1,2\n3,4", c("a", "b"))
  expect_identical(p$status, "ok")
  expect_identical(p$data$a, c("1", "3"))
  expect_identical(parse_csv_reply("a,b\n", "a")$status, "not_found")
  html <- parse_csv_reply("<html><body>SERVICE ERROR - 503</body></html>", "a")
  expect_identical(html$status, "bad_reply")
  expect_match(html$message, "SERVICE ERROR")
  expect_identical(parse_csv_reply("", "a")$status, "bad_reply")
  expect_match(parse_csv_reply("x,y\n1,2", "a")$message, "lacks a")
  expect_identical(to_num(c("1.5", "", "NaN", "-2e-3", NA)), c(1.5, NA, NA, -0.002, NA))
})

test_that("a query value that is not a digit string cannot be inserted", {
  expect_identical(adql_fill("WHERE id = {id}", id = "123"), "WHERE id = 123")
  expect_error(adql_fill("WHERE id = {id}", id = "1; DROP"), "not safe")
  expect_error(adql_fill("FROM {table}", table = "a b"), "not safe")
  expect_identical(adql_fill("FROM gaiadr3.{table}", table = "vari_eclipsing_binary"),
                   "FROM gaiadr3.vari_eclipsing_binary")
})

# ---- Gaia id, parameters, variability ------------------------------------------------------
test_that("the DR3 id is the closest match, and stays text", {
  stub_http(function(url, post) {
    ok_resp("dr3_source_id,dr2_source_id,angular_distance,magnitude_difference\n999,1234567890123456781,30.5,2\n1234567890123456789,1234567890123456781,2.5,0.1")
  })
  r <- fetch_gaia_ids(DR2, fcfg())
  expect_identical(r$data$dr3_source_id, DR3)
  expect_identical(r$data$n_candidates, 2L)
  expect_identical(r$data$status, "ok")
  expect_identical(r$queries$http_status, 200L)
  expect_match(r$queries$detail, DR2, fixed = TRUE)
})

test_that("ids: no TIC Gaia id, no match, a failed request and a failed TIC are four different statuses", {
  stub_http(function(url, post) ok_resp("dr3_source_id,dr2_source_id,angular_distance,magnitude_difference\n"))
  expect_identical(fetch_gaia_ids(DR2, fcfg())$data$status, "not_found")
  expect_identical(fetch_gaia_ids(NA_character_, fcfg())$data$status, "not_found")
  expect_match(fetch_gaia_ids(NA_character_, fcfg())$data$message, "no Gaia id")
  stub_http(function(url, post) fail_resp(503L))
  down <- fetch_gaia_ids(DR2, fcfg())
  expect_identical(down$data$status, "request_failed")
  expect_identical(down$queries$http_status, 503L)
  expect_identical(fetch_gaia_ids(DR2, fcfg(), tic_status = "request_failed")$data$status, "skipped")
  expect_identical(fetch_gaia_ids("12ab", fcfg())$data$status, "bad_reply")
})

test_that("parameters: values are read as numbers and a star with no radius is ok with empty radii", {
  stub_http(function(url, post) ok_resp(params_csv(radius_flame = NA, radius_flame_lower = NA, radius_flame_upper = NA,
                                                   ap_source_id = NA, teff_gspphot = NA, logg_gspphot = NA, mass_flame = NA)))
  p <- fetch_gaia_params(ids_ok()$data, fcfg())$data
  expect_identical(p$status, "ok")
  expect_equal(p$parallax, 5)
  expect_true(is.na(p$radius_flame))
  expect_true(is.na(p$ap_source_id))
  # the query names the DR3 id and every configured column
  seen <- NULL
  stub_http(function(url, post) {
    seen <<- post$QUERY
    ok_resp(params_csv())
  })
  fetch_gaia_params(ids_ok()$data, fcfg())
  expect_match(seen, DR3, fixed = TRUE)
  for (col in gaia_column_names(fcfg()$gaia_param_columns)) expect_match(seen, col, fixed = TRUE)
  # no DR3 id upstream: skipped (failure upstream) or not_found (no match upstream)
  bad <- ids_ok()$data
  bad$status <- "request_failed"
  bad$message <- "HTTP 503"
  expect_identical(fetch_gaia_params(bad, fcfg())$data$status, "skipped")
  bad$status <- "not_found"
  expect_identical(fetch_gaia_params(bad, fcfg())$data$status, "not_found")
})

test_that("variability: a row in the table, no row, and a failed request are told apart", {
  stub_http(function(url, post) {
    if (grepl("vari_eclipsing_binary", post$QUERY)) {
      ok_resp(paste0("source_id,frequency\n", DR3, ",0.4"))
    } else if (grepl("vari_classifier_result", post$QUERY)) {
      ok_resp(paste0("source_id,best_class_name\n", DR3, ",ECL"))
    } else if (grepl("vari_rotation_modulation", post$QUERY)) {
      ok_resp("source_id,x\n")
    } else {
      fail_resp(400L)
    }
  })
  v <- fetch_gaia_vari(ids_ok()$data, fcfg())
  d <- v$data
  expect_identical(d$status, c("ok", "ok", "not_found", "request_failed"))
  expect_identical(d$n_rows[1:3], c(1L, 1L, 0L))
  expect_identical(d$class_name[2], "ECL")
  expect_equal(nrow(v$queries), 4L)
  expect_identical(v$queries$http_status, c(200L, 200L, 200L, 400L))
})

# ---- ExoFOP ---------------------------------------------------------------------------------
test_that("ExoFOP: listed, not listed, and a failed download are different; an empty table is a bad reply", {
  toi <- "TIC ID,TOI,Previous CTOI,TFOPWG Disposition,\n111,500.01,,PC,\n222,501.01,,FP,"
  ctoi <- "TIC ID,CTOI,Promoted to TOI,User Disposition,TFOPWG Disposition\n333,7.01,,planet candidate,"
  stub_http(function(url, post) ok_resp(if (grepl("toi", url) && !grepl("ctoi", url)) toi else ctoi))
  cfg <- fcfg()
  cfg$exofop_toi_url <- "https://example.org/toi"
  cfg$exofop_ctoi_url <- "https://example.org/ctoi"
  r <- fetch_exofop(111, cfg)
  expect_identical(r$data$status, c("ok", "ok"))
  expect_identical(r$data$in_list, c(TRUE, FALSE))
  expect_identical(r$data$name[1], "500.01")
  expect_identical(r$data$disposition[1], "PC")
  expect_identical(r$data$table_rows, c(2L, 1L))
  r3 <- fetch_exofop(333, cfg)
  expect_identical(r3$data$in_list, c(FALSE, TRUE))
  expect_identical(r3$data$disposition[2], "planet candidate")
  stub_http(function(url, post) fail_resp(502L))
  d <- fetch_exofop(111, cfg)
  expect_identical(d$data$status, c("request_failed", "request_failed"))
  expect_true(all(is.na(d$data$in_list)))
  expect_identical(d$queries$http_status, c(502L, 502L))
  stub_http(function(url, post) ok_resp("TIC ID,TOI\n"))
  e <- fetch_exofop(111, cfg)
  expect_identical(e$data$status, c("bad_reply", "bad_reply"))
  expect_match(e$data$message[1], "no rows")
})

# ---- physics --------------------------------------------------------------------------------
test_that("transit duration and mass: the Sun-Earth case, and no answer inside the star", {
  # Earth across the Sun: about 13 h
  d <- transit_duration_d(365.25, 1, 1, 0.009168)
  expect_equal(d * 24, 13.1, tolerance = 0.01)
  # agrees with the crude formula of R/inspect.R for a Sun-like star
  expect_equal(d, central_duration_d(365.25, 1), tolerance = 0.02)
  expect_true(is.na(transit_duration_d(0.01, 1, 1, 1)))
  expect_true(is.na(transit_duration_d(3, NA_real_, 1, 0.1)))
  # the Sun's own log g (4.438) and radius give one solar mass
  expect_equal(mass_from_logg(4.438, 1), 1, tolerance = 0.005)
  expect_true(is.na(mass_from_logg(NA_real_, 1)))
  expect_equal(absolute_mag_g(9, 10, 0.1)$mag, 9 + 5 - 10)
  expect_true(is.na(absolute_mag_g(9, -1, 0.1)$mag))
})

# ---- the verdict ----------------------------------------------------------------------------
test_that("a star with a small radius is planet-sized, a large one a stellar companion", {
  small <- row_of(params = params_of(radius_flame = 0.8, radius_flame_lower = 0.78, radius_flame_upper = 0.82))
  expect_identical(small$verdict, "planet-sized (< 2 Jupiter radii)")
  expect_equal(small$radius_rsun, 0.8 * sqrt(0.025))
  expect_equal(small$radius_rjup, 0.8 * sqrt(0.025) / RJUP_IN_RSUN)
  big <- row_of(params = params_of(radius_flame = 2.5, radius_flame_lower = 2.4, radius_flame_upper = 2.6))
  expect_identical(big$verdict, "stellar companion (> 2 Jupiter radii)")
  expect_identical(big$rstar_source, "radius_flame")
})

test_that("an interval that spans 2 Jupiter radii is indeterminate, and a 1 to 2 Jupiter radius companion is flagged degenerate", {
  span <- row_of(params = params_of(radius_flame = 1.2, radius_flame_lower = 0.8, radius_flame_upper = 1.6))
  expect_identical(span$verdict, "indeterminate")
  expect_match(span$verdict_reason, "spans 2 Jupiter radii")
  expect_true(span$photometry_degenerate)
  expect_false(row_of(params = params_of(radius_flame = 2.5, radius_flame_lower = 2.4,
                                         radius_flame_upper = 2.6))$photometry_degenerate)
})

test_that("a dilution correction makes the companion larger by sqrt(1 + ratio)", {
  base <- row_of(tic = tic_fixture(contratio = NA_real_))
  dil <- row_of(tic = tic_fixture(contratio = 0.5))
  expect_false(base$dilution_applied)
  expect_true(dil$dilution_applied)
  expect_equal(dil$radius_rsun / base$radius_rsun, sqrt(1.5))
  expect_equal(dil$depth_used, base$depth_used * 1.5)
})

test_that("with no Gaia radius the TIC radius is used; with none anywhere the verdict is indeterminate", {
  no_gaia <- params_of(radius_flame = NA, radius_flame_lower = NA, radius_flame_upper = NA)
  r <- row_of(tic = tic_fixture(rad = 3, e_rad = 0.2), params = no_gaia)
  expect_identical(r$rstar_source, "tic_rad")
  expect_identical(r$verdict, "stellar companion (> 2 Jupiter radii)")
  none <- row_of(params = no_gaia)
  expect_identical(none$verdict, "indeterminate")
  expect_match(none$verdict_reason, "no stellar radius: the catalogues were read and have none")
  expect_true(is.na(none$radius_rjup))
  # the catalogue having no radius is not a failed query
  expect_false(grepl("query failed", none$verdict_reason))
})

test_that("a failed query is indeterminate and says which, never 'no radius' or 'not listed'", {
  down <- row_of(exofop = exofop_rows(status = "request_failed"))
  expect_identical(down$verdict, "indeterminate")
  expect_match(down$verdict_reason, "query failed")
  expect_match(down$verdict_reason, "ExoFOP TOI table \\(request_failed\\)")
  p <- row_of(params = {
    stub_http(function(url, post) fail_resp(503L))
    fetch_gaia_params(ids_ok()$data, fcfg())$data
  })
  expect_identical(p$verdict, "indeterminate")
  expect_match(p$verdict_reason, "Gaia DR3 parameters \\(request_failed\\)")
  expect_true(is.na(p$radius_rjup))
  tic_down <- row_of(tic = tic_fixture(status = "request_failed"))
  expect_match(tic_down$verdict_reason, "tic \\(request_failed\\)")
  # an upstream failure shows as skipped, which also counts as failed
  skipped <- row_of(vari = vari_rows(status = "skipped"))
  expect_match(skipped$verdict_reason, "skipped")
})

test_that("catalogue membership wins over the size, eclipsing binary before TOI", {
  eb <- row_of(vari = vari_rows(eb = 1L))
  expect_identical(eb$verdict, "known eclipsing binary")
  expect_match(eb$verdict_reason, "vari_eclipsing_binary")
  both <- row_of(vari = vari_rows(eb = 1L), exofop = exofop_rows(toi = TRUE))
  expect_identical(both$verdict, "known eclipsing binary")
  toi <- row_of(exofop = exofop_rows(toi = TRUE))
  expect_identical(toi$verdict, "known TOI")
  expect_match(toi$verdict_reason, "TOI 123.01 \\(disposition PC\\)")
  ctoi <- row_of(exofop = exofop_rows(ctoi = TRUE))
  expect_identical(ctoi$verdict, "known TOI")
  expect_match(ctoi$verdict_reason, "CTOI 9.01")
  # the eclipsing bit of non_single_star (4), not the others (1, 2)
  nss4 <- row_of(params = params_of(non_single_star = 4))
  expect_identical(nss4$verdict, "known eclipsing binary")
  expect_match(nss4$verdict_reason, "non_single_star")
  expect_false(row_of(params = params_of(non_single_star = 3))$nss_eclipsing)
  expect_false(isTRUE(row_of()$in_toi))
})

test_that("two Gaia radii that disagree and give different classes are indeterminate", {
  p <- params_of(radius_flame = 0.8, radius_flame_lower = 0.78, radius_flame_upper = 0.82,
                 radius_gspphot = 2.5, radius_gspphot_lower = 2.4, radius_gspphot_upper = 2.6)
  r <- row_of(params = p)
  expect_true(r$radius_disagree)
  expect_identical(r$verdict, "indeterminate")
  expect_match(r$verdict_reason, "disagree")
  # overlapping intervals are no disagreement
  q <- params_of(radius_flame = 1.1, radius_flame_lower = 1.0, radius_flame_upper = 1.2,
                 radius_gspphot = 1.15, radius_gspphot_lower = 1.1, radius_gspphot_upper = 1.3)
  expect_false(row_of(params = q)$radius_disagree)
})

test_that("the expected duration follows the mass source, and a long box is flagged", {
  r <- row_of()
  expect_identical(r$mass_source, "logg_gspphot")
  expect_true(r$expected_duration_d > 0)
  expect_equal(r$duration_ratio, 0.081 / r$expected_duration_d)
  long <- row_of(signal = signal_fixture(duration = 5))
  expect_false(long$duration_consistent)
  expect_true(r$duration_consistent)
  no_logg <- row_of(params = params_of(logg_gspphot = NA))
  expect_identical(no_logg$mass_source, "mass_flame")
  none <- row_of(params = params_of(logg_gspphot = NA, mass_flame = NA))
  expect_identical(none$mass_source, "R^0.8 relation")
})

test_that("the break-even radius needs no stellar radius", {
  r <- row_of(params = params_of(radius_flame = NA, radius_flame_lower = NA, radius_flame_upper = NA))
  expect_equal(r$rstar_max_planet_rsun, 2 * RJUP_IN_RSUN / sqrt(0.025))
  expect_true(is.finite(r$teff_needed_k))
  expect_true(is.finite(r$abs_mag_g))
})

test_that("the long result keeps a TIC id and a 19-digit Gaia id whole, and leaves a missing value empty", {
  sig <- signal_fixture()
  sig$tic_id <- 713222452
  long <- followup_result_long(row_of(signal = sig))
  expect_identical(long$value[long$quantity == "tic_id"], "713222452")
  expect_identical(long$value[long$quantity == "gaia_dr3_id"], DR3)
  expect_identical(long$value[long$quantity == "radius_gspphot"], NA_character_)
})

test_that("the result table, in long form, has a fixed content (snapshot)", {
  r <- row_of(params = params_of(radius_flame = 2.5, radius_flame_lower = 2.4, radius_flame_upper = 2.6))
  expect_snapshot(print(as.data.frame(followup_result_long(r)), right = FALSE))
  expect_snapshot(print(as.data.frame(followup_verdict_table(r))))
})

# ---- the pipeline wiring ---------------------------------------------------------------------
test_that("build_followup_tables lists every request with its status", {
  cfg <- fcfg()
  stub_http(function(url, post) fail_resp(503L))
  ids <- fetch_gaia_ids(DR2, cfg)
  params <- fetch_gaia_params(ids$data, cfg)
  vari <- fetch_gaia_vari(ids$data, cfg)
  exo <- fetch_exofop(111, cfg)
  out <- build_followup_tables(signal_fixture(), tic_fixture(), ids, params, vari, exo, cfg)
  expect_identical(names(out$queries), QUERY_COLUMNS)
  expect_identical(out$queries$purpose[1], "TIC row")
  expect_equal(out$queries$http_status[1], 200L)
  expect_true(all(out$queries$status[-1] %in% c("request_failed", "skipped")))
  expect_identical(out$result$verdict, "indeterminate")
  expect_equal(nrow(out$result), 1L)
})

test_that("pick_followup_signal takes the star's rank-1 signal and counts events with data", {
  sig <- tibble::tibble(tic_id = c(111, 111, 222), rank = c(1L, 2L, 1L), period = c(2.5, 3, 4),
                        t0 = 1, duration = c(0.08, 0.1, 0.2), snr = c(40, 30, 20),
                        depth = c(0.02, 0.01, 0.03), depth_err = c(0.001, 0.001, 0.002))
  ev <- tibble::tibble(tic_id = 111, rank = 1L, time = 1:4, n_in = c(3L, 0L, 5L, NA))
  s <- pick_followup_signal(sig, ev, 111, 1L)
  expect_equal(s$period_d, 2.5)
  expect_equal(s$depth, 0.02)
  expect_identical(s$n_events_data, 2L)
  expect_error(pick_followup_signal(sig, ev, 999, 1L), "Expected one rank-1 signal")
})

test_that("the TIC parser keeps the 19-digit Gaia id as text", {
  txt <- sprintf('{"status":"COMPLETE","data":[{"ID":111,"version":"20190415","GAIA":"%s","rad":null,"e_rad":null,"Teff":null,"Tmag":8.2,"contratio":null}]}', DR2)
  p <- parse_tic_response(txt, 111)
  expect_identical(p$tic_gaia_dr2_id, DR2)
  expect_true(is.na(p$tic_rad))
  expect_match(tic_request_json(111), "GAIA", fixed = TRUE)
})

test_that("the follow-up star is the one the by-eye check left inconclusive", {
  if (!expect_tracked(file.path(project_root, "plans", "inspect_six_verdicts.csv"))) return(invisible())
  v <- utils::read.csv(file.path(project_root, "plans", "inspect_six_verdicts.csv"))
  hit <- v[v$tic_id == CONFIG$followup_tic_id, , drop = FALSE]
  expect_equal(nrow(hit), 1L)
  expect_identical(hit$verdict, "inconclusive")
})

test_that("the configured queries have their placeholders", {
  expect_match(CONFIG$gaia_adql_dr3_id, "{id}", fixed = TRUE)
  expect_match(CONFIG$gaia_adql_params, "{id}", fixed = TRUE)
  expect_match(CONFIG$gaia_adql_params, "{columns}", fixed = TRUE)
  expect_match(CONFIG$gaia_adql_vari, "{table}", fixed = TRUE)
  expect_match(CONFIG$gaia_adql_vari, "{id}", fixed = TRUE)
  expect_true(all(c("radius_flame", "radius_flame_lower", "radius_flame_upper", "radius_gspphot",
                    "radius_gspphot_lower", "radius_gspphot_upper", "logg_gspphot", "ruwe",
                    "non_single_star") %in% gaia_column_names(CONFIG$gaia_param_columns)))
  expect_true(all(CONFIG_STAGES$followup %in% names(CONFIG)))
})

test_that("no sample, calibration, threshold or control target depends on a follow-up target", {
  if (!expect_tracked(file.path(project_root, "_targets.R"))) return(invisible())
  net <- withr::with_dir(project_root, targets::tar_network(targets_only = TRUE, outdated = FALSE))
  ed <- net$edges
  upstream <- function(node) {
    seen <- character()
    todo <- node
    while (length(todo) > 0) {
      parents <- setdiff(ed$from[ed$to %in% todo], seen)
      seen <- c(seen, parents)
      todo <- parents
    }
    seen
  }
  others <- c("signals", "stars", "events", "threshold", "calibration", "inj_results", "integrity",
              "controls", "control_tables", "signals_file", "stars_file")
  expect_true(all(others %in% net$vertices$name))
  for (o in others) {
    expect_identical(grep("^(followup|cfg_followup)", upstream(o), value = TRUE), character(0), info = o)
  }
  # the falsification: the follow-up table does depend on the follow-up targets and on the signals
  up <- upstream("followup")
  expect_true(any(grepl("^followup_", up)))
  expect_true("signals" %in% up)
})

# ---- the committed copies of the tables (plans/tic_<id>_*.csv, R/evidence_records.R) -------------
test_that("rec_followup_csvs writes the result, verdict and queries tables of the star, and refuses another star", {
  r <- row_of()
  q <- data.frame(purpose = c("a", "b"), url = c("u1", "u2"), http_status = c(200L, 503L), status = c("ok", "failed"),
                  n_rows = c(1L, NA), message = c("", "busy"), extra = c("x", "y"), stringsAsFactors = FALSE)
  pr <- withr::local_tempfile(fileext = ".parquet")
  pq <- withr::local_tempfile(fileext = ".parquet")
  nanoparquet::write_parquet(as.data.frame(r), pr)
  nanoparquet::write_parquet(q, pq)
  out_dir <- withr::local_tempdir()
  paths <- rec_followup_csvs(pr, pq, out_dir, r$tic_id)
  stem <- file.path(out_dir, sprintf("tic_%.0f", r$tic_id))
  expect_identical(paths, paste0(stem, c("_result.csv", "_verdict.csv", "_queries.csv")))
  tmp <- withr::local_tempfile(fileext = ".csv")
  utils::write.csv(followup_result_long(rec_parquet(pr)), tmp, row.names = FALSE, na = "")
  expect_identical(readLines(paths[1]), readLines(tmp))
  expect_identical(utils::read.csv(paths[2], stringsAsFactors = FALSE)$verdict, r$verdict)
  expect_identical(names(utils::read.csv(paths[3])), c("purpose", "url", "http_status", "status", "n_rows", "message"))
  expect_true(is.na(utils::read.csv(paths[3])$n_rows[2])) # an empty cell reads back as missing
  expect_error(rec_followup_csvs(pr, pq, out_dir, r$tic_id + 1), "not those of TIC")
})
