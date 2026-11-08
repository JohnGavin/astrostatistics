# Why is the flipped tail heavy at CCD scale? (plans/0022-flipped-tail.md, ISSUES #24.)
# Pure functions: cohorts, the flipped event of one star, cross-star overlap, the standardised
# in-window deviation, edge distances, sky and population statistics, and the decision rule of
# the plan. No function here reads CONFIG, the network or the targets store; the script
# scripts/archive/diagnose_flipped_tail.R supplies tables and light curves. Every number (cell width, tolerances,
# numbers of null draws, seeds, percentiles, gates and the thresholds of the rule) is an argument from
# CONFIG_FLIPPED_TAIL$ft_core (config.R): this file holds none.

# ---- cohorts ------------------------------------------------------------------------------

# The two cohorts of the plan: the n_top stars with the highest flipped SNR (ties: lower
# tic_id first), and n_ctrl stars drawn at random from the other searched stars. `results`:
# tic_id, search_status, flipped_best_snr. Returns tic_id, cohort ("TOP" / "CTRL").
ft_cohorts <- function(results, n_top, n_ctrl, seed) {
  ok <- results[results$search_status == "ok" & is.finite(results$flipped_best_snr), , drop = FALSE]
  if (nrow(ok) < n_top + n_ctrl) {
    cli::cli_abort("Only {nrow(ok)} searched stars with a flipped SNR; {n_top + n_ctrl} needed.")
  }
  ok <- ok[order(-ok$flipped_best_snr, ok$tic_id), , drop = FALSE]
  top <- ok$tic_id[seq_len(n_top)]
  rest <- sort(setdiff(ok$tic_id, top))
  ctrl <- withr::with_seed(
    seed, rest[sample.int(length(rest), n_ctrl)],
    .rng_kind = "Mersenne-Twister", .rng_normal_kind = "Inversion", .rng_sample_kind = "Rejection"
  )
  tibble::tibble(tic_id = c(top, ctrl), cohort = rep(c("TOP", "CTRL"), c(n_top, n_ctrl)))
}

# ---- one star ------------------------------------------------------------------------------

# prepare_binned() of R/search.R, plus the segment edges it does not return: the first and
# last time of every kept segment BEFORE the edge trim. The binned curve equals
# prepare_binned()'s (a test keeps them equal).
ft_prepare <- function(cadences, cfg) {
  nl <- normalise_lc(cadences$time, cadences$flux, cadences$flux_err, cfg$seg_gap_days, cfg$seg_min_points)
  edges <- list(start = as.numeric(tapply(nl$time, nl$segment, min)),
                end = as.numeric(tapply(nl$time, nl$segment, max)))
  keep <- trim_edges(nl$time, nl$segment, cfg$seg_edge_trim_days)
  nl <- lapply(nl, `[`, keep)
  list(binned = bin_lightcurve(nl$time, nl$flux, nl$err, width = cfg$bin_minutes / 1440), edges = edges)
}

# Distance in days from `centre` to the nearest segment edge (any start or end).
ft_edge_distance <- function(centre, edges) {
  e <- c(edges$start, edges$end)
  vapply(centre, function(x) min(abs(x - e)), numeric(1))
}

# The flipped search of one star on its binned curve `b` (time, flux, err), and its events.
# Returns one-row `peak` (period, t0, duration, depth, snr), `events` (time, depth, n_in, snr
# of each box position on the flipped curve) and the dominant event: the one with the largest
# per-event SNR among events with data (NA when none has data).
ft_flipped_events <- function(b, cfg) {
  peak <- bls_search(b$time, 2 - b$flux, b$err, cfg, top_n = 1L)
  ev <- transit_events(b$time, 2 - b$flux, peak$period[1], peak$t0[1], peak$duration[1])
  has <- which(ev$n_in > 0L & is.finite(ev$snr))
  dom <- if (length(has) == 0L) NA_integer_ else has[which.max(ev$snr[has])]
  list(peak = peak[1, c("period", "t0", "duration", "depth", "snr")], events = ev, dominant = dom)
}

