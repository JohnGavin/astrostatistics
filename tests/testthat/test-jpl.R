# plans/0022-flipped-tail.md, Amendment 1b: the functions of R/jpl.R, each check made to fail once.
# No test reaches the network. The fixtures are real responses of the two services (recorded 2026-11-04),
# cut to a few rows.

fx_text <- function(f) paste(readLines(testthat::test_path("fixtures", f), warn = FALSE), collapse = "\n")

test_that("jpl_horizons_url holds the fixed parameters of the plan", {
  u <- jpl_horizons_url(2461031, 2461046, FT_SVC$horizons_step, FT_SVC$horizons_url)
  expect_true(startsWith(u, paste0(FT_SVC$horizons_url, "?")))
  for (p in c("COMMAND=%27-95%27", "CENTER=%27500%40399%27", "EPHEM_TYPE=%27VECTORS%27", "REF_SYSTEM=%27ICRF%27",
              "REF_PLANE=%27FRAME%27", "OUT_UNITS=%27KM-S%27", "VEC_TABLE=%272%27", "CSV_FORMAT=%27YES%27",
              "START_TIME=%27JD%202461031.0000%27", "STOP_TIME=%27JD%202461046.0000%27", "STEP_SIZE=%271%20h%27")) {
    expect_true(grepl(p, u, fixed = TRUE), info = p)
  }
})

test_that("jpl_parse_vectors: the real table; a missing table or a short row is a failure", {
  p <- jpl_parse_vectors(fx_text("horizons_tess_vectors.json"))
  expect_true(p$ok)
  expect_equal(nrow(p$table), 8L)
  expect_equal(p$table$jd[1], 2461008)
  expect_equal(p$table$x[1], -5.982760768421379E+04)
  expect_equal(p$table$vz[2], -6.272955001064956E-01)
  expect_equal(diff(p$table$jd)[1], 1 / 24, tolerance = 1e-8)
  for (b in c("", "{not json", "{\"result\": \"no table here\"}", "{\"result\": 5}")) {
    g <- jpl_parse_vectors(b)
    expect_false(g$ok, info = b)
    expect_equal(nrow(g$table), 0L)
  }
  short <- "{\"result\": \"$$SOE\\n2461008.0, A.D. x, 1.0, 2.0,\\n$$EOE\"}"
  expect_false(jpl_parse_vectors(short)$ok)
})

test_that("jpl_state_at: a smooth orbit is interpolated to under 1 km; outside the table is an error", {
  w <- 2 * pi / 13.7 # rad per day
  jd <- 2461000 + (0:240) / 24
  tab <- tibble::tibble(jd = jd, x = 3.5e5 * cos(w * (jd - 2461000)), y = 3.5e5 * sin(w * (jd - 2461000)), z = 0,
                        vx = -3.5e5 * w * sin(w * (jd - 2461000)) / 86400, vy = 3.5e5 * w * cos(w * (jd - 2461000)) / 86400, vz = 0)
  at <- 2461004.3173
  s <- jpl_state_at(tab, at)
  expect_lt(sqrt((s[1, "x"] - 3.5e5 * cos(w * (at - 2461000)))^2 + (s[1, "y"] - 3.5e5 * sin(w * (at - 2461000)))^2), 1)
  # a node gives the node
  expect_equal(unname(jpl_state_at(tab, jd[50])[1, "x"]), tab$x[50], tolerance = 1e-9)
  expect_error(jpl_state_at(tab, 2461011), "outside")
  expect_error(jpl_state_at(tab, 2460999), "outside")
  expect_error(jpl_state_at(tab[1:3, ], 2461000.01), "at least 4")
  # a wrong epoch (one hour off) is far off: the check can fail
  off <- jpl_state_at(tab, at + 1 / 24)
  expect_gt(sqrt((off[1, "x"] - s[1, "x"])^2 + (off[1, "y"] - s[1, "y"])^2), 100)
})

test_that("jpl_parallax_arcsec: the TESS offset is far larger than the 42 arcsecond radius", {
  st <- jpl_state_at(jpl_parse_vectors(fx_text("horizons_tess_vectors.json"))$table, 2461008.1)[1, ]
  expect_gt(jpl_parallax_arcsec(st, 1.5), 100)
  expect_gt(jpl_parallax_arcsec(st, 1.5), 42)
  expect_lt(jpl_parallax_arcsec(st, 100), 5) # a distant body: parallax is small
})

test_that("jpl_sexagesimal: hours and degrees in the API's format", {
  expect_equal(jpl_sexagesimal(85.2, hours = TRUE), "05-40-48.000")
  expect_equal(jpl_sexagesimal(11.9), "11-54-00.000")
  expect_equal(jpl_sexagesimal(-0.5), "M00-30-00.000")
  expect_equal(jpl_sexagesimal(14.9999999999), "15-00-00.000") # carry
  expect_equal(jpl_sexagesimal(c(1, -1)), c("01-00-00.000", "M01-00-00.000"))
})

