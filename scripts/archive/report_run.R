# Print the measured summary of one archived run (read-only).
# Usage: Rscript --vanilla scripts/archive/report_run.R <archive dir> <period ceiling d>
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
source(file.path(dirname(dirname(dirname(normalizePath(this_file)))), "R", "calibrate.R")) # injection_counts()
args <- commandArgs(trailingOnly = TRUE)
dir <- args[1]
ceiling_d <- as.numeric(args[2])
rd <- function(n) as.data.frame(nanoparquet::read_parquet(file.path(dir, paste0(n, ".parquet"))))
options(width = 200, digits = 5)
man <- rd("manifest"); sg <- rd("signals"); st <- rd("stars")
cal <- rd("calibration"); th <- rd("threshold"); qb <- rd("quality_bits")

cat("== manifest status\n"); print(table(man$status))
cat("rows_total", sum(man$rows_total, na.rm = TRUE), "rows_kept",
    sum(man$rows_kept, na.rm = TRUE), "\n")
cat("bytes", sum(man$bytes), "mean download_s", mean(man$download_seconds),
    "mean reduce_s", mean(man$reduce_seconds, na.rm = TRUE), "\n")
cat("== search_status\n"); print(table(st$search_status, useNA = "ifany"))

cat("== quality bits (all orbits), by rows dropped\n")
b <- qb[qb$kind == "bit", ]
agg <- aggregate(cbind(n_rows_with, n_rows_only) ~ bit, data = b, FUN = sum)
agg$n_stars <- sapply(agg$bit, function(x) length(unique(b$tic_id[b$bit == x])))
agg$value <- 2^agg$bit
print(agg[order(-agg$n_rows_with), ], row.names = FALSE)
cat("== quality row identity\n")
k <- aggregate(n_rows_with ~ kind, data = qb[qb$kind != "bit", ], FUN = sum)
print(k, row.names = FALSE)
cat("== by orbit: flagged_any / rows_total\n")
o <- qb[qb$kind %in% c("rows_total", "flagged_any"), ]
ot <- aggregate(n_rows_with ~ orbit_id + kind, data = o, FUN = sum)
print(reshape(ot, idvar = "orbit_id", timevar = "kind", direction = "wide"),
      row.names = FALSE)
cat("orbit_source:", paste(unique(qb$orbit_source), collapse = ","), "\n")

cat("== threshold\n"); print(th, row.names = FALSE)

cat("== injection recovery by depth\n")
inj <- cal[cal$kind == "injection_recovery", ]
print(aggregate(recovered ~ inj_depth, data = inj,
                FUN = function(x) c(n = length(x), yes = sum(x))))
# aliases (period at half or twice the injected one) are never counted as recovered
cat("== injection outcomes by depth (recovered_alias = period ambiguous, not recovered)\n")
print(as.data.frame(injection_counts(cal)), row.names = FALSE)
cat("controls\n"); print(cal[cal$kind %in% c("positive_control", "negative_control"),
                            c("kind", "tic_id", "inj_period", "inj_depth",
                              "best_period", "best_snr", "recovered")])

cat("== ceiling", ceiling_d, "\n")
top <- sg[sg$rank == 1, ]
cat("n top signals", nrow(top), "\n")
cat("top period within 5% of ceiling:", sum(top$period >= 0.95 * ceiling_d), "\n")
cat("top period >= 99% of ceiling:", sum(top$period >= 0.99 * ceiling_d), "\n")
cat("top duration at 0.2 d edge:", sum(abs(top$duration - 0.2) < 0.005), "\n")
cat("top period quantiles\n"); print(quantile(top$period, c(0, .25, .5, .75, 1)))
