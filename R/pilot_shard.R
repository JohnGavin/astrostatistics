# One shard as one job of the GitHub Actions pilot (plans/0038-actions-shard-pilot.md). The steps are the functions of
# plans 0020 and 0021, unchanged: fetch_reduce_sector() and process_shard() (R/shard_stream.R), search_shard()
# (R/ccd_search.R), shard_upload_batch() (R/shard_upload.R). This file adds only what a job needs around them: the
# choice of the detector and the shard, the timing and memory record, the upload with its retries and the counts of
# HTTP 429, and the read back of the hosted file. No function here reads CONFIG (settings arrive as arguments) and
# every network call is an argument, so the tests use fakes. Nothing here prints a token: the `hf` program reads
# HF_TOKEN itself, and no argument or message holds it.

# ---- the detector and the shard -----------------------------------------------------------------

# Detectors by star count, most stars first, ties to the lowest camera, then ccd: the order of ccd_choose(). The one
# place the order is written: the detector check, the scripts and the run folder all take it from here.
pilot_order_by_stars <- function(tab) {
  tab[order(-tab$n_stars, tab$camera, tab$ccd), , drop = FALSE]
}

# The detector of a run (its `pilot_detector_rank`-th row of the committed `selection`) and the run's folder in the
# pilot dataset: list(row, prefix). Stops on a rank outside the table or a label that is not allowed.
pilot_run_target <- function(cfg, label, selection) {
  sel <- pilot_order_by_stars(selection)
  rank <- cfg$pilot_detector_rank
  if (!is.numeric(rank) || length(rank) != 1L || is.na(rank) || rank < 1L || rank > nrow(sel)) {
    cli::cli_abort("The detector rank must be one whole number from 1 to {nrow(sel)}.")
  }
  row <- sel[rank, , drop = FALSE]
  list(row = row, prefix = pilot_prefix_for(cfg$sector, row$camera, row$ccd, label, cfg$pilot_prefix_root))
}

# A whole number written as 1 to 9 digits: that number; anything else (empty, a sign, a point, an exponent, a
# space, too long, NA, more than one string) is NA. The text is checked before it is converted, so nothing warns.
pilot_whole_number <- function(txt) {
  if (!is.character(txt) || length(txt) != 1L || is.na(txt) || !grepl("^[0-9]{1,9}$", txt)) {
    return(NA_integer_)
  }
  as.integer(txt)
}

# The pilot detector: the `rank`-th row, by star count, of the committed selection table (the same order as
# ccd_choose(): most stars first, ties to the lowest camera, then ccd). `counts` is ccd_choose()'s counts table for
# the live target list; the run stops when it does not reproduce the committed table for that detector (a changed
# target list or classifier would be a different pilot).
pilot_detector <- function(counts, selection, rank) {
  need <- c("label", "camera", "ccd", "n_stars")
  if (length(setdiff(need, names(selection))) > 0L || length(setdiff(need, names(counts))) > 0L) {
    cli::cli_abort("The selection and counts tables need the columns {.field {need}}.")
  }
  sel <- pilot_order_by_stars(selection)
  if (!is.numeric(rank) || length(rank) != 1L || is.na(rank) || rank < 1L || rank > nrow(sel)) {
    cli::cli_abort("The detector rank must be one whole number from 1 to {nrow(sel)}.")
  }
  row <- sel[rank, , drop = FALSE]
  live <- pilot_order_by_stars(counts)
  if (nrow(live) < rank || !identical(as.character(live$label[rank]), as.character(row$label))) {
    cli::cli_abort(c("x" = "The live target list ranks a different detector at {rank} than the committed table.",
                     "i" = "Committed: {row$label}; live: {if (nrow(live) >= rank) live$label[rank] else 'none'}."))
  }
  if (!isTRUE(as.numeric(live$n_stars[rank]) == as.numeric(row$n_stars))) {
    cli::cli_abort(c("x" = "The live star count of detector {row$label} differs from the committed table.",
                     "i" = "Committed {row$n_stars}; live {live$n_stars[rank]}."))
  }
  list(label = as.character(row$label), camera = as.integer(row$camera), ccd = as.integer(row$ccd),
       n_stars = as.numeric(row$n_stars))
}

