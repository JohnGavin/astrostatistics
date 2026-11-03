# Pipeline metrics: what every run costs, recorded automatically by
# scripts/run_pipeline.R and kept for posterity.
#
# Sources (nothing here touches a target's command or dependencies):
#   * targets::tar_meta() / tar_progress(): per target seconds, bytes, end time,
#     warnings, error, status.
#   * crew worker logs (crew_options_metrics -> autometric): one line per worker
#     every `metrics_seconds`, with the worker's resident memory (rss), CPU and
#     the NAME OF THE TASK IT WAS RUNNING. So memory is attributed to targets
#     exactly, not guessed: a target's peak is the largest rss sampled while
#     that worker ran it. It is the worker PROCESS's memory (a worker never
#     starts from zero: it keeps what earlier targets left), and a target that
#     ends between two samples has NA.
#   * df: free disk, sampled by the watcher (R/disk_guard.R).
# Stored in data/metrics.duckdb (tables runs, targets, workers, disk; append
# only, one run_id per run) and summarised in two committed CSVs.

METRICS_TEXT_MAX <- 500L

# --- schema: the one home of every column and its type -----------------------
metrics_schema <- function() {
  ts <- as.POSIXct(character(), tz = "UTC")
  list(
    runs = tibble::tibble(
      run_id = character(), stage = character(), git_sha = character(),
      started_utc = ts, ended_utc = ts, wall_seconds = double(),
      n_workers = integer(), n_built = integer(), n_errored = integer(),
      n_unfinished = integer(), n_skipped = integer(),
      exit_status = character(), stop_reason = character(),
      free_start_bytes = double(), free_end_bytes = double(),
      free_min_bytes = double(), store_start_bytes = double(),
      store_end_bytes = double(), min_free_gib = double(),
      hard_floor_gib = double(), projected_bytes = double(),
      projected_basis = character(), guard_decision = character(),
      metrics_seconds = double()
    ),
    targets = tibble::tibble(
      run_id = character(), target = character(), family = character(),
      type = character(), status = character(), start_utc = ts, end_utc = ts,
      seconds = double(), bytes = double(), worker = character(),
      pid = integer(), worker_rss_peak_bytes = double(),
      worker_cpu_core_pct_mean = double(), n_samples = integer(),
      warnings = character(), error = character()
    ),
    workers = tibble::tibble(
      run_id = character(), worker = character(), pid = integer(),
      first_utc = ts, last_utc = ts, n_samples = integer(),
      rss_peak_bytes = double(), cpu_core_pct_mean = double(),
      n_targets = integer()
    ),
    disk = tibble::tibble(
      run_id = character(), time_utc = ts, free_bytes = double(),
      main_rss_bytes = double()
    )
  )
}

# Cast `rows` to the column set and types of `template` (errors on a lossy cast
# or a missing column, so schema drift cannot pass silently).
conform_rows <- function(rows, template) {
  missing <- setdiff(names(template), names(rows))
  if (length(missing) > 0L) {
    cli::cli_abort("rows lack column{?s} {.field {missing}}")
  }
  out <- lapply(names(template), function(col) {
    vctrs::vec_cast(rows[[col]], template[[col]])
  })
  names(out) <- names(template)
  tibble::as_tibble(out)
}

metrics_run_id <- function(now = Sys.time(), git_sha = NA_character_) {
  sha <- if (is.na(git_sha) || !nzchar(git_sha)) "nosha" else git_sha
  paste0(format(now, "%Y%m%dT%H%M%SZ", tz = "UTC"), "-", sha)
}

# Bytes held by the targets store's object files (what grows with the run).
store_size_bytes <- function(store = "_targets") {
  f <- list.files(file.path(store, "objects"), recursive = TRUE, full.names = TRUE)
  if (length(f) == 0L) {
    return(0)
  }
  sum(file.size(f), na.rm = TRUE)
}

# --- crew worker logs --------------------------------------------------------
empty_crew_metrics <- function() {
  tibble::tibble(
    worker = character(), pid = integer(),
    time = as.POSIXct(character(), tz = "UTC"), rss_bytes = double(),
    core_pct = double(), cpu_pct = double(), task = character()
  )
}

