# Batched upload of finished shards (plans/0020-shard-stream.md). Runs in its own
# process (scripts/upload_shards.R) beside tar_make, so the 8 workers never make
# concurrent commits. The network calls are the arguments `upload_fn` and
# `list_fn`, so tests use fakes. Local shard files are deleted only after the Hub's
# own listing shows every file with the local size (and the SHA-256, where the Hub
# reports one: files in Git LFS carry it).

# Finished shards not yet uploaded, ascending.
shard_pending <- function(dirs) {
  f <- list.files(dirs$state, pattern = "^shard-[0-9]+-files\\.csv$")
  ids <- sort(as.integer(sub("^shard-([0-9]+)-files\\.csv$", "\\1", f)))
  ids[vapply(ids, function(i) shard_is_done(dirs, i) && !shard_is_uploaded(dirs, i), logical(1))]
}

# One Hub folder listing: data frame (path, size, sha256); sha256 is NA for a file
# that is not in Git LFS. A folder that does not exist gives zero rows. An HTTP
# error other than 404 is an error (never "empty"). Follows the Link header's
# rel="next" pages. Reads only; no token is sent.
hf_tree_listing <- function(repo, path, api = "https://huggingface.co/api/datasets") {
  url <- sprintf("%s/%s/tree/main/%s", api, repo, path)
  out <- list()
  repeat {
    h <- curl::new_handle(followlocation = TRUE, connecttimeout = 30, timeout = 120)
    res <- curl::curl_fetch_memory(url, h)
    if (res$status_code == 404L) break
    if (res$status_code >= 400L) {
      cli::cli_abort("The Hub answered HTTP {res$status_code} for the listing of {.path {path}}.")
    }
    items <- jsonlite::fromJSON(rawToChar(res$content), simplifyVector = FALSE)
    for (it in items) {
      if (identical(it$type, "file")) {
        out[[length(out) + 1L]] <- data.frame(
          path = it$path, size = as.numeric(it$size),
          sha256 = if (is.null(it$lfs$oid)) NA_character_ else it$lfs$oid,
          stringsAsFactors = FALSE)
      }
    }
    link <- unname(hf_final_headers(res$headers)["link"])
    nxt <- if (length(link) == 1L && !is.na(link)) regmatches(link, regexec("<([^>]+)>; *rel=\"next\"", link))[[1]] else character()
    if (length(nxt) < 2L) break
    url <- nxt[2]
  }
  if (length(out) == 0L) data.frame(path = character(), size = numeric(), sha256 = character())
  else do.call(rbind, out)
}

# Compare a file table (file, bytes, sha256 relative to the prefix) with the Hub
# listing of the folders it touches. Returns the table with `on_hub` (present with
# the local size and, when reported, the local SHA-256) and `reason`.
shard_verify_listing <- function(files, prefix, list_fn) {
  folders <- unique(dirname(files$file))
  hub <- do.call(rbind, lapply(folders, function(d) list_fn(if (d == ".") prefix else paste0(prefix, "/", d))))
  if (is.null(hub)) hub <- data.frame(path = character(), size = numeric(), sha256 = character())
  m <- match(paste0(prefix, "/", files$file), hub$path)
  size_ok <- !is.na(m) & hub$size[m] == files$bytes
  sha_ok <- is.na(m) | is.na(hub$sha256[m]) | hub$sha256[m] == files$sha256
  files$on_hub <- size_ok & sha_ok
  files$reason <- ifelse(is.na(m), "not on the Hub",
                         ifelse(!size_ok, "size differs", ifelse(!sha_ok, "sha256 differs", "")))
  files
}

# `scripts/upload_hf.sh` as an upload function: returns list(status, stdout, stderr).
# The token is never read here (the `hf` CLI reads it itself).
hf_upload_via_script <- function(dir, message, prefix, repo, append, apply, script,
                                 exclude_manifest = TRUE, timeout = 3600) {
  env <- c(ASTRO_HF_PREFIX = prefix, ASTRO_HF_REPO = repo,
           if (apply) c(APPLY = "1"),
           if (append) c(ASTRO_HF_APPEND = "1"),
           if (exclude_manifest) c(ASTRO_HF_EXCLUDE_MANIFEST = "1"))
  r <- processx::run("bash", c(script, dir, message), env = c("current", env),
                     error_on_status = FALSE, timeout = timeout)
  list(status = r$status, stdout = r$stdout, stderr = r$stderr)
}

