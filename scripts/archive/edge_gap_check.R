# Issue #13: why is the distance to a segment edge negative for some events?
# For the two stars named in the issue (TIC 140899863 and 201370911), lists
# every rank-1 event with data: its centre time, the kept-segment boundaries on
# either side after the trim, n_in (binned points inside the BLS box), whether
# the centre is in a gap, and the SIGNED distance to the nearest kept edge.
# Run on the untrimmed stage 1c-seg tables and on the current (trimmed) tables.
# Writes plans/edge_gap_events.csv (every event of the two stars) and
# plans/edge_gap_summary.csv (one row per run and star).
# Logic lives in R/segment_compare.R (tested in tests/testthat/test-edge-trim.R).
# Usage (any working directory):  Rscript --vanilla scripts/archive/edge_gap_check.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

TICS <- c(140899863, 201370911)
rd <- function(dir, name) {
  as.data.frame(nanoparquet::read_parquet(file.path(dir, paste0(name, ".parquet"))))
}
runs <- list(
  list(label = "1c-seg untrimmed", dir = file.path(CONFIG$data_dir, "runs", "1c-seg_n1000"),
       trim = 0),
  list(label = paste0("current, trim ", CONFIG$seg_edge_trim_days, " d"),
       dir = CONFIG$data_dir, trim = CONFIG$seg_edge_trim_days)
)

message("PROGRESS: reading cadences and tables")
cad <- rd(CONFIG$data_dir, "cadences") # raw cadences are the same in every run
cad <- cad[cad$tic_id %in% TICS, c("tic_id", "time", "flux", "flux_err")]
cad <- cad[order(cad$tic_id, cad$time), ]

ev_all <- lapply(runs, function(r) {
  stars <- rd(r$dir, "stars")
  cutoff <- rd(r$dir, "threshold")
  cutoff <- cutoff$value[cutoff$metric == "flipped_q99"]
  ev <- edge_event_table(cad, stars, rd(r$dir, "signals"), rd(r$dir, "events"),
                         TICS, cutoff, CONFIG$seg_gap_days, CONFIG$seg_min_points,
                         r$trim)
  dplyr::bind_cols(tibble::tibble(run = r$label), ev)
})
ev <- dplyr::bind_rows(ev_all)
cols <- c("run", "tic_id", "period_d", "duration_d", "event_time", "n_in",
          "edge_before_t", "edge_after_t", "centre_in_gap", "signed_edge_dist_d",
          "cover_d")
utils::write.csv(ev[, cols], "plans/edge_gap_events.csv", row.names = FALSE, na = "")

# Per run and star: events, how many have the centre in a gap, the largest
# gap depth |distance|, and the smallest cover_d among them. A gap-centred event
# has data only because the box (half-width duration / 2) reaches past the edge,
# so |distance| should stay below duration / 2 plus about half a bin.
gap <- ev[ev$centre_in_gap, , drop = FALSE]
summ <- dplyr::summarise(
  ev, n_events = dplyr::n(), n_centre_in_gap = sum(centre_in_gap),
  min_signed_edge_dist_d = min(signed_edge_dist_d),
  half_duration_d = dplyr::first(duration_d) / 2,
  max_gap_depth_d = if (any(centre_in_gap)) max(-signed_edge_dist_d[centre_in_gap]) else NA_real_,
  min_n_in_in_gap = if (any(centre_in_gap)) min(n_in[centre_in_gap]) else NA_integer_,
  .by = c(run, tic_id)
)
summ$gap_depth_below_half_duration <- summ$max_gap_depth_d < summ$half_duration_d
utils::write.csv(summ, "plans/edge_gap_summary.csv", row.names = FALSE, na = "")
message("wrote plans/edge_gap_events.csv and plans/edge_gap_summary.csv")
