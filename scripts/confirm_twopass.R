# Confirmation of the two-pass period grid on FRESH injections
# (plans/0018-period-grid.md, Amendment 2, pre-registered at commit 6581c2c).
# The rule is the plan's ORIGINAL R0 to R4, strict criterion (recovered_alias rows
# are not recovered), period_grid_decision() in R/period_grid.R. Nothing in the
# pipeline default changes here.
#
# Reads, never writes, a finished pipeline run of the main checkout: its targets
# store (search_tables, inj_design, calibration, cadences, control_fetched) and
# data/controls.parquet. Writes plans/twopass_*.csv and run-log rows (stage
# "twopass-confirm").
#
# Usage: Rscript --vanilla scripts/confirm_twopass.R <main targets store> <main checkout> [run label]
# Exit: 0 decided (ADOPT or DO NOT ADOPT), 2 usage, 3 INDETERMINATE.
args <- commandArgs(trailingOnly = TRUE)
if (!length(args) %in% 2:3 || !dir.exists(args[1]) || !dir.exists(args[2])) {
  message("usage: confirm_twopass.R <targets store> <main checkout> [run label]")
  quit(status = 2)
}
store <- normalizePath(args[1])
data_root <- normalizePath(args[2])
run_label <- if (length(args) == 3L) args[3] else "twopass-1"
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
suppressMessages(library(dplyr))

N_WORKERS <- 4L # the dispatch's bound
FRESH_SEED <- 6098L # fixed in the plan before any run
wall0 <- proc.time()[["elapsed"]]
msg <- function(...) message("PROGRESS: ", format(Sys.time(), "%H:%M:%S"), " ", ...)
# TWOPASS_SMOKE=1: 8 rows per design, 8 null stars, output to a temporary directory and
# no run-log rows; checks the script runs end to end, produces no result.
SMOKE <- nzchar(Sys.getenv("TWOPASS_SMOKE"))
out_dir <- if (SMOKE) tempfile("twopass_smoke") else "plans"
dir.create(out_dir, showWarnings = FALSE)
wr <- function(df, name) {
  utils::write.csv(df, file.path(out_dir, paste0("twopass_", name, ".csv")), row.names = FALSE, na = "")
}
# the main store may be mid-rebuild: a read that fails is retried
read_store <- function(name) {
  for (i in 1:20) {
    out <- tryCatch(targets::tar_read_raw(name, store = store), error = function(e) e)
    if (!inherits(out, "error")) return(out)
    msg("read of ", name, " failed (", conditionMessage(out), "); retry ", i)
    Sys.sleep(30)
  }
  cli::cli_abort(c("x" = "Could not read target {name} from the main store after 20 tries."))
}

# ---- inputs, read only ---------------------------------------------------------------
summary_tbl <- read_store("search_tables")$summary
design_orig <- as.data.frame(read_store("inj_design"))
stored_cal <- read_store("calibration")
cadences <- read_store("cadences")
claims <- read_control_claims(CONFIG$control_claims_file)
ctl_tic <- claims$tic_id[1]
ctl_item <- Filter(function(x) identical(x$manifest$tic_id, ctl_tic), read_store("control_fetched"))[[1]]
stored_ctl <- as.data.frame(nanoparquet::read_parquet(file.path(data_root, "data", "controls.parquet")))
stored_cal_pq <- as.data.frame(nanoparquet::read_parquet(file.path(data_root, "data", "calibration.parquet")))

base_cfg <- stage_cfg(CONFIG, CONFIG_STAGES$calibrate)
stopifnot(identical(base_cfg$bls_period_grid, "autoperiod"), # the default has not changed
          identical(base_cfg$bls_grid_oversample, 3), identical(base_cfg$bls_grid_density, 1),
          identical(base_cfg$bls_top_n, 3L))
