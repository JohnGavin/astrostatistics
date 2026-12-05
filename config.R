# Single home for every pipeline setting. Every other file reads CONFIG.
# Stage 1a = 10 stars; 1b = 100; 1c = 1,000 (each the first n of the same shuffle).
CONFIG <- list(
  # --- slice ---
  stage = "1c-int", # 1c-control with whole-number columns stored as integers (plans/0012)
  sector = 98L,
  target_list_url = "https://archive.stsci.edu/hlsps/qlp/target_lists/s0098.csv",
  n_stars = 1000L,
  seed = 1098L, # fixed; the stage-n sample is the first n of ONE shuffle
  prev_stage_n = 100L, # stage 1b size; this stage's sample must start with it

  # --- workers ---
  n_workers = 8L, # local crew workers (machine has 12 cores)

  # --- download ---
  mast_base = "https://mast.stsci.edu/api/v0.1/Download/file/?uri=mast:HLSP/qlp/",
  download_tries = 3L,
  download_timeout_s = 120,

  # --- reduction / search (grid matches bench/bls_bench.py) ---
  min_binned_points = 200L,
  bin_minutes = 10,
  # Per-segment normalisation (plans/0009). A gap between consecutive cadences
  # LONGER than seg_gap_days starts a new segment; each segment is divided by
  # its own median. Evidence (9.9 M cadences, 821 searched stars, 200 s
  # cadence): gaps are 0.2-0.5 d (about 5 per star, momentum dumps) or
  # longer than 4 d (about 3 per star, orbit and pointing changes), with only 48
  # in between (34 of 0.5-1 d, 14 of 1-4 d). 0.5 d keeps the short gaps inside
  # one segment and splits at the rest, giving 4 segments for 757 of 821 stars.
  seg_gap_days = 0.5,
  # A segment with fewer cadences than this is dropped (its median is too
  # noisy to set a level). 720 = 1 day at 200 s. At seg_gap_days = 0.5 the
  # longest dropped segment has 599 cadences and the shortest kept has 952, so
  # any value from 600 to 952 drops the same 103 segments (plans/segment_drops.csv).
  seg_min_points = 720L,
  # Segment-edge trim (plans/0010). After normalisation, cadences closer than
  # this (days) to their segment's first or last cadence are dropped, in the
  # search, the flipped search and injection-recovery alike. 0 = no trim.
  # The value is the smallest 0.05-d step that removes every event (the whole
  # BLS box) of every single-event edge signal above the flipped 95th
  # percentile in stage 1c-seg (plans/edge_trim_cover.csv; cadences lost per
  # margin in plans/edge_trim_loss.csv).
  seg_edge_trim_days = 0.35,
  # days. The 1b grid (max 0.2 d). A longer grid (0.3, 0.4) was tried and
  # reverted by the owner 2026-10-24 (plans/0007 "Stage 1b fixes" section 4);
  # 0.6 d cannot be used: astropy requires the longest duration < bls_min_period.
  bls_durations = c(0.03, 0.05, 0.08, 0.12, 0.2),
  bls_min_period = 0.5, # days
  bls_max_period = 28, # days (the one value that differs between 1b runs; run 1 used 20)
  bls_frequency_factor = 1.0, # used by the "autoperiod" grid only
  # Trial periods (R/period_grid.R, plans/0018-period-grid.md). "autoperiod" =
  # astropy's equal steps in frequency (today's behaviour); "ofir" = steps sized
  # by the transit duration of a star of bls_grid_density (solar mean densities)
  # over the star's baseline, bls_grid_oversample grid steps per duration shift.
  # The two settings after the first are used by "ofir" (and as pass 1 of "twopass").
  # "twopass" = the Ofir grid, then the autoperiod periods within 5 % of the best peak,
  # half and twice it. Default since the fresh-set confirmation passed the plan's
  # original rule (plans/0018 amendment 2, run twopass-1); "autoperiod" is the old default.
  bls_period_grid = "twopass",
  bls_grid_oversample = 3,
  bls_grid_density = 1,
  bls_objective = "snr",
  bls_top_n = 3L,
  peak_mask_frac = 0.02, # mask +-2% around a chosen period and its simple harmonics

  # --- quality accounting ---
  orbit_gap_days = 1, # only used when a FITS file has no ORBITID column
  # Cross-star findings on the undocumented QUALITY bits (plans/0007; rec_quality_flag_tables(),
  # plans/quality_flag_*.csv): measurements only, never what a bit means.
  quality_flag_bits = c(29L, 30L, 11L), # the bits studied
  quality_flag_share_probs = c(0.1, 0.5, 0.9), # quantiles of the share of stars flagged on a flagged cadence
  quality_flag_share_thresholds = c(0.5, 0.9, 0.99), # a cadence counts when at least this share of stars is flagged
  quality_flag_group_thresholds = c(0.9, 0.99), # the same, within one camera / camera and ccd
  quality_flag_run_prob = 0.9, # quantile of the run length
  quality_flag_consensus_share = 0.5, # a consensus cadence: at least this share of stars flagged
  quality_flag_star_frac = 0.5, # stars whose own flagged fraction is above this
  # The stage whose data the findings are computed on; it names the output files
  # (plans/quality_flag_findings_<stage>.csv, plans/quality_flag_by_camera_<stage>.csv). The unsuffixed
  # files are the frozen stage 1b evidence (FROZEN_EVIDENCE below; issues/0005).
  quality_flag_stage = "1c",

  # --- calibration: stage 1a controls ---
  inj_period = 3.18, # days
  inj_duration = 0.08, # days, on the BLS duration grid
  inj_depth_sigma = 2, # injected depth = this many times the binned point scatter
  inj_tolerance = 0.01, # recovered if |P_found - P_inj| / P_inj < this
  # A found period at one of these multiples of the injected one (same tolerance)
  # is NOT recovered: it is counted as "recovered_alias" (period ambiguous), a
  # separate category, never added to the recovered count (owner decision
  # 2026-11-03, plans/0018 amendment 2).
  inj_alias_factors = c(0.5, 2),

  # --- calibration: stage 1b injection-recovery on random searched stars ---
  inj_seed = 2098L,
  inj_n_stars = 100L, # ~10% of the ~840 searched stars (1b: 10)
  inj_depths = c(1e-3, 3e-3, 1e-2), # fractional depth
  inj_period_range = c(1, 10), # days, uniform

  # --- noise threshold from flipped light curves ---
  threshold_probs = c(0.5, 0.9, 0.95, 0.99, 0.999),

  # --- vetting after the search (plans/0013) ---
  # A signal counts only if at least this many of its events have in-transit
  # data (a binned point inside the BLS box). Applied to the real signals and
  # to the flipped (null) signals alike, so the noise cutoff and the stars
  # compared with it are on the same footing. 1 = no rule (every signal has at
  # least one event with data). Measured at 2 (plans/min_events_*.csv): the two
  # single-event stars leave the list and the control stays RECOVERED, but the
  # vetted cutoff falls and more stars rise above it, which nothing
  # predicted. The decision is "ambiguous", so the setting is left at 1.
  min_events = 1L,
  # The report of that run (R/evidence_records.R, plans/min_events_*.csv). The prediction is always judged at the
  # value the plan proposes, whatever min_events says after the decision. The positive control is the one of
  # controls/article_claims.csv.
  min_events_proposed = 2L,
  # MANUAL: no source (the prediction list of plans/0013-min-events.md: the two single-event stars that leave, the star that stays)
  min_events_single = c(139670098, 199754469),
  min_events_stays = 358108279,
  # Variable-star flag (plans/0015-variable-flag.md): a star whose real and
  # flipped rank-1 peaks are at the same period (ratio 1, 0.5 or 2, within
  # variable_flag_tol) is removed from the real list and from the flipped
  # distribution the noise cutoff comes from. TRUE applies it when the flagged
  # tables are built; FALSE leaves every star in (the flags are still computed).
  # Measured at 0.01 (plans/variable_flag_*.csv): 66 of 821 stars flagged, the
  # cutoff falls from 52.04 to 30.88, but TIC 713222452 (the one real-looking
  # dip) is itself flagged, because its flipped light curve has a weak peak
  # (SNR 14, against 47 real) at the same period. The pre-written rule says do
  # not adopt, so the setting stays FALSE; plan 0015 proposes the follow-up.
  variable_flag = FALSE,
  variable_flag_tol = 0.01, # relative; fixed before the run, not tuned after it
  # The report of that run (R/evidence_records.R, plans/variable_flag_*.csv). The star of the real-looking dip (V6)
  # is followup_tic_id; the positive control is the one of controls/article_claims.csv.
  # MANUAL: no source (the prediction lists of plans/0015-variable-flag.md, V7: the nine stars above the baseline cutoff)
  variable_flag_leave = c(180977390, 140899863, 201370911, 766107955), # predicted to leave the list
  variable_flag_stay = c(32829837, 358108279, 199754469, 38707720, 139670098), # predicted to stay
  variable_flag_n_shuffles = 200L, # flipped periods shuffled across stars: draws of the chance count
  variable_flag_shuffle_seed = 1L,
  variable_flag_shuffle_prob = 0.95, # the percentile of the shuffles reported
  variable_flag_top_n = 10L, # the highest flipped rank-1 SNRs whose flags are counted
  inspect_six_list = "plans/inspect_six_list.csv", # the six stars of plan 0014 (committed)
  inspect_six_n = 6L, # how many it holds

  # --- eclipsing-binary vetting stage (plans/0014-inspect-six.md wrote the
  #     criteria, plans/0023-eb-vetting.md made them a pipeline stage) ---
  # The thresholds of the checks S1 to S4 (systematic), E1 to E4 (eclipsing
  # binary) and P1 to P5 (planet requirements) in R/inspect.R. Their one home;
  # the values are the ones written in plan 0014 before any plot was made and
  # are not tuned. R/inspect.R strips the inspect_ prefix.
  inspect_edge_window_d = 1.0, # S1: event centre this close to a segment edge (before the trim)
  inspect_gap_window_d = 0.25, # S2: event centre this close to a gap boundary
  inspect_gap_min_d = 0.1, # S2: a gap in the kept cadences is longer than this
  inspect_binom_alpha = 0.05, # S1, S2: one-sided binomial probability
  inspect_min_near = 2L, # S1, S2: at least this many events near the feature
  inspect_period_tol = 0.01, # S3, S4: relative period agreement
  inspect_share_min = 0.5, # S3: share of this star's events with data matched
  inspect_share_min_events = 2L, # S3: and at least this many
  inspect_same_camera_min = 2L, # S3: other stars on the same camera
  inspect_null_excess_min = 2L, # S3: count above the shifted-epoch null
  inspect_flipped_snr_frac = 0.5, # S4: flipped peak SNR over the real SNR
  inspect_odd_even_sigma = 3, # E1
  inspect_secondary_sigma = 3, # E2
  inspect_secondary_frac = 0.25, # E2: secondary depth over primary depth
  inspect_secondary_min_bins = 5L, # E2
  inspect_shape_min_duration_d = 0.08, # E3 needs about 5 bins across the box
  inspect_v_ratio = 2, # E3: inner over outer half depth, V at or above
  inspect_u_ratio = 1.5, # P3: U at or below
  inspect_rjup_max = 2, # E4: implied radius in Jupiter radii
  inspect_chisq_alpha = 0.01, # P2
  inspect_top_share_max = 0.5, # P2: one event's share of the summed squared SNR
  inspect_duration_factor = 1.5, # P4
  inspect_min_events_planet = 3L, # P1
  # the reproduction of plan 0014's six stars by the stage (plans/eb_vetting_reproduction.csv): they enter the
  # list only at the min_events plan 0014 examined (not min_events above), and are compared with its flags
  eb_repro_min_events = 2L,
  inspect_six_flags = "plans/inspect_six_flags.csv",

  # --- per-transit timing, linear ephemeris and hold-out (plans/0024-transit-timing.md, ISSUES.md #26) ---
  # Values written in the plan before any time was measured; not tuned. The claim's relative
  # period tolerance is inj_tolerance (the stage reads it too).
  timing_window_d = 0.4, # half-width of the window of one transit (days)
  timing_step_d = 0.005, # grid step of the trial mid-time (days)
  timing_min_window_cover = 0.8, # share of the window covered by data
  timing_min_box_cover = 0.8, # share of the box covered by data
  timing_min_dchi2 = 4, # delta chi-squared of the dip against no dip
  timing_n_inject = 100L, # injection trials per transit (the uncertainty)
  timing_min_inject_accept = 30L, # accepted trials needed
  timing_inject_seed = 26098L, # seed of the injection stream
  timing_sigma_min_d = 0.01, # floor of the uncertainty (days)
  timing_sigma_max_d = 0.1, # largest uncertainty of a timed transit (days)
  timing_min_sector_times = 3L, # timed transits needed in each fitted sector
  timing_min_holdout_times = 2L, # timed transits needed in the held-out sector
  timing_alias_dchi2 = 4, # cycle counts within this chi-squared of the best are aliases
  timing_match_k = 3, # a predicted time is matched within k combined sigma
  timing_pass_frac = 0.5, # share of matched transits for PASS
  timing_min_matched = 2L, # matched transits needed for PASS
  timing_chance_alpha = 0.01, # PASS needs the chance probability at most this
  timing_neg_shift_phase = 0.5, # phase shift of the `shifted` negative control (of a period)
  # The plan's pre-registered predictions, as the thresholds the results table compares the observed counts with.
  # The frozen record is plans/0024-transit-timing.md, section "Predictions"; the pre-registered text cannot be
  # edited, so it stays the source and these values repeat it (tests/testthat/test-plan-render.R checks that each
  # one appears there with its meaning). They are their own stage (timing_prediction), so editing one does not
  # outdate the timing targets.
  timing_pred_min_timed_s98 = 6L, # prediction 1: Sector 98, at least this many transits timed
  timing_pred_min_timed_s32 = 3L, # prediction 1: Sector 32, at least this many transits timed
  timing_pred_min_timed_s6 = 2L, # prediction 1: Sector 6, at least this many transits timed
  timing_pred_min_holdout_pass = 2L, # prediction 2: at least this many of the 3 hold-outs PASS
  timing_pred_max_holdout_fail = 0L, # prediction 2: at most this many hold-outs FAIL (none)
  timing_pred_max_negative_pass = 0L, # prediction 3: at most this many negative-control hold-outs PASS (none)
  timing_pred_n_alias = 1L, # prediction 4: the three-sector ephemeris has this many cycle counts (unique)

  # --- sector epoch, settled cycle count, scored negative control (plans/0025-sector-epoch.md, ISSUES.md #26) ---
  # Values written in the plan before any stack was computed; not tuned. Plan 0024's timing_* settings are unchanged.
  epoch_min_windows = 2L, # covered transits needed for a stacked sector epoch
  epoch_min_dchi2 = 16, # delta chi-squared of a stack against no dip
  epoch_settle_dchi2 = 9, # the cycle count is settled when the next one is this far off after scaling by chi2_red
  epoch_stack_times = 1L, # times a stacked sector contributes, and needs when held out or to PASS
  epoch_inject_seed = 26099L, # seed of the injection stream of the stack
  # thresholds of plan 0025's predictions (its section "Predictions" is the record; test-plan-render.R keeps them equal)
  epoch_pred_max_negative_stack = 0L, # prediction 2: at most this many negative-variant stacks pass their gate
  epoch_pred_max_negative_pass = 0L, # prediction 3: at most this many placebo hold-outs PASS
  epoch_pred_max_holdout_fail = 0L, # prediction 5: at most this many real hold-outs FAIL
  epoch_pred_min_holdout_pass = 1L, # prediction 6: at least this many of the 3 real hold-outs PASS

  # --- frozen Sector 110 forecast, scored by the CDF at the observed time (plans/0026-s110-forecast.md, ISSUES.md #27) ---
  # Values written in the plan before any forecast of this form was computed; not tuned. The forecast reads plan
  # 0024's and 0025's settings (cfg_timing, cfg_timing_epoch) unchanged, as arguments.
  forecast_signal = "A", # the signal forecast (the 3.18 d one); B is not part of this stage
  forecast_s110_sector = 110L, # the sector forecast
  forecast_s110_start_utc = "2026-10-31 00:00:00", # first instant of the sector window, UTC
  forecast_s110_end_utc = "2026-11-27 00:00:00", # end of the window: 26 November is its last day, UTC
  forecast_backtest_fit_sectors = c(6L, 32L), # example 2: the method is fitted to these sectors only
  forecast_backtest_held_sector = 98L, # example 2: the sector forecast and then scored
  forecast_scale_floor = 1, # s^2 = max(this, reduced chi-squared of the best hypothesis)
  forecast_weight_cut = 0.001, # aliases with a weight below this are dropped, the rest renormalised
  forecast_inner = 0.68, # central probability of the inner interval
  forecast_outer = 0.95, # central probability of the outer interval
  forecast_cdf_at_obs_lo = 0.025, # the outcome is PASS when the sector epoch's CDF at the observed time is inside [lo, hi]
  forecast_cdf_at_obs_hi = 0.975,
  forecast_wide_period_share = 0.5, # plan 0026 note 2026-11-11 item 3: a forecast whose central outer interval is wider than this share of the period is INDETERMINATE (too wide)
  forecast_naive_label = "best alias, scaled errors", # plan 0026 note 2026-11-11 item 4: what the page calls the naive forecast
  forecast_shift_period_fraction = 0.5, # the falsification test shifts observed times by this share of a period
  forecast_shift_sd_multiple = 4, # the second falsification test shifts them by this many predictive sd of the backtest's own epoch forecast (GitHub #30 finding 4: a fixed half period tests nothing about a forecast tight enough to be contradicted)
  forecast_quantile_tol_d = 1e-9, # tolerance of the mixture quantile root search (days)
  forecast_prereg_match_tol_d = 1e-6, # a pre-registered time and the record's epoch with its stated sigma are the same when they differ by less (days)
  forecast_b_none_label = "no forecast of ours (see #37)", # shown in the 'ours' lane of a signal B time we have no forecast for
  forecast_drift_tol_d = 1e-6, # a recomputed forecast differing from the frozen file by more is reported as drift (days)
  forecast_frozen_stem = "forecast_s110", # plans/<stem>.csv, plans/<stem>.sha256
  forecast_freeze_deadline = "2026-12-01", # the freeze is committed before this date (plan 0026, "Freezing")
  forecast_amended_stem = "forecast_s110_amended", # plans/<stem>.csv, plans/<stem>.sha256: the amended freeze of 2026-11-23 (plan 0026 dated note; GitHub #30, #31), its own write-once file; forecast_frozen_stem's file is kept, verified and superseded
  forecast_record_status = "of record", # database column record_status of the rows of a frozen forecast that stands
  forecast_superseded_status = "superseded", # ... and of the original frozen forecast's rows, superseded by the amended one
  forecast_superseded_example = "s110_superseded", # the database example of the original's rows (not "_forward": the Predictions page plots the forecast of record only)
  forecast_btjd_offset = 2457000, # BTJD = JD - this (fixed by the mission)
  forecast_unix_epoch_jd = 2440587.5, # Julian date of 1970-01-01 00:00 UTC
  forecast_tdb_minus_utc_s = 69.184, # TDB - UTC in seconds: 37 leap seconds + 32.184 (the pre-registered calendar uses it)
  forecast_db_file = "astro.duckdb", # under data_dir; written only by the forecast_db target

  # --- the forecast history (plans/0029-forecast-history.md, GitHub #20): where the committed record lives. These are NOT hashed
  # into the history's settings_hash (they say where it is written, not what the forecast is).
  history_stem = "forecast_history", # plans/<stem>.csv: one row per run, forecast and component
  history_sources_stem = "forecast_history_sources", # plans/<stem>.csv: the inputs of each run

  # --- the ExoFOP-TESS request of plans/0027-exofop-request.md (ISSUES.md #35) ---
  # At most three GETs, each made once by R/exofop.R, no account, no key, no cookies. A reply is cached under
  # <data_dir>/<exofop_cache_dir>/ and re-runs read the cache. The two URLs after the help page are copied from the help
  # page by the dated note of plan 0027 (never guessed); until then they are NA and the fetch refuses.
  exofop_help_url = "https://exofop.ipac.caltech.edu/tess/", # request 0: ExoFOP-TESS's front page, which links its download help (see plan 0027, dated note)
  exofop_functions_link_text = "ExoFOP Download Functions", # request 0b (plan 0027, note 2026-11-11): the text of the link in request 0's reply whose href is requested; the address is read from the reply by code
  exofop_target_url = "https://exofop.ipac.caltech.edu/tess/target.php?id={id}&json", # request 1: the target record; {id} is the TIC id. Documented by the "ExoFOP Download Functions" page ("target.php?id=[nnnnnnnnn]&json: Downloads contents of ExoFOP Overview page in a JSON format"); copied from plans/exofop_urls.csv (plan 0027, note 2026-11-11 b)
  exofop_target_ext = "json", # "csv" or "json": the form request 1's URL returns
  exofop_toi_table_url = "https://exofop.ipac.caltech.edu/tess/json/tois.csv", # request 2: the TOI table (CSV, comma-delimited). Documented on the same page as a pre-built file; copied from plans/exofop_urls.csv
  exofop_user_agent = "astrostatistics research pipeline", # generic: names the project, no personal details
  exofop_min_gap_s = 5, # at least this many seconds between two requests
  exofop_max_bytes = 2e7, # request 2 is refused when its documented size or Content-Length is over this (20 MB)
  exofop_timeout_s = 60,
  exofop_cache_dir = "exofop", # under data_dir
  exofop_log_stage = "exofop", # stage label of the request rows of plans/run_log.csv
  exofop_bjd_min = 2.4e6, # an epoch above this is a BJD (converted to BTJD with forecast_btjd_offset); below, already BTJD
  exofop_frozen_stem = "forecast_s110_exofop", # plans/<stem>.csv, plans/<stem>.sha256 (its own write-once freeze)
  # Header names of the reply, per kept field: matched after lower-casing and dropping everything but letters and digits,
  # first candidate present wins. The one home of ExoFOP's column names. The last candidate of duration, depth, disposition
  # and date ("dur", "depp", "disp", "pdate") and the match of period/epoch/their errors ("per", "per_e", "epoch", "epoch_e")
  # are the names of the real target record (planet_parameters of target.php?id=...&json, 2026-11-11; dur in hours, depp in ppm).
  exofop_columns = list(
    tic = c("ticid", "tic", "ticidentifier"),
    id = c("toi", "ctoi", "toiid", "name", "toiitem"),
    period = c("perioddays", "period", "per", "orbitalperioddays"),
    period_err = c("perioddayserr", "perioderr", "pererr", "pere", "perioddayserror", "perioderror", "periodunc"),
    epoch = c("epochbjd", "transitepochbjd", "epoch", "tc", "transitmidpointbjd", "transitepoch"),
    epoch_err = c("epochbjderr", "transitepochbjderr", "epocherr", "epoche", "tcerr", "epochbjderror", "epochunc"),
    duration = c("durationhours", "duration", "durationh", "transitdurationhours", "dur"),
    depth = c("depthppm", "depth", "depthmmag", "transitdepth", "depp"),
    disposition = c("tfopwgdisposition", "disposition", "userdisposition", "tfopdisposition", "disp"),
    date = c("date", "tessdisposition", "modified", "lastmodified", "created", "pdate")
  ),

  # --- signal B (11.13 d): search and frozen forecast (plans/0026-s110-forecast.md section "Signal B", ISSUES.md #34) ---
  # Values written in the plan before any B search output was looked at; not tuned. The search uses the search settings
  # (cfg_search) and the timing, epoch and forecast settings (cfg_timing, cfg_timing_epoch, cfg_forecast) unchanged.
  signal_b_signal = "B", # the signal's label in the forecast tables
  signal_b_example = "s110_forward_b", # the example's label (the Predictions page reads "..._forward" as signal A's)
  signal_b_period_d = 11.13, # MANUAL: no source. The plan's period of B (days); the centre of the match and the seed of the timing
  signal_b_period_min_d = 10, # the search is restricted to periods from this ...
  signal_b_period_max_d = 12.5, # ... to this (days)
  signal_b_mask_half_width_durations = 1.5, # signal A's transits are masked within this many of A's durations of each alias' time
  signal_b_match_tol_d = 0.05, # a sector's peak counts when its period is within this of the plan's (days)
  signal_b_min_sectors = 2L, # the gate: the peak counts in at least this many sectors
  signal_b_frozen_stem = "forecast_s110_b", # plans/<stem>.csv, plans/<stem>.sha256 (A's freeze predates B, so B has its own file)
  # the note on the rows of the pre-registered record's own B times in the database's forecasts table (plans/0028; R/forecast.R)
  signal_b_prereg_note_none = "point forecast: the pre-registered time of signal B (Zenodo 23175179), no bounds; no forecast of ours exists for signal B (plan 0026: the gate failed). cycle is the record's own epoch number",
  signal_b_prereg_note = "point forecast: the pre-registered time of signal B (Zenodo 23175179), no bounds; our own B forecast is the rows with source ours. cycle is the record's own epoch number",

  # --- the post hoc Sector 110 forecast of signal B (plans/0036-b-forecast-posthoc.md; GitHub #21, owner instruction 2026-11-25) ---
  # Written in the plan before any code. The search, timing, epoch and forecast settings are unchanged (cfg_search, cfg_timing,
  # cfg_timing_epoch, cfg_forecast, cfg_signal_b); these say only where the post hoc forecast lives and how it is labelled.
  b_posthoc_stem = "forecast_s110_b_posthoc", # plans/<stem>.csv, plans/<stem>.sha256: its own write-once freeze (A's, A's amended, exofop's and B's gate outcome are never touched)
  b_posthoc_example = "s110_posthoc_b", # the database example of its rows (not "..._forward": the Predictions page charts only those)
  b_posthoc_label = "post hoc", # on every row of the frozen file, every database row (record_status) and every outcome table
  b_posthoc_note = "POST HOC: made after plan 0026's detection gate for signal B failed (outcome of record: no B forecast); not a pass of that gate and not plan 0032's pre-registered test (plan 0036)", # the database note on every row
  b_posthoc_exofop_stem = "exofop_rows", # plans/<stem>.csv: the parsed ExoFOP rows (plan 0027); the row of signal B is found by b110_exofop_id_b
  b_posthoc_prereg_stem = "prereg_uncertainty_epochs", # plans/<stem>.csv: the pre-registered record's times with their stated sigma (plan 0028)
  b_posthoc_match_period_share = 0.5, # a source's time is the same transit as a reference time when they differ by less than this share of the period

  # --- confirmation cutoff for one named period (plans/0030-confirm-cutoff.md, GitHub #21) ---
  # Values written in the plan before any run; not tuned. R/confirm.R reads them as cfg_confirm and types none of them.
  confirm_far = 0.01, # the false-alarm rate the whole gate (at least confirm_min_sectors of confirm_n_sectors) may have
  confirm_min_sectors = 2L, # the gate: at least this many sectors pass
  confirm_n_sectors = 3L, # the sectors the gate combines; the per-sector budget is solved for it (plan: n = 3, k = 2; the plan names it "n from the pre-registration" and lists no key)
  confirm_window_d = 0.05, # half-width of a named period's window (days): plan 0026's match tolerance
  confirm_grid_oversample = 10, # Ofir grid oversampling inside the range
  confirm_conf = 0.95, # confidence of every one-sided exact binomial bound
  confirm_range_d = c(10, 12.5), # periods the cutoff is calibrated for (days)
  confirm_period_seed = 3098L, # arbitrary, fixed before any run: the named period drawn for each star
  confirm_split_seed = 4098L, # arbitrary, fixed before any run: the derivation / check split
  confirm_inject_seed = 5098L, # arbitrary, fixed before any run: the injected box's phase
  confirm_n_classes = 3L, # brightness classes (terciles of TESS magnitude)
  confirm_min_off_windows = 15L, # fewer finite off windows than this: z is undefined
  confirm_mad_floor = 0.05, # a spread of the off windows below this share of their median: z is undefined
  confirm_mask_pad_durations = 1, # the best box's cadences are removed with this many durations of padding on each side
  confirm_max_wall_hours = 1, # the run stops if the first timed spectra project more than this
  confirm_prereg_stem = "confirm_prereg", # plans/<stem>_<test>.csv and .sha256: a future plan's pre-registration
  confirm_n_period_bins = 3L, # equal-width period bins of the unjudged by-period report (plan: "exceedances by period bin")

  # --- the cutoff with a capped spread, on fresh sectors (plans/0031-confirm-cap.md, GitHub #21) ---
  # Values written in the plan before any run; not tuned. confirm_mad_floor above is unchanged: under the "cap" rule it is the
  # floor of the spread (a share of the median), not the limit below which z is undefined. R/confirm_fresh.R types none of them.
  confirm_spread_rule = "cap", # "undefined" = plan 0030 (a spread under the floor makes z undefined), "cap" = plan 0031 (the spread is floored)
  confirm_fresh_sectors = c(6L, 32L), # the sectors whose cutoffs are of record (never seen by this project)
  confirm_fresh_n = 1000L, # stars taken from each sector's QLP target list
  confirm_fresh_seed = 4031L, # arbitrary, fixed before any run: the shuffle of each target list
  confirm_target_list_pattern = "https://archive.stsci.edu/hlsps/qlp/target_lists/s%04d.csv", # sprintf pattern of a sector's QLP target list
  confirm_fetch_max_hours = 2, # the run stops if the first 50 timed fetches project more than this
  confirm_fetch_max_fail_share = 0.2, # more failed fetches (or fetched stars without a TESSMAG) than this share: the sector is not scored
  confirm_ref_exptime_s = 200, # the cadence (s) the search settings were written for; segment minima are scaled to it

  # --- the pre-registered test of signal B in Sector 110 (plans/0032-b-s110-test.md, GitHub #21, #11 item 2) ---
  # Values written in the plan before any Sector 110 data exist; not tuned. R/b110.R reads them as cfg_b110 and types none of
  # them. The plan's b110_leak_d is not a setting: it is the sum of its two terms from the ExoFOP file (b110_leak_distance()).
  b110_sector = 110L, # the sector tested
  b110_n = 8000L, # null stars taken from the Sector 110 QLP target list
  b110_seed = 5110L, # arbitrary, fixed before any data: the shuffle of the target list
  b110_mask_seed = 5111L, # arbitrary, fixed before any data: the phase of each null star's comb mask
  b110_min_sectors = 1L, # the gate for this test: one sector ...
  b110_n_sectors = 1L, # ... of one, so the per-sector budget is confirm_far itself
  b110_min_transits = 2L, # fewer predicted transits of B kept than this: INDETERMINATE
  b110_transit_min_share = 0.5, # a predicted transit is kept with at least this share of the points a full transit holds
  b110_mask_ratio = 2 / 7, # a null star's comb mask has this ratio to its named period (A and B are near 7:2)
  b110_step3 = FALSE, # the committed switch: step 3 (B's own light curve) refuses until this is TRUE, set after step 2 is pushed
  b110_prereg_stem = "confirm_prereg_b_s110", # plans/<stem>.csv and .sha256: the pre-registration of step 2
  b110_exofop_id_b = "TOI 7930.01", # the row of plans/exofop_rows.csv that is signal B
  b110_exofop_id_a = "TOI 7930.02", # the row of plans/exofop_rows.csv that is signal A
  b110_fetch_max_hours = 4, # the run stops if the first 50 timed fetches project more than this
  b110_fetch_max_fail_share = 0.2, # more failed fetches (or fetched stars without a TESSMAG) than this share: not scored

  # --- the Sector 110 scoring of signal A (plans/0037-s110-scoring.md, GitHub #11 item 1) ---
  # Written in the plan before any Sector 110 data exist. The timing, epoch and forecast settings are unchanged (cfg_timing,
  # cfg_timing_epoch, cfg_forecast); these say whether the stage may run, where it writes, and the pre-registered record's rule.
  s110_score = FALSE, # the switch: every Sector 110 target of A is "switched off" and fetches nothing until a commit sets it TRUE after the release probe records "present"
  s110_b_posthoc_score = FALSE, # the post hoc B scoring refuses while FALSE, and also unless plan 0032 step 3's result file exists
  s110_b110_result_file = "b110_result.csv", # under plans_dir: the file plan 0032 step 3 writes (the b110_result_path target; a test keeps them equal)
  s110_stem = "s110", # plans/<stem>_{observations,scores,reweight,sensitivity}.csv, written only when switched on
  s110_bph_stem = "s110_b_posthoc", # plans/<stem>_scores.csv: the post hoc B scores, apart from plan 0032's test
  # The pre-registered record's four-outcome rule (Zenodo 23175179 v1.1, PREREG_S110_FINAL.pdf, Table 4 and Section 4.4), quoted
  # verbatim in plan 0037; a test reads each value back from that quote. The record's PDF and frozen code are their only source;
  # the quote in the plan is their home in this repository.
  # MANUAL: no machine-readable source; see #51
  s110_prereg_timing_k = 3, # the timing is consistent if |dt| <= this times sqrt(sigma_pred^2 + sigma_meas^2)
  s110_prereg_min_sensitivity = 0.95, # O3 needs S at or above this
  s110_prereg_min_cadences = 10L, # fewer usable cadences than this: O4
  s110_prereg_min_pool_windows = 100L, # a noise pool of fewer windows than this: O4
  s110_watch_stem = "s110_watch_log", # plans/<stem>.csv: one row per run of scripts/s110_watch.R (the release probe); s110_fetch() reads its last row
  s110_alias_step_tol = 1e-6, # days per cycle: the largest allowed spread of an alias's per-cycle step across the frozen cycles; above it the reweight is INDETERMINATE (plan 0037, dated note of 2026-12-04)

  # --- positive controls (plans/0011): published signals the pipeline should find ---
  # Stars and their claimed values live in this file only (hand-typed, ISSUES.md #9).
  # They go through the same fetch and search settings as the sample but never
  # enter the sample, the noise cutoff or the calibration.
  control_claims_file = "controls/article_claims.csv",
  # A top signal "recovers" the claim when its period is within inj_tolerance
  # (the same rule as injection-recovery) of the claim times one of these factors:
  # the claim itself, and its half and double aliases.
  control_alias_factors = c(1, 0.5, 2),
  # noise cutoff the control's SNR is compared with: a metric of the threshold table
  control_cutoff_metric = "flipped_q99",
  # implied and claimed radius agree when within this many errors of each other
  control_radius_nsigma = 2,
  # public TIC catalogue query (stellar radius); a POST of one JSON request
  tic_api_url = "https://mast.stsci.edu/api/v0/invoke",

  # --- cross-check of the control's claims against a machine-readable source (ISSUES.md #9) ---
  # Zenodo record 23175179 (CC BY 4.0), a pre-registration of the Sector 110 test
  # of the control star: its ZIP holds ephemeris_final.json (period of signal A,
  # predicted transit times). The ZIP is checked against the record's own md5.
  prereg_record_url = "https://zenodo.org/api/records/23175179",
  prereg_file_key = "tic4206066_S110_prereg_final.zip",
  prereg_member = "tic4206066_S110_prereg_final/ephemeris_final.json",
  # The same record's ZIP kept after ONE download (plans/0028-prereg-redownload.md; R/prereg_zip.R): under <data_dir>/<cache_dir>/,
  # never deleted, never fetched again; its sha256 and time go in the run log under the stage below.
  prereg_zip_cache_dir = "prereg",
  prereg_zip_log_stage = "prereg",
  prereg_zip_max_bytes = 3e7, # refused above this (the record lists the file at 13.8 MB)
  prereg_zip_timeout_s = 600,
  prereg_zip_expected_bytes = 13824518, # the size the record listed on 2026-11-05 (plans/0011, amendment of that date)
  prereg_zip_earlier_md5 = "bf056d035ec93bd0cb9aeb185c85cac0", # the md5 fetch_prereg_ephemeris() recorded on 2026-11-10 (the target prereg_ephemeris), after checking it against the record's own
  # The uncertainty the file states (plans/0028, note 2026-11-11; ISSUES.md #30): the names are the file's, read from the field table
  # plans/prereg_zip_fields.csv: each epoch's `sigma_pred_min` (minutes) for both signals, and signal A's 2x2 covariance `cov_T0_P`.
  prereg_signals = c("A", "B"),
  prereg_sigma_field = "sigma_pred_min",
  prereg_minutes_per_day = 1440, # unit conversion: minutes in a day
  prereg_cov_signal = "A",
  prereg_cov_field = "cov_T0_P",
  prereg_sigma_check_tol_min = 0.01, # stated sigma and the sigma recomputed from the covariance agree within this (minutes; the sigmas are about 4)
  # Zenodo record 22999133 (the article's supporting data: a README and three
  # ZIPs). Its README maps the radius to r03_derived.json, which one ZIP holds;
  # only that member is read, as data. A ZIP over the size limit is not
  # downloaded (status "too_large"). The entry holds [radius, error] in Earth
  # radii; the README names it as the headline radius.
  prereg_radius_record_url = "https://zenodo.org/api/records/22999133",
  prereg_radius_zip_key = "part1_A_transits_archival_fpp.zip",
  prereg_radius_member = "02_transits_A/from_T2_A_shape/out/r03_derived.json",
  prereg_radius_json_key = "Rp_k0.0204_0.0010",
  prereg_radius_max_zip_bytes = 3e8,

  # --- the claim "the same dips in other years" (ISSUES.md #9, plans/0011 amendment) ---
  # Sectors of earlier years come from a MAST query (tic_api_url is the MAST
  # API address); only light curves of this product are searched.
  other_years_provenance = "QLP",

  # --- stellar radius and verdict for one star (plans/0016, ISSUES.md #17) ---
  # The star the by-eye check (plans/inspect_six_verdicts.csv) left `inconclusive`
  # because its TIC row has no radius; a test keeps this id equal to that row.
  followup_tic_id = 713222452,
  followup_rank = 1L, # the star's rank-1 signal (period 2.526 d)
  # The only home of the catalogue query text. {id} and {table} are filled by
  # R/followup.R after it checks they are digits / a plain table name.
  gaia_tap_url = "https://gea.esac.esa.int/tap-server/tap/sync",
  gaia_adql_dr3_id = paste(
    "SELECT dr3_source_id, dr2_source_id, angular_distance, magnitude_difference",
    "FROM gaiadr3.dr2_neighbourhood WHERE dr2_source_id = {id} ORDER BY angular_distance"
  ),
  # columns read from gaia_source (g) and astrophysical_parameters (ap); the part
  # after the dot (or after AS) is the name used in R
  gaia_param_columns = c(
    "g.ruwe", "g.parallax", "g.parallax_error", "g.phot_g_mean_mag", "g.non_single_star",
    "ap.source_id AS ap_source_id", "ap.teff_gspphot", "ap.logg_gspphot", "ap.distance_gspphot",
    "ap.radius_gspphot", "ap.radius_gspphot_lower", "ap.radius_gspphot_upper",
    "ap.radius_flame", "ap.radius_flame_lower", "ap.radius_flame_upper", "ap.mass_flame"
  ),
  gaia_adql_params = paste(
    "SELECT g.source_id, {columns} FROM gaiadr3.gaia_source AS g",
    "LEFT JOIN gaiadr3.astrophysical_parameters AS ap ON ap.source_id = g.source_id",
    "WHERE g.source_id = {id}"
  ),
  gaia_adql_vari = "SELECT * FROM gaiadr3.{table} WHERE source_id = {id}",
  gaia_vari_tables = c("vari_eclipsing_binary", "vari_classifier_result",
                       "vari_rotation_modulation", "vari_planetary_transit"),
  # ExoFOP (Exoplanet Follow-up Observing Program) TOI and CTOI (community TOI) tables
  exofop_toi_url = "https://exofop.ipac.caltech.edu/tess/download_toi.php?sort=toi&output=csv",
  exofop_ctoi_url = "https://exofop.ipac.caltech.edu/tess/download_ctoi.php?sort=ctoi&output=csv",
  # The Gaia archive answers 503 when its queue is full; try again after a wait.
  followup_tries = 8L,
  followup_retry_wait_s = 15,

  # --- the FAQ page (plans/0033-faq-page.md): every number on it is computed by a faq_* target from held data or from
  # the sector table of the TESS Science Support Center, never typed. Only what is new is here: the BTJD offset, the
  # gap threshold, the sector 110 window and the bin width are read from their own homes (forecast_*, seg_gap_days, bin_minutes).
  # The sector table of MIT (CSV: Sector, Orbit, Start of Orbit, End of Orbit, UTC; linked from https://tess.mit.edu/observations/).
  # NOT TESS_FFI_observation_times.csv, which labels the same dates with other sector numbers (plan 0033, "The sector source").
  faq_orbit_times_url = "https://tess.mit.edu/public/files/TESS_orbit_times.csv",
  faq_orbit_times_path = "faq/orbit_times.csv", # the committed, sanitised copy: the cache and the only input the parser reads
  # The date the file was last asked for, kept beside the data (gitignored, feeds no target): without it a table that has not
  # changed would be asked for again on every run once the committed copy is older than faq_orbit_max_age_d (review round 3, F21).
  faq_orbit_checked_path = "data/faq/orbit_last_checked",
  faq_orbit_max_age_d = 30, # the committed copy is asked for again when its last check is older than this (days)
  faq_orbit_timeout_s = 60,
  faq_orbit_max_bytes = 1e6, # a reply over this is refused (the table was 16 kB when read)
  faq_user_agent = "astrostatistics research pipeline", # generic: names the project, no personal details
  faq_quantile_type = 7L, # R's quantile() type of every quartile and percentile on the page (the default of R)
  faq_quartile_probs = c(0, 0.25, 0.5, 0.75, 1), # minimum, quartiles, maximum
  faq_spread_probs = c(0.05, 0.95), # the spread of a star's flux is (the second minus the first of these quantiles) / its median
  faq_scales = c(ppm = 1e6, percent = 100), # unit conversions (parts per million of a relative flux; a share as a percentage)
  # The table lists times to the minute and UTC to TDB is 69.184 s = 0.0008 d (forecast_tdb_minus_utc_s), so two times that
  # differ by less than 0.006 d (8.6 minutes: ten times the bookkeeping, a few minutes of table resolution) are the same time.
  # The test asserts it is at least 0.006 d and below one day, so it cannot become a pass-everything value.
  faq_btjd_tolerance_d = 0.006,
  # Julian date of MJD (Modified Julian Date) zero, a definition: MJD = JD - 2400000.5 (IAU/SOFA convention). It must agree with
  # forecast_unix_epoch_jd (2440587.5) minus the Unix epoch in MJD (40587): a test checks that against R/other_years.R mjd_year().
  faq_mjd_jd_offset = 2400000.5,

  # --- the quiz on the FAQ facts (plans/0035-faq-quiz.md): the one home of every round and distractor rule. Nothing here is a
  # fact about the data; the facts are read from faq/values.json.
  quiz_seed = 3501L, # every shuffle of the quiz draws from a local stream seeded from this and the question's own id
  quiz_n_options = 4L, # options of a multiple-choice question (a pair question has two by construction)
  quiz_scale_factors = c(0.5, 2, 0.25, 4, 1.25, 0.8), # wrong numbers made by multiplying the true one (a table with no neighbours)
  quiz_int_offsets = c(-10L, -5L, -2L, -1L, 1L, 2L, 5L, 10L), # wrong counts made by adding one of these to the true count
  quiz_date_offsets_d = c(-365, -30, -7, -1, 1, 7, 30, 365), # wrong dates: whole days added to the true date
  quiz_min_distractor_gap = 0.005, # any two options differ by at least this share of the larger (after display rounding)
  # a pair question needs the larger to be at least this many times the smaller. Most sector lengths lie within a factor of about 1.2 of
  # each other (24.45 to 28.76 days), so a window starting at 1.3 keeps only the pairs with an outlier, the only close calls worth asking.
  quiz_pair_ratio_min = 1.3,
  quiz_pair_ratio_max = 10, # and at most this many (a ratio beyond it is not a close call worth asking)
  quiz_max_uses_per_item = 2L, # one sector appears in at most this many pair questions
  quiz_questions_per_round = 10L, # the seeded round shown on the page

  # --- outputs (all gitignored, except the committed plans/run_log.csv) ---
  data_dir = "data",
  run_log_csv = "plans/run_log.csv",
  # the stage label of the positive-control run's rows in plans/run_log.csv (plan 0011); NOT `stage` (the main run's)
  control_log_stage = "1c-control",
  # the committed evidence tables the pipeline rebuilds (plans/claims_check.csv, plans/tic_<id>_*.csv, ...;
  # R/evidence_records.R)
  plans_dir = "plans",
  # The plans whose generated tables the pipeline rewrites (R/plan_render.R; only the lines between the BEGIN/END
  # markers). The plan of the flipped tail is ft_files$plan (CONFIG_FLIPPED_TAIL).
  plan_files = c(
    positive_control = "plans/0011-positive-control.md",
    min_events = "plans/0013-min-events.md",
    variable_flag = "plans/0015-variable-flag.md",
    followup = "plans/0016-tic-713222452.md",
    eb_vetting = "plans/0023-eb-vetting.md",
    transit_timing = "plans/0024-transit-timing.md",
    transit_epoch = "plans/0025-sector-epoch.md"
  ),

  # --- hosting on Hugging Face (scripts/stage_hf.R, upload_hf.sh, verify_hf.R) ---
  hf_repo = "JohnGavin/tess-qlp-s0098-prototype", # scripts/upload_hf.sh repeats it; a test keeps them equal
  hf_stage_dir = "data/hf_stage", # gitignored staging directory
  hf_row_group = 98304L, # 48 x 2,048-row DuckDB vectors, as in scripts/archive/storage_1c.R
  # columns in each star's own file inside cadences_by_star.bin (R/star_blob.R)
  hf_star_columns = c("time", "flux", "flux_err"),
  # one star's cadences must be read in under this many seconds (ISSUES #5, #14);
  # browser/read_timing.html repeats it in ms, a test keeps them equal
  read_one_star_target_s = 2,
  read_speed_reps = 7L, # timed reads per variant in scripts/measure_read_speed.R (at least 5)

  # --- pipeline metrics and disk guard (scripts/run_pipeline.R, R/disk_guard.R,
  #     R/pipeline_metrics.R, R/run_pipeline.R) ---
  metrics_db = "data/metrics.duckdb", # gitignored; tables runs, targets, workers, disk
  metrics_csv = "plans/pipeline_metrics.csv", # committed per-run, per-target-family summary
  metrics_seconds = 5, # seconds between crew worker memory/CPU samples
  # Refuse to start unless free space minus the run's projected growth stays at
  # or above this (GiB). 40 is the machine-wide floor of disk_headroom_check.sh.
  disk_min_free_gib = 40,
  # During the run: stop tar_make cleanly if free space falls below this (GiB).
  disk_hard_floor_gib = 15,
  disk_poll_seconds = 30, # seconds between free-space samples during a run
  # per-star dynamic parents; their mean branch bytes x missing branches is the
  # run's projected growth
  disk_per_star_parents = c("fetched", "searched", "flipped_searched")
)

