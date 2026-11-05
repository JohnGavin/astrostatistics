# Positive controls (plans/0011): stars whose signal someone else has reported.
# They go through the SAME fetch, reduce, normalise, trim and BLS functions and
# settings as the random sample (fetch_reduce_star, search_one), but their
# results are kept in separate tables. Nothing here feeds the sample, the noise
# cutoff, the calibration or the sample tables.
#
# The claims are typed by hand from an article (no machine-readable source):
# controls/article_claims.csv is their single home (ISSUES.md #9).

CONTROL_CLAIM_COLUMNS <- c(
  "tic_id", "sector", "claimed_period_days", "claimed_radius_earth", "other_years",
  "n_tests", "prediction_start", "prediction_end", "source_url", "date_read"
)

# The article's number of tests (n_tests) has no machine-readable source (the
# Zenodo records and ExoFOP were searched, ISSUES.md #9, plans/0011), and it is
# never transcribed from the article's PDF. The claim is DROPPED: the claims
# check and the controls table say so with this reason, the one home of both.
N_TESTS_VERDICT <- "DROPPED"
N_TESTS_REASON <- "no machine-readable source; not transcribed from the article"

# Earth radii per solar radius: SOLAR_TO_EARTH_RADII = R_SUN_M / R_EARTH_M,
# derived in R/followup.R (the one home of the IAU radii, ISSUES.md #22).

# Read the claims file. Lines starting with "#" are comments; one of them must
# be the "# MANUAL: no source (see #9)" marker (hand entry is allowed only
# with it; ISSUES.md #9 tracks replacing it with a machine-readable source).
# Returns a tibble with CONTROL_CLAIM_COLUMNS, tic_id numeric, dates as Date.
read_control_claims <- function(path) {
  lines <- readLines(path, warn = FALSE)
  if (!any(grepl("^#\\s*MANUAL: no source", lines))) {
    cli::cli_abort(c("x" = "{.file {basename(path)}} lacks the {.code # MANUAL: no source} line.",
                     "i" = "Hand-typed values need the marker and an issue (ISSUES.md)."))
  }
  body <- lines[!grepl("^\\s*#", lines) & nzchar(trimws(lines))]
  x <- utils::read.csv(text = body, stringsAsFactors = FALSE, colClasses = "character")
  absent <- setdiff(CONTROL_CLAIM_COLUMNS, names(x))
  if (length(absent) > 0) {
    cli::cli_abort("{.file {basename(path)}} lacks column{?s} {.val {absent}}.")
  }
  x <- x[, CONTROL_CLAIM_COLUMNS]
  num <- function(col, positive = TRUE, allow_na = FALSE) {
    txt <- trimws(x[[col]])
    is_num <- grepl("^[-+]?[0-9]*\\.?[0-9]+([eE][-+]?[0-9]+)?$", txt)
    v <- rep(NA_real_, length(txt))
    v[is_num] <- as.numeric(txt[is_num])
    bad <- (!is_num & !(allow_na & !nzchar(txt))) | (is_num & positive & v <= 0)
    if (any(bad)) {
      cli::cli_abort("{.field {col}} must be a positive number; row{?s} {which(bad)} {?is/are} not.")
    }
    v
  }
  date <- function(col) {
    v <- as.Date(x[[col]], format = "%Y-%m-%d")
    if (anyNA(v)) cli::cli_abort("{.field {col}} must be a date written YYYY-MM-DD.")
    v
  }
  out <- tibble::tibble(
    tic_id = num("tic_id"), sector = as.integer(num("sector")),
    claimed_period_days = num("claimed_period_days"),
    claimed_radius_earth = num("claimed_radius_earth", allow_na = TRUE),
    other_years = x$other_years, n_tests = as.integer(num("n_tests", allow_na = TRUE)),
    prediction_start = date("prediction_start"), prediction_end = date("prediction_end"),
    source_url = x$source_url, date_read = date("date_read")
  )
  if (anyDuplicated(out$tic_id)) cli::cli_abort("{.field tic_id} is duplicated in the claims file.")
  if (any(out$tic_id != round(out$tic_id))) cli::cli_abort("{.field tic_id} must be whole numbers.")
  if (!all(grepl("^https://", out$source_url))) {
    cli::cli_abort("{.field source_url} must be an https:// address.")
  }
  out
}

