# A pre-registered test of signal B (TOI 7930.01, 11.13 d) in Sector 110 (plans/0032-b-s110-test.md, GitHub #21 and #11 item 2).
# New file: R/confirm.R (plan 0030), R/confirm_fresh.R (plan 0031) and R/signal_b.R are not edited, so their targets stay up to
# date. Everything here is built from their unchanged pieces (confirm_stat() through confirm_fresh_stats_one(), confirm_recompute(),
# confirm_gate(), confirm_prereg_read(), the fetch and preparation code) and from the ExoFOP catalogue file plans/exofop_rows.csv.
# Pure functions: every setting comes in as `cfg_b110` (stage b110), `cfg_gate` (cfg_confirm with the gate's two counts replaced,
# b110_gate_cfg()), `cfg_fresh` (stage confirm_fresh), `cfg_signal_b`, `cfg_forecast`, `cfg_search` or `cfg_fetch`, never CONFIG,
# and none is typed here. No period, epoch or duration is typed either: they are read from the catalogue file.
#
# Step 1 (this file and its tests) uses synthetic data only. Step 2 fetches the null stars and writes the cutoff table; step 3
# fetches TIC 4206066's own light curve and decides, and cannot run until the committed switch cfg_b110$b110_step3 is TRUE.

# The two strata of the spread (plan 0031 found capped stars exceed the cutoff about three times as often as the rest).
B110_CAPPED <- "capped"
B110_NOT_CAPPED <- "not capped"
B110_STRATA <- c(B110_CAPPED, B110_NOT_CAPPED)
# What a cutoff table of this stage says about its stars (never starts with "post hoc": the stars are fresh).
B110_EVIDENCE <- "fresh: Sector 110 stars with no known signal, one stratum of the spread"

# ---- the catalogue --------------------------------------------------------------------------------------------------------

# The two ExoFOP rows of the star (B: cfg_b110$b110_exofop_id_b, A: cfg_b110$b110_exofop_id_a) from `csv` (plans/exofop_rows.csv):
# period, its error, epoch (BTJD), its error and duration (hours). Read by code, never typed. Returns list(b, a, tic_id).
b110_exofop_read <- function(csv, cfg_b110) {
  if (!file.exists(csv)) {
    cli::cli_abort(c("x" = "The ExoFOP rows file {.path {csv}} is missing."))
  }
  x <- utils::read.csv(csv, stringsAsFactors = FALSE)
  need <- c("id", "tic_id", "period_d", "period_err_d", "epoch_btjd", "epoch_err_d", "duration_h")
  absent <- setdiff(need, names(x))
  if (length(absent) > 0L) {
    cli::cli_abort(c("x" = "{.path {csv}} lacks the column{?s} {absent}."))
  }
  pick <- function(id) {
    r <- x[x$id %in% id, need, drop = FALSE]
    if (nrow(r) != 1L) {
      cli::cli_abort(c("x" = "The ExoFOP rows file must hold exactly one row for {.val {id}}.", "i" = "It holds {nrow(r)}."))
    }
    v <- lapply(r[1L, need[-1L]], as.numeric)
    if (!all(is.finite(unlist(v))) || v$period_d <= 0 || v$duration_h <= 0) {
      cli::cli_abort(c("x" = "The ExoFOP row for {.val {id}} has a missing or non-positive value."))
    }
    c(list(id = id), v)
  }
  b <- pick(cfg_b110$b110_exofop_id_b)
  a <- pick(cfg_b110$b110_exofop_id_a)
  if (!identical(a$tic_id, b$tic_id)) {
    cli::cli_abort(c("x" = "The two ExoFOP rows are for different stars: {a$tic_id} and {b$tic_id}."))
  }
  list(b = b, a = a, tic_id = b$tic_id)
}

# B's named period: the catalogue's, as read.
b110_named_period <- function(ex) ex$b$period_d

# The Sector 110 window in BTJD, from the forecast settings (cfg_forecast).
b110_window <- function(cfg_forecast) {
  c(start = forecast_utc_to_btjd(cfg_forecast$forecast_s110_start_utc, cfg_forecast),
    end = forecast_utc_to_btjd(cfg_forecast$forecast_s110_end_utc, cfg_forecast))
}

# B's predicted transit centres (BTJD) inside the window, from the catalogue ephemeris alone.
b110_predicted <- function(ex, window) {
  n <- seq(ceiling((window[[1]] - ex$b$epoch_btjd) / ex$b$period_d), floor((window[[2]] - ex$b$epoch_btjd) / ex$b$period_d))
  if (length(n) == 0L || n[1] > n[length(n)]) {
    return(numeric())
  }
  ex$b$epoch_btjd + n * ex$b$period_d
}

# ---- the masks ---------------------------------------------------------------------------------------------------------------

# A's mask half-width: cfg_signal_b$signal_b_mask_half_width_durations of A's catalogue duration (days).
b110_mask_half_width <- function(ex, cfg_signal_b) {
  cfg_signal_b$signal_b_mask_half_width_durations * ex$a$duration_h / 24
}

# The leak distance: A's mask half-width plus half of B's catalogue duration, the sum of its two terms (days). Not a setting.
b110_leak_distance <- function(ex, cfg_signal_b) {
  b110_mask_half_width(ex, cfg_signal_b) + ex$b$duration_h / 24 / 2
}

