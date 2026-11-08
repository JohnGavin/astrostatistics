# Measure the Ofir period grid against autoperiod (plans/0018-period-grid.md) and
# write plans/period_grid_*.csv plus run-log rows (stage "period-grid"). The
# prediction and the decision rule were committed before this script ran; the
# rule is period_grid_decision() in R/period_grid.R (tested).
#
# Reads, never writes, a finished pipeline run: the store (inj_design,
# cadences, control_fetched) and data/ (calibration.parquet, controls.parquet)
# under `data_root`, a checkout where tar_make() has run. Nothing
# in the pipeline default changes: only cfg$bls_period_grid differs between arms.
#
# Usage:  Rscript --vanilla scripts/archive/measure_period_grid.R <run label> [data_root]
#   data_root defaults to the repository root itself.
# About 10 to 15 minutes with 8 worker processes (CONFIG$n_workers).
args <- commandArgs(trailingOnly = TRUE)
run_label <- if (length(args) >= 1L) args[[1]] else "grid-1"
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
data_root <- if (length(args) >= 2L) normalizePath(args[[2]]) else root
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
suppressMessages(library(dplyr))

wall0 <- proc.time()[["elapsed"]]
t_start <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
store <- file.path(data_root, "_targets")
rd <- function(name) {
  as.data.frame(nanoparquet::read_parquet(file.path(data_root, "data", paste0(name, ".parquet"))))
}
wr <- function(df, name) {
  utils::write.csv(df, file.path("plans", paste0("period_grid_", name, ".csv")),
                   row.names = FALSE, na = "")
}
msg <- function(...) message("PROGRESS: ", ...)

# the test helper's light curve, evaluated from its own file (one home)
for (e in parse("tests/testthat/helper-load.R")) {
  if (is.call(e) && identical(e[[1]], as.name("<-")) && identical(e[[2]], as.name("synthetic_lc"))) {
    eval(e)
  }
}

# ---- arms: only the grid settings differ ----------------------------------------
base_cfg <- stage_cfg(CONFIG, CONFIG_STAGES$calibrate)
arm_cfg <- function(grid, os = base_cfg$bls_grid_oversample) {
  cfg <- base_cfg
  cfg$bls_period_grid <- grid
  cfg$bls_grid_oversample <- os
  cfg
}
ARMS <- list(
  autoperiod = arm_cfg("autoperiod"),
  ofir = arm_cfg("ofir", 3), # the headline: os = 3, density = 1 (the plan)
  ofir_os1 = arm_cfg("ofir", 1),
  ofir_os10 = arm_cfg("ofir", 10),
  ofir_coarse = arm_cfg("ofir", 0.02)
)
stopifnot(identical(ARMS$ofir$bls_grid_density, 1))
# (when this ran, 2026-11-03, the default was "autoperiod"; every arm sets its own grid)

# ---- inputs: the finished run, read only ------------------------------------------
design <- as.data.frame(targets::tar_read(inj_design, store = store))
cadences <- targets::tar_read(cadences, store = store) # exactly what the pipeline's injections used
claims <- read_control_claims(CONFIG$control_claims_file)
ctl_tic <- claims$tic_id[1]
ctl_item <- Filter(function(x) identical(x$manifest$tic_id, ctl_tic),
                   targets::tar_read(control_fetched, store = store))[[1]]
lcs <- split_injection_lcs(cadences, design) # one light curve per design row, as the pipeline
tics5 <- head(unique(design$tic_id), 5L) # the plan's six stars: these five and the control

binned_of <- function(cad) {
  prepare_binned(cad, base_cfg$bin_minutes, base_cfg$seg_gap_days, base_cfg$seg_min_points,
                 base_cfg$seg_edge_trim_days)
}
curves <- c(
  list(synthetic = synthetic_lc()),
  stats::setNames(lapply(tics5, function(t) binned_of(cadences[cadences$tic_id == t, ])),
                  sprintf("star_%.0f", tics5)),
  list(control = binned_of(ctl_item$cadences))
)
curves <- lapply(curves, function(b) list(time = b$time, flux = b$flux, err = b$err))
real_names <- setdiff(names(curves), "synthetic")

