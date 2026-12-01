# The drift table written to plans/forecast_drift.csv: the `drift` of each forecast_freeze() result in `statuses` (the
# original frozen file and the amended one), stacked, with `frozen_file` (the file's name) as the first column so a row says
# which frozen file it was compared with. Zero rows = no drift against any of them (GitHub #42). Kept out of R/forecast.R,
# which is protected.
forecast_drift_table <- function(statuses) {
  parts <- lapply(statuses, function(s) {
    d <- s$drift
    tibble::tibble(frozen_file = rep(basename(s$files[1]), nrow(d)), d)
  })
  out <- dplyr::bind_rows(parts)
  if (nrow(out) == 0L) {
    return(tibble::tibble(frozen_file = character(), key = character(), column = character(), frozen = numeric(),
                          recomputed = numeric(), note = character()))
  }
  out
}
