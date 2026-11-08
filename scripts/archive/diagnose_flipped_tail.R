# Why is the flipped tail heavy at CCD scale? (plans/0022-flipped-tail.md, ISSUES #24.)
# The hypotheses, measurements and decision rule were committed before this ran; the logic
# is R/flipped_tail.R (tested). Reads only HOSTED files (results.parquet of the search,
# stars.parquet, star_index.parquet and per-star range reads of the shards; nothing is
# uploaded) and, when readable, main's targets store for a cross-check of the results table.
# Writes plans/flipped_tail_*.csv; cadences of the cohort stars are cached in data/flipped_tail/.
#
# Usage: Rscript --vanilla scripts/archive/diagnose_flipped_tail.R [targets store of the ccd_search project;
# default _targets_ccd_search in the project folder; a missing store makes that one check INDETERMINATE]
# Exit: 0 done (the verdict is in plans/flipped_tail_verdicts.csv), 3 INDETERMINATE (the gate).
args <- commandArgs(trailingOnly = TRUE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
suppressMessages(library(dplyr))
msg <- function(...) message("PROGRESS: ", ...)
# every setting of the #24 work comes from config.R (CONFIG_FLIPPED_TAIL); nothing is typed here
P <- CONFIG_FLIPPED_TAIL
CORE <- P$ft_core
SVC <- P$ft_service
FL <- P$ft_files
wr <- function(df, name) {
  utils::write.csv(df, ev_out(FL$plans_dir, name), row.names = FALSE, na = "")
}
store <- if (length(args) == 1L) args[1] else FL$ccd_store

cfg <- P
cfg_search <- stage_cfg(cfg, SEARCH_KEYS)
cfg_source <- stage_cfg(cfg, CONFIG_STAGES_CCD_SEARCH$source)
cfg_results <- cfg_source
cfg_results$hf_source_prefix <- cfg$hf_prefix # the folder that holds results.parquet

# ---- tables -------------------------------------------------------------------------------
msg("reading the hosted results, stars and index tables")
results <- read_hosted_table(cfg_results, "results.parquet")
stars <- read_hosted_table(cfg_source, "stars.parquet")
index <- read_hosted_index(cfg_source)
stopifnot(nrow(results) == CORE$expect_results_rows, anyDuplicated(results$tic_id) == 0L)

store_check <- if (dir.exists(store)) {
  sr <- as.data.frame(targets::tar_read(search_results, store = store))
  m <- match(results$tic_id, sr$tic_id)
  tibble::tibble(check = "hosted results equal main's store (rows, flipped SNR, flipped period)",
                 state = if (nrow(sr) == nrow(results) && !anyNA(m) &&
                             isTRUE(all.equal(results$flipped_best_snr, sr$flipped_best_snr[m], tolerance = P$ft_bars$float_tol)) &&
                             isTRUE(all.equal(results$flipped_best_period, sr$flipped_best_period[m], tolerance = P$ft_bars$float_tol)))
                   "PASS" else "FAIL")
} else {
  tibble::tibble(check = "hosted results equal main's store", state = "INDETERMINATE (store not readable)")
}
print(as.data.frame(store_check))

coh <- ft_cohorts(results, CORE$n_top, CORE$n_ctrl, CORE$seed)

# ---- cadences of the cohort stars (one range request each, cached) --------------------------
cache_dir <- FL$cadences
dir.create(cache_dir, recursive = TRUE, showWarnings = FALSE)
base <- ccd_search_base(cfg_source)
get_cadences <- function(tic) {
  p <- file.path(cache_dir, sprintf("cad_%.0f.rds", tic))
  if (file.exists(p)) return(readRDS(p))
  last <- NULL
  for (k in seq_len(SVC$hosted_read_tries)) {
    d <- tryCatch(read_shard_star(base, tic, index), error = function(e) e)
    if (!inherits(d, "error")) {
      saveRDS(d, p)
      return(d)
    }
    last <- d
    Sys.sleep(SVC$hosted_read_wait_s * 2^(k - 1))
  }
  last
}

one_star <- function(tic, cohort) {
  r <- results[match(tic, results$tic_id), ]
  empty <- tibble::tibble(tic_id = tic, cohort = cohort, read_ok = FALSE, note = NA_character_)
  cad <- get_cadences(tic)
  if (inherits(cad, "error")) {
    empty$note <- ccd_search_safe_message(conditionMessage(cad))
    return(list(row = empty, binned = NULL, edges = NULL))
  }
  cad <- cad[order(cad$time), , drop = FALSE]
  p <- ft_prepare(cad, cfg_search)
  b <- p$binned
  fl <- ft_flipped_events(b, cfg_search)
  rep <- ft_reproduces(r$flipped_best_snr, r$flipped_best_period, fl$peak$snr, fl$peak$period, CORE$reproduce_tol)
  d <- fl$dominant
  ev <- fl$events
  centre <- if (is.na(d)) NA_real_ else ev$time[d]
  half <- fl$peak$duration / 2
  edge_d <- if (is.na(d)) NA_real_ else ft_edge_distance(centre, p$edges)
  factor <- variable_match_factor(r$period, fl$peak$period, CONFIG$variable_flag_tol)
  row <- tibble::tibble(
    tic_id = tic, cohort = cohort, read_ok = TRUE, note = NA_character_, n_rows = nrow(cad), n_binned = nrow(b),
    stored_flipped_snr = r$flipped_best_snr, stored_flipped_period = r$flipped_best_period,
    new_flipped_snr = fl$peak$snr, new_flipped_period = fl$peak$period,
    rel_diff_snr = rep$rel_diff_snr, rel_diff_period = rep$rel_diff_period, reproduced = rep$reproduced,
    flip_t0 = fl$peak$t0, flip_duration = fl$peak$duration, flip_depth = fl$peak$depth,
    n_events_data = sum(ev$n_in > 0L), dom_time = centre,
    dom_start = if (is.na(d)) NA_real_ else centre - half, dom_end = if (is.na(d)) NA_real_ else centre + half,
    dom_snr = if (is.na(d)) NA_real_ else ev$snr[d], dom_n_in = if (is.na(d)) NA_integer_ else ev$n_in[d],
    dom_share = ft_dominant_share(ev, d), edge_dist = edge_d,
    edge_p_random = ft_edge_probability(b$time, p$edges, CORE$edge_within_days),
    real_period = r$period, real_snr = r$best_snr, noise_ppm = r$noise_ppm,
    harmonic_factor = factor, harmonic = !is.na(factor),
    err_ratio = stats::median(b$err) / robust_sd(b$flux)
  )
  list(row = row, binned = b, edges = p$edges)
}

msg("reading and re-running the flipped search on ", nrow(coh), " stars")
t0 <- proc.time()[["elapsed"]]
res <- vector("list", nrow(coh))
for (i in seq_len(nrow(coh))) {
  res[[i]] <- one_star(coh$tic_id[i], coh$cohort[i])
  if (i %% 25L == 0L) msg(i, " of ", nrow(coh), " stars (", round(proc.time()[["elapsed"]] - t0), " s)")
}
rows <- dplyr::bind_rows(lapply(res, `[[`, "row"))
curves <- lapply(res, `[[`, "binned")
ok_curve <- !vapply(curves, is.null, logical(1))
rows$ra <- stars$ra[match(rows$tic_id, stars$tic_id)]
rows$dec <- stars$dec[match(rows$tic_id, stars$tic_id)]
rows$tessmag <- stars$tessmag[match(rows$tic_id, stars$tic_id)]
msg("local density of all ", nrow(stars), " stars")
stars$density <- ft_local_density(stars$ra, stars$dec, CORE$density_radius_deg)
rows$density <- stars$density[match(rows$tic_id, stars$tic_id)]

# ---- the gate -------------------------------------------------------------------------------
good <- ok_curve & rows$read_ok & rows$reproduced %in% TRUE
n_top_read <- sum(good & rows$cohort == "TOP")
n_ctrl_read <- sum(good & rows$cohort == "CTRL")
gate <- tibble::tibble(item = c("TOP read and reproduced", "TOP needed", "CTRL read and reproduced", "CTRL needed",
                                "largest relative SNR difference among reproduced", "stars not read"),
                       value = c(n_top_read, CORE$gate_top_min, n_ctrl_read, CORE$gate_ctrl_min,
                                 max(rows$rel_diff_snr[good], na.rm = TRUE), sum(!rows$read_ok)))
gate_ok <- n_top_read >= CORE$gate_top_min && n_ctrl_read >= CORE$gate_ctrl_min
print(as.data.frame(gate))
wr(rows, "stars")
wr(gate, "gate")
wr(store_check, "store_check")

# ---- cross-star measurements ----------------------------------------------------------------
top <- which(good & rows$cohort == "TOP" & is.finite(rows$dom_start))
ctrl <- which(good & rows$cohort == "CTRL")
ctrl_curves <- curves[ctrl]
msg("overlap among ", length(top), " TOP windows (", format(CORE$overlap_n_null, big.mark = ","), " permutations)")
ov <- ft_overlap_test(rows$dom_start[top], rows$dom_end[top], curves[top], n_null = CORE$overlap_n_null, seed = ft_stream_seed(CORE, "overlap"), cell = CORE$cell_days)
rows$crowding <- NA_real_
rows$crowding[top] <- ft_window_crowding(rows$dom_start[top], rows$dom_end[top], ov$counts, ov$origin, ov$cell)
msg("c_w of the TOP windows against the CTRL stars, and ", format(CORE$cross_n_null, big.mark = ","), " random windows")
cw <- ft_cross_deviation(ctrl_curves, rows$dom_start[top], rows$dom_end[top], CORE$cw_min_stars)
rw <- ft_random_windows(ctrl_curves, rows$dom_end[top] - rows$dom_start[top], CORE$cross_n_null, ft_stream_seed(CORE, "cross"))
cw_null <- ft_cross_deviation(ctrl_curves, rw$start, rw$end, CORE$cw_min_stars)
cw_q99 <- unname(stats::quantile(cw_null, CORE$null_prob, na.rm = TRUE))
rows$c_w <- NA_real_
rows$c_w[top] <- cw
frac_c <- mean(cw[is.finite(cw)] > cw_q99)

# the CTRL cohort's own flipped events: the same statistics, for context
ctrl_dom <- ctrl[is.finite(rows$dom_start[ctrl])]
edge_ctrl_share <- mean(rows$edge_dist[ctrl_dom] <= CORE$edge_within_days)

# common-mode curve: the CTRL median standardised flux on 0.25-d cells (context, not in the rule)
span <- range(unlist(lapply(ctrl_curves, `[[`, "time")))
cell_lo <- seq(floor(span[1] / CORE$cell_days) * CORE$cell_days, span[2], by = CORE$cell_days)
common <- tibble::tibble(cell_start = cell_lo,
                         ctrl_median_z = ft_cross_deviation(ctrl_curves, cell_lo, cell_lo + CORE$cell_days, CORE$cw_min_stars),
                         n_top_windows = ft_overlap_counts(rows$dom_start[top], rows$dom_end[top], cell_lo[1],
                                                           length(cell_lo), CORE$cell_days))

# edges
top_edge <- rows[top, ]
edge_share <- mean(top_edge$edge_dist <= CORE$edge_within_days)
edge_k <- sum(top_edge$edge_dist <= CORE$edge_within_days)
edge_p <- ft_poisson_binomial_upper(edge_k, top_edge$edge_p_random)
edge_expected <- mean(top_edge$edge_p_random)

# harmonic and repeating
top_all <- which(good & rows$cohort == "TOP")
repeating <- rows$harmonic & rows$n_events_data >= CORE$harmonic_min_events
harmonic_share <- mean(repeating[top_all])
harmonic_ctrl <- mean(repeating[ctrl])

# sky, shards, population (all 35,039 stars)
pos <- match(rows$tic_id[top_all], results$tic_id)
all_ra <- stars$ra[match(results$tic_id, stars$tic_id)]
all_dec <- stars$dec[match(results$tic_id, stars$tic_id)]
msg("sky nearest-neighbour test (", format(CORE$nn_n_null, big.mark = ","), " random sets)")
nn <- ft_nn_test(all_ra, all_dec, pos, n_null = CORE$nn_n_null, seed = ft_stream_seed(CORE, "nn"), q_prob = CORE$nn_null_prob)
sh <- ft_shard_concentration(results$shard, results$flipped_best_snr, CORE$tail_cut, n_null = CORE$shard_n_null,
                             seed = ft_stream_seed(CORE, "shard"), q_prob = CORE$null_prob)
all_density <- stars$density[match(results$tic_id, stars$tic_id)]
all_mag <- stars$tessmag[match(results$tic_id, stars$tic_id)]
dr <- ft_density_ratio(all_density, results$flipped_best_snr, CORE$tail_cut, CORE$density_decile_probs)
topc <- rows[top_all, ]
ctrlc <- rows[ctrl, ]
p_mag <- suppressWarnings(stats::wilcox.test(topc$tessmag, ctrlc$tessmag)$p.value)
p_dens <- suppressWarnings(stats::wilcox.test(topc$density, ctrlc$density)$p.value)

# ---- the rule ---------------------------------------------------------------------------------
m <- list(n_top_read = n_top_read, n_ctrl_read = n_ctrl_read, S_top = ov$S, p_overlap = ov$p, frac_c = frac_c,
          edge_share = edge_share, edge_p = edge_p, edge_expected = edge_expected,
          harmonic_share = harmonic_share, nn_below_q05 = nn$observed < nn$null_q05,
          p_tessmag = p_mag, p_density = p_dens, density_ratio = dr$ratio)
verdicts <- ft_decide(m, CORE)
sup <- verdicts$hypothesis[verdicts$verdict == "SUPPORTED"]
rows$expl_H1 <- rows$cohort == "TOP" & is.finite(rows$crowding) & rows$crowding >= CORE$crowd_min & is.finite(rows$c_w) & rows$c_w > cw_q99
rows$expl_H2 <- rows$cohort == "TOP" & repeating
rows$expl_H3 <- rows$cohort == "TOP" & is.finite(rows$edge_dist) & rows$edge_dist <= CORE$edge_within_days
rows$expl_H1[is.na(rows$expl_H1)] <- FALSE
rows$expl_H3[is.na(rows$expl_H3)] <- FALSE
any_sup <- Reduce(`|`, c(list(rep(FALSE, nrow(rows))),
                         lapply(intersect(sup, c("H1", "H2", "H3")), function(h) rows[[paste0("expl_", h)]])))
explained <- sum(any_sup & rows$cohort == "TOP") / CORE$n_top
overall <- ft_overall(verdicts, explained, gate_ok, CORE$rule$overall_explained_min)

summ <- tibble::tibble(
  metric = c("n_top_windows", "S_top (max TOP stars overlapping one 0.25-d cell)", "overlap permutation p",
             "overlap null median S", "overlap null max S", "cw_null_q99", "cw_median_TOP", "cw_max_TOP",
             "frac_c", "edge_share_TOP", "edge_expected_TOP", "edge_k_TOP", "edge_p", "edge_share_CTRL",
             "repeating_harmonic_share_TOP", "repeating_harmonic_share_CTRL", "nn_observed_deg",
             "nn_null_q05_deg", "nn_p", "tail_stars_above_cut", "tail_shards", "tail_shards_null_median",
             "tail_shards_null_q05", "tail_shards_p", "p_tessmag_TOP_vs_CTRL", "p_density_TOP_vs_CTRL",
             "tail_share_sparsest_density_decile", "tail_share_densest_density_decile", "density_ratio",
             "median_tessmag_TOP", "median_tessmag_CTRL", "median_density_TOP", "median_density_CTRL",
             "median_err_ratio_TOP", "median_err_ratio_CTRL", "median_dom_share_TOP",
             "median_flip_duration_TOP", "median_flip_period_TOP", "median_n_events_data_TOP",
             "explained_share_TOP", "overall"),
  value = c(length(top), ov$S, ov$p, stats::median(ov$null_S), max(ov$null_S), cw_q99, stats::median(cw, na.rm = TRUE),
            max(cw, na.rm = TRUE), frac_c, edge_share, edge_expected, edge_k, edge_p, edge_ctrl_share,
            harmonic_share, harmonic_ctrl, nn$observed, nn$null_q05, nn$p, sh$n_tail, sh$n_shards, sh$null_median,
            sh$null_q05, sh$p, p_mag, p_dens, dr$share_sparsest, dr$share_densest, dr$ratio,
            stats::median(topc$tessmag, na.rm = TRUE), stats::median(ctrlc$tessmag, na.rm = TRUE),
            stats::median(topc$density), stats::median(ctrlc$density),
            stats::median(topc$err_ratio), stats::median(ctrlc$err_ratio), stats::median(topc$dom_share, na.rm = TRUE),
            stats::median(topc$flip_duration), stats::median(topc$new_flipped_period),
            stats::median(topc$n_events_data), explained, NA_real_)
)
summ$value <- as.character(summ$value)
summ$value[summ$metric == "overall"] <- overall
print(as.data.frame(summ))
print(as.data.frame(verdicts))
cat("OVERALL:", overall, "; TOP stars explained by a supported hypothesis:", explained, "\n")

wr(rows, "stars")
wr(summ, "summary")
wr(verdicts, "verdicts")
wr(tibble::tibble(cell_start = ov$origin + (seq_along(ov$counts) - 1L) * ov$cell, n_overlap = ov$counts), "overlap")
wr(tibble::tibble(null_S = ov$null_S), "overlap_null")
wr(tibble::tibble(tic_id = rows$tic_id[top], c_w = cw, null_q99 = cw_q99), "cross")
wr(common, "commonmode")
quit(status = if (gate_ok) 0L else 3L)
