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

  # --- outputs (all gitignored, except the committed plans/run_log.csv) ---
  data_dir = "data",
  run_log_csv = "plans/run_log.csv",

  # --- hosting on Hugging Face (scripts/stage_hf.R, upload_hf.sh, verify_hf.R) ---
  hf_repo = "JohnGavin/tess-qlp-s0098-prototype", # scripts/upload_hf.sh repeats it; a test keeps them equal
  hf_stage_dir = "data/hf_stage", # gitignored staging directory
  hf_row_group = 98304L, # 48 x 2,048-row DuckDB vectors, as in scripts/storage_1c.R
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
  control = c("control_claims_file", "control_alias_factors", "control_cutoff_metric",
              "control_radius_nsigma", "tic_api_url", "inj_tolerance", "sector",
              "download_tries", "download_timeout_s"),
  prereg = c("prereg_record_url", "prereg_file_key", "prereg_member",
             "download_tries", "download_timeout_s"),
  prereg_radius = c("prereg_radius_record_url", "prereg_radius_zip_key", "prereg_radius_member",
                    "prereg_radius_json_key", "prereg_radius_max_zip_bytes", "data_dir",
                    "download_tries", "download_timeout_s"),
  other_years = c("tic_api_url", "other_years_provenance", "download_tries", "download_timeout_s"),
  followup = c("followup_tic_id", "followup_rank", "tic_api_url", "gaia_tap_url",
               "gaia_adql_dr3_id", "gaia_param_columns", "gaia_adql_params", "gaia_adql_vari",
               "gaia_vari_tables", "exofop_toi_url", "exofop_ctoi_url", "followup_tries",
               "followup_retry_wait_s", "download_tries", "download_timeout_s"),
  output = "data_dir"
)
# Settings no target uses (controller size, labels, the run-log path).
CONFIG_NOT_IN_TARGETS <- c("stage", "n_workers", "run_log_csv", "hf_repo",
                           "hf_stage_dir", "hf_row_group", "hf_star_columns",
                           "read_one_star_target_s", "read_speed_reps",
                           "metrics_db", "metrics_csv", "metrics_seconds",
                           "disk_min_free_gib", "disk_hard_floor_gib",
                           "disk_poll_seconds", "disk_per_star_parents")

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
                          config = "CONFIG_CCD_SEARCH_SMOKE")
)