# Does a found period match the claim, or a simple alias of it? `factors` are
# the multiples of the claim tried (1 = the claim itself, 0.5 and 2 = half and
# double). Match: |found - f * claim| / (f * claim) < tol, strict as in
# recovered(). Among matching factors the smallest relative error wins.
period_match <- function(found, claimed, tol, factors) {
  none <- list(match = FALSE, factor = NA_real_, rel_error = NA_real_)
  if (!is.finite(found) || !is.finite(claimed)) {
    return(none)
  }
  ref <- factors * claimed
  rel <- abs(found - ref) / ref
  ok <- which(rel < tol)
  if (length(ok) == 0) {
    return(none)
  }
  k <- ok[which.min(rel[ok])]
  list(match = TRUE, factor = factors[k], rel_error = rel[k])
}

# Three-way verdict for one control star, computed from its top signals:
# RECOVERED (the lowest-rank top signal whose period matches), NOT RECOVERED
# (the star was searched and no top signal matches), INDETERMINATE (no claim,
# not searched, or no signal). Returns a one-row list.
control_verdict <- function(signals, search_status, claimed, tol, factors) {
  out <- function(verdict, reason, rank = NA_integer_, factor = NA_real_, rel = NA_real_) {
    list(verdict = verdict, reason = reason, matched_rank = as.integer(rank),
         match_factor = factor, period_rel_error = rel)
  }
  if (!is.finite(claimed)) {
    return(out("INDETERMINATE", "no claimed period to compare with"))
  }
  if (!identical(search_status, "ok")) {
    return(out("INDETERMINATE", sprintf("the star was not searched (search status %s)", search_status)))
  }
  if (is.null(signals) || nrow(signals) == 0) {
    return(out("INDETERMINATE", "the search returned no signal"))
  }
  signals <- signals[order(signals$rank), , drop = FALSE]
  for (i in seq_len(nrow(signals))) {
    m <- period_match(signals$period[i], claimed, tol, factors)
    if (m$match) {
      what <- if (m$factor == 1) "the claimed period" else sprintf("%s times the claimed period", format(m$factor))
      return(out("RECOVERED", sprintf("top signal %d is at %s", signals$rank[i], what),
                 signals$rank[i], m$factor, m$rel_error))
    }
  }
  out("NOT RECOVERED", sprintf("no top signal (of %d) is within the tolerance of the claimed period or its aliases",
                               nrow(signals)))
}

# Radius of the body that causes a box dip, in solar radii, and the relative
# error: R_c = R* sqrt(depth); relative error from the relative errors of R*
# and of depth / 2, in quadrature. No limb-darkening correction (a dilution
# correction is the caller's: scale the depth first). NA when an input is
# missing or the depth is not positive. The one home of this formula (the
# control and the follow-up in R/followup.R both use it).
radius_from_depth <- function(depth, depth_err, rstar, rstar_err) {
  if (!all(is.finite(c(depth, depth_err, rstar, rstar_err))) || depth <= 0 || rstar <= 0) {
    return(list(radius_rsun = NA_real_, rel_err = NA_real_))
  }
  list(radius_rsun = rstar * sqrt(depth),
       rel_err = sqrt((rstar_err / rstar)^2 + (0.5 * depth_err / depth)^2))
}

# Planet radius in Earth radii from a box depth and the stellar radius (solar
# radii): Rp = R* sqrt(depth), error from radius_from_depth(). No dilution or
# limb-darkening correction. NA when an input is missing or the depth is not
# positive.
implied_radius <- function(depth, depth_err, rstar, rstar_err) {
  core <- radius_from_depth(depth, depth_err, rstar, rstar_err)
  if (is.na(core$radius_rsun)) {
    return(list(radius_earth = NA_real_, radius_err = NA_real_))
  }
  r <- core$radius_rsun * SOLAR_TO_EARTH_RADII
  list(radius_earth = r, radius_err = r * core$rel_err)
}

