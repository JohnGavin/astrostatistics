# Stellar radius and verdict for one star the by-eye check could not judge
# (plans/0016-tic-713222452.md, ISSUES.md #17). Catalogue values are read by the
# fetch functions below (TIC at MAST, Gaia DR3 TAP, ExoFOP tables); the
# companion radius reuses radius_from_depth() of R/control.R; the verdict
# follows the criteria table of the plan. The settings come in as arguments
# (cfg_followup), never CONFIG. The query text lives in config.R only.
#
# Every fetch returns list(data, queries): `data` has a `status` and a
# `message`, `queries` one row per request (address, HTTP status, outcome).
# Status words: ok (read, found), not_found (read, the catalogue has no such
# row), request_failed, bad_reply, skipped (an earlier request failed). A
# failed request is never reported as "not in the catalogue".

FOLLOWUP <- list(
  n_sigma = 2, # a size class needs the radius +/- this many errors on one side
  degenerate_rjup_min = 0.8, # gas giants, brown dwarfs and low-mass stars all lie in 0.8 to 2 R_Jup
  ruwe_max = 1.4, # RUWE above this: the single-star astrometric fit is poor
  eb_bit = 4L # Gaia non_single_star: bit 4 = eclipsing binary
)

# IAU 2015 nominal values (Resolution B3, Prsa et al. 2016, arXiv:1510.07674)
# and the Gaia G absolute magnitude of the Sun (Casagrande and VandenBerg 2018,
# rounded). These constants are the one home of every solar and Jovian size in
# the code (ISSUES.md #20); no other file types them.
GM_SUN_M3_S2 <- 1.3271244e20
R_SUN_M <- 6.957e8
# Nominal EQUATORIAL Jupiter radius (7.1492e7 m, IAU 2015 B3). The equatorial
# radius is the convention of the IAU nominal set, astropy (R_jup) and the
# exoplanet literature, which quote radii in "Jupiter radii" this way. Until
# ISSUES.md #20 the code used a typed ratio with no citation, which matches
# Jupiter's MEAN radius (69,911 km) over a solar radius of about 6.96e8 m, a
# different quantity; it made every Jupiter-radius figure about 2% off.
R_JUP_M <- 7.1492e7
# Nominal EQUATORIAL Earth radius (6.3781e6 m, IAU 2015 Resolution B3), the
# convention of astropy (R_earth). Until ISSUES.md #22 the ratio below was a
# typed quotient of the two radii in kilometres in R/control.R, same value.
R_EARTH_M <- 6.3781e6
TEFF_SUN_K <- 5772
M_G_SUN <- 4.67
# Jupiter radii in solar radii: derived, never typed (ISSUES.md #20).
RJUP_IN_RSUN <- R_JUP_M / R_SUN_M
# Earth radii per solar radius: derived, never typed (ISSUES.md #22).
SOLAR_TO_EARTH_RADII <- R_SUN_M / R_EARTH_M

QUERY_COLUMNS <- c("purpose", "url", "detail", "http_status", "status", "message", "n_rows")

# ---- HTTP -----------------------------------------------------------------------------------
# One request with retries. `post`: a named list of form fields (NULL = GET).
# Retries on a network error, HTTP 5xx and 429; a client error will not change.
# cfg: followup_tries, followup_retry_wait_s, download_timeout_s. Returns
# list(ok, http_status, text, message).
followup_http <- function(url, post = NULL, cfg) {
  msg <- NA_character_
  code <- NA_integer_
  for (i in seq_len(cfg$followup_tries)) {
    h <- curl::new_handle(timeout = cfg$download_timeout_s, followlocation = TRUE)
    if (!is.null(post)) {
      body <- paste0(names(post), "=", vapply(post, curl::curl_escape, character(1)), collapse = "&")
      curl::handle_setopt(h, postfields = body)
    }
    res <- tryCatch(curl::curl_fetch_memory(url, handle = h), error = function(e) e)
    retry <- TRUE
    if (inherits(res, "error")) {
      msg <- conditionMessage(res)
      code <- NA_integer_
    } else {
      code <- as.integer(res$status_code)
      # a file:// address (used by the tests) reports status 0
      if (code == 200L || (startsWith(url, "file://") && code == 0L)) {
        txt <- tryCatch(rawToChar(res$content), error = function(e) e)
        if (inherits(txt, "error")) {
          return(list(ok = FALSE, http_status = code, text = NA_character_,
                      message = paste("reply is not text:", conditionMessage(txt))))
        }
        Encoding(txt) <- "UTF-8"
        return(list(ok = TRUE, http_status = code, text = txt, message = NA_character_))
      }
      msg <- paste("HTTP", code)
      retry <- code >= 500L || code == 429L
    }
    if (!retry) break
    if (i < cfg$followup_tries) Sys.sleep(cfg$followup_retry_wait_s)
  }
  list(ok = FALSE, http_status = code, text = NA_character_, message = msg)
}

