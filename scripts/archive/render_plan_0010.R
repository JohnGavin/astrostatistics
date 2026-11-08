# Fill the generated tables of plans/0010-segment-edge-trim.md from the CSVs
# plans/edge_trim_<name>.csv (scripts/archive/edge_trim_evidence.R before the run,
# scripts/archive/compare_edge_trim.R after it). A marker whose CSV does not exist yet
# is filled with "Not yet run." Idempotent.
# Usage (any working directory):  Rscript --vanilla scripts/archive/render_plan_0010.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

plan <- "plans/0010-segment-edge-trim.md"
lines <- readLines(plan)
dir_tmp <- file.path(tempdir(), "edge_csv")
dir.create(dir_tmp, showWarnings = FALSE)
for (f in list.files("plans", pattern = "^edge_trim_.*\\.csv$", full.names = TRUE)) {
  file.copy(f, file.path(dir_tmp, sub("^edge_trim_", "", basename(f))), overwrite = TRUE)
}
markers <- unique(sub("^<!-- BEGIN table:(.*) -->$", "\\1",
                      grep("^<!-- BEGIN table:", lines, value = TRUE)))
text <- list(settings = md_table(tibble::tibble(
  setting = c("seg_gap_days", "seg_min_points", "seg_edge_trim_days"),
  value = c(CONFIG$seg_gap_days, CONFIG$seg_min_points, CONFIG$seg_edge_trim_days),
  meaning = c("a gap between cadences longer than this (days) starts a new segment",
              "a segment with fewer cadences than this is dropped",
              "cadences closer than this (days) to a segment's first or last cadence are dropped")
)))
have <- file.exists(file.path(dir_tmp, paste0(markers, ".csv")))
if (all(c("prediction", "headline") %in% markers[have])) {
  text$verdict <- prediction_sentence(
    utils::read.csv(file.path(dir_tmp, "prediction.csv")),
    utils::read.csv(file.path(dir_tmp, "headline.csv"), check.names = FALSE)
  )
}
for (nm in markers[!have]) {
  if (is.null(text[[nm]])) text[[nm]] <- "Not yet run."
}
writeLines(fill_tables(lines, dir_tmp, text), plan)
message("filled ", plan)
