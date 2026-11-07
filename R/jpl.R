# Known minor planets at the flipped events, windows past SkyBoT's TESS span
# (plans/0022-flipped-tail.md, Amendment 1b). Two JPL services, read-only:
#  - Horizons API: the geocentric state of the TESS spacecraft (code -95) on a table of epochs;
#  - small-body identification API (sb_ident): known asteroids in a field of view for an observer
#    given by a geocentric state vector.
# Pure functions plus URL builders; the HTTP call is sb_fetch_cached(..., fetch_fn) of R/skybot.R.
# Our own client, written from the services' documentation pages.

# The service addresses, the step of the table, the half-width of the field and the magnitude limit arrive as
# arguments from CONFIG_FLIPPED_TAIL (config.R): this file holds no tunable number.

# ---- Horizons: the state of TESS ------------------------------------------------------------------

# One request for the geocentric ICRF state (km, km/s) of TESS from start_jd to stop_jd (TDB), 1 h step.
jpl_horizons_url <- function(start_jd, stop_jd, step, base) {
  q <- c(format = "json", COMMAND = "'-95'", OBJ_DATA = "'NO'", MAKE_EPHEM = "'YES'", EPHEM_TYPE = "'VECTORS'",
         CENTER = "'500@399'", REF_SYSTEM = "'ICRF'", REF_PLANE = "'FRAME'", OUT_UNITS = "'KM-S'", VEC_TABLE = "'2'",
         CSV_FORMAT = "'YES'", START_TIME = sprintf("'JD %.4f'", start_jd), STOP_TIME = sprintf("'JD %.4f'", stop_jd),
         STEP_SIZE = sprintf("'%s'", step))
  paste0(base, "?", paste(names(q), vapply(q, utils::URLencode, character(1), reserved = TRUE), sep = "=", collapse = "&"))
}

# The table between $$SOE and $$EOE of a Horizons JSON body (CSV rows: JD TDB, calendar date, x, y, z, vx, vy, vz).
# Returns list(ok, table, note); no table, or a row that does not have eight fields, is a failure.
jpl_parse_vectors <- function(body) {
  empty <- tibble::tibble(jd = numeric(), x = numeric(), y = numeric(), z = numeric(),
                          vx = numeric(), vy = numeric(), vz = numeric())
  fail <- function(note) list(ok = FALSE, table = empty, note = note)
  j <- tryCatch(jsonlite::fromJSON(body, simplifyVector = FALSE), error = function(e) e)
  if (inherits(j, "error") || !is.list(j) || !is.character(j$result) || length(j$result) != 1L) {
    return(fail("body is not a Horizons JSON result"))
  }
  lines <- strsplit(j$result, "\n", fixed = TRUE)[[1]]
  a <- which(trimws(lines) == "$$SOE")
  b <- which(trimws(lines) == "$$EOE")
  if (length(a) != 1L || length(b) != 1L || b <= a + 1L) return(fail("no table between $$SOE and $$EOE"))
  rows <- strsplit(trimws(lines[(a + 1L):(b - 1L)]), ",", fixed = TRUE)
  f <- vapply(rows, length, integer(1))
  if (any(f < 8L)) return(fail("a table row has fewer than 8 fields"))
  val <- function(k) sb_as_number(vapply(rows, function(r) r[k], character(1)))
  tab <- tibble::tibble(jd = val(1), x = val(3), y = val(4), z = val(5), vx = val(6), vy = val(7), vz = val(8))
  if (anyNA(tab)) return(fail("a table value did not parse"))
  list(ok = TRUE, table = tab, note = "")
}

# State (x, y, z, vx, vy, vz) at `jd` (TDB) by a cubic spline through each column of the table.
# An epoch outside the table is an error, never an extrapolation.
jpl_state_at <- function(table, jd) {
  if (nrow(table) < 4L) cli::cli_abort("The state table needs at least 4 rows.")
  if (any(jd < min(table$jd) | jd > max(table$jd))) cli::cli_abort("Epoch outside the state table.")
  cols <- c("x", "y", "z", "vx", "vy", "vz")
  out <- vapply(cols, function(cn) stats::splinefun(table$jd, table[[cn]], method = "natural")(jd), numeric(length(jd)))
  if (length(jd) == 1L) out <- matrix(out, nrow = 1L, dimnames = list(NULL, cols))
  out
}

# Largest parallax (arcsec) between a geocentric and a spacecraft-centred direction to an object at
# `distance_au` from the Earth, for a spacecraft at the geocentric position state[1:3] (km). It is
# what makes a geocentric position useless at a 42 arcsecond match radius.
jpl_parallax_arcsec <- function(state, distance_au) {
  sqrt(sum(state[1:3]^2)) / (distance_au * 149597870.7) * 206264.806
}

# ---- sb_ident ---------------------------------------------------------------------------------------

# "hh-mm-ss.ss" for hours, "dd-mm-ss.s" for degrees, with M for a minus sign (the API's format).
jpl_sexagesimal <- function(x, hours = FALSE) {
  one <- function(v) {
    neg <- v < 0
    v <- abs(v)
    u <- v / (if (hours) 15 else 1)
    h <- floor(u)
    m <- floor((u - h) * 60)
    s <- round(((u - h) * 60 - m) * 60, 3)
    if (s >= 60) { s <- s - 60; m <- m + 1 }
    if (m >= 60) { m <- m - 60; h <- h + 1 }
    paste0(if (neg) "M" else "", sprintf("%02d-%02d-%06.3f", as.integer(h), as.integer(m), s))
  }
  vapply(x, one, character(1), USE.NAMES = FALSE)
}

