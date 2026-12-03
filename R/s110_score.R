# The Sector 110 scoring of the frozen forecasts of signal A, and the post hoc B rows after plan 0032 step 3
# (plans/0037-s110-scoring.md; GitHub #11 item 1). Written from scratch for this pipeline.
#
# One scoring path: the pre-registered rows of the amended frozen file have no bounds, so their bounds are filled at scoring time
# from their single stated-sigma component (forecast_interval_row()), and then the unchanged forecast_score_all() scores every
# source. Nothing here re-implements the CDF at the observed time, the log score, inside_68/95, the outcome or the too-wide rule,
# and nothing edits R/forecast*.R, R/signal_b.R, R/fetch.R or a frozen file. The Sector 110 light curve is timed on a prepared list
# of its own, never added to timing_prepared or other_plan, so the signal B search cannot see it; the BLS spectrum the unchanged
# preparation computes is read at A's claimed period only and is not kept.
#
# Every Sector 110 target of A is "switched off" (no fetch, no score) while cfg_s110$s110_score is FALSE; switched off is not a
# result. With the switch on, missing data is INDETERMINATE with its reason, never FAIL. Pure functions: settings come in as
# arguments (cfg = cfg_forecast unless named otherwise), never CONFIG. Times are BTJD (days).

# ---- small shapes -------------------------------------------------------------------------------------------------------------

s110_status <- function(status, reason) list(status = status, reason = reason)

s110_empty_obs <- function() {
  tibble::tibble(example = character(), star = numeric(), signal = character(), kind = character(), sector = integer(),
                 t_obs = numeric(), sigma_obs = numeric(), status = character(), cycle = integer())
}

s110_empty_scores <- function() {
  tibble::tibble(example = character(), source = character(), kind = character(), sector = integer(), cycle = integer(),
                 cdf_at_obs = numeric(), log_score = numeric(), abs_error = numeric(), inside_68 = logical(), inside_95 = logical(),
                 outcome = character(), reason = character(), post_hoc = logical())
}

# One INDETERMINATE score row of ours at the sector epoch, with its reason (the shape forecast_backtest() uses).
s110_indeterminate_row <- function(example, sector, why) {
  tibble::tibble(example = example, source = "ours", kind = "epoch", sector = as.integer(sector), cycle = NA_integer_,
                 cdf_at_obs = NA_real_, log_score = NA_real_, abs_error = NA_real_, inside_68 = NA, inside_95 = NA,
                 outcome = "INDETERMINATE", reason = why, post_hoc = FALSE)
}

# ---- fetch and time (switched off until s110_score is TRUE) ----------------------------------------------------------------

# The QLP Sector 110 light curve of the star by the existing fetch path (fetch_reduce_sector(), only the sector set), or "off"
# with no fetch while the switch is FALSE. Returns list(status = "off" | "fetched", reason, item).
s110_fetch <- function(tic, cfg_s110, cfg_fetch, cfg, fetch_fn = fetch_reduce_sector) {
  if (!isTRUE(cfg_s110$s110_score)) {
    return(c(s110_status("off", "switched off: s110_score is FALSE (plan 0037, wait rule)"), list(item = NULL)))
  }
  c(s110_status("fetched", NA_character_), list(item = fetch_fn(tic, as.integer(cfg$forecast_s110_sector), cfg_fetch)))
}

# Time one fetched sector with plan 0024's per-transit timing (real variant) and plan 0025's sector epoch (forecast_sector_epoch()
# on a list holding this sector only), seeded at `claimed_period`, settings unchanged. The segment minimum is scaled to the cadence
# of `ref_item` (the searched sector's fetch result), as timing_prepare_all() does. The spectrum is not kept. A light curve the
# preparation refuses is "no_data" with the preparation's message. Returns list(status = "timed" | "no_data", reason, times, epoch,
# seed, exptime_s, n_binned).
s110_time_item <- function(item, ref_item, claimed_period, tol, sector, cfg_search, cfg_timing, cfg_epoch) {
  ref <- stats::median(diff(ref_item$cadences$time)) * 86400
  p <- tryCatch(timing_prepare_sector(item, sector, cfg_search, ref), error = function(e) e)
  if (inherits(p, "error")) {
    return(s110_status("no_data", paste("no Sector 110 data: the light curve could not be prepared:", conditionMessage(p))))
  }
  seed <- timing_seed(p, claimed_period, tol)
  v <- timing_variant(list(p), list(seed), "real", cfg_timing)
  times <- timing_tag(timing_sector_times(v$lcs[[1L]], v$seeds[[1L]], cfg_timing, variant_index = 1L, sector_index = 1L), "real")
  epoch <- forecast_sector_epoch(list(p), claimed_period, tol, sector, cfg_timing, cfg_epoch)
  c(s110_status("timed", NA_character_),
    list(times = times, epoch = epoch, seed = tibble::as_tibble(seed), exptime_s = p$exptime_s, n_binned = length(p$time)))
}