# Share of the dominant event in the positive per-event SNR (1 = a single event carries the
# signal); NA when no event has a positive SNR.
ft_dominant_share <- function(events, dominant) {
  if (is.na(dominant)) return(NA_real_)
  pos <- events$snr[events$n_in > 0L & is.finite(events$snr) & events$snr > 0]
  if (length(pos) == 0L) return(NA_real_)
  events$snr[dominant] / sum(pos)
}

# Do the stored and the re-run flipped results agree? Relative differences of SNR and period,
# and TRUE when both are at most `tol`.
ft_reproduces <- function(stored_snr, stored_period, new_snr, new_period, tol) {
  rel <- function(a, b) abs(a - b) / pmax(abs(a), .Machine$double.eps)
  d_snr <- rel(stored_snr, new_snr)
  d_per <- rel(stored_period, new_period)
  tibble::tibble(rel_diff_snr = d_snr, rel_diff_period = d_per,
                 reproduced = is.finite(d_snr) & is.finite(d_per) & d_snr <= tol & d_per <= tol)
}

# ---- windows and standardised deviation ----------------------------------------------------

# Mean of `flux` at times in (start, end), per window, from a time-sorted curve; NA for a
# window with no point. Uses cumulative sums, so thousands of windows are cheap.
ft_window_mean <- function(time, flux, start, end) {
  cs <- c(0, cumsum(flux))
  # points with time <= start are before the window; the window holds time > start and < end
  lo <- vapply(start, function(s) sum(time <= s), numeric(1))
  hi <- vapply(end, function(e) sum(time < e), numeric(1))
  n <- hi - lo
  ifelse(n > 0, (cs[hi + 1] - cs[lo + 1]) / pmax(n, 1), NA_real_)
}

# Standardised in-window deviation of a binned curve: (mean flux in the window - median
# flux) / robust standard deviation. Positive = brighter than usual. NA with no point.
ft_window_z <- function(b, start, end) {
  s <- robust_sd(b$flux)
  if (!is.finite(s) || s <= 0) return(rep(NA_real_, length(start)))
  (ft_window_mean(b$time, b$flux, start, end) - stats::median(b$flux)) / s
}

# c_w of the plan: for each window, the median over the stars in `ctrl_curves` (a list of
# binned curves) of the standardised deviation; NA when fewer than `min_stars` have data.
ft_cross_deviation <- function(ctrl_curves, start, end, min_stars) {
  z <- vapply(ctrl_curves, function(b) ft_window_z(b, start, end), numeric(length(start)))
  if (length(start) == 1L) z <- matrix(z, nrow = 1L)
  apply(z, 1, function(v) if (sum(is.finite(v)) >= min_stars) stats::median(v, na.rm = TRUE) else NA_real_)
}

# A random window of each TOP window's width, centred at a random binned time of a random
# CTRL star: the null for c_w (plan measurement 7). Returns start, end.
ft_random_windows <- function(ctrl_curves, widths, n, seed) {
  withr::with_seed(seed, {
    w <- widths[sample.int(length(widths), n, replace = TRUE)]
    k <- sample.int(length(ctrl_curves), n, replace = TRUE)
    centre <- vapply(seq_len(n), function(i) {
      t <- ctrl_curves[[k[i]]]$time
      t[sample.int(length(t), 1L)]
    }, numeric(1))
    tibble::tibble(start = centre - w / 2, end = centre + w / 2)
  }, .rng_kind = "Mersenne-Twister", .rng_normal_kind = "Inversion", .rng_sample_kind = "Rejection")
}

# ---- overlap in time -----------------------------------------------------------------------

# For each cell of width `cell` from `origin` for `n_cells` cells, the number of windows
# (start, end) that overlap the cell.
ft_overlap_counts <- function(start, end, origin, n_cells, cell) {
  lo <- origin + (seq_len(n_cells) - 1L) * cell
  vapply(lo, function(x) sum(start < x + cell & end > x), numeric(1))
}

