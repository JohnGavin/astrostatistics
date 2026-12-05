# Ingestion of the GitHub Actions pilot's results (plans/0038-actions-shard-pilot.md and its Amendment 1). The jobs
# print one JSON line per phase, tagged PILOT_TIMING, into their logs (R/pilot_shard.R); this file turns the log text
# into plans/actions_pilot_*.csv and the plan's verdict. No result is typed or copied by hand: the lines are parsed
# here, the baseline is derived from the laptop run's committed tables, and the verdict is computed from the
# thresholds the caller passes in (CONFIG_PILOT, kept equal to the plan's table by a test). No function here reads CONFIG.

PILOT_COMPUTE_FIELDS <- c("shard", "n_stars", "n_ok", "n_usable", "rows_kept", "bytes", "fetch_seconds", "write_seconds",
                          "download_seconds", "manifest_seconds", "search_seconds", "n_search_ok", "n_search_error",
                          "n_download_failed", "n_failed_429", "setup_seconds", "setup_rss_bytes", "peak_rss_bytes",
                          "started_utc", "finished_utc")
PILOT_UPLOAD_FIELDS <- c("shard", "upload_status", "upload_attempts", "upload_seconds", "verify_seconds", "n_files",
                         "n_429_hf", "peak_rss_bytes", "finished_utc")
PILOT_READBACK_FIELDS <- c("shard", "readback_state", "readback_seconds", "peak_rss_bytes", "finished_utc")
PILOT_PLAN_FIELDS <- c("n_shards", "label", "detector")
PILOT_BYTES_PER_GB <- 1e9 # the bound `pilot_rss_max_gb` is in decimal gigabytes: 2 GB = 2e9 bytes (VmHWM kB x 1024 = bytes)

# ---- the log ----------------------------------------------------------------------------------------------------

# A JSON null is NA; a list stays a list.
pilot_null_to_na <- function(x) lapply(x, function(v) if (is.null(v)) NA else v)

# The PILOT_TIMING lines of a log (any prefix before the tag, as `gh run view --log` adds a job, a step and a time),
# as list(plan = one list or NULL, compute, upload, readback = data frames), one row per shard and phase. Stops,
# naming the line, on a line that is not valid JSON, lacks a field, names an unknown phase, or repeats a
# phase of a shard (a log of two attempts must not be merged silently).
pilot_parse_log <- function(lines) {
  tag <- paste0(PILOT_LOG_TAG, " ")
  pos <- regexpr(tag, lines, fixed = TRUE)
  hit <- which(pos > 0L)
  plan <- NULL
  rows <- list(compute = list(), upload = list(), readback = list())
  for (i in hit) {
    txt <- trimws(substring(lines[i], pos[i] + nchar(tag)))
    x <- tryCatch(jsonlite::fromJSON(txt, simplifyVector = FALSE), error = function(e) NULL)
    if (!is.list(x) || is.null(x$phase)) {
      cli::cli_abort("Log line {i}: not a JSON object with a phase.")
    }
    x <- pilot_null_to_na(x)
    need <- switch(x$phase, plan = PILOT_PLAN_FIELDS, compute = PILOT_COMPUTE_FIELDS, upload = PILOT_UPLOAD_FIELDS,
                   readback = PILOT_READBACK_FIELDS, cli::cli_abort("Log line {i}: unknown phase {.val {x$phase}}."))
    absent <- setdiff(need, names(x))
    if (length(absent) > 0L) {
      cli::cli_abort("Log line {i}: the {x$phase} line lacks {.field {absent}}.")
    }
    if (x$phase == "plan") {
      if (!is.null(plan)) cli::cli_abort("Log line {i}: a second plan line.")
      plan <- x
      next
    }
    key <- as.character(x$shard)
    if (!is.null(rows[[x$phase]][[key]])) {
      cli::cli_abort("Log line {i}: shard {key} has a second {x$phase} line.")
    }
    rows[[x$phase]][[key]] <- x[need]
  }
  as_df <- function(lst, fields) {
    if (length(lst) == 0L) {
      return(stats::setNames(data.frame(matrix(nrow = 0L, ncol = length(fields))), fields))
    }
    d <- do.call(rbind, lapply(lst, function(r) as.data.frame(r, stringsAsFactors = FALSE)))
    rownames(d) <- NULL
    d[order(d$shard), , drop = FALSE]
  }
  list(plan = plan, compute = as_df(rows$compute, PILOT_COMPUTE_FIELDS), upload = as_df(rows$upload, PILOT_UPLOAD_FIELDS),
       readback = as_df(rows$readback, PILOT_READBACK_FIELDS))
}