# s110_fetch()'s result timed (signal A, `claimed_period`), or passed through as "off", or "no_data" when the fetch did not give
# cadences (its status and message are the reason).
s110_time <- function(lc, ref_item, claimed_period, tol, sector, cfg_search, cfg_timing, cfg_epoch) {
  if (identical(lc$status, "off")) {
    return(s110_status("off", lc$reason))
  }
  m <- lc$item$manifest
  if (!identical(m$status, "ok")) {
    return(s110_status("no_data", sprintf("no Sector 110 data: the fetch gave %s (%s)", m$status, m$message)))
  }
  s110_time_item(lc$item, ref_item, claimed_period, tol, sector, cfg_search, cfg_timing, cfg_epoch)
}

# ---- observations ---------------------------------------------------------------------------------------------------------------

# Per-cycle observations from a measured times table and the sector epoch (s110_time()'s result), by
# forecast_backtest_observations()'s rule unchanged: timed transits and the epoch (an epoch that did not stack stays, with no time
# and its status). Cycles are round((t_obs - t0) / P) of `eph` (the fit `all`, forecast_fit_all). `example` labels the rows (the
# frozen forecast's example). "off" and "no_data" pass through with no rows. Returns list(status, reason, obs).
s110_observations <- function(timed, eph, tic, signal, cfg, example) {
  if (!identical(timed$status, "timed")) {
    return(c(s110_status(timed$status, timed$reason), list(obs = s110_empty_obs())))
  }
  obs <- forecast_backtest_observations(timed$times, timed$epoch, eph, as.integer(cfg$forecast_s110_sector), tic, signal, cfg)
  obs$example <- rep(example, nrow(obs))
  c(s110_status("observed", NA_character_), list(obs = obs))
}

# ---- the sources of record --------------------------------------------------------------------------------------------------

# Fill the bounds of rows that have none from their single component (forecast_interval_row()); the median is kept. A row with
# bounds, or without exactly one component, is left as it is. Adds `bounds_filled`.
s110_prereg_fill_bounds <- function(fc, comps, cfg) {
  fc$bounds_filled <- rep(FALSE, nrow(fc))
  bounds <- c("lo68", "hi68", "lo95", "hi95")
  for (i in seq_len(nrow(fc))) {
    if (!all(is.na(unlist(fc[i, bounds])))) {
      next
    }
    cm <- comps[comps$source == fc$source[i] & comps$cycle == fc$cycle[i], , drop = FALSE]
    if (nrow(cm) != 1L) {
      next
    }
    iv <- forecast_interval_row(cm, cfg)
    fc[i, bounds] <- iv[, bounds]
    fc$bounds_filled[i] <- TRUE
  }
  fc
}

# The forecasts and components of every source of record: the amended frozen file (ours, ours_naive, prereg), the exofop frozen
# file, and each prereg row's stated-sigma component (forecast_prereg_components(), the record's parsed epochs `unc`), with the
# prereg bounds filled. `amended` and `exofop` are forecast_read_frozen() results. Returns list(forecasts, components).
s110_sources <- function(amended, exofop, unc, cfg) {
  fc <- dplyr::bind_rows(amended$forecasts, exofop$forecasts)
  pc <- forecast_prereg_components(fc, unc, cfg)
  cols <- c("source", "cycle", "alias", "weight", "mean", "sd")
  comps <- dplyr::bind_rows(amended$components[, cols], exofop$components[, cols], pc[, cols])
  list(forecasts = s110_prereg_fill_bounds(fc, comps, cfg), components = comps)
}