# Overlap statistic of a set of windows and its permutation p-value. `curves`: the binned
# curve of each window's star (same order); the null moves each window to a random binned
# time of its own star (same width). Returns list(S, p, counts, origin, null_S).
ft_overlap_test <- function(start, end, curves, n_null, seed, cell) {
  origin <- floor(min(start) / cell) * cell
  top <- max(end)
  rng_lo <- min(vapply(curves, function(b) min(b$time), numeric(1)))
  rng_hi <- max(vapply(curves, function(b) max(b$time), numeric(1)))
  origin <- floor(min(origin, rng_lo) / cell) * cell
  n_cells <- ceiling((max(top, rng_hi) - origin) / cell) + 1L
  counts <- ft_overlap_counts(start, end, origin, n_cells, cell)
  width <- end - start
  null_S <- withr::with_seed(seed, {
    vapply(seq_len(n_null), function(i) {
      centre <- vapply(curves, function(b) b$time[sample.int(length(b$time), 1L)], numeric(1))
      max(ft_overlap_counts(centre - width / 2, centre + width / 2, origin, n_cells, cell))
    }, numeric(1))
  }, .rng_kind = "Mersenne-Twister", .rng_normal_kind = "Inversion", .rng_sample_kind = "Rejection")
  S <- max(counts)
  list(S = S, p = (1 + sum(null_S >= S)) / (1 + n_null), counts = counts, origin = origin,
       cell = cell, null_S = null_S)
}

# Per window, the largest overlap count over the cells it covers (how crowded its own time is).
ft_window_crowding <- function(start, end, counts, origin, cell) {
  vapply(seq_along(start), function(i) {
    ix <- which(origin + (seq_along(counts) - 1L) * cell < end[i] & origin + seq_along(counts) * cell > start[i])
    if (length(ix) == 0L) NA_real_ else max(counts[ix])
  }, numeric(1))
}

# ---- edges ---------------------------------------------------------------------------------

# For one star: the chance that a centre drawn at random from its own binned times lies within
# `within` days of a segment edge.
ft_edge_probability <- function(b_time, edges, within) {
  mean(ft_edge_distance(b_time, edges) <= within)
}

# P(X >= k) for X = sum of independent Bernoulli(p_i) (Poisson binomial), exactly.
ft_poisson_binomial_upper <- function(k, p) {
  if (any(!is.finite(p)) || any(p < 0 | p > 1)) cli::cli_abort("Probabilities must lie in [0, 1].")
  if (k <= 0) return(1)
  if (k > length(p)) return(0)
  d <- 1
  for (pk in p) d <- c(d * (1 - pk), 0) + c(0, d * pk)
  sum(d[(k + 1L):length(d)])
}

# ---- sky and population --------------------------------------------------------------------

# Median over stars of the distance (degrees, flat-sky) to the nearest other star of the set.
ft_nn_median <- function(ra, dec) {
  n <- length(ra)
  x <- ra * cos(mean(dec) * pi / 180)
  d <- as.matrix(stats::dist(cbind(x, dec)))
  diag(d) <- Inf
  stats::median(apply(d, 1, min))
}

# Lower-tail permutation test of ft_nn_median(): `n_null` random sets of the same size from
# all stars. Returns list(observed, null_q05, p) with p = (1 + #null <= observed) / (1 + n_null); `null_q05`
# is the lower percentile `q_prob` of the null.
ft_nn_test <- function(ra_all, dec_all, idx, n_null, seed, q_prob) {
  obs <- ft_nn_median(ra_all[idx], dec_all[idx])
  null <- withr::with_seed(seed, {
    vapply(seq_len(n_null), function(i) {
      j <- sample.int(length(ra_all), length(idx))
      ft_nn_median(ra_all[j], dec_all[j])
    }, numeric(1))
  }, .rng_kind = "Mersenne-Twister", .rng_normal_kind = "Inversion", .rng_sample_kind = "Rejection")
  list(observed = obs, null_q05 = unname(stats::quantile(null, q_prob)), p = (1 + sum(null <= obs)) / (1 + n_null))
}

