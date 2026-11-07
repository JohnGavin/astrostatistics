# Rebuild the evidence tables of Amendments 2 to 4 of plans/0022-flipped-tail.md and the conclusion table: a thin
# wrapper around the targets project of _targets_flipped_tail.R, run through scripts/run_pipeline.R (the disk guard
# and the per-target metrics apply). It replaces scripts/amendment2_limits.R, amendment2_check.R,
# amendment3_unexplained.R and amendment4_poor_orbit.R, whose logic is in R/flipped_evidence.R; the fetching that
# those scripts did is finished and is in git history. No network.
# Usage: Rscript --vanilla scripts/flipped_tail_evidence.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
status <- system2("Rscript", c("--vanilla", file.path(root, "scripts", "run_pipeline.R"), "--project=flipped_tail"))
quit(status = status)