# ---- scores -------------------------------------------------------------------------------------------------------------------

# Score every observation with a time against every source's forecast of its cycle (forecast_score_all(), unchanged; only ours at
# the epoch carries the outcome, and the too-wide rule compares with `period_d`). An epoch with no time, or with no forecast of ours
# for its cycle, gives ours INDETERMINATE with the reason; "no_data" gives one such row; "off" gives none.
# Returns list(status = "off" | "no_data" | "scored", reason, scores).
s110_score <- function(src, observed, period_d, cfg) {
  example <- src$forecasts$example[1]
  sector <- as.integer(cfg$forecast_s110_sector)
  if (identical(observed$status, "off")) {
    return(c(s110_status("off", observed$reason), list(scores = s110_empty_scores())))
  }
  if (!identical(observed$status, "observed")) {
    return(c(s110_status("no_data", observed$reason), list(scores = s110_indeterminate_row(example, sector, observed$reason))))
  }
  obs <- observed$obs
  have <- is.finite(obs$t_obs)
  scores <- if (any(have)) forecast_score_all(src$forecasts, src$components, obs[have, , drop = FALSE], cfg, period_d) else s110_empty_scores()
  ep <- obs[obs$kind == "epoch", , drop = FALSE]
  extra <- list()
  for (i in seq_len(nrow(ep))) {
    if (!is.finite(ep$t_obs[i])) {
      extra[[length(extra) + 1L]] <- s110_indeterminate_row(example, sector, paste("Sector 110 has no sector epoch:", ep$status[i]))
    } else if (!any(src$forecasts$source == "ours" & src$forecasts$cycle == ep$cycle[i])) {
      extra[[length(extra) + 1L]] <- s110_indeterminate_row(example, sector,
                                                             sprintf("the sector epoch's cycle %d has no forecast of ours", ep$cycle[i]))
    }
  }
  c(s110_status("scored", NA_character_), list(scores = dplyr::bind_rows(scores, extra)))
}

# The epoch's scores again with sigma_obs multiplied by 1 and by the scatter scale s of the frozen ours forecast of the epoch's
# cycle (scale_s of the amended file): reported, unjudged, never an outcome. Empty when there is no epoch with a time.
s110_sensitivity <- function(src, observed, period_d, cfg) {
  empty <- dplyr::bind_cols(s110_empty_scores(), tibble::tibble(sigma_obs_factor = numeric(), label = character()))
  if (!identical(observed$status, "observed")) {
    return(empty)
  }
  ep <- observed$obs[observed$obs$kind == "epoch" & is.finite(observed$obs$t_obs), , drop = FALSE]
  if (nrow(ep) == 0L) {
    return(empty)
  }
  s <- src$forecasts$scale_s[src$forecasts$source == "ours" & src$forecasts$cycle == ep$cycle[1]]
  factors <- unique(c(1, s[is.finite(s)]))
  rows <- lapply(factors, function(f) {
    o <- ep[1, , drop = FALSE]
    o$sigma_obs <- o$sigma_obs * f
    sc <- forecast_score_all(src$forecasts, src$components, o, cfg, period_d)
    sc$outcome <- rep(NA_character_, nrow(sc))
    sc$reason <- rep(NA_character_, nrow(sc))
    sc$sigma_obs_factor <- rep(f, nrow(sc))
    sc$label <- rep("unjudged", nrow(sc))
    sc
  })
  dplyr::bind_rows(empty, rows)
}

# ---- the alias reweight ---------------------------------------------------------------------------------------------------------

