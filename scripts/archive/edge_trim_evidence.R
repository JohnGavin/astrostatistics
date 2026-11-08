# Evidence for the segment-edge trim margin (plans/0010-segment-edge-trim.md),
# computed from the stage 1c-seg outputs (archived in data/runs/1c-seg_n1000)
# BEFORE the trim is run. Writes plans/edge_trim_{events,signals,cover,loss}.csv.
# Logic lives in R/segment_compare.R (tested in tests/testthat/test-edge-trim.R).
# Usage (any working directory):  Rscript --vanilla scripts/archive/edge_trim_evidence.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

seg_dir <- file.path(CONFIG$data_dir, "runs", "1c-seg_n1000")
rd <- function(name) {
  as.data.frame(nanoparquet::read_parquet(file.path(seg_dir, paste0(name, ".parquet"))))
}
wr <- function(df, name) {
  utils::write.csv(df, file.path("plans", paste0("edge_trim_", name, ".csv")),
                   row.names = FALSE, na = "")
}
MARGINS <- c(0.05, 0.1, 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.5)

message("PROGRESS: reading 1c-seg tables")
stars <- rd("stars")
signals <- rd("signals")
events <- rd("events")
threshold <- rd("threshold")
cutoff <- threshold$value[threshold$metric == "flipped_q99"]
# "near the cutoff": above the flipped 95th percentile (a data-defined floor)
near <- threshold$value[threshold$metric == "flipped_q95"]
tics <- stars$tic_id[!is.na(stars$best_snr) & stars$best_snr > near]

cad <- rd("cadences")
searched <- stars$tic_id[stars$search_status == "ok"]
cad <- cad[cad$tic_id %in% searched, c("tic_id", "time", "flux", "flux_err")]
cad <- cad[order(cad$tic_id, cad$time), ]

message("PROGRESS: event distances for ", length(tics), " stars")
ev <- edge_event_table(cad, stars, signals, events, tics, cutoff,
                       CONFIG$seg_gap_days, CONFIG$seg_min_points,
                       trim_days = 0) # the 1c-seg light curves, untrimmed
wr(ev, "events")
sig <- edge_signal_table(ev)
wr(sig, "signals")
cover <- margin_cover_table(sig, MARGINS)
cover_above <- margin_cover_table(sig[sig$above_cutoff, ], MARGINS)
names(cover_above)[-1] <- paste0("above_", names(cover_above)[-1])
wr(dplyr::left_join(cover, cover_above, by = "margin_d"), "cover")

message("PROGRESS: cadences lost per margin")
wr(trim_loss_table(cad, CONFIG$seg_gap_days, CONFIG$seg_min_points, MARGINS),
   "loss")
wr(tibble::tibble(
  quantity = c("cutoff (flipped q99)", "near-cutoff floor (flipped q95)",
               "stars above the floor", "stars above the cutoff"),
  value = c(cutoff, near, length(tics), sum(sig$above_cutoff))
), "basis")
message("wrote plans/edge_trim_*.csv")
