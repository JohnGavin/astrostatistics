# Why do injections that autoperiod recovers drop on the Ofir grid?
# (plans/0018-period-grid.md, Amendment 1; ISSUES.md #3.) The categories, their
# order and the decision rule were committed before this ran; the logic is
# R/grid_loss.R (tested).
#
# Reads the committed plans/period_grid_injection.csv (the 300 stored rows of
# each arm) and, READ ONLY, the finished pipeline store for `inj_design` and
# `cadences`. For each row lost (autoperiod recovers, Ofir os 3 does not) and
# each row gained it rebuilds the injected binned light curve exactly as the
# injection test did and runs BLS on both grids. Writes plans/grid_loss_*.csv and
# run-log rows (stage "grid-loss").
#
# Usage: Rscript --vanilla scripts/archive/diagnose_grid_loss.R <targets store> [run label]
# Exit: 0 done, 2 usage, 3 INDETERMINATE (the rerun does not reproduce the stored
# flags, or no leading cause by the plan's rule is still written, exit 0 for that).
args <- commandArgs(trailingOnly = TRUE)
if (!length(args) %in% c(1L, 2L) || !dir.exists(args[1])) {
  message("usage: diagnose_grid_loss.R <targets store directory> [run label]")
  quit(status = 2)
}
store <- normalizePath(args[1])
run_label <- if (length(args) == 2L) args[2] else "grid-loss-1"
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
suppressMessages(library(dplyr))
wall0 <- proc.time()[["elapsed"]]
wr <- function(df, name) {
  utils::write.csv(df, file.path("plans", paste0("grid_loss_", name, ".csv")), row.names = FALSE, na = "")
}
msg <- function(...) message("PROGRESS: ", ...)

inj <- utils::read.csv("plans/period_grid_injection.csv", stringsAsFactors = FALSE)
arm_flags <- function(a) {
  d <- inj[inj$arm == a, ]
  d[order(d$row), ]
}
auto <- arm_flags("autoperiod")
ofir <- arm_flags("ofir")
stopifnot(nrow(auto) == 300L, identical(auto$row, ofir$row))

# ---- 1. which rows, at each oversampling --------------------------------------------
st3 <- row_status(auto$recovered, ofir$recovered)
st1 <- row_status(auto$recovered, arm_flags("ofir_os1")$recovered)
st10 <- row_status(auto$recovered, arm_flags("ofir_os10")$recovered)
counts <- dplyr::bind_rows(lapply(list(os1 = st1, os3 = st3, os10 = st10), function(s) {
  tibble::tibble(lost = sum(s == "lost"), gained = sum(s == "gained"), net = sum(s == "lost") - sum(s == "gained"))
}), .id = "arm")
overlap <- tibble::tibble(
  quantity = c("lost at os 3", "lost at os 1, 3 and 10", "lost at os 3 and 10", "lost at os 3 and 1",
               "lost at os 3 only", "lost at os 10 not at os 3", "gained at os 3 and 10 and 1"),
  rows = c(sum(st3 == "lost"), sum(st1 == "lost" & st3 == "lost" & st10 == "lost"),
           sum(st3 == "lost" & st10 == "lost"), sum(st3 == "lost" & st1 == "lost"),
           sum(st3 == "lost" & st1 != "lost" & st10 != "lost"), sum(st10 == "lost" & st3 != "lost"),
           sum(st3 == "gained" & st1 == "gained" & st10 == "gained"))
)
print(as.data.frame(counts))
print(as.data.frame(overlap))
wr(counts, "counts")
wr(overlap, "overlap")

# ---- 2. rebuild each row's injected binned curve (read only from the store) ---------
design <- as.data.frame(targets::tar_read(inj_design, store = store))
cadences <- targets::tar_read(cadences, store = store)
lcs <- split_injection_lcs(cadences, design)
base_cfg <- stage_cfg(CONFIG, CONFIG_STAGES$calibrate)
cfg_of <- function(grid, os = base_cfg$bls_grid_oversample) {
  cfg <- base_cfg
  cfg$bls_period_grid <- grid
  cfg$bls_grid_oversample <- os
  cfg
}
cfg_auto <- cfg_of("autoperiod")
cfg_ofir <- cfg_of("ofir", 3)
stopifnot(identical(cfg_ofir$bls_grid_density, 1))
aligned <- isTRUE(all.equal(auto$tic_id, design$tic_id)) && isTRUE(all.equal(auto$inj_period, design$period)) &&
  isTRUE(all.equal(auto$inj_depth, design$depth))