# Which CONFIG settings each pipeline stage uses. _targets.R turns each entry
# into a small settings target, and a stage's targets receive ONLY that list,
# so changing a search setting cannot invalidate the downloads (no function in
# R/ may mention CONFIG; tests/testthat/test-config-deps.R enforces it).
# Every CONFIG key must appear here or in CONFIG_NOT_IN_TARGETS (same test).
SEARCH_KEYS <- c(
  "bin_minutes", "seg_gap_days", "seg_min_points", "seg_edge_trim_days",
  "min_binned_points", "bls_durations", "bls_min_period",
  "bls_max_period", "bls_frequency_factor", "bls_period_grid",
  "bls_grid_oversample", "bls_grid_density", "bls_objective", "bls_top_n",
  "peak_mask_frac"
)
CONFIG_STAGES <- list(
  list_file = c("target_list_url", "data_dir"),
  sample = c("n_stars", "seed", "prev_stage_n"),
  fetch = c("sector", "mast_base", "download_tries", "download_timeout_s",
            "orbit_gap_days"),
  search = SEARCH_KEYS,
  inject_design = c("inj_seed", "inj_n_stars", "inj_depths", "inj_period_range"),
  calibrate = c(SEARCH_KEYS, "inj_period", "inj_duration", "inj_depth_sigma",
                "inj_tolerance", "inj_alias_factors", "inj_seed", "inj_n_stars", "inj_depths",
                "inj_period_range"),
  threshold = "threshold_probs",
  vet = c("min_events", "variable_flag", "variable_flag_tol"),
  # the eclipsing-binary checks (plans/0023): the stage also reads the search
  # settings (its light curve is the search's) and `vet` (min_events), as
  # arguments, so editing an inspect_ value outdates this stage only
  inspect = c("inspect_edge_window_d", "inspect_gap_window_d", "inspect_gap_min_d",
              "inspect_binom_alpha", "inspect_min_near", "inspect_period_tol",
              "inspect_share_min", "inspect_share_min_events", "inspect_same_camera_min",
              "inspect_null_excess_min", "inspect_flipped_snr_frac", "inspect_odd_even_sigma",
              "inspect_secondary_sigma", "inspect_secondary_frac", "inspect_secondary_min_bins",
              "inspect_shape_min_duration_d", "inspect_v_ratio", "inspect_u_ratio",
              "inspect_rjup_max", "inspect_chisq_alpha", "inspect_top_share_max",
              "inspect_duration_factor", "inspect_min_events_planet"),
  # per-transit timing (plans/0024): the stage also reads the search settings (the light curve is
  # the search's) as an argument, and the claimed period from the claims file
  timing = c("timing_window_d", "timing_step_d", "timing_min_window_cover", "timing_min_box_cover",
             "timing_min_dchi2", "timing_n_inject", "timing_min_inject_accept", "timing_inject_seed",
             "timing_sigma_min_d", "timing_sigma_max_d", "timing_min_sector_times",
             "timing_min_holdout_times", "timing_alias_dchi2", "timing_match_k", "timing_pass_frac",
             "timing_min_matched", "timing_chance_alpha", "timing_neg_shift_phase", "inj_tolerance"),
  # the thresholds of plan 0024's predictions (its section "Predictions"); a stage of their own so that editing one
  # does not outdate the timing stage
  timing_prediction = c("timing_pred_min_timed_s98", "timing_pred_min_timed_s32", "timing_pred_min_timed_s6",
                        "timing_pred_min_holdout_pass", "timing_pred_max_holdout_fail",
                        "timing_pred_max_negative_pass", "timing_pred_n_alias"),
  # the sector epoch, the settled cycle count and the scored negative control (plans/0025): the stage also reads
  # plan 0024's timing settings (as an argument), so editing one of these outdates the timing_epoch targets only
  timing_epoch = c("epoch_min_windows", "epoch_min_dchi2", "epoch_settle_dchi2", "epoch_stack_times",
                   "epoch_inject_seed"),
  timing_epoch_prediction = c("epoch_pred_max_negative_stack", "epoch_pred_max_negative_pass",
                              "epoch_pred_max_holdout_fail", "epoch_pred_min_holdout_pass"),
  # the frozen forecast, its backtest and the project database (plans/0026): the stage also reads the timing and epoch
  # settings as arguments, so editing one of these outdates the forecast targets only
  forecast = c("forecast_signal", "forecast_s110_sector", "forecast_s110_start_utc", "forecast_s110_end_utc",
               "forecast_backtest_fit_sectors", "forecast_backtest_held_sector", "forecast_scale_floor",
               "forecast_weight_cut", "forecast_inner", "forecast_outer", "forecast_cdf_at_obs_lo", "forecast_cdf_at_obs_hi",
               "forecast_wide_period_share", "forecast_naive_label",
               "forecast_shift_period_fraction", "forecast_shift_sd_multiple", "forecast_quantile_tol_d", "forecast_drift_tol_d", "forecast_prereg_match_tol_d", "forecast_b_none_label",
               "forecast_frozen_stem", "forecast_freeze_deadline", "forecast_amended_stem", "forecast_record_status",
               "forecast_superseded_status", "forecast_superseded_example", "forecast_btjd_offset",
               "forecast_unix_epoch_jd", "forecast_tdb_minus_utc_s", "forecast_db_file"),
  # where the forecast history is written (plan 0029); the target also reads cfg_plans and the settings it hashes as arguments
  forecast_history = c("history_stem", "history_sources_stem"),
  # the ExoFOP request (plans/0027): the stage also reads cfg_forecast (the BTJD offset, the window) and cfg_timing
  # (the tolerance of the claimed period) as arguments
  exofop = c("exofop_help_url", "exofop_functions_link_text", "exofop_target_url", "exofop_target_ext", "exofop_toi_table_url", "exofop_user_agent",
             "exofop_min_gap_s", "exofop_max_bytes", "exofop_timeout_s", "exofop_cache_dir", "exofop_log_stage",
             "exofop_bjd_min", "exofop_frozen_stem", "exofop_columns", "data_dir", "run_log_csv"),
  # signal B's search, gate and forecast (plans/0026 "Signal B"): the stage also reads the search, timing, epoch and forecast
  # settings as arguments, so editing one of these outdates the signal_b targets only
  signal_b = c("signal_b_signal", "signal_b_example", "signal_b_period_d", "signal_b_period_min_d", "signal_b_period_max_d",
               "signal_b_mask_half_width_durations", "signal_b_match_tol_d", "signal_b_min_sectors", "signal_b_frozen_stem",
               "signal_b_prereg_note_none", "signal_b_prereg_note"),
  # the post hoc forecast of signal B (plans/0036): its targets also read the search, timing, epoch, forecast, signal_b and b110
  # settings (the ExoFOP row's id) as arguments; the earlier stages read none of these keys
  b_posthoc = c("b_posthoc_stem", "b_posthoc_example", "b_posthoc_label", "b_posthoc_note", "b_posthoc_exofop_stem",
                "b_posthoc_prereg_stem", "b_posthoc_match_period_share"),
  # the confirmation cutoff (plans/0030): it also reads `control_claims_file` (the stars it must not compute on) and `sector`
  # (the cutoff's label); both are shared keys. It reads no `control_*` setting and no survey cutoff.
  confirm = c("confirm_far", "confirm_min_sectors", "confirm_n_sectors", "confirm_window_d", "confirm_grid_oversample",
              "confirm_conf", "confirm_range_d", "confirm_period_seed", "confirm_split_seed", "confirm_inject_seed",
              "confirm_n_classes", "confirm_min_off_windows", "confirm_mad_floor", "confirm_mask_pad_durations",
              "confirm_max_wall_hours", "confirm_prereg_stem", "confirm_n_period_bins", "control_claims_file", "sector"),
  # the capped-spread confirmation on fresh sectors (plans/0031): its targets also read `confirm` (as cfg_confirm), the fetch and
  # search settings and the target-list directory (cfg_list_file) as arguments; the plan 0030 targets read none of these keys
  confirm_fresh = c("confirm_spread_rule", "confirm_fresh_sectors", "confirm_fresh_n", "confirm_fresh_seed",
                    "confirm_target_list_pattern", "confirm_fetch_max_hours", "confirm_fetch_max_fail_share",
                    "confirm_ref_exptime_s"),
  # the pre-registered test of signal B in Sector 110 (plans/0032): its targets also read `confirm` and `confirm_fresh` (as
  # cfg_confirm, cfg_confirm_fresh), `signal_b` (the mask half-width), `forecast` (the Sector 110 window), the fetch and search
  # settings and the plans directory as arguments; the earlier stages read none of these keys
  b110 = c("b110_sector", "b110_n", "b110_seed", "b110_mask_seed", "b110_min_sectors", "b110_n_sectors", "b110_min_transits",
           "b110_transit_min_share", "b110_mask_ratio", "b110_step3", "b110_prereg_stem", "b110_exofop_id_b",
           "b110_exofop_id_a", "b110_fetch_max_hours", "b110_fetch_max_fail_share"),
  # the Sector 110 scoring of signal A and the post hoc B rows (plans/0037): its targets also read the fetch, search, timing, epoch,
  # forecast, signal_b, b110 and b_posthoc settings and the plans directory as arguments; the earlier stages read none of these keys
  s110 = c("s110_score", "s110_b_posthoc_score", "s110_b110_result_file", "s110_stem", "s110_bph_stem", "s110_prereg_timing_k",
           "s110_prereg_min_sensitivity", "s110_prereg_min_cadences", "s110_prereg_min_pool_windows", "s110_watch_stem", "s110_alias_step_tol"),
  control =c("control_claims_file", "control_alias_factors", "control_cutoff_metric",
              "control_radius_nsigma", "tic_api_url", "inj_tolerance", "sector",
              "download_tries", "download_timeout_s"),
  prereg = c("prereg_record_url", "prereg_file_key", "prereg_member",
             "download_tries", "download_timeout_s"),
  prereg_zip = c("prereg_record_url", "prereg_file_key", "prereg_member", "prereg_zip_cache_dir", "prereg_zip_log_stage",
                 "prereg_zip_max_bytes", "prereg_zip_timeout_s", "prereg_zip_expected_bytes", "prereg_zip_earlier_md5",
                 "prereg_signals", "prereg_sigma_field", "prereg_minutes_per_day", "prereg_cov_signal", "prereg_cov_field",
                 "prereg_sigma_check_tol_min",
                 "data_dir", "run_log_csv"),
  prereg_radius = c("prereg_radius_record_url", "prereg_radius_zip_key", "prereg_radius_member",
                    "prereg_radius_json_key", "prereg_radius_max_zip_bytes", "data_dir",
                    "download_tries", "download_timeout_s"),
  other_years = c("tic_api_url", "other_years_provenance", "download_tries", "download_timeout_s"),
  followup = c("followup_tic_id", "followup_rank", "tic_api_url", "gaia_tap_url",
               "gaia_adql_dr3_id", "gaia_param_columns", "gaia_adql_params", "gaia_adql_vari",
               "gaia_vari_tables", "exofop_toi_url", "exofop_ctoi_url", "followup_tries",
               "followup_retry_wait_s", "download_tries", "download_timeout_s"),
  # the FAQ page's own settings (plans/0033): its targets also read cfg_forecast (the BTJD offset, the sector 110 window),
  # cfg_search (the gap threshold, the bin width), cfg_fetch (the held sector) and cfg_other_years (the product name)
  faq = c("faq_orbit_times_url", "faq_orbit_times_path", "faq_orbit_checked_path", "faq_orbit_max_age_d",
          "faq_orbit_timeout_s", "faq_orbit_max_bytes", "faq_user_agent", "faq_quantile_type", "faq_quartile_probs",
          "faq_spread_probs", "faq_scales", "faq_btjd_tolerance_d", "faq_mjd_jd_offset"),
  # the quiz's rules (plans/0035): its targets also read the committed faq/values.json through faq_values_file
  quiz = c("quiz_seed", "quiz_n_options", "quiz_scale_factors", "quiz_int_offsets", "quiz_date_offsets_d", "quiz_min_distractor_gap",
           "quiz_pair_ratio_min", "quiz_pair_ratio_max", "quiz_max_uses_per_item", "quiz_questions_per_round"),
  output = "data_dir",
  plans = "plans_dir",
  plan_files = "plan_files",
  # the run log whose control-run stage rows plans/0011 shows
  plan_run_log = c("run_log_csv", "control_log_stage"),
  quality_findings = c("quality_flag_bits", "quality_flag_share_probs", "quality_flag_share_thresholds",
                       "quality_flag_group_thresholds", "quality_flag_run_prob",
                       "quality_flag_consensus_share", "quality_flag_star_frac", "quality_flag_stage"),
  eb_reproduction = c("eb_repro_min_events", "inspect_six_flags"),
  # the report of the vetting rule against plan 0013 (rec_min_events_tables()); min_events comes from the vet stage
  min_events_report = c("min_events_proposed", "min_events_single", "min_events_stays"),
  # the report of the variable flag against plan 0015 (rec_variable_flag_tables())
  # (variable_flag and variable_flag_tol come from the vet stage; the target adds them)
  variable_flag_report = c("followup_tic_id", "variable_flag_leave",
                           "variable_flag_stay", "variable_flag_n_shuffles", "variable_flag_shuffle_seed",
                           "variable_flag_shuffle_prob", "variable_flag_top_n", "inspect_six_list", "inspect_six_n")
)
# Settings no target uses (controller size, labels).
# Committed evidence files of a PAST stage that plans quote. No target may write to one of these paths
# (tests/testthat/test-frozen-evidence.R); a rerun on newer data writes a stage-named file instead.
FROZEN_EVIDENCE <- c(
  "plans/quality_flag_findings.csv", # stage 1b, 100 stars, 2,416,335 rows (plan 0007)
  "plans/quality_flag_by_camera.csv"
)

