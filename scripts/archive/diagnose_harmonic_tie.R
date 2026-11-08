# POST HOC (plans/0018-period-grid.md, Amendment 1b): is the injected peak in a
# near-tie with its 2P harmonic, and does a two-pass search recover the loss?
# Question, prediction and rule were committed before this ran.
#
# All 300 injection rows, both grids (autoperiod, Ofir os 3): SNR within 1 % of P
# and of 2P; the two-pass variants V1 (windows around p, p/2, 2p) and V1a (around
# p only). Reads the finished store READ ONLY (inj_design, cadences,
# control_fetched) and plans/grid_loss_rows.csv (the lost rows' causes). Writes
# plans/harmonic_tie_*.csv and run-log rows (stage "harmonic-tie"). Nothing in
# the pipeline default changes.
#
# Usage: Rscript --vanilla scripts/archive/diagnose_harmonic_tie.R <targets store> [run label]
# Exit: 0 done, 2 usage, 3 INDETERMINATE (the rerun does not reproduce the stored flags).
args <- commandArgs(trailingOnly = TRUE)
if (!length(args) %in% c(1L, 2L) || !dir.exists(args[1])) {
  message("usage: diagnose_harmonic_tie.R <targets store directory> [run label]")
  quit(status = 2)
}
store <- normalizePath(args[1])
run_label <- if (length(args) == 2L) args[2] else "harmonic-tie-1"
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
suppressMessages(library(dplyr))
wall0 <- proc.time()[["elapsed"]]
wr <- function(df, name) {
  utils::write.csv(df, file.path("plans", paste0("harmonic_tie_", name, ".csv")), row.names = FALSE, na = "")
}
msg <- function(...) message("PROGRESS: ", ...)
N_WORKERS <- 6L # the dispatch's bound

inj <- utils::read.csv("plans/period_grid_injection.csv", stringsAsFactors = FALSE)
auto <- inj[inj$arm == "autoperiod", ]
auto <- auto[order(auto$row), ]
ofir <- inj[inj$arm == "ofir", ]
ofir <- ofir[order(ofir$row), ]
loss <- utils::read.csv("plans/grid_loss_rows.csv", stringsAsFactors = FALSE)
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
stopifnot(identical(cfg_ofir$bls_grid_density, 1), nrow(auto) == 300L,
          isTRUE(all.equal(auto$tic_id, design$tic_id)), isTRUE(all.equal(auto$inj_period, design$period)))
tol <- CONFIG$inj_tolerance

# ---- per row, in parallel ------------------------------------------------------------
cl <- parallel::makeCluster(N_WORKERS)
on.exit(parallel::stopCluster(cl), add = TRUE)
parallel::clusterExport(cl, c("root", "design", "lcs", "cfg_auto", "cfg_ofir", "tol"), envir = globalenv())
parallel::clusterEvalQ(cl, {
  setwd(root)
  source("config.R")
  for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
  NULL
})
row_task <- function(i) {
  b <- injected_binned(lcs[[i]], design$period[i], design$depth[i], cfg_auto)
  inj_p <- design$period[i]
  sa <- bls_spectrum(b$time, b$flux, b$err, cfg_auto)
  so <- bls_spectrum(b$time, b$flux, b$err, cfg_ofir)
  ha <- harmonic_ratio(sa, inj_p, tol)
  ho <- harmonic_ratio(so, inj_p, tol)
  v1 <- two_pass_search(b$time, b$flux, b$err, cfg_ofir, harmonics = TRUE)
  v1a <- two_pass_search(b$time, b$flux, b$err, cfg_ofir, harmonics = FALSE)
  tibble::tibble(
    row = i, s1_auto = ha[["s1"]], s2_auto = ha[["s2"]], r_auto = ha[["ratio"]],
    s1_ofir = ho[["s1"]], s2_ofir = ho[["s2"]], r_ofir = ho[["ratio"]],
    auto_best_period = sa$period[which.max(sa$power)], ofir_best_period = so$period[which.max(so$power)],
    v1_period = v1$period, v1_snr = v1$snr, v1_n_periods = v1$n_periods,
    v1a_period = v1a$period, v1a_snr = v1a$snr, v1a_n_periods = v1a$n_periods
  )
}
msg("300 rows x (autoperiod, ofir, V1, V1a) on ", N_WORKERS, " workers")
t_rows <- proc.time()[["elapsed"]]
rows <- dplyr::bind_rows(parallel::parLapplyLB(cl, seq_len(nrow(design)), row_task))
t_rows <- proc.time()[["elapsed"]] - t_rows
rows <- rows[order(rows$row), ]
rows$inj_period <- design$period
rows$inj_depth <- design$depth
rows$auto_recovered <- vapply(seq_len(300), function(i) recovered(rows$auto_best_period[i], rows$inj_period[i], tol), logical(1))
rows$ofir_recovered <- vapply(seq_len(300), function(i) recovered(rows$ofir_best_period[i], rows$inj_period[i], tol), logical(1))
rows$v1_recovered <- vapply(seq_len(300), function(i) recovered(rows$v1_period[i], rows$inj_period[i], tol), logical(1))
rows$v1a_recovered <- vapply(seq_len(300), function(i) recovered(rows$v1a_period[i], rows$inj_period[i], tol), logical(1))

