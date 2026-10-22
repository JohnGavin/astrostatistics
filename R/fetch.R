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
       teff = positive(num("TEFF")))
}

# Read the four needed columns plus stellar header values.
read_qlp_fits <- function(path) {
  z <- FITSio::readFITS(path, hdu = 1)
  need <- c("TIME", "DET_FLUX", "DET_FLUX_ERR", "QUALITY")
  absent <- setdiff(need, z$colNames)
  if (length(absent) > 0) {
    cli::cli_abort("FITS table lacks column{?s}: {absent}.")
  }
  col <- function(nm) as.numeric(z$col[[match(nm, z$colNames)]])
  data <- tibble::tibble(
    time = col("TIME"),
    flux = col("DET_FLUX"),
    flux_err = col("DET_FLUX_ERR"),
    quality = as.integer(col("QUALITY"))
  )
  con <- file(path, "rb")
  on.exit(close(con), add = TRUE)
  cards <- parse_fits_cards(FITSio::readFITSheader(con))
  list(data = data, stellar = header_stellar(cards))
}

# Keep rows with QUALITY == 0 and finite time, flux and flux error.
reduce_cadences <- function(data) {
  keep <- data$quality == 0L & is.finite(data$time) &
    is.finite(data$flux) & is.finite(data$flux_err)
  data[which(keep), , drop = FALSE]
}

download_with_retry <- function(url, dest,
                                tries = CONFIG$download_tries,
                                timeout = CONFIG$download_timeout_s) {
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
                         stellar = list(tessmag = NA_real_, radius = NA_real_,
                                        teff = NA_real_),
                         message = NA_character_) {
  tibble::tibble(
    tic_id = tic_id, status = status, bytes = as.numeric(bytes),
    rows_total = as.integer(rows_total), rows_kept = as.integer(rows_kept),
    seconds = seconds, tessmag = stellar$tessmag, radius = stellar$radius,
    teff = stellar$teff, message = message
  )
}

# Returns list(manifest = 1-row tibble, cadences = tibble or NULL).
fetch_reduce_star <- function(tic_id, tmp_dir = tempdir()) {
  t0 <- proc.time()[["elapsed"]]
  elapsed <- function() proc.time()[["elapsed"]] - t0
  dest <- tempfile(pattern = sprintf("tic%.0f_", tic_id), tmpdir = tmp_dir,
                   fileext = ".fits")
  on.exit(unlink(dest), add = TRUE)

  dl <- download_with_retry(tic_to_url(tic_id), dest)
  if (!dl$ok) {
    return(list(
      manifest = manifest_row(tic_id, "download_failed", seconds = elapsed(),
                              message = dl$message),
      cadences = NULL
    ))
  }
  parsed <- tryCatch(read_qlp_fits(dest), error = function(e) e)
  if (inherits(parsed, "error")) {
    return(list(
      manifest = manifest_row(tic_id, "parse_failed", bytes = dl$bytes,
                              seconds = elapsed(),
                              message = conditionMessage(parsed)),
      cadences = NULL
    ))
  }
  kept <- reduce_cadences(parsed$data)
  kept <- cbind(tic_id = rep(tic_id, nrow(kept)), kept)
  list(
    manifest = manifest_row(tic_id, "ok", bytes = dl$bytes,
                            rows_total = nrow(parsed$data),
                            rows_kept = nrow(kept), seconds = elapsed(),
                            stellar = parsed$stellar),
    cadences = tibble::as_tibble(kept)
  )
}
