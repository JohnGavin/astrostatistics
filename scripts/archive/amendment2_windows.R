# Amendment 2 of plans/0022-flipped-tail.md, step 2: the windows. The cohorts TOP2 (flipped SNR ranks
# 101 to 200) and CTRL2 (200 fresh random stars) are chosen by R/asteroid_limit.R, their light curves
# are read from the HOSTED per-star files (one range request each, cached in data/flipped_tail/, as in
# scripts/archive/diagnose_flipped_tail.R; nothing is uploaded), and the flipped search is re-run exactly as in
# the first diagnosis to find each star's dominant flipped event. No ephemeris is read here.
# Writes plans/flipped_tail_a2_stars.csv (one row per star); the gate table is a target of _targets_flipped_tail.R.
#
# Usage: Rscript --vanilla scripts/archive/amendment2_windows.R
# Exit: 0 done, 3 INDETERMINATE (the read-and-reproduce gate of the plan failed).
t_start <- proc.time()[["elapsed"]]
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
suppressMessages(library(dplyr))
msg <- function(...) message("PROGRESS: ", ...)

# every setting comes from config.R (CONFIG_FLIPPED_TAIL); nothing is typed here
P <- CONFIG_FLIPPED_TAIL
CORE <- P$ft_core
SVC <- P$ft_service
A2 <- P$ft_a2
FL <- P$ft_files
SKIP <- A2$skip # the first ones by flipped SNR are the cohort of Amendment 1
N_TOP <- A2$n_top
N_CTRL <- A2$n_ctrl
SEED <- A2$seed # the first controls used the seed of the first diagnosis

cfg <- P
cfg_search <- stage_cfg(cfg, SEARCH_KEYS)
cfg_source <- stage_cfg(cfg, CONFIG_STAGES_CCD_SEARCH$source)
cfg_results <- cfg_source
cfg_results$hf_source_prefix <- cfg$hf_prefix

msg("reading the hosted results, stars and index tables")
results <- read_hosted_table(cfg_results, "results.parquet")
stars <- read_hosted_table(cfg_source, "stars.parquet")
index <- read_hosted_index(cfg_source)
stopifnot(nrow(results) == CORE$expect_results_rows, anyDuplicated(results$tic_id) == 0L)

first <- utils::read.csv(FL$stars_first, stringsAsFactors = FALSE)
coh <- ab_cohorts(results, skip = SKIP, n_top = N_TOP, n_ctrl = N_CTRL, seed = SEED, exclude = first$tic_id)
rank_all <- integer(nrow(results))
rank_all[order(-results$flipped_best_snr, results$tic_id)] <- seq_len(nrow(results)) # ties: lower tic_id first
coh$rank <- ifelse(coh$cohort == "TOP", rank_all[match(coh$tic_id, results$tic_id)], NA_integer_)
stopifnot(!any(coh$tic_id %in% first$tic_id), min(coh$rank[coh$cohort == "TOP"]) > SKIP)
top_max <- max(coh$rank[coh$cohort == "TOP"])
n_skipped <- sum(first$tic_id[first$cohort == "CTRL"] %in% results$tic_id[rank_all > SKIP & rank_all <= top_max])
msg("TOP2 ranks 101 to ", top_max, "; stars of the first controls skipped (note 2a): ", n_skipped)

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

