# Minimal calibration at stage 1a: one injection-recovery positive control,
# one depth-0 negative control, and the flipped-light-curve noise peaks
# (collected per star in search_one()).

recovered <- function(found_period, inj_period, tol) {
  is.finite(found_period) && abs(found_period - inj_period) / inj_period < tol
}

# A found period at a simple multiple of the injected one (`factors`, config
# inj_alias_factors: 1/2 and 2) but not at the injected period itself. Owner
# decision 2026-11-03 (plans/0018 amendment 2): such an injection is NOT
# recovered, even when the data cannot tell the periods apart; it is reported as
# its own category, "recovered_alias" (period ambiguous), and never added to the
# recovered count. The tolerance is the injection test's own, relative to the
# aliased period (the same form as recovered()).
recovered_alias <- function(found_period, inj_period, tol, factors) {
  if (!is.finite(found_period) || recovered(found_period, inj_period, tol)) {
    return(FALSE)
  }
  target <- factors * inj_period
  any(abs(found_period - target) / target < tol)
}

# The outcome of each injection row: "recovered", "recovered_alias" or "missed"
# (NA where the flag is NA: a flipped row has no injection). Exclusive by
# construction: an alias row is never also recovered.
injection_outcome <- function(recovered, alias) {
  if (length(recovered) != length(alias)) {
    cli::cli_abort(c("x" = "{.arg recovered} and {.arg alias} must have the same length."))
  }
  if (any(!is.na(recovered) & !is.na(alias) & recovered & alias)) {
    cli::cli_abort(c("x" = "A row cannot be both recovered and a recovered alias."))
  }
  out <- ifelse(recovered, "recovered", ifelse(alias, "recovered_alias", "missed"))
  out[is.na(recovered) | is.na(alias)] <- NA_character_
  out
}

# Counts per injected depth (and in all, depth NA) of the three outcomes of the
# injection_recovery rows of a calibration table. `recovered` is the strict
# count the decision rules use; `recovered_alias` is reported beside it, never
# added to it. A table without the recovered_alias column (stored before
# 2026-11-03) gives NA for that count: it could not be decided.
injection_counts <- function(calibration) {
  inj <- calibration[calibration$kind == "injection_recovery", , drop = FALSE]
  depths <- sort(unique(inj$inj_depth))
  has_alias <- "recovered_alias" %in% names(inj)
  one <- function(d) {
    sel <- if (is.na(d)) rep(TRUE, nrow(inj)) else inj$inj_depth == d
    rec <- sum(inj$recovered[sel])
    tibble::tibble(
      depth = d, n = sum(sel), recovered = rec,
      recovered_alias = if (has_alias) sum(inj$recovered_alias[sel]) else NA_integer_,
      missed = if (has_alias) sum(sel) - rec - sum(inj$recovered_alias[sel]) else NA_integer_
    )
  }
  dplyr::bind_rows(lapply(c(depths, NA_real_), one))
}

# Pick the control star: lowest binned noise among searched stars.
pick_control_star <- function(summary) {
  ok <- summary[summary$search_status == "ok", , drop = FALSE]
  if (nrow(ok) == 0) {
    cli::cli_abort("No searched star available for the injection controls.")
  }
  ok$tic_id[which.min(ok$noise_ppm)]
}

# The binned light curve a search sees after the injection: prepare (segments,
# edge trim), inject the box, bin. Split out of inject_and_search() so a
# diagnosis can rebuild exactly the curve a stored injection row searched.
injected_binned <- function(cadences, period, depth, cfg) {
  nl <- prepare_lc(cadences$time, cadences$flux, cadences$flux_err,
                   cfg$seg_gap_days, cfg$seg_min_points, cfg$seg_edge_trim_days)
  flux <- inject_box(nl$time, nl$flux, period,
                     t0 = min(nl$time) + 0.5, duration = cfg$inj_duration,
                     depth = depth)
  bin_lightcurve(nl$time, flux, nl$err, width = cfg$bin_minutes / 1440)
}

