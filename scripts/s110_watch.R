# The Sector 110 release probe (plans/0037-s110-scoring.md, "Release watch"; GitHub #11): one MAST catalogue query for the star of
# the claims file and one HEAD request for the Sector 110 QLP target list; one row appended to plans/<s110_watch_stem>.csv.
# Usage (any working directory):
#   Rscript --vanilla scripts/s110_watch.R
# Exit codes: 0 present (a QLP Sector 110 light curve of the star is on MAST); 1 absent; 3 INDETERMINATE (the query failed or the
# reply could not be read; the row is still appended, with the reason); 2 usage.
args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 0L) {
  message("usage: s110_watch.R (no arguments)")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in c("R/other_years.R", "R/control.R", "R/s110_watch.R")) source(f)

tic <- read_control_claims(CONFIG$control_claims_file)$tic_id[1]
row <- s110_watch_probe(tic, CONFIG)
csv <- file.path(CONFIG$plans_dir, paste0(CONFIG$s110_watch_stem, ".csv"))
s110_watch_append(row, csv)
message(sprintf("%s: %s (%s); target list HTTP %s; other products: %s", row$checked_utc, row$outcome, row$reason,
                row$target_list_http, if (nzchar(row$other_products)) row$other_products else "none"))
quit(status = s110_watch_exit_status(row$outcome))