one_star <- function(tic, cohort, rank) {
  r <- results[match(tic, results$tic_id), ]
  s <- stars[match(tic, stars$tic_id), ]
  empty <- tibble::tibble(tic_id = tic, cohort = cohort, rank = rank, read_ok = FALSE, note = NA_character_,
                          ra = s$ra, dec = s$dec, tessmag = s$tessmag)
  cad <- get_cadences(tic)
  if (inherits(cad, "error")) {
    empty$note <- ccd_search_safe_message(conditionMessage(cad))
    return(empty)
  }
  cad <- cad[order(cad$time), , drop = FALSE]
  b <- ft_prepare(cad, cfg_search)$binned
  fl <- ft_flipped_events(b, cfg_search)
  rep <- ft_reproduces(r$flipped_best_snr, r$flipped_best_period, fl$peak$snr, fl$peak$period, CORE$reproduce_tol)
  d <- fl$dominant
  ev <- fl$events
  centre <- if (is.na(d)) NA_real_ else ev$time[d]
  tibble::tibble(
    tic_id = tic, cohort = cohort, rank = rank, read_ok = TRUE, note = NA_character_,
    ra = s$ra, dec = s$dec, tessmag = s$tessmag, n_binned = nrow(b),
    stored_flipped_snr = r$flipped_best_snr, new_flipped_snr = fl$peak$snr,
    rel_diff_snr = rep$rel_diff_snr, rel_diff_period = rep$rel_diff_period, reproduced = rep$reproduced,
    flip_duration = fl$peak$duration, flip_depth = fl$peak$depth, n_events_data = sum(ev$n_in > 0L),
    dom_time = centre, dom_snr = if (is.na(d)) NA_real_ else ev$snr[d],
    noise_ppm = r$noise_ppm, sigma_bls = stats::median(b$err), # what the search divides by (flux median is 1)
    err_ratio = stats::median(b$err) / robust_sd(b$flux)
  )
}

msg("reading and re-running the flipped search on ", nrow(coh), " stars")
t_read <- proc.time()[["elapsed"]]
rows <- vector("list", nrow(coh))
for (i in seq_len(nrow(coh))) {
  rows[[i]] <- one_star(coh$tic_id[i], coh$cohort[i], coh$rank[i])
  if (i %% 25L == 0L) msg(i, " of ", nrow(coh), " stars (", round(proc.time()[["elapsed"]] - t_read), " s)")
}
rows <- dplyr::bind_rows(rows)

good <- rows$read_ok & rows$reproduced %in% TRUE & is.finite(rows$dom_time) & is.finite(rows$sigma_bls)
n_top <- sum(good & rows$cohort == "TOP")
n_ctrl <- sum(good & rows$cohort == "CTRL")
gate <- tibble::tibble(item = c("TOP2 read and reproduced", "TOP2 needed", "CTRL2 read and reproduced", "CTRL2 needed",
                                "largest relative SNR difference among reproduced", "stars not read"),
                       value = c(n_top, CORE$gate_top_min, n_ctrl, CORE$gate_ctrl_min, max(rows$rel_diff_snr[good], na.rm = TRUE), sum(!rows$read_ok)))
gate_ok <- n_top >= CORE$gate_top_min && n_ctrl >= CORE$gate_ctrl_min
print(as.data.frame(gate))
utils::write.csv(rows, FL$stars_a2, row.names = FALSE, na = "")
# plans/flipped_tail_a2_gate.csv is a target of _targets_flipped_tail.R (ev_a2_gate), computed from the table above

secs <- proc.time()[["elapsed"]] - t_start
cache_files <- list.files(cache_dir, pattern = "^cad_.*\\.rds$", full.names = TRUE)
cache_files <- cache_files[sub("^cad_([0-9]+)\\.rds$", "\\1", basename(cache_files)) %in% sprintf("%.0f", coh$tic_id)]
append_run_log(run_log_row("flipped-a2", paste0("a2-windows-", format(Sys.time(), "%Y%m%dT%H%M%S", tz = "UTC")), "read_and_flipped_search",
                           nrow(coh), 1L, secs, bytes_in = sum(file.size(cache_files)),
                           bytes_out = file.size(FL$stars_a2),
                           timestamp_utc = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
                           git_sha = substr(system2("git", c("rev-parse", "HEAD"), stdout = TRUE), 1, 12)),
               CONFIG$run_log_csv, CONFIG$data_dir)
cat("GATE:", if (gate_ok) "passed" else "FAILED", "\n")
quit(status = if (gate_ok) 0L else 3L)
