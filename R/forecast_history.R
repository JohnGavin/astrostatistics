# The forecast history (plans/0029-forecast-history.md): a point-in-time record of the recomputed forward forecast of
# signal A, one row group per run that changed anything, with what the forecast was made from (code, settings, inputs,
# environment). plans/forecast_history.csv and plans/forecast_history_sources.csv are written ONLY by
# forecast_history_append(), called ONLY from the target forecast_history_file; the database gets them as an argument.
#
# Every hash here is sha256 of a canonical byte form (forecast_history_hash()), never serialize() or rlang::hash(), whose
# bytes change across R versions.

# The project functions named in the commands of forecast_table's ancestors in _targets.R (the code that makes the forecast);
# forecast_history_code_hash() walks their call graph. A test (tests/testthat/test-forecast-history.R, test 6) compares this
# list with the pipeline's own manifest, so a new function in those commands that is not listed here fails the suite.
FORECAST_HISTORY_CODE_ROOTS <- c(
  "fetch_mast_sectors_claims", "fetch_prereg_ephemeris", "fetch_reduce_sector_or_skip", "fetch_reduce_star",
  "forecast_assert_fit_matches", "forecast_fit", "forecast_forward", "forecast_frozen_table", "forecast_inputs",
  "other_years_branch_input", "other_years_plan", "read_control_claims", "timing_epoch_run", "timing_prepare_all",
  "timing_run"
)

# The columns of the two committed files, in file order. In the history, row_hash sits after the stamps and before the
# frozen-format columns; it covers every other field of its row (as text, exactly as written).
FORECAST_HISTORY_STAMPS <- c("run_key", "run_utc", "git_sha", "git_dirty", "r_version", "code_hash", "settings_hash",
                             "inputs_hash", "env_hash", "forecast_hash", "frozen_sha256")
FORECAST_HISTORY_TABLE_COLUMNS <- c("row_type", "star", "signal", "source", "sector", "cycle", "alias", "weight", "mean_btjd",
                                    "sd_d", "median_btjd", "lo68_btjd", "hi68_btjd", "lo95_btjd", "hi95_btjd", "scale_s",
                                    "n_alias", "hyp")
FORECAST_HISTORY_HEADER <- c(FORECAST_HISTORY_STAMPS, "row_hash", FORECAST_HISTORY_TABLE_COLUMNS)
FORECAST_HISTORY_SOURCES_HEADER <- c("run_key", "input", "part", "source", "content_hash", "row_hash")
# The cause hashes, in the order `changed` names them.
FORECAST_HISTORY_CAUSES <- c(settings = "settings_hash", code = "code_hash", inputs = "inputs_hash", env = "env_hash")

# ---- the canonical hash ----------------------------------------------------------------------------------------------

# Canonical bytes of a value. Numbers: writeBin(as.double(x), raw(), endian = "little") (-0 normalised to 0); text: UTF-8,
# each element preceded by its byte length, joined with tabs; lists and data frames: sorted names plus their elements'
# hashes (an unnamed list keeps its order); NULL a fixed tag; anything else (a function, an environment) its deparsed text.
# A type tag and the length lead each vector, so 1, "1", TRUE and c(1, 1) never collide.
forecast_history_bytes <- function(x) {
  if (is.null(x)) {
    return(charToRaw("N\n"))
  }
  if (is.factor(x)) {
    x <- as.character(x)
  }
  if (is.list(x)) {
    tag <- if (is.data.frame(x)) "D" else "L"
    nm <- names(x)
    ord <- if (is.null(nm)) seq_along(x) else order(nm, method = "radix")
    nm <- if (is.null(nm)) as.character(seq_along(x)) else nm
    # elements are hashed here, not through forecast_history_hash(): two functions calling each other are a cycle that
    # tar_make() refuses (function_call_cycles()); this function calls itself only
    parts <- vapply(ord, function(i) {
      paste0(enc2utf8(nm[i]), "\t", digest::digest(forecast_history_bytes(x[[i]]), algo = "sha256", serialize = FALSE), "\n")
    }, character(1))
    return(charToRaw(paste0(tag, length(x), "\n", paste(parts, collapse = ""))))
  }
  if (is.character(x)) {
    s <- enc2utf8(x)
    s[is.na(x)] <- "\001NA"
    body <- paste(vapply(s, function(e) paste0(nchar(e, type = "bytes"), ":", e), character(1)), collapse = "\t")
    return(charToRaw(paste0("c", length(x), "\n", body, "\n")))
  }
  if (is.logical(x) || is.numeric(x)) {
    tag <- if (is.double(x)) "d" else if (is.integer(x)) "i" else "b"
    v <- as.double(x) + 0
    return(c(charToRaw(paste0(tag, length(v), "\n")), writeBin(v, raw(), size = 8L, endian = "little"), charToRaw("\n")))
  }
  charToRaw(paste0("o\n", enc2utf8(paste(deparse(x), collapse = "\n")), "\n"))
}

