# By-eye check of the stars that min_events = 2 would add (plans/0014-inspect-six.md,
# EXPLORATORY). Reads the stored tables in data/ only (no download, no new BLS
# search), recomputes the list of stars, writes
#   data/inspect/<tic>_overview.png and <tic>_events.png   (gitignored)
#   plans/inspect_six_checks.csv                           (the numeric checks)
# Logic lives in R/inspect.R and R/inspect_plots.R (tested); the thresholds are
# config.R's `inspect_*` settings. The same checks run as a pipeline stage on every
# star above the vetted cutoff (plans/0023-eb-vetting.md, targets eb_*).
# Usage (any working directory):
#   Rscript --vanilla scripts/archive/inspect_stars.R [run label]
# With a run label the timings are appended to plans/run_log.csv (stage 2-search).
t_start <- Sys.time()
args <- commandArgs(trailingOnly = TRUE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

MIN_EVENTS <- 2L # the value the plan examines (not the one in config.R)
# the thresholds of the checks: their one home is config.R (stage group `inspect`)
th <- inspect_thresholds(stage_cfg(CONFIG, CONFIG_STAGES$inspect))
rd <- function(name, cols = NULL) {
  as.data.frame(nanoparquet::read_parquet(
    file.path(CONFIG$data_dir, paste0(name, ".parquet")), col_select = cols
  ))
}

message("PROGRESS: reading tables")
stars <- rd("stars")
signals <- rd("signals")
events <- rd("events")
vsig <- rd("vet_signals")
flip <- rd("flipped_signals")
threshold <- rd("threshold")
# the cutoffs and the list, recomputed (same calls as scripts/record_min_events.R)
vet2 <- vetting_star_table(stars, vsig, flip, MIN_EVENTS)
summ <- vetting_summary_table(vet2, threshold, MIN_EVENTS)
base_cut <- summ$value[summ$metric == "cutoff_baseline"]
vet_cut <- summ$value[summ$metric == "cutoff_vetted"]
cands <- inspect_candidates(vsig, MIN_EVENTS, vet_cut, base_cut)
entered <- vet2$tic_id[!is.na(vet2$best_snr_vetted) & vet2$best_snr_vetted > vet_cut &
                         !(!is.na(vet2$best_snr) & vet2$best_snr > base_cut)]
if (!setequal(cands$tic_id, entered)) {
  cli::cli_abort(c(
    "x" = "The inspected list differs from the stars that enter the list in the vetting tables.",
    "i" = "inspected: {sort(cands$tic_id)}; entering: {sort(entered)}."
  ))
}
message(sprintf("baseline cutoff %.3f, vetted cutoff %.3f", base_cut, vet_cut))
message("RECOMPUTED LIST: ", paste(sprintf("%d (%.2f)", cands$tic_id, cands$snr), collapse = ", "))

message("PROGRESS: reading cadences and quality flags")
cadences <- rd("cadences", c("tic_id", "time", "flux", "flux_err"))
cadences <- cadences[cadences$tic_id %in% cands$tic_id, , drop = FALSE]
qual <- rd("quality_cadences", c("tic_id", "time", "quality"))
qual <- qual[qual$tic_id %in% cands$tic_id & is.finite(qual$time) &
               !is.na(qual$quality) & qual$quality != 0, , drop = FALSE]

t_read <- Sys.time()
others_signals <- vsig[, c("tic_id", "rank", "period")]
events_all <- events[!is.na(events$n_in) & events$n_in > 0, c("tic_id", "rank", "time")]
out_dir <- file.path(CONFIG$data_dir, "inspect")
dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)

rows <- list()
t_checks <- 0
t_plots <- 0
for (i in seq_len(nrow(cands))) {
  tic <- cands$tic_id[i]
  rk <- cands$rank[i]
  t1 <- Sys.time()
  cad <- cadences[cadences$tic_id == tic, , drop = FALSE]
  prep <- inspect_prepare(cad, CONFIG)
  sig <- merge(cands[i, c("tic_id", "rank", "period", "t0", "duration", "snr",
                          "n_events_data")],
               signals[, c("tic_id", "rank", "depth", "odd_even_sigma")],
               by = c("tic_id", "rank"))
  ev <- events[events$tic_id == tic & events$rank == rk,
               c("time", "depth", "n_in", "snr")]
  # the reconstruction must reproduce the stored events (same preparation)
  re <- transit_events(prep$binned$time, prep$binned$flux, sig$period, sig$t0,
                       sig$duration)
  if (nrow(re) != nrow(ev) || !isTRUE(all.equal(re$n_in, ev$n_in)) ||
        sum(ev$n_in > 0) != sig$n_events_data) {
    cli::cli_abort(c(
      "x" = "TIC {tic}: the rebuilt light curve does not reproduce the stored events.",
      "i" = "The preparation differs from the search's; the checks would not describe it."
    ))
  }
  inp <- list(
    star = stars[stars$tic_id == tic, c("tic_id", "camera", "ccd", "tessmag", "radius", "teff")],
    signal = sig, events = ev, binned = prep$binned, cad_time = prep$cad_time,
    bounds = prep$bounds, flipped = flip[flip$tic_id == tic, , drop = FALSE],
    stars = stars, signals = others_signals, events_all = events_all
  )
  rows[[i]] <- inspect_star_checks(inp, th)
  t2 <- Sys.time()
  flagged <- sort(qual$time[qual$tic_id == tic])
  inspect_plot_overview(inp, prep, flagged, file.path(out_dir, sprintf("%d_overview.png", tic)))
  inspect_plot_events(inp, prep, flagged, file.path(out_dir, sprintf("%d_events.png", tic)))
  t_checks <- t_checks + as.numeric(difftime(t2, t1, units = "secs"))
  t_plots <- t_plots + as.numeric(difftime(Sys.time(), t2, units = "secs"))
  message(sprintf("TIC %d: %s", tic, rows[[i]]$rule_verdict))
}
checks <- dplyr::bind_rows(rows)
utils::write.csv(checks, "plans/inspect_six_checks.csv", row.names = FALSE, na = "")
message("wrote plans/inspect_six_checks.csv and PNGs in ", out_dir)

if (length(args) >= 1L) {
  sha <- tryCatch(system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE),
                  error = function(e) NA_character_)
  ts <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  secs <- function(a, b) as.numeric(difftime(b, a, units = "secs"))
  mk <- function(step, s) run_log_row("2-search", args[1], step, nrow(cands), 1L, s,
                                      timestamp_utc = ts, git_sha = sha)
  append_run_log(
    dplyr::bind_rows(
      mk("inspect_read", secs(t_start, t_read)),
      mk("inspect_checks", t_checks),
      mk("inspect_plots", t_plots),
      mk("total_wall", secs(t_start, Sys.time()))
    ),
    CONFIG$run_log_csv, CONFIG$data_dir
  )
  message("appended timings to ", CONFIG$run_log_csv, " as 2-search/", args[1])
}
