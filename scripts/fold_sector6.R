# Fold the control star's earlier-year light curves at the claimed period
# (plans/0011-positive-control.md, amendment of 2026-11-03; ISSUES.md #9).
# Reads the fetched light curves and the search settings from a targets store
# (READ ONLY: nothing is built or written there), folds Sector 6 and Sector 32
# at the claimed period (and Sector 6 also at the period recovered in
# Sector 32), and writes:
#   plans/fold_sector6.csv  one row per (sector, period folded at)
#   data/inspect/fold_sector6.png  fold and BLS spectrum of each sector at the claim (gitignored; regenerate with this script)
#   plans/run_log.csv       stage fold-sector6, one row per step
# The periods are read (controls/article_claims.csv via read_control_claims(),
# the Sector 32 search), never typed. The expectation and the rules that turn the
# numbers into an outcome are in the plan, written before this was run.
# Usage (any working directory, inside the project's nix shell):
#   Rscript --vanilla scripts/fold_sector6.R <targets store> [run label]
# Exit codes: 0 done; 2 usage; 3 INDETERMINATE (the stored searches could not be
# reproduced, a sector has no data, or the Sector 32 fold does not reproduce the
# depth the search reported, so the fold method cannot be trusted).
args <- commandArgs(trailingOnly = TRUE)
if (!length(args) %in% c(1L, 2L) || !dir.exists(args[1])) {
  message("usage: fold_sector6.R <targets store directory> [run label]")
  quit(status = 2)
}
store <- normalizePath(args[1])
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
run <- if (length(args) == 2L) args[2] else format(Sys.time(), "fold-sector6-%Y%m%dT%H%M%S", tz = "UTC")
if (file.exists(CONFIG$run_log_csv)) {
  old_log <- utils::read.csv(CONFIG$run_log_csv, stringsAsFactors = FALSE, colClasses = c(run = "character"))
  if (any(old_log$stage == FOLD_LOG_STAGE & old_log$run == run)) {
    message("run label already used in the run log: ", run)
    quit(status = 2)
  }
}

rd <- function(name) targets::tar_read_raw(name, store = store)
cfg_search <- rd("cfg_search")
cfg_control <- rd("cfg_control")
plan <- rd("other_plan")
fetched <- rd("other_fetched")
searched <- rd("other_searched_scaled")
years_tbl <- rd("other_years_scaled_tbl")
claims <- read_control_claims(cfg_control$control_claims_file)
if (nrow(claims) != 1L || nrow(plan) < 2L) {
  message("INDETERMINATE: expected one claim and at least two earlier sectors; got ",
          nrow(claims), " and ", nrow(plan))
  quit(status = 3)
}
claimed <- claims$claimed_period_days
tol <- cfg_control$inj_tolerance
ord <- order(plan$year)
plan <- plan[ord, ]
fetched <- fetched[ord]
searched <- searched[ord]
sec_label <- sprintf("Sector %d (%d)", plan$sector, plan$year)

sha <- tryCatch(system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE),
                error = function(e) NA_character_, warning = function(w) NA_character_)
now <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
steps <- list()

# one BLS spectrum per sector, on the light curve the variant searched
prepared <- lapply(seq_len(nrow(plan)), function(i) {
  cfg <- scale_search_cfg(cfg_search, plan$exptime_s[i], plan$ref_exptime_s[i])
  item <- fetched[[i]]
  if (is.null(item$cadences) || nrow(item$cadences) == 0L) {
    message("INDETERMINATE: ", sec_label[i], " has no cadences in the store")
    quit(status = 3)
  }
  b <- prepare_binned(item$cadences, cfg$bin_minutes, cfg$seg_gap_days, cfg$seg_min_points,
                      cfg$seg_edge_trim_days)
  tm <- timed(bls_spectrum(b$time, b$flux, b$err, cfg))
  steps[[length(steps) + 1L]] <<- list(step = paste0("bls_spectrum:", sec_label[i]),
                                       n = nrow(b), seconds = tm$seconds)
  peaks <- spectrum_peaks(tm$value, cfg$bls_top_n, cfg$peak_mask_frac)
  # the spectrum must reproduce the stored search, or it is not that search
  stored <- searched[[i]]$signals
  if (is.null(stored) || !isTRUE(all.equal(stored$period, peaks$period, tolerance = 1e-9))) {
    message("INDETERMINATE: the spectrum of ", sec_label[i], " does not reproduce the stored top ",
            cfg$bls_top_n, " periods")
    quit(status = 3)
  }
  list(b = b, spec = tm$value, peaks = peaks, cfg = cfg)
})
cat("PROGRESS: both spectra reproduce the stored top periods\n")

