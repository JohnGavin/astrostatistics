# Known minor planets at the flipped events of the top stars (plans/0022-flipped-tail.md, Amendment 1, H7).
# Pure functions plus one thin network wrapper. The service is the IMCCE SkyBoT cone search (the
# known solar system objects inside a circle on the sky at an epoch). The HTTP call is the argument
# `fetch_fn` of sb_fetch_cached(), so tests use fakes and never reach the network.
# Our own client, written from the service documentation (the "conesearch" and "howto" pages).

SB_BASE_URL <- "https://ssp.imcce.fr/webservices/skybot/api/conesearch.php"
SB_TT_MINUS_UTC_S <- 69.184 # seconds: 37 s of leap seconds + 32.184 s, in the year of the data

# ---- time -------------------------------------------------------------------------------------

# QLP TIME is BTJD = BJD_TDB - 2457000. The request epoch is JD in UTC: add 2457000 and subtract
# TT - UTC. The barycentric light-time correction (up to 8.3 min) is not applied (see the plan).
sb_btjd_to_jd <- function(btjd) {
  btjd + 2457000 - SB_TT_MINUS_UTC_S / 86400
}

# ---- magnitude rule ---------------------------------------------------------------------------

# V_LIM of the plan: the faintest asteroid that could have made a brightening of relative depth
# `depth` on a star of TESS magnitude `tessmag`, with `margin` magnitudes of allowance, and never
# fainter than `cap`. A depth that is not a positive number gives the cap.
sb_v_limit <- function(tessmag, depth, margin = 1.5, cap = 20) {
  ok <- is.finite(depth) & depth > 0
  v <- rep(cap, length(ok))
  mag <- rep_len(tessmag, length(ok))
  v[ok] <- mag[ok] - 2.5 * log10(depth[ok]) + margin
  v[!is.finite(v)] <- cap
  pmin(v, cap)
}

# ---- request ----------------------------------------------------------------------------------

# The fixed request of the plan. `jd` keeps all its digits; the observer code is URL-encoded
# ("@tess" -> "%40tess").
#
# `filter` is the position-error filter in arcseconds (objects with a larger error are not returned). It
# is 120 for Amendments 1 and 2 (the service default); Amendment 4 sends a looser value.
sb_request_url <- function(jd, ra, dec, radius = 300, observer = "@tess", base = SB_BASE_URL, filter = 120) {
  if (!is.numeric(filter) || length(filter) != 1L || !is.finite(filter) || filter <= 0) {
    cli::cli_abort(c("x" = "The position-error {.arg filter} must be one positive number of arcseconds.",
                     "i" = "Got {.val {filter}}."))
  }
  num <- function(x) format(x, digits = 15, scientific = FALSE, trim = TRUE)
  q <- c(`-ep` = num(jd), `-ra` = num(ra), `-dec` = num(dec), `-rs` = num(radius), `-mime` = "json",
         `-output` = "basic", `-observer` = utils::URLencode(observer, reserved = TRUE), `-filter` = num(filter),
         `-objFilter` = "100", `-refsys` = "EQJ2000", `-from` = "flipcheck")
  paste0(base, "?", paste(names(q), q, sep = "=", collapse = "&"))
}

# ---- response ---------------------------------------------------------------------------------

# Character to number; NA where the text is not a plain number (checked with a pattern, so no
# warning is hidden).
sb_as_number <- function(x) {
  ok <- !is.na(x) & grepl("^[-+]?([0-9]+[.]?[0-9]*|[.][0-9]+)([eE][-+]?[0-9]+)?$", trimws(x))
  out <- rep(NA_real_, length(x))
  out[ok] <- as.numeric(trimws(x[ok]))
  out
}

# "05 28 12.5" or "-14:30:36" (hours or degrees, minutes, seconds) -> decimal, times `factor`
# (15 for hours of right ascension, 1 for degrees). The sign of the first field applies to all
# three, so "-00 30 00" is -0.5. NA when it does not parse.
sb_sexagesimal <- function(x, factor) {
  one <- function(s) {
    s <- trimws(s)
    neg <- startsWith(s, "-")
    p <- sb_as_number(strsplit(sub("^[+-]", "", s), "[ :]+")[[1]])
    if (length(p) != 3L || anyNA(p)) return(NA_real_)
    (if (neg) -1 else 1) * (p[1] + p[2] / 60 + p[3] / 3600) * factor
  }
  vapply(x, one, numeric(1), USE.NAMES = FALSE)
}

# Fields every object must have. The service documentation names the position keys "RA (hour)" and
# "DEC (deg)"; the service itself (checked 2026-11-04) sends "RA (hms)" and "DEC (dms)". Either is read.
SB_FIELDS <- c("Name", "VMag (mag)", "Err (arcsec)", "dRA (arcsec/h)", "dDEC (arcsec/h)")
SB_RA_KEYS <- c("RA (hour)", "RA (hms)")
SB_DEC_KEYS <- c("DEC (deg)", "DEC (dms)")

