# Fill the conclusion block of plans/0022-flipped-tail.md from plans/flipped_tail_conclusion.md (written by the
# out_conclusion_md target of _targets_flipped_tail.R, from the evidence CSVs). No number is typed in the plan's
# block: it is this file's text. Idempotent. Usage (any working directory): Rscript --vanilla scripts/render_plan_0022.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
plan <- "plans/0022-flipped-tail.md"
src <- file.path(CONFIG_FLIPPED_TAIL$ft_files$plans_dir, "flipped_tail_conclusion.md")
if (!file.exists(src)) cli::cli_abort("{.path {src}} is missing: build the conclusion target first (scripts/flipped_tail_evidence.R).")
writeLines(ev_fill_block(readLines(plan), "conclusion", readLines(src)), plan)
message("filled the conclusion block of ", plan)