# the period recovered in the latest claimed year (the stored rank-1 signal)
last <- nrow(plan)
recovered_period <- searched[[last]]$signals$period[1]
ref_depth_ppm <- years_tbl$depth[years_tbl$sector == plan$sector[last]][1] * 1e6

rows <- list()
add <- function(i, period, what) {
  p <- prepared[[i]]
  r <- fold_row(sec_label[i], p$b, p$spec, p$peaks, period, claimed, tol)
  r$folded_at <- what
  rows[[length(rows) + 1L]] <<- r
  list(row = r, b = p$b, spec = p$spec, peaks = p$peaks)
}
fold_claim <- lapply(seq_len(nrow(plan)), function(i) add(i, claimed, "claimed period"))
fold_recov <- add(1L, recovered_period, "period recovered in the latest year")
out <- dplyr::bind_rows(rows)

# sanity: the latest year's fold must give the depth the search reported
latest <- fold_claim[[last]]$row
sane <- is.finite(ref_depth_ppm) && abs(latest$depth_ppm - ref_depth_ppm) / ref_depth_ppm <= 0.2
out$reference_depth_ppm <- ref_depth_ppm
out$sanity_latest_year_ok <- sane
out$outcome <- NA_character_
first <- fold_claim[[1]]$row
out$outcome[1] <- if (sane) fold_outcome(first, ref_depth_ppm) else NA_character_

options(width = 220)
print(as.data.frame(out[, c("label", "folded_at", "period_used", "duration_h", "depth_ppm", "depth_err_ppm",
                            "snr_bls", "fold_depth_ppm", "fold_snr", "n_events_with_data",
                            "n_events_predicted")]), row.names = FALSE, digits = 4)
print(as.data.frame(out[, c("label", "folded_at", "power", "power_third_peak", "power_ratio_third",
                            "power_percentile", "top1_period", "top2_period", "top3_period", "in_top3")]),
      row.names = FALSE, digits = 4)
cat(sprintf("reference depth (the search, %s): %.1f ppm; sanity %s; outcome for %s: %s\n",
            sec_label[last], ref_depth_ppm, if (sane) "OK" else "FAILED", sec_label[1], out$outcome[1]))

csv <- file.path("plans", "fold_sector6.csv")
png <- file.path("data", "inspect", "fold_sector6.png")
dir.create(dirname(png), recursive = TRUE, showWarnings = FALSE)
utils::write.csv(out, csv, row.names = FALSE)
plot_fold_sector(fold_claim, png)
rl <- dplyr::bind_rows(lapply(steps, function(s) {
  run_log_row(FOLD_LOG_STAGE, run, s$step, 1L, 1L, s$seconds, timestamp_utc = now, git_sha = sha)
}))
rl <- dplyr::bind_rows(rl,
  run_log_row(FOLD_LOG_STAGE, run, "write:fold_sector6.csv", 1L, 1L, 0, bytes_out = file.size(csv),
              timestamp_utc = now, git_sha = sha),
  run_log_row(FOLD_LOG_STAGE, run, "write:fold_sector6.png", 1L, 1L, 0, bytes_out = file.size(png),
              timestamp_utc = now, git_sha = sha))
append_run_log(rl, CONFIG$run_log_csv, CONFIG$data_dir)
cat("run log: appended", nrow(rl), "rows for", FOLD_LOG_STAGE, "/", run, "\n")
if (!sane) {
  message("INDETERMINATE: the ", sec_label[last], " fold depth ", round(latest$depth_ppm, 1),
          " ppm is not within 20% of the search's ", round(ref_depth_ppm, 1), " ppm; the Sector 6 numbers are not read")
  quit(status = 3)
}
quit(status = 0)
