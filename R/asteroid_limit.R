# Brightness limit of a known minor planet that can make a flipped (brightening) event, derived from
# the physics of one event, not from any hit (plans/0022-flipped-tail.md, Amendment 2).
#
# An object of TESS magnitude T_obj crossing the aperture of a star of TESS magnitude T_star adds a
# fraction f = 10^(-0.4 (T_obj - T_star)) of the star's flux while it is inside. Over n_in binned points
# the box search measures an event signal-to-noise ratio (SNR) of  f * sqrt(n_in) / sigma,  where sigma is
# the per-point relative noise (R/bls.R, transit_events(); the same formula as BLS with one event).
# The faintest object that can reach a given SNR is therefore
#   T_lim = T_star - 2.5 log10( SNR * sigma / sqrt(n_in) ),   V_lim = T_lim + (V - T).
# This is a bound: it takes all the object's light into the aperture for the whole event, so an object
# fainter than V_lim cannot make an event of that SNR, and a brighter one can.
#
# Constants without a machine-readable source available to this project (marked MANUAL, with the reason,
# so a later source can replace them; the plan records the same):
AB_PIXEL_ARCSEC <- 21 # MANUAL: no source (see #24); TESS pixel scale, instrument handbook (a PDF, not machine readable)
AB_RADIUS_ARCSEC <- 2 * AB_PIXEL_ARCSEC # the aperture radius of Amendment 1 (2 pixels); same value as before
AB_V_MINUS_T <- 0.7 # MANUAL: no source (see #24); V minus TESS magnitude of a Sun-coloured object. Amendment 1 gave 0.6 to 1.0;
# 0.7 is the solar value to the precision the reasoning allows. A machine-readable source (the solar
# colours of Willmer 2018 on VizieR, J/ApJS/236/47) was not retrievable inside this task's scope.
AB_VMAG_CAP <- 20 # the faintest magnitude the two ephemeris services list (vmag-lim = 20 at JPL)

# Thresholds of the confirmatory test, from the first plan's logic (Amendment 1 predicted TOP at least
# 0.60 and CTRL and SHIFT at most 0.10); fixed in the plan before any new window was read.
AB_TOP_MIN <- 0.60
AB_CTRL_MAX <- 0.10
AB_SHIFT_MAX <- 0.10

# ---- one event ----------------------------------------------------------------------------------

# Days an object moving `rate` arcsec per hour takes to cross the aperture (diameter 2 * radius).
# A stationary object never leaves (Inf); a missing rate stays missing.
ab_crossing_days <- function(rate, radius = AB_RADIUS_ARCSEC) {
  ifelse(is.na(rate), NA_real_, ifelse(rate > 0, 2 * radius / rate / 24, Inf))
}

# Binned points inside the event: the crossing time, cut at the search box (the search cannot see more
# than the box), at least one point. An object without a rate fills the box.
ab_event_points <- function(rate, box_days, bin_minutes, radius = AB_RADIUS_ARCSEC) {
  d <- ab_crossing_days(rate, radius)
  d <- ifelse(is.na(d), box_days, pmin(d, box_days))
  pmax(1, d / (bin_minutes / 1440))
}

# V_lim of the header. `sigma`: per-point relative noise of the star; `n_in`: points in the event;
# `snr`: the signal-to-noise ratio to be reached. An input that is not a positive number gives NA
# (an unknown limit is never read as "no limit" or as a bright one); the result never exceeds `cap`.
ab_limit_vmag <- function(tessmag, sigma, n_in, snr, v_minus_t = AB_V_MINUS_T, cap = AB_VMAG_CAP) {
  n <- max(length(tessmag), length(sigma), length(n_in), length(snr))
  tessmag <- rep_len(tessmag, n)
  sigma <- rep_len(sigma, n)
  n_in <- rep_len(n_in, n)
  snr <- rep_len(snr, n)
  ok <- is.finite(tessmag) & is.finite(sigma) & sigma > 0 & is.finite(n_in) & n_in > 0 & is.finite(snr) & snr > 0
  v <- rep(NA_real_, n)
  v[ok] <- tessmag[ok] - 2.5 * log10(snr[ok] * sigma[ok] / sqrt(n_in[ok])) + v_minus_t
  pmin(v, cap)
}

# ---- the objects of one response --------------------------------------------------------------------

# One limit per object, each from its own rate of motion (columns dra_arcsec_h, ddec_arcsec_h).
ab_object_limits <- function(objects, tessmag, sigma, box_days, bin_minutes, snr,
                             v_minus_t = AB_V_MINUS_T, cap = AB_VMAG_CAP, radius = AB_RADIUS_ARCSEC) {
  if (nrow(objects) == 0L) return(numeric())
  rate <- sqrt(objects$dra_arcsec_h^2 + objects$ddec_arcsec_h^2)
  n_in <- ab_event_points(rate, box_days, bin_minutes, radius)
  ab_limit_vmag(tessmag, sigma, n_in, snr, v_minus_t, cap)
}

# sb_window_match() with each object's own limit. Adds the column `v_lim`. An object with an unknown
# limit (NA) is not bright enough, so it is never a hit.
ab_window_match <- function(objects, star_ra, star_dec, box_days, tessmag, sigma, bin_minutes, snr,
                            v_minus_t = AB_V_MINUS_T, cap = AB_VMAG_CAP, radius = AB_RADIUS_ARCSEC) {
  v_lim <- ab_object_limits(objects, tessmag, sigma, box_days, bin_minutes, snr, v_minus_t, cap, radius)
  out <- sb_window_match(objects, star_ra, star_dec, box_days / 2 * 24, v_lim, radius)
  dplyr::mutate(out, v_lim = v_lim, hit = hit & !is.na(v_lim))
}

