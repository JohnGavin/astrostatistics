# The committed evidence tables of the main pipeline (plans/*.csv) as functions of the tables the pipeline
# already wrote to data/ (parquet file targets). They are what the former scripts/record_claims_check.R and
# scripts/record_followup.R did by hand after tar_make(); the targets in _targets.R now call them, so a rerun
# of the pipeline rebuilds the evidence. Each reads the parquet file its target depends on (the bytes the old
# scripts read), takes every setting as an argument (config.R) and returns the path(s) written (file targets).
# ev_csv() (R/flipped_evidence.R) writes a table and returns its path.

# A parquet table as a data frame; `cols` limits the columns read.
rec_parquet <- function(path, cols = NULL) {
  as.data.frame(nanoparquet::read_parquet(path, col_select = cols))
}

# plans/<stem>.csv
rec_path <- function(plans_dir, stem) file.path(plans_dir, paste0(stem, ".csv"))

# plans/claims_check.csv: the claims_check table, as the pipeline stored it. The verdict of each claim is in
# the table (AGREES, DISAGREES, INDETERMINATE, NOT CHECKED, DROPPED); nothing is decided here.
rec_claims_check_csv <- function(claims_check_file, plans_dir) {
  ev_csv(rec_parquet(claims_check_file), rec_path(plans_dir, "claims_check"), na = "")
}

# plans/tic_<id>_result.csv, _verdict.csv and _queries.csv: the follow-up of one star (R/followup.R). Stops when
# the stored tables are not those of `tic_id` (one result row, at least one query).
rec_followup_csvs <- function(followup_file, queries_file, plans_dir, tic_id) {
  result <- rec_parquet(followup_file)
  queries <- rec_parquet(queries_file)
  if (nrow(result) != 1L || nrow(queries) == 0L || !identical(as.numeric(result$tic_id), as.numeric(tic_id))) {
    cli::cli_abort(c("x" = "The stored follow-up tables are not those of TIC {tic_id}.",
                     "i" = "Expected one result row ({nrow(result)} found) and at least one query ({nrow(queries)} found)."))
  }
  stem <- sprintf("tic_%.0f", tic_id)
  c(ev_csv(followup_result_long(result), rec_path(plans_dir, paste0(stem, "_result")), na = ""),
    ev_csv(followup_verdict_table(result), rec_path(plans_dir, paste0(stem, "_verdict")), na = ""),
    ev_csv(queries[, c("purpose", "url", "http_status", "status", "n_rows", "message")],
           rec_path(plans_dir, paste0(stem, "_queries")), na = ""))
}

# The overall status of the claims table, what the former scripts/record_claims_check.R turned into an exit code:
# "INDETERMINATE" when a checked claim could not be judged, else "DISAGREES" when a checked claim disagrees,
# else "AGREES". Not checked: a NOT CHECKED or DROPPED row and the post hoc variant row (plans/0011 amendment,
# not part of the rule). An indeterminate claim outranks a disagreeing one.
claims_check_status <- function(claims_check) {
  checked <- claims_check$verdict[!claims_check$verdict %in% c("NOT CHECKED", N_TESTS_VERDICT) &
                                    claims_check$check != OTHER_YEARS_VARIANT_CHECK]
  if (any(checked == "INDETERMINATE")) {
    "INDETERMINATE"
  } else if (any(checked == "DISAGREES")) {
    "DISAGREES"
  } else {
    "AGREES"
  }
}

