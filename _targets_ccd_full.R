# The whole detector in shards (plans/0020-shard-stream.md, ISSUES.md #7): every star
# of the chosen camera/CCD (the rule of plans/0019, without the sample) is fetched,
# reduced and written as shard files; one shard is one dynamic branch. The targets
# store keeps only each shard's small tables. A SEPARATE targets project: this script,
# the store _targets_ccd_full/ and the settings CONFIG_CCD_FULL (config.R); the main
# and the 5,000-star slice projects are untouched. Run it only through
#   Rscript --vanilla scripts/run_pipeline.R --project=ccd_full
# (the disk guard and the per-target metrics apply) with scripts/upload_shards.R beside it.
# The same script serves the smoke project (ASTRO_PROJECT=ccd_full_smoke).
library(targets)

source("config.R")
project <- Sys.getenv("ASTRO_PROJECT", "ccd_full")
CONFIG <- get(PIPELINE_PROJECTS[[project]]$config)
tar_source("R")

list2env(stage_cfg_globals(CONFIG, CONFIG_STAGES_CCD_FULL), envir = globalenv())

tar_option_set(
  packages = c("tibble", "dplyr"),
  # a failed shard must not stop the other workers' shards; the run reports it and the next
  # run rebuilds only that shard
  error = "continue",
  controller = crew::crew_controller_local(
    workers = CONFIG$n_workers,
    options_local = crew::crew_options_local(
      log_directory = file.path(CONFIG$data_dir, "crewlogs")
    ),
    options_metrics = crew::crew_options_metrics(
      path = file.path(CONFIG$data_dir, "metrics", "crew"),
      seconds_interval = CONFIG$metrics_seconds
    )
  )
)

list(
  # 0. settings, one small target per stage
  tar_target(cfg_list_file, CFG_LIST_FILE),
  tar_target(cfg_ccd_sample, CFG_CCD_SAMPLE),
  tar_target(cfg_fetch, CFG_FETCH),
  tar_target(cfg_shard, CFG_SHARD),

  # 1. target list, the labelled stars, the detector chosen by rule
  tar_target(
    target_list_file,
    download_target_list(cfg_list_file$target_list_url, cfg_list_file$data_dir),
    format = "file"
  ),
  tar_target(target_list, read_target_list(target_list_file)),
  tar_target(ccd_training_file, cfg_ccd_sample$ccd_training_file, format = "file"),
  tar_target(ccd_training, read_ccd_training(ccd_training_file)),
  tar_target(
    ccd_classes,
    ccd_classify(ccd_training, target_list$ra, target_list$dec, k = cfg_ccd_sample$ccd_k)
  ),
  tar_target(ccd_choice, ccd_choose(ccd_classes)),
  # every star labelled with the chosen detector (positions only: the shard branches need ra, dec)
  tar_target(ccd_stars, target_list[ccd_classes$label == ccd_choice$label, c("tic_id", "ra", "dec")]),

  # 2. the shards: runs of consecutive tic_ids, one branch each
  tar_target(
    shard_jobs, make_shard_jobs(ccd_stars$tic_id, cfg_shard$shard_size, cfg_shard$max_shards),
    iteration = "list"
  ),
  tar_target(
    shard_result,
    process_shard(
      shard_jobs,
      fetch_fn = function(tic) fetch_reduce_sector(tic, cfg_fetch$sector, cfg_fetch),
      positions = ccd_stars,
      dirs = shard_dirs(cfg_shard$data_dir),
      row_group = cfg_shard$hf_row_group,
      star_columns = cfg_shard$hf_star_columns
    ),
    pattern = map(shard_jobs), iteration = "list"
  ),

  # 3. the detector's tables, from the shards' small tables
  tar_target(shard_tables_all, shard_bind(shard_result)),
  tar_target(purity, slice_purity(shard_tables_all$manifest, ccd_choice$camera, ccd_choice$ccd)),
  tar_target(
    integrity,
    check_shard_integrity(sort(unlist(lapply(shard_jobs, `[[`, "tic_ids"))), shard_tables_all)
  )
)
