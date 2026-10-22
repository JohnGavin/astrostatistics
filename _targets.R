library(targets)

source("config.R")
tar_source("R")

tar_option_set(
  packages = c("tibble", "dplyr"),
  # Two local workers; fetch and search branches run in parallel.
  controller = crew::crew_controller_local(workers = 2L)
)

list(
  # 1. target list (downloaded into gitignored data/)
  tar_target(target_list_file, download_target_list(), format = "file"),
  tar_target(target_list, read_target_list(target_list_file)),

  # 2. reproducible sample: first n of one seeded shuffle
  tar_target(sampled, sample_ids(target_list, CONFIG$n_stars, CONFIG$seed)),
  tar_target(sampled_tic, sampled$tic_id),

  # 3. fetch + reduce, one dynamic branch per star
  tar_target(
    fetched, fetch_reduce_star(sampled_tic),
    pattern = map(sampled_tic), iteration = "list"
  ),
  tar_target(stacked, stack_fetched(fetched)),

  # 4. cadences (sorted by star, then time) and 5. manifest
  tar_target(
    cadences, stacked$cadences[order(stacked$cadences$tic_id,
                                     stacked$cadences$time), ]
  ),
  tar_target(manifest, stacked$manifest),
  tar_target(cadences_file, write_parquet_file(cadences, "cadences.parquet"),
             format = "file"),

  # 6. search: bin, BLS, flipped twin, one branch per star
  tar_target(
    searched, search_one(fetched),
    pattern = map(fetched), iteration = "list"
  ),
  tar_target(search_tables, combine_search(searched)),
  tar_target(signals, search_tables$signals),
  tar_target(events, search_tables$events),
  tar_target(
    stars, build_stars(manifest, target_list, search_tables$summary, signals)
  ),

  # 7. calibration (injection-recovery controls + flipped noise peaks)
  tar_target(calibration, calibration_table(search_tables$summary, cadences)),

  # referential checks: fails the pipeline if any rule is violated
  tar_target(
    integrity, check_integrity(sampled$tic_id, manifest, stars, signals, events)
  ),

  # 8. parquet outputs (gitignored; no upload at this stage)
  tar_target(stars_file, write_parquet_file(stars, "stars.parquet"),
             format = "file"),
  tar_target(signals_file, write_parquet_file(signals, "signals.parquet"),
             format = "file"),
  tar_target(events_file, write_parquet_file(events, "events.parquet"),
             format = "file"),
  tar_target(manifest_file, write_parquet_file(manifest, "manifest.parquet"),
             format = "file"),
  tar_target(calibration_file,
             write_parquet_file(calibration, "calibration.parquet"),
             format = "file")
)