# CONSISTENT when the claim is within n_sigma errors of the implied radius,
# INCONSISTENT otherwise, INDETERMINATE (with `reason`) when either is missing.
radius_verdict <- function(radius, err, claimed, n_sigma, reason = NA_character_) {
  if (!all(is.finite(c(radius, err, claimed)))) {
    why <- if (is.na(reason)) "the implied or the claimed radius is missing" else reason
    return(list(verdict = "INDETERMINATE", reason = why))
  }
  z <- abs(radius - claimed) / err
  list(verdict = if (z <= n_sigma) "CONSISTENT" else "INCONSISTENT",
       reason = sprintf("claim is %.2f errors from the implied radius (limit %s)", z, format(n_sigma)))
}

# ---- TIC catalogue (public MAST API) ------------------------------------------------------
TIC_COLUMNS <- "ID,version,GAIA,rad,e_rad,Teff,Tmag,contratio"

tic_request_json <- function(tic_id) {
  as.character(jsonlite::toJSON(list(
    service = "Mast.Catalogs.Filtered.Tic", format = "json",
    params = list(columns = TIC_COLUMNS,
                  filters = list(list(paramName = "ID", values = list(sprintf("%.0f", tic_id)))))
  ), auto_unbox = TRUE))
}

tic_row <- function(tic_id, status, message = NA_character_, version = NA_character_,
                    rad = NA_real_, e_rad = NA_real_, teff = NA_real_, tmag = NA_real_,
                    contratio = NA_real_, gaia_dr2_id = NA_character_) {
  tibble::tibble(tic_id = tic_id, tic_status = status, tic_version = version,
                 tic_rad = rad, tic_e_rad = e_rad, tic_teff = teff, tic_tmag = tmag,
                 tic_contratio = contratio, tic_message = message,
                 tic_gaia_dr2_id = gaia_dr2_id)
}

# Parse the API reply. A reply that is not the expected JSON is reported in
# tic_status / tic_message (bad_reply, not_found), never raised.
parse_tic_response <- function(text, tic_id) {
  j <- tryCatch(jsonlite::fromJSON(text, simplifyVector = FALSE), error = function(e) e)
  if (inherits(j, "error") || !is.list(j) || is.null(j$status)) {
    msg <- if (inherits(j, "error")) conditionMessage(j) else "no status field"
    return(tic_row(tic_id, "bad_reply", substr(msg, 1, 200)))
  }
  if (!identical(j$status, "COMPLETE")) {
    return(tic_row(tic_id, "bad_reply", paste("status", j$status)))
  }
  hit <- Filter(function(r) identical(sprintf("%.0f", as.numeric(r$ID)), sprintf("%.0f", tic_id)), j$data)
  if (length(hit) == 0) {
    return(tic_row(tic_id, "not_found", "the catalogue has no row for this id"))
  }
  r <- hit[[1]]
  n <- function(v) if (is.null(v)) NA_real_ else as.numeric(v)
  tic_row(tic_id, "ok", version = if (is.null(r$version)) NA_character_ else as.character(r$version),
          rad = n(r$rad), e_rad = n(r$e_rad), teff = n(r$Teff), tmag = n(r$Tmag),
          contratio = n(r$contratio),
          # 19 digits: kept as text, a number would lose the last digits
          gaia_dr2_id = if (is.null(r$GAIA)) NA_character_ else as.character(r$GAIA))
}

# Ask the TIC catalogue for one star's radius. cfg: tic_api_url,
# download_tries, download_timeout_s. A network failure is a row with
# tic_status "request_failed", so the radius check says INDETERMINATE and why.
fetch_tic_stellar <- function(tic_id, cfg) {
  msg <- NA_character_
  for (i in seq_len(cfg$download_tries)) {
    h <- curl::new_handle(timeout = cfg$download_timeout_s)
    curl::handle_setopt(h, postfields = paste0("request=", curl::curl_escape(tic_request_json(tic_id))))
    res <- tryCatch(curl::curl_fetch_memory(cfg$tic_api_url, handle = h), error = function(e) e)
    if (inherits(res, "error")) {
      msg <- conditionMessage(res)
    } else if (res$status_code == 200L) {
      return(parse_tic_response(rawToChar(res$content), tic_id))
    } else {
      msg <- paste("HTTP", res$status_code)
    }
    Sys.sleep(i)
  }
  tic_row(tic_id, "request_failed", msg)
}

