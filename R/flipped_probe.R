# The Amendment 4 probe (plans/0022-flipped-tail.md, "Amendment 4 probe"): at most five SkyBoT requests that
# ask whether the service accepts a position-error filter of 300 arcseconds and whether it ever returns an
# object with an error above 120. Pure functions: the choice of the two windows from the cached answers of
# Amendment 4, the sequence of requests with the rule for the fifth, the classification of one response and the
# outcome. The HTTP call is an argument of the script (scripts/archive/amendment4_probe.R), so the tests never reach the
# network. No value is typed here: every number arrives as an argument from CONFIG_FLIPPED_TAIL (config.R).

# The two windows of the probe, chosen by a rule from the answered windows of Amendment 4.
# `win`: one row per answered window (tic_id, ra, dec, jd, n_response); `errs`: a list, one numeric vector of the
# position errors of that window's response objects (same order as `win`); `tight`: the tight filter (arcsec).
# X: the window with the most objects (ties: lower tic_id). Y: a window with at least two objects, one with an
# error above `tight` and one at or below it (ties: lower tic_id). Returns list(x, y) of row indices of `win`
# (NA when no window qualifies).
fp_pick_windows <- function(win, errs, tight) {
  if (nrow(win) != length(errs)) {
    cli::cli_abort("{.arg win} has {nrow(win)} rows but {.arg errs} has {length(errs)} entries.")
  }
  if (nrow(win) == 0L) return(list(x = NA_integer_, y = NA_integer_))
  x <- order(-win$n_response, win$tic_id)[1L]
  has_spread <- vapply(errs, function(e) {
    e <- e[is.finite(e)]
    length(e) >= 2L && any(e > tight) && any(e <= tight)
  }, logical(1))
  ok <- which(has_spread)
  y <- if (length(ok) == 0L) NA_integer_ else ok[order(win$tic_id[ok])[1L]]
  list(x = x, y = y)
}

# The first four requests of the probe, in order. `x`, `y`: one-row tables of the windows (ra, dec, jd, tic_id);
# `par`: CONFIG_FLIPPED_TAIL$ft_probe; `filter`: the filter of Amendment 4 (arcsec); `cone`: the cone radius of
# Amendments 1 to 4 (arcsec). Columns: label, window, tic_id, ra, dec, jd, filter, radius.
fp_plan <- function(x, y, par, filter, cone) {
  mk <- function(label, w, name, f, r) {
    tibble::tibble(label = label, window = name, tic_id = w$tic_id, ra = w$ra, dec = w$dec, jd = w$jd,
                   filter = f, radius = r)
  }
  dplyr::bind_rows(
    mk("P1", x, "X", filter, cone),
    mk("P2", y, "Y", filter, cone),
    mk("P3", y, "Y", par$filter_tight_arcsec, cone),
    mk("P4", x, "X", filter, par$radius_wide_arcsec)
  )
}

# The fifth request, from the first four. `plan`: fp_plan(); `usable`: logical, one per request made (P1 to P4).
# All four usable: the very large filter on the dense field with the wide cone. Otherwise a repeat, once, of the
# first request without a usable body (a missing value is not usable).
fp_fifth <- function(plan, usable, x, par) {
  usable <- usable %in% TRUE
  if (length(usable) != nrow(plan)) {
    cli::cli_abort("The fifth request needs the result of all {nrow(plan)} earlier requests.")
  }
  if (all(usable)) {
    return(tibble::tibble(label = "P5", window = "X", tic_id = x$tic_id, ra = x$ra, dec = x$dec, jd = x$jd,
                          filter = par$filter_large_arcsec, radius = par$radius_wide_arcsec))
  }
  first <- which(!usable)[1L]
  dplyr::mutate(plan[first, ], label = "P5")
}

