# Staging the built artifact folder for a publish. The Artifact tool can be called
# only by the orchestrating session, so this does everything around that call:
# check the folder, say which files changed since the last publish (the session must
# read exactly those before publishing), copy the folder to a place the tool can
# publish from, and write the files map. scripts/stage_artifact_publish.R is the
# command line; the record of what each publish held is plans/artifact_published.csv.
#
# Exit statuses (returned as `status`): 0 ready, 1 a check failed (a content problem, or
# a build folder holding a name the stage writes itself), 2 usage, 3 could not decide
# (a folder missing or empty, no sha256 tool, an unreadable record or run log, a copy that
# does not match its manifest, a manifest, files map, record or run log that cannot be
# written).

ARTIFACT_RECORD_CSV <- "plans/artifact_published.csv"
ARTIFACT_RECORD_COLUMNS <- c("file", "bytes", "sha256", "published_utc", "version_id")
# Run-log stage name of the staging step (scripts/stage_artifact_publish.R).
ARTIFACT_PUBLISH_LOG_STAGE <- "artifact-publish"
# The hash manifest the stage writes into --dest: file, bytes, sha256 of every copied
# file (not of files_map.json or of itself). --record checks it, so what is recorded is
# the staged copy that was published, not whatever the live folder holds by then.
ARTIFACT_STAGED_MANIFEST <- "staged_hashes.csv"
ARTIFACT_DEST_NON_ARTIFACT <- c("files_map.json", ARTIFACT_STAGED_MANIFEST)
# Operating-system litter that is not part of the artifact; ignored when comparing.
ARTIFACT_IGNORED_BASENAMES <- ".DS_Store"

# Files of a folder, relative to it, sorted.
artifact_folder_files <- function(folder) {
  sort(list.files(folder, recursive = TRUE, all.files = TRUE))
}

# data.frame(file, bytes, sha256) of every file in the folder.
artifact_hash_table <- function(folder, sha_fn = file_sha256) {
  files <- artifact_folder_files(folder)
  paths <- file.path(folder, files)
  data.frame(file = files, bytes = as.numeric(file.size(paths)),
             sha256 = vapply(paths, sha_fn, character(1), USE.NAMES = FALSE), stringsAsFactors = FALSE)
}

# A path with its deepest existing ancestor resolved (symlinks, /var -> /private/var),
# so a folder that does not exist yet can still be compared with the repo root.
artifact_resolve_path <- function(path) {
  path <- normalizePath(path, winslash = "/", mustWork = FALSE)
  rest <- character()
  while (!file.exists(path) && dirname(path) != path) {
    rest <- c(basename(path), rest)
    path <- dirname(path)
  }
  file.path(normalizePath(path, winslash = "/", mustWork = FALSE), paste(rest, collapse = "/"))
}

artifact_dest_problem <- function(root, dest) {
  d <- sub("/+$", "", artifact_resolve_path(dest))
  r <- sub("/+$", "", artifact_resolve_path(root))
  if (identical(d, r) || startsWith(d, paste0(r, "/"))) {
    return(sprintf("--dest %s is inside the repo %s; stage into a folder outside it", dest, root))
  }
  if (file.exists(dest) && !dir.exists(dest)) {
    return(sprintf("--dest %s exists and is not a folder", dest))
  }
  if (dir.exists(dest) && length(list.files(dest, all.files = TRUE, no.. = TRUE)) > 0) {
    return(sprintf("--dest %s already exists and is not empty", dest))
  }
  NULL
}

# ---- content checks over the folder -------------------------------------------------------------
# The packed light-curve chunks: lc_*.json holds exactly bytes/data/encoding, the data
# is base64 text, its decoded length is `bytes`, and `bytes` is what lc_index.json says.
artifact_chunk_problems <- function(folder) {
  data_dir <- file.path(folder, "data")
  chunks <- list.files(data_dir, pattern = "^lc_[0-9]+\\.json$")
  idx_path <- file.path(data_dir, "lc_index.json")
  if (length(chunks) == 0 && !file.exists(idx_path)) {
    return(character())
  }
  if (!file.exists(idx_path)) {
    return("data/lc_index.json is missing but chunk files exist")
  }
  index <- tryCatch(jsonlite::read_json(idx_path), error = function(e) conditionMessage(e))
  if (is.character(index) || !is.list(index$chunks)) {
    return(sprintf("data/lc_index.json cannot be read as an index: %s", if (is.character(index)) index else "no chunk list"))
  }
  listed <- vapply(index$chunks, function(x) as.character(x$file), character(1))
  index_bytes <- stats::setNames(vapply(index$chunks, function(x) as.numeric(x$bytes), numeric(1)), listed)
  p <- c(sprintf("data/lc_index.json lists %s, which is not in the folder", setdiff(listed, chunks)),
         sprintf("data/%s is in the folder but not in lc_index.json", setdiff(chunks, listed)))
  for (ch in chunks) {
    p <- c(p, artifact_one_chunk_problems(file.path(data_dir, ch), ch, unname(index_bytes[ch])))
  }
  p
}