test_that("jpl_ident_url holds the fixed parameters of the plan", {
  st <- c(x = 146014.9516, y = -125225.3509, z = -285234.383, vx = 0.5102431338, vy = 0.6409898982, vz = 0.2040586634)
  u <- jpl_ident_url(2461040.4992, 85.2, 11.9, st, FT_SVC$cone_radius_arcsec / 3600, FT_SVC$ident_url, FT_SVC$vmag_cap)
  expect_true(startsWith(u, paste0(FT_SVC$ident_url, "?")))
  for (p in c("sb-kind=a", "xobs=146014.9516%2C-125225.3509%2C-285234.383%2C0.5102431338%2C0.6409898982%2C0.2040586634",
              "obs-time=2461040.49920", "fov-ra-center=05-40-48.000", "fov-dec-center=11-54-00.000",
              "fov-ra-hwidth=0.0833333333333333", "two-pass=true", "suppress-first-pass=true", "mag-required=true",
              paste0("vmag-lim=", FT_SVC$vmag_cap), "req-elem=false")) {
    expect_true(grepl(p, u, fixed = TRUE), info = p)
  }
})

test_that("jpl_parse_ident: the real response; no match is an answer; garbage and errors are failures", {
  p <- jpl_parse_ident(fx_text("sb_ident_response.json"))
  expect_true(p$ok)
  expect_equal(nrow(p$objects), 4L)
  expect_equal(p$objects$name[1], "1882 Rauma (1941 UJ)")
  expect_equal(p$objects$num[1], "1882")
  expect_equal(p$objects$ra_deg[1], (5 + 35 / 60 + 57.14 / 3600) * 15)
  expect_equal(p$objects$dec_deg[1], 10 + 44 / 60 + 41.5 / 3600)
  expect_equal(p$objects$vmag[1], 16.3)
  expect_equal(p$objects$dra_arcsec_h[1], -27.95)
  expect_equal(p$objects$ddec_arcsec_h[1], -0.2606)
  expect_true(all(is.na(p$objects$err_arcsec)))
  n <- jpl_parse_ident(fx_text("sb_ident_no_match.json"))
  expect_true(n$ok)
  expect_equal(nrow(n$objects), 0L)
  for (b in c("", "{not json", "42", "[]")) {
    expect_false(jpl_parse_ident(b)$ok, info = b)
  }
  e <- jpl_parse_ident("{\"code\":\"400\",\"message\":\"bad observer\"}")
  expect_false(e$ok)
  expect_match(e$note, "bad observer")
  longj <- paste0("{\"code\":\"400\",\"message\":\"", strrep("m", 500), "\"}")
  expect_identical(nchar(jpl_parse_ident(longj, note_max = 50L)$note), 50L) # cut (roborev 15317)
  # a table without the rate columns is a failure, not silently rate-less
  j <- jsonlite::fromJSON(fx_text("sb_ident_response.json"), simplifyVector = FALSE)
  j$fields_second <- j$fields_second[1:7]
  j$data_second_pass <- lapply(j$data_second_pass, function(r) r[1:7])
  expect_false(jpl_parse_ident(as.character(jsonlite::toJSON(j, auto_unbox = TRUE)))$ok)
})

test_that("jpl_window_match: rates give a track; objects without rates get the wider point test", {
  o <- tibble::tibble(num = "", name = c("a", "b", "c", "d"), ra_deg = 82, dec_deg = 14, class = "", vmag = 15,
                      err_arcsec = NA_real_, dra_arcsec_h = c(0, NA, NA, 0), ddec_arcsec_h = c(0, NA, NA, 0))
  y <- function(arcsec) 14 + arcsec / 3600
  o$dec_deg <- c(y(30), y(70), y(90), y(70))
  m <- jpl_window_match(o, 82, 14, 1, v_lim = FT_SVC$vmag_cap, radius = FT_RADIUS, radius_no_rates = FT_SVC$no_rates_radius_arcsec)
  r <- function(nm) m[m$name == nm, ]
  expect_true(r("a")$hit) # stationary 30 arcsec: inside 42
  expect_false(r("a")$no_rates)
  expect_true(r("b")$hit) # no rates, 70 arcsec: inside 78
  expect_true(r("b")$no_rates)
  expect_false(r("c")$hit) # no rates, 90 arcsec: outside 78
  expect_false(r("d")$hit) # rates (zero), 70 arcsec: outside 42
  expect_equal(nrow(jpl_window_match(o[0, ], 82, 14, 1, FT_SVC$vmag_cap, FT_RADIUS, FT_SVC$no_rates_radius_arcsec)), 0L)
})