arm_cfg <- function(grid, os = base_cfg$bls_grid_oversample) {
  cfg <- base_cfg
  cfg$bls_period_grid <- grid
  cfg$bls_grid_oversample <- os
  cfg
}
ARMS <- list(autoperiod = arm_cfg("autoperiod"), twopass = arm_cfg("twopass"),
             ofir = arm_cfg("ofir", 3), ofir_coarse = arm_cfg("ofir", 0.02))

# ---- the designs -----------------------------------------------------------------------
cfg_design <- stage_cfg(CONFIG, CONFIG_STAGES$inject_design)
design_rebuilt <- as.data.frame(injection_design(summary_tbl, cfg_design))
design_same <- isTRUE(all.equal(design_rebuilt, design_orig, check.attributes = FALSE))
cfg_fresh <- cfg_design
cfg_fresh$inj_seed <- FRESH_SEED
design_fresh <- as.data.frame(injection_design(summary_tbl, cfg_fresh))
stopifnot(nrow(design_fresh) == nrow(design_orig), nrow(design_fresh) == 300L,
          length(unique(design_fresh$tic_id)) == 100L)
overlap <- length(intersect(design_fresh$tic_id, design_orig$tic_id))
msg("fresh design seed ", FRESH_SEED, ": 300 rows, ", overlap, " of 100 stars also in the original design")
wr(design_fresh, "design")
if (SMOKE) {
  design_orig <- head(design_orig, 8L)
  design_fresh <- head(design_fresh, 8L)
}
lcs_orig <- split_injection_lcs(cadences, design_orig)
lcs_fresh <- split_injection_lcs(cadences, design_fresh)

# ---- workers ---------------------------------------------------------------------------
cl <- parallel::makeCluster(N_WORKERS)
parallel::clusterExport(cl, "root", envir = globalenv())
invisible(parallel::clusterEvalQ(cl, {
  setwd(root)
  source("config.R")
  for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
  NULL
}))
inj_task <- function(task, cfg) run_injection_row(task$row, task$lc, cfg)
run_arm <- function(design, lcs, arm) {
  tasks <- lapply(seq_len(nrow(design)), function(i) list(row = design[i, , drop = FALSE], lc = lcs[[i]]))
  t0 <- proc.time()[["elapsed"]]
  res <- dplyr::bind_rows(parallel::parLapplyLB(cl, tasks, inj_task, cfg = ARMS[[arm]]))
  list(res = res, wall = proc.time()[["elapsed"]] - t0)
}
walls <- list()
inj <- list()
go <- function(set, design, lcs, arm) {
  msg("injection-recovery, set ", set, ", arm ", arm)
  r <- run_arm(design, lcs, arm)
  walls[[paste(set, arm)]] <<- r$wall
  inj[[paste(set, arm)]] <<- dplyr::mutate(r$res, set = set, arm = arm, row = dplyr::row_number())
}

# ---- R0: this branch's code reproduces the stored run on the ORIGINAL design ------------
go("original", design_orig, lcs_orig, "autoperiod")
orig_auto <- inj[["original autoperiod"]]
cfg_cal <- base_cfg
new_cal <- calibration_table(summary_tbl, cadences,
                             orig_auto[, c("kind", "tic_id", "inj_period", "inj_depth", "best_period", "best_snr",
                                           "recovered", "recovered_alias", "seconds")], cfg_cal)