# The stars of the detector (tic_id, ra, dec) and the job of shard number `shard`, cut as make_shard_jobs() cuts
# a detector: runs of `shard_size` consecutive tic_ids. `classes$label` is ccd_classify()'s label per target-list star.
pilot_select_job <- function(target_list, classes, detector, shard_size, shard) {
  if (nrow(classes) != nrow(target_list)) {
    cli::cli_abort("{nrow(classes)} labels for {nrow(target_list)} target-list stars.")
  }
  stars <- target_list[classes$label == detector$label, c("tic_id", "ra", "dec"), drop = FALSE]
  jobs <- make_shard_jobs(stars$tic_id, shard_size)
  if (length(shard) != 1L || is.na(shard) || shard < 1L || shard > length(jobs)) {
    cli::cli_abort("Shard {shard} is not one of the detector's {length(jobs)} shard{?s}.")
  }
  list(job = jobs[[shard]], positions = stars, n_shards = length(jobs))
}

# ---- timing and memory ----------------------------------------------------------------------------

# Peak resident memory of this process in bytes: VmHWM of /proc/<pid>/status (Linux); NA where there is none.
pilot_peak_rss_bytes <- function(status_path = "/proc/self/status") {
  if (!file.exists(status_path)) {
    return(NA_real_)
  }
  line <- grep("^VmHWM:", readLines(status_path, warn = FALSE), value = TRUE)
  if (length(line) != 1L) {
    return(NA_real_)
  }
  m <- regmatches(line, regexec("^VmHWM:[[:space:]]+([0-9]+)[[:space:]]+kB[[:space:]]*$", line))[[1]]
  if (length(m) != 2L) {
    return(NA_real_)
  }
  as.numeric(m[2]) * 1024
}

PILOT_LOG_TAG <- "PILOT_TIMING"

# One log line: the tag, a space and the fields as one JSON object (NA becomes null; read back as NA).
pilot_json_line <- function(fields) {
  paste0(PILOT_LOG_TAG, " ", jsonlite::toJSON(fields, auto_unbox = TRUE, na = "null", digits = NA, null = "null"))
}

# How many times the status 429 appears in `text` as a whole number (not inside another number).
pilot_count_429 <- function(text) {
  if (length(text) == 0L) {
    return(0L)
  }
  sum(lengths(regmatches(text, gregexpr("(?<![0-9])429(?![0-9])", text, perl = TRUE))))
}

# Stars whose final download failure is HTTP 429: the exact part of the MAST count (the retries that got past a
# 429 are not recorded by R/fetch.R, so the full count is not known).
pilot_final_429 <- function(manifest) {
  if (is.null(manifest) || nrow(manifest) == 0L) {
    return(0L)
  }
  sum(manifest$status == "download_failed" & !is.na(manifest$message) & grepl("HTTP 429", manifest$message, fixed = TRUE))
}