query_row <- function(purpose, url, detail = NA_character_, http_status = NA_integer_,
                      status, message = NA_character_, n_rows = NA_integer_) {
  tibble::tibble(purpose = purpose, url = url, detail = detail,
                 http_status = as.integer(http_status), status = status,
                 message = message, n_rows = as.integer(n_rows))
}

# Text with a CSV header -> list(status, message, data) with every column text.
# `need`: columns the header must have. A reply that is not CSV (an HTML error
# page, an empty body) is bad_reply with the start of what came back.
parse_csv_reply <- function(text, need) {
  bad <- function(msg) list(status = "bad_reply", message = msg, data = NULL)
  if (!is.character(text) || length(text) != 1L || is.na(text) || !nzchar(trimws(text))) {
    return(bad("the reply is empty"))
  }
  first <- sub("\r$", "", strsplit(text, "\n", fixed = TRUE)[[1]][1])
  header <- gsub('^"|"$', "", strsplit(first, ",", fixed = TRUE)[[1]])
  absent <- setdiff(need, header)
  if (length(absent) > 0) {
    return(bad(sprintf("the reply is not the expected CSV (lacks %s); it starts: %s",
                       paste(absent, collapse = ", "), substr(gsub("\\s+", " ", text), 1, 80))))
  }
  df <- tryCatch(
    utils::read.csv(text = text, colClasses = "character", na.strings = c("", "NA"),
                    check.names = FALSE, strip.white = TRUE, fill = TRUE),
    error = function(e) e
  )
  if (inherits(df, "error")) {
    return(bad(paste("the CSV cannot be read:", substr(conditionMessage(df), 1, 120))))
  }
  list(status = if (nrow(df) > 0) "ok" else "not_found",
       message = if (nrow(df) > 0) NA_character_ else "the reply has no rows", data = df)
}

# Text -> numbers; anything that is not a plain number is NA.
to_num <- function(x) {
  ok <- !is.na(x) & grepl("^[-+]?[0-9]*\\.?[0-9]+([eE][-+]?[0-9]+)?$", x)
  v <- rep(NA_real_, length(x))
  v[ok] <- as.numeric(x[ok])
  v
}

# A Gaia source id: digits only (they have 19, so never a number).
is_source_id <- function(x) {
  is.character(x) && length(x) == 1L && !is.na(x) && grepl("^[0-9]+$", x)
}

# Fill {name} placeholders. `values` are checked: ids are digits, table names
# are plain words, so a reply from a catalogue cannot inject query text.
adql_fill <- function(template, ...) {
  vals <- list(...)
  for (nm in names(vals)) {
    v <- vals[[nm]]
    ok <- if (nm == "id") is_source_id(v) else if (nm == "table") grepl("^[A-Za-z0-9_]+$", v) else TRUE
    if (!isTRUE(ok)) {
      cli::cli_abort("The query value {.field {nm}} is not safe to insert: {.val {v}}.")
    }
    template <- gsub(paste0("{", nm, "}"), v, template, fixed = TRUE)
  }
  template
}

# One ADQL query to the Gaia archive. Returns list(status, message, data, query).
adql_query <- function(adql, purpose, need, cfg) {
  resp <- followup_http(cfg$gaia_tap_url,
                        post = list(REQUEST = "doQuery", LANG = "ADQL", FORMAT = "csv", QUERY = adql),
                        cfg = cfg)
  mk <- function(status, message, data = NULL) {
    list(status = status, message = message, data = data,
         query = query_row(purpose, cfg$gaia_tap_url, adql, resp$http_status, status, message,
                           if (is.null(data)) NA_integer_ else nrow(data)))
  }
  if (!resp$ok) {
    return(mk("request_failed", resp$message))
  }
  p <- parse_csv_reply(resp$text, need)
  mk(p$status, p$message, p$data)
}