# One response body (output = basic, mime = json). Returns list(ok, objects, note). An empty body or
# an empty list is "no object" (ok, zero rows). Anything else that is not a list of objects with
# the documented fields is a failure (ok = FALSE, a note), never "no object".
sb_parse_response <- function(body) {
  empty <- tibble::tibble(num = character(), name = character(), ra_deg = numeric(), dec_deg = numeric(),
                          class = character(), vmag = numeric(), err_arcsec = numeric(),
                          dra_arcsec_h = numeric(), ddec_arcsec_h = numeric())
  fail <- function(note) list(ok = FALSE, objects = empty, note = note)
  if (length(body) != 1L || is.na(body)) return(fail("no body"))
  if (!nzchar(trimws(body))) return(list(ok = TRUE, objects = empty, note = ""))
  j <- tryCatch(jsonlite::fromJSON(body, simplifyVector = FALSE), error = function(e) e)
  if (inherits(j, "error")) return(fail("body is not JSON"))
  if (!is.list(j)) return(fail("body is JSON but not a list of objects"))
  if (length(j) == 0L) return(list(ok = TRUE, objects = empty, note = ""))
  if (!is.null(names(j)) || !all(vapply(j, is.list, logical(1)))) {
    # the service answers an error as one object with flag -1 and a message (HTTP 200)
    msg <- if (!is.null(names(j)) && is.character(j$message) && length(j$message) == 1L) substr(j$message, 1L, 200L) else ""
    return(fail(if (nzchar(msg)) paste("service error:", msg) else "body is not a list of objects"))
  }
  pick <- function(keys) {
    k <- keys[vapply(keys, function(f) all(vapply(j, function(o) f %in% names(o), logical(1))), logical(1))]
    if (length(k) == 0L) NA_character_ else k[1]
  }
  ra_key <- pick(SB_RA_KEYS)
  dec_key <- pick(SB_DEC_KEYS)
  has <- vapply(j, function(o) all(SB_FIELDS %in% names(o)), logical(1))
  if (!all(has) || is.na(ra_key) || is.na(dec_key)) return(fail("an object lacks a documented field"))
  get <- function(f) lapply(j, function(o) o[[f]])
  num <- function(f) sb_as_number(vapply(get(f), function(v) if (is.null(v)) NA_character_ else as.character(v), character(1)))
  chr <- function(f) vapply(get(f), function(v) if (is.null(v)) "" else as.character(v), character(1))
  objects <- tibble::tibble(
    num = chr("Num"), # absent for an unnumbered object
    name = chr("Name"),
    ra_deg = sb_sexagesimal(chr(ra_key), 15), dec_deg = sb_sexagesimal(chr(dec_key), 1),
    class = chr("Class"),
    vmag = num("VMag (mag)"), err_arcsec = num("Err (arcsec)"),
    dra_arcsec_h = num("dRA (arcsec/h)"), ddec_arcsec_h = num("dDEC (arcsec/h)")
  )
  if (anyNA(objects$ra_deg) || anyNA(objects$dec_deg)) return(fail("a position did not parse"))
  list(ok = TRUE, objects = objects, note = "")
}

# ---- match ------------------------------------------------------------------------------------

# For the objects of one response: the closest approach (arcsec) to the star of each object's
# straight track over the window [-half_hours, +half_hours] around the epoch (tangent plane of the
# star; the motion columns are arcsec per hour, dRA already times cos dec). `near`: within
# `radius`; `hit`: near AND bright enough (vmag at most v_lim; a missing vmag is not bright).
sb_window_match <- function(objects, star_ra, star_dec, half_hours, v_lim, radius = 42) {
  n <- nrow(objects)
  if (n == 0L) {
    return(dplyr::mutate(objects, dist_arcsec = numeric(), near = logical(), hit = logical()))
  }
  dra <- ((objects$ra_deg - star_ra + 180) %% 360) - 180
  x0 <- dra * cos(star_dec * pi / 180) * 3600
  y0 <- (objects$dec_deg - star_dec) * 3600
  vx <- ifelse(is.finite(objects$dra_arcsec_h), objects$dra_arcsec_h, 0)
  vy <- ifelse(is.finite(objects$ddec_arcsec_h), objects$ddec_arcsec_h, 0)
  v2 <- vx^2 + vy^2
  t_star <- ifelse(v2 > 0, -(x0 * vx + y0 * vy) / pmax(v2, .Machine$double.xmin), 0)
  t <- pmin(pmax(t_star, -half_hours), half_hours)
  dist <- sqrt((x0 + vx * t)^2 + (y0 + vy * t)^2)
  near <- dist <= radius
  bright <- is.finite(objects$vmag) & objects$vmag <= v_lim
  dplyr::mutate(objects, dist_arcsec = dist, near = near, hit = near & bright)
}

# ---- network ----------------------------------------------------------------------------------

