# The transit search over the whole detector (plans/0021-ccd-search.md, ISSUES.md #7): the
# main pipeline's search and flipped search (search_one(), unchanged) on every usable star
# of the hosted shards of plan 0020. One shard is one dynamic branch: it downloads its
# cadences file, checks size and SHA-256 against the hosted shards table, searches each star
# and deletes the file. The targets store keeps one small row per star. A SEPARATE targets
# project: this script, the store _targets_ccd_search/ and the settings CONFIG_CCD_SEARCH
# (config.R); the main, slice and shard projects are untouched. Run it only through
#   Rscript --vanilla scripts/run_pipeline.R --project=ccd_search
# (the disk guard and the per-target metrics apply). The same script serves the smoke project
# (ASTRO_PROJECT=ccd_search_smoke: the first 2 shards).
library(targets)

source("config.R")
project <- Sys.getenv("ASTRO_PROJECT", "ccd_search")
CONFIG <- get(PIPELINE_PROJECTS[[project]]$config)
tar_source("R")

list2env(stage_cfg_globals(CONFIG, CONFIG_STAGES_CCD_SEARCH), envir = globalenv())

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
  tar_target(cfg_source, CFG_SOURCE),
  tar_target(cfg_search, CFG_SEARCH),
  tar_target(cfg_threshold, CFG_THRESHOLD),
  tar_target(cfg_shard, CFG_SHARD),

  # 1. what is hosted: the shards table and the star index (one GET each; a change of the
  #    hosted files makes everything below outdated)
  tar_target(hosted_shards, read_hosted_shards(cfg_source)),
  tar_target(hosted_index, read_hosted_index(cfg_source)),
  tar_target(no_star_shards, shards_without_stars(hosted_shards)),

  # 2. one branch per shard with usable stars
  tar_target(
    search_jobs, make_search_jobs(hosted_shards, cfg_shard$max_shards),
    iteration = "list"
  ),
  tar_target(
    shard_search,
    search_shard(search_jobs, cfg_search, cfg_source, file.path(cfg_shard$data_dir, "work")),
    pattern = map(search_jobs), iteration = "list"
  ),

  # 3. the detector's tables, from the branches' small results
  tar_target(search_all, search_bind(shard_search)),
  # the per-star table, only if every usable star of the shards searched has one row in the
  # shard the hosted index names (otherwise this target fails and nothing below is built)
  tar_target(search_results, verified_search_results(search_all$stars, hosted_index, search_jobs)),
  tar_target(search_shards, search_all$summary),
  tar_target(search_status, search_status_table(search_results)),

  # 4. the noise cutoff: threshold_table() as in the main pipeline, on the per-star table
  #    (it has search_status, flipped_best_snr and best_snr)
  tar_target(
    threshold, threshold_table(search_results, search_results, cfg_threshold)
  ),

  # 5. parquet outputs (gitignored; scripts/stage_ccd_search.R stages and uploads them)
  tar_target(search_results_file,
             write_parquet_file(search_results, "search_results.parquet", cfg_shard$data_dir),
             format = "file"),
  tar_target(search_threshold_file,
             write_parquet_file(threshold, "search_threshold.parquet", cfg_shard$data_dir),
             format = "file")
)