# ---- Gaia DR3 -------------------------------------------------------------------------------
# The DR3 source id for a DR2 id (the TIC carries the DR2 id): the closest
# match in the neighbourhood table. n_candidates > 1 is kept, not hidden.
fetch_gaia_ids <- function(dr2_id, cfg, tic_status = "ok") {
  out <- function(status, message, dr3 = NA_character_, n = 0L, ang = NA_real_, query = NULL) {
    list(data = tibble::tibble(dr2_source_id = as.character(dr2_id), dr3_source_id = dr3,
                               n_candidates = as.integer(n), angular_distance_mas = ang,
                               status = status, message = message),
         queries = if (is.null(query)) query_row("Gaia DR3 id", cfg$gaia_tap_url, status = status,
                                                message = message) else query)
  }
  if (!identical(tic_status, "ok")) {
    return(out("skipped", sprintf("the TIC request did not succeed (%s)", tic_status)))
  }
  if (is.na(dr2_id)) {
    return(out("not_found", "the TIC row has no Gaia id"))
  }
  if (!is_source_id(dr2_id)) {
    return(out("bad_reply", "the TIC Gaia id is not a whole-number string"))
  }
  q <- adql_query(adql_fill(cfg$gaia_adql_dr3_id, id = dr2_id), "Gaia DR3 id",
                  c("dr3_source_id", "angular_distance"), cfg)
  if (!q$status %in% c("ok")) {
    return(out(q$status, if (q$status == "not_found") "Gaia DR3 has no match for this DR2 id" else q$message,
               query = q$query))
  }
  d <- q$data
  d <- d[order(to_num(d$angular_distance)), , drop = FALSE]
  if (!is_source_id(d$dr3_source_id[1])) {
    return(out("bad_reply", "the DR3 source id in the reply is not a whole-number string", query = q$query))
  }
  out("ok", NA_character_, dr3 = d$dr3_source_id[1], n = nrow(d),
      ang = to_num(d$angular_distance[1]), query = q$query)
}

# Names the query columns have in the reply: the part after the dot, or after AS.
gaia_column_names <- function(cols) sub(".* ", "", sub("^\\w+\\.", "", cols))

# Astrophysical parameters of one DR3 source (radius, teff, logg, mass with
# bounds), RUWE, parallax, G and the non_single_star flag. LEFT JOIN: a star
# with no astrophysical-parameters row still returns its gaia_source row, with
# empty parameters.
fetch_gaia_params <- function(ids, cfg) {
  names_out <- gaia_column_names(cfg$gaia_param_columns)
  empty_vals <- stats::setNames(rep(list(NA_real_), length(names_out)), names_out)
  empty_vals$ap_source_id <- NA_character_
  out <- function(status, message, vals = empty_vals, query = NULL) {
    list(data = tibble::as_tibble(c(list(status = status, message = message), vals)),
         queries = if (is.null(query)) query_row("Gaia DR3 parameters", cfg$gaia_tap_url, status = status,
                                                message = message) else query)
  }
  if (!identical(ids$status, "ok")) {
    st <- if (identical(ids$status, "not_found")) "not_found" else "skipped"
    return(out(st, sprintf("no DR3 source id (%s: %s)", ids$status, ids$message)))
  }
  adql <- adql_fill(cfg$gaia_adql_params, id = ids$dr3_source_id,
                    columns = paste(cfg$gaia_param_columns, collapse = ", "))
  q <- adql_query(adql, "Gaia DR3 parameters", c("source_id", names_out), cfg)
  if (!identical(q$status, "ok")) {
    return(out(q$status, q$message, query = q$query))
  }
  r <- q$data[1, , drop = FALSE]
  vals <- stats::setNames(lapply(names_out, function(n) to_num(r[[n]])), names_out)
  vals$ap_source_id <- r$ap_source_id
  out("ok", NA_character_, vals, q$query)
}

# Is the star a row of each Gaia variability table? One request per table; a
# failed one is its own row, so a failure never reads as "not variable".
# class_name: the classifier's best class when the table has one.
fetch_gaia_vari <- function(ids, cfg) {
  one <- function(table) {
    purpose <- paste("Gaia DR3", table)
    row <- function(status, message, n = NA_integer_, class = NA_character_, query = NULL) {
      list(data = tibble::tibble(table = table, status = status, message = message,
                                 n_rows = as.integer(n), class_name = class),
           queries = if (is.null(query)) query_row(purpose, cfg$gaia_tap_url, status = status,
                                                   message = message) else query)
    }
    if (!identical(ids$status, "ok")) {
      st <- if (identical(ids$status, "not_found")) "not_found" else "skipped"
      return(row(st, sprintf("no DR3 source id (%s: %s)", ids$status, ids$message)))
    }
    q <- adql_query(adql_fill(cfg$gaia_adql_vari, table = table, id = ids$dr3_source_id),
                    purpose, "source_id", cfg)
    if (q$status == "request_failed" || q$status == "bad_reply") {
      return(row(q$status, q$message, query = q$query))
    }
    n <- if (is.null(q$data)) 0L else nrow(q$data)
    cls <- if (n > 0 && "best_class_name" %in% names(q$data)) q$data$best_class_name[1] else NA_character_
    row(q$status, q$message, n, cls, q$query)
  }
  parts <- lapply(cfg$gaia_vari_tables, one)
  list(data = dplyr::bind_rows(lapply(parts, `[[`, "data")),
       queries = dplyr::bind_rows(lapply(parts, `[[`, "queries")))
}