artifact_one_chunk_problems <- function(path, name, index_bytes) {
  j <- tryCatch(jsonlite::read_json(path), error = function(e) conditionMessage(e))
  if (!is.list(j)) {
    return(sprintf("%s is not readable JSON: %s", name, j))
  }
  if (!identical(sort(names(j)), c("bytes", "data", "encoding"))) {
    return(sprintf("%s: keys are {%s}, not exactly {bytes, data, encoding}", name, paste(sort(names(j)), collapse = ", ")))
  }
  p <- character()
  if (!identical(j$encoding, ARTIFACT_LC_ENCODING)) {
    p <- c(p, sprintf("%s: encoding is %s, not %s", name, format(j$encoding), ARTIFACT_LC_ENCODING))
  }
  data <- j$data
  if (!is.character(data) || length(data) != 1L) {
    return(c(p, sprintf("%s: data is not one string", name)))
  }
  body <- sub("=+$", "", data)
  if (grepl("[^A-Za-z0-9+/]", body) || nchar(data) - nchar(body) > 2L || nchar(data) %% 4L != 0L) {
    return(c(p, sprintf("%s: data holds a character outside base64, or is not padded to a multiple of 4", name)))
  }
  decoded <- length(jsonlite::base64_dec(data))
  if (!isTRUE(decoded == j$bytes)) {
    p <- c(p, sprintf("%s: data decodes to %d bytes but bytes says %s", name, decoded, format(j$bytes)))
  }
  if (!isTRUE(j$bytes == index_bytes)) {
    p <- c(p, sprintf("%s: bytes is %s but lc_index.json says %s", name, format(j$bytes), format(index_bytes)))
  }
  p
}

# The host's own limits, with no margin (the build keeps its own margin; this is the
# last look before the folder is handed to the tool).
artifact_limit_problems <- function(folder, limits = ARTIFACT_LIMITS) {
  files <- artifact_folder_files(folder)
  bytes <- file.size(file.path(folder, files))
  text <- tolower(tools::file_ext(files)) %in% ARTIFACT_TEXT_EXT
  cap <- ifelse(text, limits$text_file_bytes, limits$binary_file_bytes)
  num <- function(x) format(x, big.mark = ",", scientific = FALSE, trim = TRUE)
  p <- sprintf("%s is %s bytes, over the %s-file limit of %s bytes", files[bytes > cap], num(bytes[bytes > cap]),
               ifelse(text[bytes > cap], "text", "binary"), num(cap[bytes > cap]))
  if (sum(bytes) > limits$total_bytes) p <- c(p, sprintf("the folder is %s bytes, over the publish limit of %s", num(sum(bytes)), num(limits$total_bytes)))
  if (length(files) > limits$files) p <- c(p, sprintf("the folder has %d files, over the publish limit of %d files", length(files), limits$files))
  p
}

# ---- the record of what was published -------------------------------------------------------------
# The files of the most recent recorded version, or NULL when there is no record.
# Returns list(files = data.frame, error = NULL | message).
artifact_read_record <- function(record_csv) {
  if (!file.exists(record_csv)) {
    return(list(files = NULL, error = NULL))
  }
  rec <- tryCatch(utils::read.csv(record_csv, stringsAsFactors = FALSE, colClasses = "character"), error = function(e) conditionMessage(e))
  if (is.character(rec)) {
    return(list(files = NULL, error = sprintf("%s cannot be read: %s", record_csv, rec)))
  }
  if (!identical(names(rec), ARTIFACT_RECORD_COLUMNS)) {
    return(list(files = NULL, error = sprintf("%s does not have the columns %s", record_csv, paste(ARTIFACT_RECORD_COLUMNS, collapse = ", "))))
  }
  if (nrow(rec) == 0) {
    return(list(files = NULL, error = NULL))
  }
  list(files = rec[rec$version_id == rec$version_id[nrow(rec)], , drop = FALSE], error = NULL, all = rec)
}

