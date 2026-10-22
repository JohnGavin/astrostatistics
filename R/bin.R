# Light-curve preparation: normalise, bin, robust scatter, injection.

# Divide flux and error by the median flux (relative flux ~ 1).
normalise_lc <- function(time, flux, err) {
  med <- stats::median(flux)
  if (!is.finite(med) || med <= 0) {
    cli::cli_abort("Median flux must be positive and finite, got {med}.")
  }
  list(time = time, flux = flux / med, err = err / med)
}

# Average consecutive points into bins of `width` days. Bin error is
# sqrt(sum(err^2)) / n. Returns one row per non-empty bin.
bin_lightcurve <- function(time, flux, err, width = CONFIG$bin_minutes / 1440) {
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