forecast_history_hash <- function(x) {
  digest::digest(forecast_history_bytes(x), algo = "sha256", serialize = FALSE)
}

forecast_history_file_hash <- function(path) {
  if (!file.exists(path)) {
    cli::cli_abort(c("x" = "Cannot hash {.path {path}}: the file does not exist."))
  }
  digest::digest(readBin(path, "raw", n = file.size(path)), algo = "sha256", serialize = FALSE)
}

# ---- the stamps ----------------------------------------------------------------------------------------------------------

# The set of project functions reached from `roots` through the call graph (codetools::findGlobals(), as
# function_call_cycles() does). Stops with the missing names when a root is not a function of `env`.
forecast_history_code_walk <- function(roots, env = globalenv()) {
  fns <- Filter(function(n) is.function(get(n, envir = env)), ls(env))
  absent <- setdiff(roots, fns)
  if (length(absent) > 0L) {
    cli::cli_abort(c("x" = "The code roots {.val {absent}} are not functions of the project.",
                     "i" = "Update FORECAST_HISTORY_CODE_ROOTS in R/forecast_history.R."))
  }
  seen <- character()
  todo <- roots
  while (length(todo) > 0L) {
    n <- todo[1L]
    todo <- todo[-1L]
    if (n %in% seen) next
    seen <- c(seen, n)
    todo <- c(todo, setdiff(intersect(codetools::findGlobals(get(n, envir = env)), fns), seen))
  }
  sort(seen)
}

# The code hash: every function reached from `roots`, deparsed WITHOUT source references (comments and whitespace do not
# count), plus the project constants (non-function objects that are not CFG_* or CONFIG*, which are settings) those
# functions name. Walks `env` (the global environment, where tar_source() loaded the functions).
forecast_history_code_hash <- function(roots = FORECAST_HISTORY_CODE_ROOTS, env = globalenv()) {
  walked <- forecast_history_code_walk(roots, env)
  text <- lapply(stats::setNames(walked, walked), function(n) paste(deparse(get(n, envir = env)), collapse = "\n"))
  globals <- unique(unlist(lapply(walked, function(n) codetools::findGlobals(get(n, envir = env), merge = TRUE))))
  consts <- sort(Filter(function(n) {
    exists(n, envir = env, inherits = FALSE) && !is.function(get(n, envir = env)) && !grepl("^(CFG_|CONFIG)", n)
  }, globals))
  forecast_history_hash(list(functions = text, constants = stats::setNames(lapply(consts, function(n) get(n, envir = env)), consts)))
}

# The numeric columns forecast_drift() compares are in FORECAST_COMPARED_COLUMNS (R/forecast.R), one home for both.
# Each is hashed as round(x / tol), kept as a double (times near 4345 / 1e-6 overflow R's integers), with -0 as 0 and NA and
# NaN as one sentinel (forecast_drift() treats them alike), so last-bit noise adds no row and the history uses the
# drift file's tolerance. Rows are keyed (row_type, source, cycle, alias) and sorted by that key.
forecast_history_forecast_hash <- function(table, tol) {
  if (!is.numeric(tol) || length(tol) != 1L || !is.finite(tol) || tol <= 0) {
    cli::cli_abort(c("x" = "The drift tolerance must be one positive number, not {.val {tol}}."))
  }
  key <- paste(table$row_type, table$source, table$cycle, table$alias, sep = "|")
  ord <- order(key, method = "radix")
  grid <- lapply(stats::setNames(FORECAST_COMPARED_COLUMNS, FORECAST_COMPARED_COLUMNS), function(cn) {
    x <- as.double(table[[cn]])[ord]
    q <- round(x / tol) + 0
    q[is.na(x)] <- Inf
    q
  })
  forecast_history_hash(list(key = key[ord], grid = grid))
}

forecast_history_run_key <- function(code_hash, settings_hash, inputs_hash, env_hash, forecast_hash) {
  forecast_history_hash(c(code_hash, settings_hash, inputs_hash, env_hash, forecast_hash))
}