# ---- edges --------------------------------------------------------------------------------
# Days from each time in `at` to the nearest first or last cadence of the
# segment it falls in (segments from `time`, `segment`); NA for a time that
# falls between segments.
edge_distance <- function(at, time, segment) {
  if (length(at) == 0) {
    return(numeric())
  }
  lo <- tapply(time, segment, min)
  hi <- tapply(time, segment, max)
  vapply(at, function(t) {
    k <- which(lo <= t & hi >= t)
    if (length(k) == 0) NA_real_ else min(t - lo[k[1]], hi[k[1]] - t)
  }, numeric(1))
}

# ---- the control tables -------------------------------------------------------------------
CONTROL_COLUMNS <- c(
  "tic_id", "sector", "in_random_sample", "fetch_status", "search_status",
  "claimed_period_days", "claimed_radius_earth", "other_years", "n_tests",
  "n_tests_verdict", "n_tests_reason",
  "prediction_start", "prediction_end", "source_url", "date_read",
  "verdict", "verdict_reason", "period_tolerance", "alias_factors",
  "matched_rank", "match_factor", "period_rel_error",
  "reported_rank", "period", "t0", "duration", "depth", "depth_err", "snr", "odd_even_sigma",
  "best_snr", "flipped_best_snr", "noise_ppm", "cutoff_metric", "cutoff_snr", "above_cutoff",
  "n_events_predicted", "n_events_with_data", "min_edge_distance_days", "n_events_near_edge",
  "tic_status", "tic_version", "tic_rad", "tic_e_rad", "tic_teff", "tic_contratio",
  "header_radius", "implied_radius_earth", "implied_radius_err", "radius_nsigma",
  "radius_verdict", "radius_reason"
)