# The request of Amendment 1b for one window. `state`: x, y, z (km), vx, vy, vz (km/s) of TESS from the geocentre.
jpl_ident_url <- function(jd, ra, dec, state, hwidth, base, vmag_lim) {
  num <- function(x) format(x, digits = 15, scientific = FALSE, trim = TRUE)
  q <- c(`sb-kind` = "a", xobs = paste(vapply(state, function(v) sprintf("%.10g", v), character(1)), collapse = ","),
         `obs-time` = sprintf("%.5f", jd), `fov-ra-center` = jpl_sexagesimal(ra, hours = TRUE),
         `fov-dec-center` = jpl_sexagesimal(dec), `fov-ra-hwidth` = num(hwidth), `fov-dec-hwidth` = num(hwidth),
         `two-pass` = "true", `suppress-first-pass` = "true", `mag-required` = "true", `vmag-lim` = num(vmag_lim),
         `req-elem` = "false")
  paste0(base, "?", paste(names(q), vapply(q, utils::URLencode, character(1), reserved = TRUE), sep = "=", collapse = "&"))
}

# One sb_ident response (second pass). Returns list(ok, objects, note) with the columns of
# sb_parse_response() (err_arcsec is NA: the service gives none). "no matching records" is an answer
# (zero objects); anything that is not a result with the documented fields is a failure.
jpl_parse_ident <- function(body, note_max = Inf) {
  empty <- tibble::tibble(num = character(), name = character(), ra_deg = numeric(), dec_deg = numeric(),
                          class = character(), vmag = numeric(), err_arcsec = numeric(),
                          dra_arcsec_h = numeric(), ddec_arcsec_h = numeric())
  fail <- function(note) list(ok = FALSE, objects = empty, note = if (is.finite(note_max)) substr(note, 1L, note_max) else note)
  if (length(body) != 1L || is.na(body) || !nzchar(trimws(body))) return(fail("no body"))
  j <- tryCatch(jsonlite::fromJSON(body, simplifyVector = FALSE), error = function(e) e)
  if (inherits(j, "error") || !is.list(j) || is.null(names(j))) return(fail("body is not JSON"))
  if (is.null(j$signature)) {
    msg <- if (is.character(j$message) && length(j$message) == 1L) j$message else "no signature"
    return(fail(paste("service error:", msg)))
  }
  if (identical(j$warning, "no matching records") && is.null(j$data_second_pass)) {
    return(list(ok = TRUE, objects = empty, note = ""))
  }
  f <- unlist(j$fields_second)
  rows <- j$data_second_pass
  if (is.null(f) || is.null(rows) || !is.list(rows)) return(fail("no second-pass table"))
  ix <- function(pattern) {
    k <- grep(pattern, f)
    if (length(k) == 1L) k else NA_integer_
  }
  k <- c(name = ix("^Object name"), ra = ix("^Astrometric RA"), dec = ix("^Astrometric Dec"), vmag = ix("^Visual magnitude"),
         dra = ix("^RA rate"), ddec = ix("^Dec rate"))
  if (anyNA(k)) return(fail("a documented field is missing"))
  if (length(rows) == 0L) return(list(ok = TRUE, objects = empty, note = ""))
  if (!all(vapply(rows, function(r) length(r) == length(f), logical(1)))) return(fail("a row has the wrong width"))
  col <- function(i) vapply(rows, function(r) as.character(r[[i]]), character(1))
  name <- col(k[["name"]])
  num <- ifelse(grepl("^[0-9]+ ", name), sub(" .*$", "", name), "")
  dec_txt <- gsub("['\"]", " ", col(k[["dec"]]))
  objects <- tibble::tibble(
    num = num, name = name, ra_deg = sb_sexagesimal(col(k[["ra"]]), 15), dec_deg = sb_sexagesimal(dec_txt, 1),
    class = "", vmag = sb_as_number(col(k[["vmag"]])), err_arcsec = NA_real_,
    dra_arcsec_h = sb_as_number(col(k[["dra"]])), ddec_arcsec_h = sb_as_number(col(k[["ddec"]]))
  )
  if (anyNA(objects$ra_deg) || anyNA(objects$dec_deg)) return(fail("a position did not parse"))
  list(ok = TRUE, objects = objects, note = "")
}

# sb_window_match() of R/skybot.R with the fallback of Amendment 1b: an object without rates of motion
# is tested at the mid-time only, with `radius_no_rates` (42 + about 36 arcseconds). `no_rates` flags them.
jpl_window_match <- function(objects, star_ra, star_dec, half_hours, v_lim, radius, radius_no_rates) {
  has <- is.finite(objects$dra_arcsec_h) & is.finite(objects$ddec_arcsec_h)
  vl <- rep_len(v_lim, nrow(objects)) # one limit, or one per object (Amendment 2)
  a <- dplyr::mutate(sb_window_match(objects[has, , drop = FALSE], star_ra, star_dec, half_hours, vl[has], radius),
                     no_rates = logical(sum(has)), v_lim = vl[has])
  b <- dplyr::mutate(sb_window_match(objects[!has, , drop = FALSE], star_ra, star_dec, half_hours, vl[!has], radius_no_rates),
                     no_rates = rep(TRUE, sum(!has)), v_lim = vl[!has])
  dplyr::bind_rows(a, b)
}
