# Fetch one QLP FITS file, keep the useful columns, delete the file.
# Every star gets a manifest row; a failure is recorded, never skipped.

# Parse FITS header cards ("KEY     = value / comment") into a named list of
# trimmed character values (quotes stripped).
parse_fits_cards <- function(cards) {
  cards <- cards[nchar(cards) >= 10 & substr(cards, 9, 10) == "= "]
  keys <- trimws(substr(cards, 1, 8))
  vals <- substr(cards, 11, nchar(cards))
  vals <- vapply(vals, function(v) {
    v <- trimws(v)
    if (startsWith(v, "'")) {
      sub("^'((?:[^']|'')*)'.*$", "\\1", v, perl = TRUE)
    } else {
      trimws(sub("/.*$", "", v))
    }
  }, character(1), USE.NAMES = FALSE)
  stats::setNames(as.list(trimws(vals)), keys)
}

# Stellar values from the primary header; NA when a card is absent.
header_stellar <- function(cards) {
  num <- function(key) {
    v <- cards[[key]]
    if (is.null(v) || !grepl("^[-+0-9.eE]+$", v)) NA_real_ else as.numeric(v)
  }
  # QLP writes -1.0 for "unknown" radius/temperature; that is NA, not a value.
  positive <- function(x) if (is.finite(x) && x > 0) x else NA_real_
  list(tessmag = num("TESSMAG"), radius = positive(num("RADIUS")),
       teff = positive(num("TEFF")), camera = positive(num("CAMERA")),
       ccd = positive(num("CCD")))
}

# TRUE where time, flux and flux error are all finite (the rows reduce_cadences
# can keep once QUALITY == 0).
rows_finite <- function(time, flux, flux_err) {
  is.finite(time) & is.finite(flux) & is.finite(flux_err)
}

# QLP names its detrended flux DET_FLUX (error DET_FLUX_ERR) in the sector-98
# files and KSPSAP_FLUX (error KSPSAP_FLUX_ERR) in older sectors (6 and 32 were
# read; both are normalised to a median of 1 and are far less noisy than
# SAP_FLUX). The first pair present is used.
QLP_FLUX_COLUMNS <- list(c("DET_FLUX", "DET_FLUX_ERR"), c("KSPSAP_FLUX", "KSPSAP_FLUX_ERR"))

# The ONE QLP FITS reader (ISSUES #9): the needed columns plus stellar header
# values (including CAMERA, CCD). Rows keep their CADENCENO so a flag can be
# compared across stars. flux_column names the flux column that was read.
read_qlp_fits <- function(path, orbit_gap_days) {
  z <- FITSio::readFITS(path, hdu = 1)
  pair <- Find(function(p) all(p %in% z$colNames), QLP_FLUX_COLUMNS)
  need <- c("TIME", "CADENCENO", "QUALITY")
  absent <- setdiff(need, z$colNames)
  if (is.null(pair) || length(absent) > 0) {
    cli::cli_abort(c("x" = "FITS table lacks the expected columns.",
                     "i" = "Needs {need} and one of the flux pairs {.val {vapply(QLP_FLUX_COLUMNS, paste, character(1), collapse = ' + ')}}."))
  }
  col <- function(nm) as.numeric(z$col[[match(nm, z$colNames)]])
  has_orbit <- "ORBITID" %in% z$colNames
  data <- tibble::tibble(
    time = col("TIME"),
    cadenceno = col("CADENCENO"),
    flux = col(pair[1]),
    flux_err = col(pair[2]),
    quality = col("QUALITY"), # numeric: bit 31 does not fit an R integer
    orbit = if (has_orbit) as.integer(col("ORBITID")) else NA_integer_
  )
  if (!has_orbit) {
    data$orbit <- derive_orbit(data$time, orbit_gap_days)
  }
  con <- file(path, "rb")
  on.exit(close(con), add = TRUE)
  cards <- parse_fits_cards(FITSio::readFITSheader(con))
  list(data = data, stellar = header_stellar(cards),
       orbit_source = if (has_orbit) "ORBITID" else "time_gap", flux_column = pair[1])
}

# Keep rows with QUALITY == 0 and finite time, flux and flux error.
reduce_cadences <- function(data) {
  keep <- data$quality == 0L & rows_finite(data$time, data$flux, data$flux_err)
  data[which(keep), , drop = FALSE]
}

