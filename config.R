# Single home for every pipeline setting. Every other file reads CONFIG.
# Stage 1a = 10 stars; stage 1b = 100 stars (first 100 of the same shuffle).
CONFIG <- list(
  # --- slice ---
  stage = "1b",
  sector = 98L,
  target_list_url = "https://archive.stsci.edu/hlsps/qlp/target_lists/s0098.csv",
  n_stars = 100L,
  seed = 1098L, # fixed; the stage-n sample is the first n of ONE shuffle
  prev_stage_n = 10L, # stage 1a size; this stage's sample must start with it

  # --- workers ---
  n_workers = 8L, # local crew workers (machine has 12 cores)

  # --- download ---
  mast_base = "https://mast.stsci.edu/api/v0.1/Download/file/?uri=mast:HLSP/qlp/",
  download_tries = 3L,
  download_timeout_s = 120,

  # --- reduction / search (grid matches bench/bls_bench.py) ---
  bin_minutes = 10,
  min_binned_points = 200L,
  bls_durations = c(0.03, 0.05, 0.08, 0.12, 0.2), # days
  bls_min_period = 0.5, # days
  bls_max_period = 28, # days (the one value that differs between 1b runs; run 1 used 20)
  bls_frequency_factor = 1.0,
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

  # --- calibration: stage 1b injection-recovery on random searched stars ---
  inj_seed = 2098L,
  inj_n_stars = 10L,
  inj_depths = c(1e-3, 3e-3, 1e-2), # fractional depth
  inj_period_range = c(1, 10), # days, uniform

  # --- noise threshold from flipped light curves ---
  threshold_probs = c(0.5, 0.9, 0.95, 0.99),

  # --- outputs (all gitignored, except the committed plans/run_log.csv) ---
  data_dir = "data",
  run_log_csv = "plans/run_log.csv"
)