CONFIG_NOT_IN_TARGETS <- c("n_workers", "hf_repo",
                           "stage", # the label of the main run's rows in plans/run_log.csv: recording scripts only

                           "hf_stage_dir", "hf_row_group", "hf_star_columns",
                           "read_one_star_target_s", "read_speed_reps",
                           "metrics_db", "metrics_csv", "metrics_seconds",
                           "disk_min_free_gib", "disk_hard_floor_gib",
                           "disk_poll_seconds", "disk_per_star_parents")

# R/followup.R and R/glossary.R read the planet-size limit and the duration
# factor as INSPECT$rjup_max and INSPECT$duration_factor. They are the same two
# values as inspect_rjup_max and inspect_duration_factor above, derived here and
# not a second home; only those two, so that editing any other inspect_
# threshold does not outdate the follow-up targets. Built here, not in R/:
# no file in R/ may read CONFIG (tests/testthat/test-config-deps.R), and the
# scripts that source R/ alone (storage_1c.R, check_single_reader.R) then still
# source cleanly.
INSPECT <- list(
  rjup_max = CONFIG$inspect_rjup_max,
  duration_factor = CONFIG$inspect_duration_factor
)

# ---- the cost of keeping two dashboard builds in step (scripts/two_builds_cost.R) ----------------
# The dashboard is built twice: as a Quarto site and as a single-file artifact. The owner keeps both in step and
# tracks what the second build adds. A path belongs to the FIRST set below whose pattern matches (perl regex):
#   artifact  exists only because of the single-file build: delete the artifact build and the file goes with it
#   site      exists only because of the Quarto site build (the artifact never ships or reads it)
#   shared    every other dashboard file: the pages, charts, styles and checks both builds read
# Other files of the repository are not dashboard files and count in no set. Run-log stages: seconds of each build
# come from plans/run_log.csv (stage dashboard-artifact is written by scripts/build_dashboard_artifact.R; the
# site's seconds are the render and the checks of stage dashboard; the artifact's staging for a publish counts too).
DASHBOARD_COST <- list(
  file_sets = list(
    artifact = c("^R/dashboard_artifact\\.R$", "^R/artifact_publish\\.R$", "^dashboard/css/artifact\\.css$",
                 "^dashboard/lib/artifact\\.js$", "^dashboard/lib/backend-snapshot\\.js$", "^scripts/[^/]*artifact[^/]*$",
                 "^tests/testthat/test-artifact-publish\\.R$", "^tests/testthat/test-dashboard-artifact\\.R$",
                 "^dashboard/tests/artifact\\.test\\.mjs$"),
    site = c("^dashboard/_quarto\\.yml$", "^dashboard/lib/backend-live\\.js$", "^scripts/build_dashboard\\.R$",
             "^scripts/post_render_contrast\\.sh$", "^R/dashboard_build\\.R$", "^tests/testthat/test-post-render-contrast\\.R$"),
    shared = c("^dashboard/", "^R/dashboard_", "^tests/testthat/test-dashboard-",
               "^scripts/check_page_chrome\\.mjs$",
               # the FAQ page (plans/0033): its values and text are generated once and both builds read them
               "^R/faq\\.R$", "^scripts/build_faq\\.R$", "^faq/", "^tests/testthat/test-faq",
               # the quiz on the FAQ facts (plans/0035): its bank and page are generated once and both builds read them
               "^R/faq_quiz\\.R$", "^scripts/build_quiz\\.R$", "^scripts/check_quiz_browser\\.mjs$", "^quiz/", "^tests/testthat/test-quiz")
  ),
  stages = list(
    artifact = list(stage = c("dashboard-artifact", "artifact-publish"), steps = NULL),
    site = list(stage = "dashboard", steps = c("dashboard:render", "dashboard:checks"))
  )
)