download_with_retry <- function(url, dest, tries, timeout) {
  msg <- NA_character_
  for (i in seq_len(tries)) {
    h <- curl::new_handle(timeout = timeout)
    res <- tryCatch(curl::curl_fetch_disk(url, dest, handle = h),
                    error = function(e) e)
    if (inherits(res, "error")) {
      msg <- conditionMessage(res)
    } else if (res$status_code == 200L) {
      return(list(ok = TRUE, bytes = file.size(dest), message = NA_character_))
    } else {
      msg <- paste("HTTP", res$status_code)
    }
    Sys.sleep(i)
  }
  list(ok = FALSE, bytes = 0, message = msg)
}

manifest_row <- function(tic_id, status, bytes = 0, rows_total = NA_integer_,
                         rows_kept = NA_integer_, seconds = NA_real_,
                         download_seconds = NA_real_, reduce_seconds = NA_real_,
                         stellar = list(tessmag = NA_real_, radius = NA_real_,
                                        teff = NA_real_, camera = NA_real_,
                                        ccd = NA_real_),
                         message = NA_character_) {
  tibble::tibble(
    tic_id = tic_id, status = status, bytes = as.numeric(bytes),
    rows_total = as.integer(rows_total), rows_kept = as.integer(rows_kept),
    seconds = seconds, download_seconds = download_seconds,
    reduce_seconds = reduce_seconds, tessmag = stellar$tessmag,
    radius = stellar$radius, teff = stellar$teff, camera = stellar$camera,
    ccd = stellar$ccd, message = message
  )
}

# Returns list(manifest = 1-row tibble, cadences = tibble or NULL,
# quality_bits = tibble or NULL, quality_cadences = tibble or NULL).
# quality_cadences has one row per file row (kept or not): tic_id, cadenceno,
# orbit, time, quality, finite (1L when all of time, flux, flux error are finite, else 0L).
# manifest$seconds = download + read/reduce; the two parts are also recorded.
# cfg: the fetch settings (sector, mast_base, download_tries, download_timeout_s,
# orbit_gap_days) and nothing else.
fetch_reduce_star <- function(tic_id, cfg, tmp_dir = tempdir()) {
  t0 <- proc.time()[["elapsed"]]
  elapsed <- function() proc.time()[["elapsed"]] - t0
  dest <- tempfile(pattern = sprintf("tic%.0f_", tic_id), tmpdir = tmp_dir,
                   fileext = ".fits")
  on.exit(unlink(dest), add = TRUE)

  dl <- download_with_retry(tic_to_url(tic_id, cfg$sector, cfg$mast_base), dest,
                           cfg$download_tries, cfg$download_timeout_s)
  dl_seconds <- elapsed()
  if (!dl$ok) {
    return(list(
      manifest = manifest_row(tic_id, "download_failed", seconds = dl_seconds,
                              download_seconds = dl_seconds,
                              message = dl$message),
      cadences = NULL, quality_bits = NULL, quality_cadences = NULL
    ))
  }
  parsed <- tryCatch(read_qlp_fits(dest, cfg$orbit_gap_days),
                     error = function(e) e)
  if (inherits(parsed, "error")) {
    return(list(
      manifest = manifest_row(tic_id, "parse_failed", bytes = dl$bytes,
                              seconds = elapsed(), download_seconds = dl_seconds,
                              reduce_seconds = elapsed() - dl_seconds,
                              message = conditionMessage(parsed)),
      cadences = NULL, quality_bits = NULL, quality_cadences = NULL
    ))
  }
  d <- parsed$data
  bits <- quality_accounting(tic_id, d$quality, d$orbit, d$time, d$flux,
                             d$flux_err, parsed$orbit_source)
  flags <- tibble::tibble(
    tic_id = rep(tic_id, nrow(d)), cadenceno = as.integer(d$cadenceno),
    orbit = d$orbit, time = d$time, quality = d$quality,
    # 0/1 integer, never logical: nanoparquet corrupts a 24e6-row logical column (R/tables.R)
    finite = as.integer(rows_finite(d$time, d$flux, d$flux_err))
  )
  kept <- reduce_cadences(d)
  kept <- data.frame(tic_id = rep(tic_id, nrow(kept)), time = kept$time,
                     flux = kept$flux, flux_err = kept$flux_err,
                     quality = as.integer(kept$quality))
  total <- elapsed()
  list(
    manifest = manifest_row(tic_id, "ok", bytes = dl$bytes,
                            rows_total = nrow(d),
                            rows_kept = nrow(kept), seconds = total,
                            download_seconds = dl_seconds,
                            reduce_seconds = total - dl_seconds,
                            stellar = parsed$stellar),
    cadences = tibble::as_tibble(kept),
    quality_bits = bits,
    quality_cadences = flags
  )
}
