# A post hoc Sector 110 forecast of signal B (plans/0036-b-forecast-posthoc.md; GitHub #21). Written from scratch for this
# pipeline. Plan 0026's detection gate for B failed, so the outcome of record is "no B forecast" and that is never edited; this is
# a forecast made after that, labelled "post hoc" in its file name, on every row of its frozen file, in the database and in every
# outcome table. It freezes three sources together: ours (plan 0026's "Signal B" steps 1, 2 and 4 with the gate's verdict
# ignored and recorded), the pre-registered record's B times with their stated sigma (plan 0028) and ExoFOP's TOI ephemeris
# (plan 0027). It calls the protected stages (signal_b_forecast(), forecast_forward(), forecast_freeze(), forecast_tables(),
# exofop_forward(), b110_exofop_read()) unchanged and edits none of them. Pure functions: the settings come in as `cfg` (cfg_forecast),
# `cfg_b` (cfg_signal_b) and `cfg_p` (cfg_b_posthoc), never CONFIG. Times are BTJD (days). No network, no Sector 110 data.
#
# A "part" is one source's forecast: list(ok, reason, forecasts, components), shaped like forecast_forward()'s. ok FALSE with the
# reason is INDETERMINATE: that source is recorded with its reason, never silently dropped.

b_posthoc_none <- function(reason) {
  list(ok = FALSE, reason = reason, forecasts = tibble::tibble(), components = tibble::tibble())
}

# One-component-per-time part from components with columns source, cycle, alias, weight, mean, sd: the forecast rows are the
# intervals of each (source, cycle) mixture, as forecast_forward() has them (scale_s NA, n_alias the components).
b_posthoc_part <- function(comps, tic, signal, cfg) {
  keys <- unique(comps[, c("source", "cycle")])
  rows <- lapply(seq_len(nrow(keys)), function(i) {
    cm <- comps[comps$source == keys$source[i] & comps$cycle == keys$cycle[i], , drop = FALSE]
    dplyr::bind_cols(
      tibble::tibble(star = tic, signal = signal, sector = as.integer(cfg$forecast_s110_sector), source = keys$source[i],
                     cycle = keys$cycle[i]),
      forecast_interval_row(cm, cfg), tibble::tibble(scale_s = NA_real_, n_alias = nrow(cm)))
  })
  list(ok = TRUE, reason = NA_character_, forecasts = dplyr::bind_rows(rows), components = comps)
}

# ---- the pre-registered record's B times ---------------------------------------------------------------------------------------

# The B times of the record (plans/prereg_uncertainty_epochs.csv, parsed from the record by parse_prereg_uncertainty()) inside the
# sector window, each one component: weight 1, mean their time, sd their stated sigma, used as given (plan 0026, note of
# 2026-11-11 item 1). cycle is the record's own epoch number. INDETERMINATE (with the reason) when the file or a column is missing,
# no B time is in the window, or a time has no finite positive sigma.
b_posthoc_prereg_forward <- function(csv, tic, cfg, cfg_b) {
  if (!file.exists(csv)) {
    return(b_posthoc_none(sprintf("the file %s is missing", csv)))
  }
  x <- utils::read.csv(csv, stringsAsFactors = FALSE)
  need <- c("signal", "epoch", "tc_btjd", "sigma_d")
  if (!all(need %in% names(x))) {
    return(b_posthoc_none(sprintf("%s lacks the column(s) %s", csv, paste(setdiff(need, names(x)), collapse = ", "))))
  }
  start <- forecast_utc_to_btjd(cfg$forecast_s110_start_utc, cfg)
  end <- forecast_utc_to_btjd(cfg$forecast_s110_end_utc, cfg)
  e <- x[x$signal == cfg_b$signal_b_signal & is.finite(x$tc_btjd) & x$tc_btjd >= start & x$tc_btjd <= end, , drop = FALSE]
  if (nrow(e) == 0L) {
    return(b_posthoc_none("no time of signal B in the pre-registered record falls in the sector window"))
  }
  if (any(!is.finite(e$sigma_d) | e$sigma_d <= 0)) {
    return(b_posthoc_none("a B time of the pre-registered record has no finite positive stated sigma"))
  }
  comps <- tibble::tibble(source = "prereg", cycle = as.integer(e$epoch), alias = 1L, weight = 1, mean = e$tc_btjd, sd = e$sigma_d)
  b_posthoc_part(comps, tic, cfg_b$signal_b_signal, cfg)
}