# harness: the rerun reproduces the stored flags of both grids on all 300 rows
harness <- tibble::tibble(
  check = c("autoperiod rerun flags equal the stored flags (300 rows)", "ofir rerun flags equal the stored flags (300 rows)",
            "best periods equal (1e-9), both grids"),
  state = c(identical(rows$auto_recovered, as.logical(auto$recovered)), identical(rows$ofir_recovered, as.logical(ofir$recovered)),
            isTRUE(all.equal(rows$auto_best_period, auto$best_period, tolerance = 1e-9)) &&
              isTRUE(all.equal(rows$ofir_best_period, ofir$best_period, tolerance = 1e-9)))
)
print(as.data.frame(harness))
harness_ok <- all(harness$state)

# ---- H-tie ---------------------------------------------------------------------------
rows$status <- row_status(rows$auto_recovered, rows$ofir_recovered)
rows$cause <- loss$cause[match(rows$row, loss$row)]
tie <- near_tie_tests(rows)
tie_tab <- tibble::tibble(
  item = c("T1 share of C3 lost rows with r_auto >= 0.9", "T1 holds (>= 2/3)",
           "T2 autoperiod-recovered rows with r_auto < 0.8", "T2 of those, lost on the Ofir grid", "T2 holds (none lost)",
           "T3 median s1_ofir / s1_auto, lost rows", "T3 median s2_ofir / s2_auto, lost rows", "H-tie"),
  value = c(sprintf("%.3f", tie$t1_share), tie$t1, tie$t2_low_rows, tie$t2_lost_among_low, tie$t2,
            sprintf("%.3f", tie$t3_s1), sprintf("%.3f", tie$t3_s2), tie$verdict)
)
print(as.data.frame(tie_tab))
lost <- rows[rows$status == "lost", c("row", "inj_period", "inj_depth", "cause", "r_auto", "r_ofir", "s1_auto", "s2_auto", "s1_ofir", "s2_ofir")]
options(width = 220)
print(as.data.frame(lost), digits = 4)
# context: loss rate by r_auto band among autoperiod-recovered rows
rec <- rows[rows$status %in% c("lost", "both"), ]
band <- cut(rec$r_auto, c(-Inf, 0.5, 0.8, 0.9, 1, Inf), right = FALSE)
bands <- tibble::tibble(r_auto_band = levels(band), recovered_by_autoperiod = as.integer(table(band)),
                        lost_on_ofir = as.integer(table(band[rec$status == "lost"], useNA = "no")))
print(as.data.frame(bands))

# ---- V1 and V1a against the plan's R1 --------------------------------------------------
depths <- sort(unique(design$depth))
count <- function(flag) vapply(depths, function(d) sum(flag[rows$inj_depth == d]), integer(1))
arms <- list(autoperiod = rows$auto_recovered, ofir = rows$ofir_recovered, V1 = rows$v1_recovered, V1a = rows$v1a_recovered)
rec_tab <- dplyr::bind_rows(lapply(names(arms), function(a) {
  tibble::tibble(arm = a, depth = c(depths, NA), recovered = c(count(arms[[a]]), sum(arms[[a]])), of = c(rep(100L, 3), 300L))
}))
r1 <- tibble::tibble(arm = c("ofir", "V1", "V1a"),
                     R1 = vapply(c("ofir", "V1", "V1a"), function(a) {
                       s <- non_inferior_r1(count(arms[[a]]), count(arms$autoperiod))
                       if (is.na(s)) "INDETERMINATE" else if (s) "PASS" else "FAIL"
                     }, character(1)),
                     lost_vs_autoperiod = vapply(c("ofir", "V1", "V1a"), function(a) sum(arms$autoperiod & !arms[[a]]), integer(1)),
                     gained_vs_autoperiod = vapply(c("ofir", "V1", "V1a"), function(a) sum(!arms$autoperiod & arms[[a]]), integer(1)))