# Inject a box of fractional `depth` and period `period` into the star's
# per-segment-normalised, edge-trimmed cadences (injection AFTER normalisation
# and trimming, so a box is neither rescaled nor put where the search has no
# data; t0 is 0.5 d after the first kept cadence), bin, search, and report the
# best peak and whether its period is within the tolerance of the injected one.
inject_and_search <- function(cadences, period, depth, cfg, kind) {
  b <- injected_binned(cadences, period, depth, cfg)
  res <- timed(bls_search(b$time, b$flux, b$err, cfg, top_n = 1L))
  tibble::tibble(
    kind = kind, tic_id = cadences$tic_id[1],
    inj_period = period, inj_depth = depth,
    best_period = res$value$period[1], best_snr = res$value$snr[1],
    recovered = recovered(res$value$period[1], period, cfg$inj_tolerance),
    recovered_alias = recovered_alias(res$value$period[1], period, cfg$inj_tolerance,
                                      cfg$inj_alias_factors),
    seconds = res$seconds
  )
}

# Stage 1a control: depth = depth_sigma times the binned point scatter, at the
# fixed control period.
run_injection <- function(cadences, depth_sigma, cfg, kind) {
  nl <- prepare_lc(cadences$time, cadences$flux, cadences$flux_err,
                   cfg$seg_gap_days, cfg$seg_min_points, cfg$seg_edge_trim_days)
  base <-bin_lightcurve(nl$time, nl$flux, nl$err, width = cfg$bin_minutes / 1440)
  inject_and_search(cadences, cfg$inj_period,
                    depth_sigma * robust_sd(base$flux), cfg, kind)
}

# Stage 1b design: inj_n_stars random searched stars x inj_depths, each pair
# at its own random period in inj_period_range. Seeded, so reproducible.
injection_design <- function(summary, cfg) {
  ok <- summary$tic_id[summary$search_status == "ok"]
  n <- min(cfg$inj_n_stars, length(ok))
  withr::with_seed(
    cfg$inj_seed,
    {
      pick <- ok[sample.int(length(ok), n)]
      design <- expand.grid(depth = cfg$inj_depths, tic_id = pick,
                            KEEP.OUT.ATTRS = FALSE)
      design$period <- stats::runif(nrow(design), cfg$inj_period_range[1],
                                    cfg$inj_period_range[2])
      tibble::as_tibble(design[, c("tic_id", "depth", "period")])
    },
    .rng_kind = "Mersenne-Twister",
    .rng_normal_kind = "Inversion",
    .rng_sample_kind = "Rejection"
  )
}

# One light curve (cadences rows) per design row, in design order. A branch of
# the injection target receives only its own element, so a worker is never
# sent the whole cadences table (that payload made workers die, plans/0007).
split_injection_lcs <- function(cadences, design) {
  lapply(design$tic_id, function(id) {
    cadences[cadences$tic_id == id, , drop = FALSE]
  })
}

# One design row + that star's light curve -> one injection result. Refuses any
# other star's rows: the payload must be exactly one star.
run_injection_row <- function(design_row, lc, cfg) {
  if (nrow(lc) == 0L || !identical(unique(lc$tic_id), design_row$tic_id)) {
    cli::cli_abort(c(
      "x" = "Injection branch got rows of the wrong star(s).",
      "i" = "Expected only tic_id {design_row$tic_id}; got {length(unique(lc$tic_id))} star(s) in {nrow(lc)} rows."
    ))
  }
  inject_and_search(lc, design_row$period, design_row$depth, cfg,
                    "injection_recovery")
}

calibration_table <- function(summary, cadences, injections, cfg) {
  tic <- pick_control_star(summary)
  cad <- cadences[cadences$tic_id == tic, , drop = FALSE]
  pos <- run_injection(cad, cfg$inj_depth_sigma, cfg, "positive_control")
  neg <- run_injection(cad, 0, cfg, "negative_control")
  flipped <- summary[summary$search_status == "ok", , drop = FALSE]
  flipped <- tibble::tibble(
    kind = "flipped", tic_id = flipped$tic_id,
    inj_period = NA_real_, inj_depth = NA_real_,
    best_period = flipped$flipped_best_period,
    best_snr = flipped$flipped_best_snr,
    recovered = NA, recovered_alias = NA, seconds = flipped$flipped_seconds
  )
  dplyr::bind_rows(pos, neg, flipped, injections)
}

