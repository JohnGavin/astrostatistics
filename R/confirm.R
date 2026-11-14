# A cutoff for confirming one named period, with a stated false-alarm rate (plans/0030-confirm-cutoff.md, GitHub #21).
# Written from scratch for this pipeline; it reuses only its own pieces: the Ofir grid (R/period_grid.R), astropy's box
# least squares (BLS) through reticulate, prepare_lc() / bin_lightcurve() / inject_box() (R/bin.R) and the write-once hash
# pattern of the frozen forecasts (R/forecast.R). Pure functions: every setting comes in as `cfg_confirm`
# (cfg_confirm, config.R) or `cfg_search`, never CONFIG, and none is typed here.
#
# The question: what cutoff on the best signal-to-noise ratio (SNR) found in a narrow window around a period named in
# advance gives a stated chance that a star with no signal at that period passes? The statistic is z, how unusual the
# named period's best SNR is among the same star's other windows (so red noise and brightness that lift every window
# cancel). The cutoff comes from half of the stars, its rate is checked on the other half. This file never reads the
# survey cutoff and no target here runs the gate on real data. It computes nothing on any named control star: those are
# excluded by confirm_eligible().

# The plan's fixed words (not settings): a PASS needs the overall upper bound within this many times the per-sector budget.
CONFIRM_PASS_FACTOR <- 2
# The one source a cutoff table of this file may carry; the gate refuses any other.
CONFIRM_SOURCE <- "confirm_null"
CONFIRM_REAL <- "real"
CONFIRM_INJECTED <- "injected"
CONFIRM_ALL <- "overall"
# Slack for comparing a trial period with a window edge: the Ofir grid ends on the range's ends up to rounding.
CONFIRM_EDGE_EPS <- 1e-9

# ---- the budget -------------------------------------------------------------------------------------------------------

# The per-sector false-alarm rate p whose combination (at least `k` of `n` independent sectors pass) has rate `alpha`:
# P(Binomial(n, p) >= k) = alpha, solved for p. k = n = 1 gives alpha itself; it is not alpha / n.
confirm_sector_far <- function(alpha, n, k) {
  if (length(alpha) != 1L || !is.numeric(alpha) || !is.finite(alpha) || alpha <= 0 || alpha >= 1) {
    cli::cli_abort(c("x" = "{.arg alpha} must be one number above 0 and below 1.", "i" = "Got {.val {alpha}}."))
  }
  if (length(n) != 1L || length(k) != 1L || !is.finite(n) || !is.finite(k) || k < 1 || k > n || n != round(n) || k != round(k)) {
    cli::cli_abort(c("x" = "Need whole numbers with 1 <= k <= n.", "i" = "Got n = {.val {n}}, k = {.val {k}}."))
  }
  f <- function(p) stats::pbinom(k - 1, n, p, lower.tail = FALSE) - alpha
  stats::uniroot(f, c(1e-12, 1 - 1e-12), tol = 1e-14)$root
}

# The rate of "at least k of n sectors pass" when each passes with probability `u` (a vector gives one rate each).
confirm_gate_far <- function(u, n, k) {
  stats::pbinom(k - 1, n, u, lower.tail = FALSE)
}

# One-sided exact (Clopper-Pearson) bounds on a share, `k` of `n`, at confidence `conf`.
confirm_upper <- function(k, n, conf) {
  if (k >= n) 1 else stats::qbeta(conf, k + 1, n - k)
}
confirm_lower <- function(k, n, conf) {
  if (k <= 0) 0 else stats::qbeta(1 - conf, k, n - k + 1)
}

# ---- the cutoff and its check -----------------------------------------------------------------------------------------

# The cutoff on the derivation half: the smallest observed z, c, whose one-sided exact upper bound (at `conf`) on the
# share of stars at or above c is at most `p`. A star whose z is undefined (NA) counts as at or above every c, so
# dropping such stars cannot lower the cutoff. Returns list(ok, cutoff, k, n, estimate, ci_hi, n_undefined, reason);
# without a qualifying value ok is FALSE and the cutoff NA (never the largest z, never min() of an empty set).
confirm_cutoff <- function(z, p, conf) {
  n <- length(z)
  none <- function(why) {
    list(ok = FALSE, cutoff = NA_real_, k = NA_integer_, n = as.integer(n), estimate = NA_real_, ci_hi = NA_real_,
         n_undefined = as.integer(sum(!is.finite(z))), reason = why)
  }
  if (n == 0L) {
    return(none("there are no derivation stars"))
  }
  n_undef <- sum(!is.finite(z))
  zf <- z[is.finite(z)]
  cand <- sort(unique(zf))
  if (length(cand) == 0L) {
    return(none("no observed z: every statistic is undefined"))
  }
  k <- vapply(cand, function(cc) sum(zf >= cc) + n_undef, numeric(1))
  up <- vapply(k, confirm_upper, numeric(1), n = n, conf = conf)
  hit <- which(up <= p)
  if (length(hit) == 0L) {
    return(none(sprintf("no observed z has an upper bound at or below %.4f (the largest observed z leaves %d of %d at or above it)",
                        p, as.integer(k[length(k)]), n)))
  }
  j <- hit[1]
  list(ok = TRUE, cutoff = cand[j], k = as.integer(k[j]), n = as.integer(n), estimate = k[j] / n, ci_hi = up[j],
       n_undefined = as.integer(n_undef), reason = NA_character_)
}

