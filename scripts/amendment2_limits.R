# Amendment 2 of plans/0022-flipped-tail.md, step 1: the derived brightness limit (R/asteroid_limit.R)
# for the 300 stars of the first diagnosis. Uses star properties only (TESS magnitude, noise, error to
# noise ratio, box duration) from the committed plans/flipped_tail_stars.csv and the committed main
# flipped_q99 of plans/ccd_search_main_threshold.csv. No ephemeris is read and no hit is looked at.
# Writes plans/flipped_tail_a2_limits.csv and appends a row to plans/run_log.csv.
#
# Usage: Rscript --vanilla scripts/amendment2_limits.R
t_start <- proc.time()[["elapsed"]]
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

stars <- utils::read.csv("plans/flipped_tail_stars.csv", stringsAsFactors = FALSE)
stars <- stars[stars$read_ok %in% TRUE & stars$reproduced %in% TRUE & is.finite(stars$flip_duration), ]
thr <- utils::read.csv("plans/ccd_search_main_threshold.csv", stringsAsFactors = FALSE)
ccd <- utils::read.csv("plans/ccd_search_threshold.csv", stringsAsFactors = FALSE)
s_main <- thr$value[thr$metric == "flipped_q99"]
s_ccd <- ccd$value[ccd$metric == "flipped_q99"]
sigma <- stars$err_ratio * stars$noise_ppm * 1e-6 # median binned error of the star: what the search divides by
n_box <- stars$flip_duration / (CONFIG_CCD_SEARCH$bin_minutes / 1440)

probs <- c(0, 0.1, 0.25, 0.5, 0.75, 0.9, 1)
one <- function(label, snr, cohort) {
  i <- if (cohort == "all") rep(TRUE, nrow(stars)) else stars$cohort == cohort
  v <- ab_limit_vmag(stars$tessmag[i], sigma[i], n_box[i], snr)
  tibble::tibble(snr_label = label, snr = snr, cohort = cohort, n_stars = sum(i),
                 q0 = unname(stats::quantile(v, probs[1])), q10 = unname(stats::quantile(v, probs[2])),
                 q25 = unname(stats::quantile(v, probs[3])), median = unname(stats::quantile(v, probs[4])),
                 q75 = unname(stats::quantile(v, probs[5])), q90 = unname(stats::quantile(v, probs[6])),
                 q100 = unname(stats::quantile(v, probs[7])), n_at_cap = sum(v >= AB_VMAG_CAP))
}
out <- dplyr::bind_rows(lapply(c("all", "TOP", "CTRL"), function(co) {
  dplyr::bind_rows(one("main flipped_q99 (used in the rule)", s_main, co),
                   one("CCD flipped_q99 (secondary)", s_ccd, co),
                   one("500 (the tail of ISSUES #24; secondary)", 500, co))
}))
out$v_minus_t <- AB_V_MINUS_T
out$bin_minutes <- CONFIG_CCD_SEARCH$bin_minutes
out$n_in_basis <- "points in the star's own box (the faintest limit an object can have)"
utils::write.csv(out, "plans/flipped_tail_a2_limits.csv", row.names = FALSE)
print(as.data.frame(out[, c("snr_label", "cohort", "n_stars", "q0", "q25", "median", "q75", "q100", "n_at_cap")]))

secs <- proc.time()[["elapsed"]] - t_start
append_run_log(run_log_row("flipped-a2", "a2-limits", "limits", nrow(stars), 1L, secs,
                           bytes_in = file.size("plans/flipped_tail_stars.csv"),
                           bytes_out = file.size("plans/flipped_tail_a2_limits.csv"),
                           timestamp_utc = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
                           git_sha = substr(system2("git", c("rev-parse", "HEAD"), stdout = TRUE), 1, 12)),
               CONFIG$run_log_csv, CONFIG$data_dir)