# ---- 1. grid sizes and serial BLS time --------------------------------------------
n_periods <- function(b, cfg) {
  ap <- reticulate::import("astropy.timeseries", convert = TRUE)
  length(search_periods(ap$BoxLeastSquares(b$time, b$flux, dy = b$err), b$time, cfg))
}
bls_seconds <- function(b, cfg) {
  timed(bls_search(b$time, b$flux, b$err, cfg, top_n = cfg$bls_top_n))$seconds
}
msg("serial timing (3 repetitions, autoperiod and ofir interleaved)")
invisible(bls_seconds(curves$synthetic, ARMS$ofir)) # warm up the python import
REPS <- 3L
timing <- dplyr::bind_rows(lapply(seq_len(REPS), function(rep) {
  dplyr::bind_rows(lapply(names(curves), function(nm) {
    dplyr::bind_rows(lapply(c("autoperiod", "ofir"), function(arm) {
      tibble::tibble(curve = nm, grid = arm, rep = rep,
                     seconds = bls_seconds(curves[[nm]], ARMS[[arm]]))
    }))
  }))
}))
wr(timing, "timing")
sizes <- dplyr::bind_rows(lapply(names(curves), function(nm) {
  b <- curves[[nm]]
  tibble::tibble(
    curve = nm, n_points = length(b$time), baseline_days = diff(range(b$time)),
    n_periods_autoperiod = n_periods(b, ARMS$autoperiod),
    n_periods_ofir = n_periods(b, ARMS$ofir),
    n_periods_ofir_os1 = n_periods(b, ARMS$ofir_os1),
    n_periods_ofir_os10 = n_periods(b, ARMS$ofir_os10),
    n_periods_ofir_coarse = n_periods(b, ARMS$ofir_coarse)
  )
}))
sizes$size_ratio <- sizes$n_periods_autoperiod / sizes$n_periods_ofir
med <- function(nm, arm) stats::median(timing$seconds[timing$curve == nm & timing$grid == arm])
speed <- tibble::tibble(
  curve = names(curves),
  autoperiod_s = vapply(names(curves), med, numeric(1), arm = "autoperiod"),
  ofir_s = vapply(names(curves), med, numeric(1), arm = "ofir")
)
speed$time_ratio <- speed$autoperiod_s / speed$ofir_s
speed <- dplyr::left_join(speed, sizes[, c("curve", "baseline_days", "n_periods_autoperiod", "n_periods_ofir", "size_ratio")],
                          by = "curve")
speed$time_over_size <- speed$time_ratio / speed$size_ratio
wr(sizes, "sizes")
wr(speed, "speed")
time_ratio <- stats::median(speed$time_ratio[speed$curve %in% real_names])

# ---- 2. injection-recovery, all rows of the stored design, 5 arms ------------------
n_workers <- CONFIG$n_workers
cl <- parallel::makeCluster(n_workers)
parallel::clusterExport(cl, c("root", "design", "lcs"), envir = globalenv())
parallel::clusterEvalQ(cl, {
  setwd(root)
  source("config.R")
  for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
  NULL
})
inj_task <- function(i, cfg) run_injection_row(design[i, , drop = FALSE], lcs[[i]], cfg)
inj_secs <- list()
inj <- dplyr::bind_rows(lapply(names(ARMS), function(arm) {
  msg("injection-recovery, arm ", arm)
  t0 <- proc.time()[["elapsed"]]
  res <- parallel::parLapplyLB(cl, seq_len(nrow(design)), inj_task, cfg = ARMS[[arm]])
  inj_secs[[arm]] <<- proc.time()[["elapsed"]] - t0
  r <- dplyr::bind_rows(res)
  r$arm <- arm
  r$row <- seq_len(nrow(r))
  r
}))
wr(inj[, c("arm", "row", "tic_id", "inj_period", "inj_depth", "best_period", "best_snr",
           "recovered", "seconds")], "injection")
count_by_depth <- function(arm) {
  d <- inj[inj$arm == arm, ]
  vapply(sort(unique(design$depth)), function(x) sum(d$recovered[d$inj_depth == x]), integer(1))
}
depths <- sort(unique(design$depth))
recovery <- dplyr::bind_rows(lapply(names(ARMS), function(arm) {
  tibble::tibble(arm = arm, depth = c(depths, NA), recovered = c(count_by_depth(arm), sum(count_by_depth(arm))),
                 of = c(rep(sum(design$depth == depths[1]), length(depths)), nrow(design)))
}))
wr(recovery, "recovery")

# ---- harness check R0: the autoperiod rerun against the stored run -----------------
cal <- rd("calibration")
stored <- cal[cal$kind == "injection_recovery", ]
auto_inj <- inj[inj$arm == "autoperiod", ]
aligned <- nrow(stored) == nrow(design) &&
  isTRUE(all.equal(stored$tic_id, design$tic_id)) &&
  isTRUE(all.equal(stored$inj_depth, design$depth)) &&
  isTRUE(all.equal(stored$inj_period, design$period))
same_flags <- aligned && identical(as.logical(stored$recovered), as.logical(auto_inj$recovered))
same_period <- aligned && isTRUE(all.equal(stored$best_period, auto_inj$best_period, tolerance = 1e-9))
same_snr <- aligned && isTRUE(all.equal(stored$best_snr, auto_inj$best_snr, tolerance = 1e-9))

