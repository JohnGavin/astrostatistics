# Noise-only false-alarm rate of the Sector 6 dip at the claimed period
# (plans/0011-positive-control.md, second amendment of 2026-11-03; ISSUES.md #9).
# The nulls, draw counts and the decision rule were committed before this ran;
# the logic is R/null_fap.R (tested).
#
# Reads, READ ONLY, the fetched sectors and settings from a finished targets
# store (as scripts/fold_sector6.R) and the observed powers from the committed
# plans/fold_sector6.csv. Writes plans/null_fap_*.csv and run-log rows (stage
# "null-fap"). Nothing else changes.
#
# Usage (inside the project's nix shell):
#   Rscript --vanilla scripts/null_fap_sector6.R <targets store> [run label]
# Exit codes: 0 done; 2 usage; 3 INDETERMINATE (the spectrum does not reproduce the
# fold's observed power, or a sector has no data).
args <- commandArgs(trailingOnly = TRUE)
if (!length(args) %in% c(1L, 2L) || !dir.exists(args[1])) {
  message("usage: null_fap_sector6.R <targets store directory> [run label]")
  quit(status = 2)
}
store <- normalizePath(args[1])
run_label <- if (length(args) == 2L) args[2] else "null-fap-1"
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
suppressMessages(library(dplyr))
wall0 <- proc.time()[["elapsed"]]
PL <- NULL_FAP_PLAN
wr <- function(df, name) {
  utils::write.csv(df, file.path("plans", paste0("null_fap_", name, ".csv")), row.names = FALSE, na = "")
}
msg <- function(...) message("PROGRESS: ", ...)

rd <- function(name) targets::tar_read_raw(name, store = store)
cfg_search <- rd("cfg_search")
cfg_control <- rd("cfg_control")
plan <- rd("other_plan")
fetched <- rd("other_fetched")
claims <- read_control_claims(cfg_control$control_claims_file)
ord <- order(plan$year)
plan <- plan[ord, ]
fetched <- fetched[ord]
claimed <- claims$claimed_period_days
tol <- cfg_control$inj_tolerance
fold <- utils::read.csv("plans/fold_sector6.csv", stringsAsFactors = FALSE)
obs_s6 <- fold$power[fold$label == "Sector 6 (2018)" & fold$folded_at == "claimed period"]
obs_s32 <- fold$power[fold$label == "Sector 32 (2020)" & fold$folded_at == "claimed period"]
stopifnot(length(obs_s6) == 1L, length(obs_s32) == 1L, nrow(claims) == 1L)

prep <- function(i) {
  cfg <- scale_search_cfg(cfg_search, plan$exptime_s[i], plan$ref_exptime_s[i])
  item <- fetched[[i]]
  if (is.null(item$cadences) || nrow(item$cadences) == 0L) {
    message("INDETERMINATE: sector ", plan$sector[i], " has no cadences in the store")
    quit(status = 3)
  }
  list(b = prepare_binned(item$cadences, cfg$bin_minutes, cfg$seg_gap_days, cfg$seg_min_points,
                          cfg$seg_edge_trim_days), cfg = cfg)
}
i6 <- which(plan$sector == 6L)
i32 <- which(plan$sector == 32L)
stopifnot(length(i6) == 1L, length(i32) == 1L)
s6 <- prep(i6)
s32 <- prep(i32)

# the spectrum must reproduce the fold's observed power on this run's own data
own_s6 <- window_power(s6$b, claimed, tol, s6$cfg)
own_s32 <- window_power(s32$b, claimed, tol, s32$cfg)
reproduced <- isTRUE(all.equal(own_s6, obs_s6, tolerance = 1e-9)) && isTRUE(all.equal(own_s32, obs_s32, tolerance = 1e-9))
cat(sprintf("observed power at the claimed period: Sector 6 %.4f (fold %.4f), Sector 32 %.4f (fold %.4f); reproduced %s\n",
            own_s6, obs_s6, own_s32, obs_s32, reproduced))