# The check on the other half. `z`: the check stars' statistics (NA counts as at or above the cutoff), `class`: their
# brightness classes, `cutoff`: confirm_cutoff()$cutoff, `p`: the per-sector budget. One-sided exact bounds at `conf`;
# FAIL takes precedence. FAIL when the lower bound is above p overall or in any class; else PASS when the overall upper
# bound is within CONFIRM_PASS_FACTOR * p; else INDETERMINATE (too few stars to tell). Returns list(overall, by_class,
# verdict, reason).
confirm_check <- function(z, class, cutoff, p, conf) {
  if (length(z) != length(class)) {
    cli::cli_abort(c("x" = "{.arg z} and {.arg class} must have the same length."))
  }
  if (length(cutoff) != 1L || !is.finite(cutoff)) {
    cli::cli_abort(c("x" = "{.arg cutoff} must be one finite number.", "i" = "Got {.val {cutoff}}."))
  }
  ex <- !is.finite(z) | z >= cutoff
  one <- function(sel) {
    n <- sum(sel)
    k <- sum(ex[sel])
    tibble::tibble(n = as.integer(n), k = as.integer(k), n_undefined = as.integer(sum(!is.finite(z[sel]))),
                   estimate = if (n > 0L) k / n else NA_real_,
                   ci_lo = if (n > 0L) confirm_lower(k, n, conf) else NA_real_,
                   ci_hi = if (n > 0L) confirm_upper(k, n, conf) else NA_real_)
  }
  overall <- one(rep(TRUE, length(z)))
  classes <- sort(unique(class[!is.na(class)]))
  by_class <- dplyr::bind_rows(lapply(classes, function(cl) dplyr::bind_cols(tibble::tibble(class = cl), one(class %in% cl))))
  if (nrow(by_class) == 0L) {
    by_class <- tibble::tibble(class = integer(), n = integer(), k = integer(), n_undefined = integer(),
                               estimate = numeric(), ci_lo = numeric(), ci_hi = numeric())
  }
  failed <- c(if (isTRUE(overall$ci_lo > p)) "overall", as.character(by_class$class[which(by_class$ci_lo > p)]))
  if (length(failed) > 0L) {
    why <- sprintf("the lower bound is above the budget %.4f for %s: the cutoff lets through more noise than budgeted",
                   p, paste(ifelse(failed == "overall", "all stars", paste("class", failed)), collapse = ", "))
    return(list(overall = overall, by_class = by_class, verdict = "FAIL", reason = why))
  }
  if (isTRUE(overall$ci_hi <= CONFIRM_PASS_FACTOR * p)) {
    return(list(overall = overall, by_class = by_class, verdict = "PASS",
                reason = sprintf("the overall upper bound %.4f is within %g times the budget %.4f", overall$ci_hi, CONFIRM_PASS_FACTOR, p)))
  }
  list(overall = overall, by_class = by_class, verdict = "INDETERMINATE",
       reason = sprintf("too few stars to tell: the overall upper bound %.4f is above %g times the budget %.4f", overall$ci_hi,
                        CONFIRM_PASS_FACTOR, p))
}

# ---- brightness classes ----------------------------------------------------------------------------------------------

# Class edges: the minimum, the interior quantiles that cut `n` classes of equal size, the maximum.
confirm_class_breaks <- function(tessmag, n) {
  t <- tessmag[is.finite(tessmag)]
  if (length(t) == 0L || length(n) != 1L || !is.finite(n) || n < 1) {
    cli::cli_abort(c("x" = "Need finite magnitudes and at least one class."))
  }
  c(min(t), unname(stats::quantile(t, seq_len(n - 1L) / n, type = 7)), max(t))
}

# The class (1 = brightest) of each magnitude: the interval (edge, next edge], the first one closed. NA outside the edges.
confirm_class <- function(tessmag, breaks) {
  inner <- breaks[-c(1L, length(breaks))]
  out <- findInterval(tessmag, inner, left.open = TRUE) + 1L
  out[!is.finite(tessmag) | tessmag < breaks[1] | tessmag > breaks[length(breaks)]] <- NA_integer_
  as.integer(out)
}

# ---- which stars, which periods ---------------------------------------------------------------------------------------

# Run `expr` under a seed with the project's fixed generator settings (as injection_design() does).
confirm_seeded <- function(seed, expr) {
  withr::with_seed(seed, expr, .rng_kind = "Mersenne-Twister", .rng_normal_kind = "Inversion", .rng_sample_kind = "Rejection")
}