# ---- plans/variable_flag_*.csv: the variable-star flag judged against plans/0015-variable-flag.md -------------
# What the former scripts/record_variable_flag.R computed, from the parquet tables of the pipeline.
#   paths        named list of the parquet files: stars, signals, threshold, flipped_signals, variable_flags,
#                variable_summary, controls, control_signals, control_flipped, control_variable
#   six_file     plans/inspect_six_list.csv, the six stars of plan 0014 (one is the star of `cfg$followup_tic_id`)
#   control_tic  the positive control's TIC id (the controls table of the pipeline names it)
#   cfg          the settings: variable_flag, variable_flag_tol, followup_tic_id (the star of V6), variable_flag_leave,
#                variable_flag_stay, variable_flag_n_shuffles, variable_flag_shuffle_seed, variable_flag_shuffle_prob,
#                variable_flag_top_n, inspect_six_n
# The flag is recomputed ON and OFF from the same stored tables, so the prediction is always judged with the
# rule on, whatever config.R says after the decision. Returns the seven tables as a named list.
rec_variable_flag_tables <- function(paths, six_file, control_tic, cfg) {
  rd <- function(name) rec_parquet(paths[[name]])
  must <- function(ok, msg) if (!isTRUE(ok)) cli::cli_abort(c("x" = msg))
  hero <- cfg$followup_tic_id
  leave <- cfg$variable_flag_leave
  stay <- cfg$variable_flag_stay
  stars <- rd("stars")
  signals <- rd("signals")
  threshold <- rd("threshold")
  flip <- rd("flipped_signals")
  tol <- cfg$variable_flag_tol
  six <- utils::read.csv(six_file, check.names = FALSE)
  five <- setdiff(six$tic_id, hero)
  must(length(five) == cfg$inspect_six_n - 1L && hero %in% six$tic_id,
       "the six-star list must hold the star of the follow-up and five others")

  flags <- variable_flag_table(signals, flip, tol)
  # the pipeline's own tables must equal this recomputation
  must(isTRUE(all.equal(as.data.frame(flags), rd("variable_flags"))),
       "the stored variable_flags table is not what the stored signals give")
  vv_on <- variable_vetting_table(stars, flags, TRUE)
  vv_off <- variable_vetting_table(stars, flags, FALSE)
  s_on <- variable_summary_table(vv_on, threshold, TRUE)
  s_off <- variable_summary_table(vv_off, threshold, FALSE)
  s_cfg <- rd("variable_summary")
  must(isTRUE(all.equal(s_cfg$value, if (isTRUE(cfg$variable_flag)) s_on$value else s_off$value)),
       "the stored variable_summary table is not what the stored tables give with the configured flag")
  base_cut <- metric_value(s_on, "cutoff_baseline")
  new_cut <- metric_value(s_on, "cutoff_flagged")

  # the control, judged with the flag on, from the pipeline's own control tables
  ctl_all <- control_variable_check(rd("controls"), rd("control_signals"), rd("control_flipped"), tol, TRUE)
  must(isTRUE(all.equal(rd("control_variable")$flagged, control_variable_check(
    rd("controls"), rd("control_signals"), rd("control_flipped"), tol, cfg$variable_flag)$flagged)),
    "the stored control_variable table is not what the stored control tables give")
  ctl <- ctl_all[ctl_all$tic_id == control_tic, , drop = FALSE]
  must(nrow(ctl) == 1L, "the positive control must be one row of the control tables")

  # baseline: the stars above the unflagged cutoff, with their period
  base <- above_cutoff_table(stars, signals, base_cut)
  baseline_tbl <- base[, c("tic_id", "best_snr", "period_d")]
  baseline_tbl$flagged <- flags$flagged[match(baseline_tbl$tic_id, flags$tic_id)]
  # the stars named as leaving / staying must be the ones above the baseline cutoff
  must(setequal(c(leave, stay), base$tic_id), "the stars the plan names are not those above the baseline cutoff")

  pred <- variable_prediction_table(s_on, s_off, vv_on, flags, ctl, five = five, leave = leave, stay = stay, hero = hero)
  hero_flagged <- flags$flagged[match(hero, flags$tic_id)]
  decision <- variable_flag_decision(pred, s_on, hero_flagged)

  # before and after, star by star: everything above either cutoff
  above_new <- !is.na(vv_on$best_snr_kept) & vv_on$best_snr_kept > new_cut
  above_old <- !is.na(vv_on$best_snr) & vv_on$best_snr > base_cut
  ab <- vv_on[above_new | above_old, c("tic_id", "best_snr", "flagged")]
  ab$period_d <- flags$period[match(ab$tic_id, flags$tic_id)]
  ab$above_baseline <- ab$tic_id %in% vv_on$tic_id[above_old]
  ab$above_new <- ab$tic_id %in% vv_on$tic_id[above_new]
  ab$change <- ifelse(ab$above_baseline & ab$above_new, "stays", ifelse(ab$above_baseline, "leaves", "enters"))
  above <- ab[order(-ab$best_snr), ]

  # the named stars and the control
  named_row <- function(what, tic) {
    k <- match(tic, flags$tic_id)
    tibble::tibble(
      what = what, tic_id = tic, flagged = flags$flagged[k], period = flags$period[k],
      snr = flags$snr[k], flipped_period = flags$flipped_period[k],
      flipped_snr = flags$flipped_snr[k], match_factor = flags$match_factor[k],
      above_baseline = tic %in% vv_on$tic_id[above_old],
      above_new = tic %in% vv_on$tic_id[above_new]
    )
  }
  named <- dplyr::bind_rows(
    named_row("above the baseline, predicted to leave", leave),
    named_row("above the baseline, predicted to stay", stay),
    named_row("plan 0014 variable, predicted flagged", five),
    named_row("plan 0014 real-looking dip", hero)
  )
  named <- dplyr::bind_rows(named, tibble::tibble(
    what = "positive control (rank-1 peak)", tic_id = ctl$tic_id, flagged = ctl$flagged,
    period = ctl$period, snr = ctl$snr, flipped_period = ctl$flipped_period,
    flipped_snr = ctl$flipped_snr, match_factor = ctl$match_factor,
    above_baseline = ctl$snr > base_cut, above_new = ctl$snr > new_cut
  ))

  # how the rule acts on the two sides, and how many flags chance alone gives: the flipped periods shuffled
  # across stars (the pairs no longer belong to one star) and matched again
  ok <- flags[flags$tic_id %in% stars$tic_id[stars$search_status %in% "ok"], ]
  have <- is.finite(ok$flipped_period)
  n_shuffle <- cfg$variable_flag_n_shuffles
  shuffled <- withr::with_seed(cfg$variable_flag_shuffle_seed, vapply(seq_len(n_shuffle), function(i) {
    fp <- ok$flipped_period
    fp[have] <- sample(fp[have])
    sum(!is.na(variable_match_factor(ok$period, fp, tol)))
  }, numeric(1)), .rng_kind = "Mersenne-Twister", .rng_normal_kind = "Inversion", .rng_sample_kind = "Rejection")
  top_n <- cfg$variable_flag_top_n
  top <- order(-vv_on$flipped_best_snr)[seq_len(top_n)]
  prob_pct <- cfg$variable_flag_shuffle_prob * 100
  sides <- tibble::tibble(
    quantity = c("searched stars", "flagged (real rank-1 peak removed)",
                 "flagged (flipped rank-1 peak removed)",
                 sprintf("flagged by chance, flipped periods shuffled across stars (mean of %d)", n_shuffle),
                 sprintf("flagged by chance, %.0fth percentile of the %d shuffles", prob_pct, n_shuffle),
                 "flagged with real period under 1 d", "flagged with real period 1 d or over",
                 sprintf("flagged among the %d highest flipped rank-1 SNRs", top_n),
                 "flagged among the stars above the baseline cutoff"),
    value = c(metric_value(s_on, "n_searched"),
              metric_value(s_on, "n_removed_real_side"),
              metric_value(s_on, "n_removed_flipped_side"),
              mean(shuffled), unname(stats::quantile(shuffled, cfg$variable_flag_shuffle_prob, type = 7)),
              sum(ok$flagged & ok$period < 1), sum(ok$flagged & ok$period >= 1),
              sum(vv_on$flagged[top]), sum(baseline_tbl$flagged))
  )

  headline <- tibble::tibble(
    quantity = c("variable_flag in config.R after the decision", "tolerance (relative)",
                 "baseline cutoff (flipped q99)", "new cutoff (flipped q99, flagged stars removed)",
                 "searched stars", "stars flagged (each side)",
                 "stars above the baseline cutoff", "stars above the new cutoff",
                 "stars above the baseline cutoff with the flag on the real side only",
                 "stars that leave the list", "stars that enter the list",
                 "switched-off cutoff (variable_flag = FALSE)", "switched-off stars above",
                 sprintf("TIC %.0f best SNR", hero)),
    value = c(as.numeric(cfg$variable_flag), tol, base_cut, new_cut,
              metric_value(s_on, "n_searched"), metric_value(s_on, "n_flagged"),
              metric_value(s_on, "n_above_baseline"), metric_value(s_on, "n_above_flagged"),
              metric_value(s_on, "n_above_rule_on_real_only"),
              metric_value(s_on, "n_left_list"), metric_value(s_on, "n_entered_list"),
              metric_value(s_off, "cutoff_flagged"), metric_value(s_off, "n_above_flagged"),
              vv_on$best_snr[match(hero, vv_on$tic_id)])
  )
  list(baseline = baseline_tbl, prediction = pred, decision = decision, above = above, named = named,
       sides = sides, headline = headline)
}

