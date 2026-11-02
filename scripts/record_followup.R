# Write plans/tic_<id>_result.csv, _verdict.csv and _queries.csv from the
# pipeline's follow-up tables (data/followup.parquet, data/followup_queries.parquet):
# stellar radius, catalogue facts and verdict for the star of plans/0016 (R/followup.R,
# ISSUES.md #17). Exit codes: 0 a size class or a catalogue membership was
# reached, 3 the verdict is indeterminate (the reason is in the verdict file).
# Usage (any working directory):  Rscript --vanilla scripts/record_followup.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

rd <- function(name) as.data.frame(nanoparquet::read_parquet(file.path(CONFIG$data_dir, name)))
result <- rd("followup.parquet")
queries <- rd("followup_queries.parquet")
stopifnot(nrow(result) == 1L, nrow(queries) > 0L, result$tic_id == CONFIG$followup_tic_id)

stem <- file.path("plans", sprintf("tic_%.0f", CONFIG$followup_tic_id))
wr <- function(df, suffix) {
  utils::write.csv(df, paste0(stem, "_", suffix, ".csv"), row.names = FALSE, na = "")
}
wr(followup_result_long(result), "result")
wr(followup_verdict_table(result), "verdict")
wr(queries[, c("purpose", "url", "http_status", "status", "n_rows", "message")], "queries")
message("verdict: ", result$verdict, " (", result$verdict_reason, ")")
quit(status = if (identical(result$verdict, "indeterminate")) 3L else 0L)
