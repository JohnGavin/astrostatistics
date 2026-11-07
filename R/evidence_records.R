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