# ---- ExoFOP ---------------------------------------------------------------------------------
# Is the TIC id a row of the TOI table, of the CTOI table? Each table is
# downloaded whole (table_rows shows it was not empty) and the id looked up.
fetch_exofop <- function(tic_id, cfg) {
  id <- sprintf("%.0f", tic_id)
  one <- function(list_name, url, name_col) {
    purpose <- paste("ExoFOP", list_name, "table")
    row <- function(status, message, rows = NA_integer_, hit = NA, disp = NA_character_,
                    name = NA_character_, http = NA_integer_) {
      list(data = tibble::tibble(list = list_name, status = status, message = message,
                                 table_rows = as.integer(rows), in_list = hit,
                                 disposition = disp, name = name),
           queries = query_row(purpose, url, NA_character_, http, status, message, rows))
    }
    resp <- followup_http(url, post = NULL, cfg = cfg)
    if (!resp$ok) {
      return(row("request_failed", resp$message, http = resp$http_status))
    }
    p <- parse_csv_reply(resp$text, "TIC ID")
    if (!identical(p$status, "ok")) {
      return(row(if (p$status == "not_found") "bad_reply" else p$status,
                 if (p$status == "not_found") "the table has no rows" else p$message,
                 http = resp$http_status))
    }
    hit <- p$data[!is.na(p$data[["TIC ID"]]) & p$data[["TIC ID"]] == id, , drop = FALSE]
    pick <- function(col) if (nrow(hit) > 0 && col %in% names(hit)) hit[[col]][1] else NA_character_
    disp <- c(pick("TFOPWG Disposition"), pick("User Disposition"))
    disp <- if (all(is.na(disp))) NA_character_ else disp[!is.na(disp)][1]
    row("ok", NA_character_, nrow(p$data), nrow(hit) > 0, disp, pick(name_col), resp$http_status)
  }
  parts <- list(one("TOI", cfg$exofop_toi_url, "TOI"), one("CTOI", cfg$exofop_ctoi_url, "CTOI"))
  list(data = dplyr::bind_rows(lapply(parts, `[[`, "data")),
       queries = dplyr::bind_rows(lapply(parts, `[[`, "queries")))
}

# ---- the measured signal --------------------------------------------------------------------
# The star's signal of the given rank from the pipeline's tables, with the
# number of its events that have data.
pick_followup_signal <- function(signals, events, tic_id, rank) {
  s <- signals[signals$tic_id == tic_id & signals$rank == rank, , drop = FALSE]
  if (nrow(s) != 1L) {
    cli::cli_abort(c("x" = "Expected one rank-{rank} signal for TIC {sprintf('%.0f', tic_id)}, found {nrow(s)}.",
                     "i" = "The follow-up star must be a searched star of this sector."))
  }
  n <- count_events_with_data(s, events)$n_events_data
  tibble::tibble(tic_id = tic_id, rank = as.integer(rank), period_d = s$period, t0_btjd = s$t0,
                 duration_d = s$duration, depth = s$depth, depth_err = s$depth_err,
                 snr = s$snr, n_events_data = as.integer(n))
}

# ---- physics --------------------------------------------------------------------------------
# Star mass in solar masses from log g (cgs) and radius (solar radii):
# M = g R^2 / (G M_sun), with G M_sun nominal.
mass_from_logg <- function(logg, rstar_rsun) {
  if (!all(is.finite(c(logg, rstar_rsun))) || rstar_rsun <= 0) {
    return(NA_real_)
  }
  10^(logg - 2) * (rstar_rsun * R_SUN_M)^2 / GM_SUN_M3_S2
}

