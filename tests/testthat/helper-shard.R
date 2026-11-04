# Fakes for the shard tests (plans/0020-shard-stream.md): no network.
# A fake fetch function: deterministic light curves. A tic_id divisible by 7 fails its
# download, one divisible by 5 has a file but no usable row.
fake_fetch <- function(counter = NULL) {
  function(tic) {
    if (!is.null(counter)) counter$n <- counter$n + 1L
    if (tic %% 7 == 0) {
      return(list(manifest = manifest_row(tic, "download_failed", seconds = 0.1, download_seconds = 0.1,
                                          message = "HTTP 404"),
                  cadences = NULL, quality_bits = NULL, quality_cadences = NULL))
    }
    n <- if (tic %% 5 == 0) 0L else 300L + as.integer(tic %% 50)
    cad <- data.frame(tic_id = rep(tic, n), time = 3000 + seq_len(n) * 0.0023,
                      flux = 100 + sin(seq_len(n) / 10 + tic), flux_err = rep(0.5, n),
                      quality = rep(0L, n))
    bits <- tibble::tibble(tic_id = tic, orbit_id = 1L, orbit_source = "ORBITID", kind = "rows_total",
                           bit = NA_integer_, n_rows_with = n, n_rows_only = NA_integer_,
                           bit_meaning = NA_character_, meaning_source = NA_character_)
    list(manifest = manifest_row(tic, "ok", bytes = 1000, rows_total = n + 3L, rows_kept = n,
                                 seconds = 1, download_seconds = 0.6, reduce_seconds = 0.4,
                                 stellar = list(tessmag = 12, radius = 1, teff = 5000, camera = 1, ccd = 3)),
         cadences = tibble::as_tibble(cad), quality_bits = bits, quality_cadences = NULL)
  }
}

fake_positions <- function(ids) data.frame(tic_id = ids, ra = 10 + ids / 1e6, dec = -20)
fake_ids <- function() c(1001:1040, 1100:1120) # 61 stars