# The stars the null is taken from, with the half each belongs to, the named period each is given and the phase draw of
# the box injected into it. `stars`: the stars table (tic_id, search_status, tessmag, camera); `variable_flags`: tic_id,
# flagged; `exclude`: tic ids that are never used (the positive control stars). Eligible: search status "ok", a
# finite magnitude, not excluded, not flagged. Not selected on the statistic, and no path from the survey cutoff leads here.
# The split, the periods and the phases are seeded draws (cfg_confirm); the periods are uniform in the range shrunk by the
# window, so a window is never truncated. Columns: tic_id, half ("derive" / "check"), class, camera, tessmag, period_d, t0_u.
confirm_eligible <- function(stars, variable_flags, exclude, cfg_confirm) {
  flagged <- variable_flags$tic_id[variable_flags$flagged %in% TRUE]
  ok <- stars$search_status %in% "ok" & is.finite(stars$tessmag) & !(stars$tic_id %in% exclude) & !(stars$tic_id %in% flagged)
  s <- stars[ok, , drop = FALSE]
  s <- s[order(s$tic_id), , drop = FALSE]
  n <- nrow(s)
  if (n == 0L) {
    cli::cli_abort(c("x" = "There are no eligible stars.", "i" = "A star needs search status ok, a magnitude, no flag and not to be excluded."))
  }
  if (anyDuplicated(s$tic_id) > 0L) {
    cli::cli_abort(c("x" = "The stars table lists a star more than once."))
  }
  w <- cfg_confirm$confirm_window_d
  rng <- cfg_confirm$confirm_range_d
  period <- confirm_seeded(cfg_confirm$confirm_period_seed, stats::runif(n, rng[1] + w, rng[2] - w))
  order_split <- confirm_seeded(cfg_confirm$confirm_split_seed, sample.int(n))
  half <- rep("check", n)
  half[order_split[seq_len(ceiling(n / 2))]] <- "derive"
  u <- confirm_seeded(cfg_confirm$confirm_inject_seed, stats::runif(n))
  breaks <- confirm_class_breaks(s$tessmag, cfg_confirm$confirm_n_classes)
  tibble::tibble(tic_id = s$tic_id, half = half, class = confirm_class(s$tessmag, breaks), camera = s$camera,
                 tessmag = s$tessmag, period_d = period, t0_u = u)
}

# ---- the statistic ---------------------------------------------------------------------------------------------------

# The one grid of trial periods for a light curve: the Ofir grid over the calibrated range at the confirmation's
# oversampling, sized by the curve's baseline. The same grid is used for the real curve, the injected curve and the masked one.
confirm_grid <- function(time, cfg_search, cfg_confirm) {
  rng <- cfg_confirm$confirm_range_d
  ofir_period_grid(diff(range(time)), rng[1], rng[2], cfg_confirm$confirm_grid_oversample, ofir_q1(cfg_search$bls_grid_density))
}

# The BLS spectrum on given trial periods (as bls_spectrum() computes it on the pipeline's grid): one row per period with
# the power, the best epoch and duration there, and the depth, its error and SNR. Objective and durations are the search's.
confirm_spectrum <- function(time, flux, err, periods, cfg_search) {
  ap <- reticulate::import("astropy.timeseries", convert = TRUE)
  bls <- ap$BoxLeastSquares(time, flux, dy = err)
  res <- bls$power(periods, cfg_search$bls_durations, objective = cfg_search$bls_objective, method = "fast")
  tibble::tibble(period = as.numeric(periods), power = as.numeric(res$power), t0 = as.numeric(res$transit_time),
                 duration = as.numeric(res$duration), depth = as.numeric(res$depth), snr = as.numeric(res$depth_snr))
}

# The fixed lattice of disjoint windows of width 2 * window over the calibrated range. Columns: window, lo, hi.
confirm_lattice <- function(cfg_confirm) {
  rng <- cfg_confirm$confirm_range_d
  width <- 2 * cfg_confirm$confirm_window_d
  n <- floor((rng[2] - rng[1]) / width + CONFIRM_EDGE_EPS)
  tibble::tibble(window = seq_len(n), lo = rng[1] + (seq_len(n) - 1L) * width, hi = rng[1] + seq_len(n) * width)
}

# The largest finite SNR of a spectrum in each lattice window (NA for a window with no finite trial period).
confirm_window_max <- function(spec, lattice) {
  vapply(seq_len(nrow(lattice)), function(i) {
    last <- i == nrow(lattice)
    inside <- is.finite(spec$snr) & spec$period >= lattice$lo[i] - CONFIRM_EDGE_EPS &
      (spec$period < lattice$hi[i] | (last & spec$period <= lattice$hi[i] + CONFIRM_EDGE_EPS))
    if (any(inside)) max(spec$snr[inside]) else NA_real_
  }, numeric(1))
}

# TRUE for the cadences to keep: those outside the best box (its period, epoch and duration, `best`) padded on each side
# by `pad` durations. Removing them keeps a real signal at the named period out of the other windows' statistics.
confirm_keep_mask <- function(time, best, pad) {
  phase <- ((time - best$t0 + best$period / 2) %% best$period) - best$period / 2
  abs(phase) > best$duration / 2 + pad * best$duration
}