# Duration (days) of a central transit (impact parameter 0) on a circular
# orbit: T = P / pi asin((R* + Rc) / a), a from Kepler's third law with the
# star's mass (the companion's mass is neglected). Radii in solar radii, mass
# in solar masses. NA when an input is missing or the orbit is inside the star.
transit_duration_d <- function(period_d, rstar, mass, rcomp) {
  if (!all(is.finite(c(period_d, rstar, mass, rcomp))) || period_d <= 0 || rstar <= 0 || mass <= 0 ||
      rcomp < 0) {
    return(NA_real_)
  }
  a_rsun <- (GM_SUN_M3_S2 * mass * (period_d * 86400)^2 / (4 * pi^2))^(1 / 3) / R_SUN_M
  ratio <- (rstar + rcomp) / a_rsun
  if (ratio >= 1) {
    return(NA_real_)
  }
  period_d / pi * asin(ratio)
}

# Gaia absolute magnitude from G and the parallax (mas), no extinction
# correction (so the star is at least this bright) and no parallax zero-point
# correction. Error from the parallax error alone.
absolute_mag_g <- function(g_mag, parallax_mas, parallax_err_mas) {
  if (!all(is.finite(c(g_mag, parallax_mas, parallax_err_mas))) || parallax_mas <= 0) {
    return(list(mag = NA_real_, err = NA_real_))
  }
  list(mag = g_mag + 5 * log10(parallax_mas) - 10,
       err = 5 / log(10) * parallax_err_mas / parallax_mas)
}

# The star's radius for the companion: the first of Gaia FLAME, Gaia
# GSP-Phot, the TIC that has a radius. Error: half the interval between the
# lower and upper bound (the 16th and 84th percentiles) for the Gaia radii, the
# catalogue's own error for the TIC. `disagree`: FLAME and GSP-Phot both
# present with intervals that do not overlap.
followup_star_radius <- function(tic, params) {
  half <- function(lo, hi) if (all(is.finite(c(lo, hi)))) (hi - lo) / 2 else NA_real_
  fl <- list(source = "radius_flame", r = params$radius_flame,
             e = half(params$radius_flame_lower, params$radius_flame_upper),
             lo = params$radius_flame_lower, hi = params$radius_flame_upper)
  gs <- list(source = "radius_gspphot", r = params$radius_gspphot,
             e = half(params$radius_gspphot_lower, params$radius_gspphot_upper),
             lo = params$radius_gspphot_lower, hi = params$radius_gspphot_upper)
  ti <- list(source = "tic_rad", r = tic$tic_rad, e = tic$tic_e_rad, lo = NA_real_, hi = NA_real_)
  cand <- Filter(function(x) isTRUE(is.finite(x$r)), list(fl, gs, ti))
  disagree <- isTRUE(is.finite(fl$r) && is.finite(gs$r) && all(is.finite(c(fl$lo, fl$hi, gs$lo, gs$hi))) &&
                       (fl$hi < gs$lo || gs$hi < fl$lo))
  if (length(cand) == 0) {
    return(list(radius = NA_real_, err = NA_real_, source = NA_character_, other = NULL,
                disagree = FALSE))
  }
  pick <- cand[[1]]
  other <- if (disagree) (if (pick$source == "radius_flame") gs else fl) else NULL
  list(radius = pick$r, err = if (is.null(pick$e)) NA_real_ else pick$e, source = pick$source,
       other = other, disagree = disagree)
}

# Size class of a companion radius (Jupiter radii) with its error.
#   planet-sized: radius + n errors below the limit;
#   stellar companion: radius - n errors above it; otherwise spans.
size_class <- function(r_rjup, err_rjup, limit = INSPECT$rjup_max, n_sigma = FOLLOWUP$n_sigma) {
  if (!all(is.finite(c(r_rjup, err_rjup)))) {
    return(NA_character_)
  }
  if (r_rjup + n_sigma * err_rjup < limit) {
    "planet-sized"
  } else if (r_rjup - n_sigma * err_rjup > limit) {
    "stellar companion"
  } else {
    "spans"
  }
}

# ---- the verdict ----------------------------------------------------------------------------
FOLLOWUP_FAIL <- c("request_failed", "bad_reply", "skipped")

