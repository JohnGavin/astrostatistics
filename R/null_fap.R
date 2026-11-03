# Noise-only false-alarm rate of the Sector 6 dip (plans/0011-positive-control.md,
# second amendment of 2026-11-03; ISSUES.md #9). The settings, the nulls and the
# decision rule are the plan's words, committed before any draw. The BLS spectrum
# and the "power at a period" statistic are the fold's own (R/fold_sector.R).

# One home for the plan's numbers.
NULL_FAP_PLAN <- list(
  block_days = 1, # block length of the shuffle
  draws_sector6 = 1000L, # per null (N1, N2)
  draws_control = 300L, # Sector 32, N1 only
  seed = 2098L, # the project's inj_seed; draw d uses seed + d
  workers = 6L,
  alpha = 0.05, # level of the verdict
  conf = 0.95 # confidence of the interval
)

# Move the flux values in blocks of `block_n` consecutive points: the full blocks
# are permuted among the full-block positions (a seeded permutation), a partial
# block at the end stays where it is. Time stamps and errors are NOT moved (the
# caller keeps them), so the cadence and gap pattern are those of the star, any
# periodic structure is destroyed, and the noise inside a block is kept.
block_shuffle_flux <- function(flux, block_n, seed) {
  block_n <- as.integer(block_n)
  n_blocks <- length(flux) %/% block_n
  if (length(block_n) != 1L || is.na(block_n) || block_n < 1L || n_blocks < 2L) {
    cli::cli_abort(c("x" = "Need a block length of at least 1 point and at least two full blocks.",
                     "i" = "{length(flux)} point{?s}, block of {block_n}."))
  }
  perm <- withr::with_seed(seed, sample.int(n_blocks),
                           .rng_kind = "Mersenne-Twister", .rng_normal_kind = "Inversion",
                           .rng_sample_kind = "Rejection")
  idx <- seq_along(flux)
  full <- n_blocks * block_n
  idx[seq_len(full)] <- as.vector(vapply(perm, function(k) (k - 1L) * block_n + seq_len(block_n),
                                         integer(block_n)))
  flux[idx]
}

# A null light curve from a binned one `b` (time, flux, err): `flipped` first
# applies the pipeline's flip (2 - flux), then the flux is block-shuffled with
# `block_days` converted to points by the median time step. Times and errors are
# unchanged.
null_light_curve <- function(b, flipped, seed, block_days = NULL_FAP_PLAN$block_days) {
  step <- stats::median(diff(b$time))
  if (!is.finite(step) || step <= 0) {
    cli::cli_abort(c("x" = "The light curve needs increasing, finite times."))
  }
  flux <- if (flipped) 2 - b$flux else b$flux
  b$flux <- block_shuffle_flux(flux, max(1L, round(block_days / step)), seed)
  b
}

# POST HOC (N3): set the flux of every point within `half_width` days of a
# predicted transit of any (period, t0, half_width) triple to the light curve's
# median, so strong real dips cannot build periodic patterns after a shuffle.
# `peaks` has period, t0 and duration (spectrum_peaks()); half-width = one duration.
mask_peak_events <- function(b, peaks) {
  if (nrow(peaks) == 0L || anyNA(peaks[c("period", "t0", "duration")])) {
    cli::cli_abort(c("x" = "{.arg peaks} needs at least one row with period, t0 and duration."))
  }
  hit <- rep(FALSE, length(b$time))
  for (k in seq_len(nrow(peaks))) {
    ph <- ((b$time - peaks$t0[k] + peaks$period[k] / 2) %% peaks$period[k]) - peaks$period[k] / 2
    hit <- hit | abs(ph) <= peaks$duration[k]
  }
  b$flux[hit] <- stats::median(b$flux)
  attr(b, "n_masked") <- sum(hit)
  b
}

# Points beyond `k` robust standard deviations below and above the median.
tail_counts <- function(flux, k = 3) {
  m <- stats::median(flux)
  s <- robust_sd(flux)
  c(below = sum(flux < m - k * s), above = sum(flux > m + k * s), n = length(flux), robust_sd = s)
}

# The statistic: the highest BLS power among trial periods within `tol` (relative)
# of `claimed` on the pipeline's grid: the fold's `power` (spectrum_at()).
window_power <- function(b, claimed, tol, cfg) {
  spectrum_at(bls_spectrum(b$time, b$flux, b$err, cfg), claimed, tol)$power
}

# False-alarm probability of `k` exceedances in `n` draws: k / n with a two-sided
# Clopper-Pearson interval, and the add-one estimate (k + 1) / (n + 1), which is
# never 0.
fap_estimate <- function(k, n, conf = NULL_FAP_PLAN$conf) {
  if (length(k) != 1L || length(n) != 1L || is.na(k) || is.na(n) || n < 1 || k < 0 || k > n) {
    cli::cli_abort(c("x" = "Need 0 <= k <= n and n >= 1.", "i" = "Got k = {k}, n = {n}."))
  }
  ci <- stats::binom.test(k, n, conf.level = conf)$conf.int
  tibble::tibble(k = as.integer(k), n = as.integer(n), p = k / n, ci_lo = ci[[1]], ci_hi = ci[[2]],
                 p_add_one = (k + 1) / (n + 1))
}

# Verdict at level `alpha` from the interval: DISTINGUISHABLE if the upper bound
# is below alpha, NOT DISTINGUISHABLE if the lower bound is at or above it,
# INDETERMINATE if the interval contains it (or a bound is missing).
fap_verdict <- function(ci_lo, ci_hi, alpha = NULL_FAP_PLAN$alpha) {
  if (is.na(ci_lo) || is.na(ci_hi)) {
    return("INDETERMINATE")
  }
  if (ci_hi < alpha) {
    "DISTINGUISHABLE"
  } else if (ci_lo >= alpha) {
    "NOT DISTINGUISHABLE"
  } else {
    "INDETERMINATE"
  }
}

# The plan's overall verdict: the N1 verdict, valid only if the Sector 32 control
# is DISTINGUISHABLE, the stored spectrum reproduced the fold's observed power,
# and N2 gives the same verdict as N1. Otherwise INDETERMINATE with the reason.
null_fap_overall <- function(v_n1, v_control, v_n2, reproduced) {
  if (!isTRUE(reproduced)) {
    return(list(verdict = "INDETERMINATE", reason = "the spectrum does not reproduce the fold's observed power"))
  }
  if (!identical(v_control, "DISTINGUISHABLE")) {
    return(list(verdict = "INDETERMINATE",
                reason = paste0("the Sector 32 control is ", v_control, ", not DISTINGUISHABLE: the null cannot tell a real signal from noise")))
  }
  if (!identical(v_n1, v_n2)) {
    return(list(verdict = "INDETERMINATE", reason = paste0("N1 (", v_n1, ") and N2 (", v_n2, ") disagree")))
  }
  list(verdict = v_n1, reason = "N1 and N2 agree and the control is DISTINGUISHABLE")
}