# One control star -> its rows of the four control tables.
control_one <- function(claim, item, searched, stellar, cutoff, sampled_tic, cfg_search, cfg) {
  tic <- claim$tic_id
  summ <- searched$summary
  sigs <- searched$signals
  status <- summ$search_status
  v <- if (!identical(as.integer(claim$sector), as.integer(cfg$sector))) {
    list(verdict = "INDETERMINATE", reason = sprintf("the claim is for sector %s, the pipeline searches sector %s",
                                                    claim$sector, cfg$sector),
         matched_rank = NA_integer_, match_factor = NA_real_, period_rel_error = NA_real_)
  } else {
    control_verdict(sigs, status, claim$claimed_period_days, cfg$inj_tolerance,
                    cfg$control_alias_factors)
  }
  rep_rank <- if (!is.na(v$matched_rank)) v$matched_rank else if (!is.null(sigs) && nrow(sigs) > 0) min(sigs$rank) else NA_integer_
  s <- if (is.na(rep_rank)) NULL else sigs[sigs$rank == rep_rank, , drop = FALSE]
  g <- function(col) if (is.null(s)) NA_real_ else s[[col]][1]

  # the search's own preparation of the light curve: per-segment normalised, edge-trimmed
  cad <- item$cadences
  prep <- if (!is.null(cad) && nrow(cad) > 0) {
    nl <- prepare_lc(cad$time, cad$flux, cad$flux_err, cfg_search$seg_gap_days,
                     cfg_search$seg_min_points, cfg_search$seg_edge_trim_days)
    tibble::tibble(tic_id = tic, time = nl$time, flux = nl$flux, flux_err = nl$err,
                   segment = as.integer(nl$segment))
  } else {
    tibble::tibble(tic_id = numeric(), time = numeric(), flux = numeric(), flux_err = numeric(),
                   segment = integer())
  }
  ev <- searched$events
  ev <- if (is.null(ev)) NULL else ev[ev$rank == rep_rank, , drop = FALSE]
  if (!is.null(ev) && nrow(ev) > 0) {
    ev$edge_distance_days <- edge_distance(ev$time, prep$time, prep$segment)
    ev$near_edge <- !is.na(ev$edge_distance_days) & ev$edge_distance_days < g("duration")
  }
  with_data <- if (is.null(ev)) integer() else which(ev$n_in > 0)

  rad <- implied_radius(g("depth"), g("depth_err"), stellar$tic_rad, stellar$tic_e_rad)
  why_r <- if (v$verdict != "RECOVERED") {
    "the claimed signal was not recovered, so there is no depth to convert"
  } else if (!identical(stellar$tic_status, "ok")) {
    sprintf("no stellar radius: TIC catalogue request %s (%s)", stellar$tic_status, stellar$tic_message)
  } else if (!is.finite(stellar$tic_rad) || !is.finite(stellar$tic_e_rad)) {
    "no stellar radius: the TIC catalogue row has no radius or radius error"
  } else {
    NA_character_
  }
  rv <- if (is.na(why_r)) {
    radius_verdict(rad$radius_earth, rad$radius_err, claim$claimed_radius_earth, cfg$control_radius_nsigma)
  } else {
    radius_verdict(NA_real_, NA_real_, claim$claimed_radius_earth, cfg$control_radius_nsigma, reason = why_r)
  }
  if (!is.na(why_r)) rad <- list(radius_earth = NA_real_, radius_err = NA_real_)

  row <- tibble::tibble(
    tic_id = tic, sector = claim$sector, in_random_sample = tic %in% sampled_tic,
    fetch_status = item$manifest$status, search_status = status,
    claimed_period_days = claim$claimed_period_days, claimed_radius_earth = claim$claimed_radius_earth,
    other_years = claim$other_years, n_tests = claim$n_tests,
    n_tests_verdict = N_TESTS_VERDICT, n_tests_reason = N_TESTS_REASON,
    prediction_start = as.character(claim$prediction_start), prediction_end = as.character(claim$prediction_end),
    source_url = claim$source_url, date_read = as.character(claim$date_read),
    verdict = v$verdict, verdict_reason = v$reason, period_tolerance = cfg$inj_tolerance,
    alias_factors = paste(format(cfg$control_alias_factors), collapse = ";"),
    matched_rank = v$matched_rank, match_factor = v$match_factor, period_rel_error = v$period_rel_error,
    reported_rank = as.integer(rep_rank), period = g("period"), t0 = g("t0"), duration = g("duration"),
    depth = g("depth"), depth_err = g("depth_err"), snr = g("snr"), odd_even_sigma = g("odd_even_sigma"),
    best_snr = if (is.null(sigs) || nrow(sigs) == 0) NA_real_ else max(sigs$snr),
    flipped_best_snr = summ$flipped_best_snr, noise_ppm = summ$noise_ppm,
    cutoff_metric = cfg$control_cutoff_metric, cutoff_snr = cutoff,
    above_cutoff = is.finite(g("snr")) & g("snr") > cutoff,
    n_events_predicted = if (is.null(ev)) 0L else nrow(ev), n_events_with_data = length(with_data),
    min_edge_distance_days = if (length(with_data) == 0 || all(is.na(ev$edge_distance_days[with_data]))) NA_real_
      else min(ev$edge_distance_days[with_data], na.rm = TRUE),
    n_events_near_edge = if (length(with_data) == 0) 0L else sum(ev$near_edge[with_data]),
    tic_status = stellar$tic_status, tic_version = stellar$tic_version, tic_rad = stellar$tic_rad,
    tic_e_rad = stellar$tic_e_rad, tic_teff = stellar$tic_teff, tic_contratio = stellar$tic_contratio,
    header_radius = item$manifest$radius,
    implied_radius_earth = rad$radius_earth, implied_radius_err = rad$radius_err,
    radius_nsigma = cfg$control_radius_nsigma, radius_verdict = rv$verdict, radius_reason = rv$reason
  )
  list(controls = row[, CONTROL_COLUMNS], signals = sigs, events = ev, cadences = prep)
}

# All control stars -> list(controls, control_signals, control_events,
# control_cadences). `fetched`, `searched`, `stellar` are in claims order (one
# per control star). `threshold` is the sample's noise table, read only for the
# cutoff value; nothing is written back to it.
build_control_tables <- function(claims, fetched, searched, stellar, threshold,
                                 sampled_tic, cfg_search, cfg) {
  cutoff <- threshold$value[threshold$metric == cfg$control_cutoff_metric]
  if (length(cutoff) != 1L || !is.finite(cutoff)) {
    cli::cli_abort("The threshold table has no finite {.val {cfg$control_cutoff_metric}}.")
  }
  rows <- lapply(seq_len(nrow(claims)), function(i) {
    tic <- claims$tic_id[i]
    pick <- function(lst) Filter(function(x) identical(x$manifest$tic_id %||% x$summary$tic_id, tic), lst)[[1]]
    control_one(claims[i, ], pick(fetched), pick(searched), stellar[stellar$tic_id == tic, , drop = FALSE],
                cutoff, sampled_tic, cfg_search, cfg)
  })
  list(
    controls = dplyr::bind_rows(lapply(rows, `[[`, "controls")),
    control_signals = dplyr::bind_rows(lapply(rows, `[[`, "signals")),
    control_events = dplyr::bind_rows(lapply(rows, `[[`, "events")),
    control_cadences = dplyr::bind_rows(lapply(rows, `[[`, "cadences"))
  )
}