# The verdict of plans/0016, first row that applies. `f`: the one-row table of
# build_followup_row() without the verdict columns. Returns list(verdict, reason).
followup_verdict <- function(f) {
  lim <- INSPECT$rjup_max
  need <- c(tic = f$tic_status, `Gaia DR3 id` = f$ids_status, `Gaia DR3 parameters` = f$params_status,
            `Gaia vari_eclipsing_binary` = f$eb_status, `ExoFOP TOI table` = f$toi_status,
            `ExoFOP CTOI table` = f$ctoi_status)
  failed <- names(need)[need %in% FOLLOWUP_FAIL | (names(need) == "tic" & !need %in% "ok")]
  if (length(failed) > 0) {
    return(list(verdict = "indeterminate",
                reason = sprintf("a query failed: %s", paste(
                  sprintf("%s (%s)", failed, need[failed]), collapse = "; "))))
  }
  if (isTRUE(f$in_gaia_eb) || isTRUE(f$nss_eclipsing)) {
    return(list(verdict = "known eclipsing binary",
                reason = if (isTRUE(f$in_gaia_eb)) "the star is a row of Gaia DR3 vari_eclipsing_binary"
                else "Gaia DR3 non_single_star flags an eclipsing binary"))
  }
  if (isTRUE(f$in_toi) || isTRUE(f$in_ctoi)) {
    which_list <- if (isTRUE(f$in_toi)) sprintf("TOI %s (disposition %s)", f$toi_name, f$toi_disposition)
    else sprintf("CTOI %s (disposition %s)", f$ctoi_name, f$ctoi_disposition)
    return(list(verdict = "known TOI", reason = paste("ExoFOP lists the star as", which_list)))
  }
  if (!is.finite(f$rstar)) {
    gaia <- if (identical(f$params_status, "ok")) {
      sprintf("Gaia DR3 source %s has no FLAME or GSP-Phot radius (astrophysical-parameters row %s)",
              f$gaia_dr3_id, if (is.na(f$ap_source_id)) "absent" else "present")
    } else {
      sprintf("Gaia DR3 has no parameters for this star (%s)", f$params_status)
    }
    return(list(verdict = "indeterminate",
                reason = sprintf("no stellar radius: the catalogues were read and have none (the TIC row has no radius; %s)",
                                 gaia)))
  }
  cls <- size_class(f$radius_rjup, f$radius_err_rjup)
  if (is.na(cls)) {
    return(list(verdict = "indeterminate",
                reason = "the companion radius or its error cannot be computed (a missing error or a non-positive depth)"))
  }
  if (isTRUE(f$radius_disagree)) {
    cls2 <- size_class(f$radius_alt_rjup, f$radius_alt_err_rjup)
    if (!identical(cls, cls2)) {
      return(list(verdict = "indeterminate",
                  reason = sprintf("the two Gaia radii disagree and give different classes (%s with %s, %s with %s)",
                                   cls, f$rstar_source, cls2, f$rstar_alt_source)))
    }
  }
  why <- sprintf("companion radius %.2f +/- %.2f Jupiter radii (stellar radius %.3f from %s)",
                 f$radius_rjup, f$radius_err_rjup, f$rstar, f$rstar_source)
  switch(cls,
    `planet-sized` = list(verdict = "planet-sized (< 2 Jupiter radii)",
                          reason = sprintf("%s; upper end of the %s-error interval is below %s Jupiter radii", why, FOLLOWUP$n_sigma, lim)),
    `stellar companion` = list(verdict = "stellar companion (> 2 Jupiter radii)",
                               reason = sprintf("%s; lower end of the %s-error interval is above %s Jupiter radii", why, FOLLOWUP$n_sigma, lim)),
    list(verdict = "indeterminate",
         reason = sprintf("%s; the %s-error interval spans %s Jupiter radii", why, FOLLOWUP$n_sigma, lim))
  )
}

