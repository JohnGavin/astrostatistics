# Print and save the stage 1c results from the targets store (read-only).
# Usage (project root): Rscript --vanilla scripts/archive/report_1c.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
if (length(this_file) == 1L) setwd(dirname(dirname(dirname(normalizePath(this_file)))))
options(width = 200, digits = 6)
source("R/calibrate.R") # injection_counts()
rd <- targets::tar_read
th <- rd(threshold); thc <- rd(threshold_camera); cs <- rd(camera_summary_tbl)
st <- rd(stars); cal <- rd(calibration); man <- rd(manifest)
cat("== superset_check:", isTRUE(rd(superset_check)), " integrity:", isTRUE(rd(integrity)), "\n")
cat("== manifest status\n"); print(table(man$status))
cat("== search_status\n"); print(table(st$search_status, useNA = "ifany"))
cat("rows total/kept", sum(man$rows_total, na.rm = TRUE), sum(man$rows_kept, na.rm = TRUE), "\n")
cat("== threshold\n"); print(as.data.frame(th), row.names = FALSE)
cat("== threshold by camera\n")
print(as.data.frame(reshape(as.data.frame(thc), idvar = "metric", timevar = "camera",
                            direction = "wide")), row.names = FALSE)
utils::write.csv(thc, "plans/threshold_camera_1c.csv", row.names = FALSE)
cat("== camera summary\n"); print(as.data.frame(cs), row.names = FALSE)
utils::write.csv(cs, "plans/camera_summary_1c.csv", row.names = FALSE)
inj <- cal[cal$kind == "injection_recovery", ]
cat("== injection recovery by depth\n")
print(aggregate(recovered ~ inj_depth, inj, function(x) c(n = length(x), yes = sum(x), frac = mean(x))))
cat("== injection outcomes by depth (recovered_alias = period ambiguous, not recovered)\n")
print(as.data.frame(injection_counts(cal)), row.names = FALSE)
inj$tessmag <- st$tessmag[match(inj$tic_id, st$tic_id)]
ok <- st[st$search_status %in% "ok", ]
br <- stats::quantile(ok$tessmag, c(0, 1/3, 2/3, 1), na.rm = TRUE)
inj$tercile <- cut(inj$tessmag, br, include.lowest = TRUE)
cat("tessmag tercile breaks (searched stars):", format(br), "\n")
tt <- aggregate(recovered ~ inj_depth + tercile, inj, function(x) c(n = length(x), yes = sum(x)))
print(tt)
cat("n stars injected:", length(unique(inj$tic_id)), "\n")
cat("== controls\n"); print(cal[cal$kind %in% c("positive_control", "negative_control"),
  c("kind", "tic_id", "inj_period", "inj_depth", "best_period", "best_snr", "recovered")])
sg <- rd(signals); top <- sg[sg$rank == 1, ]
cat("top duration at 0.2 edge:", sum(abs(top$duration - 0.2) < 0.005), "of", nrow(top), "\n")
cat("top period >= 95% of 28:", sum(top$period >= 0.95 * 28), "\n")
cat("real top SNR median/max", median(st$best_snr, na.rm=TRUE), max(st$best_snr, na.rm=TRUE), "\n")
