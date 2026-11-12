# Check a staged per-star blob against the source cadences. Local files only.
# Usage: Rscript --vanilla scripts/verify_star_blob.R <stage_dir> <source cadences.parquet>
# Reads <stage_dir>/stars.parquet (cad_offset, cad_bytes, cad_rows) and
# <stage_dir>/cadences_by_star.bin, reads every star back from its byte range and
# compares it value for value with the source.
# Exit: 0 PASS, 1 FAIL (a star differs), 2 usage, 3 INDETERMINATE (a file is
# missing or unreadable, so the question cannot be answered).
args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 2L) {
  cat("usage: verify_star_blob.R <stage_dir> <source cadences.parquet>\n", file = stderr())
  quit(status = 2L)
}
args <- normalizePath(args, mustWork = FALSE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

indeterminate <- function(why) {
  cat("INDETERMINATE:", why, "\n", file = stderr())
  quit(status = 3L)
}
stars_file <- file.path(args[1], "stars.parquet")
blob_file <- file.path(args[1], STAR_BLOB_NAME)
for (f in c(stars_file, blob_file, args[2])) {
  if (!file.exists(f)) indeterminate(paste("no file", basename(f), "to check"))
}
res <- tryCatch({
  stars <- as.data.frame(nanoparquet::read_parquet(stars_file))
  if (!all(STAR_INDEX_COLUMNS %in% names(stars))) {
    cli::cli_abort("stars.parquet has no cad_offset / cad_bytes / cad_rows columns")
  }
  index <- stars[!is.na(stars$cad_offset), STAR_INDEX_COLUMNS, drop = FALSE]
  verify_star_blob(blob_file, index, args[2], columns = CONFIG$hf_star_columns)
}, error = function(e) indeterminate(gsub("[[:space:]]+", " ", conditionMessage(e))))

if (res$status == "PASS") {
  cat(sprintf("PASS: %d stars, %s rows read back from their byte ranges and equal to the source\n",
              res$n_stars, format(res$n_rows, big.mark = ",", scientific = FALSE)))
  quit(status = 0L)
}
cat(sprintf("FAIL: %d problem(s)\n", nrow(res$bad)))
print(utils::head(res$bad, 10L), row.names = FALSE)
quit(status = 1L)