# Reads every autometric line under `dir`. A line is
#   __AUTOMETRIC__|version|pid|worker|status|epoch|core|cpu|rss|virtual|task|__AUTOMETRIC__
# Lines that do not parse (a log cut off by a killed worker) are dropped and
# counted in attr "n_bad". `since` (POSIXct) drops older samples.
read_crew_metrics <- function(dir, since = NULL) {
  empty <- empty_crew_metrics()
  files <- if (dir.exists(dir)) list.files(dir, full.names = TRUE) else character()
  parts <- list()
  n_bad <- 0L
  for (f in files) {
    lines <- readLines(f, warn = FALSE)
    lines <- lines[startsWith(lines, "__AUTOMETRIC__|")]
    if (length(lines) == 0L) next
    p <- strsplit(lines, "|", fixed = TRUE)
    good <- lengths(p) == 12L
    n_bad <- n_bad + sum(!good)
    if (!any(good)) next
    m <- do.call(rbind, p[good])
    num <- m[, c(3L, 5L, 6L, 7L, 8L, 9L), drop = FALSE]
    num_ok <- apply(num, 1L, function(r) all(grepl("^[0-9]+(\\.[0-9]+)?$", r))) &
      m[, 12L] == "__AUTOMETRIC__" & m[, 5L] == "0"
    n_bad <- n_bad + sum(!num_ok)
    m <- m[num_ok, , drop = FALSE]
    if (nrow(m) == 0L) next
    parts[[length(parts) + 1L]] <- tibble::tibble(
      worker = m[, 4L], pid = as.integer(m[, 3L]),
      time = as.POSIXct(as.numeric(m[, 6L]), origin = "1970-01-01", tz = "UTC"),
      rss_bytes = as.numeric(m[, 9L]), core_pct = as.numeric(m[, 7L]),
      cpu_pct = as.numeric(m[, 8L]), task = m[, 11L]
    )
  }
  out <- if (length(parts) == 0L) empty else dplyr::bind_rows(parts)
  if (!is.null(since)) {
    out <- out[out$time >= since, , drop = FALSE]
  }
  attr(out, "n_bad") <- n_bad
  out
}

# --- per-target rows ---------------------------------------------------------
# Pure. meta = tar_meta(fields = c("time","seconds","bytes","warnings","error",
# "parent","type")); progress = tar_progress(); deployment = NULL or a table
# (name, deployment); crew = read_crew_metrics(). One row per target that was
# not skipped in the last tar_make (the parent rows of dynamic branching, whose
# seconds are the sum of their branches, are left out so nothing is counted
# twice). `slack_s` widens a target's [start, end] window to absorb the
# one-second resolution of tar_meta time and the sampling gap.
build_target_rows <- function(run_id, meta, progress, deployment = NULL,
                              crew = empty_crew_metrics(),
                              slack_s = 6, since = NULL) {
  tpl <- metrics_schema()$targets
  prog <- progress[!is.na(progress$progress) & progress$progress != "skipped", ,
                   drop = FALSE]
  if (nrow(prog) == 0L) {
    return(tpl)
  }
  x <- dplyr::left_join(
    tibble::tibble(target = prog$name, status = prog$progress),
    tibble::as_tibble(meta), by = c("target" = "name")
  )
  x <- x[is.na(x$type) | x$type != "pattern", , drop = FALSE]
  n <- nrow(x)
  if (n == 0L) {
    return(tpl)
  }
  # A target still dispatched/started when the run stopped has only its OLD
  # build's metadata: not this run's measurement.
  open <- x$status %in% c("dispatched", "started", "canceled")
  x$time[open] <- as.POSIXct(NA)
  x$seconds[open] <- NA_real_
  x$bytes[open] <- NA_real_
  x$warnings[open] <- NA_character_
  x$error[open] <- NA_character_
  # tar_progress and tar_meta describe the LAST tar_make: a run that died
  # before starting leaves the previous run's rows, which `since` removes.
  if (!is.null(since)) {
    stale <- x$status %in% c("completed", "errored") & !is.na(x$time) &
      x$time < since - 2
    x <- x[!stale, , drop = FALSE]
  }
  n <- nrow(x)
  if (n == 0L) {
    return(tpl)
  }
  end <- as.POSIXct(x$time, tz = "UTC")
  start <- end - x$seconds
  by_task <- split(seq_len(nrow(crew)), crew$task)
  worker <- rep(NA_character_, n)
  pid <- rep(NA_integer_, n)
  rss <- rep(NA_real_, n)
  cpu <- rep(NA_real_, n)
  nsm <- rep(0L, n)
  for (i in which(x$target %in% names(by_task))) {
    s <- crew[by_task[[x$target[i]]], , drop = FALSE]
    if (!is.na(end[i]) && !is.na(start[i])) {
      s <- s[s$time >= start[i] - slack_s & s$time <= end[i] + slack_s, , drop = FALSE]
    }
    if (nrow(s) == 0L) next
    worker[i] <- s$worker[which.max(s$rss_bytes)]
    pid[i] <- s$pid[which.max(s$rss_bytes)]
    rss[i] <- max(s$rss_bytes)
    cpu[i] <- mean(s$core_pct)
    nsm[i] <- nrow(s)
  }
  if (!is.null(deployment)) {
    is_main <- x$target %in% deployment$name[deployment$deployment == "main"]
    worker[is_main & is.na(worker)] <- "main"
  }
  clip <- function(v) ifelse(is.na(v), NA_character_, substr(v, 1L, METRICS_TEXT_MAX))
  conform_rows(tibble::tibble(
    run_id = run_id, target = x$target,
    family = ifelse(is.na(x$parent), x$target, x$parent),
    type = x$type, status = x$status, start_utc = start, end_utc = end,
    seconds = x$seconds, bytes = x$bytes, worker = worker, pid = pid,
    worker_rss_peak_bytes = rss, worker_cpu_core_pct_mean = cpu,
    n_samples = nsm, warnings = clip(x$warnings), error = clip(x$error)
  ), tpl)
}

