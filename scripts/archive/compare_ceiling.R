# Compare two archived runs that differ only in the BLS period ceiling.
# Writes plans/ceiling_comparison.csv (per star) and prints the summary.
# Usage: Rscript --vanilla scripts/archive/compare_ceiling.R <dir run1> <ceil1> <dir run2> <ceil2>
args <- commandArgs(trailingOnly = TRUE)
rd <- function(d, n) as.data.frame(nanoparquet::read_parquet(file.path(d, paste0(n, ".parquet"))))
top_of <- function(d) {
  s <- rd(d, "signals")
  s <- s[s$rank == 1, c("tic_id", "period", "duration", "snr")]
  s
}
c1 <- as.numeric(args[2]); c2 <- as.numeric(args[4])
a <- top_of(args[1]); b <- top_of(args[3])
m <- merge(a, b, by = "tic_id", suffixes = c("_run1", "_run2"))
m$at_ceiling_run1 <- m$period_run1 >= 0.99 * c1
m$at_ceiling_run2 <- m$period_run2 >= 0.99 * c2
m$within5_run1 <- m$period_run1 >= 0.95 * c1
m$within5_run2 <- m$period_run2 >= 0.95 * c2
m$edge_run1 <- abs(m$duration_run1 - 0.2) < 0.005
m$edge_run2 <- abs(m$duration_run2 - 0.2) < 0.005
m$same_period <- abs(m$period_run1 - m$period_run2) / m$period_run1 < 0.01
write.csv(m, "plans/ceiling_comparison.csv", row.names = FALSE)
options(width = 200, digits = 5)
cat("stars in both runs:", nrow(m), "\n")
print(colSums(m[, grep("^(at_|within5|edge|same)", names(m))]))
cat("run1 top at ceiling and run2 top moved off 20 d:\n")
print(m[m$at_ceiling_run1 & !m$same_period,
        c("tic_id", "period_run1", "snr_run1", "period_run2", "snr_run2")],
      row.names = FALSE)
cat("run2 top > 20 d:", sum(m$period_run2 > c1), "\n")
cat("SNR change (run2 - run1) quantiles\n")
print(quantile(m$snr_run2 - m$snr_run1, c(0, .25, .5, .75, 1)))