# ---- the one-detector slice (plans/0019-ccd-slice.md, ISSUES.md #7) --------------
# A SEPARATE targets project (_targets_ccd.R, store _targets_ccd) that fetches,
# reduces and stages 5,000 random stars of ONE camera/CCD, with no search, to
# measure storage and hosting at a larger scale. It reads CONFIG_CCD, which is
# CONFIG with the values below replaced or added; nothing in CONFIG changes, so
# the main pipeline's targets stay up to date. Run it with
#   Rscript --vanilla scripts/run_pipeline.R --project=ccd
CONFIG_CCD <- utils::modifyList(CONFIG, list(
  stage = "ccd-5k", # label of the run in the metrics tables
  n_stars = 5000L, # random stars drawn from the chosen detector's pool
  seed = 5098L, # the one shuffle of that pool (sector 98, slice 5); fixed before fetching
  prev_stage_n = 0L, # unused here (no stage 1b prefix check)
  data_dir = "data/ccd", # parquet, crew logs and metrics logs of the slice; gitignored
  hf_stage_dir = "data/ccd/hf_stage",
  # The detector is chosen by code (R/ccd_slice.R: the detector with the most
  # target-list stars by nearest labelled neighbours, ties to the lowest camera
  # then ccd); the labelled stars are the prototype sample's header values.
  ccd_training_file = "plans/ccd_slice_training_labels.csv",
  ccd_k = 7L, # neighbours that vote on a position's detector
  # What goes to Hugging Face: no search tables, one more bin width.
  hf_small_tables = c("stars", "manifest", "quality_bits"),
  hf_extra_bin_minutes = 30,
  # only `fetched` branches exist (no search), so only they set the projection
  disk_per_star_parents = "fetched"
))
CONFIG_STAGES_CCD <- list(
  list_file = CONFIG_STAGES$list_file,
  ccd_sample = c("n_stars", "seed", "ccd_training_file", "ccd_k"),
  fetch = CONFIG_STAGES$fetch,
  output = "data_dir"
)