# TRUE for the times to keep: farther than `half` from every centre `centre0 + n * period`, n any integer.
b110_comb_keep <- function(time, centre0, period, half) {
  phase <- ((time - centre0 + period / 2) %% period) - period / 2
  abs(phase) > half
}

# Signal A's mask, fixed from the catalogue only: A's ExoFOP epoch and period, half-width b110_mask_half_width(). Applied to raw
# cadences, before preparation and binning. TRUE for the cadences to keep.
b110_mask_a <- function(time, ex, cfg_signal_b) {
  b110_comb_keep(time, ex$a$epoch_btjd, ex$a$period_d, b110_mask_half_width(ex, cfg_signal_b))
}

# A null star's matched mask: a comb at cfg_b110$b110_mask_ratio x its named period, the same half-width, the phase `u` (a
# uniform draw in [0, 1) of the comb's period after the star's first cadence). TRUE for the cadences to keep.
b110_mask_comb <- function(time, named_period, u, ex, cfg_signal_b, cfg_b110) {
  if (length(time) == 0L) {
    return(logical())
  }
  p <- cfg_b110$b110_mask_ratio * named_period
  b110_comb_keep(time, min(time) + u * p, p, b110_mask_half_width(ex, cfg_signal_b))
}

# n uniform phase draws under the seed (confirm_seeded(), as plan 0030's draws are made).
b110_mask_u <- function(n, seed) {
  confirm_seeded(seed, stats::runif(n))
}

# ---- settings copies ---------------------------------------------------------------------------------------------------------

# cfg_confirm with the gate's two counts taken from the stage's settings (one sector of one): the unchanged confirm_gate() and the
# cutoff table are built with this copy. Nothing else changes.
b110_gate_cfg <- function(cfg_confirm, cfg_b110) {
  cfg_confirm$confirm_min_sectors <- cfg_b110$b110_min_sectors
  cfg_confirm$confirm_n_sectors <- cfg_b110$b110_n_sectors
  cfg_confirm
}

# cfg_confirm_fresh with the fetch stop rules taken from the stage's own settings (for confirm_fresh_sector_status()).
b110_cfg_fresh <- function(cfg_fresh, cfg_b110) {
  cfg_fresh$confirm_fetch_max_hours <- cfg_b110$b110_fetch_max_hours
  cfg_fresh$confirm_fetch_max_fail_share <- cfg_b110$b110_fetch_max_fail_share
  cfg_fresh
}

# ---- which stars (step 2) -------------------------------------------------------------------------------------------------------

# The first b110_n stars of one seeded shuffle of the Sector 110 target list after removing every star of the claims file and
# the star of the ExoFOP rows (TIC 4206066): its light curve is not fetched in step 2. No Sector 98 sample exclusion: no Sector 110
# light curve has been seen. Selected on no statistic.
b110_fetch_list <- function(target_list, claims, ex, cfg_b110, cfg_fresh) {
  confirm_fresh_sample(target_list, union(claims, ex$tic_id), numeric(), cfg_b110$b110_n, cfg_b110$b110_seed)
}

# The (sector, tic_id) table the fetch branches map over.
b110_stars <- function(sample, cfg_b110) {
  tibble::tibble(sector = rep(as.integer(cfg_b110$b110_sector), nrow(sample)), tic_id = sample$tic_id)
}

# The candidate stars of confirm_fresh_eligible() with the phase of each one's comb mask (seeded draws over the stars ordered by
# tic_id, as confirm_eligible() orders them). The named period, half and injection phase are drawn there over the candidates (fetch
# ok, finite TESSMAG, enough binned points before the mask) because the comb needs the named period; eligibility after the mask is
# judged in b110_stats_one().
b110_ids <- function(cand, cfg_b110) {
  cand$mask_u <- if (nrow(cand) > 0L) b110_mask_u(nrow(cand), cfg_b110$b110_mask_seed) else numeric()
  cand
}

# ---- the strata ----------------------------------------------------------------------------------------------------------------

# The stratum of each statistic from its own off windows: "capped" where z is defined and the spread of the off windows is under
# the floor times their median (the cap sets the denominator), "not capped" where z is defined and it is not, NA where z is
# undefined (such a star belongs to no stratum by the rule). `rule`: cfg_fresh$confirm_spread_rule.
b110_stratum <- function(s, med_off, mad_off, n_off, cfg_confirm, rule) {
  z <- confirm_z_rule(s, med_off, mad_off, n_off, rule, cfg_confirm)
  n <- length(z)
  med <- rep_len(as.numeric(med_off), n)
  mad <- rep_len(as.numeric(mad_off), n)
  out <- rep(NA_character_, n)
  ok <- is.finite(z)
  out[ok] <- ifelse(mad[ok] < cfg_confirm$confirm_mad_floor * med[ok], B110_CAPPED, B110_NOT_CAPPED)
  out
}

# The cadence label of a stratum's rows: the native cadence of the sector and the stratum, which is how the unchanged gate finds
# the stratum's overall row ("QLP 200 s binned to 10 min; capped").
b110_cadence <- function(exptime_s, bin_minutes, stratum) {
  sprintf("QLP %s s binned to %g min; %s", if (is.finite(exptime_s)) format(round(exptime_s), trim = TRUE) else "unknown", bin_minutes,
          stratum)
}

# ---- the statistics of the null stars (step 2) -------------------------------------------------------------------------------