# One row per shard that any phase reported: the compute fields, then the upload and the readback fields with their own
# names (the later phases' peak memory and finish time keep the prefixes upload_ and readback_). A phase that did not
# report leaves NA.
pilot_shards_table <- function(parsed) {
  rename <- function(d, prefix) {
    names(d)[names(d) %in% c("peak_rss_bytes", "finished_utc")] <- paste0(prefix, names(d)[names(d) %in% c("peak_rss_bytes", "finished_utc")])
    d
  }
  up <- rename(parsed$upload, "upload_")
  rb <- rename(parsed$readback, "readback_")
  all_ids <- sort(unique(c(parsed$compute$shard, up$shard, rb$shard)))
  d <- data.frame(shard = as.integer(all_ids))
  d <- merge(d, parsed$compute, by = "shard", all.x = TRUE, sort = TRUE)
  d <- merge(d, up, by = "shard", all.x = TRUE, sort = TRUE)
  d <- merge(d, rb, by = "shard", all.x = TRUE, sort = TRUE)
  d$shard <- as.integer(d$shard)
  d
}

# ---- the laptop baseline, derived from the committed tables -----------------------------------------------

# Medians over the laptop run: seconds per shard branch (plans/ccd_full_branches.csv), search seconds per shard
# (plans/ccd_search_shards.csv), and the usable share and rows per usable star per shard (plans/ccd_full_shards.csv).
pilot_baseline <- function(branches, search_shards, full_shards) {
  need <- list(branches = "seconds", search_shards = "search_seconds", full_shards = c("n_stars", "n_usable", "rows_kept"))
  tabs <- list(branches = branches, search_shards = search_shards, full_shards = full_shards)
  for (nm in names(need)) {
    absent <- setdiff(need[[nm]], names(tabs[[nm]]))
    if (length(absent) > 0L) {
      cli::cli_abort("The baseline table {.arg {nm}} lacks the column{?s} {.field {absent}}.")
    }
  }
  has <- full_shards$n_usable > 0
  list(fetch_seconds = stats::median(branches$seconds),
       search_seconds = stats::median(search_shards$search_seconds),
       usable_share = stats::median(full_shards$n_usable / full_shards$n_stars),
       rows_per_usable = stats::median(full_shards$rows_kept[has] / full_shards$n_usable[has]))
}

# The shards of a whole sector, each detector cut into runs of `shard_size` stars.
pilot_sector_shards <- function(selection, shard_size) {
  sum(ceiling(selection$n_stars / shard_size))
}

# ---- the verdict -------------------------------------------------------------------------------------------------

# A column as numbers. A number stays; a logical that is all NA (a JSON null) is NA; text must look like a number, or
# it is refused with the offending text. Nothing is turned into NA with a warning.
pilot_num <- function(x) {
  if (is.numeric(x)) {
    return(as.numeric(x))
  }
  if (is.logical(x) && all(is.na(x))) {
    return(as.numeric(x))
  }
  txt <- as.character(x)
  ok <- is.na(txt) | grepl("^[-+]?[0-9]+([.][0-9]+)?([eE][-+]?[0-9]+)?$", txt)
  if (!all(ok)) {
    cli::cli_abort("A value that should be a number is not a number: {.val {utils::head(txt[!ok], 3L)}}.")
  }
  as.numeric(txt)
}

# The largest known value, or NA when there is none (no warning, no -Inf).
pilot_max_or_na <- function(x) {
  x <- x[!is.na(x)]
  if (length(x) == 0L) NA_real_ else max(x)
}