# ---- the full detector in shards (plans/0020-shard-stream.md, ISSUES.md #7) --------
# _targets_ccd_full.R: ALL stars of the chosen detector (the rule of CONFIG_CCD,
# without the sample), cut into shards of `shard_size` consecutive tic_ids; one shard
# is one targets branch. Run with
#   Rscript --vanilla scripts/run_pipeline.R --project=ccd_full
# and, beside it, scripts/upload_shards.R --project=ccd_full.
CONFIG_CCD_FULL <- utils::modifyList(CONFIG_CCD, list(
  stage = "ccd-full",
  data_dir = "data/ccd_full", # shard work/stage/state folders, crew and metrics logs; gitignored
  hf_stage_dir = "data/ccd_full/final",
  shard_size = 250L, # stars per shard (plans/0020: a shard is about 25 MB hosted)
  max_shards = NA_integer_, # NA = every shard; a smoke run keeps the first few
  # NEW folder of the prototype repo; nothing outside it is ever written
  hf_prefix = "ccd/s0098-cam1-ccd3-full",
  upload_batch = 8L, # shards per Hugging Face commit
  upload_poll_seconds = 90,
  # the disk guard projects the growth of a run from the mean bytes of the branches
  # of these targets times the branches still to build; n_stars is read by it as
  # the planned number of branches (254 shards), not a number of stars
  n_stars = 254L,
  disk_per_star_parents = "shard_result"
))
CONFIG_STAGES_CCD_FULL <- list(
  list_file = CONFIG_STAGES$list_file,
  ccd_sample = c("ccd_training_file", "ccd_k"),
  fetch = CONFIG_STAGES$fetch,
  shard = c("shard_size", "max_shards", "hf_row_group", "hf_star_columns", "data_dir"),
  output = "data_dir"
)
# The smoke run: 2 shards of 50 stars, its own folders, store and prefix (never uploaded
# for real: the uploader runs it with --dry-run).
CONFIG_CCD_SMOKE <- utils::modifyList(CONFIG_CCD_FULL, list(
  stage = "ccd-full-smoke",
  data_dir = "data/ccd_full_smoke",
  hf_stage_dir = "data/ccd_full_smoke/final",
  shard_size = 50L, max_shards = 2L, n_stars = 2L,
  hf_prefix = "ccd/s0098-cam1-ccd3-full-smoke"
))

