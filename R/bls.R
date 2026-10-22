# Box least squares search via astropy (through reticulate), the tested
# oracle. The grid matches bench/bls_bench.py.

# Indices of the top_n highest peaks, masking +-mask_frac around each chosen
# period and around its simple harmonics (x2, x1/2, x3, x1/3) so the next peak
# is a different signal, not an alias of the first.
pick_peaks <- function(periods, power, top_n = CONFIG$bls_top_n,
                       mask_frac = CONFIG$peak_mask_frac) {
  keep <- rep(TRUE, length(periods))
  out <- integer()
  for (i in seq_len(top_n)) {
    cand <- which(keep & is.finite(power))
    if (length(cand) == 0) break
    j <- cand[which.max(power[cand])]
    out <- c(out, j)
    for (m in c(1, 2, 0.5, 3, 1 / 3)) {
      keep <- keep & abs(periods - m * periods[j]) > mask_frac * m * periods[j]
    }
  }
  out
}

# Search one (already binned) light curve. Returns a tibble, one row per peak:
# period, t0, duration, depth, depth_err, snr, power, odd/even depths.
# `time`, `flux`, `err` are plain numeric vectors.
bls_search <- function(time, flux, err,
                       top_n = CONFIG$bls_top_n,
                       durations = CONFIG$bls_durations,
                       min_period = CONFIG$bls_min_period,
                       max_period = CONFIG$bls_max_period,
                       frequency_factor = CONFIG$bls_frequency_factor,
                       objective = CONFIG$bls_objective,
                       mask_frac = CONFIG$peak_mask_frac) {
  ap <- reticulate::import("astropy.timeseries", convert = TRUE)
  bls <- ap$BoxLeastSquares(time, flux, dy = err)
  periods <- bls$autoperiod(durations, minimum_period = min_period,
                            maximum_period = max_period,
                            frequency_factor = frequency_factor)
  res <- bls$power(periods, durations, objective = objective, method = "fast")
  periods <- as.numeric(periods)
  power <- as.numeric(res$power)
  j <- pick_peaks(periods, power, top_n, mask_frac)

  rows <- lapply(seq_along(j), function(rank) {
    k <- j[rank]
    period <- periods[k]
    dur <- as.numeric(res$duration)[k]
    t0 <- as.numeric(res$transit_time)[k]
    st <- reticulate::py_to_r(bls$compute_stats(period, dur, t0))
    eo <- odd_even_sigma(st)
    tibble::tibble(
      rank = rank, period = period, t0 = t0, duration = dur,
      depth = as.numeric(res$depth)[k], depth_err = as.numeric(res$depth_err)[k],
      snr = as.numeric(res$depth_snr)[k], power = power[k],
      depth_odd = eo$odd, depth_even = eo$even, odd_even_sigma = eo$sigma
    )
  })
  dplyr::bind_rows(rows)
}

# Odd/even transit depth difference in sigma, NA when either is undefined.
odd_even_sigma <- function(stats_list) {
  pair <- function(x) as.numeric(unlist(x))
  odd <- pair(stats_list$depth_odd)
  even <- pair(stats_list$depth_even)
  ok <- length(odd) == 2 && length(even) == 2 &&
    all(is.finite(c(odd, even))) && sqrt(odd[2]^2 + even[2]^2) > 0
  list(
    odd = if (length(odd) >= 1) odd[1] else NA_real_,
    even = if (length(even) >= 1) even[1] else NA_real_,
    sigma = if (ok) (odd[1] - even[1]) / sqrt(odd[2]^2 + even[2]^2) else NA_real_
  )
}

# One row per individual transit of a signal inside the data span.
# Out-of-transit reference: median and robust scatter of points outside the
# signal's transit windows. Events with no points in the data get n_in = 0
# and NA depth/snr (they are kept so gaps are visible).
transit_events <- function(time, flux, period, t0, duration) {
  k <- ceiling((min(time) - t0) / period):floor((max(time) - t0) / period)
  mid <- t0 + k * period
  phase <- ((time - t0 + period / 2) %% period) - period / 2
  in_any <- abs(phase) < duration / 2
  oot <- flux[!in_any]
  ref <- stats::median(oot)
  sd_pt <- robust_sd(oot)
  rows <- lapply(mid, function(m) {
    sel <- abs(time - m) < duration / 2
    n_in <- sum(sel)
    depth <- if (n_in > 0) ref - mean(flux[sel]) else NA_real_
    err <- if (n_in > 0) sd_pt / sqrt(n_in) else NA_real_
    tibble::tibble(time = m, depth = depth, n_in = as.integer(n_in),
                   snr = depth / err)
  })
  dplyr::bind_rows(rows)
}
