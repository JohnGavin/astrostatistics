# Compare parquet tables of two runs exactly (no tolerance).
# Usage: Rscript --vanilla scripts/compare_tables.R <dir A> <dir B> <table>...
# Prints, per table: dimensions, whether identical(), and the largest absolute
# difference of any numeric column. Exit status 1 if any table differs, 2 if a
# table is missing (a missing file is INDETERMINATE, never "same").
args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 3) {
  cli::cli_abort("usage: compare_tables.R <dir A> <dir B> <table>...")
}
rd <- function(d, n) {
  p <- file.path(d, paste0(n, ".parquet"))
  if (!file.exists(p)) {
    cat("MISSING:", p, "\n")
    quit(status = 2)
  }
  as.data.frame(nanoparquet::read_parquet(p))
}
status <- 0
for (n in args[-(1:2)]) {
  a <- rd(args[1], n)
  b <- rd(args[2], n)
  same <- identical(a, b)
  maxdiff <- NA_real_
  if (identical(dim(a), dim(b)) && identical(names(a), names(b))) {
    d <- vapply(names(a), function(cn) {
      if (is.numeric(a[[cn]]) && is.numeric(b[[cn]])) {
        max(abs(a[[cn]] - b[[cn]]), na.rm = TRUE)
      } else {
        NA_real_
      }
    }, numeric(1))
    maxdiff <- suppressWarnings(max(d, na.rm = TRUE))
  }
  cat(sprintf("%-14s A %d x %d  B %d x %d  identical=%s  max|diff|=%s\n",
              n, nrow(a), ncol(a), nrow(b), ncol(b), same,
              format(maxdiff, digits = 17)))
  if (!same) status <- 1
}
quit(status = status)