# The weights of our frozen aliases updated by the sector epoch: w_i' proportional to w_i N(t_obs; mu_i, sqrt(sd_i^2 +
# sigma_obs^2)), on the frozen ours components of the epoch's cycle (computed in logs, so a far alias does not underflow). Labels:
# alias 1 "ours"; the alias nearest the pre-registered time of that cycle "theirs" ("ours and theirs" when it is alias 1); every
# other "another". Returns list(status = "ok" | "INDETERMINATE" | "off", reason, table, top_alias, top_label).
s110_reweight <- function(src, observed, cfg) {
  no <- function(status, why) {
    c(s110_status(status, why), list(table = tibble::tibble(), top_alias = NA_integer_, top_label = NA_character_))
  }
  if (identical(observed$status, "off")) {
    return(no("off", observed$reason))
  }
  if (!identical(observed$status, "observed")) {
    return(no("INDETERMINATE", observed$reason))
  }
  ep <- observed$obs[observed$obs$kind == "epoch", , drop = FALSE]
  if (nrow(ep) == 0L || !is.finite(ep$t_obs[1]) || !is.finite(ep$sigma_obs[1])) {
    return(no("INDETERMINATE", "Sector 110 has no sector epoch with a time"))
  }
  cy <- ep$cycle[1]
  cm <- src$components[src$components$source == "ours" & src$components$cycle == cy, , drop = FALSE]
  if (nrow(cm) == 0L) {
    return(no("INDETERMINATE", sprintf("the sector epoch's cycle %d has no frozen component of ours", cy)))
  }
  cm <- cm[order(cm$alias), , drop = FALSE]
  lw <- log(cm$weight) + stats::dnorm(ep$t_obs[1], cm$mean, sqrt(cm$sd^2 + ep$sigma_obs[1]^2), log = TRUE)
  post <- exp(lw - max(lw))
  post <- post / sum(post)
  pt <- src$forecasts$median[src$forecasts$source == "prereg" & src$forecasts$cycle == cy]
  dist <- if (length(pt) == 1L && is.finite(pt)) abs(cm$mean - pt) * 24 * 60 else rep(NA_real_, nrow(cm))
  theirs <- if (all(is.na(dist))) NA_integer_ else cm$alias[which.min(dist)]
  label <- ifelse(cm$alias == 1L, "ours", "another")
  label[cm$alias %in% theirs] <- if (identical(theirs, 1L)) "ours and theirs" else "theirs"
  tab <- tibble::tibble(cycle = as.integer(cy), alias = as.integer(cm$alias), weight_prior = cm$weight, mean = cm$mean, sd = cm$sd,
                        weight_posterior = post, label = label, dist_prereg_min = dist)
  top <- which.max(post)
  c(s110_status("ok", NA_character_), list(table = tab, top_alias = tab$alias[top], top_label = tab$label[top]))
}

# ---- the pre-registered record's four-outcome rule (quoted in plan 0037) ------------------------------------------------------

# Section 4.4: the timing is consistent if |dt| <= k sqrt(sigma_pred^2 + sigma_meas^2) (all in the same unit). NA when any input
# is NA.
s110_prereg_timing_consistent <- function(dt, sigma_pred, sigma_meas, cfg_s110) {
  if (anyNA(c(dt, sigma_pred, sigma_meas))) {
    return(NA)
  }
  abs(dt) <= cfg_s110$s110_prereg_timing_k * sqrt(sigma_pred^2 + sigma_meas^2)
}

# Table 4, applied to the record's own quantities `q` (a list: d, d_det, d_lo, d_hi, timing_consistent, S, n, usable_cadences,
# flux_column_ok, pool_windows). A cross-check of the outcome the record's frozen code posts, never a recomputation of d.
# Returns list(outcome, reason).
s110_prereg_outcome <- function(q, cfg_s110) {
  o4 <- function(why) list(outcome = "O4 insufficient", reason = why)
  if (!isTRUE(q$usable_cadences >= cfg_s110$s110_prereg_min_cadences)) {
    return(o4(sprintf("fewer than %d usable cadences", cfg_s110$s110_prereg_min_cadences)))
  }
  if (!isTRUE(q$flux_column_ok)) {
    return(o4("no registered QLP flux column"))
  }
  if (!isTRUE(q$n > 0)) {
    return(o4("n = 0"))
  }
  if (!isTRUE(q$pool_windows >= cfg_s110$s110_prereg_min_pool_windows)) {
    return(o4(sprintf("a noise pool of fewer than %d windows", cfg_s110$s110_prereg_min_pool_windows)))
  }
  if (anyNA(c(q$d, q$d_det, q$d_lo, q$d_hi))) {
    return(o4("a depth quantity is missing"))
  }
  if (q$d > q$d_det) {
    failed <- c(if (q$d < q$d_lo) "d < d_lo", if (q$d > q$d_hi) "d > d_hi",
                if (isFALSE(q$timing_consistent)) "the timing is inconsistent")
    if (length(failed) > 0L) {
      return(list(outcome = "O2 inconsistent", reason = paste(failed, collapse = "; ")))
    }
    if (isTRUE(q$timing_consistent)) {
      return(list(outcome = "O1 recovered", reason = "d > d_det, d_lo <= d <= d_hi, and the timing is consistent"))
    }
    return(o4("d > d_det and inside the band, but the timing is not known"))
  }
  if (q$d < q$d_lo && isTRUE(q$S >= cfg_s110$s110_prereg_min_sensitivity)) {
    return(list(outcome = "O3 excluded", reason = sprintf("d <= d_det, d < d_lo, and S >= %g", cfg_s110$s110_prereg_min_sensitivity)))
  }
  o4(if (q$d >= q$d_lo) "d <= d_det and d >= d_lo" else sprintf("d <= d_det and S < %g", cfg_s110$s110_prereg_min_sensitivity))
}