# ---- ExoFOP's TOI ephemeris ----------------------------------------------------------------------------------------------------

# ExoFOP's B ephemeris (the row `cfg_x$b110_exofop_id_b` of plans/exofop_rows.csv) as plan 0027 forecast A: one unscaled component
# per transit in the window, mean t0 + n P, sd sqrt(t0_err^2 + n^2 P_err^2), by exofop_forward(). Its own cycle number n is the
# label (the ephemeris of ours may not exist). INDETERMINATE (with the reason) when the file or the row is unusable.
b_posthoc_exofop_forward <- function(csv, tic, cfg_x, cfg, cfg_b) {
  if (!file.exists(csv)) {
    return(b_posthoc_none(sprintf("the file %s is missing", csv)))
  }
  ex <- tryCatch(b110_exofop_read(csv, cfg_x), error = function(e) conditionMessage(e))
  if (is.character(ex)) {
    return(b_posthoc_none(ex))
  }
  chosen <- tibble::tibble(period_d = ex$b$period_d, epoch_btjd = ex$b$epoch_btjd, period_err_d = ex$b$period_err_d,
                           epoch_err_d = ex$b$epoch_err_d)
  fwd <- exofop_forward(chosen, list(ok = FALSE), tic, cfg_b$signal_b_signal, cfg)
  if (!isTRUE(fwd$ok)) {
    return(b_posthoc_none(fwd$reason))
  }
  n <- as.integer(round((fwd$forecasts$median - chosen$epoch_btjd) / chosen$period_d))
  fwd$forecasts$cycle <- n
  fwd$components$cycle <- n                 # one component per forecast row, in the same order
  list(ok = TRUE, reason = NA_character_, forecasts = fwd$forecasts, components = fwd$components)
}

# ---- ours -------------------------------------------------------------------------------------------------------------------------

# Our post hoc forecast of B: signal_b_forecast() (plan 0024's timing, plan 0025's sector epoch, plan 0026's mixture, all
# unchanged) handed the search with its failed gate's verdict set aside. The gate itself stays failed in `search`, and is recorded
# beside the outcome. INDETERMINATE (with the reason) when B cannot be timed in enough sectors, there is no ephemeris or alias,
# no transit falls in the window, or the computation stops (the message is the reason).
b_posthoc_ours <- function(search, tic, claimed_period_b, tol, cfg_timing, cfg_epoch, cfg, cfg_b) {
  forced <- search
  forced$outcome <- "B forecast"
  res <- tryCatch(
    signal_b_forecast(forced, tic, claimed_period_b, tol, cfg_timing, cfg_epoch, cfg, cfg_b),
    error = function(e) list(outcome = "stopped", reason = paste("the computation stopped:", conditionMessage(e)), fwd = NULL)
  )
  if (!identical(res$outcome, "frozen forecast")) {
    # signal_b_forecast() words its reasons for a passed gate ("the gate passed but ..."); here the gate failed and was set aside
    why <- sub("^the gate passed but ", "", res$reason)
    return(b_posthoc_none(paste0("post hoc, with the failed gate's verdict set aside: ", why)))
  }
  list(ok = TRUE, reason = res$reason, forecasts = res$fwd$forecasts, components = res$fwd$components)
}

# ---- the table that is frozen --------------------------------------------------------------------------------------------------

# The transit number of each forecast row: the rank, in time, of the reference ephemeris' transits in the window (ExoFOP's when it
# exists, else the record's, else ours), and each row takes the number of the nearest reference time when it is closer than
# cfg_p$b_posthoc_match_period_share of B's period; NA when it is not (reported, never forced). `rows`: a data frame with `source`
# and `median_btjd`; `parts`: the sources' parts. Returns an integer vector, one per row of `rows`.
b_posthoc_transits <- function(rows, parts, cfg_b, cfg_p) {
  ref_src <- Find(function(s) isTRUE(parts[[s]]$ok), c("exofop", "prereg", "ours"))
  if (is.null(ref_src) || nrow(rows) == 0L) {
    return(rep(NA_integer_, nrow(rows)))
  }
  ref <- sort(parts[[ref_src]]$forecasts$median[parts[[ref_src]]$forecasts$source == ref_src])
  limit <- cfg_p$b_posthoc_match_period_share * cfg_b$signal_b_period_d
  vapply(rows$median_btjd, function(m) {
    d <- abs(m - ref)
    j <- which.min(d)
    if (length(j) == 1L && d[j] < limit) as.integer(j) else NA_integer_
  }, integer(1))
}

