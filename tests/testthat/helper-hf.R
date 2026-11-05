# Helpers for the Hugging Face staging, verify and upload tests.

# The forbidden strings are built from pieces so this file does not contain
# them (the repo's private-data scan would flag it).
planted_path <- function() paste0("/Use", "rs/someone/data/x.fits")
planted_user <- function() paste0("john", "gavin")
planted_email <- function() paste0("john", ".b.", "gavin", "@example.org")

# A tiny pipeline output directory: the small tables (HF_SMALL_TABLES) and `cadences`, with the
# same column names as the real ones. `manifest_message` goes in manifest$message
# (a character column that could hold a path).
make_hf_input <- function(dir, manifest_message = NA_character_) {
  dir.create(dir, showWarnings = FALSE, recursive = TRUE)
  ids <- c(1001, 2002, 3003)
  w <- function(df, name) nanoparquet::write_parquet(df, file.path(dir, paste0(name, ".parquet")))
  w(data.frame(tic_id = ids, status = "ok", tessmag = c(10, 11, 12),
               radius = c(1.1, 0.9, NA), teff = c(5700, 5200, NA),
               camera = c(1, 2, 2), ccd = c(3, 1, 4),
               ra = c(84.2, 120.5, 200.1), dec = c(-29.6, 10.2, -45.3),
               search_status = c("ok", "ok", "no_good_rows"),
               n_binned = c(290L, 280L, NA), noise_ppm = c(900, 1500, NA),
               flipped_best_snr = c(4.1, 3.9, NA),
               best_snr = c(5.5, 6.5, NA), n_signals = c(2L, 1L, 0L)), "stars")
  w(data.frame(tic_id = c(1001, 1001, 2002), rank = c(1L, 2L, 1L),
               period = c(3.1, 7.7, 1.5), t0 = c(3990.5, 3991.2, 3989.9),
               duration = c(0.08, 0.12, 0.05), depth = c(0.002, 0.001, 0.003),
               depth_err = c(2e-4, 3e-4, 4e-4), snr = c(5.5, 4.4, 6.5),
               power = c(5.5, 4.4, 6.5), depth_odd = c(0.002, 0.001, 0.003),
               depth_even = c(0.002, 0.001, 0.003), odd_even_sigma = c(0.1, NA, 0.4)),
    "signals")
  w(data.frame(tic_id = c(1001, 1001), rank = 1L, time = c(3990.5, 3993.6),
               depth = 1e-3, n_in = c(5L, 5L), snr = 3), "events")
  w(data.frame(tic_id = ids, status = "ok", bytes = c(100, 200, 300),
               rows_total = c(300L, 300L, 300L), rows_kept = c(300L, 280L, 0L),
               seconds = c(2, 3, 1), download_seconds = c(1, 2, 0.5),
               reduce_seconds = c(1, 1, 0.5), tessmag = c(10, 11, 12),
               radius = c(1.1, 0.9, NA), teff = c(5700, 5200, NA),
               camera = c(1, 2, 2), ccd = c(3, 1, 4),
               message = manifest_message, stringsAsFactors = FALSE), "manifest")
  w(data.frame(kind = c("positive_control", "injection_recovery"),
               tic_id = c(1001, 2002), inj_period = c(3.18, 4.2),
               inj_depth = c(0.01, 0.002), best_period = c(3.18, 9.9),
               best_snr = c(17.4, 3.3), recovered = c(TRUE, FALSE),
               recovered_alias = c(FALSE, FALSE),
               seconds = c(5, 6)), "calibration")
  w(data.frame(metric = c("n_flipped", "flipped_q50"), value = c(2, 5.5)), "threshold")
  w(data.frame(tic_id = 1001, orbit_id = 205L, orbit_source = "ORBITID",
               kind = "rows_total", bit = NA_integer_, n_rows_with = 300L,
               n_rows_only = NA_integer_, bit_meaning = NA_character_,
               meaning_source = NA_character_), "quality_bits")
  # the positive-control tables (R/control.R), one control star 4004
  ctl <- as.data.frame(stats::setNames(rep(list(1), length(CONTROL_COLUMNS)), CONTROL_COLUMNS))
  chr <- c("fetch_status", "search_status", "other_years", "prediction_start", "prediction_end",
           "source_url", "date_read", "verdict", "verdict_reason", "alias_factors",
           "cutoff_metric", "tic_status", "tic_version", "radius_verdict", "radius_reason",
           "n_tests_verdict", "n_tests_reason")
  ctl[chr] <- "x"
  ctl[c("in_random_sample", "above_cutoff")] <- FALSE
  ctl$tic_id <- 4004
  ctl$source_url <- "https://example.org/article"
  w(ctl, "controls")
  w(data.frame(tic_id = 4004, rank = 1L, period = 3.1, t0 = 3990.5, duration = 0.08,
               depth = 4e-4, depth_err = 5e-5, snr = 8, power = 8, depth_odd = 4e-4,
               depth_even = 4e-4, odd_even_sigma = 0.1), "control_signals")
  w(data.frame(tic_id = 4004, rank = 1L, time = c(3990.5, 3993.6), depth = c(4e-4, NA),
               n_in = c(11L, 0L), snr = c(4, NA), edge_distance_days = c(1.2, NA),
               near_edge = FALSE), "control_events")
  w(data.frame(tic_id = 4004, time = 3988.5 + (0:9) / 100, flux = 1, flux_err = 1e-3,
               segment = 1L), "control_cadences")
  t <- 3988.5 + (0:299) * (200 / 86400)
  cad <- data.frame(
    tic_id = rep(c(2002, 1001), each = 300), # deliberately not in id order
    time = rep(t, 2), flux = 1000 + sin(seq_len(600)),
    flux_err = 1, quality = 0L
  )
  w(cad, "cadences")
  invisible(dir)
}

# Stage the tiny input into `out` (row groups of 2,048 = one DuckDB vector).
make_hf_stage <- function(root, ...) {
  input <- file.path(root, "in")
  out <- file.path(root, "stage")
  make_hf_input(input, ...)
  res <- stage_hf(input, out, repo = "owner/name", sector = 98L, bin_minutes = 10,
                  row_group = 2048L)
  list(input = input, out = out, res = res)
}

# Rewrite MANIFEST.csv for whatever is in `dir` now (so a test can change a
# file and still present a manifest whose hashes match).
refresh_manifest <- function(dir) {
  write_hf_manifest(build_hf_manifest(dir), file.path(dir, "MANIFEST.csv"))
}
