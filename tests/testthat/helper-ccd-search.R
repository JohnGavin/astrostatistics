# Fixtures for the whole-detector search tests (plans/0021-ccd-search.md): a folder laid out
# like the hosted detector dataset (cadences/shard-NNNNN.parquet, shards.parquet,
# star_index.parquet), built from fake light curves. No network. Parquet files are gitignored,
# so the fixture is built in a temporary folder each time.

# Cadences of one fake star: `n` rows, 200 s apart from `t_start`.
fixture_star <- function(tic, n = 400L, t_start = 3000, flux = NULL, err = 0.5) {
  data.frame(tic_id = rep(as.integer(tic), n), time = t_start + (seq_len(n) - 1L) * (200 / 86400),
             flux = if (is.null(flux)) 100 + sin(seq_len(n) / 10 + tic) else flux,
             flux_err = rep(err, n), quality = rep(0L, n))
}

# A hosted-layout folder with the given shards: `stars` is a list (one element per shard) of
# lists of per-star cadence data frames. Returns list(base, shards, index).
make_ccd_search_fixture <- function(stars_by_shard, dir = withr::local_tempdir(.local_envir = parent.frame())) {
  dir.create(file.path(dir, "cadences"), recursive = TRUE)
  shards <- list()
  index <- list()
  for (k in seq_along(stars_by_shard)) {
    stars <- stars_by_shard[[k]]
    cad <- if (length(stars) == 0L) NULL else do.call(rbind, stars)
    f <- file.path(dir, shard_file_path("cadences", k))
    if (!is.null(cad)) nanoparquet::write_parquet(cad, f)
    tics <- vapply(stars, function(s) as.numeric(s$tic_id[1]), numeric(1))
    shards[[k]] <- data.frame(
      shard = as.integer(k), tic_min = if (length(tics)) min(tics) else NA_real_,
      tic_max = if (length(tics)) max(tics) else NA_real_,
      n_stars = as.integer(length(tics) + 1L), n_usable = as.integer(length(tics)),
      n_rows = if (is.null(cad)) 0 else as.numeric(nrow(cad)),
      bytes_cadences = if (is.null(cad)) NA_real_ else as.numeric(file.size(f)),
      sha256_cadences = if (is.null(cad)) NA_character_ else file_sha256(f),
      stringsAsFactors = FALSE)
    index[[k]] <- data.frame(tic_id = c(tics, -k), shard = as.integer(k),
                             cad_rows = c(vapply(stars, nrow, integer(1)), NA_integer_))
  }
  list(base = dir, shards = do.call(rbind, shards), index = do.call(rbind, index))
}

fixture_cfg_source <- function(base) {
  list(base = base, source_tries = 3L, source_wait_s = 0, source_timeout_s = 10)
}

# A search function that returns what search_one() returns, without BLS: deterministic from
# the star's id and rows.
fake_search_fn <- function(item, cfg) {
  tic <- item$manifest$tic_id
  n <- nrow(item$cadences)
  list(
    summary = tibble::tibble(tic_id = tic, search_status = "ok", n_binned = n, noise_ppm = 100 + tic %% 7,
                             bin_seconds = 0.01, bls_seconds = 0.02, flipped_best_snr = tic %% 11 + 1,
                             flipped_best_period = 1.5, flipped_seconds = 0.01),
    signals = tibble::tibble(tic_id = tic, rank = 1:3, period = c(2, 3, 4) + tic %% 3, t0 = c(10, 11, 12),
                             duration = 0.05, depth = c(1e-3, 2e-3, 1e-3), snr = c(5, 9, 7) + tic %% 5),
    events = NULL
  )
}
