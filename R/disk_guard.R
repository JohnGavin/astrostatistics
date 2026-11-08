# Disk-space guard for a long pipeline run (scripts/run_pipeline.R).
#
# Three decisions, all pure functions of numbers so they can be tested on fake
# free-space values:
#   1. before the run: is there room for the run's projected growth plus the
#      floor?  (disk_guard_decision)
#   2. during the run: has free space fallen below the hard floor?
#      (disk_watch_step)
#   3. stopping a running tar_make cleanly when (2) says stop
#      (watch_tar_make). targets resumes the next run from its store.
# A free-space reading that cannot be made is INDETERMINATE (exit code 3),
# never "ok": the three outcomes are ok / refuse / cannot tell.

GIB <- 1024^3

# Free bytes on the volume that holds `path`, from POSIX `df -Pk`; NA_real_
# when df is missing, fails, or prints something that is not a df table.
# `df_cmd` is a parameter only so a test can point it at a stub.
free_disk_bytes <- function(path = ".", df_cmd = "df") {
  res <- try(
    processx::run(df_cmd, c("-Pk", path), error_on_status = FALSE, timeout = 20),
    silent = TRUE
  )
  if (inherits(res, "try-error") || !identical(res$status, 0L)) {
    return(NA_real_)
  }
  lines <- strsplit(res$stdout, "\n", fixed = TRUE)[[1]]
  lines <- lines[nzchar(trimws(lines))]
  if (length(lines) < 2L) {
    return(NA_real_)
  }
  fields <- strsplit(trimws(lines[length(lines)]), "[[:space:]]+")[[1]]
  # Filesystem 1024-blocks Used Available Capacity Mounted-on
  if (length(fields) < 6L || !grepl("^[0-9]+$", fields[4L])) {
    return(NA_real_)
  }
  as.numeric(fields[4L]) * 1024
}

# Decision before the run. `projected_bytes` is the growth expected from this
# run (project_new_bytes()); NA means there was no measured basis, which is
# said in the reason and does not by itself block (the watcher still guards
# the hard floor). Returns list(decision, exit_code, reason, ...).
disk_guard_decision <- function(free_bytes, projected_bytes, floor_gib) {
  if (!is.numeric(floor_gib) || length(floor_gib) != 1L || is.na(floor_gib) ||
        floor_gib < 0) {
    cli::cli_abort(c(
      "x" = "{.arg floor_gib} must be one non-negative number.",
      "i" = "It is the free space (GiB) that must remain after the run's projected growth."
    ))
  }
  basis <- if (is.na(projected_bytes)) "no projection (no measured bytes per branch)" else "projection used"
  if (is.na(free_bytes)) {
    return(list(
      decision = "indeterminate", exit_code = 3L,
      reason = "free disk space could not be read (df missing or unparseable); not starting",
      free_bytes = NA_real_, projected_bytes = projected_bytes, floor_gib = floor_gib
    ))
  }
  need <- if (is.na(projected_bytes)) 0 else projected_bytes
  left <- free_bytes - need
  if (left < floor_gib * GIB) {
    return(list(
      decision = "refuse", exit_code = 1L,
      reason = sprintf(
        "free %.1f GiB minus projected growth %.1f GiB leaves %.1f GiB, below the %.1f GiB floor (%s)",
        free_bytes / GIB, need / GIB, left / GIB, floor_gib, basis
      ),
      free_bytes = free_bytes, projected_bytes = projected_bytes, floor_gib = floor_gib
    ))
  }
  list(
    decision = "ok", exit_code = 0L,
    reason = sprintf(
      "free %.1f GiB minus projected growth %.1f GiB leaves %.1f GiB, above the %.1f GiB floor (%s)",
      free_bytes / GIB, need / GIB, left / GIB, floor_gib, basis
    ),
    free_bytes = free_bytes, projected_bytes = projected_bytes, floor_gib = floor_gib
  )
}

# Growth the run is expected to add to the store: for each per-star parent
# target (config disk_per_star_parents), the mean stored bytes of its existing
# branches times the branches still missing (planned_n - existing). `meta` is
# tar_meta(fields = c("parent", "bytes")). A changed sample replaces rather than
# adds branches and leaves orphans that this does not count; the watcher's hard
# floor covers that. NA when no parent has any measured branch.
project_new_bytes <- function(meta, parents, planned_n) {
  total <- 0
  measured <- character()
  for (p in parents) {
    b <- meta$bytes[!is.na(meta$parent) & meta$parent == p & !is.na(meta$bytes)]
    if (length(b) == 0L) next
    measured <- c(measured, p)
    total <- total + mean(b) * max(0, planned_n - length(b))
  }
  if (length(measured) == 0L) {
    return(list(bytes = NA_real_, basis = "none"))
  }
  list(bytes = total, basis = paste(measured, collapse = ","))
}

