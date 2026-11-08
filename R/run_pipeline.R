# One pipeline run, guarded and recorded (the body of scripts/run_pipeline.R).
# Takes its settings as `cfg` (a list; the script passes CONFIG) so it can run
# on a scratch project in tests. Order: disk guard -> tar_make in a background
# process under the free-space watcher -> collect metrics -> DuckDB, committed
# summary CSV, run_log.
# Exit codes: 0 ok; 1 refused for space, stopped for space, or the run failed;
# 3 could not tell (free space unreadable, or the run finished but the
# recording failed).

RUN_PIPELINE_CFG_KEYS <- c(
  "metrics_db", "metrics_csv", "run_log_csv", "data_dir", "metrics_seconds",
  "disk_min_free_gib", "disk_hard_floor_gib", "disk_poll_seconds",
  "disk_per_star_parents", "n_stars", "n_workers"
)

# `script` and `store` name the targets project (the default is the main one;
# PIPELINE_PROJECTS in config.R lists the others). Both are paths relative to
# `project_dir`. `names`: NULL runs every outdated target; a character vector
# runs only those targets and their outdated ancestors.
run_pipeline_with_metrics <- function(project_dir, cfg, stage,
                                      git_sha = NA_character_,
                                      free_fn = free_disk_bytes, grace_s = 60,
                                      script = "_targets.R", store = "_targets",
                                      names = NULL) {
  miss <- setdiff(RUN_PIPELINE_CFG_KEYS, names(cfg))
  if (length(miss) > 0L) {
    cli::cli_abort("cfg lacks setting{?s} {.field {miss}}")
  }
  project_dir <- normalizePath(project_dir, mustWork = TRUE)
  if (!file.exists(file.path(project_dir, script))) {
    cli::cli_abort("no targets script {.file {script}} in {.path {project_dir}}")
  }
  withr::local_dir(project_dir)
  started <- Sys.time()
  run_id <- metrics_run_id(started, git_sha)
  crew_dir <- file.path(cfg$data_dir, "metrics", "crew")
  stamp <- format(started, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

  # 1. before the run: room for the projected growth plus the floor?
  free0 <- free_fn(project_dir)
  store0 <- store_size_bytes(store)
  has_meta <- file.exists(file.path(store, "meta", "meta"))
  proj <- if (has_meta) {
    project_new_bytes(
      targets::tar_meta(fields = c("parent", "bytes"), store = store),
      cfg$disk_per_star_parents, cfg$n_stars
    )
  } else {
    list(bytes = NA_real_, basis = "none")
  }
  decision <- disk_guard_decision(free0, proj$bytes, cfg$disk_min_free_gib)
  cli::cli_alert_info("run {.val {run_id}}: disk guard {decision$decision}: {decision$reason}")

  run_row <- function(ended, exit_status, stop_reason, n, free_end, free_min,
                      store_end) {
    tibble::tibble(
      run_id = run_id, stage = stage, git_sha = git_sha, started_utc = started,
      ended_utc = ended, wall_seconds = as.numeric(difftime(ended, started, units = "secs")),
      n_workers = cfg$n_workers, n_built = n$built, n_errored = n$errored,
      n_unfinished = n$unfinished, n_skipped = n$skipped,
      exit_status = exit_status, stop_reason = stop_reason,
      free_start_bytes = free0, free_end_bytes = free_end,
      free_min_bytes = free_min, store_start_bytes = store0,
      store_end_bytes = store_end, min_free_gib = cfg$disk_min_free_gib,
      hard_floor_gib = cfg$disk_hard_floor_gib, projected_bytes = proj$bytes,
      projected_basis = proj$basis, guard_decision = decision$decision,
      metrics_seconds = cfg$metrics_seconds
    )
  }
  no_counts <- list(built = 0L, errored = 0L, unfinished = 0L, skipped = 0L)
  tpl <- metrics_schema()
  record_db <- function(runs, targets, workers, disk) {
    con <- metrics_connect(cfg$metrics_db)
    on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
    metrics_append_run(con, runs, targets, workers, disk)
  }

  if (!identical(decision$decision, "ok")) {
    ended <- Sys.time()
    status <- if (identical(decision$decision, "refuse")) "refused_for_space" else "indeterminate"
    disk <- tibble::tibble(run_id = run_id, time_utc = started, free_bytes = free0,
                           main_rss_bytes = NA_real_)
    rec <- try(record_db(
      run_row(ended, status, decision$reason, no_counts, free0, free0, store0),
      tpl$targets, tpl$workers, disk
    ), silent = TRUE)
    if (inherits(rec, "try-error")) {
      cli::cli_alert_danger("could not record the refused run: {conditionMessage(attr(rec, 'condition'))}")
    }
    return(list(exit_code = decision$exit_code, run_id = run_id, decision = decision))
  }

  # 2. the run, watched
  dir.create(file.path(cfg$data_dir, "metrics"), showWarnings = FALSE, recursive = TRUE)
  log_file <- file.path(cfg$data_dir, "metrics", paste0("tar_make_", run_id, ".log"))
  w <- watch_tar_make(
    project_dir, script = script, store = store,
    hard_floor_bytes = cfg$disk_hard_floor_gib * GIB,
    poll_s = cfg$disk_poll_seconds, free_fn = free_fn, grace_s = grace_s,
    log_file = file.path(project_dir, log_file), names = names
  )
  ended <- Sys.time()

  # 3. collect and record
  rec <- tryCatch({
    r <- read_run_records(store, crew_dir, since = started - 1, script = script)
    trows <- build_target_rows(run_id, r$meta, r$progress, r$deployment, r$crew,
                               since = started)
    wrows <- build_worker_rows(run_id, r$crew, trows)
    disk <- dplyr::bind_rows(
      tibble::tibble(run_id = run_id, time_utc = started, free_bytes = free0,
                     main_rss_bytes = NA_real_),
      tibble::tibble(run_id = run_id, time_utc = w$samples$time,
                     free_bytes = w$samples$free_bytes,
                     main_rss_bytes = w$samples$main_rss_bytes)
    )
    free_end <- w$samples$free_bytes[nrow(w$samples)]
    free_min <- if (all(is.na(disk$free_bytes))) NA_real_ else min(disk$free_bytes, na.rm = TRUE)
    store_end <- store_size_bytes(store)
    prog <- r$progress$progress
    counts <- list(
      built = sum(trows$status == "completed"),
      errored = sum(trows$status == "errored"),
      unfinished = sum(trows$status %in% c("dispatched", "started", "canceled")),
      skipped = sum(prog == "skipped", na.rm = TRUE)
    )
    status <- if (w$stopped) {
      "stopped_for_space"
    } else if (!is.na(w$failure) || !identical(w$exit_status, 0L) ||
                 counts$errored > 0L) {
      "failed"
    } else {
      "ok"
    }
    reason <- if (is.na(w$stop_reason)) w$failure else w$stop_reason
    runs <- run_row(ended, status, reason, counts, free_end, free_min, store_end)
    record_db(runs, trows, wrows, disk)
    append_metrics_summary(
      build_summary_rows(trows, run_id, stage, git_sha, stamp), cfg$metrics_csv
    )
    append_run_log(
      build_pm_run_log_rows(run_id, stage, cfg$n_workers, trows, runs$wall_seconds,
                            store_end, free_min, stamp, git_sha),
      cfg$run_log_csv, cfg$data_dir
    )
    list(status = status, runs = runs, targets = trows, workers = wrows, disk = disk)
  }, error = function(e) e)

  if (inherits(rec, "error")) {
    cli::cli_alert_danger("run finished but recording failed: {conditionMessage(rec)}")
    return(list(exit_code = 3L, run_id = run_id, decision = decision, watch = w))
  }
  cli::cli_alert_info(
    "run {.val {run_id}} {rec$status}: {rec$runs$n_built} built, {rec$runs$n_skipped} skipped, {rec$runs$n_errored} errored in {round(rec$runs$wall_seconds, 1)} s"
  )
  if (w$stopped) {
    cli::cli_alert_warning("stopped for space: {w$stop_reason}; run again to resume from the store")
  }
  c(list(exit_code = if (identical(rec$status, "ok")) 0L else 1L, run_id = run_id,
         decision = decision, watch = w), rec)
}

# ---- the command line of scripts/run_pipeline.R ------------------------------------------------
# Kept here, not in the script, so a test can drive it with a stand-in runner.

# The targets tar_make() would run for `names` (NULL = all): the outdated ones among those targets
# and their ancestors. Evaluates the targets script; makes no request and builds nothing.
pipeline_would_run <- function(project_dir, script, store, names = NULL) {
  withr::with_dir(project_dir, {
    if (is.null(names)) {
      targets::tar_outdated(script = script, store = store)
    } else {
      rlang::inject(targets::tar_outdated(
        names = tidyselect::all_of(!!as.character(names)), script = script, store = store
      ))
    }
  })
}

# Does the run touch the network? `would_run`: targets that would run; `network`: the project's
# PIPELINE_NETWORK_TARGETS entry, or NULL when it has none. "ok" (none of them is a network target),
# "refuse" (some is; `blocked` names them) or "indeterminate" (no list, so it cannot be told).
offline_decision <- function(would_run, network) {
  if (is.null(network)) {
    return(list(decision = "indeterminate", blocked = character()))
  }
  blocked <- intersect(would_run, network)
  list(decision = if (length(blocked) > 0L) "refuse" else "ok", blocked = blocked)
}

# Parses the arguments; ok = FALSE is a usage error.
parse_pipeline_args <- function(args, projects) {
  flags <- grep("^--", args, value = TRUE)
  pos <- setdiff(args, flags)
  project <- "main"
  names_arg <- NULL
  offline <- FALSE
  bad <- character()
  for (fl in flags) {
    if (grepl("^--project=", fl)) {
      project <- sub("^--project=", "", fl)
    } else if (grepl("^--names=", fl)) {
      nm <- trimws(strsplit(sub("^--names=", "", fl), ",", fixed = TRUE)[[1]])
      nm <- unique(nm[nzchar(nm)])
      if (length(nm) == 0L) bad <- c(bad, fl) else names_arg <- nm
    } else if (identical(fl, "--offline")) {
      offline <- TRUE
    } else {
      bad <- c(bad, fl)
    }
  }
  ok <- length(pos) <= 1L && length(bad) == 0L && project %in% names(projects)
  list(ok = ok, project = project, stage = if (length(pos) == 1L) pos[1] else NULL,
       names = names_arg, offline = offline)
}

# The whole script: returns the exit code (0 ok, 1 failed or refused for space, 2 usage or refused as
# not offline, 3 could not tell). `run_fn` and `outdated_fn` are replaced in tests.
run_pipeline_cli <- function(args, root, projects = PIPELINE_PROJECTS,
                             network = PIPELINE_NETWORK_TARGETS,
                             run_fn = run_pipeline_with_metrics,
                             outdated_fn = pipeline_would_run,
                             sha = NA_character_) {
  a <- parse_pipeline_args(args, projects)
  if (!a$ok) {
    message("usage: run_pipeline.R [stage] [--project=", paste(names(projects), collapse = "|"),
            "] [--names=a,b,...] [--offline]")
    return(2L)
  }
  proj <- projects[[a$project]]
  # the targets script of the sharded projects picks its config from this
  withr::local_envvar(ASTRO_PROJECT = a$project)
  cfg <- get(proj$config, envir = globalenv())
  stage <- if (is.null(a$stage)) cfg$stage else a$stage

  if (a$offline) {
    would_run <- tryCatch(
      outdated_fn(root, proj$script, proj$store, a$names),
      error = function(e) e
    )
    if (inherits(would_run, "error")) {
      message("--offline: could not tell which targets would run: ", conditionMessage(would_run))
      return(3L)
    }
    d <- offline_decision(would_run, network[[a$project]])
    if (identical(d$decision, "indeterminate")) {
      message("--offline: PIPELINE_NETWORK_TARGETS (config.R) has no entry for project '", a$project,
              "', so it cannot be told whether the run touches the network; nothing was run")
      return(3L)
    }
    if (identical(d$decision, "refuse")) {
      message("--offline: refusing to run; these targets would run and make network requests: ",
              paste(d$blocked, collapse = ", "), "; nothing was run")
      return(2L)
    }
  }
  res <- run_fn(root, cfg, stage, git_sha = sha, script = proj$script, store = proj$store,
                names = a$names)
  res$exit_code
}
