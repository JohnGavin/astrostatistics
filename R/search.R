# Per-star search: real light curve (top peaks) plus its flipped twin
# (best peak only, a noise measurement).

timed <- function(expr) {
  t0 <- proc.time()[["elapsed"]]
  value <- expr
  list(value = value, seconds = proc.time()[["elapsed"]] - t0)
}

empty_search <- function(tic_id, status) {
  list(
    summary = tibble::tibble(
      tic_id = tic_id, search_status = status, n_binned = NA_integer_,
      noise_ppm = NA_real_, bin_seconds = NA_real_, bls_seconds = NA_real_,
      flipped_best_snr = NA_real_, flipped_best_period = NA_real_,
      flipped_seconds = NA_real_
    ),
    signals = NULL, events = NULL
  )
}

# Prepare a star's cadences: normalise each segment, trim its edges, then bin.
prepare_binned <- function(cadences, bin_minutes, gap_days, min_points,
                           trim_days) {
  nl <- prepare_lc(cadences$time, cadences$flux, cadences$flux_err,
                   gap_days, min_points, trim_days)
  bin_lightcurve(nl$time, nl$flux, nl$err, width = bin_minutes / 1440)
}

# item: list(manifest, cadences) from fetch_reduce_star().
search_one <- function(item, cfg) {
  tic_id <- item$manifest$tic_id
  if (is.null(item$cadences)) {
    return(empty_search(tic_id, "no_data"))
  }
  if (nrow(item$cadences) == 0) {
    return(empty_search(tic_id, "no_good_rows"))
  }
  binned <- timed(prepare_binned(item$cadences, cfg$bin_minutes,
                                 cfg$seg_gap_days, cfg$seg_min_points,
                                 cfg$seg_edge_trim_days))
  b <- binned$value
  if (nrow(b) < cfg$min_binned_points) {
    return(empty_search(tic_id, "too_few_points"))
  }
  real <- timed(bls_search(b$time, b$flux, b$err, cfg))
  # Flip about 1: dips become bumps, so any "transit" found is noise.
  flip <- timed(bls_search(b$time, 2 - b$flux, b$err, cfg, top_n = 1L))

  sig <- real$value
  events <- dplyr::bind_rows(lapply(seq_len(nrow(sig)), function(i) {
    ev <- transit_events(b$time, b$flux, sig$period[i], sig$t0[i],
                         sig$duration[i])
    dplyr::bind_cols(tibble::tibble(tic_id = tic_id, rank = sig$rank[i]), ev)
  }))
  list(
    summary = tibble::tibble(
      tic_id = tic_id, search_status = "ok", n_binned = nrow(b),
      noise_ppm = robust_sd(b$flux) * 1e6,
      bin_seconds = binned$seconds, bls_seconds = real$seconds,
      flipped_best_snr = flip$value$snr[1],
      flipped_best_period = flip$value$period[1],
      flipped_seconds = flip$seconds
    ),
    signals = dplyr::bind_cols(tibble::tibble(tic_id = tic_id), sig),
    events = events
  )
}

# Stack the per-star results into the three level tables.
combine_search <- function(results) {
  list(
    summary = dplyr::bind_rows(lapply(results, `[[`, "summary")),
    signals = dplyr::bind_rows(lapply(results, `[[`, "signals")),
    events = dplyr::bind_rows(lapply(results, `[[`, "events"))
  )
}