# Metric label for a quantile probability: 0.99 -> "q99", 0.999 -> "q99_9".
# (Rounding to a whole percent would call 0.999 "q100", the same as p = 1.)
quantile_label <- function(p) {
  one <- function(x) gsub(".", "_", format(x * 100, trim = TRUE, digits = 7),
                          fixed = TRUE)
  paste0("q", vapply(p, one, character(1)))
}

# Empirical noise distribution from the flipped light curves, and how many
# real stars' top SNR exceeds its 99th and 99.9th percentiles and its maximum.
# Long table: metric, value.
threshold_table <- function(summary, stars, cfg) {
  ok <- summary[summary$search_status == "ok", , drop = FALSE]
  flip <- ok$flipped_best_snr[is.finite(ok$flipped_best_snr)]
  if (length(flip) == 0) {
    cli::cli_abort("No flipped light-curve SNR available for a threshold.")
  }
  q <- stats::quantile(flip, cfg$threshold_probs, names = FALSE, type = 7)
  q99 <- q[match(0.99, cfg$threshold_probs)]
  q999 <- q[match(0.999, cfg$threshold_probs)]
  fmax <- max(flip)
  real_snr <- stars$best_snr[match(ok$tic_id, stars$tic_id)]
  top <- real_snr[is.finite(real_snr)]
  tibble::tibble(
    metric = c("n_flipped", paste0("flipped_", quantile_label(cfg$threshold_probs)),
               "flipped_max", "n_real", "real_median", "real_max",
               "n_real_above_flipped_q99", "n_real_above_flipped_q99_9",
               "n_real_above_flipped_max", "n_real_above_own_flipped"),
    value = c(length(flip), q, fmax, length(top), stats::median(top), max(top),
              sum(top > q99), sum(top > q999), sum(top > fmax),
              sum(real_snr > ok$flipped_best_snr, na.rm = TRUE))
  )
}

# The same noise summary per camera. The thresholds counted against are the
# GLOBAL ones (all searched stars), so a camera is judged by one yardstick; the
# camera's own flipped quantiles are listed beside them. A camera with few
# stars cannot place a high quantile: its q99_9 is close to its own maximum.
# Long table: camera, metric, value.
threshold_by_camera <- function(summary, stars, cfg) {
  ok <- summary[summary$search_status == "ok", , drop = FALSE]
  ok$camera <- stars$camera[match(ok$tic_id, stars$tic_id)]
  ok$real_snr <- stars$best_snr[match(ok$tic_id, stars$tic_id)]
  flip_all <- ok$flipped_best_snr[is.finite(ok$flipped_best_snr)]
  if (length(flip_all) == 0) {
    cli::cli_abort("No flipped light-curve SNR available for a threshold.")
  }
  g <- stats::quantile(flip_all, c(0.99, 0.999), names = FALSE, type = 7)
  gmax <- max(flip_all)
  one <- function(d, cam) {
    f <- d$flipped_best_snr[is.finite(d$flipped_best_snr)]
    r <- d$real_snr[is.finite(d$real_snr)]
    qs <- if (length(f) > 0) {
      stats::quantile(f, cfg$threshold_probs, names = FALSE, type = 7)
    } else {
      rep(NA_real_, length(cfg$threshold_probs))
    }
    tibble::tibble(
      camera = cam,
      metric = c("n_flipped", paste0("flipped_", quantile_label(cfg$threshold_probs)),
                 "flipped_max", "n_real", "real_median", "real_max",
                 "n_real_above_global_q99", "n_real_above_global_q99_9",
                 "n_real_above_global_max"),
      value = c(length(f), qs, if (length(f) > 0) max(f) else NA_real_,
                length(r), if (length(r) > 0) stats::median(r) else NA_real_,
                if (length(r) > 0) max(r) else NA_real_,
                sum(r > g[1]), sum(r > g[2]), sum(r > gmax))
    )
  }
  cams <- sort(unique(ok$camera[!is.na(ok$camera)]))
  dplyr::bind_rows(lapply(cams, function(cam) one(ok[which(ok$camera == cam), ], cam)))
}