# One row of the statistics with z undefined, for a star left with fewer than two cadences by its mask.
b110_empty_row <- function(row, why, cfg_confirm, cfg_fresh) {
  st <- confirm_fresh_finish(confirm_undefined(row$period_d, why), cfg_confirm, cfg_fresh)
  dplyr::bind_cols(tibble::tibble(tic_id = row$tic_id, sector = as.integer(row$sector), half = row$half, class = row$class,
                                  camera = row$camera, tessmag = row$tessmag, period_d = row$period_d, kind = CONFIRM_REAL,
                                  depth = NA_real_, t0 = NA_real_, exptime_s = NA_real_, n_transits = 0L),
                   st[setdiff(names(st), "period_d")])
}

# One null star's statistics: the comb mask at (ratio x its named period) with the star's seeded phase is applied to the RAW
# cadences, then plan 0031's preparation and statistic (confirm_fresh_stats_one(), unchanged). Added columns: the cadences the comb
# removed, the binned points left (eligibility is judged here, after the mask: at least cfg_search$min_binned_points), `eligible`
# and the stratum of each row from its own off windows. `row`: one row of b110_ids(); `lc`: that star's raw cadences.
b110_stats_one <- function(row, lc, ex, cfg_search, cfg_calibrate, cfg_confirm, cfg_fresh, cfg_b110, cfg_signal_b) {
  if (nrow(lc) == 0L || any(lc$tic_id != row$tic_id)) {
    cli::cli_abort(c("x" = "Confirmation branch got rows of the wrong star(s).",
                     "i" = "Expected only tic_id {row$tic_id}; got {length(unique(lc$tic_id))} star(s) in {nrow(lc)} rows."))
  }
  keep <- b110_mask_comb(lc$time, row$period_d, row$mask_u, ex, cfg_signal_b, cfg_b110)
  m <- lc[keep, , drop = FALSE]
  if (nrow(m) < 2L) {
    out <- b110_empty_row(row, sprintf("the comb mask leaves %d cadences", nrow(m)), cfg_confirm, cfg_fresh)
    n_binned <- 0L
  } else {
    n_binned <- nrow(confirm_fresh_prepare(m, cfg_search, cfg_fresh)$b)
    out <- confirm_fresh_stats_one(row, m, cfg_search, cfg_calibrate, cfg_confirm, cfg_fresh)
  }
  out$n_comb_removed <- rep(as.integer(sum(!keep)), nrow(out))
  out$n_binned <- rep(as.integer(n_binned), nrow(out))
  out$eligible <- rep(n_binned >= cfg_search$min_binned_points, nrow(out))
  out$stratum <- b110_stratum(out$s, out$med_off, out$mad_off, out$n_off, cfg_confirm, cfg_fresh$confirm_spread_rule)
  out
}

# ---- the cutoffs, per stratum (step 2) -----------------------------------------------------------------------------------------

# The injected rows' power: the share of injected rows of the stratum (decided from each row's own off windows) at or above the
# stratum's cutoff, per depth and brightness class. An injected row whose z is undefined is in no stratum.
b110_power <- function(inj, stratum, cutoff, conf, n_classes) {
  inj <- inj[inj$stratum %in% stratum, , drop = FALSE]
  if (nrow(inj) == 0L || !is.finite(cutoff)) {
    return(tibble::tibble(stratum = character(), depth = numeric(), class = character(), n = integer(), n_pass = integer(),
                          share = numeric(), ci_lo = numeric(), ci_hi = numeric()))
  }
  dplyr::bind_rows(lapply(sort(unique(inj$depth)), function(d) {
    dd <- inj[inj$depth == d, , drop = FALSE]
    dplyr::bind_rows(lapply(c("all", as.character(seq_len(n_classes))), function(cl) {
      sel <- if (cl == "all") rep(TRUE, nrow(dd)) else dd$class %in% as.integer(cl)
      n <- sum(sel)
      k <- sum(is.finite(dd$z[sel]) & dd$z[sel] >= cutoff)
      ci <- if (n > 0L) stats::binom.test(k, n, conf.level = conf)$conf.int else c(NA_real_, NA_real_)
      tibble::tibble(stratum = stratum, depth = d, class = cl, n = as.integer(n), n_pass = as.integer(k),
                     share = if (n > 0L) k / n else NA_real_, ci_lo = ci[[1]], ci_hi = ci[[2]])
    }))
  }))
}

# The statistics with z, class and stratum recomputed from their own columns (never trusted): classes are the terciles of
# `tessmag` over ALL eligible stars of the sector, applied within each stratum. Returns list(stats, real, breaks).
b110_prepare_stats <- function(stats, cfg_gate, cfg_fresh) {
  rule <- cfg_fresh$confirm_spread_rule
  stats$z <- confirm_z_rule(stats$s, stats$med_off, stats$mad_off, stats$n_off, rule, cfg_gate)
  stats$stratum <- b110_stratum(stats$s, stats$med_off, stats$mad_off, stats$n_off, cfg_gate, rule)
  real <- stats[stats$kind == CONFIRM_REAL, , drop = FALSE]
  if (nrow(real) == 0L || anyDuplicated(real$tic_id) > 0L) {
    cli::cli_abort(c("x" = "The statistics must hold exactly one real row for each star.",
                     "i" = "{length(unique(real$tic_id))} star{?s} in {nrow(real)} real row{?s}."))
  }
  breaks <- confirm_class_breaks(real$tessmag, cfg_gate$confirm_n_classes)
  stats$class <- confirm_class(stats$tessmag, breaks)
  list(stats = stats, real = stats[stats$kind == CONFIRM_REAL, , drop = FALSE], breaks = breaks)
}