# git stamps: the short commit and whether the settings-and-code paths are dirty. NA for both without git.
forecast_history_run_git <- function(args, root) {
  out <- withCallingHandlers(
    system2("git", c("-C", shQuote(root), args), stdout = TRUE, stderr = FALSE),
    warning = function(w) invokeRestart("muffleWarning")   # a non-zero exit is read from attr(out, "status") below
  )
  list(status = if (is.null(attr(out, "status"))) 0L else attr(out, "status"), out = as.character(out))
}

forecast_history_git <- function(root = ".") {
  sha <- forecast_history_run_git(c("rev-parse", "--short=12", "HEAD"), root)
  dirty <- forecast_history_run_git(c("status", "--porcelain", "--", "R", "config.R", "_targets.R", "default.nix"), root)
  list(git_sha = if (sha$status == 0L && length(sha$out) == 1L) sha$out else NA_character_,
       git_dirty = if (dirty$status == 0L) length(dirty$out) > 0L else NA)
}

# The inputs of the forecast, one row per input: input, part, source, content_hash. Light curves: one row per sector of
# `prepared`, `source` the QLP address tic_to_url() builds, `content_hash` the hash of the reduced time and flux arrays (the
# FITS file is deleted after reading, so no file hash exists). The claims file by file sha256. The pre-registered record by
# its md5 and by the hash of its parsed values.
forecast_history_collect_inputs <- function(prepared, claims, claims_file, prereg, cfg_fetch, cfg_prereg) {
  tic <- claims$tic_id[1]
  lc <- lapply(prepared, function(p) {
    tibble::tibble(input = "light_curve", part = as.character(p$sector), source = tic_to_url(tic, p$sector, cfg_fetch$mast_base),
                   content_hash = forecast_history_hash(list(time = p$time, flux = p$flux)))
  })
  md5 <- if (is.null(prereg$md5) || is.na(prereg$md5)) "none" else as.character(prereg$md5)
  values <- prereg[setdiff(names(prereg), "md5")]
  rows <- dplyr::bind_rows(
    lc,
    tibble::tibble(input = "claims", part = "file", source = claims_file, content_hash = forecast_history_file_hash(claims_file)),
    tibble::tibble(input = "prereg", part = c("record_md5", "parsed_values"), source = cfg_prereg$prereg_record_url,
                   content_hash = c(md5, forecast_history_hash(values)))
  )
  rows[order(rows$input, rows$part, method = "radix"), , drop = FALSE]
}

# ---- rows as text --------------------------------------------------------------------------------------------------------

# One column as the text that is written: numbers with 15 significant digits (as write.csv does), NA and NaN as "".
forecast_history_cell <- function(x) {
  if (is.factor(x)) x <- as.character(x)
  if (is.character(x)) {
    x[is.na(x)] <- ""
    return(x)
  }
  if (is.logical(x)) {
    return(ifelse(is.na(x), "", ifelse(x, "TRUE", "FALSE")))
  }
  if (is.integer(x)) {
    return(ifelse(is.na(x), "", as.character(x)))
  }
  ifelse(is.na(x), "", formatC(as.double(x) + 0, digits = 15L, format = "g"))
}

# The row hash of text rows: sha256 over the fields of each row in file order, `row_hash` itself left out.
forecast_history_row_hashes <- function(df, header) {
  fields <- setdiff(header, "row_hash")
  if (nrow(df) == 0L) {
    return(character())
  }
  vapply(seq_len(nrow(df)), function(i) forecast_history_hash(unname(vapply(fields, function(f) as.character(df[[f]][i]), character(1)))),
         character(1))
}

# The rows of one run as text columns in header order, row_hash filled.
forecast_history_rows <- function(table, hyp, stamps) {
  n <- nrow(table)
  cols <- lapply(FORECAST_HISTORY_STAMPS, function(s) rep(stamps[[s]], n))
  names(cols) <- FORECAST_HISTORY_STAMPS
  tbl <- table
  tbl$hyp <- NA_integer_
  if (nrow(hyp) > 0L) {
    k <- match(paste(tbl$source, tbl$cycle, tbl$alias, sep = "|"), paste(hyp$source, hyp$cycle, hyp$alias, sep = "|"))
    tbl$hyp[tbl$row_type == "component"] <- as.integer(hyp$hyp[k[tbl$row_type == "component"]])
  }
  tab <- lapply(FORECAST_HISTORY_TABLE_COLUMNS, function(cn) tbl[[cn]])
  names(tab) <- FORECAST_HISTORY_TABLE_COLUMNS
  out <- as.data.frame(lapply(c(cols, list(row_hash = rep("", n)), tab), forecast_history_cell), stringsAsFactors = FALSE,
                       check.names = FALSE)
  out$row_hash <- forecast_history_row_hashes(out, FORECAST_HISTORY_HEADER)
  out[, FORECAST_HISTORY_HEADER, drop = FALSE]
}