# One row of the statistic with z undefined, and why.
confirm_undefined <- function(period, why, s = NA_real_, n_off = 0L, seconds = NA_real_) {
  tibble::tibble(period_d = period, s = s, z = NA_real_, med_off = NA_real_, mad_off = NA_real_, n_off = as.integer(n_off),
                 undefined = TRUE, reason = why, best_period = NA_real_, best_t0 = NA_real_, best_duration = NA_real_,
                 n_masked = NA_integer_, seconds = seconds)
}

# The statistic for a binned light curve `b` (time, flux, err) and a named period: s is the largest SNR over the trial
# periods within the window of the period (every duration, every phase); z = (s - median(s_off)) / mad(s_off), s_off the
# largest SNR in each lattice window that does not overlap the period's window, computed with the cadences of the best box
# of the period's window removed (confirm_keep_mask()). z is undefined (NA, undefined TRUE, with the reason) when fewer
# than cfg_confirm$confirm_min_off_windows off windows are finite or their spread is under confirm_mad_floor times their
# median; the caller counts such a star as at or above every cutoff. `periods`: the trial periods (confirm_grid()).
confirm_stat <- function(b, period, cfg_search, cfg_confirm, periods = confirm_grid(b$time, cfg_search, cfg_confirm)) {
  started <- proc.time()[["elapsed"]]
  check_positive(period, "period")
  w <- cfg_confirm$confirm_window_d
  rng <- cfg_confirm$confirm_range_d
  if (period - w < rng[1] - CONFIRM_EDGE_EPS || period + w > rng[2] + CONFIRM_EDGE_EPS) {
    cli::cli_abort(c("x" = "The named period {period} d, with its window, is outside the calibrated range {rng[1]} to {rng[2]} d."))
  }
  elapsed <- function() proc.time()[["elapsed"]] - started
  spec <- confirm_spectrum(b$time, b$flux, b$err, periods, cfg_search)
  in_window <- which(is.finite(spec$snr) & abs(spec$period - period) <= w + CONFIRM_EDGE_EPS)
  if (length(in_window) == 0L) {
    return(confirm_undefined(period, "no finite trial period in the named period's window", seconds = elapsed()))
  }
  best <- spec[in_window[which.max(spec$snr[in_window])], , drop = FALSE]
  s <- best$snr
  keep <- confirm_keep_mask(b$time, best, cfg_confirm$confirm_mask_pad_durations)
  if (sum(keep) < 2L) {
    return(confirm_undefined(period, "the best box leaves fewer than two cadences", s = s, seconds = elapsed()))
  }
  masked <- confirm_spectrum(b$time[keep], b$flux[keep], b$err[keep], periods, cfg_search)
  lat <- confirm_lattice(cfg_confirm)
  off <- !(lat$lo < period + w & lat$hi > period - w)
  s_off <- confirm_window_max(masked, lat)[off]
  s_off <- s_off[is.finite(s_off)]
  n_off <- length(s_off)
  row <- function(z, why, undefined, med = NA_real_, mad = NA_real_) {
    tibble::tibble(period_d = period, s = s, z = z, med_off = med, mad_off = mad, n_off = as.integer(n_off),
                   undefined = undefined, reason = why, best_period = best$period, best_t0 = best$t0,
                   best_duration = best$duration, n_masked = as.integer(sum(!keep)), seconds = elapsed())
  }
  if (n_off < cfg_confirm$confirm_min_off_windows) {
    return(row(NA_real_, sprintf("only %d finite off windows, fewer than %d", n_off, cfg_confirm$confirm_min_off_windows), TRUE))
  }
  med <- stats::median(s_off)
  spread <- stats::mad(s_off)
  if (!is.finite(med) || !is.finite(spread) || spread <= 0 || spread < cfg_confirm$confirm_mad_floor * abs(med)) {
    return(row(NA_real_, sprintf("the spread of the off windows (%.3g) is under the floor for their median (%.3g)", spread, med),
               TRUE, med, spread))
  }
  row((s - med) / spread, NA_character_, FALSE, med, spread)
}

