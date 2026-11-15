# The confirmation cutoff with a capped spread, checked on sectors it was not designed on (plans/0031-confirm-cap.md,
# GitHub #21). New file: R/confirm.R (plan 0030) is not edited, so its targets stay up to date. Everything here is built from
# its unchanged pieces (confirm_stat(), confirm_cutoff(), confirm_check(), confirm_eligible(), confirm_class_breaks()) and from the
# pipeline's own fetch and preparation code. Pure functions: every setting comes in as `cfg_confirm` (stage confirm),
# `cfg_fresh` (stage confirm_fresh), `cfg_search` or `cfg_fetch`, never CONFIG, and none is typed here.
#
# The one change from plan 0030 is the denominator of z. Plan 0030 made z undefined when the spread of a star's other windows
# was under a floor times their median; this plan floors the spread instead (confirm_z_rule()). The cap was chosen after seeing
# Sector 98, so the sector-98 table recomputed from the committed statistics is labelled post hoc and never usable
# (confirm_recompute()); the evidence of record is a fresh random sample of stars in other sectors.

# The rules the statistic's denominator may follow. "undefined" is plan 0030's, "cap" is this plan's.
CONFIRM_RULES <- c("undefined", "cap")
# What a table made from stars seen before the rule was chosen says about itself; a table whose evidence starts with
# CONFIRM_POSTHOC_PREFIX is never usable.
CONFIRM_POSTHOC_PREFIX <- "post hoc"
CONFIRM_FRESH_EVIDENCE <- "fresh: stars and sectors not seen when the rule was fixed"

# ---- the statistic's denominator ---------------------------------------------------------------------------------------

# z from the columns confirm_stat() returns: s (the named period's best SNR), med_off and mad_off (median and spread of the
# other windows' best SNR), n_off (their number). Vectorised; NA where undefined.
#   rule "cap":       z = (s - med) / max(mad, f * med), f = cfg_confirm$confirm_mad_floor. Undefined only when fewer than
#                     confirm_min_off_windows windows are finite, or the median is not positive (no cap exists).
#   rule "undefined": plan 0030's z = (s - med) / mad, undefined when mad <= 0 or mad < f * |med|.
# Where mad >= f * med the two agree exactly.
confirm_z_rule <- function(s, med_off, mad_off, n_off, rule, cfg_confirm) {
  if (length(rule) != 1L || !(rule %in% CONFIRM_RULES)) {
    cli::cli_abort(c("x" = "{.arg rule} must be one of {.val {CONFIRM_RULES}}.", "i" = "Got {.val {rule}}."))
  }
  n <- max(length(s), length(med_off), length(mad_off), length(n_off))
  s <- rep_len(as.numeric(s), n)
  med <- rep_len(as.numeric(med_off), n)
  mad <- rep_len(as.numeric(mad_off), n)
  nw <- rep_len(as.numeric(n_off), n)
  f <- cfg_confirm$confirm_mad_floor
  have <- is.finite(nw) & nw >= cfg_confirm$confirm_min_off_windows & is.finite(s) & is.finite(med) & is.finite(mad)
  if (identical(rule, "cap")) {
    ok <- have & med > 0
    den <- pmax(mad, f * med)
  } else {
    ok <- have & mad > 0 & mad >= f * abs(med)
    den <- mad
  }
  ok[is.na(ok)] <- FALSE
  z <- rep(NA_real_, n)
  z[ok] <- ((s - med) / den)[ok]
  z
}

# TRUE where the cap is what sets z: the rule is "cap", z is defined and the spread is under the floor.
confirm_capped <- function(s, med_off, mad_off, n_off, rule, cfg_confirm) {
  z <- confirm_z_rule(s, med_off, mad_off, n_off, rule, cfg_confirm)
  n <- length(z)
  med <- rep_len(as.numeric(med_off), n)
  mad <- rep_len(as.numeric(mad_off), n)
  identical(rule, "cap") & is.finite(z) & mad < cfg_confirm$confirm_mad_floor * med
}

# ---- which stars --------------------------------------------------------------------------------------------------------

