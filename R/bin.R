# Light-curve preparation: normalise, bin, robust scatter, injection.

# Segment number (1, 2, ...) of each cadence of a time-sorted series: a gap
# between consecutive cadences LONGER than `gap_days` starts a new segment (a
# gap exactly equal to it does not).
segment_ids <- function(time, gap_days) {
  if (length(time) == 0L) {
    return(integer())
  }
  as.integer(cumsum(c(TRUE, diff(time) > gap_days)))
}

# Normalise each segment separately: split at gaps longer than `gap_days`,
# divide flux and error by that segment's own median (relative flux ~ 1), and
# drop segments with fewer than `min_points` cadences. `time` must be sorted.
# Returns time, flux, err and the segment number of each kept cadence. With
# gap_days = Inf the whole curve is one segment (the old global normalisation).
normalise_lc <- function(time, flux, err, gap_days, min_points) {
  if (is.unsorted(time)) {
    cli::cli_abort(c(
      "x" = "Cadence times must be sorted to find segments.",
      "i" = "Sort each star by time before normalising."
    ))
  }
  seg <- segment_ids(time, gap_days)
  n_seg <- if (length(seg) == 0L) 0L else max(seg)
  seg_n <- tabulate(seg, nbins = n_seg)
  med <- vapply(seq_len(n_seg), function(i) stats::median(flux[seg == i]),
                numeric(1))
  # a segment that is going to be dropped needs no valid median
  bad <- which(seg_n >= min_points & (!is.finite(med) | med <= 0))
  if (length(bad) > 0L) {
    cli::cli_abort(c(
      "x" = "Median flux of segment {bad[1]} must be positive and finite, got {med[bad[1]]}.",
      "i" = "Segments failing: {length(bad)} of {n_seg}."
    ))
  }
  keep <- seg_n[seg] >= min_points
  seg_med <- med[seg]
  list(
    time = time[keep], flux = (flux / seg_med)[keep],
    err = (err / seg_med)[keep], segment = seg[keep]
  )
}

# Average consecutive points into bins of `width` days. Bin error is
# sqrt(sum(err^2)) / n. Returns one row per non-empty bin.
bin_lightcurve <- function(time, flux, err, width) {
  if (length(time) == 0) {
    return(tibble::tibble(time = numeric(), flux = numeric(),
                          err = numeric(), n = integer()))
  }
  idx <- floor((time - min(time)) / width)
  sums <- rowsum(cbind(time, flux, err2 = err^2, one = 1), idx,
                 reorder = TRUE)
  n <- sums[, "one"]
  tibble::tibble(
    time = unname(sums[, "time"] / n),
    flux = unname(sums[, "flux"] / n),
    err = unname(sqrt(sums[, "err2"]) / n),
    n = as.integer(n)
  )
}

# Robust scatter: 1.4826 * MAD.
robust_sd <- function(x) {
  stats::mad(x, na.rm = TRUE)
}

# Multiply flux by (1 - depth) inside a periodic box of given duration.
inject_box <- function(time, flux, period, t0, duration, depth) {
  phase <- ((time - t0 + period / 2) %% period) - period / 2
  in_transit <- abs(phase) < duration / 2
  flux[in_transit] <- flux[in_transit] * (1 - depth)
  flux
}
