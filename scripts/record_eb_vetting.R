# Read a finished tar_make() run back against plans/0023-eb-vetting.md and write
# plans/eb_vetting_*.csv. No value is typed:
#   eb_vetting_checks.csv        one row per star and check (target eb_checks)
#   eb_vetting_stars.csv         one row per star: stage outcome (target eb_stars)
#   eb_vetting_summary.csv       outcome counts per check (target eb_summary)
#   eb_vetting_reproduction.csv  the six stars of plan 0014 through the SAME
#                                functions at min_events = 2, against
#                                plans/inspect_six_flags.csv (the plan's prediction 1)
# Reads the pipeline's tables in data/ (eb_*.parquet and the search tables).
# Logic lives in R/eb_vetting.R (tested).
# Usage (any working directory):  Rscript --vanilla scripts/record_eb_vetting.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

rd <- function(name, cols = NULL) {
  as.data.frame(nanoparquet::read_parquet(
    file.path(CONFIG$data_dir, paste0(name, ".parquet")), col_select = cols
  ))
}
wr <- function(df, name) {
  utils::write.csv(df, file.path("plans", paste0("eb_vetting_", name, ".csv")),
                   row.names = FALSE, na = "")
}

# ---- the stage as the pipeline built it ---------------------------------------
message("PROGRESS: stage tables")
stars_tbl <- rd("eb_stars")
checks <- rd("eb_checks")
summ <- rd("eb_summary")
wr(checks, "checks")
keep <- c("kind", "tic_id", "rank", "period_d", "duration_d", "snr", "radius_rsun",
          "n_events_data", "prep_status", "eb_outcome", "rule_verdict")
wr(stars_tbl[, keep], "stars")
wr(summ, "summary")

# ---- reproduction of plan 0014 ---------------------------------------------------
# The six stars enter only at min_events = 2 (the value plan 0014 examined, not
# the one in config.R): recompute the cutoffs and the list exactly as
# scripts/inspect_stars.R does, then run the stage functions on them.
message("PROGRESS: reproduction at min_events = 2")
MIN_EVENTS <- 2L
stars <- rd("stars")
signals <- rd("signals")
events <- rd("events")
vsig <- rd("vet_signals")
flip <- rd("flipped_signals")
threshold <- rd("threshold")
vet2 <- vetting_star_table(stars, vsig, flip, MIN_EVENTS)
summ2 <- vetting_summary_table(vet2, threshold, MIN_EVENTS)
base_cut <- summ2$value[summ2$metric == "cutoff_baseline"]
vet_cut <- summ2$value[summ2$metric == "cutoff_vetted"]
six <- inspect_candidates(vsig, MIN_EVENTS, vet_cut, base_cut)
above2 <- eb_vet_list(vsig, vet2, summ2, MIN_EVENTS)
stopifnot(all(six$tic_id %in% above2$tic_id))
message(sprintf("min_events 2: vetted cutoff %.3f, baseline %.3f; %d stars above the vetted cutoff, %d in the plan-0014 band",
                vet_cut, base_cut, nrow(above2), nrow(six)))

cad <- rd("cadences", c("tic_id", "time", "flux", "flux_err"))
cad <- cad[cad$tic_id %in% six$tic_id, , drop = FALSE]
cfg_i <- stage_cfg(CONFIG, CONFIG_STAGES$inspect)
cfg_s <- stage_cfg(CONFIG, CONFIG_STAGES$search)
ctx <- eb_vet_context(stars, vsig, events)
new <- eb_vet_rows(six[, c("tic_id", "rank")], stars, signals, events, flip, cad, ctx,
                   cfg_i, cfg_s, kind = "sample")
old <- utils::read.csv("plans/inspect_six_flags.csv", stringsAsFactors = FALSE)
cmp <- eb_vet_compare_flags(new, old)
wr(cmp, "reproduction")
# stars in today's band that plan 0014 did not list (the stored tables were
# rebuilt since): reported, not compared
extra <- setdiff(six$tic_id, old$tic_id)
if (length(extra) > 0L) {
  message("in today's band but not in plan 0014's list: ", paste(extra, collapse = ", "))
}
gone <- setdiff(old$tic_id, six$tic_id)
if (length(gone) > 0L) {
  message("in plan 0014's list but not in today's band: ", paste(gone, collapse = ", "))
}
message(sprintf("reproduction: %d of %d values the same (%d stars)", sum(cmp$same), nrow(cmp),
                length(unique(cmp$tic_id))))
if (!all(cmp$same)) {
  print(cmp[!cmp$same, ])
  cli::cli_abort(c("x" = "The stage does not reproduce plan 0014's flags.",
                   "i" = "plans/eb_vetting_reproduction.csv lists the differences."))
}
message("wrote plans/eb_vetting_*.csv")