# The pooled cutoff (both strata together, plan 0031's table), reported and unjudged: it is NOT in the hashed table and never
# reaches the gate. `cadence`: its label. Returns confirm_recompute()'s list.
b110_pooled <- function(stats, cfg_gate, cfg_fresh, sector, cadence) {
  pr <- b110_prepare_stats(stats, cfg_gate, cfg_fresh)
  confirm_recompute(pr$real, pr$breaks, cfg_gate, cfg_fresh$confirm_spread_rule, sector, cadence, B110_EVIDENCE)
}

# The cutoff table: one set of rows per stratum, each derived on the stratum's derivation half and checked on its check half
# (confirm_recompute(), unchanged: confirm_cutoff() and confirm_check() inside), the cadence label carrying the stratum so the
# unchanged gate finds exactly one overall row per sector and cadence. A star whose z is undefined belongs to no stratum and is
# counted as an exceedance in BOTH (derivation and check). The overall row's gate_far_of_record is the stratum's own overall
# check-half upper bound (not the worst class's, which confirm_recompute() writes). `stats`: eligible stars' statistics (real and
# injected rows); `exptime_s`: the sector's native cadence for the label. Returns list(cutoffs, by_camera, power, report).
b110_cutoffs <- function(stats, cfg_gate, cfg_fresh, cfg_search, sector, exptime_s) {
  pr <- b110_prepare_stats(stats, cfg_gate, cfg_fresh)
  stats <- pr$stats
  real <- pr$real
  rule <- cfg_fresh$confirm_spread_rule
  n_sec <- cfg_gate$confirm_n_sectors
  k_min <- cfg_gate$confirm_min_sectors
  one <- function(st) {
    members <- real$stratum %in% st | is.na(real$stratum)
    r <- confirm_recompute(real[members, , drop = FALSE], pr$breaks, cfg_gate, rule, sector,
                           b110_cadence(exptime_s, cfg_search$bin_minutes, st), B110_EVIDENCE)
    cu <- r$cutoffs
    ov <- cu$scope == CONFIRM_ALL
    cu$gate_far_of_record[ov] <- if (is.finite(cu$check_ci_hi[ov])) confirm_gate_far(cu$check_ci_hi[ov], n_sec, k_min) else NA_real_
    cu$stratum <- st
    tag <- function(x) {
      if (is.null(x) || nrow(x) == 0L) {
        return(NULL)
      }
      x$stratum <- st
      x[c("stratum", setdiff(names(x), "stratum"))]
    }
    pw <- b110_power(stats[stats$kind == CONFIRM_INJECTED, , drop = FALSE], st, cu$cutoff_z[ov], cfg_gate$confirm_conf,
                     cfg_gate$confirm_n_classes)
    list(cutoffs = cu, by_camera = tag(r$by_camera), power = pw, report = tag(r$report))
  }
  parts <- lapply(B110_STRATA, one)
  pick <- function(part) dplyr::bind_rows(lapply(parts, `[[`, part))
  list(cutoffs = pick("cutoffs"), by_camera = pick("by_camera"), power = pick("power"), report = pick("report"))
}

