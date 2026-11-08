# Fill the generated tables of plans/0018-period-grid.md from the CSVs
# plans/period_grid_<name>.csv (written by scripts/archive/measure_period_grid.R after the
# run). A marker whose CSV does not exist yet is filled with "Not yet run."
# Idempotent. Usage (any working directory):
#   Rscript --vanilla scripts/archive/render_plan_0018.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

plan <- "plans/0018-period-grid.md"
lines <- readLines(plan)
dir_tmp <- file.path(tempdir(), "period_grid_csv")
dir.create(dir_tmp, showWarnings = FALSE)
for (f in list.files("plans", pattern = "^period_grid_.*\\.csv$", full.names = TRUE)) {
  file.copy(f, file.path(dir_tmp, sub("^period_grid_", "", basename(f))), overwrite = TRUE)
}
markers <- unique(sub("^<!-- BEGIN table:(.*) -->$", "\\1",
                      grep("^<!-- BEGIN table:", lines, value = TRUE)))
text <- list()
for (nm in markers) {
  if (!file.exists(file.path(dir_tmp, paste0(nm, ".csv")))) text[[nm]] <- "Not yet run."
}
writeLines(fill_tables(lines, dir_tmp, text), plan)
message("filled ", plan)