# The one table that is frozen: the forecast and component rows of every source that has one (forecast_frozen_table()'s columns and
# order), then one status row per source (row_type "status": its outcome FROZEN or INDETERMINATE, and the reason). Added columns:
# transit, label (cfg_p$b_posthoc_label, on every row) and outcome and reason (status rows only). `parts`: list(ours, prereg, exofop).
b_posthoc_frozen_table <- function(parts, tic, signal, cfg, cfg_b, cfg_p) {
  base_cols <- c("row_type", "star", "signal", "source", "sector", "cycle", "alias", "weight", "mean_btjd", "sd_d", "median_btjd",
                 "lo68_btjd", "hi68_btjd", "lo95_btjd", "hi95_btjd", "scale_s", "n_alias")
  ok <- unname(vapply(parts, function(p) isTRUE(p$ok), logical(1)))
  tabs <- lapply(parts[ok], function(p) forecast_frozen_table(p, tic, signal, cfg))
  data <- if (length(tabs) > 0L) dplyr::bind_rows(tabs) else forecast_frozen_table(
    list(forecasts = tibble::tibble(star = numeric(), signal = character(), source = character(), sector = integer(), cycle = integer(),
                                    median = numeric(), lo68 = numeric(), hi68 = numeric(), lo95 = numeric(), hi95 = numeric(),
                                    scale_s = numeric(), n_alias = integer()),
         components = tibble::tibble(source = character(), cycle = integer(), alias = integer(), weight = numeric(), mean = numeric(),
                                     sd = numeric())), tic, signal, cfg)
  fc <- data[data$row_type == "forecast", , drop = FALSE]
  tr <- b_posthoc_transits(fc, parts, cfg_b, cfg_p)
  data$transit <- NA_integer_
  data$transit[data$row_type == "forecast"] <- tr
  key <- function(d) paste(d$source, d$cycle, sep = "|")
  comp <- data$row_type == "component"
  data$transit[comp] <- tr[match(key(data[comp, , drop = FALSE]), key(fc))]
  data$outcome <- NA_character_
  data$reason <- NA_character_
  status <- tibble::tibble(row_type = "status", star = tic, signal = signal, source = names(parts),
                           sector = as.integer(cfg$forecast_s110_sector), cycle = NA_integer_, alias = NA_integer_,
                           weight = NA_real_, mean_btjd = NA_real_, sd_d = NA_real_, median_btjd = NA_real_, lo68_btjd = NA_real_,
                           hi68_btjd = NA_real_, lo95_btjd = NA_real_, hi95_btjd = NA_real_, scale_s = NA_real_, n_alias = NA_integer_,
                           transit = NA_integer_, outcome = ifelse(ok, "FROZEN", "INDETERMINATE"),
                           reason = ifelse(ok, NA_character_, vapply(parts, function(p) as.character(p$reason), character(1))))
  out <- dplyr::bind_rows(data, status)
  out$label <- cfg_p$b_posthoc_label
  out <- out[order(match(out$row_type, c("forecast", "component", "status")), out$source, out$cycle, out$alias), , drop = FALSE]
  out[, c(base_cols, "transit", "label", "outcome", "reason")]
}

# ---- freezing ---------------------------------------------------------------------------------------------------------------------

# Freeze, or check, the post hoc file through forecast_freeze() unchanged (write once; refused after the deadline and refused
# unless `s110_cached` is FALSE; a present file's hash must match). The one difference: with no forecast row of any source and no
# file there is nothing to freeze, which is status "none", not an error. `s110_cached` is lazy and defaults to NA (refuse): the
# pipeline passes forecast_s110_cached(...), never a typed FALSE. Returns forecast_freeze()'s list or list(status = "none", ...).
b_posthoc_freeze <- function(table, csv, sha_path, cfg, today = Sys.Date(), s110_cached = NA) {
  if (!file.exists(csv) && !any(table$row_type == "forecast")) {
    return(list(status = "none", sha256 = NA_character_, files = character(),
                drift = tibble::tibble(key = character(), column = character(), frozen = numeric(), recomputed = numeric(),
                                       note = character())))
  }
  forecast_freeze(table, csv, sha_path, cfg, today, s110_cached)
}