# ---- signal B, post hoc, after plan 0032 step 3 ------------------------------------------------------------------------------

# Refuses unless the switch is TRUE and plan 0032 step 3's result file exists (the order of plan 0037). Returns TRUE.
s110_b_posthoc_check <- function(cfg_s110, result_csv) {
  if (!isTRUE(cfg_s110$s110_b_posthoc_score)) {
    cli::cli_abort(c("x" = "The post hoc B scoring is switched off: {.field s110_b_posthoc_score} is not TRUE.",
                     "i" = "It runs only after plan 0032 step 3 (plans/0037-s110-scoring.md)."))
  }
  if (!file.exists(result_csv)) {
    cli::cli_abort(c("x" = "Plan 0032 step 3 has no result file {.path {result_csv}}; the post hoc B scoring waits for it.",
                     "i" = "plans/0037-s110-scoring.md, 'Signal B: the post hoc rows, after plan 0032'."))
  }
  TRUE
}

# B's Sector 110 light curve as step 3 fetched it (`lc_item`, b110_b_lc), A's catalogue mask on the raw cadences (b110_mask_a()),
# then the timing of s110_time_item() seeded at B's catalogue period. `ok` is s110_b_posthoc_check()'s value.
s110_bph_time <- function(ok, lc_item, ex, ref_item, tol, cfg_search, cfg_timing, cfg_epoch, cfg_signal_b, cfg) {
  if (!isTRUE(ok)) {
    cli::cli_abort(c("x" = "The post hoc B timing needs the check of s110_b_posthoc_check() to have passed."))
  }
  if (is.null(lc_item$manifest) || !identical(lc_item$manifest$status, "ok")) {
    return(s110_status("no_data", sprintf("no Sector 110 data for B: the fetch gave %s", lc_item$manifest$status)))
  }
  keep <- b110_mask_a(lc_item$cadences$time, ex, cfg_signal_b)
  lc_item$cadences <- lc_item$cadences[keep, , drop = FALSE]
  s110_time_item(lc_item, ref_item, b110_named_period(ex), tol, as.integer(cfg$forecast_s110_sector), cfg_search, cfg_timing,
                 cfg_epoch)
}