# One star's statistics: the real one at its named period and, for a check star, one with a box injected at each depth
# (cfg_calibrate$inj_depths, duration cfg_calibrate$inj_duration), phase from the star's own draw. `row`: one row of
# confirm_eligible(); `lc`: that star's cadences (tic_id, time, flux, flux_err), refused when it holds another star's rows.
# The light curve is prepared as the search prepares it (cfg_search). Returns one row per statistic: the star's columns,
# kind ("real" / "injected"), depth, the injected epoch t0 and confirm_stat()'s columns.
confirm_stats_one <- function(row, lc, cfg_search, cfg_calibrate, cfg_confirm) {
  if (nrow(lc) == 0L || any(lc$tic_id != row$tic_id)) {
    cli::cli_abort(c("x" = "Confirmation branch got rows of the wrong star(s).",
                     "i" = "Expected only tic_id {row$tic_id}; got {length(unique(lc$tic_id))} star(s) in {nrow(lc)} rows."))
  }
  period <- row$period_d
  width <- cfg_search$bin_minutes / 1440
  nl <- prepare_lc(lc$time, lc$flux, lc$flux_err, cfg_search$seg_gap_days, cfg_search$seg_min_points, cfg_search$seg_edge_trim_days)
  b <- bin_lightcurve(nl$time, nl$flux, nl$err, width = width)
  mk <- function(kind, depth, t0, st) {
    dplyr::bind_cols(tibble::tibble(tic_id = row$tic_id, half = row$half, class = row$class, camera = row$camera,
                                    period_d = period, kind = kind, depth = depth, t0 = t0),
                     st[setdiff(names(st), "period_d")])
  }
  if (nrow(b) < cfg_search$min_binned_points) {
    why <- sprintf("only %d binned points", nrow(b))
    return(mk(CONFIRM_REAL, NA_real_, NA_real_, confirm_undefined(period, why)))
  }
  grid <- confirm_grid(b$time, cfg_search, cfg_confirm)
  out <- list(mk(CONFIRM_REAL, NA_real_, NA_real_, confirm_stat(b, period, cfg_search, cfg_confirm, grid)))
  if (identical(row$half, "check")) {
    t0 <- min(nl$time) + row$t0_u * period
    for (d in cfg_calibrate$inj_depths) {
      flux <- inject_box(nl$time, nl$flux, period, t0, cfg_calibrate$inj_duration, d)
      bi <- bin_lightcurve(nl$time, flux, nl$err, width = width)
      out[[length(out) + 1L]] <- mk(CONFIRM_INJECTED, d, t0, confirm_stat(bi, period, cfg_search, cfg_confirm, grid))
    }
  }
  dplyr::bind_rows(out)
}

# ---- the tables ------------------------------------------------------------------------------------------------------

# `k` of `n` with the one-sided bounds, as a one-row table.
confirm_share <- function(k, n, conf) {
  tibble::tibble(n = as.integer(n), k = as.integer(k), share = if (n > 0L) k / n else NA_real_,
                 ci_lo = if (n > 0L) confirm_lower(k, n, conf) else NA_real_,
                 ci_hi = if (n > 0L) confirm_upper(k, n, conf) else NA_real_)
}