# The same smoke run in its own folders: the restart test kills a run of this project after
# its first shard and runs it again (plans/0020, "Results").
CONFIG_CCD_RESUME <- utils::modifyList(CONFIG_CCD_SMOKE, list(
  stage = "ccd-full-resume",
  data_dir = "data/ccd_full_resume",
  hf_stage_dir = "data/ccd_full_resume/final",
  hf_prefix = "ccd/s0098-cam1-ccd3-full-resume"
))

# ---- the search of the full detector (plans/0021-ccd-search.md, ISSUES.md #7) -------
# _targets_ccd_search.R: the main pipeline's search (SEARCH_KEYS, unchanged) on every usable
# star of the detector, read from the HOSTED shards of CONFIG_CCD_FULL one shard at a time.
# It starts from CONFIG_CCD_FULL, itself CONFIG with changes, so the search settings are
# main's and follow a change in CONFIG (tests/testthat/test-ccd-search.R). n_stars (branches
# for the disk guard) is CONFIG_CCD_FULL's own. Run with
#   Rscript --vanilla scripts/run_pipeline.R --project=ccd_search
CONFIG_CCD_SEARCH <- utils::modifyList(CONFIG_CCD_FULL, list(
  stage = "ccd-search",
  data_dir = "data/ccd_search", # work folder (one downloaded shard per worker), crew and metrics logs; gitignored
  hf_stage_dir = "data/ccd_search/final",
  # the hosted shards that are read (plan 0020's prefix); nothing is written there
  hf_source_prefix = CONFIG_CCD_FULL$hf_prefix,
  # NEW folder of the prototype repo for the summary files; nothing outside it is written
  hf_prefix = "ccd/s0098-cam1-ccd3-full-search",
  # one GET of a shard file: tries (429 and 5xx are retried), first wait in seconds (doubles), timeout
  source_tries = 6L,
  source_wait_s = 10,
  source_timeout_s = 600,
  disk_per_star_parents = "shard_search"
))
CONFIG_STAGES_CCD_SEARCH <- list(
  source = c("hf_repo", "hf_source_prefix", "source_tries", "source_wait_s", "source_timeout_s"),
  search = SEARCH_KEYS,
  threshold = "threshold_probs",
  shard = c("max_shards", "data_dir")
)
# The smoke run: the first 2 shards, its own folders, store and prefix (never uploaded for real).
CONFIG_CCD_SEARCH_SMOKE <- utils::modifyList(CONFIG_CCD_SEARCH, list(
  stage = "ccd-search-smoke",
  data_dir = "data/ccd_search_smoke",
  hf_stage_dir = "data/ccd_search_smoke/final",
  max_shards = 2L, n_stars = 2L,
  hf_prefix = "ccd/s0098-cam1-ccd3-full-search-smoke"
))

