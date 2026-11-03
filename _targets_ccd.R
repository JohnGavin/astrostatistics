# The one-detector slice (plans/0019-ccd-slice.md, ISSUES.md #7): 5,000 random
# stars of ONE camera/CCD are fetched, reduced and written to parquet, with no
# search, to measure storage and hosting at a larger scale. A SEPARATE targets
# project: this script, the store _targets_ccd/ and the settings CONFIG_CCD
# (config.R); the main _targets.R, its store and CONFIG are not touched. Run it
# only through
#   Rscript --vanilla scripts/run_pipeline.R --project=ccd
# so the disk guard and the per-target metrics apply.
library(targets)

source("config.R")
CONFIG <- CONFIG_CCD
tar_source("R")

# One global list per stage (CFG_*), as in _targets.R: a target depends on its own
# stage's settings only.
list2env(stage_cfg_globals(CONFIG, CONFIG_STAGES_CCD), envir = globalenv())

tar_option_set(
  packages = c("tibble", "dplyr"),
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
  tar_target(cfg_output, CFG_OUTPUT),

  # 1. target list, the labelled stars, the detector chosen by rule and its pool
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
  tar_target(ccd_pool_tbl, ccd_pool(target_list, ccd_classes, ccd_choice$label)),

  # 2. the seeded sample of that pool
  tar_target(sampled, sample_ids(ccd_pool_tbl, cfg_ccd_sample$n_stars, cfg_ccd_sample$seed)),
  tar_target(sampled_tic, sampled$tic_id),

  # 3. fetch + reduce, one dynamic branch per star (read_qlp_fits_any reader)
  tar_target(
    fetched, fetch_reduce_sector(sampled_tic, cfg_fetch$sector, cfg_fetch),
    pattern = map(sampled_tic), iteration = "list"
  ),
  tar_target(stacked, stack_fetched_slice(fetched)),
  # the stacked manifest has the sector and flux-column tags of fetch_reduce_sector;
  # the hosted manifest keeps the prototype's columns
  tar_target(manifest, stacked$manifest[, setdiff(names(stacked$manifest), c("sector", "flux_column"))]),
  tar_target(flux_columns, as.data.frame(table(flux_column = stacked$manifest$flux_column, useNA = "ifany"),
                                         responseName = "n_stars")),
  tar_target(
    cadences, stacked$cadences[order(stacked$cadences$tic_id, stacked$cadences$time), ]
  ),
  tar_target(quality_bits, stacked$quality_bits),
  tar_target(stars, build_slice_stars(manifest, target_list)),
  tar_target(purity, slice_purity(manifest, ccd_choice$camera, ccd_choice$ccd)),
  tar_target(integrity, check_slice_integrity(sampled$tic_id, manifest, stars)),

  # 4. parquet (gitignored, under data/ccd)
  tar_target(cadences_file, write_parquet_file(cadences, "cadences.parquet", cfg_output$data_dir),
             format = "file"),
  tar_target(stars_file, write_parquet_file(stars, "stars.parquet", cfg_output$data_dir),
             format = "file"),
  tar_target(manifest_file, write_parquet_file(manifest, "manifest.parquet", cfg_output$data_dir),
             format = "file"),
  tar_target(quality_bits_file,
             write_parquet_file(quality_bits, "quality_bits.parquet", cfg_output$data_dir),
             format = "file")
)