# Number of stars of the table within `radius` degrees of each of its stars (itself excluded),
# flat-sky, using a grid of cells of that size.
ft_local_density <- function(ra, dec, radius) {
  x <- ra * cos(mean(dec) * pi / 180)
  cx <- floor(x / radius)
  cy <- floor(dec / radius)
  key <- paste(cx, cy)
  cells <- split(seq_along(x), key)
  vapply(seq_along(x), function(i) {
    nb <- unlist(cells[paste(rep(cx[i] + (-1:1), each = 3), rep(cy[i] + (-1:1), 3))], use.names = FALSE)
    sum((x[nb] - x[i])^2 + (dec[nb] - dec[i])^2 <= radius^2) - 1
  }, numeric(1))
}

# Number of distinct shards among the tail stars, and its lower-tail permutation p-value when
# the flipped column is relabelled over stars. `shard`, `value`: one entry per star.
ft_shard_concentration <- function(shard, value, cut, n_null, seed, q_prob) {
  tail_ix <- which(value > cut)
  obs <- length(unique(shard[tail_ix]))
  null <- withr::with_seed(seed, {
    vapply(seq_len(n_null), function(i) length(unique(shard[sample.int(length(shard), length(tail_ix))])), numeric(1))
  }, .rng_kind = "Mersenne-Twister", .rng_normal_kind = "Inversion", .rng_sample_kind = "Rejection")
  list(n_tail = length(tail_ix), n_shards = obs, null_median = stats::median(null),
       null_q05 = unname(stats::quantile(null, q_prob)), p = (1 + sum(null <= obs)) / (1 + n_null))
}

# Share of tail stars (value > cut) in the densest and the sparsest decile of `density` (`probs`: the two
# percentiles that bound them), and their ratio (Inf when the sparsest decile has none and the densest has some;
# NA for none).
ft_density_ratio <- function(density, value, cut, probs) {
  q <- stats::quantile(density, probs, names = FALSE)
  lo <- density <= q[1]
  hi <- density >= q[2]
  s_lo <- mean(value[lo] > cut)
  s_hi <- mean(value[hi] > cut)
  tibble::tibble(share_sparsest = s_lo, share_densest = s_hi,
                 ratio = if (s_hi == 0 && s_lo == 0) NA_real_ else s_hi / s_lo)
}

# ---- the decision rule of the plan ---------------------------------------------------------