utc_stamp <- function(now = Sys.time) format(now(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

# ---- phase 1: fetch, reduce, write and search one shard -----------------------------------------------

# Returns the fields of the compute line of the log. The shard's files stay in dirs$stage for the upload phase.
# `setup_rss_bytes` is the process's peak memory after the setup and before the shard's work (the caller reads it
# then); peak_rss_bytes is read at the end, so the shard's own increment is the difference.
# `source_opts` is list(source_tries, source_wait_s, source_timeout_s): the search reads the shard's own staged
# cadences file (a local base), through search_shard() unchanged, and checks its size and SHA-256 as it does for a
# hosted file.
pilot_compute <- function(job, fetch_fn, positions, dirs, row_group, star_columns, cfg_search, source_opts,
                          search_fn = search_one, setup_seconds = NA_real_, setup_rss_bytes = NA_real_, now = Sys.time,
                          rss_fn = pilot_peak_rss_bytes) {
  started <- utc_stamp(now)
  res <- process_shard(job, fetch_fn, positions, dirs, row_group, star_columns, now = now)
  s <- res$summary
  cad <- res$files[res$files$layer == "cadences", , drop = FALSE]
  search <- list(summary = NULL)
  if (nrow(cad) == 1L && s$n_usable > 0L) {
    sjob <- list(shard = as.integer(s$shard), tic_min = s$tic_min, tic_max = s$tic_max,
                 n_usable = as.integer(s$n_usable), n_rows = as.numeric(cad$rows),
                 bytes = as.numeric(cad$bytes), sha256 = cad$sha256)
    cfg_source <- c(list(base = dirs$stage), source_opts)
    search <- search_shard(sjob, cfg_search, cfg_source, file.path(dirs$work, "search"), search_fn = search_fn)
  }
  ss <- search$summary
  list(
    phase = "compute", shard = as.integer(s$shard), n_stars = as.integer(s$n_stars), n_ok = as.integer(s$n_ok),
    n_usable = as.integer(s$n_usable), rows_kept = as.numeric(s$rows_kept), bytes = as.numeric(s$bytes),
    fetch_seconds = s$fetch_seconds, write_seconds = s$write_seconds, download_seconds = s$download_seconds,
    manifest_seconds = s$manifest_seconds,
    search_seconds = if (is.null(ss)) 0 else ss$search_seconds,
    n_search_ok = if (is.null(ss)) 0L else as.integer(ss$n_ok),
    n_search_error = if (is.null(ss)) 0L else as.integer(ss$n_error),
    n_download_failed = as.integer(sum(res$manifest$status == "download_failed")),
    n_failed_429 = as.integer(pilot_final_429(res$manifest)),
    setup_seconds = as.numeric(setup_seconds), setup_rss_bytes = as.numeric(setup_rss_bytes), peak_rss_bytes = rss_fn(),
    started_utc = started, finished_utc = utc_stamp(now)
  )
}

# ---- phase 2: upload, check the listing, read the hosted file back -----------------------------------------

# The command that runs upload_hf.sh inside the shell that provides the `hf` program, and the environment it
# needs. The token is in neither: the `hf` program reads HF_TOKEN from the environment it inherits.
pilot_hf_command <- function(script, dir, message, hf_nix) {
  inner <- paste("bash", shQuote(script), shQuote(dir), shQuote(message))
  list(command = "nix-shell", args = c(hf_nix, "--run", inner))
}

pilot_hf_env <- function(prefix, repo, append, apply, exclude_manifest = TRUE) {
  c(ASTRO_HF_PREFIX = prefix, ASTRO_HF_REPO = repo,
    if (apply) c(APPLY = "1"),
    if (append) c(ASTRO_HF_APPEND = "1"),
    if (exclude_manifest) c(ASTRO_HF_EXCLUDE_MANIFEST = "1"))
}

# upload_fn(dir, message, append) for shard_upload_batch(), running scripts/upload_hf.sh through nix-shell.
# `runner` is processx::run in the pipeline and a recorder in tests.
pilot_make_upload_fn <- function(script, repo, prefix, hf_nix, apply = TRUE, runner = processx::run, timeout = 3600) {
  function(dir, message, append) {
    cmd <- pilot_hf_command(script, dir, message, hf_nix)
    r <- runner(cmd$command, cmd$args, env = c("current", pilot_hf_env(prefix, repo, append, apply)),
                error_on_status = FALSE, timeout = timeout)
    list(status = as.integer(r$status), stdout = r$stdout, stderr = r$stderr)
  }
}

# The manifest row of a local parquet file in the form compare_hosted_file() takes.
pilot_local_row <- function(path, file) {
  info <- parquet_info(path)
  list(file = file, rows = info$rows, row_groups = info$row_groups, col_sums = format_col_sums(info$col_sums))
}

# The local row of a shard's cadences file is taken BEFORE the upload (which deletes the staged files once the Hub's
# listing confirms them) and kept in the state folder for the read back phase, a separate step of the same job.
pilot_local_row_path <- function(dirs, id) file.path(dirs$state, paste0(shard_name(id), "-readback-row.json"))

pilot_save_local_row <- function(dirs, id, row) {
  writeLines(jsonlite::toJSON(row, auto_unbox = TRUE, digits = NA), pilot_local_row_path(dirs, id))
  invisible(row)
}

pilot_load_local_row <- function(dirs, id) {
  path <- pilot_local_row_path(dirs, id)
  if (!file.exists(path)) {
    cli::cli_abort("Shard {id} has no saved local row to read back against: run the upload phase first.")
  }
  row <- jsonlite::fromJSON(path, simplifyVector = TRUE)
  row$rows <- as.numeric(row$rows)
  row$row_groups <- as.numeric(row$row_groups)
  row
}

# Read the hosted cadences file back and compare it with the local row. Returns list(state, detail, seconds).
pilot_readback <- function(base, row, compare_fn = compare_hosted_file, now = proc.time) {
  t0 <- now()[["elapsed"]]
  r <- compare_fn(base, row)
  list(state = r$state, detail = r$detail, seconds = now()[["elapsed"]] - t0)
}

# Upload shard `id` (already staged by the compute phase) as one commit and check the Hub's listing. The read back
# of the hosted file is its own phase (pilot_readback_phase), a separate step that holds no token. Retries a failed
# upload (exit status other than 0 or 3) up to `tries` times with a doubling wait; exit 3 (no token, no `hf`, Hub
# unreadable) is not retried. Counts the HTTP 429s that appear in the upload output (reported only: it counts a
# status echoed on several lines and on every attempt, and misses the program's silent retries). upload_status is
# one of: uploaded, already_on_hub, dry_run, no_usable_star (the shard wrote no file: nothing to upload; no call is
# made), upload_failed (every try failed, the Hub readable), listing_mismatch (a file on the Hub differs or is
# missing after the upload), indeterminate (the token, the program or the Hub could not be used).
pilot_upload <- function(dirs, id, prefix, upload_fn, list_fn, tries, wait_s, apply = TRUE,
                         sleep = Sys.sleep, now = Sys.time, rss_fn = pilot_peak_rss_bytes) {
  if (!shard_is_done(dirs, id)) {
    cli::cli_abort("Shard {id} is not finished: run the compute phase first.")
  }
  files <- utils::read.csv(shard_marker_paths(dirs, id)$files, stringsAsFactors = FALSE)
  out <- list(phase = "upload", shard = as.integer(id), upload_status = NA_character_, upload_attempts = 0L,
              upload_seconds = 0, verify_seconds = 0, n_files = nrow(files), bytes = sum(files$bytes),
              n_429_hf = 0L, detail = NA_character_)
  cad_file <- files$file[files$layer == "cadences"]
  local_row <- if (length(cad_file) == 1L) pilot_local_row(file.path(dirs$stage, cad_file), cad_file) else NULL
  if (nrow(files) == 0L) {
    out$upload_status <- "no_usable_star"
    out$peak_rss_bytes <- rss_fn()
    out$finished_utc <- utc_stamp(now)
    return(out)
  }
  st <- new.env()
  st$status <- NA_integer_
  st$text <- character()
  st$list_error <- NULL
  wrapped_upload <- function(dir, message, append) {
    r <- upload_fn(dir, message, append)
    st$status <- as.integer(r$status)
    st$text <- c(st$text, r$stdout, r$stderr)
    r
  }
  wrapped_list <- function(path) {
    tryCatch(list_fn(path), error = function(e) {
      st$list_error <- conditionMessage(e)
      rlang::cnd_signal(e)
    })
  }
  row <- NULL
  for (attempt in seq_len(tries)) {
    out$upload_attempts <- attempt
    st$status <- NA_integer_
    st$list_error <- NULL
    row <- tryCatch(
      shard_upload_batch(dirs, id, prefix, wrapped_upload, wrapped_list, first = FALSE, apply = apply, now = now),
      error = function(e) e
    )
    if (!inherits(row, "error")) break
    failed_upload <- !is.na(st$status) && st$status != 0L && st$status != 3L
    if (!failed_upload || attempt == tries) break
    sleep(wait_s * 2^(attempt - 1L))
  }
  out$n_429_hf <- as.integer(pilot_count_429(st$text))
  if (inherits(row, "error")) {
    out$upload_status <- if (!is.null(st$list_error) || identical(st$status, 3L)) {
      "indeterminate"
    } else if (!is.na(st$status) && st$status != 0L) {
      "upload_failed"
    } else {
      "listing_mismatch"
    }
    out$detail <- ccd_search_safe_message(gsub("\n", " ", conditionMessage(row)))
  } else {
    out$upload_status <- row$status
    out$upload_seconds <- row$upload_seconds
    out$verify_seconds <- row$verify_seconds
    if (row$status %in% c("uploaded", "already_on_hub") && !is.null(local_row)) {
      pilot_save_local_row(dirs, id, local_row)
    }
  }
  out$peak_rss_bytes <- rss_fn()
  out$finished_utc <- utc_stamp(now)
  out
}

# Phase 3: read the hosted cadences file of an uploaded shard back and compare it with the local one (rows, row groups,
# column sums). It needs no token: the pilot dataset is public. Returns the fields of the readback line of the log;
# readback_state is PASS, FAIL or INDETERMINATE as compare_hosted_file() says.
pilot_readback_phase <- function(dirs, id, readback_base, readback_fn = pilot_readback, now = Sys.time,
                                 rss_fn = pilot_peak_rss_bytes) {
  if (!shard_is_done(dirs, id)) {
    cli::cli_abort("Shard {id} is not finished: run the compute phase first.")
  }
  files <- utils::read.csv(shard_marker_paths(dirs, id)$files, stringsAsFactors = FALSE)
  cad_file <- files$file[files$layer == "cadences"]
  if (length(cad_file) != 1L) {
    cli::cli_abort("Shard {id} has no cadences file to read back.")
  }
  if (!shard_is_uploaded(dirs, id)) {
    cli::cli_abort("Shard {id} is not uploaded: there is nothing to read back.")
  }
  rb <- readback_fn(readback_base, pilot_load_local_row(dirs, id))
  detail <- if (is.character(rb$detail) && length(rb$detail) == 1L && !is.na(rb$detail) && nzchar(rb$detail)) {
    ccd_search_safe_message(rb$detail)
  } else {
    NA_character_
  }
  list(phase = "readback", shard = as.integer(id), readback_state = rb$state, readback_seconds = rb$seconds,
       detail = detail, peak_rss_bytes = rss_fn(), finished_utc = utc_stamp(now))
}
