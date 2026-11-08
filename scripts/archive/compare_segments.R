# Old (stage 1c, global-median normalisation) vs new (per-segment) results.
# Reads the archived stage-1c tables and the current data/ tables, writes the
# comparison CSVs under plans/. Logic lives in R/segment_compare.R.
# Usage (any working directory):  Rscript --vanilla scripts/archive/compare_segments.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

old_dir <- file.path(CONFIG$data_dir, "runs", "1c_n1000") # stage 1c archive
new_dir <- CONFIG$data_dir
out_dir <- "plans"
rd <- function(dir, name) {
  as.data.frame(nanoparquet::read_parquet(file.path(dir, paste0(name, ".parquet"))))
}
wr <- function(df, name) {
  utils::write.csv(df, file.path(out_dir, paste0("segment_", name, ".csv")),
                   row.names = FALSE, na = "")
}
# The six stars flagged on 2026-10-29; the first is the one predicted to stay.
SIX <- c(32829837, 294094253, 317190875, 358108279, 436639526, 448894790)
KEEP <- SIX[1]

message("PROGRESS: reading tables")
old <- lapply(stats::setNames(nm = c("stars", "signals", "events", "threshold", "calibration")),
              function(n) rd(old_dir, n))
new <- lapply(stats::setNames(nm = c("stars", "signals", "events", "threshold", "calibration")),
              function(n) rd(new_dir, n))
cad <- rd(new_dir, "cadences") # raw cadences, unchanged by this experiment
searched <- new$stars$tic_id[new$stars$search_status == "ok"]
cad <- cad[cad$tic_id %in% searched, c("tic_id", "time", "flux")]

message("PROGRESS: gap evidence and segments")
wr(gap_class_table(cad), "gap_classes")
seg <- segment_table(cad, CONFIG$seg_gap_days, CONFIG$seg_min_points)
wr(segment_count_table(seg), "counts")
wr(segment_drop_table(seg), "drops")
# the same segment table for alternative gap thresholds (sensitivity)
alt <- lapply(c(0.25, 0.5, 1, 2), function(g) {
  s <- segment_table(cad, g, CONFIG$seg_min_points)
  tibble::tibble(
    gap_days = g, n_segments = nrow(s),
    stars_with_4 = sum(table(s$tic_id) == 4L),
    short_segments = sum(!s$kept), short_cadences = sum(s$n_cadences[!s$kept])
  )
})
wr(dplyr::bind_rows(alt), "gap_sensitivity")

message("PROGRESS: threshold, recovery, above-cutoff")
thr <- threshold_compare(old$threshold, new$threshold)
wr(thr, "threshold")
cut_old <- old$threshold$value[old$threshold$metric == "flipped_q99"]
cut_new <- new$threshold$value[new$threshold$metric == "flipped_q99"]
ro <- recovery_by_depth(old$calibration)
rn <- recovery_by_depth(new$calibration)
wr(tibble::tibble(
  inj_depth = ro$inj_depth, n = ro$n,
  old_recovered = ro$n_recovered, new_recovered = rn$n_recovered,
  old_rate = ro$rate, new_rate = rn$rate, change = rn$rate - ro$rate
), "recovery")
wr(above_cutoff_table(old$stars, old$signals, cut_old), "above_old")
wr(above_cutoff_table(new$stars, new$signals, cut_new), "above_new")
cmp <- tic_compare(old$stars, old$signals, new$stars, new$signals,
                   cut_old, cut_new, SIX)
wr(cmp, "six_tics")
pred <- prediction_check(cmp, KEEP)
wr(pred, "prediction")
wr(tibble::tibble(
  quantity = c("stars checked", "predictions held", "old cutoff (flipped q99)",
               "new cutoff (flipped q99)", "stars above cutoff, old",
               "stars above cutoff, new"),
  value = c(nrow(pred), sum(pred$held), cut_old, cut_new,
            sum(old$stars$best_snr > cut_old, na.rm = TRUE),
            sum(new$stars$best_snr > cut_new, na.rm = TRUE))
), "headline")

message("PROGRESS: artefact flags")
flags_for <- function(res, cutoff) {
  a <- above_cutoff_table(res$stars, res$signals, cutoff)
  rows <- lapply(a$tic_id, function(tic) {
    s1 <- res$signals[res$signals$tic_id == tic & res$signals$rank == 1, ]
    ev <- res$events[res$events$tic_id == tic & res$events$rank == 1, ]
    cd <- cad[cad$tic_id == tic, ]
    dplyr::bind_cols(
      tibble::tibble(tic_id = tic, period_d = s1$period, snr = s1$snr),
      artefact_flags(cd, s1, ev, CONFIG$seg_gap_days)
    )
  })
  dplyr::bind_rows(rows)
}
wr(flags_for(old, cut_old), "flags_old")
wr(flags_for(new, cut_new), "flags_new")
message("wrote comparison CSVs under ", out_dir)
