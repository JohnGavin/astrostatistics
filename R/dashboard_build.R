# Run-log rows for one dashboard build: how long `quarto render` took, how big
# the rendered site is, and how long the checks took. Same columns as every other
# stage (R/runlog.R); n_stars does not apply to a dashboard (NA), seconds_sum is
# the elapsed time of the step and bytes_out the size of what it produced.
dashboard_run_log_rows <- function(run, render_seconds, check_seconds,
                                   site_bytes, git_sha, timestamp_utc) {
  mk <- function(step, secs, bout = NA_real_) {
    run_log_row("dashboard", run, step, n_stars = NA_integer_, n_workers = NA_integer_,
                seconds_sum = secs, bytes_out = bout,
                timestamp_utc = timestamp_utc, git_sha = git_sha)
  }
  dplyr::bind_rows(
    mk("dashboard:render", render_seconds),
    mk("dashboard:site", NA_real_, bout = site_bytes),
    mk("dashboard:checks", check_seconds)
  )
}

# Total size in bytes of every file under a directory.
dir_bytes <- function(path) {
  files <- list.files(path, recursive = TRUE, full.names = TRUE, all.files = TRUE)
  sum(file.size(files), na.rm = TRUE)
}