forecast_history_source_rows <- function(inputs, run_key) {
  out <- data.frame(run_key = rep(run_key, nrow(inputs)), input = inputs$input, part = inputs$part, source = inputs$source,
                    content_hash = inputs$content_hash, row_hash = "", stringsAsFactors = FALSE)
  out[] <- lapply(out, forecast_history_cell)
  out$row_hash <- forecast_history_row_hashes(out, FORECAST_HISTORY_SOURCES_HEADER)
  out
}

# ---- reading, checking, appending -------------------------------------------------------------------------------------------

# A committed file as text columns. Stops when the header is not the expected one. Zero rows for a header-only file.
forecast_history_read_text <- function(csv, header) {
  d <- utils::read.csv(csv, colClasses = "character", na.strings = character(0), check.names = FALSE,
                       stringsAsFactors = FALSE)
  if (!identical(names(d), header)) {
    cli::cli_abort(c("x" = "{.path {csv}} does not have the expected columns.",
                     "i" = "Found {.val {names(d)}}; expected {.val {header}}. Nothing was written."))
  }
  d
}

# Every existing row's row_hash is recomputed; a mismatch stops the run and names the row.
forecast_history_verify <- function(d, header, csv) {
  bad <- which(forecast_history_row_hashes(d, header) != d$row_hash)
  if (length(bad) > 0L) {
    cli::cli_abort(c("x" = "{.path {csv}} line {bad[1] + 1L} (run_key {.val {d$run_key[bad[1]]}}) does not match its row_hash.",
                     "i" = "{length(bad)} row{?s} in all. A past row was edited; nothing was written."))
  }
  invisible(d)
}

# The key of the latest run (latest run_utc; the last written among equals), NA for an empty file.
forecast_history_latest_key <- function(d) {
  if (nrow(d) == 0L) {
    return(NA_character_)
  }
  d$run_key[order(d$run_utc, seq_len(nrow(d)), method = "radix")[nrow(d)]]
}

# TRUE when the run is to be added: the file has no run yet, or the key differs from the latest run's.
forecast_history_should_append <- function(d, key) {
  nrow(d) == 0L || !identical(forecast_history_latest_key(d), key)
}

# The only code that writes bytes (a test replaces it with a stub that rewrites the file).
forecast_history_write_rows <- function(csv, rows) {
  utils::write.table(rows, csv, append = TRUE, sep = ",", quote = TRUE, qmethod = "double", row.names = FALSE,
                     col.names = FALSE, na = "", eol = "\n")
}

# Append `rows` to `csv` (created with its header when absent). The sha256 of the file's first N bytes (N = size before)
# must equal the whole file's hash before; else the original bytes are put back and the run stops.
forecast_history_append_rows <- function(csv, header, rows) {
  if (!file.exists(csv)) {
    dir.create(dirname(csv), recursive = TRUE, showWarnings = FALSE)
    utils::write.table(rows[0L, , drop = FALSE], csv, sep = ",", quote = TRUE, qmethod = "double", row.names = FALSE,
                       col.names = TRUE, eol = "\n")
  }
  n <- file.size(csv)
  old <- readBin(csv, "raw", n = n)
  before <- digest::digest(old, algo = "sha256", serialize = FALSE)
  forecast_history_write_rows(csv, rows)
  now <- readBin(csv, "raw", n = file.size(csv))
  if (length(now) < n || !identical(digest::digest(now[seq_len(n)], algo = "sha256", serialize = FALSE), before)) {
    writeBin(old, csv)
    cli::cli_abort(c("x" = "Appending to {.path {csv}} changed bytes that were already there.",
                     "i" = "The original {n} bytes were put back; nothing was added."))
  }
  invisible(nrow(rows))
}