if (!aligned) {
  message("INDETERMINATE: the stored injection rows do not align with the store's inj_design")
  quit(status = 3)
}
msg("rebuilding 300 injected curves")
bins <- lapply(seq_len(nrow(design)), function(i) {
  injected_binned(lcs[[i]], design$period[i], design$depth[i], base_cfg)
})
rows_all <- tibble::tibble(
  row = seq_len(nrow(design)), tic_id = design$tic_id, inj_period = design$period, inj_depth = design$depth,
  status_os1 = st1, status_os3 = st3, status_os10 = st10,
  baseline_days = vapply(bins, function(b) diff(range(b$time)), numeric(1)),
  n_points = vapply(bins, function(b) length(b$time), numeric(1)),
  auto_snr = auto$best_snr, ofir_snr = ofir$best_snr,
  auto_best_period = auto$best_period, ofir_best_period = ofir$best_period
)
baseline_p10 <- stats::quantile(rows_all$baseline_days[rows_all$status_os3 == "both"], 0.1, names = FALSE)

# ---- 3. both spectra on every lost and gained row ----------------------------------
todo <- which(st3 %in% c("lost", "gained"))
msg("BLS on both grids for ", length(todo), " rows (", sum(st3 == "lost"), " lost, ", sum(st3 == "gained"), " gained)")
tol <- CONFIG$inj_tolerance
mask <- base_cfg$peak_mask_frac
one <- function(i) {
  b <- bins[[i]]
  sa <- bls_spectrum(b$time, b$flux, b$err, cfg_auto)
  so <- bls_spectrum(b$time, b$flux, b$err, cfg_ofir)
  inj_p <- design$period[i]
  wa <- window_peak(sa$period, sa$snr, inj_p, tol)
  wo <- window_peak(so$period, so$snr, inj_p, tol)
  pa <- peaks_and_runner(sa, inj_p, 5L, mask, tol)
  po <- peaks_and_runner(so, inj_p, 5L, mask, tol)
  best_a <- sa$period[which.max(sa$power)]
  best_o <- so$period[which.max(so$power)]
  list(
    row = tibble::tibble(
      row = i, status = st3[i], tic_id = design$tic_id[i], inj_period = inj_p, inj_depth = design$depth[i],
      baseline_days = rows_all$baseline_days[i], grid_min = min(so$period), grid_max = max(so$period),
      n_grid_auto = nrow(sa), n_grid_ofir = nrow(so),
      rel_step_auto = local_rel_step(sa$period, inj_p), rel_step_ofir = local_rel_step(so$period, inj_p),
      sig_snr_auto = wa$snr, sig_period_auto = wa$period, sig_snr_ofir = wo$snr, sig_period_ofir = wo$period,
      auto_best_period = best_a, auto_best_snr = max(sa$snr[which.max(sa$power)]),
      ofir_best_period = best_o, ofir_best_snr = so$snr[which.max(so$power)],
      auto_runner_snr = pa$runner_snr, auto_runner_period = pa$runner_period,
      ofir_runner_snr = po$runner_snr, ofir_runner_period = po$runner_period,
      rerun_auto_recovered = recovered(best_a, inj_p, tol), rerun_ofir_recovered = recovered(best_o, inj_p, tol)
    ),
    peaks = dplyr::bind_rows(
      dplyr::mutate(pa$peaks[, c("rank", "period", "snr", "duration", "depth")], grid = "autoperiod", row = i),
      dplyr::mutate(po$peaks[, c("rank", "period", "snr", "duration", "depth")], grid = "ofir", row = i)
    )
  )
}
res <- lapply(todo, one)
det <- dplyr::bind_rows(lapply(res, `[[`, "row"))
peaks <- dplyr::bind_rows(lapply(res, `[[`, "peaks"))
det$baseline_p10 <- baseline_p10