# ---- plans/eb_vetting_*.csv: the eclipsing-binary vetting stage and its reproduction of plan 0014 -------------
# What the former scripts/record_eb_vetting.R computed. No value is typed here.
#   paths        named list of the parquet files: eb_stars, eb_checks, eb_summary (the stage as the pipeline built
#                it), and stars, signals, events, vet_signals, flipped_signals, threshold, cadences
#   old_flags_file  plans/inspect_six_flags.csv, the flags of plan 0014 (its prediction 1)
#   cfg_inspect, cfg_search  the stage settings the pipeline's eb_* targets used
#   min_events   the value plan 0014 examined (2), not the one in config.R: the six stars enter the list only
#                at that value
# Returns checks, stars, summary (the stage tables) and reproduction (the six stars through the SAME functions,
# compared with plan 0014). A reproduction that differs stops the pipeline at rec_eb_reproduction_check().
rec_eb_vetting_tables <- function(paths, old_flags_file, cfg_inspect, cfg_search, min_events) {
  rd <- function(name, cols = NULL) rec_parquet(paths[[name]], cols)
  stars_tbl <- rd("eb_stars")
  keep <- c("kind", "tic_id", "rank", "period_d", "duration_d", "snr", "radius_rsun",
            "n_events_data", "prep_status", "eb_outcome", "rule_verdict")

  stars <- rd("stars")
  signals <- rd("signals")
  events <- rd("events")
  vsig <- rd("vet_signals")
  flip <- rd("flipped_signals")
  threshold <- rd("threshold")
  vet2 <- vetting_star_table(stars, vsig, flip, min_events)
  summ2 <- vetting_summary_table(vet2, threshold, min_events)
  base_cut <- summ2$value[summ2$metric == "cutoff_baseline"]
  vet_cut <- summ2$value[summ2$metric == "cutoff_vetted"]
  six <- inspect_candidates(vsig, min_events, vet_cut, base_cut)
  above2 <- eb_vet_list(vsig, vet2, summ2, min_events)
  if (!all(six$tic_id %in% above2$tic_id)) {
    cli::cli_abort(c("x" = "A star of today's plan-0014 band is not above the vetted cutoff at min_events = {min_events}."))
  }
  message(sprintf("min_events %d: vetted cutoff %.3f, baseline %.3f; %d stars above the vetted cutoff, %d in the plan-0014 band",
                  min_events, vet_cut, base_cut, nrow(above2), nrow(six)))

  cad <- rd("cadences", c("tic_id", "time", "flux", "flux_err"))
  cad <- cad[cad$tic_id %in% six$tic_id, , drop = FALSE]
  ctx <- eb_vet_context(stars, vsig, events)
  new <- eb_vet_rows(six[, c("tic_id", "rank")], stars, signals, events, flip, cad, ctx,
                     cfg_inspect, cfg_search, kind = "sample")
  old <- utils::read.csv(old_flags_file, stringsAsFactors = FALSE)
  cmp <- eb_vet_compare_flags(new, old)
  # stars in today's band that plan 0014 did not list (the stored tables were rebuilt since): reported, not compared
  extra <- setdiff(six$tic_id, old$tic_id)
  if (length(extra) > 0L) {
    message("in today's band but not in plan 0014's list: ", paste(extra, collapse = ", "))
  }
  gone <- setdiff(old$tic_id, six$tic_id)
  if (length(gone) > 0L) {
    message("in plan 0014's list but not in today's band: ", paste(gone, collapse = ", "))
  }
  message(sprintf("reproduction: %d of %d values the same (%d stars)", sum(cmp$same), nrow(cmp),
                  length(unique(cmp$tic_id))))
  list(checks = rd("eb_checks"), stars = stars_tbl[, keep], summary = rd("eb_summary"), reproduction = cmp)
}

