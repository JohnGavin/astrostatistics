# Quality-flag accounting (stage 1b, owner decision 5): the QUALITY == 0 mask
# is NOT changed; this only counts what it drops, per star x orbit x bit.
# Bit meanings are not guessed: the QLP FITS header carries none, so the
# meaning column stays NA.

# TRUE where bit `bit` (value 2^bit) is set. Arithmetic on doubles, exact up
# to 2^53, so bit 31 (value 2^31 > .Machine$integer.max) decodes correctly.
quality_bit_set <- function(q, bit) {
  floor(q / 2^bit) %% 2 == 1
}

# A usable QUALITY value is a finite non-negative whole number below 2^32.
quality_valid <- function(q) {
  is.finite(q) & q >= 0 & q == floor(q) & q < 2^32
}

# Orbit label from time gaps: a new orbit starts after a gap larger than
# `gap` days. Used only when the file has no ORBITID column. NA time -> NA.
derive_orbit <- function(time, gap = CONFIG$orbit_gap_days) {
  out <- rep(NA_integer_, length(time))
  ok <- which(is.finite(time))
  if (length(ok) == 0) {
    return(out)
  }
  ord <- ok[order(time[ok])]
  out[ord] <- as.integer(cumsum(c(TRUE, diff(time[ord]) > gap)))
  out
}

# Long table, one row per star x orbit x kind (x bit when kind == "bit").
#   rows_total          rows in the orbit
#   bit                 rows with that bit set (n_rows_with) and rows where it
#                       is the only bit set (n_rows_only)
#   flagged_any         valid QUALITY != 0
#   nonfinite_dropped   QUALITY == 0 but time, flux or flux error not finite
#                       (dropped by the finite filter alone)
#   quality_invalid     QUALITY NA, negative, fractional or >= 2^32 (not decoded)
#   rows_kept           QUALITY == 0 and everything finite
# Identity: rows_total = rows_kept + flagged_any + nonfinite_dropped +
# quality_invalid, within each orbit.
quality_accounting <- function(tic_id, quality, orbit, time, flux, flux_err,
                               orbit_source = "ORBITID") {
  finite <- is.finite(time) & is.finite(flux) & is.finite(flux_err)
  valid <- quality_valid(quality)
  rows <- list()
  add <- function(orb, kind, n_with, n_only = NA_integer_, bit = NA_integer_) {
    rows[[length(rows) + 1L]] <<- tibble::tibble(
      tic_id = tic_id, orbit_id = orb, orbit_source = orbit_source,
      kind = kind, bit = bit, n_rows_with = as.integer(n_with),
      n_rows_only = as.integer(n_only),
      bit_meaning = NA_character_, meaning_source = NA_character_
    )
  }
  for (orb in unique(orbit)) {
    sel <- if (is.na(orb)) is.na(orbit) else (!is.na(orbit) & orbit == orb)
    q <- quality[sel]
    v <- valid[sel]
    fin <- finite[sel]
    add(orb, "rows_total", sum(sel))
    add(orb, "flagged_any", sum(v & q != 0))
    add(orb, "nonfinite_dropped", sum(v & q == 0 & !fin))
    add(orb, "quality_invalid", sum(!v))
    add(orb, "rows_kept", sum(v & q == 0 & fin))
    for (b in 0:31) {
      has <- v & quality_bit_set(q, b)
      if (any(has)) {
        add(orb, "bit", sum(has), sum(has & q == 2^b), bit = b)
      }
    }
  }
  dplyr::bind_rows(rows)
}
