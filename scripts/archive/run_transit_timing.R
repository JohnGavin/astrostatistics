# Run the timing stage's functions (plans/0024-transit-timing.md) on the stored inputs of a
# targets store and write plans/transit_{times,ephemeris,holdout,matches}.csv. READ-ONLY on the
# store: it reads control_fetched, other_fetched, other_plan and control_claims and runs no
# target. This is what the targets timing_prepared, timing_result and out_timing_result_* do
# (the same functions and settings); after the stage has been built by tar_make() on main the
# pipeline's files replace these. Usage (any working directory):
#   Rscript --vanilla scripts/archive/run_transit_timing.R [store]
# `store` defaults to _targets in the project root.
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
args <- commandArgs(trailingOnly = TRUE)
store <- if (length(args) >= 1L) normalizePath(args[1L]) else file.path(root, "_targets")
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

rd <- function(name) targets::tar_read_raw(name, store = store)
cfg_search <- stage_cfg(CONFIG, CONFIG_STAGES$search)
cfg_timing <- stage_cfg(CONFIG, CONFIG_STAGES$timing)
claims <- rd("control_claims")
t0 <- proc.time()[["elapsed"]]
prepared <- timing_prepare_all(rd("control_fetched"), claims, rd("other_fetched"), rd("other_plan"), cfg_search)
res <- timing_run(prepared, claims$claimed_period_days, cfg_timing$inj_tolerance, cfg_timing)
plans <- stage_cfg(CONFIG, CONFIG_STAGES$plans)$plans_dir
for (part in c("times", "ephemeris", "holdout", "matches")) {
  message("wrote ", ev_csv(res[[part]], rec_path(plans, paste0("transit_", part)), na = ""))
}
message("negative control ok: ", timing_negative_control_ok(res$holdout))
message(sprintf("seconds: %.1f", proc.time()[["elapsed"]] - t0))