shared <- setdiff(intersect(names(new_cal), names(stored_cal)), "seconds")
col_same <- vapply(shared, function(cn) {
  a <- new_cal[[cn]]
  b <- stored_cal[[cn]]
  if (is.numeric(a) && is.numeric(b)) isTRUE(all.equal(as.numeric(a), as.numeric(b), tolerance = 1e-9, check.attributes = FALSE))
  else identical(as.vector(a), as.vector(b))
}, logical(1))
inj_rows <- new_cal$kind == "injection_recovery"
binned_of <- function(cad) {
  prepare_binned(cad, base_cfg$bin_minutes, base_cfg$seg_gap_days, base_cfg$seg_min_points,
                 base_cfg$seg_edge_trim_days)
}
ctl_b <- binned_of(ctl_item$cadences)
ctl <- dplyr::bind_rows(lapply(names(ARMS), function(arm) {
  cfg <- ARMS[[arm]]
  sig <- bls_search(ctl_b$time, ctl_b$flux, ctl_b$err, cfg, top_n = cfg$bls_top_n)
  v <- control_verdict(sig, "ok", claims$claimed_period_days[1], CONFIG$inj_tolerance, CONFIG$control_alias_factors)
  dplyr::bind_cols(tibble::tibble(arm = arm, verdict = v$verdict, matched_rank = v$matched_rank,
                                  match_factor = v$match_factor), sig[, c("rank", "period", "snr")])
}))
wr(ctl, "control")
rank_of <- function(arm) ctl$matched_rank[ctl$arm == arm][1]
same_rank <- identical(as.integer(stored_ctl$matched_rank[stored_ctl$tic_id == ctl_tic]), as.integer(rank_of("autoperiod")))
harness <- tibble::tibble(
  check = c("injection_design() with the original seed reproduces the stored inj_design",
            "stored calibration columns identical to the rerun (every column but seconds and recovered_alias, all 1,000+ rows)",
            "rerun injection rows: recovered flags identical to the stored ones (300 rows)",
            "rerun injection rows: best periods equal (1e-9)",
            "stored calibration.parquet recovered flags equal the store's calibration (injection rows)",
            "the new column is the only new column", "control matched rank equals the stored one"),
  state = c(design_same, all(col_same),
            identical(as.logical(orig_auto$recovered), as.logical(stored_cal$recovered[inj_rows])),
            isTRUE(all.equal(orig_auto$best_period, stored_cal$best_period[inj_rows], tolerance = 1e-9)),
            identical(as.logical(stored_cal_pq$recovered[stored_cal_pq$kind == "injection_recovery"]),
                      as.logical(stored_cal$recovered[stored_cal$kind == "injection_recovery"])),
            identical(setdiff(names(new_cal), names(stored_cal)), "recovered_alias"), same_rank)
)
print(as.data.frame(harness))
harness_ok <- all(harness$state)
wr(harness, "harness")
wr(tibble::tibble(column = names(col_same), identical_to_stored = unname(col_same)), "harness_columns")

# ---- the arms on both sets ----------------------------------------------------------------
go("original", design_orig, lcs_orig, "twopass") # context: V1 of amendment 1b was designed on these rows
go("fresh", design_fresh, lcs_fresh, "autoperiod")
go("fresh", design_fresh, lcs_fresh, "twopass")
go("fresh", design_fresh, lcs_fresh, "ofir")
go("fresh", design_fresh, lcs_fresh, "ofir_coarse")
injection <- dplyr::bind_rows(inj)
injection$outcome <- injection_outcome(injection$recovered, injection$recovered_alias)
wr(injection[, c("set", "arm", "row", "tic_id", "inj_period", "inj_depth", "best_period", "best_snr",
                 "recovered", "recovered_alias", "outcome", "seconds")], "injection")

depths <- sort(unique(design_fresh$depth))
pairs <- unique(injection[, c("set", "arm")])
counts <- dplyr::bind_rows(lapply(seq_len(nrow(pairs)), function(k) {
  d <- injection[injection$set == pairs$set[k] & injection$arm == pairs$arm[k], ]
  dplyr::bind_cols(tibble::tibble(set = pairs$set[k], arm = pairs$arm[k]), injection_counts(d))
}))
print(as.data.frame(counts))
wr(counts, "recovery")
rec <- function(set, arm) counts$recovered[counts$set == set & counts$arm == arm & !is.na(counts$depth)]