# Record this run. `table` is forecast_table (the frozen format), `hyp` forecast_fwd$components (it carries `hyp`, the stable
# hypothesis number), `settings` a named list of the cfg_* lists upstream of the forecast, `inputs` forecast_history_collect_inputs()'s
# table, `env_file` the path of default.nix (a tracked file target), `frozen_sha256` the hash the frozen file is verified
# against, `tol` cfg_forecast$forecast_drift_tol_d. Rows are added only when the file has no run yet or the run key differs from
# the latest run's; the sources are added first and only when their run_key is absent anywhere in the sources file.
# Returns c(history_csv, sources_csv).
forecast_history_append <- function(table, hyp, code_hash, settings, inputs, env_file, frozen_sha256, tol, history_csv,
                                    sources_csv, now = Sys.time(), git = forecast_history_git()) {
  if (nrow(table) == 0L) {
    cli::cli_abort(c("x" = "The forecast table is empty; there is nothing to record."))
  }
  if (anyDuplicated(paste(inputs$input, inputs$part)) > 0L) {
    cli::cli_abort(c("x" = "The inputs have a repeated (input, part)."))
  }
  hist_d <- if (file.exists(history_csv)) forecast_history_verify(forecast_history_read_text(history_csv, FORECAST_HISTORY_HEADER),
                                                                  FORECAST_HISTORY_HEADER, history_csv) else NULL
  src_d <- if (file.exists(sources_csv)) forecast_history_verify(forecast_history_read_text(sources_csv, FORECAST_HISTORY_SOURCES_HEADER),
                                                                 FORECAST_HISTORY_SOURCES_HEADER, sources_csv) else NULL
  settings_hash <- forecast_history_hash(settings)
  inputs_hash <- forecast_history_hash(inputs[, c("input", "part", "source", "content_hash")])
  env_hash <- forecast_history_file_hash(env_file)
  forecast_hash <- forecast_history_forecast_hash(table, tol)
  key <- forecast_history_run_key(code_hash, settings_hash, inputs_hash, env_hash, forecast_hash)
  # the sources first: their check runs on every run, independently of the history's latest-key gate
  if (is.null(src_d) || !key %in% src_d$run_key) {
    forecast_history_append_rows(sources_csv, FORECAST_HISTORY_SOURCES_HEADER, forecast_history_source_rows(inputs, key))
  }
  if (is.null(hist_d) || forecast_history_should_append(hist_d, key)) {
    stamps <- list(run_key = key, run_utc = format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), git_sha = git$git_sha,
                   git_dirty = git$git_dirty, r_version = paste(R.version$major, R.version$minor, sep = "."),
                   code_hash = code_hash, settings_hash = settings_hash, inputs_hash = inputs_hash, env_hash = env_hash,
                   forecast_hash = forecast_hash, frozen_sha256 = frozen_sha256)
    forecast_history_append_rows(history_csv, FORECAST_HISTORY_HEADER, forecast_history_rows(table, hyp, stamps))
  }
  c(history_csv, sources_csv)
}

# ---- reading for the database ---------------------------------------------------------------------------------------------

# The history as typed tables, with `changed` per run: the names of the cause hashes that differ from the previous run
# ("settings", "code;inputs"), "first record" for the first, "none" when only the forecast moved (an unexplained cause).
# Computed, not stored. Rows are ordered by run_utc here only (the file stays in append order).
forecast_history_typed <- function(d) {
  num <- c("weight", "mean_btjd", "sd_d", "median_btjd", "lo68_btjd", "hi68_btjd", "lo95_btjd", "hi95_btjd", "scale_s")
  int <- c("sector", "cycle", "alias", "n_alias", "hyp")
  as_num <- function(x) as.numeric(ifelse(x == "", NA_character_, x))
  out <- tibble::as_tibble(d)
  for (cn in num) out[[cn]] <- as_num(d[[cn]])
  for (cn in int) out[[cn]] <- as.integer(as_num(d[[cn]]))
  out$star <- as_num(d$star)
  out$git_dirty <- ifelse(d$git_dirty == "", NA, d$git_dirty == "TRUE")
  for (cn in c("git_sha", "frozen_sha256")) {
    out[[cn]] <- d[[cn]]
    out[[cn]][d[[cn]] == ""] <- NA_character_
  }
  out[order(out$run_utc, seq_len(nrow(out)), method = "radix"), , drop = FALSE]
}

