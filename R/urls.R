# Build the MAST download URL of a QLP light curve from a TIC id.
# TIC id is zero-padded to 16 digits and split into four 4-digit groups,
# e.g. 589323 -> 0000/0000/0058/9323.

tic_pad <- function(tic_id) {
  sprintf("%016.0f", tic_id)
}

tic_to_url <- function(tic_id, sector = CONFIG$sector, base = CONFIG$mast_base) {
  if (!is.numeric(tic_id) || anyNA(tic_id) || any(tic_id < 1)) {
    cli::cli_abort(c("x" = "{.arg tic_id} must be positive numbers, no NA."))
  }
  pad <- tic_pad(tic_id)
  sec <- sprintf("s%04d", as.integer(sector))
  groups <- paste(
    substr(pad, 1, 4), substr(pad, 5, 8),
    substr(pad, 9, 12), substr(pad, 13, 16),
    sep = "/"
  )
  file <- sprintf("hlsp_qlp_tess_ffi_%s-%s_tess_v01_llc.fits", sec, pad)
  paste0(base, sec, "/", groups, "/", file)
}
