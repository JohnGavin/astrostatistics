# Vetting after the search (plans/0013-min-events.md): a signal counts only if
# at least `min_events` of its events have in-transit data (n_in > 0, at least
# one binned point inside the BLS box). The rule is applied to the real
# signals AND to the flipped (null) signals before the noise cutoff is taken,
# so the cutoff and the stars compared with it are on the same footing.
# Pure functions: the settings come in as arguments (cfg_vet), never CONFIG.

# Number of events with data per signal. `signals`: tic_id, rank, ...;
# `events`: tic_id, rank, n_in. A signal with no event row gets 0.
count_events_with_data <- function(signals, events) {
  out <- signals[, intersect(c("tic_id", "rank", "period", "t0", "duration", "snr"),
                             names(signals)), drop = FALSE]
  out$n_events_data <- 0L
  if (nrow(signals) == 0 || is.null(events) || nrow(events) == 0) {
    return(tibble::as_tibble(out))
  }
  has <- events[!is.na(events$n_in) & events$n_in > 0, , drop = FALSE]
  key_has <- paste(has$tic_id, has$rank)
  n <- table(key_has)
  m <- match(paste(out$tic_id, out$rank), names(n))
  out$n_events_data <- ifelse(is.na(m), 0L, as.integer(n[m]))
  tibble::as_tibble(out)
}

# The flipped light curve's top peaks, with their event counts. The search
# stores only the rank-1 flipped SNR and period; the events need each peak's
# t0 and duration, so this repeats the FLIPPED search only, through the same
# preparation and the same bls_search() as search_one(), keeping bls_top_n
# peaks (as the real search does). item: list(manifest, cadences) from
# fetch_reduce_star(); cfg: the search settings (cfg_search).
flipped_signals_one <- function(item, cfg) {
  tic_id <- item$manifest$tic_id
  empty <- tibble::tibble(
    tic_id = tic_id[0], rank = integer(), period = numeric(), t0 = numeric(),
    duration = numeric(), snr = numeric(), n_events_data = integer()
  )
  if (is.null(item$cadences) || nrow(item$cadences) == 0) {
    return(empty)
  }
  b <- prepare_binned(item$cadences, cfg$bin_minutes, cfg$seg_gap_days,
                      cfg$seg_min_points, cfg$seg_edge_trim_days)
  if (nrow(b) < cfg$min_binned_points) {
    return(empty)
  }
  flux <- 2 - b$flux
  sig <- bls_search(b$time, flux, b$err, cfg)
  n_data <- vapply(seq_len(nrow(sig)), function(i) {
    ev <- transit_events(b$time, flux, sig$period[i], sig$t0[i], sig$duration[i])
    sum(ev$n_in > 0)
  }, numeric(1))
  tibble::tibble(
    tic_id = tic_id, rank = as.integer(sig$rank), period = sig$period,
    t0 = sig$t0, duration = sig$duration, snr = sig$snr,
    n_events_data = as.integer(n_data)
  )
}

# Stack the per-star flipped signals and check them against the stored search
# summary: every searched star must have a rank-1 flipped signal whose SNR
# equals the stored flipped_best_snr. BLS is deterministic, so a difference
# means this search is not the one that produced the cutoff.
combine_flipped_signals <- function(results, summary, tol = 1e-6) {
  flipped <- dplyr::bind_rows(results)
  ok <- summary[summary$search_status == "ok", , drop = FALSE]
  r1 <- flipped[flipped$rank == 1L, , drop = FALSE]
  m <- match(ok$tic_id, r1$tic_id)
  if (anyNA(m)) {
    cli::cli_abort(c(
      "x" = "{sum(is.na(m))} searched star{?s} ha{?s/ve} no rank-1 flipped signal.",
      "i" = "The flipped search was repeated for vetting and must cover every searched star."
    ))
  }
  diff <- abs(r1$snr[m] - ok$flipped_best_snr)
  bad <- !is.finite(diff) | diff > tol * pmax(1, abs(ok$flipped_best_snr))
  if (any(bad)) {
    cli::cli_abort(c(
      "x" = "{sum(bad)} star{?s} ha{?s/ve} a rank-1 flipped SNR that differs from the stored one.",
      "i" = "Largest difference: {format(max(diff[bad], na.rm = TRUE), digits = 3)}."
    ))
  }
  flipped
}