# The first `n` stars of ONE seeded shuffle of a sector's QLP target list, after removing every star of `exclude_claims` (the
# claims file, which holds the control star) and every star of `exclude_sampled` (the Sector 98 sample), so no star whose light
# curve this project has seen enters the null. Selected on no statistic: its only inputs are the list, the two exclusion lists,
# n and the seed. The attribute "removed" holds the number of stars in the list, removed as claimed, and removed as sampled
# (claims counted first).
confirm_fresh_sample <- function(target_list, exclude_claims, exclude_sampled, n, seed) {
  is_claim <- target_list$tic_id %in% exclude_claims
  is_sampled <- !is_claim & target_list$tic_id %in% exclude_sampled
  keep <- target_list[!(is_claim | is_sampled), , drop = FALSE]
  if (n > nrow(keep)) {
    cli::cli_abort("Cannot sample {n} stars from {nrow(keep)} (after removing {sum(is_claim | is_sampled)}).")
  }
  perm <- confirm_seeded(seed, sample.int(nrow(keep)))
  out <- keep[perm[seq_len(n)], , drop = FALSE]
  attr(out, "removed") <- c(n_list = as.integer(nrow(target_list)), n_removed_claims = as.integer(sum(is_claim)),
                            n_removed_sampled = as.integer(sum(is_sampled)))
  out
}

# The samples of several sectors (`...`, in the order of `sectors`) as one table of (sector, tic_id) and one table of the
# removal counts.
confirm_fresh_stack <- function(sectors, ...) {
  samples <- list(...)
  if (length(samples) != length(sectors)) {
    cli::cli_abort(c("x" = "One sample is needed for each sector.", "i" = "{length(sectors)} sector{?s}, {length(samples)} sample{?s}."))
  }
  stars <- dplyr::bind_rows(Map(function(s, x) tibble::tibble(sector = as.integer(s), tic_id = x$tic_id), sectors, samples))
  removed <- dplyr::bind_rows(Map(function(s, x) {
    r <- attr(x, "removed")
    tibble::tibble(sector = as.integer(s), n_list = r[["n_list"]], n_removed_claims = r[["n_removed_claims"]],
                   n_removed_sampled = r[["n_removed_sampled"]])
  }, sectors, samples))
  list(stars = stars, removed = removed)
}

# ---- fetch and preparation ----------------------------------------------------------------------------------------------

# One star's one-sector light curve through the pipeline's own fetch (fetch_reduce_sector(): retries, timeout, reduction).
# `row`: one row of the stars table (sector, tic_id). A fetch that stops with an error becomes a recorded status
# "fetch_error" with the message, never a missing star. Keeps the manifest (with the sector) and the cadences the statistic
# reads (tic_id, time, flux, flux_err).
confirm_fresh_fetch_one <- function(row, cfg_fetch, fetch_fn = fetch_reduce_sector) {
  sector <- as.integer(row$sector)
  tic <- row$tic_id
  res <- tryCatch(fetch_fn(tic, sector, cfg_fetch), error = function(e) e)
  if (inherits(res, "error")) {
    m <- manifest_row(tic, "fetch_error", message = conditionMessage(res))
    m$sector <- sector
    return(list(manifest = m, cadences = NULL))
  }
  m <- res$manifest
  m$sector <- sector
  cad <- res$cadences
  if (!is.null(cad)) {
    cad <- tibble::as_tibble(cad[, c("tic_id", "time", "flux", "flux_err")])
  }
  list(manifest = m, cadences = cad)
}

# A light curve prepared as the search prepares it, with the segment minimum scaled to its own cadence (as the timing stage
# does for signal B's own Sectors 6 and 32, timing_prepare_sector()): the median spacing in seconds, rounded to the nearest
# second so floating point cannot change the minimum from star to star, then scale_search_cfg() to
# cfg_fresh$confirm_ref_exptime_s. That is the only changed setting. `lc`: tic_id, time, flux, flux_err. Returns the cadence,
# the scaled settings, the prepared cadences (nl) and the binned curve (b).
confirm_fresh_prepare <- function(lc, cfg_search, cfg_fresh) {
  exptime_s <- if (nrow(lc) >= 2L) round(stats::median(diff(lc$time)) * 86400) else NA_real_
  cfg_s <- scale_search_cfg(cfg_search, exptime_s, cfg_fresh$confirm_ref_exptime_s)
  nl <- prepare_lc(lc$time, lc$flux, lc$flux_err, cfg_s$seg_gap_days, cfg_s$seg_min_points, cfg_s$seg_edge_trim_days)
  b <- bin_lightcurve(nl$time, nl$flux, nl$err, width = cfg_s$bin_minutes / 1440)
  list(exptime_s = exptime_s, cfg = cfg_s, nl = nl, b = b)
}