# The cutoff table (one row overall, one per brightness class), the unjudged by-camera and by-period-bin exceedances of
# the check half, and the power table (the check stars with a box injected, at or above the cutoff, per depth and class).
# `stats`: the pipeline's statistics table (kind real / injected); `ids`: confirm_eligible()'s table, the authority on
# half and class. Returns list(cutoffs, by_camera, power). The overall row holds the cutoff and bound of the derivation, the
# check's verdict, usable (a cutoff exists AND the verdict is PASS) and the gate's rate of record: the largest over
# classes of P(Binomial(n_sectors, u_class) >= min_sectors), u_class the class's upper bound, because a star keeps its
# class in every sector. Class rows hold the class's edges and its own check bounds.
confirm_cutoffs_tables <- function(stats, ids, cfg_confirm, cfg_search) {
  real <- stats[stats$kind == CONFIRM_REAL, , drop = FALSE]
  if (anyDuplicated(real$tic_id) > 0L || !setequal(real$tic_id, ids$tic_id)) {
    cli::cli_abort(c("x" = "The statistics must hold exactly one real row for each eligible star.",
                     "i" = "{length(unique(real$tic_id))} star{?s} with a real row, {nrow(ids)} eligible."))
  }
  real <- real[match(ids$tic_id, real$tic_id), , drop = FALSE]
  conf <- cfg_confirm$confirm_conf
  k_min <- cfg_confirm$confirm_min_sectors
  n_sec <- cfg_confirm$confirm_n_sectors
  p <- confirm_sector_far(cfg_confirm$confirm_far, n_sec, k_min)
  derive <- ids$half == "derive"
  check <- ids$half == "check"
  ct <- confirm_cutoff(real$z[derive], p, conf)
  breaks <- confirm_class_breaks(ids$tessmag, cfg_confirm$confirm_n_classes)
  n_cl <- length(breaks) - 1L
  rng <- cfg_confirm$confirm_range_d
  chk <- if (ct$ok) confirm_check(real$z[check], ids$class[check], ct$cutoff, p, conf) else NULL
  state <- function(lo, hi) if (is.na(lo)) NA_character_ else if (lo > p) "FAIL" else if (hi <= CONFIRM_PASS_FACTOR * p) "PASS" else "INDETERMINATE"
  base <- function(scope, class, lo, hi) {
    tibble::tibble(scope = scope, class = as.integer(class), sector = cfg_confirm$sector,
                   cadence = sprintf("QLP binned to %g min", cfg_search$bin_minutes), range_lo_d = rng[1], range_hi_d = rng[2],
                   window_d = cfg_confirm$confirm_window_d, tessmag_lo = lo, tessmag_hi = hi, n_sectors = as.integer(n_sec),
                   min_sectors = as.integer(k_min), far_target = cfg_confirm$confirm_far, sector_far = p, conf = conf)
  }
  na_tail <- function() {
    tibble::tibble(n_derive = NA_integer_, n_undefined_derive = NA_integer_, cutoff_z = ct$cutoff, k = NA_integer_,
                   far_hat = NA_real_, far_ci_hi = NA_real_, n_check = NA_integer_, n_undefined_check = NA_integer_,
                   check_k = NA_integer_, check_ci_lo = NA_real_, check_ci_hi = NA_real_, verdict = NA_character_,
                   reason = NA_character_, gate_far_of_record = NA_real_, gate_far_class = NA_real_, usable = NA,
                   source = CONFIRM_SOURCE)
  }
  by_class <- if (is.null(chk)) NULL else chk$by_class
  gate_far <- if (is.null(by_class) || nrow(by_class) == 0L) NA_real_ else max(confirm_gate_far(by_class$ci_hi, n_sec, k_min))
  overall <- na_tail()
  overall$n_derive <- sum(derive)
  overall$n_undefined_derive <- ct$n_undefined
  overall$k <- ct$k
  overall$far_hat <- ct$estimate
  overall$far_ci_hi <- ct$ci_hi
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
    overall$usable <- identical(chk$verdict, "PASS")
  }
  rows <- list(dplyr::bind_cols(base(CONFIRM_ALL, NA_integer_, breaks[1], breaks[length(breaks)]), overall))
  for (cl in seq_len(n_cl)) {
    r <- na_tail()
    in_cl <- ids$class %in% cl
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
    rows[[length(rows) + 1L]] <- dplyr::bind_cols(base(paste0("class_", cl), cl, breaks[cl], breaks[cl + 1L]), r)
  }
  cutoffs <- dplyr::bind_rows(rows)

  # the unjudged exceedances of the check half, by camera and by period bin (stars on one camera share systematics, so the
  # bounds assume an independence that may not hold)
  cz <- real$z[check]
  hit <- if (ct$ok) !is.finite(cz) | cz >= ct$cutoff else rep(NA, length(cz))
  chk_ids <- ids[check, , drop = FALSE]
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
  bin <- pmin(floor((chk_ids$period_d - lo) / (hi - lo) * nb) + 1L, nb)
  edges <- lo + (seq_len(nb + 1L) - 1L) * (hi - lo) / nb
  bin_label <- sprintf("%.2f-%.2f d", edges[bin], edges[bin + 1L])
  cam <- ifelse(is.na(chk_ids$camera), "unknown", as.character(chk_ids$camera))
  by_camera <- dplyr::bind_rows(grp("camera", cam), grp("period_bin", bin_label))

  # power: the check stars with a box injected, at or above the cutoff (an undefined z is not a detection), per depth and class
  inj <- stats[stats$kind == CONFIRM_INJECTED & stats$tic_id %in% ids$tic_id[check], , drop = FALSE]
  inj$class <- ids$class[match(inj$tic_id, ids$tic_id)]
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
  list(cutoffs = cutoffs, by_camera = by_camera, power = power)
}

# What the pipeline reports: the overall row's verdict, whether the cutoff is usable, the cutoff and the gate's rate of record.
confirm_verdict_row <- function(cutoffs) {
  ov <- cutoffs[cutoffs$scope == CONFIRM_ALL, , drop = FALSE]
  tibble::tibble(verdict = ov$verdict, usable = ov$usable, cutoff_z = ov$cutoff_z, gate_far_of_record = ov$gate_far_of_record,
                 reason = ov$reason)
}

# ---- the gate and the pre-registration (defined and tested; not run on real data) ----------------------------------------

# The cutoff table as committed, read back for the gate: a data frame of class "confirm_cutoffs" carrying the sha256 of the
# file it was read from (what a pre-registration records). Only a table from here (or built the same way) is accepted.
confirm_cutoffs_read <- function(csv) {
  if (!file.exists(csv)) {
    cli::cli_abort(c("x" = "The cutoff table {.path {csv}} is missing."))
  }
  x <- utils::read.csv(csv, stringsAsFactors = FALSE, na.strings = "NA")
  need <- c("scope", "sector", "cadence", "range_lo_d", "range_hi_d", "window_d", "tessmag_lo", "tessmag_hi", "n_sectors",
            "min_sectors", "cutoff_z", "verdict", "usable", "source")
  absent <- setdiff(need, names(x))
  if (length(absent) > 0L) {
    cli::cli_abort(c("x" = "{.path {csv}} is not a confirmation cutoff table.", "i" = "Missing column{?s}: {absent}."))
  }
  attr(x, "sha256") <- file_sha256(csv)
  class(x) <- c("confirm_cutoffs", "data.frame")
  x
}