# ---- the GitHub Actions shard pilot (plans/0038-actions-shard-pilot.md, GitHub issue #10) ------------
# A few shards of the SECOND detector, each as one job of a workflow matrix, uploaded to a NEW public
# dataset. It starts from CONFIG_CCD_SEARCH (the fetch, shard and search settings), and drops
# hf_repo, hf_prefix and hf_source_prefix (a NULL removes a key), so no code path of the pilot can name
# the production dataset or one of its folders by inheriting it: the pilot's own location is
# pilot_hf_repo and pilot_prefix_root. R/pilot_guard.R refuses anything else. There is no targets project:
# scripts/pilot_preflight.R and scripts/pilot_shard.R call the functions of plans 0020 and 0021 directly.
# The thresholds below are the table of plan 0038 ("Decision rules"); tests/testthat/test-pilot-plan.R keeps
# the two equal, so a threshold changed here without a new plan fails.
CONFIG_PILOT <- utils::modifyList(CONFIG_CCD_SEARCH, list(
  stage = "actions-pilot",
  data_dir = "data/actions_pilot", # work, stage and state folders of one job; gitignored
  hf_stage_dir = "data/actions_pilot/final",
  hf_repo = NULL, hf_prefix = NULL, hf_source_prefix = NULL,
  # where the pilot writes: a NEW public dataset (the owner creates it) and one folder per run in it
  pilot_hf_repo = "JohnGavin/tess-qlp-actions-pilot",
  pilot_prefix_root = "pilot",
  pilot_label = "p1", # default run label; the workflow can pass another, and a used label is refused
  pilot_secret_name = "ASTRO_PILOT_HF_TOKEN", # the repository secret the upload step reads (as HF_TOKEN)
  pilot_hf_nix = "nix/pilot-hf.nix", # the shell that provides the hf program
  # the detector: the pilot_detector_rank-th row, by star count, of pilot_selection_csv
  pilot_detector_rank = 2L,
  pilot_selection_csv = "plans/ccd_slice_selection.csv",
  pilot_shards = 4L, # shards of one run by default (the first runs of consecutive tic_ids)
  pilot_max_shards = 8L, # the most one dispatch may ask for
  # the laptop run the pilot is compared with (derived from these files, never typed)
  pilot_baseline_branches = "plans/ccd_full_branches.csv",
  pilot_baseline_search = "plans/ccd_search_shards.csv",
  pilot_baseline_shards = "plans/ccd_full_shards.csv",
  # decision rules (plan 0038)
  pilot_fetch_ratio_go = 2,
  pilot_fetch_ratio_nogo = 4,
  pilot_rss_max_gb = 2,
  pilot_nonok_max_share = 0.02,
  pilot_429_max_share = 0.01,
  pilot_search_error_max_share = 0.02, # Amendment 1: stars whose search raised an error, of the stars it handled
  pilot_upload_tries = 3L,
  pilot_upload_wait_s = 30, # first wait between upload tries (doubles)
  pilot_job_timeout_minutes = 150L # the workflow's timeout-minutes (a test keeps them equal)
))
# Reported, not judged: the projected wall time of the sector at these numbers of concurrent jobs. The first is the
# pilot's own number of shards (one home: pilot_shards); the other two are GitHub limits.
CONFIG_PILOT$pilot_projection_jobs <- c(CONFIG_PILOT$pilot_shards, 20L, 256L) # MANUAL: no machine-readable source for 20 (free-plan concurrent jobs) or 256 (matrix limit); see #51
CONFIG_STAGES_PILOT <- list(
  list_file = CONFIG_STAGES$list_file,
  ccd_sample = c("ccd_training_file", "ccd_k"),
  fetch = CONFIG_STAGES$fetch,
  shard = c("shard_size", "hf_row_group", "hf_star_columns", "data_dir"),
  search = SEARCH_KEYS,
  source = c("source_tries", "source_wait_s", "source_timeout_s")
)

