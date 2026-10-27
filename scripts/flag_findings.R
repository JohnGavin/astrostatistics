# Cross-star findings on the undocumented QUALITY bits 29, 30 and 11 and on
# non-finite rows that pass QUALITY == 0. Reads data/quality_cadences.parquet
# and data/stars.parquet (run tar_make() first). Writes
#   plans/quality_flag_findings.csv   one row per item x metric
#   plans/quality_flag_by_camera.csv  one row per item x camera x ccd
# and prints both. It states what was measured, never what a bit means.
# Usage: Rscript --vanilla -e 'setwd("<root>"); source("scripts/flag_findings.R")'
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
if (length(this_file) == 1L) setwd(dirname(dirname(normalizePath(this_file))))
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

rd <- function(n) as.data.frame(nanoparquet::read_parquet(
  file.path(CONFIG$data_dir, paste0(n, ".parquet"))))
qc <- rd("quality_cadences")
stars <- rd("stars")
bits <- rd("quality_bits")
# cadence length from ONE star's times (pooled times repeat across stars)
cdays <- cadence_days(qc$time[qc$tic_id == qc$tic_id[1]])
cam_of <- stars[match(qc$tic_id, stars$tic_id), c("camera", "ccd")]
orbit_of <- qc[!duplicated(qc$cadenceno), c("cadenceno", "orbit")]
n_rows_star <- table(qc$tic_id)

items <- list(
  bit29 = bit_flag(qc$quality, 29),
  bit30 = bit_flag(qc$quality, 30),
  bit11 = bit_flag(qc$quality, 11),
  nonfinite_q0 = quality_valid(qc$quality) & qc$quality == 0 & !qc$finite
)

metrics <- list()
add <- function(item, section, metric, value) {
  metrics[[length(metrics) + 1L]] <<- data.frame(
    item = item, section = section, metric = metric, value = as.numeric(value))
}
by_cam <- list()