# One row per fetched star: the fetch's status and reason, the header magnitude and camera, the cadence, the binned points left
# by the scaled preparation, and whether the star is eligible (fetch ok, a finite TESSMAG, at least cfg_search$min_binned_points
# binned points) with the reason it is not. `item`: confirm_fresh_fetch_one()'s list.
confirm_fresh_prep_one <- function(item, cfg_search, cfg_fresh) {
  m <- item$manifest
  fetched <- identical(m$status, "ok") && !is.null(item$cadences) && nrow(item$cadences) > 0L
  mag <- if ("tessmag" %in% names(m)) m$tessmag else NA_real_
  p <- if (fetched) tryCatch(confirm_fresh_prepare(item$cadences, cfg_search, cfg_fresh), error = function(e) e) else NULL
  failed_prep <- inherits(p, "error")
  exptime <- if (fetched && !failed_prep) p$exptime_s else NA_real_
  n_binned <- if (fetched && !failed_prep) nrow(p$b) else NA_integer_
  why <- if (identical(m$status, "ok") && !fetched) {
    "fetch ok but no cadence left after reduction (quality flags or non-finite rows)"
  } else if (!fetched) {
    sprintf("fetch %s: %s", m$status, if (is.na(m$message)) "no message" else m$message)
  } else if (failed_prep) {
    sprintf("preparation failed: %s", conditionMessage(p))
  } else if (!is.finite(mag)) {
    "no finite TESSMAG in the header"
  } else if (n_binned < cfg_search$min_binned_points) {
    sprintf("only %d binned points, fewer than %d", n_binned, cfg_search$min_binned_points)
  } else {
    NA_character_
  }
  tibble::tibble(sector = as.integer(m$sector), tic_id = m$tic_id, status = m$status, message = m$message, bytes = m$bytes,
                 seconds = m$seconds, tessmag = as.numeric(mag), camera = if ("camera" %in% names(m)) as.numeric(m$camera) else NA_real_,
                 exptime_s = exptime, n_binned = as.integer(n_binned), eligible = is.na(why), reason = why)
}

# Per sector: how many stars were sampled and failed to fetch, how many fetched stars have no finite TESSMAG, and whether the
# sector is scored. Not scored (INDETERMINATE: an outage or a missing header is not a sample) when more than
# cfg_fresh$confirm_fetch_max_fail_share of the sampled stars failed to fetch, or more than that share of the fetched stars
# have no magnitude. Only sectors present in `prep` get a row.
confirm_fresh_sector_status <- function(prep, cfg_fresh) {
  max_share <- cfg_fresh$confirm_fetch_max_fail_share
  rows <- lapply(unique(prep$sector), function(s) {
    p <- prep[prep$sector == s, , drop = FALSE]
    n <- nrow(p)
    n_fail <- sum(p$status != "ok")
    n_fetched <- n - n_fail
    n_no_mag <- sum(p$status == "ok" & !is.finite(p$tessmag))
    fail_share <- if (n > 0L) n_fail / n else NA_real_
    mag_share <- if (n_fetched > 0L) n_no_mag / n_fetched else NA_real_
    reason <- if (n == 0L) {
      "no stars were sampled"
    } else if (fail_share > max_share) {
      sprintf("fetch failures: %d of %d sampled stars (%.3f) are more than the allowed share %.3f", n_fail, n, fail_share, max_share)
    } else if (is.finite(mag_share) && mag_share > max_share) {
      sprintf("no magnitude in the header: %d of %d fetched stars (%.3f) are more than the allowed share %.3f", n_no_mag, n_fetched,
              mag_share, max_share)
    } else {
      NA_character_
    }
    tibble::tibble(sector = as.integer(s), n_sampled = as.integer(n), n_fetch_failed = as.integer(n_fail), fail_share = fail_share,
                   n_fetched = as.integer(n_fetched), n_no_tessmag = as.integer(n_no_mag), no_tessmag_share = mag_share,
                   scored = is.na(reason), reason = reason)
  })
  dplyr::bind_rows(rows)
}

# The eligible stars of every scored sector with their half, class, named period and phase draw, drawn as confirm_eligible()
# draws them (eligible stars ordered by tic_id, then the seeded draws, per sector). Columns: sector, then confirm_eligible()'s.
confirm_fresh_eligible <- function(prep, status, cfg_confirm) {
  none_flagged <- tibble::tibble(tic_id = numeric(), flagged = logical())
  parts <- lapply(status$sector[status$scored], function(s) {
    p <- prep[prep$sector == s & prep$eligible, , drop = FALSE]
    if (nrow(p) == 0L) {
      return(NULL)
    }
    stars <- tibble::tibble(tic_id = p$tic_id, search_status = "ok", tessmag = p$tessmag, camera = p$camera)
    dplyr::bind_cols(tibble::tibble(sector = as.integer(s)), confirm_eligible(stars, none_flagged, numeric(), cfg_confirm))
  })
  out <- dplyr::bind_rows(parts)
  if (nrow(out) == 0L) {
    out <- tibble::tibble(sector = integer(), tic_id = numeric(), half = character(), class = integer(), camera = numeric(),
                          tessmag = numeric(), period_d = numeric(), t0_u = numeric())
  }
  out
}