# ---- 3. the positive control, each arm ---------------------------------------------
ctl_b <- curves$control
ctl <- dplyr::bind_rows(lapply(names(ARMS), function(arm) {
  cfg <- ARMS[[arm]]
  sig <- bls_search(ctl_b$time, ctl_b$flux, ctl_b$err, cfg, top_n = cfg$bls_top_n)
  v <- control_verdict(sig, "ok", claims$claimed_period_days[1], CONFIG$inj_tolerance,
                       CONFIG$control_alias_factors)
  dplyr::bind_cols(tibble::tibble(arm = arm, verdict = v$verdict, matched_rank = v$matched_rank,
                                  match_factor = v$match_factor),
                   sig[, c("rank", "period", "snr")])
}))
wr(ctl, "control")
rank_of <- function(arm) ctl$matched_rank[ctl$arm == arm][1]
stored_ctl <- rd("controls")
same_rank <- identical(as.integer(stored_ctl$matched_rank[stored_ctl$tic_id == ctl_tic]),
                       as.integer(rank_of("autoperiod")))
harness <- tibble::tibble(
  check = c("design rows align with the stored calibration rows",
            "recovered flags identical (300 rows)", "best periods equal (1e-9)",
            "best SNRs equal (1e-9)", "control matched rank equals the stored one"),
  state = c(aligned, same_flags, same_period, same_snr, same_rank)
)
wr(harness, "harness")
harness_ok <- aligned && same_flags && same_rank # periods and SNRs are reported, not required

# ---- 4. secondary: SNR of commonly recovered signals, flipped null ------------------
pair <- merge(inj[inj$arm == "autoperiod", c("row", "best_snr", "recovered")],
              inj[inj$arm == "ofir", c("row", "best_snr", "recovered")],
              by = "row", suffixes = c("_auto", "_ofir"))
both <- pair[pair$recovered_auto & pair$recovered_ofir, ]
snr_cmp <- tibble::tibble(
  quantity = c("rows recovered by both", "median SNR ratio ofir / autoperiod",
               "10th percentile of the ratio", "90th percentile of the ratio"),
  value = c(nrow(both), stats::median(both$best_snr_ofir / both$best_snr_auto),
            stats::quantile(both$best_snr_ofir / both$best_snr_auto, 0.1, names = FALSE),
            stats::quantile(both$best_snr_ofir / both$best_snr_auto, 0.9, names = FALSE))
)
wr(snr_cmp, "snr")

flip_tics <- unique(design$tic_id)
cad_by_tic <- split(cadences[cadences$tic_id %in% flip_tics, ], cadences$tic_id[cadences$tic_id %in% flip_tics])
parallel::clusterExport(cl, "cad_by_tic", envir = globalenv())
flip_task <- function(tic, cfg) {
  b <- prepare_binned(cad_by_tic[[sprintf("%.0f", tic)]], cfg$bin_minutes, cfg$seg_gap_days,
                      cfg$seg_min_points, cfg$seg_edge_trim_days)
  r <- timed(bls_search(b$time, 2 - b$flux, b$err, cfg, top_n = 1L))
  tibble::tibble(tic_id = tic, flipped_snr = r$value$snr[1], flipped_period = r$value$period[1],
                 seconds = r$seconds)
}
flip_secs <- list()
flipped <- dplyr::bind_rows(lapply(c("autoperiod", "ofir"), function(arm) {
  msg("flipped search, arm ", arm)
  t0 <- proc.time()[["elapsed"]]
  r <- dplyr::bind_rows(parallel::parLapplyLB(cl, flip_tics, flip_task, cfg = ARMS[[arm]]))
  flip_secs[[arm]] <<- proc.time()[["elapsed"]] - t0
  r$arm <- arm
  r
}))
wr(flipped, "flipped")
fl <- function(arm) flipped$flipped_snr[flipped$arm == arm]
flip_summary <- tibble::tibble(
  quantity = c("stars", "median flipped SNR, autoperiod", "median flipped SNR, ofir",
               "ratio of medians (ofir / autoperiod)", "90th percentile, autoperiod",
               "90th percentile, ofir", "ratio of 90th percentiles"),
  value = c(length(fl("autoperiod")), stats::median(fl("autoperiod")), stats::median(fl("ofir")),
            stats::median(fl("ofir")) / stats::median(fl("autoperiod")),
            stats::quantile(fl("autoperiod"), 0.9, names = FALSE),
            stats::quantile(fl("ofir"), 0.9, names = FALSE),
            stats::quantile(fl("ofir"), 0.9, names = FALSE) / stats::quantile(fl("autoperiod"), 0.9, names = FALSE))
)
wr(flip_summary, "flipped_summary")

