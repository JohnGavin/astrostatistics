# Compare two archived runs that differ only in the BLS duration grid.
# Writes plans/duration_comparison.csv (long: section, metric, run A, run B)
# and prints it.
# Usage (working directory = project root):
#   Rscript --vanilla scripts/archive/compare_durations.R <dir A> <max duration A> <dir B> <max duration B>
args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 4) {
  stop("usage: compare_durations.R <dir A> <max duration A> <dir B> <max duration B>")
}
rd <- function(d, n) as.data.frame(nanoparquet::read_parquet(
  file.path(d, paste0(n, ".parquet"))))
dir_a <- args[1]; dir_b <- args[3]
max_a <- as.numeric(args[2]); max_b <- as.numeric(args[4])
tol <- 0.005 # astropy returns 0.2 as 0.201; edge test allows 0.005 d

top <- function(d) {
  s <- rd(d, "signals")
  s[s$rank == 1, c("tic_id", "period", "duration", "snr")]
}
a <- top(dir_a); b <- top(dir_b)
m <- merge(a, b, by = "tic_id", suffixes = c("_a", "_b"))

rows <- list()
add <- function(section, metric, va, vb) {
  rows[[length(rows) + 1L]] <<- data.frame(
    section = section, metric = metric,
    run_a = as.character(va), run_b = as.character(vb))
}

add("top_signal", "stars_in_both", nrow(m), nrow(m))
add("top_signal", "top_duration_at_run_max_edge",
    sum(abs(m$duration_a - max_a) < tol), sum(abs(m$duration_b - max_b) < tol))
add("top_signal", "top_duration_at_0.2_d",
    sum(abs(m$duration_a - 0.2) < tol), sum(abs(m$duration_b - 0.2) < tol))
add("top_signal", "top_duration_above_0.2_d",
    sum(m$duration_a > 0.2 + tol), sum(m$duration_b > 0.2 + tol))
add("top_signal", "top_duration_median_d",
    round(stats::median(m$duration_a), 4), round(stats::median(m$duration_b), 4))
# pairwise: one number about the pair of runs, shown under run_b
add("top_signal", "top_period_unchanged_within_1pct (pairwise)", "-",
    sum(abs(m$period_a - m$period_b) / m$period_a < 0.01))
add("top_signal", "top_period_changed_by_1pct_or_more (pairwise)", "-",
    sum(abs(m$period_a - m$period_b) / m$period_a >= 0.01))
add("top_signal", "top_snr_median",
    round(stats::median(m$snr_a), 3), round(stats::median(m$snr_b), 3))
add("top_signal", "top_snr_max", round(max(m$snr_a), 3), round(max(m$snr_b), 3))
add("top_signal", "top_snr_run_b_minus_a_median (pairwise)", "-",
    round(stats::median(m$snr_b - m$snr_a), 3))
durs <- sort(unique(round(c(a$duration, b$duration), 2)))
for (d in durs) {
  add("top_duration_counts", sprintf("top_duration_near_%.2f_d", d),
      sum(abs(m$duration_a - d) < tol), sum(abs(m$duration_b - d) < tol))
}

th_a <- rd(dir_a, "threshold"); th_b <- rd(dir_b, "threshold")
for (k in th_a$metric) {
  add("noise_threshold", k, round(th_a$value[th_a$metric == k], 4),
      round(th_b$value[th_b$metric == k], 4))
}

ca <- rd(dir_a, "calibration"); cb <- rd(dir_b, "calibration")
inj <- function(cal) cal[cal$kind == "injection_recovery", ]
ia <- inj(ca); ib <- inj(cb)
for (dp in sort(unique(ia$inj_depth))) {
  add("injection_recovery", sprintf("recovered_of_n_depth_%g", dp),
      sprintf("%d of %d", sum(ia$recovered[ia$inj_depth == dp]), sum(ia$inj_depth == dp)),
      sprintf("%d of %d", sum(ib$recovered[ib$inj_depth == dp]), sum(ib$inj_depth == dp)))
}
for (k in c("positive_control", "negative_control")) {
  ra <- ca[ca$kind == k, ]; rb <- cb[cb$kind == k, ]
  add("controls", paste0(k, "_best_period"), round(ra$best_period, 4), round(rb$best_period, 4))
  add("controls", paste0(k, "_best_snr"), round(ra$best_snr, 3), round(rb$best_snr, 3))
  add("controls", paste0(k, "_recovered"), ra$recovered, rb$recovered)
}

out <- do.call(rbind, rows)
utils::write.csv(out, "plans/duration_comparison.csv", row.names = FALSE)
options(width = 200)
print(out, row.names = FALSE)