# One light curve per eligible star, in the order of `ids` (as split_injection_lcs() does), so no worker is sent a whole sector.
# `fetched`: a list of confirm_fresh_fetch_one() results.
confirm_fresh_lc_list <- function(fetched, ids) {
  key <- function(sector, tic) sprintf("%d_%.0f", as.integer(sector), tic)
  have <- vapply(fetched, function(it) key(it$manifest$sector, it$manifest$tic_id), character(1))
  lapply(seq_len(nrow(ids)), function(i) {
    j <- match(key(ids$sector[i], ids$tic_id[i]), have)
    if (is.na(j) || is.null(fetched[[j]]$cadences)) {
      cli::cli_abort(c("x" = "Star {ids$tic_id[i]} of sector {ids$sector[i]} has no fetched light curve."))
    }
    fetched[[j]]$cadences
  })
}

# The projected wall hours of the fetches from the seconds of the first timed ones (`seconds`), the number still to fetch and the
# workers; `over` when it is more than cfg_fresh$confirm_fetch_max_hours (then the run stops and a dated note is written first).
confirm_fetch_projection <- function(seconds, n_total, workers, cfg_fresh) {
  seconds <- seconds[is.finite(seconds)]
  if (length(seconds) == 0L) {
    cli::cli_abort(c("x" = "There are no timed fetches to project from."))
  }
  hours <- mean(seconds) * n_total / workers / 3600
  list(hours = hours, over = hours > cfg_fresh$confirm_fetch_max_hours)
}

# ---- the statistic on a fresh star --------------------------------------------------------------------------------------

# The number of the named period's transits the binned light curve covers: epochs t0 + k * period inside the data with a binned
# point within half the longest box duration of the epoch.
confirm_fresh_transits <- function(time, period, t0, half_width) {
  if (length(time) == 0L) {
    return(0L)
  }
  lo <- ceiling((min(time) - t0) / period)
  hi <- floor((max(time) - t0) / period)
  if (lo > hi) {
    return(0L)
  }
  centres <- t0 + seq(lo, hi) * period
  as.integer(sum(vapply(centres, function(tc) any(abs(time - tc) <= half_width), logical(1))))
}

# The statistic z under cfg_fresh$confirm_spread_rule, from confirm_stat()'s own columns. confirm_stat()'s z (plan 0030's rule)
# is kept as z_0030.
confirm_fresh_finish <- function(st, cfg_confirm, cfg_fresh) {
  rule <- cfg_fresh$confirm_spread_rule
  z <- confirm_z_rule(st$s, st$med_off, st$mad_off, st$n_off, rule, cfg_confirm)
  und <- !is.finite(z)
  why <- st$reason
  why[!und] <- NA_character_
  why[und & is.na(why)] <- sprintf("z is undefined under the rule %s", rule)
  st$z_0030 <- st$z
  st$z <- z
  st$undefined <- und
  st$reason <- why
  st
}

# One fresh star's statistics: the real one at its named period and, for a check star, one with a box injected at each depth
# (cfg_calibrate$inj_depths, duration cfg_calibrate$inj_duration), phase from the star's own draw. Same as confirm_stats_one()
# except that the light curve is prepared with confirm_fresh_prepare() (segment minimum scaled to the cadence) and z follows
# cfg_fresh$confirm_spread_rule. `row`: one row of confirm_fresh_eligible(); `lc`: that star's cadences (tic_id, time, flux,
# flux_err), refused when it holds another star's rows. Returns one row per statistic.
confirm_fresh_stats_one <- function(row, lc, cfg_search, cfg_calibrate, cfg_confirm, cfg_fresh) {
  if (nrow(lc) == 0L || any(lc$tic_id != row$tic_id)) {
    cli::cli_abort(c("x" = "Confirmation branch got rows of the wrong star(s).",
                     "i" = "Expected only tic_id {row$tic_id}; got {length(unique(lc$tic_id))} star(s) in {nrow(lc)} rows."))
  }
  period <- row$period_d
  p <- confirm_fresh_prepare(lc, cfg_search, cfg_fresh)
  cfg_s <- p$cfg
  width <- cfg_s$bin_minutes / 1440
  t0_star <- if (length(p$nl$time) > 0L) min(p$nl$time) + row$t0_u * period else NA_real_
  n_tr <- confirm_fresh_transits(p$b$time, period, t0_star, max(cfg_s$bls_durations) / 2)
  mk <- function(kind, depth, t0, st) {
    st <- confirm_fresh_finish(st, cfg_confirm, cfg_fresh)
    dplyr::bind_cols(tibble::tibble(tic_id = row$tic_id, sector = as.integer(row$sector), half = row$half, class = row$class,
                                    camera = row$camera, tessmag = row$tessmag, period_d = period, kind = kind, depth = depth,
                                    t0 = t0, exptime_s = p$exptime_s, n_transits = n_tr),
                     st[setdiff(names(st), "period_d")])
  }
  if (nrow(p$b) < cfg_s$min_binned_points) {
    why <- sprintf("only %d binned points", nrow(p$b))
    return(mk(CONFIRM_REAL, NA_real_, NA_real_, confirm_undefined(period, why)))
  }
  grid <- confirm_grid(p$b$time, cfg_s, cfg_confirm)
  out <- list(mk(CONFIRM_REAL, NA_real_, NA_real_, confirm_stat(p$b, period, cfg_s, cfg_confirm, grid)))
  if (identical(row$half, "check")) {
    for (d in cfg_calibrate$inj_depths) {
      flux <- inject_box(p$nl$time, p$nl$flux, period, t0_star, cfg_calibrate$inj_duration, d)
      bi <- bin_lightcurve(p$nl$time, flux, p$nl$err, width = width)
      out[[length(out) + 1L]] <- mk(CONFIRM_INJECTED, d, t0_star, confirm_stat(bi, period, cfg_s, cfg_confirm, grid))
    }
  }
  dplyr::bind_rows(out)
}