# The stage's tables from the statistics of every fetched star: only stars eligible after the mask enter, the cadence label names
# the sector's median native cadence, the accounting of the stars is added to each overall row, and a sector whose stop rule fired
# (confirm_fresh_sector_status(), with b110_cfg_fresh()) or that has no eligible star gets an INDETERMINATE overall row per stratum
# and nothing else. The report holds the pooled cutoff (unjudged), the capped share and the undefined counts. `stats`: the
# statistics table (b110_stats_one() rows); `prep`: confirm_fresh_prep_one() rows; `status`: confirm_fresh_sector_status().
# Returns list(cutoffs, by_camera, power, report).
b110_cutoff_tables <- function(stats, prep, status, cfg_gate, cfg_fresh, cfg_search, sector) {
  st <- status[status$sector == sector, , drop = FALSE]
  elig <- if (nrow(stats) > 0L) stats[stats$eligible %in% TRUE, , drop = FALSE] else stats
  real <- elig[elig$kind %in% CONFIRM_REAL, , drop = FALSE]
  exp_s <- stats::median(real$exptime_s[is.finite(real$exptime_s)])
  if (!is.finite(exp_s)) {
    exp_s <- stats::median(prep$exptime_s[is.finite(prep$exptime_s)])
  }
  counts <- list(n_sampled = nrow(prep), n_fetch_failed = sum(prep$status != "ok"),
                 n_no_tessmag = sum(prep$status == "ok" & !is.finite(prep$tessmag)), n_candidates = sum(prep$eligible),
                 n_eligible = nrow(real), n_ineligible_mask = sum(prep$eligible) - nrow(real))
  counts <- lapply(counts, as.integer)
  why <- if (nrow(st) == 0L) "no stars were sampled" else if (!st$scored) st$reason else if (nrow(real) == 0L) "no eligible star" else NA_character_
  rule <- cfg_fresh$confirm_spread_rule
  if (!is.na(why)) {
    cu <- dplyr::bind_rows(lapply(B110_STRATA, function(s) {
      x <- confirm_fresh_unscored(cfg_gate, sector, b110_cadence(exp_s, cfg_search$bin_minutes, s), why, B110_EVIDENCE, rule)
      x$stratum <- s
      x
    }))
    out <- list(cutoffs = cu, by_camera = tibble::tibble(), power = tibble::tibble(), report = tibble::tibble())
  } else {
    out <- b110_cutoffs(elig, cfg_gate, cfg_fresh, cfg_search, sector, exp_s)
    pooled <- b110_pooled(elig, cfg_gate, cfg_fresh, sector, "pooled")
    po <- pooled$cutoffs[1L, ]
    rows <- function(by, group, value) tibble::tibble(stratum = NA_character_, by = by, group = group, n = NA_integer_, k = NA_integer_,
                                                    share = NA_real_, ci_lo = NA_real_, ci_hi = NA_real_, value = as.character(value))
    z <- confirm_z_rule(real$s, real$med_off, real$mad_off, real$n_off, rule, cfg_gate)
    capped <- b110_stratum(real$s, real$med_off, real$mad_off, real$n_off, cfg_gate, rule) %in% B110_CAPPED
    by_half <- function(by, flag) {
      dplyr::bind_rows(lapply(c("derive", "check"), function(h) {
        sel <- real$half == h
        tibble::tibble(stratum = NA_character_, by = by, group = h, n = as.integer(sum(sel)), k = as.integer(sum(flag[sel])),
                       share = if (any(sel)) mean(flag[sel]) else NA_real_, ci_lo = NA_real_, ci_hi = NA_real_, value = NA_character_)
      }))
    }
    pooled_rows <- dplyr::bind_rows(rows("pooled", "cutoff_z", po$cutoff_z), rows("pooled", "verdict", po$verdict),
                                    rows("pooled", "gate_far_of_record", po$gate_far_of_record))
    out$report <- dplyr::bind_rows(out$report, pooled_rows, by_half("capped_share", capped), by_half("undefined_z", !is.finite(z)))
  }
  for (nm in names(counts)) {
    out$cutoffs[[nm]] <- ifelse(out$cutoffs$scope == CONFIRM_ALL, counts[[nm]], NA_integer_)
  }
  out
}

# The pooled cutoff read back from the committed report (unjudged), for the result row of step 3. NA when absent.
b110_pooled_read <- function(report_csv) {
  if (!file.exists(report_csv)) {
    return(NA_real_)
  }
  x <- utils::read.csv(report_csv, stringsAsFactors = FALSE)
  v <- x$value[x$by %in% "pooled" & x$group %in% "cutoff_z"]
  if (length(v) != 1L) NA_real_ else as.numeric(v)
}

# ---- B's own light curve (step 3) -----------------------------------------------------------------------------------------------

# A's catalogue mask applied to B's raw cadences, then plan 0031's preparation. `lc`: B's cadences (tic_id, time, flux, flux_err).
# Returns list(n_masked, p): the number of raw cadences the mask removed and confirm_fresh_prepare()'s list (NULL when fewer than
# two cadences are left).
b110_b_prepare <- function(lc, ex, cfg_search, cfg_fresh, cfg_signal_b) {
  keep <- b110_mask_a(lc$time, ex, cfg_signal_b)
  m <- lc[keep, , drop = FALSE]
  list(n_masked = as.integer(sum(!keep)), m = m, p = if (nrow(m) >= 2L) confirm_fresh_prepare(m, cfg_search, cfg_fresh) else NULL)
}

# B's statistic: A masked on the raw cadences, then the preparation and statistic of plan 0031 at the catalogue's named period (free
# phase), its stratum from B's own off windows, and the best box's depth and SNR. A missing or short light curve is not an error: ok
# is FALSE with the reason. Returns list(ok, reason, n_masked, n_binned, exptime_s, depth, snr, stat, b).
b110_b_stat <- function(lc, ex, tessmag, cfg_search, cfg_confirm, cfg_fresh, cfg_signal_b, cfg_b110) {
  fail <- function(why, n_masked = NA_integer_, n_binned = NA_integer_, exptime_s = NA_real_) {
    list(ok = FALSE, reason = why, n_masked = n_masked, n_binned = n_binned, exptime_s = exptime_s, depth = NA_real_, snr = NA_real_,
         stat = NULL, b = NULL)
  }
  if (is.null(lc) || !is.data.frame(lc) || nrow(lc) == 0L) {
    return(fail("B's light curve is missing"))
  }
  pr <- b110_b_prepare(lc, ex, cfg_search, cfg_fresh, cfg_signal_b)
  n_binned <- if (is.null(pr$p)) 0L else nrow(pr$p$b)
  if (n_binned < cfg_search$min_binned_points) {
    return(fail(sprintf("B's light curve has %d binned points after the mask, fewer than %d", n_binned, cfg_search$min_binned_points),
                pr$n_masked, n_binned, if (is.null(pr$p)) NA_real_ else pr$p$exptime_s))
  }
  row <- tibble::tibble(sector = as.integer(cfg_b110$b110_sector), tic_id = lc$tic_id[1L], half = "test", class = NA_integer_,
                        camera = NA_real_, tessmag = tessmag, period_d = b110_named_period(ex), t0_u = 0)
  stat <- confirm_fresh_stats_one(row, pr$m, cfg_search, NULL, cfg_confirm, cfg_fresh)
  stat$stratum <- b110_stratum(stat$s, stat$med_off, stat$mad_off, stat$n_off, cfg_confirm, cfg_fresh$confirm_spread_rule)
  sp <- if (is.finite(stat$best_period)) {
    confirm_spectrum(pr$p$b$time, pr$p$b$flux, pr$p$b$err, rep(stat$best_period, 2L), cfg_search)[1L, ]
  } else {
    NULL
  }
  list(ok = TRUE, reason = NA_character_, n_masked = pr$n_masked, n_binned = n_binned, exptime_s = pr$p$exptime_s,
       depth = if (is.null(sp)) NA_real_ else sp$depth, snr = if (is.null(sp)) NA_real_ else sp$snr, stat = stat, b = pr$p$b)
}