# ---- 5. the decision rule, then the prediction table -------------------------------
rec <- function(arm) count_by_depth(arm)
dec <- period_grid_decision(rec("autoperiod"), rec("ofir"), rec("ofir_coarse"),
                            rank_of("autoperiod"), rank_of("ofir"), time_ratio, harness_ok)
decision <- dplyr::bind_rows(
  dec$rules, tibble::tibble(rule = "OUTCOME", state = dec$outcome)
)
wr(decision, "decision")
sy <- sizes[sizes$curve == "synthetic", ]
rs <- speed[speed$curve %in% real_names, ]
fr <- stats::median(fl("ofir")) / stats::median(fl("autoperiod"))
pred <- tibble::tibble(
  item = c("P1 synthetic autoperiod grid size", "P2 synthetic ofir grid size",
           "P3 size ratio, real stars", "P4 time ratio vs size ratio; median over six",
           "P5 injection total within 3 of autoperiod", "P6 median SNR ratio",
           "P7 control", "P8 flipped median ratio", "P9 harness", "P10 coarse grid"),
  predicted = c("205,000 to 215,000", "6,200 to 6,500", "15 to 35 for each real star",
                "0.4 to 1.0 times the size ratio for each star; median 8 to 30",
                "within 3 of the autoperiod count", "0.90 to 1.00",
                "RECOVERED at matched rank 2", "0.90 to 1.00", "300 of 300 identical, rank 2",
                "more than 10 fewer than autoperiod"),
  observed = c(format(sy$n_periods_autoperiod, big.mark = ","),
               format(sy$n_periods_ofir, big.mark = ","),
               paste(format(range(rs$size_ratio), digits = 3), collapse = " to "),
               sprintf("per-star %s; median %s", paste(format(range(rs$time_over_size), digits = 2), collapse = " to "),
                       format(time_ratio, digits = 3)),
               sprintf("%d against %d", sum(rec("ofir")), sum(rec("autoperiod"))),
               format(snr_cmp$value[2], digits = 3),
               sprintf("%s at matched rank %s", ctl$verdict[ctl$arm == "ofir"][1], rank_of("ofir")),
               format(fr, digits = 3),
               sprintf("%d of %d flags identical; rank %s", sum(stored$recovered == auto_inj$recovered), nrow(stored), rank_of("autoperiod")),
               sprintf("%d against %d", sum(rec("ofir_coarse")), sum(rec("autoperiod")))),
  held = c(sy$n_periods_autoperiod >= 205000 && sy$n_periods_autoperiod <= 215000,
           sy$n_periods_ofir >= 6200 && sy$n_periods_ofir <= 6500,
           all(rs$size_ratio >= 15 & rs$size_ratio <= 35),
           all(rs$time_over_size >= 0.4 & rs$time_over_size <= 1.0) && time_ratio >= 8 && time_ratio <= 30,
           abs(sum(rec("ofir")) - sum(rec("autoperiod"))) <= 3,
           snr_cmp$value[2] >= 0.9 && snr_cmp$value[2] <= 1,
           identical(ctl$verdict[ctl$arm == "ofir"][1], "RECOVERED") && identical(as.integer(rank_of("ofir")), 2L),
           fr >= 0.9 && fr <= 1,
           harness_ok && identical(as.integer(rank_of("autoperiod")), 2L),
           sum(rec("autoperiod")) - sum(rec("ofir_coarse")) > 10)
)
wr(pred, "prediction")

# ---- run log ------------------------------------------------------------------------
sha <- system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE)
now <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
mk <- function(step, n, secs) {
  run_log_row("period-grid", run_label, step, n, n_workers, secs, timestamp_utc = now, git_sha = sha)
}
serial_sum <- function(arm) sum(timing$seconds[timing$grid == arm])
rows <- dplyr::bind_rows(c(
  list(mk("bls_serial:autoperiod", length(curves), serial_sum("autoperiod")),
       mk("bls_serial:ofir", length(curves), serial_sum("ofir"))),
  lapply(names(ARMS), function(arm) mk(paste0("injection:", arm), nrow(design), sum(inj$seconds[inj$arm == arm]))),
  lapply(names(flip_secs), function(arm) mk(paste0("flipped:", arm), length(flip_tics), sum(flipped$seconds[flipped$arm == arm]))),
  list(mk("total_wall", NA_integer_, proc.time()[["elapsed"]] - wall0))
))
append_run_log(rows, CONFIG$run_log_csv, CONFIG$data_dir)
parallel::stopCluster(cl)
message("OUTCOME: ", dec$outcome, "; started ", t_start, "; wrote plans/period_grid_*.csv and run-log rows (",
        run_label, ")")
