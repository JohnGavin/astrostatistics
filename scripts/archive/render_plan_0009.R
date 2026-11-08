# Fill the generated tables of plans/0009-segment-normalisation.md from the
# comparison CSVs (run scripts/archive/compare_segments.R first). Idempotent.
# Usage (any working directory):  Rscript --vanilla scripts/archive/render_plan_0009.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

csv <- function(name) {
  utils::read.csv(file.path("plans", paste0("segment_", name, ".csv")),
                  check.names = FALSE)
}
plan <- "plans/0009-segment-normalisation.md"
lines <- readLines(plan)
# the CSV-backed blocks are named segment_<x> in the markers as <x>
dir_tmp <- file.path(tempdir(), "seg_csv")
dir.create(dir_tmp, showWarnings = FALSE)
for (f in list.files("plans", pattern = "^segment_.*\\.csv$", full.names = TRUE)) {
  file.copy(f, file.path(dir_tmp, sub("^segment_", "", basename(f))), overwrite = TRUE)
}
text <- list(
  settings = md_table(settings_table(CONFIG)),
  verdict = prediction_sentence(csv("prediction"), csv("headline"))
)
writeLines(fill_tables(lines, dir_tmp, text), plan)
message("filled ", plan)