# ---- the table ------------------------------------------------------------------------------
# One row: the measured signal, the catalogue facts (each with its query
# status), the derived companion and the verdict. tic: fetch_tic_stellar()'s
# row; ids, params, vari, exofop: the `data` of the fetch functions.
build_followup_row <- function(signal, tic, ids, params, vari, exofop) {
  eb <- vari[vari$table == "vari_eclipsing_binary", , drop = FALSE]
  toi <- exofop[exofop$list == "TOI", , drop = FALSE]
  ctoi <- exofop[exofop$list == "CTOI", , drop = FALSE]
  st <- function(x) if (nrow(x) == 0) "skipped" else x$status[1]
  vari_text <- if (nrow(vari) == 0) NA_character_ else paste(
    vari$table, ifelse(vari$status %in% c("ok", "not_found"), vari$n_rows, vari$status), sep = "=", collapse = "; ")
  classes <- vari$class_name[!is.na(vari$class_name)]
  nss <- params$non_single_star

  rs <- followup_star_radius(tic, params)
  c_ratio <- tic$tic_contratio
  dilution <- is.finite(c_ratio) && c_ratio >= 0
  scale <- if (dilution) 1 + c_ratio else 1
  depth_c <- signal$depth * scale
  depth_err_c <- signal$depth_err * scale
  core <- radius_from_depth(depth_c, depth_err_c, rs$radius, rs$err)
  r_rsun <- core$radius_rsun
  r_err_rsun <- r_rsun * core$rel_err
  rjup <- r_rsun / RJUP_IN_RSUN
  rjup_err <- r_err_rsun / RJUP_IN_RSUN
  alt <- rs$other
  alt_core <- if (is.null(alt)) list(radius_rsun = NA_real_, rel_err = NA_real_) else
    radius_from_depth(depth_c, depth_err_c, alt$r, alt$e)

  m_logg <- mass_from_logg(params$logg_gspphot, rs$radius)
  mass <- if (is.finite(m_logg)) m_logg else if (is.finite(params$mass_flame)) params$mass_flame else
    if (is.finite(rs$radius)) rs$radius^0.8 else NA_real_
  mass_source <- if (is.finite(m_logg)) "logg_gspphot" else if (is.finite(params$mass_flame)) "mass_flame" else
    if (is.finite(rs$radius)) "R^0.8 relation" else NA_character_
  t_exp <- transit_duration_d(signal$period_d, rs$radius, mass, r_rsun)

  mg <- absolute_mag_g(params$phot_g_mean_mag, params$parallax, params$parallax_error)
  lum_g <- if (is.finite(mg$mag)) 10^(-0.4 * (mg$mag - M_G_SUN)) else NA_real_
  rmax <- if (depth_c > 0) INSPECT$rjup_max * RJUP_IN_RSUN / sqrt(depth_c) else NA_real_
  t_need <- if (is.finite(lum_g) && is.finite(rmax)) TEFF_SUN_K * (lum_g / rmax^2)^0.25 else NA_real_

  row <- tibble::tibble(
    signal,
    tic_status = tic$tic_status, tic_version = tic$tic_version, tic_rad = tic$tic_rad,
    tic_e_rad = tic$tic_e_rad, tic_teff = tic$tic_teff, tic_tmag = tic$tic_tmag,
    tic_contratio = c_ratio, tic_gaia_dr2_id = tic$tic_gaia_dr2_id,
    ids_status = ids$status, gaia_dr3_id = ids$dr3_source_id, n_dr3_candidates = ids$n_candidates,
    params_status = params$status, ap_source_id = params$ap_source_id,
    ruwe = params$ruwe, parallax_mas = params$parallax, parallax_err_mas = params$parallax_error,
    g_mag = params$phot_g_mean_mag, non_single_star = nss,
    teff_gspphot = params$teff_gspphot, logg_gspphot = params$logg_gspphot,
    mass_flame = params$mass_flame,
    radius_flame = params$radius_flame, radius_flame_lower = params$radius_flame_lower,
    radius_flame_upper = params$radius_flame_upper,
    radius_gspphot = params$radius_gspphot, radius_gspphot_lower = params$radius_gspphot_lower,
    radius_gspphot_upper = params$radius_gspphot_upper,
    eb_status = st(eb), in_gaia_eb = if (nrow(eb) == 0 || eb$status[1] %in% FOLLOWUP_FAIL) NA else eb$status[1] == "ok",
    nss_eclipsing = if (is.finite(nss)) bitwAnd(as.integer(nss), FOLLOWUP$eb_bit) > 0L else NA,
    vari_tables = vari_text, vari_classes = if (length(classes) == 0) NA_character_ else paste(classes, collapse = ";"),
    toi_status = st(toi), in_toi = if (nrow(toi) == 0) NA else toi$in_list[1],
    toi_name = if (nrow(toi) == 0) NA_character_ else toi$name[1],
    toi_disposition = if (nrow(toi) == 0) NA_character_ else toi$disposition[1],
    ctoi_status = st(ctoi), in_ctoi = if (nrow(ctoi) == 0) NA else ctoi$in_list[1],
    ctoi_name = if (nrow(ctoi) == 0) NA_character_ else ctoi$name[1],
    ctoi_disposition = if (nrow(ctoi) == 0) NA_character_ else ctoi$disposition[1],
    rstar = rs$radius, rstar_err = rs$err, rstar_source = rs$source,
    dilution_applied = dilution, depth_used = depth_c, depth_err_used = depth_err_c,
    radius_rsun = r_rsun, radius_err_rsun = r_err_rsun,
    radius_rjup = rjup, radius_err_rjup = rjup_err,
    radius_earth = r_rsun * SOLAR_TO_EARTH_RADII, radius_err_earth = r_err_rsun * SOLAR_TO_EARTH_RADII,
    photometry_degenerate = if (is.finite(rjup)) rjup >= FOLLOWUP$degenerate_rjup_min && rjup <= INSPECT$rjup_max else NA,
    radius_disagree = rs$disagree,
    rstar_alt_source = if (is.null(alt)) NA_character_ else alt$source,
    radius_alt_rjup = alt_core$radius_rsun / RJUP_IN_RSUN,
    radius_alt_err_rjup = alt_core$radius_rsun * alt_core$rel_err / RJUP_IN_RSUN,
    mass_msun = mass, mass_source = mass_source,
    expected_duration_d = t_exp,
    duration_ratio = if (is.finite(t_exp)) signal$duration_d / t_exp else NA_real_,
    duration_consistent = if (is.finite(t_exp)) signal$duration_d <= INSPECT$duration_factor * t_exp else NA,
    crude_duration_d = central_duration_d(signal$period_d, rs$radius),
    rstar_max_planet_rsun = rmax,
    abs_mag_g = mg$mag, abs_mag_g_err = mg$err, lum_g_lsun = lum_g, teff_needed_k = t_need,
    ruwe_high = if (is.finite(params$ruwe)) params$ruwe > FOLLOWUP$ruwe_max else NA
  )
  v <- followup_verdict(as.list(row))
  row$verdict <- v$verdict
  row$verdict_reason <- v$reason
  row
}