# Stops the pipeline when the stage does not reproduce the flags of plan 0014. Reads the written reproduction
# table (plans/eb_vetting_reproduction.csv, the `same` column), so that the table that lists the differences exists
# before the stop, as it did when the script wrote it first.
rec_eb_reproduction_check <- function(reproduction_file) {
  reproduction <- ev_read(reproduction_file)
  if (!all(reproduction$same %in% TRUE)) {
    cli::cli_abort(c("x" = "The stage does not reproduce plan 0014's flags.",
                     "i" = "{sum(!reproduction$same %in% TRUE)} of {nrow(reproduction)} values differ; {.file {reproduction_file}} lists them."))
  }
  invisible(TRUE)
}

# ---- plans/quality_flag_findings.csv and plans/quality_flag_by_camera.csv -------------------------------------
# What the former scripts/flag_findings.R measured: cross-star findings on the undocumented QUALITY bits and on
# non-finite rows that pass QUALITY == 0. It states what was measured, never what a bit means.
#   paths  named list of the parquet files: quality_cadences, stars, quality_bits
#   cfg    quality_flag_bits (the bits), quality_flag_share_probs (quantiles of the share of stars with the flag
#          on a flagged cadence), quality_flag_share_thresholds, quality_flag_group_thresholds,
#          quality_flag_run_prob (quantile of the run length), quality_flag_consensus_share (a cadence is a
#          consensus cadence when at least this share of stars is flagged on it), quality_flag_star_frac
# Returns findings (one row per item x metric) and by_camera (one row per item x camera x ccd).
rec_quality_flag_tables <- function(paths, cfg) {
  qc <- rec_parquet(paths$quality_cadences)
  check_quality_cadences_format(qc, paths$quality_cadences)
  stars <- rec_parquet(paths$stars)
  bits <- rec_parquet(paths$quality_bits)
  # cadence length from ONE star's times (pooled times repeat across stars)
  cdays <- cadence_days(qc$time[qc$tic_id == qc$tic_id[1]])
  cam_of <- stars[match(qc$tic_id, stars$tic_id), c("camera", "ccd")]
  orbit_of <- qc[!duplicated(qc$cadenceno), c("cadenceno", "orbit")]
  n_rows_star <- table(qc$tic_id)

  items <- stats::setNames(lapply(cfg$quality_flag_bits, function(b) bit_flag(qc$quality, b)),
                           paste0("bit", cfg$quality_flag_bits))
  items$nonfinite_q0 <- quality_valid(qc$quality) & qc$quality == 0 & !as.logical(qc$finite) # finite is stored as 0/1 integer

  metrics <- list()
  add <- function(item, section, metric, value) {
    metrics[[length(metrics) + 1L]] <<- data.frame(
      item = item, section = section, metric = metric, value = as.numeric(value))
  }
  by_cam <- list()
  share_probs <- cfg$quality_flag_share_probs
  run_prob <- cfg$quality_flag_run_prob
  consensus <- cfg$quality_flag_consensus_share
  star_frac <- cfg$quality_flag_star_frac

  for (item in names(items)) {
    flag <- items[[item]]
    n_flag <- sum(flag)
    n_star <- length(unique(qc$tic_id[flag]))
    add(item, "rows", "rows_flagged", n_flag)
    add(item, "rows", "rows_total", nrow(qc))
    add(item, "rows", "stars_with_any", n_star)
    # cross-check against the independent per-bit accounting from fetch time
    if (startsWith(item, "bit")) {
      b <- as.integer(sub("bit", "", item))
      expect <- sum(bits$n_rows_with[bits$kind == "bit" & bits$bit == b])
      add(item, "check", "rows_flagged_minus_quality_bits", n_flag - expect)
    } else {
      expect <- sum(bits$n_rows_with[bits$kind == "nonfinite_dropped"])
      add(item, "check", "rows_flagged_minus_quality_bits", n_flag - expect)
    }

    # 1. is it the same cadence on every star?
    sh <- cadence_share(qc$cadenceno, flag)
    add(item, "sharing", "cadences_in_sector", nrow(sh))
    add(item, "sharing", "stars_per_cadence_min", min(sh$n_present))
    fl <- sh[sh$n_flagged > 0, ]
    q <- stats::quantile(fl$share, share_probs, names = FALSE)
    for (i in seq_along(share_probs)) {
      add(item, "sharing", sprintf("share_among_flagged_cadences_q%02.0f", share_probs[i] * 100), q[i])
    }
    ss <- share_summary(sh, cfg$quality_flag_share_thresholds)
    add(item, "sharing", "cadences_flagged_any", ss$n_cadences_flagged_any[1])
    for (i in seq_len(nrow(ss))) {
      t <- ss$threshold[i]
      add(item, "sharing", sprintf("cadences_share_ge_%.2f", t), ss$n_cadences_at_or_above[i])
      add(item, "sharing", sprintf("frac_flagged_rows_on_cadences_share_ge_%.2f", t),
          ss$frac_rows_on_such_cadences[i])
    }

    for (by in c("camera", "camera_ccd")) {
      grp <- if (by == "camera") cam_of$camera else paste(cam_of$camera, cam_of$ccd)
      gs <- grouped_share_summary(grp, qc$cadenceno, flag, cfg$quality_flag_group_thresholds)
      for (i in seq_len(nrow(gs))) {
        add(item, "sharing_within_group",
            sprintf("%s_frac_flagged_rows_on_cadences_share_ge_%.2f", by, gs$threshold[i]),
            gs$frac_rows_on_such_cadences[i])
      }
    }

    # 2. contiguous runs per star, and runs of the cross-star consensus
    runs <- flag_runs(qc$tic_id, qc$cadenceno, flag)
    runs$orbit <- orbit_of$orbit[match(runs$start, orbit_of$cadenceno)]
    add(item, "runs_per_star", "runs_total", nrow(runs))
    per_star <- table(runs$group)
    add(item, "runs_per_star", "runs_per_star_median", stats::median(as.numeric(per_star)))
    add(item, "runs_per_star", "runs_per_star_max", max(per_star))
    add(item, "runs_per_star", "run_length_cadences_median", stats::median(runs$length))
    add(item, "runs_per_star", sprintf("run_length_cadences_q%02.0f", run_prob * 100),
        stats::quantile(runs$length, run_prob, names = FALSE))
    add(item, "runs_per_star", "run_length_cadences_max", max(runs$length))
    add(item, "runs_per_star", "run_length_days_median", stats::median(runs$length) * cdays)
    add(item, "runs_per_star", "run_length_days_max", max(runs$length) * cdays)
    for (o in sort(unique(orbit_of$orbit))) {
      in_o <- qc$orbit == o & !is.na(qc$orbit)
      add(item, "orbit", sprintf("frac_rows_flagged_orbit_%d", o), sum(flag & in_o) / sum(in_o))
      add(item, "orbit", sprintf("runs_starting_orbit_%d", o), sum(runs$orbit == o, na.rm = TRUE))
    }
    cons <- sh[sh$share >= consensus, ]
    cr <- flag_runs(rep(1L, nrow(cons)), cons$cadenceno, rep(TRUE, nrow(cons)))
    cr$orbit <- orbit_of$orbit[match(cr$start, orbit_of$cadenceno)]
    add(item, "consensus_runs", sprintf("runs_where_share_ge_%.2f", consensus), nrow(cr))
    if (nrow(cr) > 0) {
      add(item, "consensus_runs", "consensus_run_length_cadences_median", stats::median(cr$length))
      add(item, "consensus_runs", "consensus_run_length_cadences_max", max(cr$length))
      add(item, "consensus_runs", "consensus_cadences_total", sum(cr$length))
    }

    # 3. does the per-star flagged fraction depend on camera / ccd?
    nf <- table(factor(qc$tic_id[flag], levels = names(n_rows_star)))
    frac <- data.frame(tic_id = as.numeric(names(n_rows_star)),
                       frac = as.numeric(nf) / as.numeric(n_rows_star))
    frac <- merge(frac, stars[, c("tic_id", "camera", "ccd")], by = "tic_id")
    agg <- stats::aggregate(frac ~ camera + ccd, data = frac,
                            FUN = function(x) c(n = length(x), mean = mean(x), min = min(x), max = max(x)))
    agg <- do.call(data.frame, agg)
    names(agg) <- c("camera", "ccd", "n_stars", "mean_frac", "min_frac", "max_frac")
    by_cam[[item]] <- cbind(item = item, agg)
    kw <- stats::kruskal.test(frac ~ factor(camera), data = frac)
    add(item, "camera", "kruskal_p_across_cameras", kw$p.value)
    add(item, "camera", "max_range_of_star_frac_within_camera_ccd", max(agg$max_frac - agg$min_frac))
    add(item, "camera", "star_frac_min", min(frac$frac))
    add(item, "camera", "star_frac_max", max(frac$frac))
    add(item, "camera", sprintf("stars_with_frac_gt_%g", star_frac), sum(frac$frac > star_frac))
  }
  list(findings = do.call(rbind, metrics), by_camera = do.call(rbind, by_cam))
}

