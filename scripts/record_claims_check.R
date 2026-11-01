# Write plans/claims_check.csv from the pipeline's claims_check table
# (data/claims_check.parquet): the positive control's period and prediction
# window compared with the Zenodo pre-registration record (R/prereg.R,
# ISSUES.md #9). Exit codes: 0 every checked claim AGREES, 1 a checked claim
# DISAGREES, 3 INDETERMINATE (the source could not be read).
# Usage (any working directory):  Rscript --vanilla scripts/record_claims_check.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
x <- as.data.frame(nanoparquet::read_parquet(file.path(CONFIG$data_dir, "claims_check.parquet")))
utils::write.csv(x, "plans/claims_check.csv", row.names = FALSE, na = "")
checked <- x$verdict[x$verdict != "NOT CHECKED"]
message("wrote plans/claims_check.csv: ", paste(names(table(x$verdict)), table(x$verdict),
                                                 collapse = ", "))
if (any(checked == "INDETERMINATE")) quit(status = 3L)
if (any(checked == "DISAGREES")) quit(status = 1L)
quit(status = 0L)