for (item in names(items)) {
  flag <- items[[item]]
  n_flag <- sum(flag)
  n_star <- length(unique(qc$tic_id[flag]))
  add(item, "rows", "rows_flagged", n_flag)
  add(item, "rows", "rows_total", nrow(qc))
  add(item, "rows", "stars_with_any", n_star)
  # cross-check against the independent per-bit accounting from fetch time
  if (startsWith(item, "bit")) {
    b <- as.integer(sub("bit", "", item))
    expect <- sum(bits$n_rows_with[bits$kind == "bit" & bits$bit == b])
    add(item, "check", "rows_flagged_minus_quality_bits", n_flag - expect)
  } else {
    expect <- sum(bits$n_rows_with[bits$kind == "nonfinite_dropped"])
    add(item, "check", "rows_flagged_minus_quality_bits", n_flag - expect)
  }

  # 1. is it the same cadence on every star?
  sh <- cadence_share(qc$cadenceno, flag)
  add(item, "sharing", "cadences_in_sector", nrow(sh))
  add(item, "sharing", "stars_per_cadence_min", min(sh$n_present))
  fl <- sh[sh$n_flagged > 0, ]
  q <- stats::quantile(fl$share, c(0.1, 0.5, 0.9), names = FALSE)
  add(item, "sharing", "share_among_flagged_cadences_q10", q[1])
  add(item, "sharing", "share_among_flagged_cadences_q50", q[2])
  add(item, "sharing", "share_among_flagged_cadences_q90", q[3])
  ss <- share_summary(sh, c(0.5, 0.9, 0.99))
  add(item, "sharing", "cadences_flagged_any", ss$n_cadences_flagged_any[1])
  for (i in seq_len(nrow(ss))) {
    t <- ss$threshold[i]
    add(item, "sharing", sprintf("cadences_share_ge_%.2f", t), ss$n_cadences_at_or_above[i])
    add(item, "sharing", sprintf("frac_flagged_rows_on_cadences_share_ge_%.2f", t),
        ss$frac_rows_on_such_cadences[i])
  }

  for (by in c("camera", "camera_ccd")) {
    grp <- if (by == "camera") cam_of$camera else paste(cam_of$camera, cam_of$ccd)
    gs <- grouped_share_summary(grp, qc$cadenceno, flag, c(0.9, 0.99))
    for (i in seq_len(nrow(gs))) {
      add(item, "sharing_within_group",
          sprintf("%s_frac_flagged_rows_on_cadences_share_ge_%.2f", by, gs$threshold[i]),
          gs$frac_rows_on_such_cadences[i])
    }
  }

  # 2. contiguous runs per star, and runs of the cross-star consensus
  runs <- flag_runs(qc$tic_id, qc$cadenceno, flag)
  runs$orbit <- orbit_of$orbit[match(runs$start, orbit_of$cadenceno)]
  add(item, "runs_per_star", "runs_total", nrow(runs))
  per_star <- table(runs$group)
  add(item, "runs_per_star", "runs_per_star_median", stats::median(as.numeric(per_star)))
  add(item, "runs_per_star", "runs_per_star_max", max(per_star))
  add(item, "runs_per_star", "run_length_cadences_median", stats::median(runs$length))
  add(item, "runs_per_star", "run_length_cadences_q90", stats::quantile(runs$length, 0.9, names = FALSE))
  add(item, "runs_per_star", "run_length_cadences_max", max(runs$length))
  add(item, "runs_per_star", "run_length_days_median", stats::median(runs$length) * cdays)
  add(item, "runs_per_star", "run_length_days_max", max(runs$length) * cdays)
  for (o in sort(unique(orbit_of$orbit))) {
    in_o <- qc$orbit == o & !is.na(qc$orbit)
    add(item, "orbit", sprintf("frac_rows_flagged_orbit_%d", o), sum(flag & in_o) / sum(in_o))
    add(item, "orbit", sprintf("runs_starting_orbit_%d", o), sum(runs$orbit == o, na.rm = TRUE))
  }
  cons <- sh[sh$share >= 0.5, ]
  cr <- flag_runs(rep(1L, nrow(cons)), cons$cadenceno, rep(TRUE, nrow(cons)))
  cr$orbit <- orbit_of$orbit[match(cr$start, orbit_of$cadenceno)]
  add(item, "consensus_runs", "runs_where_share_ge_0.50", nrow(cr))
  if (nrow(cr) > 0) {
    add(item, "consensus_runs", "consensus_run_length_cadences_median", stats::median(cr$length))
    add(item, "consensus_runs", "consensus_run_length_cadences_max", max(cr$length))
    add(item, "consensus_runs", "consensus_cadences_total", sum(cr$length))
  }

  # 3. does the per-star flagged fraction depend on camera / ccd?
  nf <- table(factor(qc$tic_id[flag], levels = names(n_rows_star)))
  frac <- data.frame(tic_id = as.numeric(names(n_rows_star)),
                     frac = as.numeric(nf) / as.numeric(n_rows_star))
  frac <- merge(frac, stars[, c("tic_id", "camera", "ccd")], by = "tic_id")
  agg <- stats::aggregate(frac ~ camera + ccd, data = frac,
                          FUN = function(x) c(n = length(x), mean = mean(x),
                                              min = min(x), max = max(x)))
  agg <- do.call(data.frame, agg)
  names(agg) <- c("camera", "ccd", "n_stars", "mean_frac", "min_frac", "max_frac")
  by_cam[[item]] <- cbind(item = item, agg)
  kw <- stats::kruskal.test(frac ~ factor(camera), data = frac)
  add(item, "camera", "kruskal_p_across_cameras", kw$p.value)
  add(item, "camera", "max_range_of_star_frac_within_camera_ccd",
      max(agg$max_frac - agg$min_frac))
  add(item, "camera", "star_frac_min", min(frac$frac))
  add(item, "camera", "star_frac_max", max(frac$frac))
  add(item, "camera", "stars_with_frac_gt_0.5", sum(frac$frac > 0.5))
}

out <- do.call(rbind, metrics)
cam <- do.call(rbind, by_cam)
utils::write.csv(out, "plans/quality_flag_findings.csv", row.names = FALSE)
utils::write.csv(cam, "plans/quality_flag_by_camera.csv", row.names = FALSE)
options(width = 200, digits = 6)
cat("cadence length (days):", cdays, "\n")
print(out, row.names = FALSE)
print(cam, row.names = FALSE)
