# Minimal calibration at stage 1a: one injection-recovery positive control,
# one depth-0 negative control, and the flipped-light-curve noise peaks
# (collected per star in search_one()).

recovered <- function(found_period, inj_period, tol = CONFIG$inj_tolerance) {
  is.finite(found_period) && abs(found_period - inj_period) / inj_period < tol
}

# Pick the control star: lowest binned noise among searched stars.
pick_control_star <- function(summary) {
  ok <- summary[summary$search_status == "ok", , drop = FALSE]
  if (nrow(ok) == 0) {
    cli::cli_abort("No searched star available for the injection controls.")
  }
  ok$tic_id[which.min(ok$noise_ppm)]
}

# Inject a box of the given depth into the star's raw normalised cadences,
# bin, search, and report whether the injected period is the best peak.
run_injection <- function(cadences, depth_sigma, cfg = CONFIG, kind) {
  nl <- normalise_lc(cadences$time, cadences$flux, cadences$flux_err)
  base <- bin_lightcurve(nl$time, nl$flux, nl$err, width = cfg$bin_minutes / 1440)
  depth <- depth_sigma * robust_sd(base$flux)
  flux <- inject_box(nl$time, nl$flux, cfg$inj_period,
                     t0 = min(nl$time) + 0.5, duration = cfg$inj_duration,
                     depth = depth)
  b <- bin_lightcurve(nl$time, flux, nl$err, width = cfg$bin_minutes / 1440)
  res <- timed(bls_search(b$time, b$flux, b$err, top_n = 1L))
  tibble::tibble(
    kind = kind, tic_id = cadences$tic_id[1],
    inj_period = cfg$inj_period, inj_depth = depth,
    best_period = res$value$period[1], best_snr = res$value$snr[1],
    recovered = recovered(res$value$period[1], cfg$inj_period,
                          cfg$inj_tolerance),
    seconds = res$seconds
  )
}

calibration_table <- function(summary, cadences, cfg = CONFIG) {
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
    recovered = NA, seconds = flipped$flipped_seconds
  )
  dplyr::bind_rows(pos, neg, flipped)
}
