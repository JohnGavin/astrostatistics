# Helpers for the Hugging Face staging, verify and upload tests.

# The forbidden strings are built from pieces so this file does not contain
# them (the repo's private-data scan would flag it).
planted_path <- function() paste0("/Use", "rs/someone/data/x.fits")
planted_user <- function() paste0("john", "gavin")
planted_email <- function() paste0("john", ".b.", "gavin", "@example.org")

# A tiny pipeline output directory: the 7 small tables and `cadences`, with the
# same column names as the real ones. `manifest_message` goes in manifest$message
# (a character column that could hold a path).
make_hf_input <- function(dir, manifest_message = NA_character_) {
  dir.create(dir, showWarnings = FALSE, recursive = TRUE)
  ids <- c(1001, 2002, 3003)
  w <- function(df, name) nanoparquet::write_parquet(df, file.path(dir, paste0(name, ".parquet")))
  w(data.frame(tic_id = ids, status = "ok", tessmag = c(10, 11, 12),
               search_status = c("ok", "ok", "no_good_rows"),
               best_snr = c(5.5, 6.5, NA), n_signals = c(2L, 1L, 0L)), "stars")
  w(data.frame(tic_id = c(1001, 1001, 2002), rank = c(1L, 2L, 1L),
               period = c(3.1, 7.7, 1.5), snr = c(5.5, 4.4, 6.5)), "signals")
  w(data.frame(tic_id = c(1001, 1001), rank = 1L, time = c(3990.5, 3993.6),
               depth = 1e-3, snr = 3), "events")
  w(data.frame(tic_id = ids, status = "ok", bytes = c(100, 200, 300),
               rows_total = c(300L, 300L, 300L), rows_kept = c(300L, 280L, 0L),
               message = manifest_message, stringsAsFactors = FALSE), "manifest")
  w(data.frame(kind = c("positive_control", "injection_recovery"),
               tic_id = c(1001, 2002), best_snr = c(17.4, 3.3),
               recovered = c(TRUE, FALSE)), "calibration")
  w(data.frame(metric = c("n_flipped", "flipped_q50"), value = c(2, 5.5)), "threshold")
  w(data.frame(tic_id = 1001, orbit_id = 205L, orbit_source = "ORBITID",
               kind = "rows_total", bit = NA_integer_, n_rows_with = 300L,
               n_rows_only = NA_integer_, bit_meaning = NA_character_,
               meaning_source = NA_character_), "quality_bits")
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