# ---- the flipped tail of the detector search (plans/0022-flipped-tail.md, ISSUES.md #24) ----------
# EVERY parameter of the #24 work lives here and nowhere else: limits, tolerances, cone and aperture
# radii, filter values, request budgets, seeds, thresholds, alphas, bars and window ranks. Functions in R/
# and the scripts take them as arguments (R/ never mentions CONFIG); tests/testthat/test-flipped-single-source.R
# fails when one of these values reappears as a literal in R/ or scripts/ without an allow-list entry that
# says why. Values are the ones the plan fixed before the runs; the move changed none of them.
# _targets_flipped_tail.R turns the cached ephemeris answers and the CCD store into the evidence tables of
# Amendments 2 to 4 and the conclusion table of plan 0022. Run it only through
#   Rscript --vanilla scripts/run_pipeline.R --project=flipped_tail
# No network call runs inside a target: the caches are file targets.
CONFIG_FLIPPED_TAIL <- utils::modifyList(CONFIG_CCD_SEARCH, list(
  stage = "flipped-tail",
  data_dir = "data/flipped_tail_run", # crew and metrics logs of this project; gitignored
  hf_stage_dir = "data/flipped_tail_run/final",
  n_workers = 2L,
  n_stars = 1L,
  disk_per_star_parents = character(), # no per-star branches: no growth projection
  # where the inputs, the caches and the outputs are (relative to the project root)
  ft_files = list(
    thr_main = "plans/ccd_search_main_threshold.csv", # main's flipped_q99: the SNR S of the rule
    thr_ccd = "plans/ccd_search_threshold.csv", # the CCD flipped_q99: secondary S
    stars_first = "plans/flipped_tail_stars.csv", # first diagnosis, one row per cohort star (hosted reads)
    stars_a2 = "plans/flipped_tail_a2_stars.csv", # Amendment 2 cohorts (hosted reads)
    asteroids_windows = "plans/flipped_tail_asteroids_combined_windows.csv", # Amendment 1 windows (service per window)
    posthoc_tracks = "plans/flipped_tail_posthoc_tracks.csv", # post hoc track fit (out_posthoc_tracks; read by the asteroid checks)
    probe_decision = "plans/flipped_tail_a4_probe_decision.csv", # the Amendment 4 probe's outcome
    fetch_record = "plans/flipped_tail_fetch_record.csv", # facts of the fetch runs that no cache holds
    plans_dir = "plans",
    plan = "plans/0022-flipped-tail.md", # the plan whose conclusion block the pipeline rewrites (render_plan_block())
    cache_root = "data/ephemeris", # Amendment 1 answers in tess/ and jpl/, Amendment 2's in a2/, Amendment 4's in a4/
    cache_a2 = "data/ephemeris/a2",
    cache_a4 = "data/ephemeris/a4",
    cache_probe = "data/ephemeris/a4_probe",
    cadences = "data/flipped_tail", # cadences of the cohort stars, one rds per star
    ccd_store = "_targets_ccd_search" # the CCD search store (search_results)
  ),
  # the services (SkyBoT, JPL), the aperture and the magnitude rule
  ft_service = list(
    skybot_url = "https://ssp.imcce.fr/webservices/skybot/api/conesearch.php",
    horizons_url = "https://ssd.jpl.nasa.gov/api/horizons.api",
    ident_url = "https://ssd-api.jpl.nasa.gov/sb_ident.api",
    tt_minus_utc_s = 69.184, # 37 s of leap seconds + 32.184 s, in the year of the data (was R/skybot.R)
    cone_radius_arcsec = 300, # was sb_request_url(radius = 300); also the JPL half-width
    observer = "@tess",
    obj_filter = 100L, # asteroids only
    refsys = "EQJ2000",
    from = "flipcheck",
    pos_err_filter_arcsec = 120, # the SkyBoT default position-error filter of Amendments 1 and 2 (was PO_OLD_FILTER)
    pixel_arcsec = 21, # MANUAL: no source (instrument handbook, a PDF); TESS pixel scale (was AB_PIXEL_ARCSEC)
    aperture_pixels = 2, # the aperture radius of Amendment 1 in pixels: radius 42 arcsec = 2 x 21
    no_rates_radius_arcsec = 78, # 42 plus about 36: the half-window motion of a typical main-belt object (Amendment 1b)
    v_minus_t = 0.7, # MANUAL: no source (Sun-coloured object; was AB_V_MINUS_T)
    vmag_cap = 20, # the faintest magnitude the two services list (JPL vmag-lim; was AB_VMAG_CAP and cap = 20)
    margin_mag = 1.5, # allowance of Amendment 1's magnitude rule; also H8a's band (was sb_v_limit margin, FU_BAND_MAG)
    skybot_last_good_jd = 2461036.5, # end of SkyBoT's TESS ephemeris (Amendment 1b)
    connect_timeout_s = 20, # was sb_default_fetch
    timeout_s = 45,
    user_agent = "flipcheck (research, polite)",
    retry_waits_s = c(5, 15), # waits between the attempts of one request (was sb_fetch_cached waits)
    jpl_retry_waits_s = 5,
    hosted_read_tries = 6L, hosted_read_wait_s = 5, # a hosted per-star read: tries, first wait (doubles)
    min_gap_s = 1, # at most one request per second
    horizons_step = "1 h",
    horizons_pad_days = 1, # the Horizons span is padded by this many days each side
    http_ok = 200L, http_empty = 204L, # the HTTP statuses that carry an answer (204: no object in the cone)
    note_max_chars = 200L # a service message is cut to this many characters
  ),
  # the first diagnosis (plan 0022, "Design") and its post hoc track fit
  ft_core = list(
    n_top = 100L, n_ctrl = 200L, seed = 24098L, # was N_TOP, N_CTRL, SEED of diagnose_flipped_tail.R
    seed_offsets = c(overlap = 1L, cross = 2L, nn = 3L, shard = 4L), # SEED + offset, one stream per measurement
    tail_cut = 200, # the flipped SNR above which a star is a tail star (measurements 8 and 9)
    edge_within_days = 1, # "close to a segment edge"
    density_radius_deg = 0.05,
    density_decile_probs = c(0.1, 0.9),
    cell_days = 0.25, # width of a time cell of the overlap count (was FT_CELL_DAYS)
    overlap_n_null = 2000L, cross_n_null = 1000L, nn_n_null = 1000L, shard_n_null = 1000L,
    cw_min_stars = 50L, # stars with data a c_w needs (A3's MIN_STARS too)
    null_prob = 0.99, # the percentile of every null cut-off
    nn_null_prob = 0.05, # the lower percentile of the nearest-neighbour null
    reproduce_tol = 1e-6, # a stored and a re-run flipped result agree within this relative difference
    gate_top_min = 95L, gate_ctrl_min = 190L, # read-and-reproduce gate of the plan and of Amendment 2
    expect_results_rows = 35039L, # rows of the hosted results table the diagnosis was written for
    harmonic_min_events = 3L, # "repeating": a harmonic real and flipped period with at least this many events
    crowd_min = 10, # H1 per-star accounting: stars in a time cell
    # the decision rule of the plan (ft_decide(), ft_overall())
    rule = list(
      h1_s_top_min = 10, h1_frac_c_support = 0.30, h1_frac_c_refute = 0.05,
      h2_harmonic_support = 0.70, h2_edge_max = 0.30, h2_harmonic_refute = 0.30,
      h3_edge_support = 0.50, h3_refute_margin = 0.10,
      h5_s_top_min = 5, h5_frac_c_max = 0.10,
      h6_density_ratio_min = 3,
      p_support = 0.01, p_refute = 0.05,
      overall_explained_min = 0.70
    ),
    # post hoc: do event times follow a line of right ascension? (ft_track_fit() and its report)
    track_gap_deg = 0.15, track_min_n = 5L, track_n_perm = 2000L,
    track_ctrl_n = 100L, track_rng_seed = 1L, # the CTRL stars used for scale and the vestigial set.seed
    track_r2_on_track = 0.9
  ),
  # bars shared by Amendments 3 and 4 and the probe (the same quarter, tenth, alpha and mask bar)
  ft_bars = list(
    alpha_total = 0.05, n_hypotheses = 3L, # alpha is split over the hypotheses of Amendment 3
    excess_support = 0.25, excess_refute = 0.10,
    share_mask = 0.80, # combined share that would justify a cadence mask
    float_tol = 1e-9 # numerical tolerance of comparisons against a bar
  ),
  # Amendment 1 (H7) and its decision rule; the script check_flipped_asteroids.R
  ft_a1 = list(
    top_min = 0.50, ctrl_max = 0.15, shift_max = 0.15, # sb_decide() defaults
    top_refute = 0.25, p_pass = 0.001, p_fail = 0.05,
    fail_share_max = 0.10, # more failed than this share of all (or of TOP) requests: INDETERMINATE (service)
    shift_days = 2, max_requests = 400L, cone_radius_geocentre = 900, # the fallback of the plan
    probe_n = 20L, probe_fail_max = 10L, geocentre_observer = "500", geocentre_match_radius = 600,
    gate_n = 30L, gate_min_agree = 26L, jpl_cap = 250L,
    report_top_objects = 8L, # objects listed in the "most frequent" row
    vpred_margin_mag = 2 # secondary row: matches with V at most this far above the predicted V
  ),
  # Amendment 2: the limit from the physics and the confirmatory windows
  ft_a2 = list(
    skip = 100L, n_top = 100L, n_ctrl = 200L, seed = 24099L,
    shift_days = 2, snr_tail = 500, # the SNR of ISSUES #24 (secondary S)
    top_min = 0.60, ctrl_max = 0.10, shift_max = 0.10, # X, Y and the shift bar of the plan
    skybot_cap = 450L, jpl_cap = 250L, # request caps, retries included
    limit_probs = c(0, 0.1, 0.25, 0.5, 0.75, 0.9, 1), # quantiles of the derived limit
    report_top_objects = 8L
  ),
  # Amendment 3: the three hypotheses on the unexplained half
  ft_a3 = list(
    seed = 24100L, n_null = 1000L,
    spike_share = 0.5, spike_min_points = 3L, cover_min = 0.75, edge_days = 0.7
  ),
  # Amendment 4: H9, poor-orbit asteroids
  ft_a4 = list(
    filter_arcsec = 300, # the looser position-error filter (was PO_FILTER)
    seed = 24101L, n_control = 48L, request_planned = 79L, request_cap = 100L,
    fail_probe_n = 5L, # the first requests all failing stops the run
    max_passes = 50L, # a safety stop of the pass loop
    min_answered = 0.80, min_superset = 0.90,
    # counts the plan states; a different table is a different test (the targets report INDETERMINATE)
    expect_u = 48L, expect_u_t = 31L, expect_u_j = 17L, expect_c_eligible = 83L,
    expect_top_answered = 99L, expect_top_hits = 51L
  ),
  # the Amendment 4 probe (plans/0022-flipped-tail.md, "Amendment 4 probe"): at most 5 requests
  ft_probe = list(
    n_requests_max = 5L,
    filter_tight_arcsec = 5, filter_large_arcsec = 1000,
    radius_wide_arcsec = 1800
  ),
  # the conclusion of #24 (the owner's closing statement, plan 0022): how it is rendered
  ft_conclusion = list(
    cutoff_digits = 3L, # significant digits of the noise cutoff in the text
    explained_bar = 0.5 # asteroids "explain at least half" of the answered top windows: the share the statement tests
  )
))
# Which settings each stage of the flipped-tail project uses (the same idea as CONFIG_STAGES: a
# stage's targets receive ONLY that list, so changing a limit outdates only the stage that uses it).
CONFIG_STAGES_FLIPPED_TAIL <- list(
  files = "ft_files",
  a2_limits = c("ft_service", "ft_a2", "bin_minutes"),
  posthoc = "ft_core",
  a2_windows = c("ft_service", "ft_core", "ft_a1", "ft_a2", "bin_minutes"),
  a3 = c("ft_service", "ft_core", "ft_bars", "ft_a3", SEARCH_KEYS),
  a4 = c("ft_service", "ft_bars", "ft_a4", "bin_minutes"),
  conclusion = c("ft_files", "ft_conclusion")
)
# Settings no target of the flipped-tail project uses: the probe's request parameters (scripts/archive/amendment4_probe.R
# is the only script that requests; no target does).
CONFIG_FLIPPED_TAIL_NOT_IN_TARGETS <- c("ft_probe")

# The pipeline projects scripts/run_pipeline.R can run: targets script, store and
# the name of the config object each reads. The sharded projects share one
# targets script, which picks its config from the project name in ASTRO_PROJECT.
PIPELINE_PROJECTS <- list(
  main = list(script = "_targets.R", store = "_targets", config = "CONFIG"),
  ccd = list(script = "_targets_ccd.R", store = "_targets_ccd", config = "CONFIG_CCD"),
  ccd_full = list(script = "_targets_ccd_full.R", store = "_targets_ccd_full", config = "CONFIG_CCD_FULL"),
  ccd_full_smoke = list(script = "_targets_ccd_full.R", store = "_targets_ccd_full_smoke",
                        config = "CONFIG_CCD_SMOKE"),
  ccd_full_resume = list(script = "_targets_ccd_full.R", store = "_targets_ccd_full_resume",
                         config = "CONFIG_CCD_RESUME"),
  ccd_search = list(script = "_targets_ccd_search.R", store = "_targets_ccd_search",
                    config = "CONFIG_CCD_SEARCH"),
  ccd_search_smoke = list(script = "_targets_ccd_search.R", store = "_targets_ccd_search_smoke",
                          config = "CONFIG_CCD_SEARCH_SMOKE"),
  flipped_tail = list(script = "_targets_flipped_tail.R", store = "_targets_flipped_tail",
                      config = "CONFIG_FLIPPED_TAIL")
)

# The targets of each project whose command makes a network request (MAST/QLP downloads, the TIC and MAST
# services, Gaia TAP, ExoFOP, the article's data record). scripts/run_pipeline.R --offline refuses to run when
# any target that would run (the named ones and their outdated ancestors) is listed here. A project with NO
# entry here is not covered: --offline refuses it (exit 3, could not tell) rather than assume it is offline.
# Keep this list in step with the targets scripts: tests/testthat/test-run-pipeline-cli.R checks that every name
# is a target of its project's script.
PIPELINE_NETWORK_TARGETS <- list(
  main = c(
    "target_list_file",   # downloads the QLP target list
    "fetched",            # one QLP light-curve download per sampled star
    "prereg_ephemeris",   # period and prediction window from a machine-readable source
    "prereg_radius",      # the article's supporting-data record (size check, then the ZIP)
    "other_sectors",      # MAST sector query per control claim
    "other_fetched",      # one QLP light-curve download per planned sector
    "control_fetched",    # one QLP light-curve download per control star
    "control_stellar",    # TIC stellar-parameter request per control star
    "prereg_zip_file",    # plans/0028: ONE download of the pre-registered record's ZIP, kept; B's times and any uncertainty are read from the kept copy
    "followup_tic",       # TIC row of the follow-up star
    "followup_ids",       # Gaia DR3 id (TAP)
    "followup_params",    # Gaia DR3 parameters (TAP)
    "followup_vari",      # Gaia DR3 variability tables (TAP, one request per table)
    "followup_exofop",    # ExoFOP TOI and CTOI tables
    "exofop_help_file",   # plans/0027 request 0: ExoFOP-TESS's help page
    "exofop_functions_file", # plans/0027 request 0b (owner, 2026-11-11): the "ExoFOP Download Functions" page linked from request 0's reply
    "exofop_target_file", # plans/0027 request 1: the target record of the control star
    "exofop_toi_file"     # plans/0027 request 2: the TOI table (only when request 1 settles nothing)
  ),
  ccd = c("target_list_file", "fetched"),
  # reads cached SkyBoT and JPL answers from data/ only (the header of _targets_flipped_tail.R)
  flipped_tail = character()
)