# Differences between two hash tables (file, sha256) as messages; empty when they agree.
artifact_table_differences <- function(a, b, a_name, b_name) {
  c(sprintf("%s is in %s but not in %s", setdiff(a$file, b$file), a_name, b_name),
    sprintf("%s is in %s but not in %s", setdiff(b$file, a$file), b_name, a_name),
    {
      both <- intersect(a$file, b$file)
      sprintf("%s differs between %s and %s", both[a$sha256[match(both, a$file)] != b$sha256[match(both, b$file)]], a_name, b_name)
    })
}

# A hash table without the ignored operating-system files.
artifact_drop_ignored <- function(tab) tab[!basename(tab$file) %in% ARTIFACT_IGNORED_BASENAMES, , drop = FALSE]

# The staged copy's hashes for --record. What was published is the staged copy, so the rows
# come from the copy as hashed now, once it agrees with its manifest (same files, same
# sha256, no file listed twice). The live folder is only compared: a difference or a failure
# to hash it is a `note` for the message, never a reason to refuse, because the live
# folder is not what was published. Returns list(hashes, error, note).
artifact_staged_hashes <- function(staged, folder, sha_fn) {
  flat <- function(x) gsub("\n", " ", x)
  fail <- function(msg) list(hashes = NULL, error = msg, note = NULL)
  manifest <- file.path(staged, ARTIFACT_STAGED_MANIFEST)
  if (!file.exists(manifest)) {
    return(fail(sprintf("%s has no %s; stage and publish again with --dest", staged, ARTIFACT_STAGED_MANIFEST)))
  }
  want <- tryCatch(utils::read.csv(manifest, stringsAsFactors = FALSE, colClasses = "character"), error = function(e) conditionMessage(e))
  if (is.character(want) || !identical(names(want), c("file", "bytes", "sha256"))) {
    return(fail(sprintf("%s cannot be read as a hash manifest", manifest)))
  }
  want <- artifact_drop_ignored(want)
  if (anyNA(want$sha256) || anyNA(want$file)) {
    return(fail(sprintf("the manifest has a missing hash for %s", paste(want$file[is.na(want$sha256)], collapse = ", "))))
  }
  if (anyDuplicated(want$file) > 0) {
    return(fail(sprintf("%s lists the same file more than once: %s", manifest, paste(unique(want$file[duplicated(want$file)]), collapse = ", "))))
  }
  copy <- tryCatch(artifact_hash_table(staged, sha_fn), error = function(e) conditionMessage(e))
  if (is.character(copy)) {
    return(fail(paste("could not take sha256 of the staged copy:", flat(copy))))
  }
  copy <- artifact_drop_ignored(copy[!copy$file %in% ARTIFACT_DEST_NON_ARTIFACT, , drop = FALSE])
  if (nrow(copy) == 0) {
    return(fail(sprintf("the staged copy %s holds no files, so there is nothing to record", staged)))
  }
  bad <- artifact_table_differences(want, copy, "the manifest", "the staged copy")
  if (length(bad) > 0) {
    return(fail(paste0("the staged copy no longer matches its manifest, so what was published cannot be recorded; stage and publish again: ",
                       paste(bad, collapse = "; "))))
  }
  live <- if (dir.exists(folder)) tryCatch(artifact_hash_table(folder, sha_fn), error = function(e) conditionMessage(e)) else NULL
  note <- if (is.null(live)) {
    sprintf("the live folder %s does not exist, so it could not be compared with the staged copy; the record holds the staged copy", folder)
  } else if (is.character(live)) {
    paste("the live folder could not be hashed to compare it:", flat(live))
  } else {
    d <- artifact_table_differences(copy, artifact_drop_ignored(live), "the staged copy", "the live folder")
    if (length(d) > 0) paste0("the live folder differs from what was published (", paste(d, collapse = "; "), "); the record holds the staged copy")
  }
  list(hashes = copy, error = NULL, note = note)
}