# ---- the tables ----------------------------------------------------------------------------------------------------------

# The leading columns of a cutoff-table row (what plan 0030's confirm_cutoffs_tables() puts first), for one scope.
confirm_cutoff_head <- function(cfg_confirm, sector, cadence, scope, class, lo, hi, p) {
  rng <- cfg_confirm$confirm_range_d
  tibble::tibble(scope = scope, class = as.integer(class), sector = as.integer(sector), cadence = cadence, range_lo_d = rng[1],
                 range_hi_d = rng[2], window_d = cfg_confirm$confirm_window_d, tessmag_lo = lo, tessmag_hi = hi,
                 n_sectors = as.integer(cfg_confirm$confirm_n_sectors), min_sectors = as.integer(cfg_confirm$confirm_min_sectors),
                 far_target = cfg_confirm$confirm_far, sector_far = p, conf = cfg_confirm$confirm_conf)
}

# The cutoff, its held-out check, the unjudged tables and the power from a statistics table, with the statistic's denominator
# following `rule` (the stored z is recomputed, never trusted). `stats`: one row per statistic (tic_id, half, class, camera,
# period_d, kind real / injected, depth, s, med_off, mad_off, n_off; n_transits if known); `breaks`: the brightness-class edges
# (confirm_class_breaks()); `sector`, `cadence`: the labels of the table; `evidence`: what the stars are, and a table whose
# evidence starts with "post hoc" is never usable (usable FALSE, whatever its verdict, with that text as usable_reason), so the
# unchanged confirm_gate() refuses it. With rule "undefined" it equals confirm_cutoffs_tables() on every column but sector,
# cadence and the added ones. Returns list(cutoffs, by_camera, power, report); report holds the unjudged exceedances of the check
# half by capped / not capped, by n_off and by transits covered.
confirm_recompute <- function(stats, breaks, cfg_confirm, rule, sector, cadence, evidence) {
  need <- c("tic_id", "half", "class", "camera", "period_d", "kind", "depth", "s", "med_off", "mad_off", "n_off")
  absent <- setdiff(need, names(stats))
  if (length(absent) > 0L) {
    cli::cli_abort(c("x" = "The statistics lack the column{?s} {absent}."))
  }
  posthoc <- startsWith(evidence, CONFIRM_POSTHOC_PREFIX)
  stats$z <- confirm_z_rule(stats$s, stats$med_off, stats$mad_off, stats$n_off, rule, cfg_confirm)
  stats$capped <- confirm_capped(stats$s, stats$med_off, stats$mad_off, stats$n_off, rule, cfg_confirm)
  real <- stats[stats$kind == CONFIRM_REAL, , drop = FALSE]
  if (nrow(real) == 0L || anyDuplicated(real$tic_id) > 0L) {
    cli::cli_abort(c("x" = "The statistics must hold exactly one real row for each star.",
                     "i" = "{length(unique(real$tic_id))} star{?s} in {nrow(real)} real row{?s}."))
  }
  conf <- cfg_confirm$confirm_conf
  k_min <- cfg_confirm$confirm_min_sectors
  n_sec <- cfg_confirm$confirm_n_sectors
  p <- confirm_sector_far(cfg_confirm$confirm_far, n_sec, k_min)
  derive <- real$half == "derive"
  check <- real$half == "check"
  ct <- confirm_cutoff(real$z[derive], p, conf)
  n_cl <- length(breaks) - 1L
  rng <- cfg_confirm$confirm_range_d
  chk <- if (ct$ok) confirm_check(real$z[check], real$class[check], ct$cutoff, p, conf) else NULL
  state <- function(lo, hi) if (is.na(lo)) NA_character_ else if (lo > p) "FAIL" else if (hi <= CONFIRM_PASS_FACTOR * p) "PASS" else "INDETERMINATE"
  head_row <- function(scope, class, lo, hi) confirm_cutoff_head(cfg_confirm, sector, cadence, scope, class, lo, hi, p)
  na_tail <- function() {
    tibble::tibble(n_derive = NA_integer_, n_undefined_derive = NA_integer_, cutoff_z = ct$cutoff, k = NA_integer_,
                   far_hat = NA_real_, far_ci_hi = NA_real_, n_check = NA_integer_, n_undefined_check = NA_integer_,
                   check_k = NA_integer_, check_ci_lo = NA_real_, check_ci_hi = NA_real_, verdict = NA_character_,
                   reason = NA_character_, gate_far_of_record = NA_real_, gate_far_class = NA_real_, usable = NA,
                   source = CONFIRM_SOURCE, spread_rule = rule, evidence = evidence,
                   usable_reason = NA_character_, n_capped_derive = NA_integer_, n_capped_check = NA_integer_)
  }
  by_class <- if (is.null(chk)) NULL else chk$by_class
  gate_far <- if (is.null(by_class) || nrow(by_class) == 0L) NA_real_ else max(confirm_gate_far(by_class$ci_hi, n_sec, k_min))
  overall <- na_tail()
  overall$n_derive <- sum(derive)
  overall$n_undefined_derive <- ct$n_undefined
  overall$k <- ct$k
  overall$far_hat <- ct$estimate
  overall$far_ci_hi <- ct$ci_hi
  overall$n_capped_derive <- as.integer(sum(real$capped[derive]))
  overall$n_capped_check <- as.integer(sum(real$capped[check]))
  if (is.null(chk)) {
    overall$verdict <- "INDETERMINATE"
    overall$reason <- paste("no cutoff:", ct$reason)
    overall$usable <- FALSE
  } else {
    overall$n_check <- chk$overall$n
    overall$n_undefined_check <- chk$overall$n_undefined
    overall$check_k <- chk$overall$k
    overall$check_ci_lo <- chk$overall$ci_lo
    overall$check_ci_hi <- chk$overall$ci_hi
    overall$verdict <- chk$verdict
    overall$reason <- chk$reason
    overall$gate_far_of_record <- gate_far
    overall$usable <- identical(chk$verdict, "PASS") && !posthoc
  }
  if (posthoc) {
    overall$usable <- FALSE
    overall$usable_reason <- evidence
  }
  rows <- list(dplyr::bind_cols(head_row(CONFIRM_ALL, NA_integer_, breaks[1], breaks[length(breaks)]), overall))
  for (cl in seq_len(n_cl)) {
    r <- na_tail()
    in_cl <- real$class %in% cl
    r$n_derive <- sum(derive & in_cl)
    r$n_undefined_derive <- sum(derive & in_cl & !is.finite(real$z))
    cc <- if (is.null(by_class)) NULL else by_class[by_class$class == cl, , drop = FALSE]
    if (!is.null(cc) && nrow(cc) == 1L) {
      r$n_check <- cc$n
      r$n_undefined_check <- cc$n_undefined
      r$check_k <- cc$k
      r$check_ci_lo <- cc$ci_lo
      r$check_ci_hi <- cc$ci_hi
      r$verdict <- state(cc$ci_lo, cc$ci_hi)
      r$gate_far_class <- confirm_gate_far(cc$ci_hi, n_sec, k_min)
    }
    rows[[length(rows) + 1L]] <- dplyr::bind_cols(head_row(paste0("class_", cl), cl, breaks[cl], breaks[cl + 1L]), r)
  }
  cutoffs <- dplyr::bind_rows(rows)

  # the unjudged exceedances of the check half, by camera and by period bin (as plan 0030's tables), then by capped / not
  # capped, by n_off and by transits covered
  cz <- real$z[check]
  hit <- if (ct$ok) !is.finite(cz) | cz >= ct$cutoff else rep(NA, length(cz))
  chk_rows <- real[check, , drop = FALSE]
  grp <- function(by, key) {
    dplyr::bind_rows(lapply(sort(unique(key)), function(g) {
      sel <- key == g
      dplyr::bind_cols(tibble::tibble(by = by, group = as.character(g)),
                       if (ct$ok) confirm_share(sum(hit[sel]), sum(sel), conf) else
                         tibble::tibble(n = sum(sel), k = NA_integer_, share = NA_real_, ci_lo = NA_real_, ci_hi = NA_real_))
    }))
  }
  w <- cfg_confirm$confirm_window_d
  lo <- rng[1] + w
  hi <- rng[2] - w
  nb <- cfg_confirm$confirm_n_period_bins
  bin <- pmin(floor((chk_rows$period_d - lo) / (hi - lo) * nb) + 1L, nb)
  edges <- lo + (seq_len(nb + 1L) - 1L) * (hi - lo) / nb
  bin_label <- sprintf("%.2f-%.2f d", edges[bin], edges[bin + 1L])
  cam <- ifelse(is.na(chk_rows$camera), "unknown", as.character(chk_rows$camera))
  by_camera <- dplyr::bind_rows(grp("camera", cam), grp("period_bin", bin_label))
  report <- dplyr::bind_rows(
    grp("spread", ifelse(chk_rows$capped, "capped", "not capped")),
    grp("n_off", chk_rows$n_off),
    if ("n_transits" %in% names(chk_rows)) grp("transits", ifelse(chk_rows$n_transits >= 3L, "3+", as.character(chk_rows$n_transits)))
  )

  # power: the check stars with a box injected, at or above the cutoff (an undefined z is not a detection), per depth and class
  inj <- stats[stats$kind == CONFIRM_INJECTED & stats$tic_id %in% real$tic_id[check], , drop = FALSE]
  inj$class <- real$class[match(inj$tic_id, real$tic_id)]
  power <- if (nrow(inj) == 0L || !ct$ok) {
    tibble::tibble(depth = numeric(), class = character(), n = integer(), n_pass = integer(), share = numeric(),
                   ci_lo = numeric(), ci_hi = numeric())
  } else {
    dplyr::bind_rows(lapply(sort(unique(inj$depth)), function(d) {
      dd <- inj[inj$depth == d, , drop = FALSE]
      dplyr::bind_rows(lapply(c("all", as.character(seq_len(n_cl))), function(cl) {
        sel <- if (cl == "all") rep(TRUE, nrow(dd)) else dd$class %in% as.integer(cl)
        n <- sum(sel)
        k <- sum(is.finite(dd$z[sel]) & dd$z[sel] >= ct$cutoff)
        ci <- if (n > 0L) stats::binom.test(k, n, conf.level = conf)$conf.int else c(NA_real_, NA_real_)
        tibble::tibble(depth = d, class = cl, n = as.integer(n), n_pass = as.integer(k),
                       share = if (n > 0L) k / n else NA_real_, ci_lo = ci[[1]], ci_hi = ci[[2]])
      }))
    }))
  }
  list(cutoffs = cutoffs, by_camera = by_camera, power = power, report = report)
}