# The checks of plan 0038's decision rules and its Amendment 1, one row each: check, value, bound, state (PASS, FAIL,
# INDETERMINATE for the judged checks; REPORTED for the numbers that are shown and not judged), reason. The last row
# is the verdict: NO-GO when any judged check FAILED, else INDETERMINATE when any could not be decided, else GO. An
# empty table decides nothing: INDETERMINATE.
pilot_verdict <- function(shards, n_planned, baseline, cfg, sector_shards = NA_real_) {
  rows <- list()
  add <- function(check, value, bound, state, reason = "") {
    rows[[length(rows) + 1L]] <<- data.frame(check = check, value = as.numeric(value), bound = as.numeric(bound),
                                             state = state, reason = reason, stringsAsFactors = FALSE)
  }
  num <- pilot_num
  comp <- shards[!is.na(shards$n_stars), , drop = FALSE]
  both <- shards[!is.na(shards$n_stars) & !is.na(shards$upload_status), , drop = FALSE]

  add("reported", nrow(both), n_planned, if (nrow(both) == n_planned && n_planned > 0) "PASS" else "INDETERMINATE",
      if (nrow(both) == n_planned && n_planned > 0) "" else "fewer shard jobs reported both phases than were started")

  share <- function(num_col, den_col) if (nrow(comp) == 0L) NA_real_ else sum(num(comp[[num_col]])) / sum(num(comp[[den_col]]))
  nonok <- if (nrow(comp) == 0L) NA_real_ else 1 - sum(num(comp$n_ok)) / sum(num(comp$n_stars))
  add("nonok_share", nonok, cfg$pilot_nonok_max_share,
      if (is.na(nonok)) "INDETERMINATE" else if (nonok < cfg$pilot_nonok_max_share) "PASS" else "FAIL",
      if (is.na(nonok)) "no compute line" else "")
  f429 <- share("n_failed_429", "n_stars")
  add("failed_429_share", f429, cfg$pilot_429_max_share,
      if (is.na(f429)) "INDETERMINATE" else if (f429 < cfg$pilot_429_max_share) "PASS" else "FAIL",
      if (is.na(f429)) "no compute line" else "")

  # Amendment 1, A1: the stars whose search raised an error, of the stars the search handled
  n_err <- sum(num(comp$n_search_error))
  n_handled <- sum(num(comp$n_search_ok)) + n_err
  s_err <- if (nrow(comp) == 0L || is.na(n_handled) || n_handled == 0) NA_real_ else n_err / n_handled
  add("search_error_share", s_err, cfg$pilot_search_error_max_share,
      if (is.na(s_err)) "INDETERMINATE" else if (s_err < cfg$pilot_search_error_max_share) "PASS" else "FAIL",
      if (nrow(comp) == 0L) "no compute line" else if (is.na(s_err)) "the search handled no star" else "")

  st <- shards$upload_status
  up_state <- if (nrow(shards) == 0L) {
    "INDETERMINATE"
  } else if (any(st %in% c("listing_mismatch", "upload_failed"))) {
    "FAIL"
  } else if (any(is.na(st) | !st %in% c("uploaded", "already_on_hub"))) {
    "INDETERMINATE"
  } else {
    "PASS"
  }
  add("upload", sum(st %in% c("uploaded", "already_on_hub")), nrow(shards), up_state,
      if (up_state == "PASS") "" else paste("upload_status:", paste(unique(ifelse(is.na(st), "none", st)), collapse = ", ")))

  rb <- shards$readback_state
  rb_state <- if (nrow(shards) == 0L) {
    "INDETERMINATE"
  } else if (any(rb %in% "FAIL")) {
    "FAIL"
  } else if (all(rb %in% "PASS")) {
    "PASS"
  } else {
    "INDETERMINATE"
  }
  add("readback", sum(rb %in% "PASS"), nrow(shards), rb_state,
      if (rb_state == "PASS") "" else paste("readback_state:", paste(unique(ifelse(is.na(rb), "none", rb)), collapse = ", ")))

  # Amendment 1, A2: the bound is on the peak of the WHOLE process, in every phase that reported. A reported phase
  # (its line was in the log: n_stars, upload_status or readback_state is known) whose peak is NA makes the answer
  # INDETERMINATE; a known peak over the bound is a FAIL, which outranks that.
  peaks <- c(num(shards$peak_rss_bytes)[!is.na(shards$n_stars)],
             num(shards$upload_peak_rss_bytes)[!is.na(shards$upload_status)],
             num(shards$readback_peak_rss_bytes)[!is.na(shards$readback_state)])
  limit <- cfg$pilot_rss_max_gb * PILOT_BYTES_PER_GB
  known <- peaks[!is.na(peaks)]
  rss_state <- if (length(peaks) == 0L) {
    "INDETERMINATE"
  } else if (any(known > limit)) {
    "FAIL"
  } else if (length(known) < length(peaks)) {
    "INDETERMINATE"
  } else {
    "PASS"
  }
  add("peak_rss_bytes", pilot_max_or_na(peaks), limit, rss_state,
      if (length(peaks) == 0L) {
        "no phase line was reported, so no peak memory was recorded"
      } else if (length(known) < length(peaks)) {
        paste0(length(peaks) - length(known), " of ", length(peaks), " reported phase lines gave no peak memory")
      } else {
        ""
      })

  secs <- num(shards$fetch_seconds) + num(shards$write_seconds) # NA for a shard whose compute line is missing
  ratio <- if (all(is.na(secs))) NA_real_ else stats::median(secs, na.rm = TRUE) / baseline$fetch_seconds
  add("fetch_ratio", ratio, cfg$pilot_fetch_ratio_go,
      if (is.na(ratio)) "INDETERMINATE" else if (ratio <= cfg$pilot_fetch_ratio_go) "PASS" else if (ratio > cfg$pilot_fetch_ratio_nogo) "FAIL" else "INDETERMINATE",
      if (is.na(ratio)) "no compute line" else if (ratio > cfg$pilot_fetch_ratio_go && ratio <= cfg$pilot_fetch_ratio_nogo) "above the go bound, not above the no-go bound" else "")

  rep_row <- function(check, value, bound = NA_real_, reason = "") add(check, value, bound, "REPORTED", reason)
  med <- function(x) if (all(is.na(x))) NA_real_ else stats::median(x, na.rm = TRUE)
  rep_row("search_ratio", med(num(comp$search_seconds)) / baseline$search_seconds, NA_real_, "median search seconds over the laptop median")
  rep_row("usable_share", med(num(comp$n_usable) / num(comp$n_stars)), baseline$usable_share, "bound is the laptop median")
  rep_row("rows_per_usable_star", med(num(comp$rows_kept) / num(comp$n_usable)), baseline$rows_per_usable, "bound is the laptop median")
  rep_row("setup_rss_bytes", med(num(comp$setup_rss_bytes)), NA_real_, "median peak memory after the setup, before the shard's work")
  rep_row("shard_rss_increment_bytes", med(num(comp$peak_rss_bytes) - num(comp$setup_rss_bytes)), NA_real_,
          "median of the compute peak minus the setup peak: the shard's own memory; not judged")
  rep_row("mast_failed_429_stars", sum(num(comp$n_failed_429)), NA_real_, "exact: stars whose final failure was HTTP 429")
  rep_row("hf_429_text_count", sum(num(shards$n_429_hf), na.rm = TRUE), NA_real_,
          "reported only: the text 429 in the upload output; may over-count (an echoed line, every attempt) and misses silent retries")
  rep_row("upload_attempts_max", pilot_max_or_na(num(shards$upload_attempts)), cfg$pilot_upload_tries)
  job_secs <- num(shards$setup_seconds) + secs + num(shards$search_seconds) + num(shards$upload_seconds) +
    num(shards$verify_seconds) + num(shards$readback_seconds)
  rep_row("job_seconds_median", med(job_secs), NA_real_, "setup, fetch, write, search, upload, listing and read back; not the runner start or the Nix restore")
  for (j in cfg$pilot_projection_jobs) {
    hours <- if (is.na(sector_shards) || is.na(med(job_secs))) NA_real_ else ceiling(sector_shards / j) * med(job_secs) / 3600
    rep_row(sprintf("projected_sector_hours_at_%d_jobs", as.integer(j)), hours, sector_shards,
            "shards of the sector divided over the jobs, times the median job; not judged")
  }

  out <- do.call(rbind, rows)
  judged <- out$state %in% c("PASS", "FAIL", "INDETERMINATE")
  v <- if (any(out$state[judged] == "FAIL")) "NO-GO" else if (any(out$state[judged] == "INDETERMINATE")) "INDETERMINATE" else "GO"
  out <- rbind(out, data.frame(check = "verdict", value = NA_real_, bound = NA_real_, state = v,
                               reason = paste(out$check[judged & out$state != "PASS"], collapse = ", "), stringsAsFactors = FALSE))
  rownames(out) <- NULL
  out
}

# Write the two tables into `dir`: <prefix>shards.csv and <prefix>verdict.csv. Refuses to overwrite either.
pilot_write_records <- function(shards, verdict, dir, run_id, tag = NULL) {
  stem <- paste0("actions_pilot_", if (!is.null(tag) && nzchar(tag)) paste0(tag, "_") else "")
  paths <- file.path(dir, paste0(stem, c("shards", "verdict"), ".csv"))
  if (any(file.exists(paths))) {
    cli::cli_abort(c("x" = "Refusing to overwrite {.file {basename(paths[file.exists(paths)])}}.",
                     "i" = "A second run gets its own table: pass a tag."))
  }
  shards$run_id <- run_id
  verdict$run_id <- run_id
  utils::write.csv(shards, paths[1], row.names = FALSE)
  utils::write.csv(verdict, paths[2], row.names = FALSE)
  paths
}