# One response, classified. `status`: HTTP status (NA when the request itself failed); `body`: the raw body
# (NA when none); `error`: the transport error message or "". Returns one row: usable, filter_error (a service
# error whose message names the filter), n_objects, max_err, message (what the service or the transport said,
# cut to `note_max` characters; empty for a usable body). `par`: ft_service of config.R (the two HTTP statuses that
# carry an answer).
fp_classify <- function(status, body, error, par, note_max) {
  none <- function(msg, filter_error = FALSE) {
    tibble::tibble(usable = FALSE, filter_error = filter_error, n_objects = NA_integer_, max_err = NA_real_,
                   message = substr(msg, 1L, note_max))
  }
  if (nzchar(error)) return(none(paste("request failed:", error)))
  if (is.na(status) || !status %in% c(par$http_ok, par$http_empty)) {
    return(none(paste0("HTTP ", status, if (!is.na(body)) paste0(": ", body) else "")))
  }
  b <- if (identical(as.integer(status), par$http_empty)) "" else body
  p <- sb_parse_response(b, note_max)
  if (!isTRUE(p$ok)) {
    j <- tryCatch(jsonlite::fromJSON(b, simplifyVector = FALSE), error = function(e) NULL)
    full <- if (is.list(j) && !is.null(names(j)) && is.character(j$message) && length(j$message) == 1L) j$message else ""
    return(none(p$note, filter_error = nzchar(full) && grepl("filter", full, ignore.case = TRUE)))
  }
  e <- p$objects$err_arcsec
  tibble::tibble(usable = TRUE, filter_error = FALSE, n_objects = nrow(p$objects),
                 max_err = if (any(is.finite(e))) max(e[is.finite(e)]) else NA_real_, message = "")
}

# The outcome. `res`: one row per request made, with label, filter (arcsec), usable, filter_error, max_err;
# `at_filter`: the filter asked for in Amendments 4 (300); `err_bar`: the error (arcsec) that an object must
# exceed. Returns one row: outcome and the reason in words.
fp_outcome <- function(res, at_filter, err_bar) {
  at <- res$filter == at_filter
  row <- function(outcome, why) tibble::tibble(outcome = outcome, why = why)
  if (any(at & res$filter_error %in% TRUE)) {
    return(row("REJECTED", "a request with the looser filter came back as a filter error"))
  }
  above <- res$usable %in% TRUE & is.finite(res$max_err) & res$max_err > err_bar
  if (any(above)) {
    where <- paste(res$label[above], collapse = ", ")
    only_other <- !any(above & at)
    return(row("ACCEPTED-AND-WORKS",
               if (only_other) paste0("works only at another filter (", where, "); the looser filter itself is not shown")
               else paste0("an object with an error above the bar in ", where)))
  }
  if (any(at & res$usable %in% TRUE)) {
    return(row("ACCEPTED-NO-EFFECT", "usable bodies at the looser filter, none with an error above the bar"))
  }
  row("INDETERMINATE", "no usable body at the looser filter and no filter error")
}

# Do two bodies hold the same objects (number and name)? An unusable body never matches.
fp_same_objects <- function(a, b) {
  pa <- sb_parse_response(a)
  pb <- sb_parse_response(b)
  isTRUE(pa$ok) && isTRUE(pb$ok) && setequal(po_object_key(pa$objects), po_object_key(pb$objects))
}

# Is the tight filter live? `old`: the objects of P2 (same window, the looser filter, made in this probe);
# `new`: P3, its response at the tight filter. Live when an object with an error above `tight` is in `old` and
# absent from `new`, and every object of `new` is at or below `tight`. NA (not shown) when `new` is not usable,
# when P2 is not usable (`old_usable`), or when P2 holds no object with an error above `tight`: then the absence
# of such an object at P3 says nothing about the filter.
fp_liveness <- function(old, new, tight, usable, old_usable = TRUE) {
  if (!isTRUE(usable) || !isTRUE(old_usable)) return(NA)
  if (!any(old$err_arcsec > tight, na.rm = TRUE)) return(NA)
  dropped <- old$err_arcsec > tight & !(po_object_key(old) %in% po_object_key(new))
  any(dropped, na.rm = TRUE) && all(new$err_arcsec <= tight, na.rm = TRUE)
}

# Refuse to run the probe over an earlier run. `cache_dir`: the probe's cache directory; `log`: its request log
# (a header line, then one line per request). An earlier run left a logged request or a saved status: the probe's
# requests are made once, so a second run would send them again or overwrite the only copy of what the first one
# received. Returns TRUE invisibly when there is no earlier run; aborts, having written nothing, otherwise.
fp_guard_fresh <- function(cache_dir, log) {
  status <- list.files(cache_dir, pattern = "[.]status[.]txt$", full.names = TRUE)
  logged <- if (file.exists(log)) max(0L, length(readLines(log, warn = FALSE)) - 1L) else 0L
  if (length(status) > 0L || logged > 0L) {
    cli::cli_abort(c("x" = "An earlier probe run is in {.path {cache_dir}}: {length(status)} saved status file(s), {logged} logged request(s).",
                     "i" = "The probe's requests are made once. Nothing was requested and no file was written.",
                     "i" = "A repeat needs a new pre-registered amendment."))
  }
  invisible(TRUE)
}
