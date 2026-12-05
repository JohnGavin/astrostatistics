library(targets)

source("config.R")
tar_source("R")

# One global list per stage (CFG_FETCH, CFG_SEARCH, ...), from CONFIG_STAGES.
# targets hashes each global separately, so a cfg_* target below depends on its
# own stage's settings only, not on the whole of CONFIG.
list2env(stage_cfg_globals(CONFIG, CONFIG_STAGES), envir = globalenv())

tar_option_set(
  packages = c("tibble", "dplyr"),
  # Local workers (CONFIG$n_workers); fetch and search branches run in parallel.
  controller = crew::crew_controller_local(
    workers = CONFIG$n_workers,
    # Worker logs are NOT a fix for the crashes (workers crashed with logging
    # on as well); they are kept because a killed worker's log stops without
    # the "finished normally" line, which is how the crashes were seen.
    options_local = crew::crew_options_local(
      log_directory = file.path(CONFIG$data_dir, "crewlogs")
    ),
    # Per-worker memory and CPU, with the name of the target each worker was
    # running, every metrics_seconds (R/pipeline_metrics.R reads them after
    # the run). A controller option: no target's command or dependency changes.
    options_metrics = crew::crew_options_metrics(
      path = file.path(CONFIG$data_dir, "metrics", "crew"),
      seconds_interval = CONFIG$metrics_seconds
    )
  )
)

# One file target per table of a list-valued target: out_<parent>_<part> -> <plans_dir>/<stem>_<part>.csv
# `prefix` names the targets (default out_<parent>_); the stage of eb_* targets keeps its own prefix, as a test requires.
# `suffix` (a quoted expression, default none) is appended: <stem>_<part>_<suffix>.csv
rec_out_targets <- function(parent, stem, parts, na = "", prefix = paste0("out_", parent, "_"), suffix = NULL) {
  lapply(parts, function(part) {
    name <- paste0(stem, "_", part)
    stem_expr <- if (is.null(suffix)) name else bquote(paste0(.(name), "_", .(suffix)))
    tar_target_raw(
      paste0(prefix, part),
      bquote(ev_csv(.(as.name(parent))[[.(part)]], rec_path(cfg_plans$plans_dir, .(stem_expr)), na = .(na))),
      format = "file"
    )
  })
}

# The per-sector targets of plan 0031 (static branching without tarchetypes): for each sector in `sectors`, the sector's QLP
# target list (a file), its table and a random sample of stars, never a claimed star or a star of the Sector 98 sample
# (confirm_fresh_sample()). Their names end in the sector number; the values are those of CFG_CONFIRM_FRESH, none typed here.
confirm_fresh_sector_targets <- function(sectors) {
  nm <- function(stem, s) paste0("confirm_fresh_", stem, "_s", s)
  per_sector <- lapply(sectors, function(s) {
    list(
      tar_target_raw(nm("listfile", s), bquote(download_target_list(
        sprintf(cfg_confirm_fresh$confirm_target_list_pattern, .(s)), cfg_list_file$data_dir)), format = "file"),
      tar_target_raw(nm("list", s), bquote(read_target_list(.(as.name(nm("listfile", s)))))),
      tar_target_raw(nm("sample", s), bquote(confirm_fresh_sample(
        .(as.name(nm("list", s))), confirm_fresh_exclude, sampled_tic, cfg_confirm_fresh$confirm_fresh_n,
        cfg_confirm_fresh$confirm_fresh_seed)))
    )
  })
  stack <- tar_target_raw("confirm_fresh_stacked", bquote(
    confirm_fresh_stack(.(sectors), ..(lapply(sectors, function(s) as.name(nm("sample", s))))), splice = TRUE))
  list(per_sector, stack)
}

