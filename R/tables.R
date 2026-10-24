# Level tables, referential checks, parquet output.

stack_fetched <- function(fetched) {
  list(
    manifest = dplyr::bind_rows(lapply(fetched, `[[`, "manifest")),
    cadences = dplyr::bind_rows(lapply(fetched, `[[`, "cadences")),
    quality_bits = dplyr::bind_rows(lapply(fetched, `[[`, "quality_bits")),
    quality_cadences = dplyr::bind_rows(lapply(fetched, `[[`, "quality_cadences"))
  )
}

# One row per sampled star.
build_stars <- function(manifest, target_list, summary, signals) {
  best <- if (nrow(signals) > 0) {
    stats::aggregate(snr ~ tic_id, data = signals, FUN = max)
  } else {
    data.frame(tic_id = numeric(), snr = numeric())
  }
  names(best)[2] <- "best_snr"
  n_sig <- as.data.frame(table(tic_id = signals$tic_id), responseName = "n_signals",
                         stringsAsFactors = FALSE)
  n_sig$tic_id <- as.numeric(n_sig$tic_id)
  stars <- manifest[, c("tic_id", "status", "tessmag", "radius", "teff",
                        "camera", "ccd")]
  stars <- merge(stars, target_list[, c("tic_id", "ra", "dec")], by = "tic_id",
                 all.x = TRUE, sort = FALSE)
  stars <- merge(stars, summary[, c("tic_id", "search_status", "n_binned",
                                    "noise_ppm", "flipped_best_snr")],
                 by = "tic_id", all.x = TRUE, sort = FALSE)
  stars <- merge(stars, best, by = "tic_id", all.x = TRUE, sort = FALSE)
  stars <- merge(stars, n_sig, by = "tic_id", all.x = TRUE, sort = FALSE)
  stars$n_signals[is.na(stars$n_signals)] <- 0L
  stars <- stars[order(stars$tic_id), , drop = FALSE]
  tibble::as_tibble(stars)
}

# Fails (cli_abort) unless every referential rule holds:
# manifest row for every sampled star; every tic_id in stars/signals/events
# exists in stars.
check_integrity <- function(sampled_ids, manifest, stars, signals, events) {
  missing_manifest <- setdiff(sampled_ids, manifest$tic_id)
  if (length(missing_manifest) > 0) {
    cli::cli_abort("Manifest lacks {length(missing_manifest)} sampled star{?s}.")
  }
  if (!setequal(stars$tic_id, sampled_ids)) {
    cli::cli_abort("stars table does not match the sampled ids.")
  }
  orphan_sig <- setdiff(signals$tic_id, stars$tic_id)
  if (length(orphan_sig) > 0) {
    cli::cli_abort("signals has {length(orphan_sig)} tic_id{?s} absent from stars.")
  }
  orphan_ev <- setdiff(events$tic_id, stars$tic_id)
  if (length(orphan_ev) > 0) {
    cli::cli_abort("events has {length(orphan_ev)} tic_id{?s} absent from stars.")
  }
  TRUE
}

# Write a data frame to parquet and return the path (format = "file").
write_parquet_file <- function(df, name, dir) {
  dir.create(dir, showWarnings = FALSE, recursive = TRUE)
  path <- file.path(dir, name)
  nanoparquet::write_parquet(as.data.frame(df), path)
  path
}