# The predicted transits of B (catalogue ephemeris, `window`) that are kept: after A's mask and the preparation, the binned points
# within half of B's catalogue duration of the centre number at least cfg_b110$b110_transit_min_share of the points a full transit
# would hold at the binned cadence (B's duration over the median spacing, rounded down). A transit partly masked counts only if it
# still meets that share; a series too coarse to hold a transit keeps nothing. Returns centre, n_points, full, kept per transit.
b110_transits_kept <- function(b_time, ex, window, cfg_b110) {
  centres <- b110_predicted(ex, window)
  b_time <- sort(b_time)
  spacing <- if (length(b_time) >= 2L) stats::median(diff(b_time)) else NA_real_
  full <- if (is.finite(spacing) && spacing > 0) floor(ex$b$duration_h / 24 / spacing) else 0
  half <- ex$b$duration_h / 24 / 2
  n_pts <- vapply(centres, function(tc) as.numeric(sum(abs(b_time - tc) <= half)), numeric(1))
  tibble::tibble(centre = centres, n_points = n_pts, full = rep(full, length(centres)),
                 kept = full >= 1 & n_pts >= cfg_b110$b110_transit_min_share * full)
}

# The leak rule: does any transit of B's best box (`best`: period, t0, duration; the box the statistic found) inside `window` lie
# within the leak distance of an A centre (catalogue epoch and period)? NA when there is no best box. Returns list(fired,
# min_distance_d, n_transits).
b110_leak <- function(best, ex, window, cfg_signal_b) {
  if (!is.finite(best$period) || !is.finite(best$t0) || best$period <= 0) {
    return(list(fired = NA, min_distance_d = NA_real_, n_transits = 0L))
  }
  n <- seq(ceiling((window[[1]] - best$t0) / best$period), floor((window[[2]] - best$t0) / best$period))
  if (length(n) == 0L || n[1] > n[length(n)]) {
    return(list(fired = FALSE, min_distance_d = NA_real_, n_transits = 0L))
  }
  tc <- best$t0 + n * best$period
  d <- abs(((tc - ex$a$epoch_btjd + ex$a$period_d / 2) %% ex$a$period_d) - ex$a$period_d / 2)
  list(fired = any(d <= b110_leak_distance(ex, cfg_signal_b)), min_distance_d = min(d), n_transits = length(tc))
}

# B's fetched light curve (a fetch_reduce_sector() result) to everything the decision needs: the statistic, the kept transits and the
# leak rule. `stop_reason`: a step-2 stop rule that fired, or NA. Returns list(obs, b, kept, leak): `obs` is what b110_outcome()
# reads.
b110_b_observe <- function(item, ex, cfg_forecast, cfg_search, cfg_confirm, cfg_fresh, cfg_signal_b, cfg_b110,
                           stop_reason = NA_character_) {
  tessmag <- if ("tessmag" %in% names(item$manifest)) as.numeric(item$manifest$tessmag) else NA_real_
  b <- b110_b_stat(item$cadences, ex, tessmag, cfg_search, cfg_confirm, cfg_fresh, cfg_signal_b, cfg_b110)
  w <- b110_window(cfg_forecast)
  kept <- if (b$ok) b110_transits_kept(b$b$time, ex, w, cfg_b110) else NULL
  leak <- if (b$ok) {
    b110_leak(list(period = b$stat$best_period, t0 = b$stat$best_t0, duration = b$stat$best_duration), ex, w, cfg_signal_b)
  } else {
    NULL
  }
  list(b = b, obs = b110_observe(b, tessmag, kept, leak, ex, cfg_b110, stop_reason), kept = kept, leak = leak)
}

# What b110_outcome() reads, from the statistic, the kept transits and the leak rule (the last two NULL when the statistic could
# not be made).
b110_observe <- function(b, tessmag, kept, leak, ex, cfg_b110, stop_reason = NA_character_) {
  list(z = if (b$ok) b$stat$z else NA_real_, stratum = if (b$ok) b$stat$stratum else NA_character_, tessmag = tessmag,
       n_binned = b$n_binned, exptime_s = b$exptime_s,
       n_kept = if (is.null(kept)) NA_integer_ else as.integer(sum(kept$kept)),
       n_predicted = if (is.null(kept)) NA_integer_ else as.integer(nrow(kept)),
       leak_fired = if (is.null(leak)) NA else leak$fired,
       leak_min_distance_d = if (is.null(leak)) NA_real_ else leak$min_distance_d,
       stop_reason = stop_reason, reason = b$reason)
}