# ---- cohorts ----------------------------------------------------------------------------------------

# The unseen windows of Amendment 2 (and its note 2a): `n_top` stars after the first `skip` by flipped SNR
# (ties: lower tic_id first), taken in order and skipping any star in `exclude` (the first top set and the
# first controls, whose windows were already looked at), and `n_ctrl` stars drawn at random
# (Mersenne-Twister, Rejection) from the searched stars that are not among the highest-ranked stars down to the
# last one taken and not in `exclude`. `results`: tic_id, search_status, flipped_best_snr.
# Returns tic_id, cohort ("TOP" / "CTRL").
ab_cohorts <- function(results, skip, n_top, n_ctrl, seed, exclude = numeric()) {
  ok <- results[results$search_status == "ok" & is.finite(results$flipped_best_snr), , drop = FALSE]
  ok <- ok[order(-ok$flipped_best_snr, ok$tic_id), , drop = FALSE]
  after <- setdiff(ok$tic_id[-seq_len(min(skip, nrow(ok)))], exclude)
  if (length(after) < n_top) {
    cli::cli_abort("Only {length(after)} searched stars after the first {skip} with a flipped SNR; {n_top} needed.")
  }
  top <- after[seq_len(n_top)]
  last <- max(match(top, ok$tic_id))
  rest <- sort(setdiff(ok$tic_id, c(ok$tic_id[seq_len(last)], exclude)))
  if (length(rest) < n_ctrl) {
    cli::cli_abort("Only {length(rest)} stars left for the controls; {n_ctrl} needed.")
  }
  ctrl <- withr::with_seed(
    seed, rest[sample.int(length(rest), n_ctrl)],
    .rng_kind = "Mersenne-Twister", .rng_normal_kind = "Inversion", .rng_sample_kind = "Rejection"
  )
  tibble::tibble(tic_id = c(top, ctrl), cohort = rep(c("TOP", "CTRL"), c(n_top, n_ctrl)))
}

# ---- request budget -----------------------------------------------------------------------------------

# A counter of requests made, with a cap. `used`: the number already made; when a `log` file is given
# and exists, its rows are the number already made (every request of every run is appended to it).
ab_budget <- function(cap, used = NULL, log = NULL) {
  if (!is.numeric(cap) || length(cap) != 1L || !is.finite(cap) || cap < 1) {
    cli::cli_abort("The budget {.arg cap} must be a number of at least 1.")
  }
  if (is.null(used)) {
    used <- if (!is.null(log) && file.exists(log)) max(0L, length(readLines(log, warn = FALSE)) - 1L) else 0L
  }
  if (used > cap) cli::cli_abort("The budget {.arg used} ({used}) is above the cap ({cap}).")
  env <- new.env(parent = emptyenv())
  env$cap <- as.integer(cap)
  env$used <- as.integer(used)
  env$log <- log
  env
}

ab_budget_used <- function(b) b$used
ab_budget_exhausted <- function(b) b$used >= b$cap

# Take one request from the budget: TRUE (and the count goes up, and a row is appended to the log) or
# FALSE when the cap is reached. The count never goes past the cap.
ab_budget_take <- function(b) {
  if (b$used >= b$cap) return(FALSE)
  b$used <- b$used + 1L
  if (!is.null(b$log)) {
    new <- !file.exists(b$log)
    dir.create(dirname(b$log), recursive = TRUE, showWarnings = FALSE)
    cat(if (new) "timestamp_utc\n" else "", format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), "\n",
        file = b$log, append = TRUE, sep = "")
  }
  TRUE
}

# Record the time of the last request in `env` (the clock of ab_budgeted_fetch()).
ab_touch <- function(env) {
  env$t <- proc.time()[["elapsed"]]
  invisible(env)
}

# `fetch_fn(url)` wrapped so that every call takes one request from the budget first, at most one
# request per `min_gap` seconds. With the budget spent it stops (an error) WITHOUT calling `fetch_fn`;
# sb_fetch_cached() turns that error into a failed request.
ab_budgeted_fetch <- function(fetch_fn, budget, min_gap = 1, sleep_fn = Sys.sleep) {
  last <- new.env(parent = emptyenv())
  last$t <- -Inf
  function(url) {
    if (!ab_budget_take(budget)) cli::cli_abort("The request budget of {budget$cap} is spent.")
    gap <- proc.time()[["elapsed"]] - last$t
    if (gap < min_gap) sleep_fn(min_gap - gap)
    on.exit(ab_touch(last), add = TRUE)
    fetch_fn(url)
  }
}

# ---- decision -------------------------------------------------------------------------------------------

# The decision rule of Amendment 2: the rule of Amendment 1 with the thresholds above. SUPPORTED,
# REFUTED, INDETERMINATE (separation) or INDETERMINATE (service).
ab_decide <- function(counts) {
  d <- sb_decide(counts, top_min = AB_TOP_MIN, ctrl_max = AB_CTRL_MAX, shift_max = AB_SHIFT_MAX)
  d$verdict <- switch(d$verdict, PASS = "SUPPORTED", FAIL = "REFUTED", d$verdict)
  d
}