# One GET of `url` through `fetch_fn(url)` -> list(status, body). A file at `path` is the cached
# answer and is returned without a request. Otherwise up to length(waits) + 1 attempts, sleeping
# `waits` seconds between them; an attempt succeeds when the status is 200 and `accept(body)` is
# TRUE. Only a success is written to `path`. Returns list(ok, status, body, from_cache, attempts, note).
sb_fetch_cached <- function(url, path, fetch_fn, sleep_fn = Sys.sleep, waits = c(5, 15),
                            accept = function(body) TRUE) {
  if (file.exists(path)) {
    body <- if (file.size(path) == 0L) "" else paste(readLines(path, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
    return(list(ok = TRUE, status = 200L, body = body, from_cache = TRUE, attempts = 0L, note = ""))
  }
  status <- NA_integer_
  note <- ""
  for (k in seq_len(length(waits) + 1L)) {
    r <- tryCatch(fetch_fn(url), error = function(e) e)
    if (inherits(r, "error")) {
      status <- NA_integer_
      note <- substr(conditionMessage(r), 1L, 200L)
    } else {
      status <- as.integer(r$status)
      # HTTP 204 (no content) is how the service says "no object in the cone": an answer, an empty body
      body <- if (identical(status, 204L)) "" else r$body
      if (status %in% c(200L, 204L) && isTRUE(accept(body))) {
        dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
        writeLines(body, path, useBytes = TRUE)
        return(list(ok = TRUE, status = status, body = body, from_cache = FALSE, attempts = k, note = ""))
      }
      note <- if (identical(status, 200L)) "HTTP 200 but the body was not usable" else paste("HTTP", status)
    }
    if (k <= length(waits)) sleep_fn(waits[k])
  }
  list(ok = FALSE, status = status, body = NA_character_, from_cache = FALSE, attempts = length(waits) + 1L, note = note)
}

# The real HTTP call: a GET with timeouts, no token, no upload. Returns list(status, body).
sb_default_fetch <- function(url) {
  h <- curl::new_handle(followlocation = TRUE, connecttimeout = 20, timeout = 45, useragent = "flipcheck (research, polite)")
  res <- curl::curl_fetch_memory(url, h)
  list(status = as.integer(res$status_code), body = rawToChar(res$content[res$content != as.raw(0)]))
}

# ---- decision ---------------------------------------------------------------------------------

# The decision rule of Amendment 1 (thresholds are arguments; the defaults are Amendment 1's, Amendment 2
# passes its own through ab_decide()). `counts`: one row for each of TOP, CTRL, SHIFT with n_requests,
# n_failed, n_hit (hits among the answered). Returns one row: the shares q_*, the failure shares, the
# one-sided Fisher exact p-values of TOP against CTRL and against SHIFT, and the verdict.
sb_decide <- function(counts, top_min = 0.50, ctrl_max = 0.15, shift_max = 0.15) {
  cond <- c("TOP", "CTRL", "SHIFT")
  if (!all(cond %in% counts$condition)) {
    cli::cli_abort("The decision needs a row for each condition (TOP, CTRL, SHIFT).")
  }
  g <- function(x, col) counts[[col]][match(x, counts$condition)]
  req <- g(cond, "n_requests")
  fail <- g(cond, "n_failed")
  hit <- g(cond, "n_hit")
  ans <- req - fail
  names(req) <- names(fail) <- names(hit) <- names(ans) <- cond
  q <- ifelse(ans > 0, hit / pmax(ans, 1), NA_real_)
  fail_all <- sum(fail) / sum(req)
  fail_top <- fail[["TOP"]] / req[["TOP"]]
  fisher <- function(other) {
    if (ans[["TOP"]] == 0 || ans[[other]] == 0) return(NA_real_)
    stats::fisher.test(matrix(c(hit[["TOP"]], ans[["TOP"]] - hit[["TOP"]], hit[[other]], ans[[other]] - hit[[other]]),
                              nrow = 2L, byrow = TRUE), alternative = "greater")$p.value
  }
  p_c <- fisher("CTRL")
  p_s <- fisher("SHIFT")
  service_bad <- any(ans == 0) || fail_all > 0.10 || fail_top > 0.10
  verdict <- if (service_bad) {
    "INDETERMINATE (service)"
  } else if (q[["TOP"]] >= top_min && q[["CTRL"]] <= ctrl_max && q[["SHIFT"]] <= shift_max && p_c < 0.001 && p_s < 0.001) {
    "PASS"
  } else if (q[["TOP"]] < 0.25 || p_c >= 0.05 || p_s >= 0.05) {
    "FAIL"
  } else {
    "INDETERMINATE (separation)"
  }
  tibble::tibble(q_TOP = q[["TOP"]], q_CTRL = q[["CTRL"]], q_SHIFT = q[["SHIFT"]],
                 failed_share_all = fail_all, failed_share_TOP = fail_top,
                 p_top_vs_ctrl = p_c, p_top_vs_shift = p_s, verdict = verdict)
}