# Score the post hoc B forecast (b_posthoc_read_frozen()'s result `ph`) against B's Sector 110 times: each observation gets the
# plan 0036 transit number (b_posthoc_transits(): the nearest reference time within the share of B's period), every source of that
# transit is scored by forecast_score_all() (post_hoc TRUE), and every row has the example and the label of the post hoc forecast.
# Observations matched to no transit are returned in `unmatched`. Returns list(status, reason, scores, unmatched).
s110_bph_score <- function(timed, ph, cfg, cfg_b, cfg_p) {
  empty <- dplyr::bind_cols(s110_empty_scores(), tibble::tibble(transit = integer(), label = character()))
  if (!identical(timed$status, "timed")) {
    return(c(s110_status(timed$status, timed$reason), list(scores = empty, unmatched = s110_empty_obs())))
  }
  obs <- forecast_backtest_observations(timed$times, timed$epoch, list(ok = FALSE), as.integer(cfg$forecast_s110_sector),
                                        ph$forecasts$star[1], cfg_b$signal_b_signal, cfg)
  obs <- obs[is.finite(obs$t_obs), , drop = FALSE]
  part <- function(s) list(ok = any(ph$forecasts$source == s), forecasts = ph$forecasts[ph$forecasts$source == s, , drop = FALSE])
  parts <- list(exofop = part("exofop"), prereg = part("prereg"), ours = part("ours"))
  obs$cycle <- b_posthoc_transits(data.frame(source = rep("observed", nrow(obs)), median_btjd = obs$t_obs), parts, cfg_b, cfg_p)
  obs$example <- rep(cfg_p$b_posthoc_example, nrow(obs))
  fc <- ph$forecasts
  fc$cycle <- fc$transit
  cm <- ph$components
  cm$cycle <- cm$transit
  matched <- obs[!is.na(obs$cycle), , drop = FALSE]
  sc <- if (nrow(matched) > 0L) forecast_score_all(fc, cm, matched, cfg, period_d = cfg_b$signal_b_period_d, post_hoc = TRUE) else s110_empty_scores()
  sc$example <- rep(cfg_p$b_posthoc_example, nrow(sc))
  sc$transit <- sc$cycle
  sc$label <- rep(cfg_p$b_posthoc_label, nrow(sc))
  c(s110_status("scored", NA_character_), list(scores = dplyr::bind_rows(empty, sc), unmatched = obs[is.na(obs$cycle), , drop = FALSE]))
}

# ---- outputs ------------------------------------------------------------------------------------------------------------------

# The tables of forecast_tables() (after b_posthoc_add_tables()) with the Sector 110 observations and scores added; unchanged while
# switched off. forecast_tables() itself is not touched. Stops when the database tables have a column these rows lack.
s110_add_tables <- function(tables, scored, observed, cfg) {
  if (identical(scored$status, "off")) {
    return(tables)
  }
  obs <- if (nrow(observed$obs) > 0L) observed$obs else s110_empty_obs()
  new_o <- obs[, c("example", "star", "signal", "kind", "sector", "cycle", "t_obs", "sigma_obs", "status")]
  new_o$t_obs_utc <- forecast_utc_text(new_o$t_obs, cfg)
  sc <- scored$scores
  sc$cdf_at_obs_lo <- rep(cfg$forecast_cdf_at_obs_lo, nrow(sc))
  sc$cdf_at_obs_hi <- rep(cfg$forecast_cdf_at_obs_hi, nrow(sc))
  gone <- c(setdiff(names(tables$observations), names(new_o)), setdiff(names(tables$scores), names(sc)))
  if (length(gone) > 0L) {
    cli::cli_abort(c("x" = "The database tables have column{?s} {gone} that the Sector 110 rows do not.",
                     "i" = "s110_add_tables() must be updated with forecast_tables()."))
  }
  tables$observations <- dplyr::bind_rows(tables$observations, new_o[, names(tables$observations)])
  tables$scores <- dplyr::bind_rows(tables$scores, sc[, names(tables$scores)])
  tables
}

# Write plans/<s110_stem>_{observations,scores,reweight,sensitivity}.csv when switched on; nothing (no file) while off. `x`:
# list(scored, observed, reweight, sensitivity). Returns the paths written (a file target).
s110_write_tables <- function(x, plans_dir, cfg_s110) {
  if (identical(x$scored$status, "off")) {
    return(character(0))
  }
  path <- function(part) file.path(plans_dir, paste0(cfg_s110$s110_stem, "_", part, ".csv"))
  rw <- x$reweight
  rw_tab <- if (identical(rw$status, "ok")) rw$table else tibble::tibble(status = rw$status, reason = rw$reason)
  if (identical(rw$status, "ok")) {
    rw_tab$status <- rep("ok", nrow(rw_tab))
    rw_tab$top <- rw_tab$alias == rw$top_alias
  }
  c(ev_csv(x$observed$obs, path("observations")), ev_csv(x$scored$scores, path("scores")), ev_csv(rw_tab, path("reweight")),
    ev_csv(x$sensitivity, path("sensitivity")))
}

# Write plans/<s110_bph_stem>_scores.csv (every row labelled post hoc). Returns the path.
s110_bph_write <- function(scored, plans_dir, cfg_s110) {
  ev_csv(scored$scores, file.path(plans_dir, paste0(cfg_s110$s110_bph_stem, "_scores.csv")))
}
