# Write plans/claims_check.csv from the pipeline's claims_check table
# (data/claims_check.parquet): the positive control's period and prediction
# window compared with the Zenodo pre-registration record, the radius with the
# supporting-data record, and the other years with the pipeline's own search of
# the earlier sectors (R/prereg.R, R/other_years.R, ISSUES.md #9). Exit codes:
# 0 every checked claim AGREES (a DROPPED claim is not checked), 1 a checked claim DISAGREES, 3 INDETERMINATE (a
# source could not be read or a claim could not be judged). The post hoc
# variant row (plans/0011 amendment) is written to the CSV but does not set the
# exit status: it is not part of the rule.
# Usage (any working directory):  Rscript --vanilla scripts/record_claims_check.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
x <- as.data.frame(nanoparquet::read_parquet(file.path(CONFIG$data_dir, "claims_check.parquet")))
utils::write.csv(x, "plans/claims_check.csv", row.names = FALSE, na = "")
checked <- x$verdict[!x$verdict %in% c("NOT CHECKED", N_TESTS_VERDICT) & x$check != OTHER_YEARS_VARIANT_CHECK]
message("wrote plans/claims_check.csv: ", paste(names(table(x$verdict)), table(x$verdict),
                                                 collapse = ", "))
if (any(checked == "INDETERMINATE")) quit(status = 3L)
if (any(checked == "DISAGREES")) quit(status = 1L)
quit(status = 0L)