list(
  # 0. settings, one small target per stage. These are the ONLY targets that
  #    read CONFIG; every other target gets a stage's list as an argument, so
  #    it is outdated only when a setting it uses changes (config.R:
  #    CONFIG_STAGES; test-config-deps.R).
  tar_target(cfg_list_file, CFG_LIST_FILE),
  tar_target(cfg_sample, CFG_SAMPLE),
  tar_target(cfg_fetch, CFG_FETCH),
  tar_target(cfg_search, CFG_SEARCH),
  tar_target(cfg_inject_design, CFG_INJECT_DESIGN),
  tar_target(cfg_calibrate, CFG_CALIBRATE),
  tar_target(cfg_threshold, CFG_THRESHOLD),
  tar_target(cfg_vet, CFG_VET),
  tar_target(cfg_inspect, CFG_INSPECT),
  tar_target(cfg_timing, CFG_TIMING),
  tar_target(cfg_timing_prediction, CFG_TIMING_PREDICTION),
  tar_target(cfg_timing_epoch, CFG_TIMING_EPOCH),
  tar_target(cfg_timing_epoch_prediction, CFG_TIMING_EPOCH_PREDICTION),
  tar_target(cfg_forecast, CFG_FORECAST),
  tar_target(cfg_forecast_history, CFG_FORECAST_HISTORY),
  tar_target(cfg_exofop, CFG_EXOFOP),
  tar_target(cfg_signal_b, CFG_SIGNAL_B),
  tar_target(cfg_b_posthoc, CFG_B_POSTHOC),
  tar_target(cfg_confirm, CFG_CONFIRM),
  tar_target(cfg_confirm_fresh, CFG_CONFIRM_FRESH),
  tar_target(cfg_b110, CFG_B110),
  tar_target(cfg_s110, CFG_S110),
  tar_target(cfg_output, CFG_OUTPUT),
  tar_target(cfg_control, CFG_CONTROL),
  tar_target(cfg_prereg, CFG_PREREG),
  tar_target(cfg_prereg_radius, CFG_PREREG_RADIUS),
  tar_target(cfg_prereg_zip, CFG_PREREG_ZIP),
  tar_target(cfg_other_years, CFG_OTHER_YEARS),
  tar_target(cfg_followup, CFG_FOLLOWUP),
  tar_target(cfg_plans, CFG_PLANS),
  tar_target(cfg_quality_findings, CFG_QUALITY_FINDINGS),
  tar_target(cfg_eb_reproduction, CFG_EB_REPRODUCTION),
  tar_target(cfg_variable_flag_report, CFG_VARIABLE_FLAG_REPORT),
  tar_target(cfg_min_events_report, CFG_MIN_EVENTS_REPORT),
  tar_target(cfg_plan_files, CFG_PLAN_FILES),
  tar_target(cfg_plan_run_log, CFG_PLAN_RUN_LOG),
  tar_target(cfg_faq, CFG_FAQ),
  tar_target(cfg_quiz, CFG_QUIZ),

  # 1. target list (downloaded into gitignored data/)
  tar_target(
    target_list_file,
    download_target_list(cfg_list_file$target_list_url, cfg_list_file$data_dir),
    format = "file"
  ),
  tar_target(target_list, read_target_list(target_list_file)),

  # 2. reproducible sample: first n of one seeded shuffle
  tar_target(
    sampled, sample_ids(target_list, cfg_sample$n_stars, cfg_sample$seed)
  ),
  tar_target(sampled_tic, sampled$tic_id),
  # stage 1b must be a superset (prefix) of stage 1a's sample
  tar_target(
    superset_check,
    assert_prefix(
      sampled$tic_id,
      sample_ids(target_list, cfg_sample$prev_stage_n, cfg_sample$seed)$tic_id
    )
  ),

  # 3. fetch + reduce, one dynamic branch per star: depends on the star list
  #    and the fetch settings only
  tar_target(
    fetched, fetch_reduce_star(sampled_tic, cfg_fetch),
    pattern = map(sampled_tic), iteration = "list"
  ),
  tar_target(stacked, stack_fetched(fetched)),

  # 4. cadences (sorted by star, then time) and 5. manifest
  tar_target(
    cadences, stacked$cadences[order(stacked$cadences$tic_id,
                                     stacked$cadences$time), ]
  ),
  tar_target(manifest, stacked$manifest),
  # quality-flag accounting per star x orbit x bit (the mask is unchanged)
  tar_target(quality_bits, stacked$quality_bits),
  # every file row's (tic_id, cadenceno, orbit, time, quality, finite), for the
  # cross-star flag analysis; not hosted
  tar_target(quality_cadences, stacked$quality_cadences),
  tar_target(cadences_file, write_parquet_file(cadences, "cadences.parquet", cfg_output$data_dir),
             format = "file"),
  # validation (plan 0034, findings 1-3): a leaf. Nothing takes it as an input, on purpose: making
  # cadences_file depend on it would outdate the 128 MB parquet and everything built from it. A failing
  # check stops the run with a named error and stores no result; it does not stop cadences_file being
  # written in the same tar_make().
  tar_target(cadences_check, assert_cadences(check_cadences(cadences))),

  # 6. search: bin, BLS, flipped twin, one branch per star
  tar_target(
    searched, search_one(fetched, cfg_search),
    pattern = map(fetched), iteration = "list"
  ),
  tar_target(search_tables, combine_search(searched)),
  tar_target(signals, search_tables$signals),
  tar_target(events, search_tables$events),
  tar_target(
    stars, build_stars(manifest, target_list, search_tables$summary, signals)
  ),

  # 7. calibration: stage 1a controls, flipped noise peaks, and injection
  #    recovery on random searched stars (one branch per star x depth)
  tar_target(
    inj_design, injection_design(search_tables$summary, cfg_inject_design)
  ),
  # One light curve per design row. Branches of inj_results map over this
  # list, so each worker task is sent ONE star's rows (~12k), never the whole
  # 1M-row cadences table (shipping that table made crew workers die).
  tar_target(inj_lcs, split_injection_lcs(cadences, inj_design),
             iteration = "list"),
  tar_target(
    inj_results, run_injection_row(inj_design, inj_lcs, cfg_calibrate),
    pattern = map(inj_design, inj_lcs)
  ),
  tar_target(
    calibration,
    calibration_table(search_tables$summary, cadences, inj_results,
                      cfg_calibrate)
  ),
  # noise threshold: flipped best-SNR distribution vs the real stars
  tar_target(
    threshold, threshold_table(search_tables$summary, stars, cfg_threshold)
  ),

  tar_target(
    threshold_camera,
    threshold_by_camera(search_tables$summary, stars, cfg_threshold)
  ),
  tar_target(camera_summary_tbl, camera_summary(stars, quality_bits)),

  # vetting after the search (plans/0013): a signal counts only if at least
  # cfg_vet$min_events of its events have data, on the real AND the flipped
  # signals. The real search is not rerun; the flipped search is repeated (top
  # peaks, with t0 and duration) because the search stored only its rank-1
  # SNR and period. These targets read cfg_search for that repeat and cfg_vet
  # for the rule; no existing table reads them.
  tar_target(
    flipped_searched, flipped_signals_one(fetched, cfg_search),
    pattern = map(fetched), iteration = "list"
  ),
  tar_target(
    flipped_signals, combine_flipped_signals(flipped_searched, search_tables$summary)
  ),
  tar_target(vet_signals, count_events_with_data(signals, events)),
  tar_target(
    vetting, vetting_star_table(stars, vet_signals, flipped_signals, cfg_vet$min_events)
  ),
  tar_target(
    vetting_summary, vetting_summary_table(vetting, threshold, cfg_vet$min_events)
  ),

  # referential checks: fails the pipeline if any rule is violated
  tar_target(
    integrity, check_integrity(sampled$tic_id, manifest, stars, signals, events)
  ),

  # 8. parquet outputs (gitignored; no upload at this stage)
  tar_target(stars_file, write_parquet_file(stars, "stars.parquet",
                                  cfg_output$data_dir),
             format = "file"),
  tar_target(signals_file, write_parquet_file(signals, "signals.parquet",
                                  cfg_output$data_dir),
             format = "file"),
  tar_target(events_file, write_parquet_file(events, "events.parquet",
                                  cfg_output$data_dir),
             format = "file"),
  tar_target(manifest_file, write_parquet_file(manifest, "manifest.parquet",
                                  cfg_output$data_dir),
             format = "file"),
  tar_target(calibration_file,
             write_parquet_file(calibration, "calibration.parquet",
                                  cfg_output$data_dir),
             format = "file"),
  tar_target(quality_bits_file,
             write_parquet_file(quality_bits, "quality_bits.parquet",
                                  cfg_output$data_dir),
             format = "file"),
  tar_target(quality_cadences_file,
             write_parquet_file(quality_cadences_for_file(quality_cadences), "quality_cadences.parquet",
                                  cfg_output$data_dir),
             format = "file"),
  tar_target(threshold_file,
             write_parquet_file(threshold, "threshold.parquet",
                                  cfg_output$data_dir),
             format = "file"),
  tar_target(vetting_file,
             write_parquet_file(vetting, "vetting.parquet", cfg_output$data_dir),
             format = "file"),
  tar_target(vetting_summary_file,
             write_parquet_file(vetting_summary, "vetting_summary.parquet",
                                  cfg_output$data_dir),
             format = "file"),
  tar_target(flipped_signals_file,
             write_parquet_file(flipped_signals, "flipped_signals.parquet",
                                  cfg_output$data_dir),
             format = "file"),
  tar_target(vet_signals_file,
             write_parquet_file(vet_signals, "vet_signals.parquet",
                                  cfg_output$data_dir),
             format = "file"),

  # 9. positive controls (plans/0011): stars with a published signal, through
  #    the SAME fetch and search functions and settings as the sample. Separate
  #    targets and tables: no sample, calibration or threshold target reads
  #    them (tests/testthat/test-control.R checks the graph). They read the
  #    threshold table only to compare their SNR with the cutoff.
  tar_target(control_claims_file, cfg_control$control_claims_file, format = "file"),
  tar_target(control_claims, read_control_claims(control_claims_file)),
  # the claims' period and prediction window checked against a machine-readable
  # source (ISSUES.md #9); a failed fetch is INDETERMINATE with its reason
  tar_target(prereg_ephemeris, fetch_prereg_ephemeris(cfg_prereg)),
  # plans/0028-prereg-redownload.md (ISSUES.md #34, #30): the same record's ZIP downloaded ONCE and kept under data/prereg/
  # (never deleted, never fetched again; sha256 and time in plans/run_log.csv). Signal B's times and any stated uncertainty are
  # read from the kept copy, so every later run is offline. prereg_ephemeris above is left as it was: it feeds the frozen forecast.
  tar_target(prereg_zip_file, prereg_zip_fetch(cfg_prereg_zip), deployment = "main"),
  tar_target(prereg_zip_json, prereg_zip_member_text(prereg_zip_file, cfg_prereg_zip$prereg_member)),
  tar_target(
    prereg_zip_tables,
    list(check = prereg_zip_check(prereg_zip_file, cfg_prereg_zip),
         fields = prereg_json_fields(prereg_zip_json$text))
  ),
  rec_out_targets("prereg_zip_tables", "prereg_zip", c("check", "fields")),
  # signal B's entry of the record (R/prereg_b.R; plans/0026 "Signal B" item 5), read from the kept copy
  tar_target(prereg_ephemeris_b, prereg_b_from_text(prereg_zip_json)),
  # the uncertainty the file states (ISSUES.md #30): per-epoch sigma for both signals and A's covariance, with a check of the one against the other
  tar_target(prereg_uncertainty, parse_prereg_uncertainty(prereg_zip_json$text, cfg_prereg_zip)),
  rec_out_targets("prereg_uncertainty", "prereg_uncertainty", c("epochs", "cov", "check", "outcome")),
  # the claimed radius against the article's supporting-data record: only the
  # ZIP that holds the radius file is fetched (size checked first), md5 checked
  tar_target(prereg_radius, fetch_prereg_radius(cfg_prereg_radius)),
  # the claim "the same dips in other years" (plans/0011, amendment): MAST says
  # which sectors observed the star in each claimed year, the QLP light curve
  # of each goes through the SAME fetch and search as the control (only the
  # sector differs), and control_verdict() judges it. Nothing here feeds the
  # sample, the cutoff or the calibration; `threshold` is read for its cutoff only.
  tar_target(other_sectors, fetch_mast_sectors_claims(control_claims, cfg_other_years)),
  tar_target(
    other_plan,
    other_years_plan(control_claims, other_sectors, cfg_other_years$other_years_provenance)
  ),
  # an empty plan (MAST failed, or no QLP sector in the claimed years) must not
  # stop the run: the branch inputs are padded to one placeholder that the
  # branch functions skip, and other_years_table() reports INDETERMINATE
  tar_target(other_tic, other_years_branch_input(other_plan$tic_id)),
  tar_target(other_sector, other_years_branch_input(other_plan$sector)),
  tar_target(
    other_fetched, fetch_reduce_sector_or_skip(other_tic, other_sector, cfg_fetch),
    pattern = map(other_tic, other_sector), iteration = "list"
  ),
  tar_target(
    other_searched, search_one_or_skip(other_fetched, cfg_search),
    pattern = map(other_fetched), iteration = "list"
  ),
  tar_target(
    other_years_tbl,
    other_years_table(other_plan, control_claims, other_fetched, other_searched,
                      other_sectors, threshold, cfg_control,
                      cfg_other_years$other_years_provenance)
  ),
  # post hoc variant (plans/0011 amendment): the same, with the segment minimum
  # counted in days instead of cadences; reported as its own claims_check row
  tar_target(other_exptime, other_years_branch_input(other_plan$exptime_s)),
  tar_target(other_ref_exptime, other_years_branch_input(other_plan$ref_exptime_s)),
  tar_target(
    other_searched_scaled,
    search_sector_scaled_or_skip(other_fetched, other_exptime, other_ref_exptime, cfg_search),
    pattern = map(other_fetched, other_exptime, other_ref_exptime), iteration = "list"
  ),
  tar_target(
    other_years_scaled_tbl,
    other_years_table(other_plan, control_claims, other_fetched, other_searched_scaled,
                      other_sectors, threshold, cfg_control,
                      cfg_other_years$other_years_provenance)
  ),
  tar_target(other_years_scaled_file,
             write_parquet_file(other_years_scaled_tbl, "other_years_scaled.parquet",
                                cfg_output$data_dir),
             format = "file"),
  tar_target(other_years_file,
             write_parquet_file(other_years_tbl, "other_years.parquet", cfg_output$data_dir),
             format = "file"),
  tar_target(
    claims_check,
    claims_vs_source(control_claims, prereg_ephemeris, prereg_radius, other_years_tbl,
                     other_years_scaled_tbl)
  ),
  tar_target(claims_check_file,
             write_parquet_file(claims_check, "claims_check.parquet",
                                cfg_output$data_dir),
             format = "file"),
  # the committed copy of the table (plans/claims_check.csv); it replaces scripts/record_claims_check.R
  tar_target(claims_check_csv,
             rec_claims_check_csv(claims_check_file, cfg_plans$plans_dir),
             format = "file"),
  # the one-word status of the table (AGREES, DISAGREES, INDETERMINATE); the verdict rows are in the CSV
  tar_target(claims_check_status_value, claims_check_status(rec_parquet(claims_check_file))),
  tar_target(control_tic, control_claims$tic_id),
  tar_target(
    control_fetched, fetch_reduce_star(control_tic, cfg_fetch),
    pattern = map(control_tic), iteration = "list"
  ),
  tar_target(
    control_searched, search_one(control_fetched, cfg_search),
    pattern = map(control_fetched), iteration = "list"
  ),
  tar_target(
    control_stellar, fetch_tic_stellar(control_tic, cfg_control),
    pattern = map(control_tic)
  ),
  tar_target(
    control_tables,
    build_control_tables(control_claims, control_fetched, control_searched,
                         control_stellar, threshold, sampled_tic, cfg_search,
                         cfg_control)
  ),
  tar_target(controls, control_tables$controls),
  tar_target(controls_file, write_parquet_file(controls, "controls.parquet",
                                               cfg_output$data_dir),
             format = "file"),
  tar_target(control_signals_file,
             write_parquet_file(control_tables$control_signals,
                                "control_signals.parquet", cfg_output$data_dir),
             format = "file"),
  tar_target(control_events_file,
             write_parquet_file(control_tables$control_events,
                                "control_events.parquet", cfg_output$data_dir),
             format = "file"),
  tar_target(
    control_vetting_tbl,
    control_vetting(controls, control_tables$control_signals,
                    control_tables$control_events, cfg_vet$min_events)
  ),
  tar_target(control_cadences_file,
             write_parquet_file(control_tables$control_cadences,
                                "control_cadences.parquet", cfg_output$data_dir),
             format = "file"),
  tar_target(control_vetting_file,
             write_parquet_file(control_vetting_tbl, "control_vetting.parquet",
                                cfg_output$data_dir),
             format = "file"),

  # 10. variable-star flag (plans/0015): a star whose real and flipped rank-1
  #     peaks are at the same period is removed from the real list and from the
  #     flipped distribution the cutoff comes from. Stored tables only
  #     (signals, flipped_signals); the one new search is the control's flipped
  #     light curve, because only its flipped best SNR was stored. These
  #     targets read cfg_vet for the rule; no existing table reads them.
  tar_target(
    variable_flags,
    variable_flag_table(signals, flipped_signals, cfg_vet$variable_flag_tol)
  ),
  tar_target(
    variable_vetting,
    variable_vetting_table(stars, variable_flags, cfg_vet$variable_flag)
  ),
  tar_target(
    variable_summary,
    variable_summary_table(variable_vetting, threshold, cfg_vet$variable_flag)
  ),
  tar_target(
    control_flipped_searched, flipped_signals_one(control_fetched, cfg_search),
    pattern = map(control_fetched), iteration = "list"
  ),
  tar_target(control_flipped, dplyr::bind_rows(control_flipped_searched)),
  tar_target(
    control_variable,
    control_variable_check(controls, control_tables$control_signals,
                           control_flipped, cfg_vet$variable_flag_tol,
                           cfg_vet$variable_flag)
  ),
  tar_target(variable_flags_file,
             write_parquet_file(variable_flags, "variable_flags.parquet",
                                cfg_output$data_dir),
             format = "file"),
  tar_target(variable_vetting_file,
             write_parquet_file(variable_vetting, "variable_vetting.parquet",
                                cfg_output$data_dir),
             format = "file"),
  tar_target(variable_summary_file,
             write_parquet_file(variable_summary, "variable_summary.parquet",
                                cfg_output$data_dir),
             format = "file"),
  tar_target(control_flipped_file,
             write_parquet_file(control_flipped, "control_flipped.parquet",
                                cfg_output$data_dir),
             format = "file"),
  tar_target(control_variable_file,
             write_parquet_file(control_variable, "control_variable.parquet",
                                cfg_output$data_dir),
             format = "file"),

  # 9b'. the report of the vetting rule against plan 0013 (plans/min_events_*.csv; it replaces
  #     scripts/record_min_events.R): reads the tables above back from their parquet files, recomputes the rule
  #     ON (at the value the plan proposes) and OFF, and writes the plan's seven tables. The control is the one
  #     of the control claims. A stored summary that is not what the stored tables give stops it.
  tar_target(
    min_events_report,
    rec_min_events_tables(
      list(stars = stars_file, signals = signals_file, threshold = threshold_file,
           vetting_summary = vetting_summary_file, vet_signals = vet_signals_file,
           flipped_signals = flipped_signals_file, controls = controls_file,
           control_signals = control_signals_file, control_events = control_events_file),
      control_claims$tic_id,
      # the rule's configured value has ONE stage, vet (a test keeps it so)
      c(cfg_min_events_report, cfg_vet["min_events"])
    )
  ),
  rec_out_targets("min_events_report", "min_events",
                  c("prediction", "decision", "baseline", "above", "named", "sides", "headline")),

  # 10b. eclipsing-binary vetting (plans/0023-eb-vetting.md): the checks of
  #      plan 0014 (S1 to S4, E1 to E4, P1 to P5; R/inspect.R) on every star
  #      above the vetted cutoff and on the positive control, one outcome per
  #      star and check (PASS, FLAG or INDETERMINATE, with its reason). Thresholds
  #      come from cfg_inspect (config.R, group `inspect`); the light curve is
  #      prepared as the search prepared it (cfg_search). Nothing upstream reads
  #      these targets, so editing a threshold outdates only them.
  tar_target(
    eb_list, eb_vet_list(vet_signals, vetting, vetting_summary, cfg_vet$min_events)
  ),
  tar_target(
    eb_sample,
    eb_vet_sample(eb_list, stars, signals, events, flipped_signals, vet_signals,
                  cadences, cfg_inspect, cfg_search)
  ),
  tar_target(
    eb_control,
    eb_vet_control(controls, control_tables$control_signals, control_tables$control_events,
                   control_fetched, control_flipped, stars, vet_signals, events,
                   cfg_inspect, cfg_search)
  ),
  tar_target(eb_stars, dplyr::bind_rows(eb_sample, eb_control)),
  tar_target(eb_checks, eb_vet_long(eb_stars, cfg_inspect)),
  tar_target(eb_summary, eb_vet_summary(eb_checks)),
  tar_target(eb_stars_file,
             write_parquet_file(eb_stars, "eb_stars.parquet", cfg_output$data_dir),
             format = "file"),
  tar_target(eb_checks_file,
             write_parquet_file(eb_checks, "eb_checks.parquet", cfg_output$data_dir),
             format = "file"),
  tar_target(eb_summary_file,
             write_parquet_file(eb_summary, "eb_summary.parquet", cfg_output$data_dir),
             format = "file"),

  # 10a. the report of the variable flag against plan 0015 (plans/variable_flag_*.csv; it replaces
  #      scripts/record_variable_flag.R): reads the tables above back from their parquet files, recomputes the
  #      flag ON and OFF, and writes the plan's seven tables. A stored table that is not what the stored
  #      signals give stops it (never a silent difference).
  tar_target(in_inspect_six_list, cfg_variable_flag_report$inspect_six_list, format = "file"),
  tar_target(
    variable_flag_report,
    rec_variable_flag_tables(
      list(stars = stars_file, signals = signals_file, threshold = threshold_file,
           flipped_signals = flipped_signals_file, variable_flags = variable_flags_file,
           variable_summary = variable_summary_file, controls = controls_file,
           control_signals = control_signals_file, control_flipped = control_flipped_file,
           control_variable = control_variable_file),
      in_inspect_six_list, control_claims$tic_id,
      # the flag switch and its tolerance have ONE stage, vet (a test keeps it so)
      c(cfg_variable_flag_report, cfg_vet[c("variable_flag", "variable_flag_tol")])
    )
  ),
  rec_out_targets("variable_flag_report", "variable_flag",
                  c("baseline", "prediction", "decision", "above", "named", "sides", "headline")),

  # 10b'. the stage and its reproduction of plan 0014 (plans/eb_vetting_*.csv; it replaces
  #       scripts/record_eb_vetting.R). The reproduction runs the six stars of plan 0014 through the SAME
  #       functions at the min_events plan 0014 examined; a difference stops the pipeline at
  #       eb_reproduction_ok (the tables are written first, so the CSV lists the differences).
  tar_target(in_inspect_six_flags, cfg_eb_reproduction$inspect_six_flags, format = "file"),
  tar_target(
    eb_vetting_tables,
    rec_eb_vetting_tables(
      list(eb_stars = eb_stars_file, eb_checks = eb_checks_file, eb_summary = eb_summary_file,
           stars = stars_file, signals = signals_file, events = events_file,
           vet_signals = vet_signals_file, flipped_signals = flipped_signals_file,
           threshold = threshold_file, cadences = cadences_file),
      in_inspect_six_flags, cfg_inspect, cfg_search, cfg_eb_reproduction$eb_repro_min_events
    )
  ),
  rec_out_targets("eb_vetting_tables", "eb_vetting", c("checks", "stars", "summary", "reproduction"),
                  prefix = "eb_out_"),
  tar_target(eb_reproduction_ok, rec_eb_reproduction_check(eb_out_reproduction)),

  # 10e. per-transit timing, a linear ephemeris and a hold-out prediction (plans/0024-transit-timing.md,
  #      ISSUES.md #26 rows B and C). Reads the light curves the control and other-years targets already
  #      hold (no fetch), prepares them as the search does, and writes plans/transit_{times,ephemeris,
  #      holdout,matches}.csv. Thresholds come from cfg_timing (config.R, group `timing`); nothing
  #      upstream reads these targets, so editing a threshold outdates them only.
  tar_target(
    timing_prepared,
    timing_prepare_all(control_fetched, control_claims, other_fetched, other_plan, cfg_search)
  ),
  tar_target(
    timing_result,
    timing_run(timing_prepared, control_claims$claimed_period_days, cfg_timing$inj_tolerance, cfg_timing)
  ),
  # TRUE when neither negative-control variant has a PASS (plan 0024 step 7); a FALSE is reported, not an error
  tar_target(timing_negative_ok, timing_negative_control_ok(timing_result$holdout)),
  rec_out_targets("timing_result", "transit", c("times", "ephemeris", "holdout", "matches")),

  # 10f. a sector epoch for a sector with too few timed transits, a settled cycle count and a negative control that is
  #      scored (plans/0025-sector-epoch.md, ISSUES.md #26 rows B and C). Reads plan 0024's times (timing_result) and the
  #      prepared sectors, and writes plans/transit_epoch_{stacks,ephemeris,holdout,matches,negative}.csv; it writes
  #      no plans/transit_*.csv of plan 0024. timing_epoch_negative_status stops the run when the negative control was
  #      not scored (a check that FAILs), and is otherwise PASS or INDETERMINATE.
  tar_target(
    timing_epoch_result,
    timing_epoch_run(timing_prepared, timing_result$times, control_claims$claimed_period_days,
                     cfg_timing$inj_tolerance, cfg_timing, cfg_timing_epoch)
  ),
  tar_target(timing_epoch_negative_status, timing_epoch_assert_negative(timing_epoch_result$negative)),
  rec_out_targets("timing_epoch_result", "transit_epoch", c("stacks", "ephemeris", "holdout", "matches", "negative")),

  # 10g. the frozen Sector 110 forecast of signal A, its backtest, and the project database (plans/0026-s110-forecast.md,
  #      ISSUES.md #27). Reads plans 0024 and 0025's tables and the pre-registered times; nothing here is fetched.
  #      forecast_freeze_files writes plans/forecast_s110.{csv,sha256} once (the freeze) and afterwards only checks the hash
  #      (a mismatch stops the run); forecast_freeze_status reports drift of the current code from the frozen file;
  #      forecast_db is the single writer of data/astro.duckdb, rebuilt on every run.
  tar_target(
    forecast_in,
    forecast_inputs(timing_prepared, timing_result$times, timing_epoch_result$stacks,
                    control_claims$claimed_period_days, cfg_timing$inj_tolerance, cfg_timing)
  ),
  tar_target(
    forecast_fit_all,
    {
      e <- forecast_fit(forecast_in, sort(forecast_in$seeds$sector), control_claims$claimed_period_days,
                        cfg_timing$inj_tolerance, cfg_timing, cfg_timing_epoch)
      forecast_assert_fit_matches(e, timing_epoch_result$ephemeris, "all")
      e
    }
  ),
  tar_target(
    forecast_fit_bt,
    {
      e <- forecast_fit(forecast_in, cfg_forecast$forecast_backtest_fit_sectors, control_claims$claimed_period_days,
                        cfg_timing$inj_tolerance, cfg_timing, cfg_timing_epoch)
      forecast_assert_fit_matches(e, timing_epoch_result$ephemeris, sprintf("holdout_s%d", cfg_forecast$forecast_backtest_held_sector))
      e
    }
  ),
  tar_target(
    forecast_fwd,
    forecast_forward(forecast_fit_all, prereg_ephemeris, control_claims$tic_id[1], cfg_forecast$forecast_signal, cfg_forecast)
  ),
  tar_target(forecast_table, forecast_frozen_table(forecast_fwd, control_claims$tic_id[1], cfg_forecast$forecast_signal, cfg_forecast)),
  tar_target(
    forecast_freeze_files,
    {
      stem <- file.path(cfg_plans$plans_dir, cfg_forecast$forecast_frozen_stem)
      forecast_freeze(forecast_table, paste0(stem, ".csv"), paste0(stem, ".sha256"), cfg_forecast,
                      s110_cached = forecast_s110_cached(cfg_output$data_dir, cfg_fetch$sector, cfg_forecast))$files
    },
    format = "file"
  ),
  tar_target(forecast_freeze_status, forecast_freeze(forecast_table, forecast_freeze_files[1], forecast_freeze_files[2], cfg_forecast)),
  tar_target(forecast_frozen, forecast_read_frozen(forecast_freeze_files[1], forecast_freeze_files[2])),
  # The AMENDED freeze (owner decision 2026-11-23; plans/0026 dated note; GitHub #30, #31): the forecast above, frozen in
  # plans/forecast_s110.{csv,sha256} on 2026-11-09, used a component alignment that put the aliases on different transits.
  # The corrected forecast is frozen in its own file with its own hash, written once through the same forecast_freeze() path,
  # before the deadline and only while no Sector 110 data is cached. The original is never modified: it is still verified
  # on every run, its drift from the corrected code is plans/forecast_drift.csv, and the database labels it superseded.
  tar_target(
    forecast_amended_files,
    {
      stem <- file.path(cfg_plans$plans_dir, cfg_forecast$forecast_amended_stem)
      forecast_freeze(forecast_table, paste0(stem, ".csv"), paste0(stem, ".sha256"), cfg_forecast,
                      s110_cached = forecast_s110_cached(cfg_output$data_dir, cfg_fetch$sector, cfg_forecast))$files
    },
    format = "file"
  ),
  tar_target(forecast_amended_status, forecast_freeze(forecast_table, forecast_amended_files[1], forecast_amended_files[2], cfg_forecast)),
  tar_target(forecast_amended_frozen, forecast_read_frozen(forecast_amended_files[1], forecast_amended_files[2])),
  tar_target(
    forecast_s98_epoch,
    forecast_sector_epoch(timing_prepared, control_claims$claimed_period_days, cfg_timing$inj_tolerance,
                          cfg_forecast$forecast_backtest_held_sector, cfg_timing, cfg_timing_epoch)
  ),
  tar_target(
    forecast_bt,
    forecast_backtest(forecast_fit_bt, timing_result$times, forecast_s98_epoch, cfg_forecast$forecast_backtest_held_sector,
                      control_claims$tic_id[1], cfg_forecast$forecast_signal, cfg_forecast)
  ),
  # PASS / FAIL / INDETERMINATE: the backtest's observed times moved by half a period (as pre-registered), and by a multiple
  # of the backtest's own predictive sd (GitHub #30 finding 4), must be scored FAIL. A backtest PASS needs both to have
  # gone red: forecast_bt_gated withdraws it otherwise (GitHub #31 finding 2); the tables and the database use the gated one.
  tar_target(
    forecast_shift_status,
    forecast_shift_check(forecast_fit_bt, timing_result$times, forecast_s98_epoch, cfg_forecast$forecast_backtest_held_sector,
                         control_claims$tic_id[1], cfg_forecast$forecast_signal, cfg_forecast)
  ),
  tar_target(
    forecast_shift_sd_status,
    forecast_shift_check_sd(forecast_fit_bt, timing_result$times, forecast_s98_epoch, cfg_forecast$forecast_backtest_held_sector,
                            control_claims$tic_id[1], cfg_forecast$forecast_signal, cfg_forecast)
  ),
  tar_target(
    forecast_bt_gated,
    forecast_backtest_gate(forecast_bt, forecast_shift_table(list(forecast_shift_status, forecast_shift_sd_status)))
  ),
  tar_target(
    forecast_bt_tables,
    list(forecasts = forecast_bt_gated$forecasts, components = forecast_bt_gated$components,
         observations = forecast_bt_gated$observations, scores = forecast_bt_gated$scores)
  ),
  rec_out_targets("forecast_bt_tables", "forecast_backtest", c("forecasts", "components", "observations", "scores")),
  tar_target(
    forecast_report,
    list(drift = forecast_drift_table(list(forecast_freeze_status, forecast_amended_status)),
         checks = forecast_checks_table(forecast_freeze_status, forecast_amended_status,
                                        list(forecast_shift_status, forecast_shift_sd_status)))
  ),
  rec_out_targets("forecast_report", "forecast", c("drift", "checks")),
  # 10h. signal B (11.13 d): the search with A masked, the detection gate, and a forecast in its own frozen file only when
  #      the gate passes (plans/0026 "Signal B"; ISSUES.md #34). plans/forecast_s110.csv (A) is never touched: A's freeze
  #      predates B. signal_b_freeze_files writes plans/forecast_s110_b.{csv,sha256} once and afterwards only checks the hash
  #      (a mismatch stops the run); with no forecast it returns no files, and plans/signal_b_{search,outcome}.csv record
  #      each sector's peak, the gate and the outcome either way.
  tar_target(signal_b_cutoff_snr, signal_b_cutoff(threshold, cfg_control$control_cutoff_metric)),
  tar_target(
    signal_b_search_result,
    signal_b_search(timing_prepared, forecast_aliases(forecast_fit_all, cfg_forecast), control_claims$claimed_period_days,
                    cfg_timing$inj_tolerance, signal_b_cutoff_snr, cfg_search, cfg_signal_b)
  ),
  tar_target(
    signal_b_fc,
    signal_b_forecast(signal_b_search_result, control_claims$tic_id[1], cfg_signal_b$signal_b_period_d,
                      cfg_timing$inj_tolerance, cfg_timing, cfg_timing_epoch, cfg_forecast, cfg_signal_b)
  ),
  tar_target(signal_b_stem, file.path(cfg_plans$plans_dir, cfg_signal_b$signal_b_frozen_stem)),
  tar_target(
    signal_b_freeze_files,
    signal_b_freeze(signal_b_fc$table, paste0(signal_b_stem, ".csv"), paste0(signal_b_stem, ".sha256"), cfg_forecast,
                    s110_cached = forecast_s110_cached(cfg_output$data_dir, cfg_fetch$sector, cfg_forecast))$files,
    format = "file"
  ),
  tar_target(
    signal_b_freeze_status,
    signal_b_freeze(signal_b_fc$table, paste0(signal_b_stem, ".csv"), paste0(signal_b_stem, ".sha256"), cfg_forecast)
  ),
  tar_target(
    signal_b_frozen,
    if (length(signal_b_freeze_files) == 2L) forecast_read_frozen(signal_b_freeze_files[1], signal_b_freeze_files[2]) else list()
  ),
  tar_target(
    signal_b_report,
    list(search = signal_b_search_result$table,
         outcome = signal_b_outcome_table(signal_b_search_result, signal_b_fc, signal_b_freeze_status, cfg_signal_b))
  ),
  rec_out_targets("signal_b_report", "signal_b", c("search", "outcome")),
  # 10h'. the POST HOC Sector 110 forecast of signal B (plans/0036-b-forecast-posthoc.md; GitHub #21). Plan 0026's gate failed, so
  #       signal_b_outcome.csv says "no B forecast" and is never touched; this forecast is made after that, from the same
  #       search with the gate's verdict set aside, beside the pre-registered record's B times (plans/prereg_uncertainty_epochs.csv)
  #       and ExoFOP's TOI 7930.01 (plans/exofop_rows.csv), both read from their committed tables, so nothing is fetched. The three
  #       are frozen once in plans/forecast_s110_b_posthoc.{csv,sha256} through forecast_freeze() with the cached-data probe (refused
  #       when Sector 110 data is cached or undecidable, and after the deadline); every row says "post hoc". bph_report writes
  #       plans/signal_b_posthoc_{outcome,comparison,components}.csv. The target names are short (bph_) so they never shadow a function.
  tar_target(bph_exofop_file, rec_path(cfg_plans$plans_dir, cfg_b_posthoc$b_posthoc_exofop_stem), format = "file"),
  tar_target(bph_prereg_file, rec_path(cfg_plans$plans_dir, cfg_b_posthoc$b_posthoc_prereg_stem), format = "file"),
  tar_target(
    bph_ours,
    b_posthoc_ours(signal_b_search_result, control_claims$tic_id[1], cfg_signal_b$signal_b_period_d, cfg_timing$inj_tolerance,
                   cfg_timing, cfg_timing_epoch, cfg_forecast, cfg_signal_b)
  ),
  tar_target(bph_prereg, b_posthoc_prereg_forward(bph_prereg_file, control_claims$tic_id[1], cfg_forecast, cfg_signal_b)),
  tar_target(bph_exofop, b_posthoc_exofop_forward(bph_exofop_file, control_claims$tic_id[1], cfg_b110, cfg_forecast, cfg_signal_b)),
  tar_target(
    bph_table,
    b_posthoc_frozen_table(list(ours = bph_ours, prereg = bph_prereg, exofop = bph_exofop), control_claims$tic_id[1],
                           cfg_signal_b$signal_b_signal, cfg_forecast, cfg_signal_b, cfg_b_posthoc)
  ),
  tar_target(bph_stem, file.path(cfg_plans$plans_dir, cfg_b_posthoc$b_posthoc_stem)),
  tar_target(
    bph_freeze_files,
    b_posthoc_freeze(bph_table, paste0(bph_stem, ".csv"), paste0(bph_stem, ".sha256"), cfg_forecast,
                     s110_cached = forecast_s110_cached(cfg_output$data_dir, cfg_fetch$sector, cfg_forecast))$files,
    format = "file"
  ),
  tar_target(bph_freeze_status, b_posthoc_freeze(bph_table, paste0(bph_stem, ".csv"), paste0(bph_stem, ".sha256"), cfg_forecast)),
  tar_target(
    bph_frozen,
    if (length(bph_freeze_files) == 2L) b_posthoc_read_frozen(bph_freeze_files[1], bph_freeze_files[2], cfg_b_posthoc) else list()
  ),
  tar_target(
    bph_report,
    b_posthoc_report_tables(list(ours = bph_ours, prereg = bph_prereg, exofop = bph_exofop), signal_b_search_result, bph_frozen,
                            bph_freeze_status, cfg_forecast, cfg_b_posthoc)
  ),
  rec_out_targets("bph_report", "signal_b_posthoc", c("outcome", "comparison", "components")),
  # 10g'. the forecast history (plans/0029-forecast-history.md, GitHub #20): the recomputed forward forecast, recorded at the
  #       point in time of each run that changed the forecast or anything it is made from. forecast_history_file is the ONLY
  #       caller of forecast_history_append(); forecast_db gets the rows through it (so targets runs it after the append).
  #       Every stamp reaches it as a tracked argument: the cfg_* lists upstream of forecast_table (settings_hash), the code hash,
  #       the inputs table, default.nix (env_file) and the hash the frozen file is verified against; being a file target, an
  #       out-of-band change to either CSV makes it outdated, so the current state is re-recorded.
  tar_target(env_file, "default.nix", format = "file"),
  tar_target(
    forecast_history_code,
    forecast_history_code_hash(FORECAST_HISTORY_CODE_ROOTS),
    cue = tar_cue(mode = "always"),
    deployment = "main"
  ),
  tar_target(
    forecast_history_inputs,
    forecast_history_collect_inputs(timing_prepared, control_claims, control_claims_file, prereg_ephemeris, cfg_fetch, cfg_prereg)
  ),
  tar_target(
    forecast_history_file,
    forecast_history_append(
      forecast_table, forecast_fwd$components, forecast_history_code,
      settings = list(cfg_control = cfg_control, cfg_fetch = cfg_fetch, cfg_forecast = cfg_forecast, cfg_other_years = cfg_other_years,
                      cfg_prereg = cfg_prereg, cfg_search = cfg_search, cfg_timing = cfg_timing, cfg_timing_epoch = cfg_timing_epoch),
      inputs = forecast_history_inputs, env_file = env_file, frozen_sha256 = forecast_amended_status$sha256,
      tol = cfg_forecast$forecast_drift_tol_d,
      history_csv = rec_path(cfg_plans$plans_dir, cfg_forecast_history$history_stem),
      sources_csv = rec_path(cfg_plans$plans_dir, cfg_forecast_history$history_sources_stem)
    ),
    format = "file",
    deployment = "main"
  ),
  tar_target(
    forecast_db,
    forecast_db_write(s110_add_tables(b_posthoc_add_tables(forecast_tables(forecast_amended_frozen, forecast_bt_gated, control_claims$tic_id[1], cfg_forecast$forecast_signal, cfg_forecast,
                                      superseded = forecast_frozen, extra = exofop_frozen,
                                      frozen_b = if (length(signal_b_frozen) > 0L) signal_b_frozen, cfg_b = cfg_signal_b,
                                      prereg_b = prereg_ephemeris_b, prereg_unc = prereg_uncertainty,
                                      history = forecast_history_read(forecast_history_file)),
                                      bph_frozen, cfg_forecast, cfg_b_posthoc),
                                      s110_scored, s110_observed, cfg_forecast),
                      file.path(cfg_output$data_dir, cfg_forecast$forecast_db_file)),
    format = "file",
    cue = tar_cue(mode = "always")
  ),

  # 10i. a cutoff for confirming one named period, with a stated false-alarm rate (plans/0030-confirm-cutoff.md; GitHub #21).
  #      The eligible Sector 98 stars (search status ok, no variable flag, not a positive-control star) are split in two halves;
  #      each gets one seeded named period in 10 to 12.5 d (cfg_confirm); confirm_stats computes, per star, the statistic z of
  #      R/confirm.R (the named period's best SNR against the same star's other windows) and, for check stars, the same with a
  #      box injected at each depth. confirm_cutoffs derives the cutoff on the derivation half and checks its false-alarm rate
  #      on the other half, overall and per brightness class; confirm_gate() and confirm_prereg_read() are defined and tested
  #      but no target calls them. Nothing upstream reads the survey cutoff, any control setting or the control stars'
  #      light curves (tests/testthat/test-confirm.R checks the graph); nothing downstream is read by an earlier stage.
  tar_target(confirm_claims_file, cfg_confirm$control_claims_file, format = "file"),
  tar_target(confirm_exclude, read_control_claims(confirm_claims_file)$tic_id),
  tar_target(confirm_ids, confirm_eligible(stars, variable_flags, confirm_exclude, cfg_confirm)),
  # one light curve per star (as split_injection_lcs() does), so no worker is sent the whole cadences table
  tar_target(confirm_lcs, split_injection_lcs(cadences, confirm_ids), iteration = "list"),
  tar_target(
    confirm_stats,
    confirm_stats_one(confirm_ids, confirm_lcs, cfg_search, cfg_calibrate, cfg_confirm),
    pattern = map(confirm_ids, confirm_lcs)
  ),
  tar_target(confirm_cutoffs, confirm_cutoffs_tables(confirm_stats, confirm_ids, cfg_confirm, cfg_search)),
  tar_target(confirm_verdict, confirm_verdict_row(confirm_cutoffs$cutoffs)),
  tar_target(
    confirm_tables,
    list(stats = confirm_stats, cutoffs = confirm_cutoffs$cutoffs, by_camera = confirm_cutoffs$by_camera,
         power = confirm_cutoffs$power)
  ),
  rec_out_targets("confirm_tables", "confirm", c("stats", "cutoffs", "by_camera", "power"), na = "NA"),

  # 10i-b. the same cutoff with a capped spread, on fresh sectors (plans/0031-confirm-cap.md; GitHub #21). Plan 0030's targets
  #      above are not changed (they stay the record of the "undefined" rule). Part B (cutoffs of record): for each sector of
  #      cfg_confirm_fresh$confirm_fresh_sectors a random sample of its QLP target list (never a claimed star or a Sector 98
  #      sample star) is fetched, prepared with the segment minimum scaled to the cadence, and the cutoff and its held-out check are
  #      made as in plan 0030 with z following cfg_confirm_fresh$confirm_spread_rule. Part A (post hoc, never usable): the cap
  #      applied to plan 0030's committed Sector 98 statistics. Nothing upstream reads the survey cutoff or a control setting,
  #      and no target calls the gate (tests/testthat/test-confirm-fresh.R checks the graph).
  # the claims file's stars are excluded through targets of this plan's own (plan 0030's confirm_exclude is not an ancestor)
  tar_target(confirm_fresh_claims_file, cfg_confirm$control_claims_file, format = "file"),
  tar_target(confirm_fresh_exclude, read_control_claims(confirm_fresh_claims_file)$tic_id),
  confirm_fresh_sector_targets(CFG_CONFIRM_FRESH$confirm_fresh_sectors),
  tar_target(confirm_fresh_stars, confirm_fresh_stacked$stars),
  tar_target(confirm_fresh_removed, confirm_fresh_stacked$removed),
  # one fetch per star (a failure is a recorded status); branches, so no worker receives a whole sector
  tar_target(
    confirm_fresh_fetched, confirm_fresh_fetch_one(confirm_fresh_stars, cfg_fetch),
    pattern = map(confirm_fresh_stars), iteration = "list"
  ),
  tar_target(
    confirm_fresh_prep, confirm_fresh_prep_one(confirm_fresh_fetched, cfg_search, cfg_confirm_fresh),
    pattern = map(confirm_fresh_fetched)
  ),
  tar_target(confirm_fresh_status, confirm_fresh_sector_status(confirm_fresh_prep, cfg_confirm_fresh)),
  tar_target(confirm_fresh_ids, confirm_fresh_eligible(confirm_fresh_prep, confirm_fresh_status, cfg_confirm)),
  tar_target(confirm_fresh_lcs, confirm_fresh_lc_list(confirm_fresh_fetched, confirm_fresh_ids), iteration = "list"),
  tar_target(
    confirm_fresh_stats,
    confirm_fresh_stats_one(confirm_fresh_ids, confirm_fresh_lcs, cfg_search, cfg_calibrate, cfg_confirm, cfg_confirm_fresh),
    pattern = map(confirm_fresh_ids, confirm_fresh_lcs)
  ),
  tar_target(
    confirm_fresh_cutoffs,
    confirm_fresh_cutoff_tables(confirm_fresh_stats, confirm_fresh_ids, confirm_fresh_prep, confirm_fresh_removed, cfg_confirm,
                                cfg_confirm_fresh, cfg_search)
  ),
  tar_target(
    confirm_fresh_tables,
    list(stats = confirm_fresh_stats, cutoffs = confirm_fresh_cutoffs$cutoffs, by_camera = confirm_fresh_cutoffs$by_camera,
         power = confirm_fresh_cutoffs$power, report = confirm_fresh_cutoffs$report, fetch = confirm_fresh_prep)
  ),
  rec_out_targets("confirm_fresh_tables", "confirm_fresh", c("stats", "cutoffs", "by_camera", "power", "report", "fetch"), na = "NA"),
  # Part A: plan 0030's committed statistics and class bounds (files), recomputed with the cap; no light curve is read
  tar_target(confirm_posthoc_stats_file, rec_path(cfg_plans$plans_dir, "confirm_stats"), format = "file"),
  tar_target(confirm_posthoc_cutoffs_file, rec_path(cfg_plans$plans_dir, "confirm_cutoffs"), format = "file"),
  tar_target(
    confirm_posthoc,
    confirm_posthoc_tables(confirm_posthoc_stats_file, confirm_posthoc_cutoffs_file, cfg_confirm, cfg_search, cfg_confirm_fresh,
                           "post hoc: rule chosen after seeing these stars")
  ),
  rec_out_targets("confirm_posthoc", "confirm_posthoc", c("cutoffs", "power"), na = "NA"),

  # 10j. a pre-registered test of signal B (TOI 7930.01, 11.13 d) in Sector 110 (plans/0032-b-s110-test.md; GitHub #21, #11 item 2).
  #      DEFINED, NOT BUILT: Sector 110 has no QLP target list yet (it 404s), and nothing here may be run with tar_make() until
  #      step 2 is due. Catalogue: B's and A's ExoFOP rows are read by code from plans/exofop_rows.csv.
  #      Step 2 (the null; TIC 4206066 is removed from the fetch list): the Sector 110 target list, a seeded sample of
  #      cfg_b110$b110_n stars without a claims-file star, fetched and prepared as plan 0031 does, the comb mask (2/7 of each
  #      star's named period) applied to the raw cadences, the statistic, and the cutoff derived and checked within each stratum
  #      of the spread (capped / not capped). Step 3 (B's own light curve): every target is behind b110_step3_path() or
  #      b110_prereg_read(), which refuse while the committed switch cfg_b110$b110_step3 is FALSE, so one tar_make() cannot
  #      compute both steps; step 3 reads the COMMITTED cutoff table (hash-checked by the unchanged confirm_gate()), none of
  #      step 2's computed targets. Nothing upstream reads the survey cutoff, signal B's search or the Sector 98 sample
  #      (tests/testthat/test-b110.R checks the graph).
  tar_target(b110_exofop_file, rec_path(cfg_plans$plans_dir, "exofop_rows"), format = "file"),
  tar_target(b110_ex, b110_exofop_read(b110_exofop_file, cfg_b110)),
  # step 2
  tar_target(
    b110_listfile,
    download_target_list(sprintf(cfg_confirm_fresh$confirm_target_list_pattern, cfg_b110$b110_sector), cfg_list_file$data_dir),
    format = "file"
  ),
  tar_target(b110_list, read_target_list(b110_listfile)),
  tar_target(b110_sample, b110_fetch_list(b110_list, confirm_fresh_exclude, b110_ex, cfg_b110, cfg_confirm_fresh)),
  tar_target(b110_star_table, b110_stars(b110_sample, cfg_b110)),
  tar_target(
    b110_fetched, confirm_fresh_fetch_one(b110_star_table, cfg_fetch),
    pattern = map(b110_star_table), iteration = "list"
  ),
  tar_target(
    b110_prep, confirm_fresh_prep_one(b110_fetched, cfg_search, cfg_confirm_fresh),
    pattern = map(b110_fetched)
  ),
  tar_target(b110_status, confirm_fresh_sector_status(b110_prep, b110_cfg_fresh(cfg_confirm_fresh, cfg_b110))),
  tar_target(b110_cand, confirm_fresh_eligible(b110_prep, b110_status, cfg_confirm)),
  tar_target(b110_draws, b110_ids(b110_cand, cfg_b110)),
  tar_target(b110_lcs, confirm_fresh_lc_list(b110_fetched, b110_draws), iteration = "list"),
  tar_target(
    b110_stats,
    b110_stats_one(b110_draws, b110_lcs, b110_ex, cfg_search, cfg_calibrate, cfg_confirm, cfg_confirm_fresh, cfg_b110, cfg_signal_b),
    pattern = map(b110_draws, b110_lcs)
  ),
  tar_target(
    b110_cutres,
    b110_cutoff_tables(b110_stats, b110_prep, b110_status, b110_gate_cfg(cfg_confirm, cfg_b110), cfg_confirm_fresh, cfg_search,
                       cfg_b110$b110_sector)
  ),
  tar_target(
    b110_tables,
    list(stats = b110_stats, cutoffs = b110_cutres$cutoffs, by_camera = b110_cutres$by_camera, power = b110_cutres$power,
         report = b110_cutres$report, fetch = b110_prep)
  ),
  rec_out_targets("b110_tables", "b110", c("stats", "cutoffs", "by_camera", "power", "report", "fetch"), na = "NA"),
  # step 3 (switched off: cfg_b110$b110_step3 is FALSE until the commit after step 2 is pushed)
  tar_target(
    b110_prereg_file, b110_step3_path(cfg_b110, cfg_plans$plans_dir, paste0(cfg_b110$b110_prereg_stem, ".csv")), format = "file"
  ),
  tar_target(
    b110_prereg_sha_file, b110_step3_path(cfg_b110, cfg_plans$plans_dir, paste0(cfg_b110$b110_prereg_stem, ".sha256")), format = "file"
  ),
  tar_target(b110_cutoffs_file, b110_step3_path(cfg_b110, cfg_plans$plans_dir, "b110_cutoffs.csv"), format = "file"),
  tar_target(b110_report_file, b110_step3_path(cfg_b110, cfg_plans$plans_dir, "b110_report.csv"), format = "file"),
  tar_target(b110_result_path, b110_step3_path(cfg_b110, cfg_plans$plans_dir, "b110_result.csv")),
  tar_target(b110_prereg, b110_prereg_read(cfg_b110, b110_prereg_file, b110_prereg_sha_file, b110_result_path)),
  tar_target(b110_b_lc, b110_b_fetch(b110_prereg, b110_ex, cfg_fetch, cfg_b110)),
  tar_target(
    b110_b_obs, b110_b_observe(b110_b_lc, b110_ex, cfg_forecast, cfg_search, cfg_confirm, cfg_confirm_fresh, cfg_signal_b, cfg_b110)
  ),
  tar_target(
    b110_result,
    b110_decide(b110_b_obs$obs, b110_b_obs$b, confirm_cutoffs_read(b110_cutoffs_file), b110_prereg, b110_ex,
                b110_gate_cfg(cfg_confirm, cfg_b110), cfg_b110, cfg_search, b110_pooled_read(b110_report_file))
  ),
  tar_target(out_b110_result, confirm_gate_write(b110_result$table, b110_result_path), format = "file"),

  # 10k. the Sector 110 scoring of signal A (plans/0037-s110-scoring.md; GitHub #11 item 1). Switched off: while
  #      cfg_s110$s110_score is FALSE every target here returns "off", fetches nothing and writes nothing (forecast_db gets no row).
  #      Switched on: TIC 4206066's QLP Sector 110 light curve by the existing fetch path, timed on a prepared list of its own
  #      (never added to other_plan or timing_prepared, so signal B's search cannot see it), observations matched to the cycles of
  #      the fit `all`, and every source of record (the amended frozen file, exofop, prereg with its stated sigma) scored by the
  #      unchanged forecast_score_all() (the log score of record is the exact one, plan 0037 note of 2026-12-03). Switched on, the
  #      fetch still waits until the release probe's last logged row says present. The probe's log is a tracked file target
  #      (s110_watch_file), so a new row invalidates s110_lc and what follows it (a test reads the graph). No B-period target is
  #      downstream of these (tests/testthat/test-s110-score.R checks the graph).
  tar_target(s110_watch_file, file.path(cfg_plans$plans_dir, paste0(cfg_s110$s110_watch_stem, ".csv")), format = "file"),
  tar_target(s110_lc, s110_fetch(control_claims$tic_id[1], cfg_s110, cfg_fetch, cfg_forecast, s110_watch_file)),
  tar_target(
    s110_timed,
    s110_time(s110_lc, control_fetched[[1]], control_claims$claimed_period_days, cfg_timing$inj_tolerance,
              as.integer(cfg_forecast$forecast_s110_sector), cfg_search, cfg_timing, cfg_timing_epoch)
  ),
  tar_target(
    s110_observed,
    s110_observations(s110_timed, forecast_fit_all, control_claims$tic_id[1], cfg_forecast$forecast_signal, cfg_forecast,
                      forecast_amended_frozen$forecasts$example[1])
  ),
  tar_target(s110_sources_tbl, s110_sources(forecast_amended_frozen, exofop_frozen, prereg_uncertainty, cfg_forecast)),
  tar_target(s110_scored, s110_score(s110_sources_tbl, s110_observed, forecast_fit_all$period, cfg_forecast)),
  tar_target(s110_reweighted, s110_reweight(s110_sources_tbl, s110_observed, cfg_forecast, cfg_s110)),
  tar_target(s110_sensitive, s110_sensitivity(s110_sources_tbl, s110_observed, forecast_fit_all$period, cfg_forecast)),
  tar_target(
    out_s110,
    s110_write_tables(list(scored = s110_scored, observed = s110_observed, reweight = s110_reweighted, sensitivity = s110_sensitive),
                      cfg_plans$plans_dir, cfg_s110),
    format = "file"
  ),
  # 10k'. the post hoc B rows (plan 0036's frozen forecast), only after plan 0032 step 3: s110_bph_gate refuses while
  #       cfg_s110$s110_b_posthoc_score is FALSE and while step 3's result file is absent. B's light curve is step 3's own fetch
  #       (b110_b_lc), never a target of 10k; every row says post hoc, in its own file.
  tar_target(s110_bph_gate, s110_b_posthoc_check(cfg_s110, file.path(cfg_plans$plans_dir, cfg_s110$s110_b110_result_file))),
  tar_target(
    s110_bph_timed,
    s110_bph_time(s110_bph_gate, b110_b_lc, b110_ex, control_fetched[[1]], cfg_timing$inj_tolerance, cfg_search, cfg_timing,
                  cfg_timing_epoch, cfg_signal_b, cfg_forecast)
  ),
  tar_target(s110_bph_scored, s110_bph_score(s110_bph_timed, bph_frozen, cfg_forecast, cfg_signal_b, cfg_b_posthoc)),
  tar_target(out_s110_bph, s110_bph_write(s110_bph_scored, cfg_plans$plans_dir, cfg_s110), format = "file"),

  # 10h. the ExoFOP-TESS request (plans/0027-exofop-request.md, ISSUES.md #35): at most three GETs, each made once, by
  #      code, cached under data/exofop/ (a rerun reads the cache) and logged in plans/run_log.csv with the reply's
  #      sha256. Request 0 is the help page, request 1 the target record, request 2 (the TOI table) only when request 1 got a
  #      reply that settled nothing. The reply is untrusted data, read only by the committed parser (R/exofop.R). The
  #      outcome is FOUND, NOT_A_TOI or INDETERMINATE (with its reason). When FOUND, the exofop forecast of Sector 110 is
  #      computed with plan 0026's formula (one component, weight 1, unscaled) and frozen in its OWN write-once file
  #      plans/forecast_s110_exofop.{csv,sha256} (plans/forecast_s110.csv is not touched); forecast_db carries both.
  tar_target(
    exofop_help_file,
    exofop_fetch_cached(cfg_exofop$exofop_help_url, exofop_paths(cfg_exofop)$help, cfg_exofop, "help"),
    deployment = "main"
  ),
  # request 0b: the page linked as cfg_exofop$exofop_functions_link_text from request 0's reply; its address is read from that
  # reply by code and resolved against the front page (same site only), never typed
  tar_target(exofop_functions_link, exofop_link_url(exofop_read_reply(exofop_help_file), cfg_exofop$exofop_functions_link_text,
                                                    cfg_exofop$exofop_help_url)),
  tar_target(
    exofop_functions_file,
    exofop_fetch_cached(exofop_functions_link$url, exofop_paths(cfg_exofop)$functions, cfg_exofop, "functions",
                        max_bytes = cfg_exofop$exofop_max_bytes),
    deployment = "main"
  ),
  tar_target(
    exofop_documented,
    exofop_documented_urls(exofop_read_reply(exofop_functions_file), exofop_functions_link$url)
  ),
  tar_target(
    exofop_target_file,
    exofop_fetch_cached(exofop_target_url_for(control_claims$tic_id[1], cfg_exofop), exofop_paths(cfg_exofop)$target,
                        cfg_exofop, "target"),
    deployment = "main"
  ),
  tar_target(
    exofop_target_result,
    exofop_classify(exofop_target_file, exofop_read_reply(exofop_target_file), "target", control_claims$tic_id[1],
                    control_claims$claimed_period_days[1], cfg_timing$inj_tolerance, cfg_exofop, cfg_forecast$forecast_btjd_offset)
  ),
  tar_target(
    exofop_toi_file,
    if (exofop_need_toi_table(exofop_target_file, exofop_target_result)) {
      exofop_fetch_cached(cfg_exofop$exofop_toi_table_url, exofop_paths(cfg_exofop)$toi_table, cfg_exofop, "toi_table",
                          max_bytes = cfg_exofop$exofop_max_bytes)
    },
    deployment = "main"
  ),
  tar_target(
    exofop_toi_result,
    if (!is.null(exofop_toi_file)) {
      exofop_classify(exofop_toi_file, exofop_read_reply(exofop_toi_file), "toi_table", control_claims$tic_id[1],
                      control_claims$claimed_period_days[1], cfg_timing$inj_tolerance, cfg_exofop,
                      cfg_forecast$forecast_btjd_offset)
    }
  ),
  tar_target(exofop_result, exofop_combine(exofop_target_result, exofop_toi_result)),
  tar_target(
    exofop_tables,
    list(rows = exofop_result$rows,
         outcome = exofop_outcome_table(exofop_result, list(exofop_help_file, exofop_functions_file, exofop_target_file, exofop_toi_file),
                                        exofop_logged_fetches(cfg_exofop)),
         urls = exofop_documented,
         requests = exofop_request_table(
           list(help = exofop_help_file, functions = exofop_functions_file, target = exofop_target_file, toi_table = exofop_toi_file),
           list(help = cfg_exofop$exofop_help_url, functions = exofop_functions_link$url, target = exofop_target_url_for(control_claims$tic_id[1], cfg_exofop),
                toi_table = cfg_exofop$exofop_toi_table_url),
           exofop_logged_fetches(cfg_exofop)))
  ),
  rec_out_targets("exofop_tables", "exofop", c("rows", "outcome", "urls", "requests")),
  tar_target(
    exofop_fwd,
    exofop_forward(exofop_result$chosen, forecast_fit_all, control_claims$tic_id[1], cfg_forecast$forecast_signal, cfg_forecast)
  ),
  # the freeze of the exofop forecast: written once when FOUND (before the deadline, and before any Sector 110 data
  # is public), afterwards only its hash is checked; nothing is written when the outcome is not FOUND
  tar_target(
    exofop_freeze_files,
    if (isTRUE(exofop_fwd$ok)) {
      stem <- file.path(cfg_plans$plans_dir, cfg_exofop$exofop_frozen_stem)
      forecast_freeze(forecast_frozen_table(exofop_fwd, control_claims$tic_id[1], cfg_forecast$forecast_signal, cfg_forecast),
                      paste0(stem, ".csv"), paste0(stem, ".sha256"), cfg_forecast,
                      s110_cached = forecast_s110_cached(cfg_output$data_dir, cfg_fetch$sector, cfg_forecast))$files
    } else {
      character()
    },
    format = "file"
  ),
  tar_target(
    exofop_frozen,
    if (length(exofop_freeze_files) == 2L) forecast_read_frozen(exofop_freeze_files[1], exofop_freeze_files[2])
  ),

  # 10c. cross-star findings on the undocumented QUALITY bits (they replace scripts/flag_findings.R). Reads the stored quality
  #      cadences, stars and per-bit accounting; written with NA as the text "NA", as before.
  tar_target(
    quality_flag_findings,
    rec_quality_flag_tables(
      list(quality_cadences = quality_cadences_file, stars = stars_file, quality_bits = quality_bits_file),
      cfg_quality_findings
    )
  ),
  #      They are written to plans/quality_flag_{findings,by_camera}_<stage>.csv (stage: quality_flag_stage in
  #      config.R); the unsuffixed stage 1b files are frozen evidence (FROZEN_EVIDENCE; issues/0005).
  rec_out_targets("quality_flag_findings", "quality_flag", c("findings", "by_camera"), na = "NA",
                  suffix = quote(cfg_quality_findings$quality_flag_stage)),

  # 11. stellar radius and verdict for one star (plans/0016, ISSUES.md #17):
  #     TIC row, Gaia DR3 (id, parameters, variability tables) and the ExoFOP
  #     TOI / CTOI tables, all read by code. A failed request is a status with
  #     its reason (INDETERMINATE), never "not in the catalogue". Nothing in the
  #     sample, calibration or control reads these targets.
  tar_target(
    followup_tic, fetch_tic_stellar(cfg_followup$followup_tic_id, cfg_followup)
  ),
  tar_target(
    followup_signal,
    pick_followup_signal(signals, events, cfg_followup$followup_tic_id,
                         cfg_followup$followup_rank)
  ),
  tar_target(
    followup_ids,
    fetch_gaia_ids(followup_tic$tic_gaia_dr2_id, cfg_followup, followup_tic$tic_status)
  ),
  tar_target(followup_params, fetch_gaia_params(followup_ids$data, cfg_followup)),
  tar_target(followup_vari, fetch_gaia_vari(followup_ids$data, cfg_followup)),
  tar_target(
    followup_exofop, fetch_exofop(cfg_followup$followup_tic_id, cfg_followup)
  ),
  tar_target(
    followup_tables,
    build_followup_tables(followup_signal, followup_tic, followup_ids, followup_params,
                          followup_vari, followup_exofop, cfg_followup)
  ),
  tar_target(followup, followup_tables$result),
  tar_target(followup_queries, followup_tables$queries),
  tar_target(followup_file,
             write_parquet_file(followup, "followup.parquet", cfg_output$data_dir),
             format = "file"),
  tar_target(followup_queries_file,
             write_parquet_file(followup_queries, "followup_queries.parquet",
                                cfg_output$data_dir),
             format = "file"),

  # the committed copies of the follow-up tables (plans/tic_<id>_*.csv); they replace
  # scripts/record_followup.R
  tar_target(followup_csvs,
             rec_followup_csvs(followup_file, followup_queries_file, cfg_plans$plans_dir,
                               cfg_followup$followup_tic_id),
             format = "file"),

  # 12. glossary worked examples (ISSUES.md #19): each formula of glossary/terms.yml
  #     applied to the pipeline's own outputs (followup, controls, threshold, the
  #     search summary) and to physical constants read from astropy. The target
  #     stops if a recomputed value differs from the stored one. The committed
  #     copy glossary/examples.json is what scripts/build_glossary.R and the
  #     tests read. Nothing in the sample, calibration, control or follow-up
  #     reads these targets.
  tar_target(
    glossary_examples,
    build_glossary_examples(followup, controls, threshold, search_tables$summary,
                            cfg_fetch, cfg_search, cfg_threshold, cfg_vet, cfg_control),
    deployment = "main"
  ),
  tar_target(
    glossary_examples_file,
    write_glossary_examples(glossary_examples, GLOSSARY_EXAMPLES_PATH),
    format = "file", deployment = "main"
  ),

  # 12b. the FAQ page (plans/0033-faq-page.md): every number and every sector fact on dashboard/faq.qmd, computed from the held
  #      cadences, the existing MAST reply (other_sectors) and the sector table of MIT (a committed, sanitised copy that is asked for
  #      again only when its last check is older than cfg_faq$faq_orbit_max_age_d). faq/values.json is the committed copy of
  #      faq_values; scripts/build_faq.R turns it and faq/faq.yml into dashboard/_faq.md, which both dashboard builds read. No
  #      light curve is downloaded: the held table is `cadences`; Sectors 6 and 32 have no held time series here and are not
  #      registered (R/faq.R faq_held_tables()). Nothing upstream reads these targets.
  #      faq_orbit_attempt has an always cue (the age is checked on every run) and feeds only the --check output and a log line;
  #      faq_orbit_file is the committed copy, so everything below it changes only when the table's content does.
  tar_target(faq_orbit_attempt, faq_fetch_cached(cfg_faq), cue = tar_cue(mode = "always"), deployment = "main"),
  tar_target(faq_orbit_file, faq_orbit_file_path(faq_orbit_attempt, cfg_faq), format = "file", deployment = "main"),
  tar_target(faq_orbit_times, faq_read_orbit_times(faq_orbit_file, cfg_forecast)),
  tar_target(faq_sectors, faq_sectors_from(faq_orbit_times)),
  tar_target(
    faq_held,
    faq_held_stats(faq_held_tables(cadences, cfg_fetch$sector), cfg_search$seg_gap_days, cfg_faq$faq_spread_probs, cfg_faq$faq_quantile_type)
  ),
  tar_target(faq_light_curve_stats, faq_lc_stats(faq_held, cfg_faq)),
  tar_target(faq_cadence, faq_cadence_table(faq_held, other_sectors, cfg_other_years$other_years_provenance)),
  tar_target(faq_time_system, faq_time_system_table(cfg_forecast, faq_sectors)),
  tar_target(faq_star_sectors, faq_star_sectors_table(other_sectors, cfg_other_years$other_years_provenance, cfg_forecast, cfg_faq)),
  tar_target(
    faq_sector_check,
    faq_sector_checks(faq_orbit_times, faq_sectors, faq_held, other_sectors, cfg_other_years$other_years_provenance, cfg_forecast, cfg_faq)
  ),
  tar_target(
    faq_values,
    faq_build_values(faq_orbit_times, faq_sectors, faq_held, faq_light_curve_stats, faq_cadence, faq_time_system, faq_star_sectors,
                     faq_sector_check, cfg_search, cfg_faq, cfg_forecast)
  ),
  tar_target(faq_values_file, faq_write_values(faq_values, FAQ_VALUES_PATH), format = "file", deployment = "main"),

  # 12c. the quiz on the FAQ facts (plans/0035-faq-quiz.md): questions, options and distractors looked up in faq/values.json (read
  #      through faq_values_file, so one tar_make() rewrites the file before the bank reads it) and the words of quiz/quiz.yml. Every
  #      rule is in cfg_quiz. quiz/quiz.json is the committed copy of quiz_bank; scripts/build_quiz.R turns it into
  #      dashboard/_quiz.md, which both dashboard builds read. Nothing upstream reads these targets.
  tar_target(quiz_glossary_in, GLOSSARY_TERMS_PATH, format = "file"),
  tar_target(quiz_words_in, c(QUIZ_YML_PATH, FAQ_YML_PATH), format = "file"),
  tar_target(quiz_bank, quiz_build_bank(faq_values_file, quiz_glossary_in, quiz_words_in, cfg_quiz)),
  tar_target(quiz_bank_file, quiz_write_bank(quiz_bank, QUIZ_JSON_PATH), format = "file", deployment = "main"),
  tar_target(quiz_check, quiz_check_files(".", cfg_quiz, quiz_bank_file), deployment = "main"),

  # 13. the generated tables of the plans (plans/*.md; they replace scripts/render_plan_0011.R, _0013.R, _0015.R,
  #     _0016.R, _0023.R and _0024.R). Each target rewrites ONLY the lines between the plan's BEGIN/END table markers, from
  #     the file targets above; every other byte of the plan is written back unchanged (test-plan-render.R). Plan 0022
  #     is rewritten by _targets_flipped_tail.R. The isolation and other-years CSVs of the positive control are written outside the pipeline
  #     (scripts/record_control.R, record_other_years.R), so they are input file targets here. Nothing upstream
  #     reads these targets.
  # The control's result, signals and events tables are built from the stored control_tables, so they are pipeline
  # outputs (same file names and columns as scripts/record_control.R wrote). The isolation CSV compares the sample
  # outputs in data/ with an archived run directory chosen at record time, so it stays an input file.
  tar_target(out_control_result, ev_csv(control_result_long(control_tables$controls),
                                        rec_path(cfg_plans$plans_dir, "control_result"), na = "NA"), format = "file"),
  tar_target(out_control_signals, ev_csv(as.data.frame(control_tables$control_signals),
                                         rec_path(cfg_plans$plans_dir, "control_signals"), na = "NA"), format = "file"),
  tar_target(out_control_events, ev_csv(as.data.frame(control_tables$control_events),
                                        rec_path(cfg_plans$plans_dir, "control_events"), na = "NA"), format = "file"),
  tar_target(in_control_csv_isolation, rec_path(cfg_plans$plans_dir, "control_isolation"), format = "file"),
  tar_target(in_control_csv_other_years, rec_path(cfg_plans$plans_dir, "control_other_years"), format = "file"),
  tar_target(in_run_log, cfg_plan_run_log$run_log_csv, format = "file"),
  tar_target(
    plan_0011,
    render_plan_tables(
      cfg_plan_files$plan_files[["positive_control"]],
      tables = list(result = out_control_result, signals = out_control_signals, events = out_control_events,
                    isolation = in_control_csv_isolation, other_years = in_control_csv_other_years),
      text = plan_0011_text(control_claims, cfg_control, cfg_search$bls_top_n, threshold_file, out_control_result,
                            in_run_log, cfg_plan_run_log$control_log_stage)
    ),
    format = "file"
  ),
  tar_target(
    plan_0013,
    render_plan_tables(
      cfg_plan_files$plan_files[["min_events"]],
      plan_table_paths(c(out_min_events_report_prediction, out_min_events_report_decision, out_min_events_report_baseline,
                         out_min_events_report_above, out_min_events_report_named, out_min_events_report_sides,
                         out_min_events_report_headline), "min_events_")
    ),
    format = "file"
  ),
  tar_target(
    plan_0015,
    render_plan_tables(
      cfg_plan_files$plan_files[["variable_flag"]],
      plan_table_paths(c(out_variable_flag_report_baseline, out_variable_flag_report_prediction,
                         out_variable_flag_report_decision, out_variable_flag_report_above, out_variable_flag_report_named,
                         out_variable_flag_report_sides, out_variable_flag_report_headline), "variable_flag_")
    ),
    format = "file"
  ),
  tar_target(
    plan_0016,
    render_plan_tables(
      cfg_plan_files$plan_files[["followup"]],
      plan_table_paths(followup_csvs, sprintf("tic_%.0f_", cfg_followup$followup_tic_id))
    ),
    format = "file"
  ),
  tar_target(
    plan_0023,
    render_plan_eb_vetting(cfg_plan_files$plan_files[["eb_vetting"]], eb_out_stars, eb_out_checks, eb_out_summary,
                           eb_out_reproduction),
    format = "file"
  ),
  # plans/0024-transit-timing.md (it replaces scripts/render_plan_0024.R): from the three timing CSVs above; the
  # thresholds of its predictions are cfg_timing_prediction (config.R; the plan's section "Predictions" is the record)
  tar_target(
    plan_0024,
    render_plan_tables(
      cfg_plan_files$plan_files[["transit_timing"]],
      text = plan_0024_text(out_timing_result_times, out_timing_result_ephemeris, out_timing_result_holdout,
                            control_claims$claimed_period_days[1], cfg_timing, cfg_timing_prediction)
    ),
    format = "file"
  ),
  # plans/0025-sector-epoch.md: from the five epoch CSVs above; its prediction thresholds are
  # cfg_timing_epoch_prediction (config.R; the plan's section "Predictions" is the record)
  tar_target(
    plan_0025,
    render_plan_tables(
      cfg_plan_files$plan_files[["transit_epoch"]],
      text = plan_0025_text(out_timing_epoch_result_stacks, out_timing_epoch_result_ephemeris,
                            out_timing_epoch_result_holdout, out_timing_epoch_result_negative,
                            timing_epoch_negative_status, control_claims$claimed_period_days[1],
                            c(cfg_timing, cfg_timing_epoch), cfg_timing_epoch_prediction)
    ),
    format = "file"
  )
)