forecast_history_changed <- function(h) {
  if (nrow(h) == 0L) {
    return(character())
  }
  run <- paste(h$run_utc, h$run_key)
  first <- !duplicated(run)
  r <- h[first, c("run_utc", "run_key", unname(FORECAST_HISTORY_CAUSES)), drop = FALSE]
  ch <- vapply(seq_len(nrow(r)), function(i) {
    if (i == 1L) {
      return("first record")
    }
    moved <- names(FORECAST_HISTORY_CAUSES)[vapply(FORECAST_HISTORY_CAUSES, function(cn) !identical(r[[cn]][i], r[[cn]][i - 1L]), logical(1))]
    if (length(moved) == 0L) "none" else paste(moved, collapse = ";")
  }, character(1))
  ch[match(run, run[first])]
}

# The two files read back (path vector from the file target) as list(history, sources): typed, with `changed`.
forecast_history_read <- function(files) {
  hist_d <- forecast_history_read_text(files[1], FORECAST_HISTORY_HEADER)
  src_d <- forecast_history_read_text(files[2], FORECAST_HISTORY_SOURCES_HEADER)
  forecast_history_verify(hist_d, FORECAST_HISTORY_HEADER, files[1])
  forecast_history_verify(src_d, FORECAST_HISTORY_SOURCES_HEADER, files[2])
  h <- forecast_history_typed(hist_d)
  h$changed <- forecast_history_changed(h)
  list(history = h, sources = tibble::as_tibble(src_d))
}

# The empty tables (no history given): the schema is the same with or without rows.
forecast_history_empty <- function() {
  h <- forecast_history_typed(as.data.frame(stats::setNames(rep(list(character()), length(FORECAST_HISTORY_HEADER)), FORECAST_HISTORY_HEADER),
                                            stringsAsFactors = FALSE, check.names = FALSE))
  h$changed <- character()
  list(history = h, sources = tibble::as_tibble(as.data.frame(stats::setNames(rep(list(character()), length(FORECAST_HISTORY_SOURCES_HEADER)),
                                                                           FORECAST_HISTORY_SOURCES_HEADER), stringsAsFactors = FALSE)))
}

# ---- across commits (test 11) -----------------------------------------------------------------------------------------------

# Each file at `git merge-base HEAD <ref>` must be a byte prefix of the working copy, so a branch-side rewrite of past rows
# is caught before merge, while rows main appended after the branch was cut raise no false alarm. Three outcomes, never two:
# PASS (a prefix, or the file is absent at the base: "no prior history"), FAIL (not a prefix), INDETERMINATE (the ref does
# not resolve, e.g. a shallow clone, or the merge base cannot be found; with the reason). Returns list(status, reason).
forecast_history_prefix_check <- function(root, files, ref = "origin/main") {
  ok <- forecast_history_run_git(c("rev-parse", "--verify", "--quiet", paste0(ref, "^{commit}")), root)
  if (ok$status != 0L) {
    return(list(status = "INDETERMINATE", reason = sprintf("the ref %s does not resolve (a shallow clone has no %s)", ref, ref)))
  }
  mb <- forecast_history_run_git(c("merge-base", "HEAD", ref), root)
  if (mb$status != 0L || length(mb$out) != 1L) {
    return(list(status = "INDETERMINATE", reason = sprintf("git merge-base HEAD %s found no merge base", ref)))
  }
  verdicts <- vapply(files, function(f) {
    here <- normalizePath(file.path(root, f), mustWork = FALSE)
    exists_at_base <- forecast_history_run_git(c("cat-file", "-e", paste0(mb$out, ":", f)), root)$status == 0L
    if (!exists_at_base) {
      return("PASS")
    }
    if (!file.exists(here)) {
      return("FAIL")
    }
    tmp <- tempfile()
    on.exit(unlink(tmp), add = TRUE)
    st <- system2("git", c("-C", shQuote(root), "show", shQuote(paste0(mb$out, ":", f))), stdout = tmp, stderr = FALSE)
    if (st != 0L) {
      return("INDETERMINATE")
    }
    base <- readBin(tmp, "raw", n = file.size(tmp))
    cur <- readBin(here, "raw", n = file.size(here))
    if (length(cur) >= length(base) && identical(cur[seq_along(base)], base)) "PASS" else "FAIL"
  }, character(1))
  status <- if (any(verdicts == "FAIL")) "FAIL" else if (any(verdicts == "INDETERMINATE")) "INDETERMINATE" else "PASS"
  note <- vapply(seq_along(files), function(i) {
    base_has <- forecast_history_run_git(c("cat-file", "-e", paste0(mb$out, ":", files[i])), root)$status == 0L
    sprintf("%s: %s", files[i], if (!base_has) "no prior history" else verdicts[[i]])
  }, character(1))
  list(status = status, reason = paste(note, collapse = "; "))
}