cat(sprintf("blocks: %d points of %.4f d (Sector 6), %d points of %.4f d (Sector 32)\n",
            round(PL$block_days / stats::median(diff(s6$b$time))), stats::median(diff(s6$b$time)),
            round(PL$block_days / stats::median(diff(s32$b$time))), stats::median(diff(s32$b$time))))

# ---- the draws, in parallel ------------------------------------------------------------
cl <- parallel::makeCluster(PL$workers)
on.exit(parallel::stopCluster(cl), add = TRUE)
parallel::clusterExport(cl, c("root", "s6", "s32", "claimed", "tol", "PL"), envir = globalenv())
parallel::clusterEvalQ(cl, {
  setwd(root)
  source("config.R")
  for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
  NULL
})
draw_s6 <- function(d) {
  seed <- PL$seed + d
  tibble::tibble(
    draw = d,
    n1 = window_power(null_light_curve(s6$b, TRUE, seed), claimed, tol, s6$cfg),
    n2 = window_power(null_light_curve(s6$b, FALSE, seed), claimed, tol, s6$cfg)
  )
}
draw_s32 <- function(d) {
  tibble::tibble(draw = d, n1 = window_power(null_light_curve(s32$b, TRUE, PL$seed + d), claimed, tol, s32$cfg))
}
msg("Sector 6: ", PL$draws_sector6, " draws x (N1, N2) on ", PL$workers, " workers")
t0 <- proc.time()[["elapsed"]]
d6 <- dplyr::bind_rows(parallel::parLapplyLB(cl, seq_len(PL$draws_sector6), draw_s6))
secs6 <- proc.time()[["elapsed"]] - t0
msg("Sector 32 control: ", PL$draws_control, " draws (N1)")
t0 <- proc.time()[["elapsed"]]
d32 <- dplyr::bind_rows(parallel::parLapplyLB(cl, seq_len(PL$draws_control), draw_s32))
secs32 <- proc.time()[["elapsed"]] - t0
wr(d6, "draws_sector6")
wr(d32, "draws_sector32")

# ---- estimates and verdicts ----------------------------------------------------------
est <- function(label, stat, observed) {
  stopifnot(all(is.finite(stat))) # a draw without a finite statistic is an error, not a non-exceedance
  e <- fap_estimate(sum(stat >= observed), length(stat))
  dplyr::bind_cols(
    tibble::tibble(null = label, observed_power = observed), e,
    tibble::tibble(verdict = fap_verdict(e$ci_lo, e$ci_hi),
                   null_median = stats::median(stat), null_q95 = stats::quantile(stat, 0.95, names = FALSE),
                   null_max = max(stat))
  )
}
tab <- dplyr::bind_rows(
  est("Sector 6, N1 flipped + block-shuffled (primary)", d6$n1, obs_s6),
  est("Sector 6, N2 block-shuffled", d6$n2, obs_s6),
  est("Sector 32, N1 (positive control of the method)", d32$n1, obs_s32)
)
overall <- null_fap_overall(tab$verdict[1], tab$verdict[3], tab$verdict[2], reproduced)
options(width = 220)
print(as.data.frame(tab), digits = 4)
cat("OVERALL VERDICT:", overall$verdict, "|", overall$reason, "\n")
wr(tab, "estimates")
wr(tibble::tibble(item = c("verdict", "reason", "reproduced", "observed_power_sector6", "observed_power_sector32"),
                  value = c(overall$verdict, overall$reason, reproduced, obs_s6, obs_s32)), "verdict")

sha <- tryCatch(system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE),
                error = function(e) NA_character_, warning = function(w) NA_character_)
now <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
mk <- function(step, n, secs) run_log_row("null-fap", run_label, step, n, PL$workers, secs, timestamp_utc = now, git_sha = sha)
append_run_log(dplyr::bind_rows(
  mk("draws:sector6 N1+N2", PL$draws_sector6, secs6), mk("draws:sector32 N1", PL$draws_control, secs32),
  mk("total_wall", NA_integer_, proc.time()[["elapsed"]] - wall0)), CONFIG$run_log_csv, CONFIG$data_dir)
if (!reproduced) {
  message("INDETERMINATE: the spectrum does not reproduce the fold's observed power")
  quit(status = 3)
}
quit(status = 0)