# The frozen file read back (the record): forecasts and components in forecast_unfreeze()'s shape, the example relabelled to the post
# hoc one, with `transit` and `label` on both, the status rows (source, outcome, reason, label) and the file's hash.
b_posthoc_read_frozen <- function(csv, sha_path, cfg_p) {
  frozen <- utils::read.csv(csv, stringsAsFactors = FALSE)
  out <- forecast_unfreeze(frozen)
  f <- frozen[frozen$row_type == "forecast", , drop = FALSE]
  out$forecasts$example <- rep(cfg_p$b_posthoc_example, nrow(out$forecasts))
  out$forecasts$transit <- as.integer(f$transit)
  out$forecasts$label <- as.character(f$label)
  key <- function(source, cycle) paste(source, cycle, sep = "|")
  out$components$transit <- out$forecasts$transit[match(key(out$components$source, out$components$cycle), key(out$forecasts$source, out$forecasts$cycle))]
  out$components$label <- rep(cfg_p$b_posthoc_label, nrow(out$components))
  st <- frozen[frozen$row_type == "status", , drop = FALSE]
  out$status <- tibble::tibble(source = st$source, outcome = st$outcome, reason = ifelse(is.na(st$reason) | st$reason == "", NA_character_, st$reason),
                               label = as.character(st$label))
  out$sha256 <- forecast_read_hash(sha_path)
  out
}

# ---- the database -----------------------------------------------------------------------------------------------------------------

# The tables of forecast_tables() with the post hoc forecast added (forecast_tables() itself is not touched): its forecast rows and
# components under the example cfg_p$b_posthoc_example, `record_status` the label and `note` the post hoc note on every row, each
# row with the file's hash; and, for a source INDETERMINATE, one score row (outcome INDETERMINATE, its reason, post_hoc TRUE). `ph`
# is b_posthoc_read_frozen()'s result, or list() when nothing was frozen (the tables come back unchanged).
b_posthoc_add_tables <- function(tables, ph, cfg, cfg_p) {
  if (length(ph) == 0L) {
    return(tables)
  }
  fw <- ph$forecasts
  new_f <- tibble::tibble(example = fw$example, star = fw$star, signal = fw$signal, source = fw$source, sector = fw$sector,
                          cycle = fw$cycle, median = fw$median, lo68 = fw$lo68, hi68 = fw$hi68, lo95 = fw$lo95, hi95 = fw$hi95,
                          scale_s = fw$scale_s, n_alias = fw$n_alias, frozen_sha256 = rep(ph$sha256, nrow(fw)),
                          record_status = rep(cfg_p$b_posthoc_label, nrow(fw)), note = rep(cfg_p$b_posthoc_note, nrow(fw)),
                          ours_label = rep(NA_character_, nrow(fw)), median_utc = forecast_utc_text(fw$median, cfg),
                          source_label = ifelse(fw$source == "ours_naive", cfg$forecast_naive_label, NA_character_),
                          inner = rep(cfg$forecast_inner, nrow(fw)), outer = rep(cfg$forecast_outer, nrow(fw)))
  cm <- ph$components
  new_c <- tibble::tibble(example = rep(cfg_p$b_posthoc_example, nrow(cm)), source = cm$source, cycle = cm$cycle, alias = cm$alias,
                          weight = cm$weight, mean = cm$mean, sd = cm$sd, mean_utc = forecast_utc_text(cm$mean, cfg),
                          weight_cut = rep(cfg$forecast_weight_cut, nrow(cm)))
  gone <- c(setdiff(names(tables$forecasts), names(new_f)), setdiff(names(tables$forecast_components), names(new_c)))
  if (length(gone) > 0L) {
    cli::cli_abort(c("x" = "The database tables have column{?s} {gone} that the post hoc rows do not.",
                     "i" = "b_posthoc_add_tables() must be updated with forecast_tables()."))
  }
  tables$forecasts <- dplyr::bind_rows(tables$forecasts, new_f[, names(tables$forecasts)])
  tables$forecast_components <- dplyr::bind_rows(tables$forecast_components, new_c[, names(tables$forecast_components)])
  bad <- ph$status[ph$status$outcome %in% "INDETERMINATE", , drop = FALSE]
  if (nrow(bad) > 0L) {
    sc <- tibble::tibble(example = rep(cfg_p$b_posthoc_example, nrow(bad)), source = bad$source, kind = rep("forecast", nrow(bad)),
                         sector = rep(as.integer(cfg$forecast_s110_sector), nrow(bad)), cycle = rep(NA_integer_, nrow(bad)),
                         cdf_at_obs = rep(NA_real_, nrow(bad)), log_score = rep(NA_real_, nrow(bad)), abs_error = rep(NA_real_, nrow(bad)),
                         inside_68 = rep(NA, nrow(bad)), inside_95 = rep(NA, nrow(bad)), outcome = bad$outcome, reason = bad$reason,
                         post_hoc = rep(TRUE, nrow(bad)), cdf_at_obs_lo = rep(cfg$forecast_cdf_at_obs_lo, nrow(bad)),
                         cdf_at_obs_hi = rep(cfg$forecast_cdf_at_obs_hi, nrow(bad)))
    tables$scores <- dplyr::bind_rows(tables$scores, sc)
  }
  tables
}