# V1 reproduced by the pipeline's own "twopass" setting on the 300 rows it was designed on
v1_stored <- utils::read.csv("plans/harmonic_tie_recovery.csv", stringsAsFactors = FALSE)
v1_stored <- v1_stored[v1_stored$arm == "V1" & !is.na(v1_stored$depth), "recovered"]
v1_same <- identical(as.integer(rec("original", "twopass")), as.integer(v1_stored))

# rows that change category between autoperiod and twopass (fresh set)
fa <- injection[injection$set == "fresh" & injection$arm == "autoperiod", ]
ft <- injection[injection$set == "fresh" & injection$arm == "twopass", ]
changed <- tibble::tibble(row = fa$row, tic_id = fa$tic_id, inj_period = fa$inj_period, inj_depth = fa$inj_depth,
                          outcome_autoperiod = fa$outcome, outcome_twopass = ft$outcome,
                          period_autoperiod = fa$best_period, period_twopass = ft$best_period,
                          snr_autoperiod = fa$best_snr, snr_twopass = ft$best_snr)
changed <- changed[changed$outcome_autoperiod != changed$outcome_twopass, ]
print(as.data.frame(changed))
wr(changed, "changed_rows")
both <- fa$recovered & ft$recovered
snr_cmp <- tibble::tibble(quantity = c("fresh rows recovered by both", "median SNR ratio twopass / autoperiod"),
                          value = c(sum(both), stats::median(ft$best_snr[both] / fa$best_snr[both])))
wr(snr_cmp, "snr")

# ---- speed: six curves, serial, interleaved, alternating order -------------------------------
parallel::stopCluster(cl) # the timing is serial; the workers are idle anyway
tics5 <- head(unique(design_fresh$tic_id), 5L)
curves <- c(stats::setNames(lapply(tics5, function(t) binned_of(cadences[cadences$tic_id == t, ])), sprintf("star_%.0f", tics5)),
            list(control = ctl_b))
bls_seconds <- function(b, cfg) timed(bls_search(b$time, b$flux, b$err, cfg, top_n = cfg$bls_top_n))$seconds
n_periods <- function(b, cfg) {
  ap <- reticulate::import("astropy.timeseries", convert = TRUE)
  length(search_periods(ap$BoxLeastSquares(b$time, b$flux, dy = b$err), b$time, cfg))
}
load_before <- system2("uptime", stdout = TRUE)
msg("serial timing, six curves, 3 interleaved repetitions")
invisible(bls_seconds(curves[[1]], ARMS$twopass)) # warm up the python import
timing <- dplyr::bind_rows(lapply(1:3, function(rep) {
  dplyr::bind_rows(lapply(names(curves), function(nm) {
    order <- if (rep == 2L) c("twopass", "autoperiod") else c("autoperiod", "twopass")
    s <- stats::setNames(vapply(order, function(arm) bls_seconds(curves[[nm]], ARMS[[arm]]), numeric(1)), order)
    tibble::tibble(curve = nm, rep = rep, autoperiod = s[["autoperiod"]], twopass = s[["twopass"]])
  }))
}))
load_after <- system2("uptime", stdout = TRUE)
wr(timing, "timing")
speed <- timing |>
  dplyr::group_by(curve) |>
  dplyr::summarise(autoperiod_s = stats::median(autoperiod), twopass_s = stats::median(twopass), .groups = "drop")
speed <- speed[match(names(curves), speed$curve), ]
speed$time_ratio <- speed$autoperiod_s / speed$twopass_s
speed$n_periods_autoperiod <- vapply(curves, n_periods, numeric(1), cfg = ARMS$autoperiod)
speed$n_periods_ofir <- vapply(curves, n_periods, numeric(1), cfg = ARMS$ofir)
speed$n_periods_twopass <- vapply(curves, n_periods, numeric(1), cfg = ARMS$twopass)
speed$load_before <- load_before
speed$load_after <- load_after
print(as.data.frame(speed[, 1:7]), digits = 3)
wr(speed, "speed")
time_ratio <- stats::median(speed$time_ratio)

