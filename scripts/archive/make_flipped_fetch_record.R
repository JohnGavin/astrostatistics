# Make plans/flipped_tail_fetch_record.csv from the evidence tables that the Amendment 2 and Amendment 4 fetch runs
# committed (the facts no cache holds: why a window got no answer, attempts, passes). Run once, before the evidence
# targets read the record; the record is then committed. No network.
# Usage: Rscript --vanilla scripts/archive/make_flipped_fetch_record.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
FL <- CONFIG_FLIPPED_TAIL$ft_files
p <- function(name) file.path(FL$plans_dir, name)
rec <- ev_make_fetch_record(ev_read(p("flipped_tail_a2_windows.csv")), ev_read(p("flipped_tail_a2_budget.csv")),
                            ev_read(p("flipped_tail_a4_windows.csv")), ev_read(p("flipped_tail_a4_budget.csv")))
ev_csv(rec, FL$fetch_record)
message("wrote ", FL$fetch_record, ": ", nrow(rec), " rows")