# Largest SNR among the signals that pass the rule, per star in `tics`
# (NA when none passes).
best_vetted_snr <- function(signals, tics, min_events) {
  pass <- signals[signals$n_events_data >= min_events & is.finite(signals$snr), ,
                  drop = FALSE]
  best <- vapply(tics, function(t) {
    s <- pass$snr[pass$tic_id == t]
    if (length(s) == 0) NA_real_ else max(s)
  }, numeric(1))
  best
}

# One row per sampled star: the real and flipped best SNR before the rule
# (stars table) and after it. `signals`, `flipped`: tic_id, rank, snr,
# n_events_data.
vetting_star_table <- function(stars, signals, flipped, min_events) {
  tibble::tibble(
    tic_id = stars$tic_id, search_status = stars$search_status,
    best_snr = stars$best_snr,
    best_snr_vetted = best_vetted_snr(signals, stars$tic_id, min_events),
    flipped_best_snr = stars$flipped_best_snr,
    flipped_best_snr_vetted = best_vetted_snr(flipped, stars$tic_id, min_events),
    min_events = as.integer(min_events)
  )
}

# 99th percentile (type 7, as threshold_table()) of the vetted flipped SNR over
# the stars that have one.
vetting_cutoff <- function(flipped_vetted, prob = 0.99) {
  x <- flipped_vetted[is.finite(flipped_vetted)]
  if (length(x) == 0) {
    cli::cli_abort("No flipped signal passes the rule, so there is no cutoff.")
  }
  stats::quantile(x, prob, names = FALSE, type = 7)
}

# Long table (metric, value): the baseline and vetted cutoffs and how many
# stars are above each. `vet`: vetting_star_table(); `threshold`: the
# threshold table (metric flipped_q99 is the baseline cutoff).
vetting_summary_table <- function(vet, threshold, min_events) {
  base <- threshold$value[threshold$metric == "flipped_q99"]
  ok <- vet[vet$search_status %in% "ok", , drop = FALSE]
  cut <- vetting_cutoff(ok$flipped_best_snr_vetted)
  above <- function(x, c) !is.na(x) & x > c
  a_base <- above(vet$best_snr, base)
  a_vet <- above(vet$best_snr_vetted, cut)
  a_real_only <- above(vet$best_snr_vetted, base)
  tibble::tibble(
    metric = c("min_events", "cutoff_baseline", "cutoff_vetted",
               "n_searched", "n_flipped_with_passing", "n_flipped_no_passing",
               "n_above_baseline", "n_above_vetted", "n_above_rule_on_real_only",
               "n_left_list", "n_entered_list"),
    value = c(min_events, base, cut,
              nrow(ok), sum(is.finite(ok$flipped_best_snr_vetted)),
              sum(!is.finite(ok$flipped_best_snr_vetted)),
              sum(a_base), sum(a_vet), sum(a_real_only),
              sum(a_base & !a_vet), sum(a_vet & !a_base))
  )
}

# The positive controls under the rule. `controls`: one row per control with
# verdict, reported_rank and n_events_with_data (the matched signal);
# `control_signals`/`control_events`: all their signals and events. The control
# keeps its verdict only if the signal that matched the claim passes. Never
# feeds the cutoff.
control_vetting <- function(controls, control_signals, control_events, min_events) {
  n <- count_events_with_data(control_signals, control_events)
  rank <- controls$reported_rank
  matched <- vapply(seq_len(nrow(controls)), function(i) {
    if (is.na(rank[i])) return(NA_integer_)
    k <- which(n$tic_id == controls$tic_id[i] & n$rank == rank[i])
    if (length(k) == 0) NA_integer_ else n$n_events_data[k[1]]
  }, integer(1))
  tibble::tibble(
    tic_id = controls$tic_id, verdict = controls$verdict,
    reported_rank = rank, n_events_data_matched = matched,
    passes_rule = !is.na(matched) & matched >= min_events,
    verdict_with_rule = ifelse(
      controls$verdict %in% "RECOVERED" & !is.na(matched) & matched >= min_events,
      "RECOVERED",
      ifelse(controls$verdict %in% "RECOVERED", "NOT RECOVERED (fails the rule)",
             as.character(controls$verdict))
    ),
    min_events = as.integer(min_events)
  )
}