# ---- null: flipped best SNR on the declared subset, both grids ---------------------------------
ok_tics <- summary_tbl$tic_id[summary_tbl$search_status == "ok"]
null_tics <- head(ok_tics, if (SMOKE) 8L else 300L)
stored_flip <- summary_tbl$flipped_best_snr[match(null_tics, summary_tbl$tic_id)]
cl <- parallel::makeCluster(N_WORKERS)
parallel::clusterExport(cl, "root", envir = globalenv())
invisible(parallel::clusterEvalQ(cl, {
  setwd(root)
  source("config.R")
  for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
  NULL
}))
flip_task <- function(cad, cfg) {
  b <- prepare_binned(cad, cfg$bin_minutes, cfg$seg_gap_days, cfg$seg_min_points, cfg$seg_edge_trim_days)
  r <- timed(bls_search(b$time, 2 - b$flux, b$err, cfg, top_n = 1L))
  tibble::tibble(tic_id = cad$tic_id[1], flipped_snr = r$value$snr[1], flipped_period = r$value$period[1],
                 seconds = r$seconds)
}
cad_list <- lapply(null_tics, function(t) cadences[cadences$tic_id == t, , drop = FALSE])
flip_walls <- list()
flipped <- dplyr::bind_rows(lapply(c("autoperiod", "twopass"), function(arm) {
  msg("flipped search, arm ", arm)
  t0 <- proc.time()[["elapsed"]]
  r <- dplyr::bind_rows(parallel::parLapplyLB(cl, cad_list, flip_task, cfg = ARMS[[arm]]))
  flip_walls[[arm]] <<- proc.time()[["elapsed"]] - t0
  r$arm <- arm
  r
}))
parallel::stopCluster(cl)
wr(flipped, "flipped")
fl <- function(arm) flipped$flipped_snr[flipped$arm == arm]
q99 <- function(x) stats::quantile(x, 0.99, names = FALSE, type = 7)
null_tab <- tibble::tibble(
  quantity = c("stars (first 300 searched, stored order)", "99th percentile, autoperiod", "99th percentile, twopass",
               "ratio of 99th percentiles (twopass / autoperiod)", "median, autoperiod", "median, twopass",
               "paired median ratio twopass / autoperiod", "stars where twopass SNR is higher",
               "autoperiod rerun equals the stored flipped_best_snr (1e-9)"),
  value = c(length(null_tics), q99(fl("autoperiod")), q99(fl("twopass")), q99(fl("twopass")) / q99(fl("autoperiod")),
            stats::median(fl("autoperiod")), stats::median(fl("twopass")),
            stats::median(fl("twopass") / fl("autoperiod")), sum(fl("twopass") > fl("autoperiod") + 1e-9),
            as.numeric(isTRUE(all.equal(fl("autoperiod"), stored_flip, tolerance = 1e-9))))
)
print(as.data.frame(null_tab))
wr(null_tab, "null")
null_ratio <- q99(fl("twopass")) / q99(fl("autoperiod"))
harness_null_ok <- isTRUE(all.equal(fl("autoperiod"), stored_flip, tolerance = 1e-9))

# ---- the decision, then the predictions -----------------------------------------------------------
dec <- period_grid_decision(rec("fresh", "autoperiod"), rec("fresh", "twopass"), rec("fresh", "ofir_coarse"),
                            rank_of("autoperiod"), rank_of("twopass"), time_ratio, harness_ok)