# Append the files of one version to the record. Returns list(status, message).
# `source` is "staged" (the default) or "live", and each needs its own argument: "staged"
# records the staged copy `staged` (the --dest folder of the stage) as it was published, and
# `staged` must then be given; "live" hashes the live `folder` as it is now (for callers
# with no staged copy) and `staged` must be NULL. A difference between the live folder and
# the staged copy is a WARNING line (also on stderr), never a refusal.
record_artifact_publish <- function(version_id, folder, record_csv, source = "staged", staged = NULL, sha_fn = file_sha256,
                                    now = Sys.time(), quiet = FALSE) {
  say <- function(...) if (!quiet) cat(..., "\n", sep = "")
  done <- function(status, msg) {
    say(msg)
    list(status = status, message = msg)
  }
  if (!is.character(version_id) || length(version_id) != 1L || is.na(version_id) || !nzchar(version_id)) {
    return(done(2L, "usage: --record needs a version id"))
  }
  if (!identical(source, "staged") && !identical(source, "live")) {
    return(done(2L, "usage: source is \"staged\" or \"live\""))
  }
  if (identical(source, "staged") && is.null(staged)) {
    return(done(2L, "usage: --record needs the staged folder (--dest) it records; source = \"live\" records the live folder instead"))
  }
  if (identical(source, "staged") && (!is.character(staged) || length(staged) != 1L || is.na(staged) || !nzchar(staged))) {
    return(done(2L, "usage: the staged folder must be one non-empty path"))
  }
  if (identical(source, "live") && !is.null(staged)) {
    return(done(2L, "usage: a staged folder goes with source = \"staged\", not \"live\""))
  }
  old <- artifact_read_record(record_csv)
  if (!is.null(old$error)) {
    return(done(3L, paste("INDETERMINATE:", old$error)))
  }
  if (!is.null(old$all) && version_id %in% old$all$version_id) {
    return(done(2L, sprintf("version id %s is already in %s; records are appended, never rewritten", version_id, record_csv)))
  }
  note <- NULL
  if (identical(source, "live")) {
    if (!dir.exists(folder)) {
      return(done(3L, sprintf("INDETERMINATE: the folder %s does not exist; build it first", folder)))
    }
    hashes <- tryCatch(artifact_hash_table(folder, sha_fn), error = function(e) conditionMessage(e))
    if (is.character(hashes)) {
      return(done(3L, paste("INDETERMINATE: could not take sha256 of the folder:", gsub("\n", " ", hashes))))
    }
    from <- "the live folder"
  } else {
    if (!dir.exists(staged)) {
      return(done(3L, sprintf("INDETERMINATE: the staged folder %s does not exist; stage it first with --dest", staged)))
    }
    got <- artifact_staged_hashes(staged, folder, sha_fn)
    if (!is.null(got$error)) {
      return(done(3L, paste("INDETERMINATE:", got$error)))
    }
    hashes <- got$hashes
    note <- got$note
    from <- sprintf("the staged copy %s", staged)
  }
  rows <- data.frame(file = hashes$file, bytes = format(hashes$bytes, scientific = FALSE, trim = TRUE), sha256 = hashes$sha256,
                     published_utc = format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), version_id = version_id, stringsAsFactors = FALSE)
  all <- rbind(old$all, rows)
  # write beside the record, then rename, so a failed write leaves no partial record
  tmp <- paste0(record_csv, ".tmp")
  wrote <- tryCatch({
    dir.create(dirname(record_csv), showWarnings = FALSE, recursive = TRUE)
    utils::write.csv(all, tmp, row.names = FALSE)
    if (!file.rename(tmp, record_csv)) stop("could not rename the temporary file into place")
    NULL
  }, error = function(e) gsub("\n", " ", conditionMessage(e)), warning = function(w) gsub("\n", " ", conditionMessage(w)))
  if (!is.null(wrote)) {
    unlink(tmp)
    return(done(3L, sprintf("INDETERMINATE: could not write the record %s: %s", record_csv, wrote)))
  }
  if (!is.null(note) && !quiet) message("WARNING: ", note)
  done(0L, paste0(sprintf("recorded %d files from %s as version %s in %s", nrow(rows), from, version_id, record_csv),
                  if (!is.null(note)) paste0("\nWARNING: ", note)))
}