# The overall row of a sector that is not scored (a stop rule fired, or no star is eligible): INDETERMINATE, no cutoff, never usable.
confirm_fresh_unscored <- function(cfg_confirm, sector, cadence, reason, evidence, rule) {
  p <- confirm_sector_far(cfg_confirm$confirm_far, cfg_confirm$confirm_n_sectors, cfg_confirm$confirm_min_sectors)
  dplyr::bind_cols(
    confirm_cutoff_head(cfg_confirm, sector, cadence, CONFIRM_ALL, NA_integer_, NA_real_, NA_real_, p),
    tibble::tibble(n_derive = NA_integer_, n_undefined_derive = NA_integer_, cutoff_z = NA_real_, k = NA_integer_,
                   far_hat = NA_real_, far_ci_hi = NA_real_, n_check = NA_integer_, n_undefined_check = NA_integer_,
                   check_k = NA_integer_, check_ci_lo = NA_real_, check_ci_hi = NA_real_, verdict = "INDETERMINATE",
                   reason = paste("not scored:", reason), gate_far_of_record = NA_real_, gate_far_class = NA_real_, usable = FALSE,
                   source = CONFIRM_SOURCE, spread_rule = rule, evidence = evidence, usable_reason = reason,
                   n_capped_derive = NA_integer_, n_capped_check = NA_integer_))
}