decision <- dplyr::bind_rows(dec$rules, tibble::tibble(rule = "OUTCOME", state = dec$outcome))
print(as.data.frame(decision))
wr(decision, "decision")
tot <- function(set, arm) sum(rec(set, arm))
al <- function(set, arm) counts$recovered_alias[counts$set == set & counts$arm == arm & is.na(counts$depth)]
pred <- tibble::tibble(
  item = c("Q1 harness", "Q2 autoperiod strict recovered, fresh set", "Q3 twopass minus autoperiod, strict",
           "Q4 recovered_alias autoperiod / twopass", "Q5 control", "Q6 median time ratio",
           "Q7 null 99th percentile ratio", "Q8 coarse arm"),
  predicted = c("PASS: 300 of 300 flags, control rank 2", "200 to 230", "-6 to +1", "0 to 4 / 0 to 6",
                "RECOVERED at matched rank 2 for both", "4.5 to 7", "0.95 to 1.00",
                "more than 10 fewer than autoperiod"),
  observed = c(sprintf("%s; rank %s", if (harness_ok) "PASS" else "FAIL", rank_of("autoperiod")),
               as.character(tot("fresh", "autoperiod")), as.character(tot("fresh", "twopass") - tot("fresh", "autoperiod")),
               sprintf("%d / %d", al("fresh", "autoperiod"), al("fresh", "twopass")),
               sprintf("%s rank %s / %s rank %s", ctl$verdict[ctl$arm == "autoperiod"][1], rank_of("autoperiod"),
                       ctl$verdict[ctl$arm == "twopass"][1], rank_of("twopass")),
               format(time_ratio, digits = 3), format(null_ratio, digits = 3),
               sprintf("%d against %d", tot("fresh", "ofir_coarse"), tot("fresh", "autoperiod"))),
  held = c(harness_ok && identical(as.integer(rank_of("autoperiod")), 2L),
           tot("fresh", "autoperiod") >= 200 && tot("fresh", "autoperiod") <= 230,
           tot("fresh", "twopass") - tot("fresh", "autoperiod") >= -6 && tot("fresh", "twopass") - tot("fresh", "autoperiod") <= 1,
           al("fresh", "autoperiod") <= 4 && al("fresh", "twopass") <= 6,
           identical(ctl$verdict[ctl$arm == "twopass"][1], "RECOVERED") && identical(as.integer(rank_of("twopass")), 2L) &&
             identical(as.integer(rank_of("autoperiod")), 2L),
           time_ratio >= 4.5 && time_ratio <= 7, null_ratio >= 0.95 && null_ratio <= 1,
           tot("fresh", "autoperiod") - tot("fresh", "ofir_coarse") > 10)
)
print(as.data.frame(pred))
wr(pred, "prediction")
context <- tibble::tibble(
  item = c("fresh stars also in the original design", "twopass on the original 300 equals V1 of amendment 1b (39/84/91)",
           "null autoperiod rerun equals stored flipped_best_snr", "seed of the fresh design"),
  value = c(overlap, v1_same, harness_null_ok, FRESH_SEED)
)
wr(context, "context")

# ---- run log ---------------------------------------------------------------------------------------
sha <- tryCatch(system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE),
                error = function(e) NA_character_, warning = function(w) NA_character_)
now <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
mk <- function(step, n, secs) run_log_row("twopass-confirm", run_label, step, n, N_WORKERS, secs, timestamp_utc = now, git_sha = sha)
rows <- dplyr::bind_rows(c(
  lapply(names(walls), function(k) mk(paste0("injection:", sub(" ", ":", k)), 300L, sum(injection$seconds[paste(injection$set, injection$arm) == k]))),
  lapply(names(flip_walls), function(a) mk(paste0("flipped:", a), length(null_tics), sum(flipped$seconds[flipped$arm == a]))),
  list(mk("bls_serial:autoperiod", length(curves), sum(timing$autoperiod)),
       mk("bls_serial:twopass", length(curves), sum(timing$twopass)),
       mk("total_wall", NA_integer_, proc.time()[["elapsed"]] - wall0))
))
if (!SMOKE) append_run_log(rows, CONFIG$run_log_csv, CONFIG$data_dir)
if (SMOKE) message("SMOKE: output in ", out_dir)
message("OUTCOME: ", dec$outcome, " (run ", run_label, "); wrote plans/twopass_*.csv and run-log rows")
if (identical(dec$outcome, "INDETERMINATE")) quit(status = 3)
quit(status = 0)
