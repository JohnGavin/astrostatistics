# Stage 1c-seg (no trim, archived in data/runs/1c-seg_n1000) vs the current
# data/ tables (segment-edge trim, plans/0010). Writes plans/edge_trim_*.csv
# result tables. Logic lives in R/segment_compare.R.
# Usage (any working directory):  Rscript --vanilla scripts/archive/compare_edge_trim.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

old_dir <- file.path(CONFIG$data_dir, "runs", "1c-seg_n1000")
new_dir <- CONFIG$data_dir
rd <- function(dir, name) {
  as.data.frame(nanoparquet::read_parquet(file.path(dir, paste0(name, ".parquet"))))
}
wr <- function(df, name) {
  utils::write.csv(df, file.path("plans", paste0("edge_trim_", name, ".csv")),
                   row.names = FALSE, na = "")
}
# The two repeating signals the plan predicts stay above the cutoff.
KEEP <- c(32829837, 180977390)

message("PROGRESS: reading tables")
tabs <- c("stars", "signals", "events", "threshold", "calibration")
old <- lapply(stats::setNames(nm = tabs), function(n) rd(old_dir, n))
new <- lapply(stats::setNames(nm = tabs), function(n) rd(new_dir, n))
cut <- function(res) res$threshold$value[res$threshold$metric == "flipped_q99"]
cut_old <- cut(old)
cut_new <- cut(new)
# the ten stars above the 1c-seg cutoff, from the data
ten <- above_cutoff_table(old$stars, old$signals, cut_old)$tic_id

cad <- rd(new_dir, "cadences") # raw cadences, unchanged by this experiment
searched <- old$stars$tic_id[old$stars$search_status == "ok"]
cad <- cad[cad$tic_id %in% searched, c("tic_id", "time", "flux", "flux_err")]
cad <- cad[order(cad$tic_id, cad$time), ]

message("PROGRESS: threshold and recovery")
wr(threshold_compare(old$threshold, new$threshold), "threshold")
ro <- recovery_by_depth(old$calibration)
rn <- recovery_by_depth(new$calibration)
wr(tibble::tibble(
  inj_depth = ro$inj_depth, n = ro$n,
  old_recovered = ro$n_recovered, new_recovered = rn$n_recovered,
  old_rate = ro$rate, new_rate = rn$rate, change = rn$rate - ro$rate
), "recovery")

message("PROGRESS: the ten stars")
cmp <- tic_compare(old$stars, old$signals, new$stars, new$signals,
                   cut_old, cut_new, ten)
edge_of <- function(res, cutoff, trim) {
  edge_signal_table(edge_event_table(cad, res$stars, res$signals, res$events,
                                     ten, cutoff, CONFIG$seg_gap_days,
                                     CONFIG$seg_min_points, trim))
}
eo <- edge_of(old, cut_old, 0)
en <- edge_of(new, cut_new, CONFIG$seg_edge_trim_days)
m_o <- match(cmp$tic_id, eo$tic_id)
m_n <- match(cmp$tic_id, en$tic_id)
wr(tibble::tibble(
  tic_id = cmp$tic_id,
  old_above = cmp$old_above, new_above = cmp$new_above,
  old_snr = cmp$old_snr, new_snr = cmp$new_snr,
  old_period_d = cmp$old_period_d, new_period_d = cmp$new_period_d,
  old_n_events = eo$n_events[m_o], new_n_events = en$n_events[m_n],
  old_min_signed_edge_d = eo$min_signed_edge_dist_d[m_o],
  new_min_signed_edge_d = en$min_signed_edge_dist_d[m_n]
), "ten")
pred <- prediction_check(cmp, KEEP, require_same_period = FALSE)
wr(pred, "prediction")

message("PROGRESS: stars above the new cutoff")
an <- above_cutoff_table(new$stars, new$signals, cut_new)
wr(an, "above_new")
if (nrow(an) > 0) {
  ea <- edge_signal_table(edge_event_table(
    cad, new$stars, new$signals, new$events, an$tic_id, cut_new,
    CONFIG$seg_gap_days, CONFIG$seg_min_points, CONFIG$seg_edge_trim_days
  ))
  wr(ea[, c("tic_id", "best_snr", "period_d", "n_events",
            "n_events_within_0_25d", "n_events_centre_in_gap",
            "min_signed_edge_dist_d", "single_event_edge")],
     "above_new_edges")
}

message("PROGRESS: cadences dropped")
loss <- trim_loss_table(cad, CONFIG$seg_gap_days, CONFIG$seg_min_points,
                        CONFIG$seg_edge_trim_days)
n_ok <- function(res) sum(res$stars$search_status == "ok", na.rm = TRUE)
wr(tibble::tibble(
  quantity = c("trim margin (days)", "cadences after normalisation",
               "cadences dropped by the trim", "share dropped",
               "segments emptied by the trim",
               "stars searched, old", "stars searched, new"),
  value = c(CONFIG$seg_edge_trim_days, loss$cadences_before,
            loss$cadences_dropped, loss$share_dropped, loss$segments_emptied,
            n_ok(old), n_ok(new))
), "cadences")

wr(tibble::tibble(
  quantity = c("stars checked", "predictions held", "old cutoff (flipped q99)",
               "new cutoff (flipped q99)", "stars above cutoff, old",
               "stars above cutoff, new"),
  value = c(nrow(pred), sum(pred$held), cut_old, cut_new,
            sum(old$stars$best_snr > cut_old, na.rm = TRUE),
            sum(new$stars$best_snr > cut_new, na.rm = TRUE))
), "headline")
message("wrote result CSVs under plans/")