# Everything for the plan: list(result = the one-row table, queries = every
# request with its status). tic_query: the TIC request has no HTTP status of
# its own (fetch_tic_stellar() reads a reply only on HTTP 200).
build_followup_tables <- function(signal, tic, ids, params, vari, exofop, cfg) {
  tic_http <- if (tic$tic_status %in% c("ok", "not_found", "bad_reply")) 200L else {
    m <- regmatches(tic$tic_message, regexpr("[0-9]{3}", tic$tic_message))
    if (length(m) == 1L && grepl("^HTTP", tic$tic_message)) as.integer(m) else NA_integer_
  }
  queries <- dplyr::bind_rows(
    query_row("TIC row", cfg$tic_api_url, tic_request_json(cfg$followup_tic_id), tic_http,
              tic$tic_status, tic$tic_message, if (tic$tic_status == "ok") 1L else NA_integer_),
    ids$queries, params$queries, vari$queries, exofop$queries
  )
  list(result = build_followup_row(signal, tic, ids$data, params$data, vari$data, exofop$data),
       queries = queries[, QUERY_COLUMNS])
}

# ---- reporting ------------------------------------------------------------------------------
FOLLOWUP_REPORT <- c(
  "tic_id", "rank", "period_d", "duration_d", "depth", "depth_err", "snr", "n_events_data",
  "tic_version", "tic_status", "tic_rad", "tic_contratio", "tic_gaia_dr2_id", "gaia_dr3_id",
  "n_dr3_candidates", "ids_status", "params_status", "ap_source_id", "g_mag", "parallax_mas",
  "parallax_err_mas", "ruwe", "ruwe_high", "non_single_star", "teff_gspphot", "logg_gspphot",
  "mass_flame", "radius_flame", "radius_gspphot", "eb_status", "in_gaia_eb", "nss_eclipsing",
  "vari_tables", "vari_classes", "toi_status", "in_toi", "toi_disposition", "ctoi_status",
  "in_ctoi", "ctoi_disposition", "rstar", "rstar_err", "rstar_source", "dilution_applied",
  "depth_used", "radius_rsun", "radius_rjup", "radius_err_rjup", "radius_earth",
  "radius_err_earth", "photometry_degenerate", "mass_msun", "mass_source",
  "expected_duration_d", "duration_ratio", "duration_consistent", "crude_duration_d",
  "rstar_max_planet_rsun", "abs_mag_g", "abs_mag_g_err", "lum_g_lsun", "teff_needed_k"
)

# The one-row table in long form (tic_id, quantity, value as text) for the plan.
followup_result_long <- function(result) {
  d <- as.data.frame(result)
  # whole numbers (a TIC id) in full; other numbers to 6 significant digits; a
  # missing value stays missing (an empty cell), not the text "NA"
  txt <- function(x) {
    if (is.na(x)) {
      NA_character_
    } else if (is.numeric(x) && x == round(x)) {
      sprintf("%.0f", x)
    } else if (is.numeric(x)) {
      format(signif(x, 6), trim = TRUE, scientific = FALSE)
    } else {
      as.character(x)
    }
  }
  keep <- intersect(FOLLOWUP_REPORT, names(d))
  tibble::tibble(quantity = keep,
                 value = vapply(keep, function(q) txt(d[[q]][1]), character(1), USE.NAMES = FALSE))
}

followup_verdict_table <- function(result) {
  tibble::tibble(verdict = result$verdict, reason = result$verdict_reason)
}
