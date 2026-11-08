# POST HOC (plans/0011-positive-control.md, second amendment, "Post hoc check"):
# N3 = N2 with the transits of the three reported Sector 6 peaks masked first, and
# the dip / bump asymmetry of the Sector 6 binned flux. Question, prediction and
# the reading were committed before this ran. It changes no verdict.
# Usage: Rscript --vanilla scripts/archive/null_fap_masked.R <targets store> [run label]
args <- commandArgs(trailingOnly = TRUE)
if (!length(args) %in% c(1L, 2L) || !dir.exists(args[1])) {
  message("usage: null_fap_masked.R <targets store directory> [run label]")
  quit(status = 2)
}
store <- normalizePath(args[1])
run_label <- if (length(args) == 2L) args[2] else "null-fap-masked-1"
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
suppressMessages(library(dplyr))
wall0 <- proc.time()[["elapsed"]]
PL <- NULL_FAP_PLAN
rd <- function(name) targets::tar_read_raw(name, store = store)
cfg_search <- rd("cfg_search")
cfg_control <- rd("cfg_control")
plan <- rd("other_plan")
fetched <- rd("other_fetched")
claims <- read_control_claims(cfg_control$control_claims_file)
claimed <- claims$claimed_period_days
tol <- cfg_control$inj_tolerance
fold <- utils::read.csv("plans/fold_sector6.csv", stringsAsFactors = FALSE)
obs <- fold$power[fold$label == "Sector 6 (2018)" & fold$folded_at == "claimed period"]
i6 <- which(plan$sector == 6L)
stopifnot(length(i6) == 1L, length(obs) == 1L)
cfg <- scale_search_cfg(cfg_search, plan$exptime_s[i6], plan$ref_exptime_s[i6])
b <- prepare_binned(fetched[[i6]]$cadences, cfg$bin_minutes, cfg$seg_gap_days, cfg$seg_min_points,
                    cfg$seg_edge_trim_days)
spec <- bls_spectrum(b$time, b$flux, b$err, cfg)
reproduced <- isTRUE(all.equal(spectrum_at(spec, claimed, tol)$power, obs, tolerance = 1e-9))
peaks <- spectrum_peaks(spec, cfg$bls_top_n, cfg$peak_mask_frac)
cat("masked peaks (period, t0, duration):\n")
print(as.data.frame(peaks[, c("rank", "period", "t0", "duration", "power")]), digits = 5)
bm <- mask_peak_events(b, peaks)
cat(sprintf("masked %d of %d points; reproduced %s\n", attr(bm, "n_masked"), length(b$time), reproduced))
tails <- rbind(unmasked = tail_counts(b$flux), masked = tail_counts(bm$flux))
cat("points beyond 3 robust sd of the median (below, above):\n")
print(tails)

cl <- parallel::makeCluster(PL$workers)
on.exit(parallel::stopCluster(cl), add = TRUE)
parallel::clusterExport(cl, c("root", "bm", "claimed", "tol", "PL", "cfg"), envir = globalenv())
parallel::clusterEvalQ(cl, {
  setwd(root)
  source("config.R")
  for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
  NULL
})
draw <- function(d) window_power(null_light_curve(bm, FALSE, PL$seed + d), claimed, tol, cfg)
t0 <- proc.time()[["elapsed"]]
stat <- unlist(parallel::parLapplyLB(cl, seq_len(PL$draws_sector6), draw))
secs <- proc.time()[["elapsed"]] - t0
stopifnot(all(is.finite(stat)))
e <- fap_estimate(sum(stat >= obs), length(stat))
res <- dplyr::bind_cols(tibble::tibble(null = "Sector 6, N3 = N2 with the 3 peaks' transits masked (post hoc)", observed_power = obs), e,
                        tibble::tibble(observed_power_on_masked_data = window_power(bm, claimed, tol, cfg),
                                       verdict = fap_verdict(e$ci_lo, e$ci_hi), null_median = stats::median(stat),
                                       null_q95 = stats::quantile(stat, 0.95, names = FALSE), null_max = max(stat)))
# like with like: the observed power on the SAME masked data against the masked null
obs_m <- res$observed_power_on_masked_data
em <- fap_estimate(sum(stat >= obs_m), length(stat))
res_m <- dplyr::bind_cols(tibble::tibble(null = "Sector 6, N3, observed power taken on the masked data (like with like)",
                                         observed_power = obs_m), em,
                          tibble::tibble(observed_power_on_masked_data = obs_m, verdict = fap_verdict(em$ci_lo, em$ci_hi),
                                         null_median = res$null_median, null_q95 = res$null_q95, null_max = res$null_max))
res <- dplyr::bind_rows(res, res_m)
options(width = 200)
print(as.data.frame(res), digits = 4)
utils::write.csv(res, "plans/null_fap_masked.csv", row.names = FALSE)
utils::write.csv(tibble::tibble(state = rownames(tails), below = tails[, "below"], above = tails[, "above"],
                                n = tails[, "n"], robust_sd = tails[, "robust_sd"]),
                 "plans/null_fap_tails.csv", row.names = FALSE)
utils::write.csv(tibble::tibble(draw = seq_along(stat), n3 = stat), "plans/null_fap_masked_draws.csv", row.names = FALSE)
sha <- tryCatch(system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE),
                error = function(e) NA_character_, warning = function(w) NA_character_)
now <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
append_run_log(dplyr::bind_rows(
  run_log_row("null-fap", run_label, "draws:sector6 N3", PL$draws_sector6, PL$workers, secs, timestamp_utc = now, git_sha = sha),
  run_log_row("null-fap", run_label, "total_wall", NA_integer_, PL$workers, proc.time()[["elapsed"]] - wall0,
              timestamp_utc = now, git_sha = sha)), CONFIG$run_log_csv, CONFIG$data_dir)
if (!reproduced) quit(status = 3)
quit(status = 0)