# ---- the decision (step 3) ---------------------------------------------------------------------------------------------------------

# The outcome rule. The preconditions are applied first and return INDETERMINATE with the reason when one fails; otherwise the
# unchanged confirm_gate() decides and its verdict is returned unchanged. The rate of record is B's stratum's own row (the gate's
# return value is the worst stratum's). No fall-back to another stratum or to the pooled cutoff.
# `obs`: list(z, stratum, tessmag, n_binned, exptime_s, n_kept, leak_fired, stop_reason); `cutoffs`: confirm_cutoffs_read() of the
# committed table; `prereg`: confirm_prereg_read(); `cfg_gate`: b110_gate_cfg(). Refuses (a stop, not a verdict) when the table's hash
# is not the pre-registered one or its overall rows are not strata. Returns list(verdict, reason, rate_of_record, stratum, cutoff_z,
# z, gate).
b110_outcome <- function(obs, cutoffs, prereg, cfg_gate, cfg_b110, cfg_search) {
  if (!inherits(cutoffs, "confirm_cutoffs") || !inherits(prereg, "confirm_prereg_record")) {
    cli::cli_abort(c("x" = "The decision needs confirm_cutoffs_read() and confirm_prereg_read() results."))
  }
  have <- attr(cutoffs, "sha256")
  if (is.null(have) || is.na(have) || !identical(have, prereg$cutoff_sha256)) {
    cli::cli_abort(c("x" = "The cutoff table's hash is not the pre-registered one.", "i" = "Pre-registered {prereg$cutoff_sha256}; table {have %||% NA}."))
  }
  ov <- cutoffs[cutoffs$scope %in% CONFIRM_ALL, , drop = FALSE]
  if (!all(grepl(paste0("; (", paste(B110_STRATA, collapse = "|"), ")$"), ov$cadence))) {
    cli::cli_abort(c("x" = "The cutoff table has an overall row that is not a stratum.",
                     "i" = "Only the capped and not capped rows may be in the hashed table; the pooled cutoff is reported, never judged."))
  }
  sector <- as.integer(cfg_b110$b110_sector)
  label <- if (is.na(obs$stratum)) NA_character_ else b110_cadence(obs$exptime_s, cfg_search$bin_minutes, obs$stratum)
  row <- if (is.na(label)) ov[0, , drop = FALSE] else ov[ov$sector == sector & ov$cadence == label, , drop = FALSE]
  res <- function(verdict, reason, gate = NULL) {
    list(verdict = verdict, reason = reason, rate_of_record = if (nrow(row) == 1L) row$gate_far_of_record else NA_real_,
         stratum = obs$stratum, cutoff_z = if (nrow(row) == 1L) row$cutoff_z else NA_real_, z = obs$z, gate = gate)
  }
  ind <- function(why) res("INDETERMINATE", why)
  if (!is.na(obs$stop_reason)) {
    return(ind(sprintf("a stop rule fired: %s", obs$stop_reason)))
  }
  if (is.na(obs$n_binned)) {
    return(ind("B's light curve is missing"))
  }
  if (obs$n_binned < cfg_search$min_binned_points) {
    return(ind(sprintf("B's light curve has %d binned points, fewer than %d", obs$n_binned, cfg_search$min_binned_points)))
  }
  if (!is.finite(obs$z) || is.na(obs$stratum)) {
    return(ind("B's statistic is undefined (too few finite off windows, or the median of the off windows is not positive)"))
  }
  if (nrow(row) != 1L) {
    return(ind(sprintf("B's cadence label %s is not in the cutoff table", label)))
  }
  if (!isTRUE(row$usable) || !is.finite(row$cutoff_z)) {
    return(ind(sprintf("the %s cutoff is not usable (verdict %s): %s", obs$stratum, row$verdict, row$reason)))
  }
  if (!is.finite(obs$tessmag) || obs$tessmag < row$tessmag_lo || obs$tessmag > row$tessmag_hi) {
    return(ind(sprintf("magnitude outside the calibrated range (%s; calibrated %s to %s)", format(obs$tessmag), format(row$tessmag_lo),
                       format(row$tessmag_hi))))
  }
  if (is.na(obs$n_kept) || obs$n_kept < cfg_b110$b110_min_transits) {
    return(ind(sprintf("fewer than %d predicted transits kept (%s)", cfg_b110$b110_min_transits, format(obs$n_kept))))
  }
  if (is.na(obs$leak_fired)) {
    return(ind("the leak rule could not be evaluated (no best box)"))
  }
  if (isTRUE(obs$leak_fired)) {
    return(ind("possible leak of signal A"))
  }
  g <- confirm_gate(tibble::tibble(sector = sector, cadence = label, tessmag = obs$tessmag, z = obs$z), cutoffs, prereg, cfg_gate)
  res(g$verdict, g$reason, g)
}

