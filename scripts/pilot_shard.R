# One shard of the GitHub Actions shard pilot (plans/0038-actions-shard-pilot.md), as one job of the workflow matrix.
#   Rscript --vanilla scripts/pilot_shard.R --shard=<n> --phase=compute|upload|readback [--label=<label>] [--dry-run]
# compute: the guard, then the target list, the live detector check, fetch and reduce of the shard's stars, the
#          shard's files, the search of its usable stars (the functions of plans 0020 and 0021, unchanged). No token
#          is needed, and none is passed to this phase by the workflow.
# upload:  the guard, then one commit into the pilot dataset (scripts/upload_hf.sh inside nix/pilot-hf.nix) and the Hub
#          listing check. This is the only phase that gets HF_TOKEN. A shard with no usable star has nothing to upload.
# readback: the guard, then the read back of the hosted cadences file against the local one. Anonymous: the pilot
#          dataset is public, so this phase has no token.
# Each phase prints one PILOT_TIMING line (the recorder parses them). --dry-run (upload) lists what it would write.
# Exit codes: 0 the phase finished and every check passed, 1 a check failed (a mismatch, an upload that failed, a
# read back that disagrees) or the phase raised an error, 2 usage, 3 the guard refused or could not decide, or the
# token, the hf program or the Hub could not be used, or the shard has no usable star (INDETERMINATE).
args <- commandArgs(trailingOnly = TRUE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

flag <- function(name) {
  hit <- grep(paste0("^--", name, "="), args, value = TRUE)
  if (length(hit) == 0L) "" else sub(paste0("^--", name, "="), "", hit[length(hit)])
}
dry <- "--dry-run" %in% args
valued <- c("shard", "phase", "label")
bad <- args[!(args == "--dry-run" | vapply(args, function(a) any(startsWith(a, paste0("--", valued, "="))), logical(1)))]
cfg <- CONFIG_PILOT
shard <- pilot_whole_number(flag("shard"))
phase <- flag("phase")
label <- if (nzchar(flag("label"))) flag("label") else cfg$pilot_label
if (length(bad) > 0L || is.na(shard) || shard < 1L || !phase %in% c("compute", "upload", "readback") ||
      (dry && phase != "upload") || !pilot_label_ok(label)) {
  message("usage: pilot_shard.R --shard=<n> --phase=compute|upload|readback [--label=<label>] [--dry-run (upload only)]")
  quit(save = "no", status = 2L)
}

# the guard comes first: no request and no write before it passes (the run folder from the committed table)
selection <- utils::read.csv(cfg$pilot_selection_csv)
target <- pilot_run_target(cfg, label, selection)
prefix <- target$prefix
configs <- Filter(is.list, mget(grep("^CONFIG", ls(globalenv()), value = TRUE), envir = globalenv()))
guard <- pilot_guard_run(cfg, prefix, configs, c("R", "scripts", "tests"), mode = "shard")
if (!identical(guard$state, "PASS")) {
  pilot_guard_report(guard)
  quit(save = "no", status = 3L)
}
dirs <- shard_dirs(cfg$data_dir)

if (phase == "compute") {
  status <- tryCatch({
    t0 <- proc.time()[["elapsed"]]
    s_list <- stage_cfg(cfg, CONFIG_STAGES_PILOT$list_file)
    path <- download_target_list(s_list$target_list_url, s_list$data_dir)
    target_list <- read_target_list(path)
    s_ccd <- stage_cfg(cfg, CONFIG_STAGES_PILOT$ccd_sample)
    classes <- ccd_classify(read_ccd_training(s_ccd$ccd_training_file), target_list$ra, target_list$dec, k = s_ccd$ccd_k)
    detector <- pilot_detector(ccd_choose(classes)$counts, selection, cfg$pilot_detector_rank)
    picked <- pilot_select_job(target_list, classes, detector, cfg$shard_size, shard)
    setup_seconds <- proc.time()[["elapsed"]] - t0
    setup_rss_bytes <- pilot_peak_rss_bytes() # the process's peak so far: the setup, before the shard's own work
    cat("detector", detector$label, "shard", shard, "of", picked$n_shards, ":", length(picked$job$tic_ids), "stars\n")
    s_fetch <- stage_cfg(cfg, CONFIG_STAGES_PILOT$fetch)
    s_shard <- stage_cfg(cfg, CONFIG_STAGES_PILOT$shard)
    out <- pilot_compute(
      picked$job, function(tic) fetch_reduce_sector(tic, s_fetch$sector, s_fetch), picked$positions, dirs,
      row_group = s_shard$hf_row_group, star_columns = s_shard$hf_star_columns,
      cfg_search = stage_cfg(cfg, CONFIG_STAGES_PILOT$search), source_opts = stage_cfg(cfg, CONFIG_STAGES_PILOT$source),
      setup_seconds = setup_seconds, setup_rss_bytes = setup_rss_bytes
    )
    cat(pilot_json_line(out), "\n", sep = "")
    0L
  }, error = function(e) {
    cat("compute phase failed: ", ccd_search_safe_message(gsub("\n", " ", conditionMessage(e))), "\n", sep = "")
    1L
  })
  quit(save = "no", status = status)
}

if (phase == "upload") {
  status <- tryCatch({
    script <- file.path(root, "scripts", "upload_hf.sh")
    upload_fn <- pilot_make_upload_fn(script, cfg$pilot_hf_repo, prefix, cfg$pilot_hf_nix, apply = !dry)
    list_fn <- function(path) hf_tree_listing(cfg$pilot_hf_repo, path)
    out <- pilot_upload(dirs, shard, prefix, upload_fn, list_fn, tries = cfg$pilot_upload_tries,
                        wait_s = cfg$pilot_upload_wait_s, apply = !dry)
    cat(pilot_json_line(out), "\n", sep = "")
    if (out$upload_status %in% c("indeterminate", "no_usable_star")) {
      3L
    } else if (out$upload_status %in% c("uploaded", "already_on_hub", "dry_run")) {
      0L
    } else {
      1L
    }
  }, error = function(e) {
    cat("upload phase failed: ", ccd_search_safe_message(gsub("\n", " ", conditionMessage(e))), "\n", sep = "")
    1L
  })
  quit(save = "no", status = status)
}

# phase == "readback": no token; the hosted file is read anonymously
status <- tryCatch({
  out <- pilot_readback_phase(dirs, shard, readback_base = paste0("hf://datasets/", cfg$pilot_hf_repo, "/", prefix))
  cat(pilot_json_line(out), "\n", sep = "")
  if (identical(out$readback_state, "PASS")) {
    0L
  } else if (identical(out$readback_state, "INDETERMINATE")) {
    3L
  } else {
    1L
  }
}, error = function(e) {
  cat("readback phase failed: ", ccd_search_safe_message(gsub("\n", " ", conditionMessage(e))), "\n", sep = "")
  1L
})
quit(save = "no", status = status)