# The cutoff tables of the fresh sectors (cfg_fresh$confirm_fresh_sectors), one set per sector and cadence: confirm_recompute()
# on that sector's statistics, with the stars' accounting added to the overall row (stars in the list, removed as claimed and
# as sampled, sampled, failed fetches, without a magnitude, eligible). The cadence label names the native cadence (the sector's
# median exptime_s, rounded). A sector whose stop rule fired, or without an eligible star, gets an INDETERMINATE overall row
# and nothing else. `stats`: the fresh statistics table (with sector); `ids`: confirm_fresh_eligible(); `prep`:
# confirm_fresh_prep_one() rows; `removed`: confirm_fresh_stack()$removed. Returns list(cutoffs, by_camera, power, report), each
# with a sector column.
confirm_fresh_cutoff_tables <- function(stats, ids, prep, removed, cfg_confirm, cfg_fresh, cfg_search) {
  status <- confirm_fresh_sector_status(prep, cfg_fresh)
  rule <- cfg_fresh$confirm_spread_rule
  parts <- lapply(cfg_fresh$confirm_fresh_sectors, function(s) {
    s <- as.integer(s)
    st <- status[status$sector == s, , drop = FALSE]
    pr <- prep[prep$sector == s, , drop = FALSE]
    rm <- removed[removed$sector == s, , drop = FALSE]
    ids_s <- ids[ids$sector == s, , drop = FALSE]
    exp_s <- stats::median(pr$exptime_s[is.finite(pr$exptime_s)])
    cadence <- sprintf("QLP %s s binned to %g min", if (is.finite(exp_s)) format(round(exp_s), trim = TRUE) else "unknown",
                       cfg_search$bin_minutes)
    counts <- list(n_target_list = if (nrow(rm) == 1L) rm$n_list else NA_integer_,
                   n_removed_claims = if (nrow(rm) == 1L) rm$n_removed_claims else NA_integer_,
                   n_removed_sampled = if (nrow(rm) == 1L) rm$n_removed_sampled else NA_integer_,
                   n_sampled = nrow(pr), n_fetch_failed = sum(pr$status != "ok"),
                   n_no_tessmag = sum(pr$status == "ok" & !is.finite(pr$tessmag)),
                   n_ineligible_other = sum(pr$status == "ok" & is.finite(pr$tessmag) & !pr$eligible), n_eligible = sum(pr$eligible))
    counts <- lapply(counts, as.integer)
    why <- if (nrow(st) == 0L) "no stars were sampled" else if (!st$scored) st$reason else if (nrow(ids_s) == 0L) "no eligible star" else NA_character_
    if (!is.na(why)) {
      cu <- confirm_fresh_unscored(cfg_confirm, s, cadence, why, CONFIRM_FRESH_EVIDENCE, rule)
      other <- list(by_camera = NULL, power = NULL, report = NULL)
    } else {
      r <- confirm_recompute(stats[stats$sector == s, , drop = FALSE], confirm_class_breaks(ids_s$tessmag, cfg_confirm$confirm_n_classes),
                             cfg_confirm, rule, s, cadence, CONFIRM_FRESH_EVIDENCE)
      cu <- r$cutoffs
      other <- r[c("by_camera", "power", "report")]
    }
    for (nm in names(counts)) {
      cu[[nm]] <- c(counts[[nm]], rep(NA_integer_, nrow(cu) - 1L))
    }
    c(list(cutoffs = cu), other)
  })
  tag <- function(x, s) {
    if (is.null(x)) {
      return(NULL)
    }
    x$sector <- rep(as.integer(s), nrow(x))
    x[c("sector", setdiff(names(x), "sector"))]
  }
  pick <- function(part) dplyr::bind_rows(Map(function(p, s) tag(p[[part]], s), parts, cfg_fresh$confirm_fresh_sectors))
  list(cutoffs = dplyr::bind_rows(lapply(parts, `[[`, "cutoffs")), by_camera = pick("by_camera"), power = pick("power"),
       report = pick("report"))
}

# Part A: plan 0030's Sector 98 stars with the capped spread, recomputed from the committed statistics (no light curve is read)
# and the class bounds of the committed cutoff table. Its evidence says post hoc, so the table is never usable.
# `stats_csv`, `cutoffs_csv`: plans/confirm_stats.csv and plans/confirm_cutoffs.csv. Returns confirm_recompute()'s list.
confirm_posthoc_tables <- function(stats_csv, cutoffs_csv, cfg_confirm, cfg_search, cfg_fresh, evidence) {
  stats <- utils::read.csv(stats_csv, stringsAsFactors = FALSE, na.strings = "NA")
  old <- utils::read.csv(cutoffs_csv, stringsAsFactors = FALSE, na.strings = "NA")
  breaks <- c(old$tessmag_lo[old$scope == CONFIRM_ALL], old$tessmag_hi[old$scope != CONFIRM_ALL])
  confirm_recompute(stats, breaks, cfg_confirm, cfg_fresh$confirm_spread_rule, cfg_confirm$sector,
                    sprintf("QLP binned to %g min", cfg_search$bin_minutes), evidence)
}