# ---- the report -------------------------------------------------------------------------------------------------------------------

# The three tables written to plans/signal_b_posthoc_*.csv. outcome: one row per source (FROZEN or INDETERMINATE with its reason,
# how many transits, the failed gate of plan 0026 beside it, the label, how the freeze went and its hash). comparison: per transit and
# source from the FROZEN file (not the recomputation): the median, its UTC reading, the 68% and 95% bounds, the width of the 95%
# interval and the minutes from ExoFOP's median of the same transit. components: every component (alias weight, mean, sd).
# `parts`: this run's sources; `search`: signal_b_search()'s result (its outcome is the gate's); `ph`: b_posthoc_read_frozen()'s result
# or list(); `freeze`: b_posthoc_freeze()'s result.
b_posthoc_report_tables <- function(parts, search, ph, freeze, cfg, cfg_p) {
  ok <- unname(vapply(parts, function(p) isTRUE(p$ok), logical(1)))
  n_tr <- vapply(parts, function(p) if (isTRUE(p$ok)) length(unique(p$forecasts$cycle)) else 0L, integer(1))
  outcome <- tibble::tibble(source = names(parts), outcome = ifelse(ok, "FROZEN", "INDETERMINATE"),
                            reason = ifelse(ok, NA_character_, vapply(parts, function(p) as.character(p$reason), character(1))),
                            n_transits = as.integer(n_tr), gate_outcome = rep(search$outcome, length(parts)),
                            gate_reason = rep(search$reason, length(parts)), label = rep(cfg_p$b_posthoc_label, length(parts)),
                            freeze_status = rep(freeze$status, length(parts)), sha256 = rep(freeze$sha256, length(parts)))
  if (length(ph) == 0L) {
    return(list(outcome = outcome,
                comparison = tibble::tibble(transit = integer(), source = character(), cycle = integer(), median_btjd = numeric(),
                                            median_utc = character(), lo68_btjd = numeric(), hi68_btjd = numeric(), lo95_btjd = numeric(),
                                            hi95_btjd = numeric(), width95_d = numeric(), scale_s = numeric(), n_alias = integer(),
                                            dt_vs_exofop_min = numeric(), label = character()),
                components = tibble::tibble(transit = integer(), source = character(), cycle = integer(), alias = integer(),
                                            weight = numeric(), mean_btjd = numeric(), sd_d = numeric(), mean_utc = character(),
                                            label = character())))
  }
  fw <- ph$forecasts
  ref <- fw[fw$source == "exofop" & !is.na(fw$transit), , drop = FALSE]
  dt <- (fw$median - ref$median[match(fw$transit, ref$transit)]) * 1440
  comparison <- tibble::tibble(transit = fw$transit, source = fw$source, cycle = fw$cycle, median_btjd = fw$median,
                               median_utc = forecast_utc_text(fw$median, cfg), lo68_btjd = fw$lo68, hi68_btjd = fw$hi68,
                               lo95_btjd = fw$lo95, hi95_btjd = fw$hi95, width95_d = fw$hi95 - fw$lo95, scale_s = fw$scale_s,
                               n_alias = fw$n_alias, dt_vs_exofop_min = dt, label = fw$label)
  comparison <- comparison[order(comparison$transit, comparison$source), , drop = FALSE]
  cm <- ph$components
  components <- tibble::tibble(transit = cm$transit, source = cm$source, cycle = cm$cycle, alias = cm$alias, weight = cm$weight,
                               mean_btjd = cm$mean, sd_d = cm$sd, mean_utc = forecast_utc_text(cm$mean, cfg), label = cm$label)
  components <- components[order(components$transit, components$source, components$alias), , drop = FALSE]
  list(outcome = outcome, comparison = comparison, components = components)
}