print(as.data.frame(rec_tab))
print(as.data.frame(r1))
npd <- tibble::tibble(quantity = c("median trial periods, V1", "median trial periods, V1a"),
                      value = c(stats::median(rows$v1_n_periods), stats::median(rows$v1a_n_periods)))
print(as.data.frame(npd))

# ---- cost on the six stars of the plan, serial, 3 repetitions, interleaved ------------
msg("serial timing, six curves")
claims <- read_control_claims(CONFIG$control_claims_file)
ctl_item <- Filter(function(x) identical(x$manifest$tic_id, claims$tic_id[1]),
                   targets::tar_read(control_fetched, store = store))[[1]]
tics5 <- head(unique(design$tic_id), 5L)
binned_of <- function(cad) {
  prepare_binned(cad, base_cfg$bin_minutes, base_cfg$seg_gap_days, base_cfg$seg_min_points, base_cfg$seg_edge_trim_days)
}
curves <- c(stats::setNames(lapply(tics5, function(t) binned_of(cadences[cadences$tic_id == t, ])), sprintf("star_%.0f", tics5)),
            list(control = binned_of(ctl_item$cadences)))
secs <- function(expr) {
  t0 <- proc.time()[["elapsed"]]
  force(expr)
  proc.time()[["elapsed"]] - t0
}
invisible(two_pass_search(curves[[1]]$time, curves[[1]]$flux, curves[[1]]$err, cfg_ofir)) # warm up
timing <- dplyr::bind_rows(lapply(1:3, function(rep) {
  dplyr::bind_rows(lapply(names(curves), function(nm) {
    b <- curves[[nm]]
    tibble::tibble(curve = nm, rep = rep,
                   autoperiod = secs(bls_search(b$time, b$flux, b$err, cfg_auto, top_n = 1L)),
                   ofir = secs(bls_search(b$time, b$flux, b$err, cfg_ofir, top_n = 1L)),
                   V1 = secs(two_pass_search(b$time, b$flux, b$err, cfg_ofir, harmonics = TRUE)))
  }))
}))
cost <- timing |>
  dplyr::group_by(curve) |>
  dplyr::summarise(autoperiod_s = stats::median(autoperiod), ofir_s = stats::median(ofir), v1_s = stats::median(V1),
                   .groups = "drop") |>
  dplyr::mutate(time_ratio_auto_over_v1 = autoperiod_s / v1_s, v1_over_ofir = v1_s / ofir_s)
print(as.data.frame(cost), digits = 3)
v1_ratio <- stats::median(cost$time_ratio_auto_over_v1)
cat(sprintf("median over six stars: autoperiod / V1 = %.1f (R3 needs >= %g)\n", v1_ratio, PERIOD_GRID_RULE$min_time_ratio))

wr(rows, "rows")
wr(harness, "harness")
wr(tie_tab, "tie")
wr(bands, "bands")
wr(rec_tab, "recovery")
wr(r1, "r1")
wr(cost, "cost")
sha <- tryCatch(system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE),
                error = function(e) NA_character_, warning = function(w) NA_character_)
now <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
append_run_log(dplyr::bind_rows(
  run_log_row("harmonic-tie", run_label, "rows:autoperiod+ofir+V1+V1a", 300L, N_WORKERS, t_rows, timestamp_utc = now, git_sha = sha),
  run_log_row("harmonic-tie", run_label, "total_wall", NA_integer_, N_WORKERS, proc.time()[["elapsed"]] - wall0,
              timestamp_utc = now, git_sha = sha)),
  CONFIG$run_log_csv, CONFIG$data_dir)
if (!harness_ok) {
  message("INDETERMINATE: the rerun does not reproduce the stored flags")
  quit(status = 3)
}
quit(status = 0)