# harness: the rerun must give the stored flags and best periods on every row run
stored_a <- auto[det$row, ]
stored_o <- ofir[det$row, ]
harness <- tibble::tibble(
  check = c("autoperiod rerun flags equal the stored flags", "ofir rerun flags equal the stored flags",
            "best periods equal (1e-9), both grids"),
  state = c(identical(det$rerun_auto_recovered, as.logical(stored_a$recovered)),
            identical(det$rerun_ofir_recovered, as.logical(stored_o$recovered)),
            isTRUE(all.equal(det$auto_best_period, stored_a$best_period, tolerance = 1e-9)) &&
              isTRUE(all.equal(det$ofir_best_period, stored_o$best_period, tolerance = 1e-9)))
)
print(as.data.frame(harness))
harness_ok <- all(harness$state)

# ---- 4. classify the lost rows, decide ---------------------------------------------
lost <- det[det$status == "lost", ]
lost$cause <- vapply(seq_len(nrow(lost)), function(k) classify_lost(lost[k, ]), character(1))
det$cause <- NA_character_
det$cause[match(lost$row, det$row)] <- lost$cause
lc <- leading_cause(lost$cause)
cause_tab <- tibble::tibble(cause = names(lc$counts), rows = as.integer(lc$counts), share = as.integer(lc$counts) / lc$n)
verdict <- if (!harness_ok) "INDETERMINATE (the rerun does not reproduce the stored flags)" else lc$verdict
print(as.data.frame(cause_tab))
cat("LEADING CAUSE (plan's rule, two thirds of lost rows):", verdict, "; largest:", lc$largest,
    sprintf("(%d of %d)\n", max(lc$counts), lc$n))
options(width = 220)
print(as.data.frame(lost[, c("row", "inj_period", "inj_depth", "baseline_days", "sig_snr_auto", "sig_snr_ofir",
                             "auto_runner_snr", "ofir_best_period", "ofir_best_snr", "cause")]), digits = 4)

# group-level context for C1, C2, C5 (reported, not used by the rule)
lo <- lost$inj_period
ctx <- tibble::tibble(
  quantity = c("lost rows within 10% of an edge of the injected range (1 or 10 d)",
               "expected share if uniform in 1 to 10 d",
               "median baseline of lost rows (d)", "10th percentile baseline of rows recovered by both (d)",
               "median relative grid step at the injected period, autoperiod", "median relative grid step, ofir os 3",
               "median ofir/auto SNR within 1% of injection, lost rows", "lost rows at depth 0.001 / 0.003 / 0.01"),
  value = c(sprintf("%d of %d", sum(lo < 1.9 | lo > 9.1), nrow(lost)), sprintf("%.2f", 2 * 0.9 / 9),
            sprintf("%.1f", stats::median(lost$baseline_days)), sprintf("%.1f", baseline_p10),
            sprintf("%.2e", stats::median(det$rel_step_auto)), sprintf("%.2e", stats::median(det$rel_step_ofir)),
            sprintf("%.3f", stats::median(lost$sig_snr_ofir / lost$sig_snr_auto)),
            paste(table(factor(lost$inj_depth, levels = sort(unique(design$depth)))), collapse = " / "))
)
print(as.data.frame(ctx))
wr(det, "rows")
wr(peaks, "peaks")
wr(cause_tab, "causes")
wr(ctx, "context")
wr(harness, "harness")
wr(tibble::tibble(item = c("verdict", "largest", "lost", "gained", "harness_ok"),
                  value = c(verdict, lc$largest, sum(st3 == "lost"), sum(st3 == "gained"), harness_ok)), "verdict")

sha <- tryCatch(system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE),
                error = function(e) NA_character_, warning = function(w) NA_character_)
now <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
append_run_log(run_log_row("grid-loss", run_label, "diagnose", length(todo), 1L,
                           proc.time()[["elapsed"]] - wall0, timestamp_utc = now, git_sha = sha),
               CONFIG$run_log_csv, CONFIG$data_dir)
if (!harness_ok) quit(status = 3)
quit(status = 0)
