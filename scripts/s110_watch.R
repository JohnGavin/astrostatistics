# The Sector 110 release probe (plans/0037-s110-scoring.md, "Release watch"; GitHub #11): one MAST catalogue query for the star of
# the claims file and one HEAD request for the Sector 110 QLP target list; one row appended to plans/<s110_watch_stem>.csv.
# Usage (any working directory):
#   Rscript --vanilla scripts/s110_watch.R
# Exit codes: 0 present (a QLP Sector 110 light curve of the star is on MAST); 1 absent; 3 INDETERMINATE (the query failed, the
# reply could not be read or failed the positive control -- the row is still appended, with the reason -- or any error at all:
# an error is never "absent"); 2 usage.
args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 0L) {
  message("usage: s110_watch.R (no arguments)")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()

status <- tryCatch({
  setwd(root)
  source("config.R")
  for (f in c("R/other_years.R", "R/control.R", "R/s110_watch.R")) source(f)
  claims <- read_control_claims(CONFIG$control_claims_file)
  # the positive control's sector is the sector the pipeline searched, read from the claims file
  s110_watch_run(claims$tic_id[1], claims$sector[1], CONFIG,
                 file.path(CONFIG$plans_dir, paste0(CONFIG$s110_watch_stem, ".csv")))
}, error = function(e) {
  message("INDETERMINATE: the probe could not start: ", conditionMessage(e))
  3L
})
quit(status = status)