# Per worker process: samples, peak memory, mean CPU, targets run.
build_worker_rows <- function(run_id, crew, target_rows) {
  tpl <- metrics_schema()$workers
  if (nrow(crew) == 0L) {
    return(tpl)
  }
  g <- split(seq_len(nrow(crew)), crew$worker)
  conform_rows(dplyr::bind_rows(lapply(names(g), function(w) {
    s <- crew[g[[w]], , drop = FALSE]
    tibble::tibble(
      run_id = run_id, worker = w, pid = s$pid[1L], first_utc = min(s$time),
      last_utc = max(s$time), n_samples = nrow(s),
      rss_peak_bytes = max(s$rss_bytes), cpu_core_pct_mean = mean(s$core_pct),
      n_targets = sum(target_rows$worker == w, na.rm = TRUE)
    )
  })), tpl)
}

# Committed per-run summary: one row per target family plus one "(all)" row.
build_summary_rows <- function(target_rows, run_id, stage, git_sha, timestamp_utc) {
  one <- function(d, fam) {
    tibble::tibble(
      run_id = run_id, stage = stage, family = fam,
      n_built = sum(d$status == "completed"),
      n_errored = sum(d$status == "errored"),
      n_warned = sum(!is.na(d$warnings)),
      seconds_sum = sum(d$seconds, na.rm = TRUE),
      seconds_max = if (all(is.na(d$seconds))) NA_real_ else max(d$seconds, na.rm = TRUE),
      bytes_sum = sum(d$bytes, na.rm = TRUE),
      peak_rss_mb_max = if (all(is.na(d$worker_rss_peak_bytes))) NA_real_ else
        max(d$worker_rss_peak_bytes, na.rm = TRUE) / 1e6,
      timestamp_utc = timestamp_utc, git_sha = git_sha
    )
  }
  fams <- split(target_rows, target_rows$family)
  dplyr::bind_rows(
    one(target_rows, "(all)"),
    lapply(names(fams), function(f) one(fams[[f]], f))
  )
}

# Append to the committed summary CSV; refuses a run_id already in it.
append_metrics_summary <- function(rows, csv) {
  old <- if (file.exists(csv)) {
    utils::read.csv(csv, stringsAsFactors = FALSE,
                    colClasses = c(run_id = "character", stage = "character",
                                   family = "character", git_sha = "character",
                                   timestamp_utc = "character"))
  } else {
    NULL
  }
  if (!is.null(old) && any(old$run_id %in% rows$run_id)) {
    cli::cli_abort(c(
      "x" = "{.path {csv}} already holds rows for run {.val {unique(rows$run_id)}}.",
      "i" = "Rows are appended, never overwritten; every run has its own run id."
    ))
  }
  all <- dplyr::bind_rows(old, as.data.frame(rows))
  dir.create(dirname(csv), showWarnings = FALSE, recursive = TRUE)
  utils::write.csv(all, csv, row.names = FALSE, na = "")
  invisible(all)
}