# ---- reporting ----------------------------------------------------------------------------
# The controls table in long form (tic_id, quantity, value as text), for the
# plan. Depth in ppm and duration in hours, as the dashboard shows them.
CONTROL_REPORT <- c(
  "fetch_status", "search_status", "in_random_sample", "verdict", "verdict_reason",
  "claimed_period_days", "period", "match_factor", "period_rel_error", "reported_rank",
  "snr", "cutoff_metric", "cutoff_snr", "above_cutoff", "best_snr", "flipped_best_snr",
  "noise_ppm", "depth_ppm", "depth_err_ppm", "duration_hours", "odd_even_sigma",
  "n_events_predicted", "n_events_with_data", "min_edge_distance_days", "n_events_near_edge",
  "tic_status", "tic_rad", "tic_e_rad", "tic_teff", "header_radius", "claimed_radius_earth",
  "implied_radius_earth", "implied_radius_err", "radius_verdict", "radius_reason"
)

control_result_long <- function(controls) {
  d <- as.data.frame(controls)
  d$depth_ppm <- d$depth * 1e6
  d$depth_err_ppm <- d$depth_err * 1e6
  d$duration_hours <- d$duration * 24
  txt <- function(x) {
    if (is.numeric(x)) format(signif(x, 6), trim = TRUE, scientific = FALSE) else as.character(x)
  }
  dplyr::bind_rows(lapply(seq_len(nrow(d)), function(i) {
    tibble::tibble(tic_id = d$tic_id[i], quantity = CONTROL_REPORT,
                   value = vapply(CONTROL_REPORT, function(q) txt(d[[q]][i]), character(1),
                                  USE.NAMES = FALSE))
  }))
}

# One sentence per control star from the long table (control_result_long()).
control_sentence <- function(long) {
  vapply(unique(long$tic_id), function(tic) {
    g <- long[long$tic_id == tic, , drop = FALSE]
    v <- function(q) g$value[g$quantity == q]
    n <- function(q, d = 2) {
      x <- as.numeric(v(q))
      if (length(x) == 0 || !is.finite(x)) "n/a" else formatC(x, format = "f", digits = d)
    }
    head <- sprintf("TIC %.0f: **%s** (%s).", tic, v("verdict"), v("verdict_reason"))
    if (!v("search_status") %in% "ok") {
      return(paste(head, "Radius:", v("radius_verdict"), paste0("(", v("radius_reason"), ").")))
    }
    side <- if (identical(v("above_cutoff"), "TRUE")) "above" else "below"
    paste(
      head,
      sprintf("Reported signal (rank %s): period %s d against the claimed %s d.",
              v("reported_rank"), n("period", 4), n("claimed_period_days")),
      sprintf("SNR %s, %s the cutoff %s (%s).", n("snr", 1), side, n("cutoff_snr", 1), v("cutoff_metric")),
      sprintf("Depth %s ppm; %s of %s predicted transits have data, %s closer to a segment edge than the transit duration (smallest distance %s d).",
              n("depth_ppm", 0), v("n_events_with_data"), v("n_events_predicted"),
              v("n_events_near_edge"), n("min_edge_distance_days")),
      sprintf("Radius: implied %s +/- %s Earth radii against the claimed %s: %s (%s).",
              n("implied_radius_earth"), n("implied_radius_err"), n("claimed_radius_earth", 1),
              v("radius_verdict"), v("radius_reason"))
    )
  }, character(1), USE.NAMES = FALSE)
}