# ---- the stage --------------------------------------------------------------------------------------
# Returns list(status, problems, changed, new, unchanged, removed, dest, map).
stage_artifact_publish <- function(root, dest, folder = file.path(root, ARTIFACT_DIR), record_csv = file.path(root, ARTIFACT_RECORD_CSV),
                                   build = FALSE, build_script = file.path(root, "scripts", "build_dashboard_artifact.R"),
                                   run_log_csv = NULL, run_log_dir = NULL, problems_fn = artifact_problems,
                                   sha_fn = file_sha256, limits = ARTIFACT_LIMITS, quiet = FALSE) {
  started <- Sys.time()
  say <- function(...) if (!quiet) cat(..., "\n", sep = "")
  out <- function(status, problems = character(), ...) {
    res <- list(status = status, problems = problems, changed = character(), new = character(), unchanged = character(),
                removed = character(), dest = dest, map = NA_character_)
    extra <- list(...)
    res[names(extra)] <- extra
    res
  }

  bad_dest <- artifact_dest_problem(root, dest)
  if (!is.null(bad_dest)) {
    say("usage: ", bad_dest)
    return(out(2L, bad_dest))
  }
  if (build) {
    say("building the artifact: ", build_script)
    code <- system2(file.path(R.home("bin"), "Rscript"), c("--vanilla", shQuote(build_script)), stdout = if (quiet) FALSE else "", stderr = if (quiet) FALSE else "")
    if (!identical(as.integer(code), 0L)) {
      msg <- sprintf("the build exited %d (1 = an artifact check failed, 2 = usage or setup)", as.integer(code))
      say(if (code == 1L) "FAILED: " else "INDETERMINATE: ", msg)
      return(out(if (code == 1L) 1L else 3L, msg))
    }
  }
  if (!dir.exists(folder) || length(artifact_folder_files(folder)) == 0) {
    msg <- sprintf("the folder %s is missing or empty; build it first (--build)", folder)
    say("INDETERMINATE: ", msg)
    return(out(3L, msg))
  }

  reserved <- intersect(artifact_folder_files(folder), ARTIFACT_DEST_NON_ARTIFACT)
  if (length(reserved) > 0) {
    msg <- sprintf("the folder %s holds %s, a name the stage writes itself; remove it from the build", folder, paste(reserved, collapse = " and "))
    say("FAILED: ", msg)
    return(out(1L, msg))
  }

  # the checks that can fail
  found <- problems_fn(folder, allow_path = file.path(root, LABEL_ALLOW_PATH))
  problems <- c(
    if (nrow(found) > 0) sprintf("%s | %s | %s", found$check, found$file, found$detail),
    artifact_extension_problems(folder), artifact_chunk_problems(folder), artifact_limit_problems(folder, limits))
  problems <- unique(problems)
  if (length(problems) > 0) {
    say(paste(problems, collapse = "\n"))
    say("FAILED: ", length(problems), " problem(s); nothing was copied")
    return(out(1L, problems))
  }

  # what changed since the last publish
  hashes <- tryCatch(artifact_hash_table(folder, sha_fn), error = function(e) conditionMessage(e))
  if (is.character(hashes)) {
    msg <- paste("could not take sha256 of the folder:", gsub("\n", " ", hashes))
    say("INDETERMINATE: ", msg)
    return(out(3L, msg))
  }
  rec <- artifact_read_record(record_csv)
  if (!is.null(rec$error)) {
    say("INDETERMINATE: ", rec$error)
    return(out(3L, rec$error))
  }
  if (is.null(rec$files)) {
    changed <- character()
    new <- hashes$file
    unchanged <- character()
    removed <- character()
  } else {
    prev <- rec$files$sha256[match(hashes$file, rec$files$file)]
    new <- hashes$file[is.na(prev)]
    changed <- hashes$file[!is.na(prev) & prev != hashes$sha256]
    unchanged <- hashes$file[!is.na(prev) & prev == hashes$sha256]
    removed <- sort(setdiff(rec$files$file, hashes$file))
  }

  # copy and the files map
  dir.create(dest, recursive = TRUE, showWarnings = FALSE)
  from <- file.path(folder, hashes$file)
  to <- file.path(dest, hashes$file)
  for (d in unique(dirname(to))) dir.create(d, recursive = TRUE, showWarnings = FALSE)
  copied <- file.copy(from, to)
  if (!all(copied) || any(file.size(to) != hashes$bytes)) {
    msg <- sprintf("copying to %s failed or truncated for: %s", dest, paste(hashes$file[!copied | file.size(to) != hashes$bytes], collapse = ", "))
    say("INDETERMINATE: ", msg)
    return(out(3L, msg))
  }
  # the manifest is of the COPY; a live file that changed during the copy shows here
  copy_hashes <- tryCatch(artifact_hash_table(dest, sha_fn), error = function(e) conditionMessage(e))
  if (is.character(copy_hashes)) {
    msg <- paste("could not take sha256 of the staged copy:", gsub("\n", " ", copy_hashes))
    say("INDETERMINATE: ", msg)
    return(out(3L, msg))
  }
  moved <- artifact_table_differences(hashes, copy_hashes, "the live folder", "the staged copy")
  if (length(moved) > 0) {
    msg <- paste("the live folder changed while it was copied:", paste(moved, collapse = "; "))
    say("INDETERMINATE: ", msg)
    return(out(3L, msg))
  }
  keys <- sort(c(setdiff(hashes$file, "index.html"), removed))
  esc <- function(x) as.character(jsonlite::toJSON(x, auto_unbox = TRUE))
  entries <- sprintf("  %s: %s", vapply(keys, esc, character(1)), ifelse(keys %in% removed, "null", vapply(keys, esc, character(1))))
  map <- file.path(dest, "files_map.json")
  sep <- rep(",", length(entries))
  sep[length(sep)] <- ""
  wrote <- tryCatch({
    utils::write.csv(copy_hashes, file.path(dest, ARTIFACT_STAGED_MANIFEST), row.names = FALSE)
    writeLines(c("{", paste0(entries, sep), "}"), map)
    NULL
  }, error = function(e) gsub("\n", " ", conditionMessage(e)), warning = function(w) gsub("\n", " ", conditionMessage(w)))
  if (!is.null(wrote)) {
    msg <- sprintf("could not write the manifest or the files map into %s: %s", dest, wrote)
    say("INDETERMINATE: ", msg)
    return(out(3L, msg))
  }

  say("CHANGED/NEW (read these before publishing): ", length(changed) + length(new))
  if (length(changed) + length(new) > 0) say(paste0("  ", c(sprintf("CHANGED %s", changed), sprintf("NEW     %s", new)), collapse = "\n"))
  say("UNCHANGED: ", length(unchanged))
  if (length(unchanged) > 0) say(paste0("  ", unchanged, collapse = "\n"))
  say("REMOVED (null in the files map): ", length(removed))
  if (length(removed) > 0) say(paste0("  ", removed, collapse = "\n"))
  say("ready. Publish arguments:\n  file_path: ", file.path(dest, "index.html"), "\n  root: ", dest,
      "\n  files: the map in ", map, " (published path -> path under root; null removes the path)")

  if (!is.null(run_log_csv)) {
    sha <- tryCatch(system2("git", c("-C", shQuote(root), "rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE),
                    error = function(e) NA_character_, warning = function(w) NA_character_)
    now <- Sys.time()
    row <- run_log_row(ARTIFACT_PUBLISH_LOG_STAGE, sprintf("%s-%s", ARTIFACT_PUBLISH_LOG_STAGE, format(now, "%Y%m%dT%H%M%S", tz = "UTC")),
                       "stage", NA_integer_, NA_integer_, as.numeric(difftime(now, started, units = "secs")),
                       bytes_in = sum(hashes$bytes), bytes_out = sum(file.size(to)),
                       timestamp_utc = format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), git_sha = sha[1])
    logged <- tryCatch({
      append_run_log(row, run_log_csv, run_log_dir)
      NULL
    }, error = function(e) gsub("\n", " ", conditionMessage(e)))
    if (!is.null(logged)) {
      say("INDETERMINATE: the folder is staged but the run log was not written: ", logged)
      return(out(3L, logged, changed = changed, new = new, unchanged = unchanged, removed = removed, map = map))
    }
  }
  out(0L, character(), changed = changed, new = new, unchanged = unchanged, removed = removed, map = map)
}