# Read a pre-registration (plans/<cfg$confirm_prereg_stem>_<test>.csv: tic_id, signal, named_period_d, sectors ("6;32;98"),
# cutoff_file, cutoff_sha256, owner_decision) by the write-once pattern: the file must exist, its hash file's first word must
# equal its sha256, the owner decision must be non-empty, and the gate's result file `result_csv` must not exist yet. No git
# state is read. Returns the fields (sectors as integers) and the file's sha256.
confirm_prereg_read <- function(csv, sha_path, result_csv) {
  if (!file.exists(csv)) {
    cli::cli_abort(c("x" = "The pre-registration {.path {csv}} is missing.", "i" = "Nothing was decided."))
  }
  want <- forecast_read_hash(sha_path)
  if (is.na(want)) {
    cli::cli_abort(c("x" = "The pre-registration {.path {csv}} has no readable hash file {.path {sha_path}}.",
                     "i" = "It cannot be verified."))
  }
  got <- file_sha256(csv)
  if (!identical(got, want)) {
    cli::cli_abort(c("x" = "The pre-registration {.path {csv}} does not match its hash.",
                     "i" = "Recorded {want}; the file hashes to {got}."))
  }
  x <- utils::read.csv(csv, stringsAsFactors = FALSE, colClasses = "character")
  need <- c("tic_id", "signal", "named_period_d", "sectors", "cutoff_file", "cutoff_sha256", "owner_decision")
  absent <- setdiff(need, names(x))
  if (length(absent) > 0L || nrow(x) != 1L) {
    cli::cli_abort(c("x" = "The pre-registration must have one row and the columns {need}.", "i" = "Missing: {absent}; rows: {nrow(x)}."))
  }
  if (!nzchar(trimws(x$owner_decision))) {
    cli::cli_abort(c("x" = "The pre-registration has an empty {.field owner_decision}.", "i" = "A test needs the owner's decision."))
  }
  num_ok <- grepl("^[0-9]*\\.?[0-9]+([eE][-+]?[0-9]+)?$", trimws(x$named_period_d))
  parts <- trimws(strsplit(x$sectors, ";", fixed = TRUE)[[1]])
  sec_ok <- length(parts) > 0L && all(grepl("^[0-9]+$", parts))
  period <- if (num_ok) as.numeric(x$named_period_d) else NA_real_
  sectors <- if (sec_ok) as.integer(parts) else integer()
  if (!is.finite(period) || period <= 0 || length(sectors) == 0L) {
    cli::cli_abort(c("x" = "The pre-registration's {.field named_period_d} or {.field sectors} cannot be read.",
                     "i" = "Got {.val {x$named_period_d}} and {.val {x$sectors}}."))
  }
  if (file.exists(result_csv)) {
    cli::cli_abort(c("x" = "The result file {.path {result_csv}} already exists; it is write-once.",
                     "i" = "The gate was already run for this pre-registration."))
  }
  structure(list(tic_id = x$tic_id, signal = x$signal, named_period_d = period, sectors = sectors, cutoff_file = x$cutoff_file,
                 cutoff_sha256 = x$cutoff_sha256, owner_decision = x$owner_decision, sha256 = got), class = "confirm_prereg_record")
}

# The gate's result, written once.
confirm_gate_write <- function(table, path) {
  if (file.exists(path)) {
    cli::cli_abort(c("x" = "The gate's result file {.path {path}} already exists; it is write-once.", "i" = "Nothing was written."))
  }
  ev_csv(table, path, na = "NA")
}