# Run-log rows of the control run (same columns as every stage, R/runlog.R).
#   manifest: the control stars' manifest rows; summary: their search summary;
#   meta: tar_meta(fields = c("seconds", "parent", "type", "name"));
#   parquet: named paths of the control parquet files.
control_run_log_rows <- function(stage, run, n_workers, manifest, summary, meta,
                                 parquet, wall_seconds, git_sha, timestamp_utc) {
  mk <- function(step, n, secs, bin = NA_real_, bout = NA_real_) {
    run_log_row(stage, run, step, n, n_workers, secs, bin, bout, timestamp_utc, git_sha)
  }
  ssum <- function(x) if (all(is.na(x))) NA_real_ else sum(x, na.rm = TRUE)
  ok <- summary[summary$search_status == "ok", , drop = FALSE]
  tic <- meta[!is.na(meta$parent) & meta$parent == "control_stellar", , drop = FALSE]
  sizes <- vapply(parquet, function(p) as.numeric(file.size(p)), numeric(1))
  rows <- list(
    mk("control:download", nrow(manifest), ssum(manifest$download_seconds), bin = sum(manifest$bytes)),
    mk("control:reduce", sum(manifest$status == "ok"), ssum(manifest$reduce_seconds)),
    mk("control:bin", nrow(ok), ssum(ok$bin_seconds)),
    mk("control:bls_real", nrow(ok), ssum(ok$bls_seconds)),
    mk("control:bls_flipped", nrow(ok), ssum(ok$flipped_seconds)),
    mk("control:tic_query", nrow(tic), ssum(tic$seconds))
  )
  for (i in seq_along(parquet)) {
    rows[[length(rows) + 1L]] <- mk(paste0("parquet:", basename(parquet[[i]])), 1L, NA_real_, bout = sizes[[i]])
  }
  rows[[length(rows) + 1L]] <- mk("total_wall", nrow(manifest), wall_seconds)
  dplyr::bind_rows(rows)
}

# Sample outputs now against an archived run: one row per table with rows,
# sha256 of the file and whether the decoded tables are identical. A table
# missing on either side is INDETERMINATE, never "same".
compare_sample_outputs <- function(now_dir, ref_dir, tables) {
  dplyr::bind_rows(lapply(tables, function(t) {
    a <- file.path(now_dir, paste0(t, ".parquet"))
    b <- file.path(ref_dir, paste0(t, ".parquet"))
    if (!file.exists(a) || !file.exists(b)) {
      return(tibble::tibble(table = t, rows_now = NA_real_, rows_ref = NA_real_,
                            same_sha256 = NA, same_data = NA, state = "INDETERMINATE"))
    }
    da <- as.data.frame(nanoparquet::read_parquet(a))
    db <- as.data.frame(nanoparquet::read_parquet(b))
    same_data <- identical(da, db)
    same_sha <- identical(file_sha256(a), file_sha256(b))
    tibble::tibble(table = t, rows_now = nrow(da), rows_ref = nrow(db), same_sha256 = same_sha,
                   same_data = same_data, state = if (same_data) "SAME" else "DIFFERENT")
  }))
}

# The plan 0011 prediction, item by item, against the long result table. The
# predicted outcomes are the plan's committed words; `held` is computed (NA for
# an item the plan stated without a checkable bound).
control_prediction_table <- function(long) {
  v <- function(q) long$value[long$quantity == q][1]
  num <- function(q) as.numeric(v(q))
  tibble::tibble(
    item = c("verdict", "period factor", "rank of the matching signal", "SNR against the cutoff",
             "predicted transits with data", "events nearer an edge than one duration", "radius"),
    predicted = c("RECOVERED", "1 (the claim, not an alias)", "1", "below",
                  "most (more than half)", "at most a few (no bound stated)", "CONSISTENT"),
    observed = c(v("verdict"), v("match_factor"), v("reported_rank"),
                 if (identical(v("above_cutoff"), "TRUE")) "above" else "below",
                 sprintf("%s of %s", v("n_events_with_data"), v("n_events_predicted")),
                 v("n_events_near_edge"), v("radius_verdict")),
    held = c(identical(v("verdict"), "RECOVERED"), isTRUE(num("match_factor") == 1),
             isTRUE(num("reported_rank") == 1), identical(v("above_cutoff"), "FALSE"),
             isTRUE(num("n_events_with_data") > num("n_events_predicted") / 2), NA,
             identical(v("radius_verdict"), "CONSISTENT"))
  )
}