# Rows for plans/run_log.csv (the existing hand-chosen per-step log): run totals
# under steps "pm:*", so one file still answers "what did run X cost".
build_pm_run_log_rows <- function(run, stage, n_workers, target_rows, wall_seconds,
                                  store_end_bytes, free_min_bytes, timestamp_utc,
                                  git_sha) {
  mk <- function(step, n, secs = NA_real_, bout = NA_real_) {
    run_log_row(stage, run, step, n, n_workers, secs, NA_real_, bout,
                timestamp_utc, git_sha)
  }
  dplyr::bind_rows(
    mk("pm:total_wall", nrow(target_rows), wall_seconds),
    mk("pm:targets_built", sum(target_rows$status == "completed"),
       sum(target_rows$seconds, na.rm = TRUE)),
    mk("pm:store_bytes", NA_integer_, bout = store_end_bytes),
    mk("pm:free_min_bytes", NA_integer_, bout = free_min_bytes)
  )
}

# --- DuckDB ------------------------------------------------------------------
metrics_connect <- function(path) {
  dir.create(dirname(path), showWarnings = FALSE, recursive = TRUE)
  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = path)
  for (nm in names(metrics_schema())) {
    if (!DBI::dbExistsTable(con, nm)) {
      DBI::dbCreateTable(con, nm, metrics_schema()[[nm]])
    }
  }
  con
}

# Append one run's rows in one transaction; refuses an existing run_id.
metrics_append_run <- function(con, runs, targets, workers, disk) {
  tpl <- metrics_schema()
  rid <- unique(runs$run_id)
  if (length(rid) != 1L) {
    cli::cli_abort("metrics_append_run takes exactly one run.")
  }
  if (rid %in% DBI::dbReadTable(con, "runs")$run_id) {
    cli::cli_abort(c(
      "x" = "metrics already hold run {.val {rid}}.",
      "i" = "Rows are appended, never overwritten; every run has its own run id."
    ))
  }
  rows <- list(
    runs = conform_rows(runs, tpl$runs),
    targets = conform_rows(targets, tpl$targets),
    workers = conform_rows(workers, tpl$workers),
    disk = conform_rows(disk, tpl$disk)
  )
  DBI::dbBegin(con)
  ok <- FALSE
  on.exit(if (!ok) DBI::dbRollback(con), add = TRUE)
  for (nm in names(rows)) {
    if (nrow(rows[[nm]]) > 0L) {
      DBI::dbAppendTable(con, nm, as.data.frame(rows[[nm]]))
    }
  }
  DBI::dbCommit(con)
  ok <- TRUE
  invisible(rows)
}

# Read the last run's records out of the store (after tar_make has finished).
# Run from the project directory (tar_manifest needs the script).
read_run_records <- function(store = "_targets", crew_dir, since, script = "_targets.R") {
  meta <- targets::tar_meta(
    fields = c("time", "seconds", "bytes", "warnings", "error", "parent", "type"),
    store = store
  )
  # A run that died before targets rewrote the progress file leaves the
  # previous run's file: older than this run, it describes nothing of it.
  pfile <- file.path(store, "meta", "progress")
  progress <- if (file.exists(pfile) && file.mtime(pfile) >= since - 2) {
    targets::tar_progress(store = store)
  } else {
    tibble::tibble(name = character(), progress = character())
  }
  dep <- try(
    targets::tar_manifest(fields = c("name", "deployment"), script = script,
                          callr_function = callr::r),
    silent = TRUE
  )
  if (inherits(dep, "try-error")) {
    cli::cli_warn("tar_manifest failed; targets run on the main process are not labelled {.val main}.")
    dep <- NULL
  }
  list(
    meta = meta, progress = progress, deployment = dep,
    crew = read_crew_metrics(crew_dir, since = since)
  )
}