# The decision and the result row, with the unjudged items beside the verdict: z against the other stratum's cutoff and the pooled
# cutoff, B's depth and SNR, the best box's mid-transit time against the catalogue's ephemeris (offset in units of the propagated
# epoch uncertainty), the transits kept and the leak distance. `obs`, `b`: b110_b_observe()'s obs and b. Returns list(table, verdict,
# reason, rate_of_record) with `table` the one-row result (written once by confirm_gate_write()).
b110_decide <- function(obs, b, cutoffs, prereg, ex, cfg_gate, cfg_b110, cfg_search, pooled_cutoff_z = NA_real_) {
  r <- b110_outcome(obs, cutoffs, prereg, cfg_gate, cfg_b110, cfg_search)
  ov <- cutoffs[cutoffs$scope %in% CONFIRM_ALL & cutoffs$sector == cfg_b110$b110_sector, , drop = FALSE]
  other <- if (is.na(obs$stratum)) NA_character_ else setdiff(B110_STRATA, obs$stratum)
  other_cut <- if (is.na(other)) NA_real_ else ov$cutoff_z[ov$stratum %in% other]
  if (length(other_cut) != 1L) {
    other_cut <- NA_real_
  }
  best_t0 <- if (isTRUE(b$ok)) b$stat$best_t0 else NA_real_
  cycle <- round((best_t0 - ex$b$epoch_btjd) / ex$b$period_d)
  offset <- best_t0 - (ex$b$epoch_btjd + cycle * ex$b$period_d)
  sigma <- sqrt(ex$b$epoch_err_d^2 + (cycle * ex$b$period_err_d)^2)
  tab <- tibble::tibble(
    verdict = r$verdict, reason = r$reason, stratum = obs$stratum, z = obs$z, cutoff_z = r$cutoff_z, rate_of_record = r$rate_of_record,
    tessmag = obs$tessmag, n_binned = as.integer(obs$n_binned), n_predicted = as.integer(obs$n_predicted),
    n_kept = as.integer(obs$n_kept), leak_fired = obs$leak_fired, leak_min_distance_d = obs$leak_min_distance_d,
    other_stratum = other, other_cutoff_z = other_cut, z_above_other = obs$z >= other_cut,
    pooled_cutoff_z = pooled_cutoff_z, z_above_pooled = obs$z >= pooled_cutoff_z,
    depth = if (isTRUE(b$ok)) b$depth else NA_real_, snr = if (isTRUE(b$ok)) b$snr else NA_real_,
    best_period = if (isTRUE(b$ok)) b$stat$best_period else NA_real_, best_t0 = best_t0, t0_offset_d = offset,
    t0_offset_sigma = offset / sigma, n_masked = as.integer(if (isTRUE(b$ok)) b$n_masked else NA_integer_))
  list(table = tab, verdict = r$verdict, reason = r$reason, rate_of_record = r$rate_of_record)
}

# ---- the switch and the pre-registration (step 3 cannot run before step 2) ------------------------------------------------------

# Refuses unless the committed switch is TRUE (set in the commit after step 2 is pushed). Every step-3 target depends on a call of
# this, so one tar_make() cannot compute both steps even when the pre-registration file already exists.
b110_step3_check <- function(cfg_b110) {
  if (!isTRUE(cfg_b110$b110_step3)) {
    cli::cli_abort(c("x" = "Step 3 is switched off: {.field b110_step3} is not TRUE.",
                     "i" = "It is set TRUE only in the commit after the step-2 commit is pushed (plans/0032-b-s110-test.md)."))
  }
  invisible(TRUE)
}

# A step-3 path (plans_dir/file), refused while the switch is off. The file targets of step 3 are made with this.
b110_step3_path <- function(cfg_b110, plans_dir, file) {
  b110_step3_check(cfg_b110)
  file.path(plans_dir, file)
}

# The pre-registration of step 2, read by the write-once pattern (confirm_prereg_read(): present, hash matches, owner decision
# non-empty, no result file yet), refused while the switch is off.
b110_prereg_read <- function(cfg_b110, csv, sha_path, result_csv) {
  b110_step3_check(cfg_b110)
  confirm_prereg_read(csv, sha_path, result_csv)
}

# B's Sector 110 light curve, fetched only against a pre-registration record that names this star, B's catalogue period and this
# sector. `fetch_fn`: fetch_reduce_sector() by default.
b110_b_fetch <- function(prereg, ex, cfg_fetch, cfg_b110, fetch_fn = fetch_reduce_sector) {
  if (!inherits(prereg, "confirm_prereg_record")) {
    cli::cli_abort(c("x" = "B's light curve is fetched only against a pre-registration record (confirm_prereg_read())."))
  }
  tic <- if (grepl("^[0-9]+$", trimws(prereg$tic_id))) as.numeric(prereg$tic_id) else NA_real_
  if (!is.finite(tic) || !identical(tic, ex$tic_id)) {
    cli::cli_abort(c("x" = "The pre-registration is for TIC {prereg$tic_id}, not the catalogue's TIC {ex$tic_id}."))
  }
  if (!isTRUE(all.equal(prereg$named_period_d, b110_named_period(ex), tolerance = 1e-12))) {
    cli::cli_abort(c("x" = "The pre-registered named period {prereg$named_period_d} d is not the catalogue's {b110_named_period(ex)} d."))
  }
  if (!identical(as.integer(prereg$sectors), as.integer(cfg_b110$b110_sector))) {
    cli::cli_abort(c("x" = "The pre-registered sectors ({paste(prereg$sectors, collapse = ', ')}) are not the stage's sector {cfg_b110$b110_sector}."))
  }
  fetch_fn(tic, as.integer(cfg_b110$b110_sector), cfg_fetch)
}