# One step of the watcher. `unreadable` counts consecutive failed readings so
# far. Returns list(action = "ok"|"stop", unreadable, reason). A single failed
# reading is tolerated; `max_unreadable` in a row stops the run, because a run
# that cannot see the disk cannot be kept inside it.
disk_watch_step <- function(free_bytes, hard_floor_bytes, unreadable = 0L,
                            max_unreadable = 5L) {
  if (is.na(free_bytes)) {
    unreadable <- unreadable + 1L
    if (unreadable >= max_unreadable) {
      return(list(action = "stop", unreadable = unreadable,
                  reason = sprintf("free space unreadable %d times in a row", unreadable)))
    }
    return(list(action = "ok", unreadable = unreadable, reason = NA_character_))
  }
  if (free_bytes < hard_floor_bytes) {
    return(list(
      action = "stop", unreadable = 0L,
      reason = sprintf("free %.2f GiB fell below the hard floor %.2f GiB",
                       free_bytes / GIB, hard_floor_bytes / GIB)
    ))
  }
  list(action = "ok", unreadable = 0L, reason = NA_character_)
}

# Resident memory (bytes) of a callr/processx process; NA if it cannot be read.
process_rss_bytes <- function(proc) {
  res <- try(ps::ps_memory_info(proc$as_ps_handle())[["rss"]], silent = TRUE)
  if (inherits(res, "try-error")) NA_real_ else as.numeric(res)
}

# Run tar_make() in a background R process and watch free space. When the
# watcher decides to stop, the process gets SIGINT (targets stops after
# recording what it has; the next tar_make resumes), and is killed with its
# whole process tree only if it has not exited after `grace_s`.
# Returns list(samples, stopped, stop_reason, exit_status, log_file).
watch_tar_make <- function(project_dir, script = "_targets.R", store = "_targets",
                           hard_floor_bytes, poll_s = 30,
                           free_fn = free_disk_bytes, max_unreadable = 5L,
                           grace_s = 60, log_file, names = NULL) {
  # targets' own background mode (callr_function = callr::r_bg) evaluates
  # _targets.R exactly as tar_make() does, so globals such as the per-stage
  # CFG_* lists reach the crew workers; it returns the process.
  # `names`: NULL builds every outdated target; a character vector builds only
  # those targets and their outdated ancestors (tar_make's own `names`).
  callr_args <- utils::modifyList(
    targets::tar_callr_args_default(callr::r_bg),
    list(stdout = log_file, stderr = "2>&1", supervise = TRUE)
  )
  proc <- withr::with_dir(project_dir, {
    if (is.null(names)) {
      targets::tar_make(script = script, store = store, callr_function = callr::r_bg,
                        callr_arguments = callr_args)
    } else {
      # the names are written into the call, so the background process needs
      # no variable of this function
      rlang::inject(targets::tar_make(
        names = tidyselect::all_of(!!as.character(names)),
        script = script, store = store, callr_function = callr::r_bg,
        callr_arguments = callr_args
      ))
    }
  })
  samples <- list()
  take <- function() {
    s <- tibble::tibble(
      time = Sys.time(), free_bytes = free_fn(project_dir),
      main_rss_bytes = process_rss_bytes(proc)
    )
    samples[[length(samples) + 1L]] <<- s
    s$free_bytes
  }
  unreadable <- 0L
  stopped <- FALSE
  stop_reason <- NA_character_
  repeat {
    step <- disk_watch_step(take(), hard_floor_bytes, unreadable, max_unreadable)
    unreadable <- step$unreadable
    if (identical(step$action, "stop")) {
      stopped <- TRUE
      stop_reason <- step$reason
      break
    }
    waited <- 0
    while (waited < poll_s && proc$is_alive()) {
      Sys.sleep(0.25)
      waited <- waited + 0.25
    }
    if (!proc$is_alive()) break
  }
  if (stopped && proc$is_alive()) {
    kids <- try(ps::ps_children(proc$as_ps_handle(), recursive = TRUE), silent = TRUE)
    proc$interrupt()
    proc$wait(grace_s * 1000)
    if (proc$is_alive()) {
      proc$kill_tree()
    }
    if (!inherits(kids, "try-error")) {
      for (k in kids) {
        if (isTRUE(try(ps::ps_is_running(k), silent = TRUE))) {
          try(ps::ps_kill(k), silent = TRUE)
        }
      }
    }
  }
  proc$wait(5000)
  take()
  # The background process exits 0 even when tar_make failed: targets hands
  # the error back as the RESULT (a "tar_condition_targets" object), or callr
  # raises it. A stopped run is reported as stopped, not as a failure.
  res <- try(proc$get_result(), silent = TRUE)
  failure <- NA_character_
  if (!stopped) {
    cond <- if (inherits(res, "try-error")) {
      attr(res, "condition")
    } else if (inherits(res, "tar_condition_targets")) {
      res$condition
    }
    if (!is.null(cond)) {
      failure <- substr(conditionMessage(cond), 1L, 500L)
    }
  }
  list(
    samples = dplyr::bind_rows(samples), stopped = stopped,
    stop_reason = stop_reason, exit_status = proc$get_exit_status(),
    failure = failure, log_file = log_file
  )
}