# The gate: CONFIRMED when at least cfg_confirm$confirm_min_sectors sectors have a statistic at or above that sector's cutoff,
# NOT CONFIRMED otherwise; INDETERMINATE (with the reason) when a sector has no finite statistic or no usable cutoff for its
# sector and cadence. `stats`: one row per sector (sector, cadence, tessmag of the target, z); `cutoffs`: confirm_cutoffs_read();
# `prereg`: confirm_prereg_read(). It stops (a refusal, not a verdict) when `cutoffs` is not a confirmation cutoff table (a bare
# number or any other table), its source is not the cross-star null, its sha256 is not the pre-registered one, the named period
# with its window is outside the calibrated range, the number of sectors differs from the one the rate of record assumes, or the
# target is outside the calibrated brightness range. Returns list(table, verdict, reason, gate_far_of_record).
confirm_gate <- function(stats, cutoffs, prereg, cfg_confirm) {
  if (!inherits(cutoffs, "confirm_cutoffs")) {
    cli::cli_abort(c("x" = "The gate needs a {.cls confirm_cutoffs} table (confirm_cutoffs_read()).",
                     "i" = "Got {.cls {class(cutoffs)[1]}}; a bare number or another table is refused."))
  }
  if (!inherits(prereg, "confirm_prereg_record")) {
    cli::cli_abort(c("x" = "The gate needs a pre-registration from confirm_prereg_read()."))
  }
  if (!all(cutoffs$source %in% CONFIRM_SOURCE)) {
    cli::cli_abort(c("x" = "The cutoff table's source must be {.val {CONFIRM_SOURCE}}.", "i" = "Got {.val {unique(cutoffs$source)}}."))
  }
  have <- attr(cutoffs, "sha256")
  if (is.null(have) || is.na(have) || !identical(have, prereg$cutoff_sha256)) {
    cli::cli_abort(c("x" = "The cutoff table's hash is not the pre-registered one.", "i" = "Pre-registered {prereg$cutoff_sha256}; table {have %||% NA}."))
  }
  rng <- cfg_confirm$confirm_range_d
  w <- cfg_confirm$confirm_window_d
  if (prereg$named_period_d - w < rng[1] - CONFIRM_EDGE_EPS || prereg$named_period_d + w > rng[2] + CONFIRM_EDGE_EPS) {
    cli::cli_abort(c("x" = "The named period {prereg$named_period_d} d, with its window, is outside the calibrated range {rng[1]} to {rng[2]} d."))
  }
  need <- c("sector", "cadence", "tessmag", "z")
  if (!is.data.frame(stats) || length(setdiff(need, names(stats))) > 0L) {
    cli::cli_abort(c("x" = "{.arg stats} must be a table with the columns {need}."))
  }
  if (!setequal(stats$sector, prereg$sectors) || anyDuplicated(stats$sector) > 0L) {
    cli::cli_abort(c("x" = "The sectors of the statistics are not the pre-registered sectors.",
                     "i" = "Pre-registered {prereg$sectors}; given {stats$sector}."))
  }
  ov <- cutoffs[cutoffs$scope %in% CONFIRM_ALL, , drop = FALSE]
  if (!all(ov$n_sectors == length(prereg$sectors)) || !all(ov$min_sectors == cfg_confirm$confirm_min_sectors)) {
    cli::cli_abort(c("x" = "The cutoff table's rate of record assumes {unique(ov$min_sectors)} of {unique(ov$n_sectors)} sectors.",
                     "i" = "The pre-registration has {length(prereg$sectors)} sector{?s} and the gate needs {cfg_confirm$confirm_min_sectors}."))
  }
  rows <- lapply(seq_len(nrow(stats)), function(i) {
    r <- ov[ov$sector == stats$sector[i] & ov$cadence == stats$cadence[i], , drop = FALSE]
    if (nrow(r) != 1L) {
      return(tibble::tibble(sector = stats$sector[i], cutoff_z = NA_real_, z = stats$z[i], pass = NA,
                            note = sprintf("no usable cutoff for sector %d at the cadence %s", stats$sector[i], stats$cadence[i])))
    }
    if (!is.finite(stats$tessmag[i]) || stats$tessmag[i] < r$tessmag_lo || stats$tessmag[i] > r$tessmag_hi) {
      cli::cli_abort(c("x" = "The target's brightness class is outside the calibrated classes in sector {stats$sector[i]}.",
                       "i" = "TESS magnitude {stats$tessmag[i]}; calibrated {r$tessmag_lo} to {r$tessmag_hi}."))
    }
    if (!isTRUE(r$usable) || !is.finite(r$cutoff_z)) {
      return(tibble::tibble(sector = stats$sector[i], cutoff_z = r$cutoff_z, z = stats$z[i], pass = NA,
                            note = sprintf("no usable cutoff for sector %d (verdict %s)", stats$sector[i], r$verdict)))
    }
    if (!is.finite(stats$z[i])) {
      return(tibble::tibble(sector = stats$sector[i], cutoff_z = r$cutoff_z, z = stats$z[i], pass = NA,
                            note = sprintf("sector %d has no finite statistic", stats$sector[i])))
    }
    tibble::tibble(sector = stats$sector[i], cutoff_z = r$cutoff_z, z = stats$z[i], pass = stats$z[i] >= r$cutoff_z, note = NA_character_)
  })
  tab <- dplyr::bind_rows(rows)
  far <- if (any(is.finite(ov$gate_far_of_record))) max(ov$gate_far_of_record, na.rm = TRUE) else NA_real_
  if (anyNA(tab$pass)) {
    return(list(table = tab, verdict = "INDETERMINATE", reason = paste(stats::na.omit(tab$note), collapse = "; "),
                gate_far_of_record = far))
  }
  n_pass <- sum(tab$pass)
  verdict <- if (n_pass >= cfg_confirm$confirm_min_sectors) "CONFIRMED" else "NOT CONFIRMED"
  list(table = tab, verdict = verdict,
       reason = sprintf("%d of %d sectors have a statistic at or above the cutoff; %d are needed", n_pass, nrow(tab),
                        cfg_confirm$confirm_min_sectors),
       gate_far_of_record = far)
}

# ---- cost -----------------------------------------------------------------------------------------------------------

# The run's projected wall hours from the seconds of the first timed statistics (`seconds`), the number of statistics still to
# compute (`n_total`) and the workers; `over` when it is more than cfg_confirm$confirm_max_wall_hours (then the run stops and a
# dated note is written first). A projection from nothing is an error, not zero.
confirm_wall_projection <- function(seconds, n_total, workers, cfg_confirm) {
  seconds <- seconds[is.finite(seconds)]
  if (length(seconds) == 0L) {
    cli::cli_abort(c("x" = "There are no timed statistics to project from."))
  }
  hours <- mean(seconds) * n_total / workers / 3600
  list(hours = hours, over = hours > cfg_confirm$confirm_max_wall_hours)
}