# Upload the finished shards `ids` as ONE commit and verify them. `upload_fn(dir,
# message, append)` returns list(status, ...) and is called only when not every file
# is already on the Hub (a retry after an upload whose check failed). With `apply =
# FALSE` nothing is marked or deleted. Returns a one-row tibble (the log line); aborts
# (cli_abort) when the upload failed or the listing does not match.
shard_upload_batch <- function(dirs, ids, prefix, upload_fn, list_fn, first, apply = TRUE,
                               message = NULL, now = Sys.time) {
  stamp <- format(now(), "%Y%m%dT%H%M%SZ", tz = "UTC")
  batch_dir <- file.path(dirs$batch, paste0("batch-", stamp))
  unlink(batch_dir, recursive = TRUE)
  dir.create(batch_dir, recursive = TRUE)
  on.exit(unlink(batch_dir, recursive = TRUE), add = TRUE)
  files <- do.call(rbind, lapply(ids, function(i) {
    utils::read.csv(shard_marker_paths(dirs, i)$files, stringsAsFactors = FALSE)
  }))
  for (f in files$file) {
    to <- file.path(batch_dir, f)
    dir.create(dirname(to), showWarnings = FALSE, recursive = TRUE)
    from <- file.path(dirs$stage, f)
    if (!file.link(from, to) && !file.copy(from, to)) {
      cli::cli_abort("Could not stage {.file {f}} for the upload.")
    }
  }
  man <- data.frame(file = files$file, bytes = files$bytes, rows = files$rows,
                    row_groups = NA_real_, sha256 = files$sha256, col_sums = NA_character_,
                    stringsAsFactors = FALSE)
  write_hf_manifest(man, file.path(batch_dir, "MANIFEST.csv"))
  msg <- if (is.null(message)) {
    sprintf("Add shards %d to %d (%d files)", min(ids), max(ids), nrow(files))
  } else {
    message
  }
  t0 <- proc.time()[["elapsed"]]
  upload_seconds <- 0
  verify_seconds <- 0
  status <- "dry_run"
  if (apply) {
    pre <- shard_verify_listing(files, prefix, list_fn)
    if (all(pre$on_hub)) {
      status <- "already_on_hub"
    } else if (any(pre$on_hub) || any(pre$reason != "not on the Hub")) {
      cli::cli_abort(c("x" = "Some of the batch is on the Hub and some is not (or differs); not uploading.",
                       "i" = "First: {pre$file[pre$reason != ''][1]}: {pre$reason[pre$reason != ''][1]}"))
    } else {
      r <- upload_fn(batch_dir, msg, append = !first)
      upload_seconds <- proc.time()[["elapsed"]] - t0
      if (!identical(r$status, 0L)) {
        cli::cli_abort(c("x" = "The upload of shards {min(ids)} to {max(ids)} failed (exit {r$status}).",
                         "i" = substr(paste(r$stderr, collapse = " "), 1, 300)))
      }
      status <- "uploaded"
    }
    t1 <- proc.time()[["elapsed"]]
    chk <- shard_verify_listing(files, prefix, list_fn)
    verify_seconds <- proc.time()[["elapsed"]] - t1
    if (!all(chk$on_hub)) {
      bad <- chk[!chk$on_hub, , drop = FALSE]
      cli::cli_abort(c("x" = "{nrow(bad)} file{?s} of the batch not confirmed by the Hub's listing; local files kept.",
                       "i" = "First: {bad$file[1]}: {bad$reason[1]}"))
    }
    utc <- format(now(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
    for (i in ids) {
      writeLines(c(paste0("uploaded_utc=", utc), paste0("batch=", stamp)), shard_marker_paths(dirs, i)$uploaded)
    }
    unlink(file.path(dirs$stage, files$file))
  } else {
    # dry run: the upload function prints what it WOULD write; nothing is marked or deleted
    r <- upload_fn(batch_dir, msg, append = !first)
    cat(r$stdout, sep = "\n")
    if (!identical(r$status, 0L)) {
      cli::cli_abort(c("x" = "The dry run for shards {min(ids)} to {max(ids)} failed (exit {r$status}).",
                       "i" = substr(paste(r$stderr, collapse = " "), 1, 300)))
    }
  }
  unlink(batch_dir, recursive = TRUE)
  tibble::tibble(batch = stamp, status = status, shard_first = min(ids), shard_last = max(ids),
                 n_shards = length(ids), n_files = nrow(files), bytes = sum(files$bytes),
                 upload_seconds = upload_seconds, verify_seconds = verify_seconds,
                 utc = format(now(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))
}

# One pass of the uploader: uploads one batch when at least `batch` shards wait
# (or any wait and `flush`). Returns the log row, or NULL when nothing was done.
shard_upload_step <- function(dirs, prefix, batch, flush, upload_fn, list_fn, apply = TRUE,
                              now = Sys.time) {
  pend <- shard_pending(dirs)
  if (length(pend) == 0L || (length(pend) < batch && !flush)) {
    return(NULL)
  }
  first <- length(list.files(dirs$state, pattern = "-uploaded\\.txt$")) == 0L
  shard_upload_batch(dirs, utils::head(pend, batch), prefix, upload_fn, list_fn, first, apply, now = now)
}