# ---- plans/min_events_*.csv: the vetting rule judged against plans/0013-min-events.md --------------------------
# What the former scripts/record_min_events.R computed, from the parquet tables of the pipeline. No value is typed.
#   paths        named list of the parquet files: stars, signals, threshold, vetting_summary, vet_signals,
#                flipped_signals, controls, control_signals, control_events
#   control_tic  the positive control's TIC id (the controls table of the pipeline names it)
#   cfg          the settings: min_events (the configured rule; the stored summary must be built with it),
#                min_events_proposed (the value the plan proposes: the prediction is always judged at it, whatever
#                config.R says after the decision), min_events_single (the two stars the plan predicts leave) and
#                min_events_stays (the star it predicts stays)
# The rule is recomputed ON (at the proposed value) and OFF (min_events = 1) from the same stored tables.
# Returns the seven tables as a named list.
rec_min_events_tables <- function(paths, control_tic, cfg) {
  rd <- function(name) rec_parquet(paths[[name]])
  must <- function(ok, msg) if (!isTRUE(ok)) cli::cli_abort(c("x" = msg))
  rule_n <- as.integer(cfg$min_events_proposed)
  single <- cfg$min_events_single
  stays <- cfg$min_events_stays
  stars <- rd("stars")
  signals <- rd("signals")
  threshold <- rd("threshold")
  s2 <- rd("vetting_summary")
  vsig <- rd("vet_signals")
  flip <- rd("flipped_signals")
  min_events <- s2$value[s2$metric == "min_events"]
  must(isTRUE(min_events == cfg$min_events),
       "the stored vetting_summary table was not built with the configured min_events")

  # the rule switched off, from the same tables
  vet1 <- vetting_star_table(stars, vsig, flip, 1L)
  s1 <- vetting_summary_table(vet1, threshold, 1L)
  base_cut <- s2$value[s2$metric == "cutoff_baseline"]

  # the rule at the proposed value, whatever config.R says after the decision
  vet2 <- vetting_star_table(stars, vsig, flip, rule_n)
  s_rule <- vetting_summary_table(vet2, threshold, rule_n)
  if (min_events == rule_n) {
    must(isTRUE(all.equal(s_rule$value, s2$value)),
         "the stored vetting_summary table is not what the stored tables give at the proposed min_events")
  }

  r1 <- vsig[vsig$rank == 1L, c("tic_id", "n_events_data")]
  # the control, judged at the proposed value, not the configured one
  cv <- control_vetting(rd("controls"), rd("control_signals"), rd("control_events"), rule_n)
  ctl_row <- cv[cv$tic_id == control_tic, , drop = FALSE]
  must(nrow(ctl_row) == 1L, "the positive control must be one row of the control tables")

  pred <- vetting_prediction_table(s_rule, s1, vet2, r1, ctl_row, single = single, stays = stays)
  decision <- min_events_decision(pred, n_rule = rule_n)

  # baseline: the stars above the unvetted cutoff, with their rank-1 events
  base <- above_cutoff_table(stars, signals, base_cut)
  base$n_events_data_rank1 <- r1$n_events_data[match(base$tic_id, r1$tic_id)]
  baseline <- base[, c("tic_id", "best_snr", "period_d", "n_events_data_rank1")]

  # before and after, star by star: everything above either cutoff
  above <- vetting_above_table(vet2, r1, s_rule)

  # the named stars' signals (ranks 1 to 3) and the control
  named_sig <- function(tic) {
    s <- vsig[vsig$tic_id == tic, c("tic_id", "rank", "period", "snr", "n_events_data")]
    s$passes_rule <- s$n_events_data >= rule_n
    s
  }
  named <- dplyr::bind_rows(lapply(c(single, stays), named_sig))
  cs <- control_named_signals(rd("control_signals"), rd("control_events"), control_tic, rule_n)
  named <- dplyr::bind_rows(named, cs)
  named$what <- ifelse(named$tic_id == control_tic, "positive control",
                       ifelse(named$tic_id %in% single, "single-event star (leaves, predicted)",
                              "three-event star (stays, predicted)"))
  named <- named[, c("what", "tic_id", "rank", "period", "snr", "n_events_data", "passes_rule")]

  # how the rule acts on the two sides (rank 1 only, the peak the old cutoff used)
  f1 <- flip[flip$rank == 1L, ]
  fail_f <- f1$n_events_data < rule_n
  fail_r <- r1$n_events_data < rule_n
  top10_f <- order(-f1$snr)[1:10]
  sides <- tibble::tibble(
    quantity = c("flipped rank-1 peaks", "flipped rank-1 peaks failing the rule",
                 "flipped rank-1 failing, among the 10 highest",
                 "real rank-1 signals (all searched stars)",
                 "real rank-1 signals failing the rule",
                 "real rank-1 failing, among stars above the baseline cutoff"),
    value = c(nrow(f1), sum(fail_f), sum(fail_f[top10_f]), nrow(r1), sum(fail_r),
              sum(r1$n_events_data[match(base$tic_id, r1$tic_id)] < rule_n))
  )

  headline <- tibble::tibble(
    quantity = c("min_events proposed", "min_events in config.R after the decision",
                 "baseline cutoff (flipped q99)", "vetted cutoff (flipped q99, rule on both sides)",
                 "stars above the baseline cutoff", "stars above the vetted cutoff",
                 "stars above the baseline cutoff with the rule on the real side only",
                 "stars that leave the list", "stars that enter the list",
                 "searched stars", "stars with no passing flipped peak",
                 "switched-off cutoff (min_events = 1)", "switched-off stars above"),
    value = c(rule_n, min_events, metric_value(s_rule, "cutoff_baseline"),
              metric_value(s_rule, "cutoff_vetted"),
              metric_value(s_rule, "n_above_baseline"),
              metric_value(s_rule, "n_above_vetted"),
              metric_value(s_rule, "n_above_rule_on_real_only"),
              metric_value(s_rule, "n_left_list"),
              metric_value(s_rule, "n_entered_list"),
              metric_value(s_rule, "n_searched"),
              metric_value(s_rule, "n_flipped_no_passing"),
              metric_value(s1, "cutoff_vetted"), metric_value(s1, "n_above_vetted"))
  )
  list(prediction = pred, decision = decision, baseline = baseline, above = above, named = named,
       sides = sides, headline = headline)
}