# `m`: a named list of the measurements the rule reads:
#   n_top_read, n_ctrl_read (stars read and reproduced), S_top, p_overlap, frac_c,
#   edge_share, edge_p (binomial), edge_expected, harmonic_share (harmonic and >= 3 events),
#   nn_below_q05 (logical), p_tessmag, p_density, density_ratio.
# `par`: ft_core of config.R (gate_top_min, gate_ctrl_min and the `rule` list of thresholds).
# Returns one row per hypothesis: hypothesis, verdict (SUPPORTED / REFUTED / INDETERMINATE).
# The gate makes every verdict INDETERMINATE.
ft_decide <- function(m, par) {
  need <- c("n_top_read", "n_ctrl_read", "S_top", "p_overlap", "frac_c", "edge_share", "edge_p",
            "edge_expected", "harmonic_share", "nn_below_q05", "p_tessmag", "p_density", "density_ratio")
  absent <- setdiff(need, names(m))
  if (length(absent) > 0L) cli::cli_abort("The decision rule lacks measurement{?s} {.field {absent}}.")
  hyp <- c("H1", "H2", "H3", "H5", "H6")
  if (m$n_top_read < par$gate_top_min || m$n_ctrl_read < par$gate_ctrl_min) {
    return(tibble::tibble(hypothesis = hyp, verdict = "INDETERMINATE"))
  }
  r <- par$rule
  # a missing number cannot support anything
  isT <- function(x) isTRUE(x)
  v1 <- if (isT(m$S_top >= r$h1_s_top_min && m$p_overlap < r$p_support && m$frac_c >= r$h1_frac_c_support)) "SUPPORTED"
        else if (isT(m$p_overlap >= r$p_refute || m$frac_c <= r$h1_frac_c_refute)) "REFUTED" else "INDETERMINATE"
  v2 <- if (isT(m$harmonic_share >= r$h2_harmonic_support && m$p_overlap >= r$p_refute && m$edge_share < r$h2_edge_max)) "SUPPORTED"
        else if (isT(m$harmonic_share < r$h2_harmonic_refute)) "REFUTED" else "INDETERMINATE"
  v3 <- if (isT(m$edge_share >= r$h3_edge_support && m$edge_p < r$p_support)) "SUPPORTED"
        else if (isT(m$edge_share <= m$edge_expected + r$h3_refute_margin)) "REFUTED" else "INDETERMINATE"
  v5 <- if (isT(m$S_top >= r$h5_s_top_min && m$p_overlap < r$p_support && m$frac_c <= r$h5_frac_c_max && m$nn_below_q05)) "SUPPORTED"
        else if (isT(m$p_overlap >= r$p_refute)) "REFUTED" else "INDETERMINATE"
  v6 <- if (isT((m$p_tessmag < r$p_support || m$p_density < r$p_support) && m$density_ratio >= r$h6_density_ratio_min)) "SUPPORTED"
        else if (isT(m$p_tessmag >= r$p_refute && m$p_density >= r$p_refute)) "REFUTED" else "INDETERMINATE"
  tibble::tibble(hypothesis = hyp, verdict = c(v1, v2, v3, v5, v6))
}

# The overall diagnosis of the plan from the per-hypothesis verdicts and the share of the TOP
# stars explained by a supported hypothesis (`explained_min`: the bar): PASS, FAIL or INDETERMINATE.
ft_overall <- function(verdicts, explained_share, gate_ok, explained_min) {
  if (!gate_ok) return("INDETERMINATE")
  sup <- verdicts$verdict == "SUPPORTED"
  if (any(sup) && isTRUE(explained_share >= explained_min)) return("PASS")
  if (!any(sup) && any(verdicts$verdict == "INDETERMINATE")) return("INDETERMINATE")
  "FAIL"
}

# ---- post hoc: do event times follow a line on the sky? (plan 0022, "Post hoc") ------------------

# Groups of stars within `gap` degrees of declination of each other (a gap larger than `gap` in
# the sorted declinations starts a new group), and for each group of at least `min_n` stars the
# straight-line fit of event time on right ascension: slope (days per degree), R squared, and a
# permutation p-value (times shuffled within the group, `n_perm` draws). One row per group.
ft_track_fit <- function(ra, dec, time, gap, min_n, n_perm, seed) {
  ok <- is.finite(ra) & is.finite(dec) & is.finite(time)
  ra <- ra[ok]
  dec <- dec[ok]
  time <- time[ok]
  o <- order(dec)
  grp <- integer(length(o))
  grp[o] <- cumsum(c(TRUE, diff(dec[o]) > gap))
  r2 <- function(x, y) if (stats::var(x) == 0 || stats::var(y) == 0) 0 else stats::cor(x, y)^2
  rows <- lapply(sort(unique(grp)), function(g) {
    i <- which(grp == g)
    if (length(i) < min_n) return(NULL)
    obs <- r2(ra[i], time[i])
    null <- withr::with_seed(seed + g, vapply(seq_len(n_perm), function(k) r2(ra[i], sample(time[i])), numeric(1)),
                             .rng_kind = "Mersenne-Twister", .rng_normal_kind = "Inversion", .rng_sample_kind = "Rejection")
    tibble::tibble(group = g, n = length(i), dec_min = min(dec[i]), dec_max = max(dec[i]),
                   slope_days_per_deg = unname(stats::coef(stats::lm(time[i] ~ ra[i]))[2]),
                   r_squared = obs, p_perm = (1 + sum(null >= obs)) / (1 + n_perm))
  })
  dplyr::bind_rows(rows)
}
