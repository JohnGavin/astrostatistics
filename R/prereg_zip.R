# The pre-registered record's ZIP, downloaded ONCE and kept (plans/0028-prereg-redownload.md; ISSUES.md #34 and #30).
# Zenodo 23175179 holds tic4206066_S110_prereg_final.zip, whose ephemeris_final.json has signal A and signal B. The older
# fetch (R/prereg.R) read A and deleted its temporary copy, so B's times and any stated uncertainty were never read. These
# functions fetch the ZIP into the gitignored data tree, never delete it, record its sha256 and time in the run log, and
# read members from the kept copy, so every later run is offline. The reply is untrusted data: a member is extracted as
# text into a fresh temporary directory and parsed, never executed. Settings come in as `cfg` (cfg_prereg_zip).

# The address of the record's file: the record's own address, "/files/<key>/content" (the form plans/0011's amendment
# recorded for the record's README and SHA256SUMS.txt, which answered HTTP 200). No metadata request is needed.
prereg_zip_url <- function(cfg) {
  paste0(cfg$prereg_record_url, "/files/", utils::URLencode(cfg$prereg_file_key, reserved = TRUE), "/content")
}

# Where the kept copy lives.
prereg_zip_path <- function(cfg) {
  file.path(cfg$data_dir, cfg$prereg_zip_cache_dir, cfg$prereg_file_key)
}

# ONE download of the ZIP at `url` to `path`, made at most once: when `path` exists it is read (never fetched again); when
# an earlier attempt failed (`path`.failed exists) nothing is requested and the failure is reported, until the owner
# deletes that file. One attempt only (no retries). A reply over cfg$prereg_zip_max_bytes is refused by libcurl and nothing
# is written. A fresh fetch appends one row to the run log: its step names the sha256 and the md5. The kept copy is never
# deleted by this code. Returns list(status, http, bytes, sha256, md5, fetched_utc, path, message); status is "fetched",
# "cached", "refused", "request_failed" or "earlier_failure".
prereg_zip_fetch <- function(cfg, url = prereg_zip_url(cfg), path = prereg_zip_path(cfg), git_sha = NA_character_) {
  res <- function(status, message = NA_character_, http = NA_integer_, bytes = NA_real_, sha = NA_character_,
                  md5 = NA_character_, at = NA_character_) {
    list(status = status, http = as.integer(http), bytes = bytes, sha256 = sha, md5 = md5, fetched_utc = at, path = path,
         message = message)
  }
  if (file.exists(path)) {
    return(res("cached", bytes = as.numeric(file.size(path)), sha = file_sha256(path), md5 = unname(tools::md5sum(path))))
  }
  failed <- paste0(path, ".failed")
  if (file.exists(failed)) {
    return(res("earlier_failure", paste("an earlier request failed and is not repeated:", readLines(failed, n = 1L, warn = FALSE))))
  }
  if (length(url) != 1L || is.na(url) || !startsWith(url, "https://") && !startsWith(url, "file://")) {
    return(res("refused", "the URL is not https"))
  }
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  h <- curl::new_handle(timeout = cfg$prereg_zip_timeout_s, followlocation = TRUE)
  curl::handle_setopt(h, maxfilesize_large = cfg$prereg_zip_max_bytes)
  tmp <- paste0(path, ".part")
  got <- tryCatch(curl::curl_fetch_disk(url, tmp, handle = h), error = function(e) e)
  drop_part <- function() if (file.exists(tmp)) file.remove(tmp)
  if (inherits(got, "error")) {
    drop_part()
    msg <- conditionMessage(got)
    too_big <- grepl("maximum file size|size limit", msg, ignore.case = TRUE)
    if (!too_big) {
      writeLines(msg, failed)
    }
    return(res(if (too_big) "refused" else "request_failed", if (too_big) paste("over the size limit:", msg) else msg))
  }
  code <- as.integer(got$status_code)
  if (!(code == 200L || (startsWith(url, "file://") && code == 0L))) {
    drop_part()
    msg <- paste("HTTP", code)
    writeLines(msg, failed)
    return(res("request_failed", msg, http = code))
  }
  file.rename(tmp, path)
  if (is.na(git_sha)) {
    git_sha <- tryCatch(system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE),
                        error = function(e) NA_character_, warning = function(w) NA_character_)[1L]
  }
  sha <- file_sha256(path)
  md5 <- unname(tools::md5sum(path))
  size <- as.numeric(file.size(path))
  at <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  row <- run_log_row(cfg$prereg_zip_log_stage, sprintf("prereg_zip-%s", format(Sys.time(), "%Y%m%dT%H%M%S", tz = "UTC")),
                     sprintf("fetch:prereg_zip http:%d sha256:%s md5:%s", code, sha, md5), NA_integer_, NA_integer_, NA_real_,
                     bytes_in = size, timestamp_utc = at, git_sha = git_sha)
  append_run_log(row, cfg$run_log_csv, cfg$data_dir)
  res("fetched", http = code, bytes = size, sha = sha, md5 = md5, at = at)
}

# The kept copy against what was recorded earlier: the size the record listed (plans/0011's amendment) and the md5 that
# fetch_prereg_ephemeris() recorded (after checking it against the record's own md5). SAME when equal, DIFFERENT when not
# (the record may have changed), INDETERMINATE when there is no copy to compare, always with the values.
prereg_zip_check <- function(fetch, cfg) {
  have <- fetch$status %in% c("fetched", "cached") && !is.na(fetch$sha256)
  mk <- function(check, earlier, now) {
    verdict <- if (!have) "INDETERMINATE" else if (identical(as.character(earlier), as.character(now))) "SAME" else "DIFFERENT"
    tibble::tibble(check = check, earlier = as.character(earlier), now = if (have) as.character(now) else NA_character_,
                   verdict = verdict,
                   reason = if (have) NA_character_ else paste0("no kept copy (", fetch$status, "): ", fetch$message))
  }
  dplyr::bind_rows(mk("bytes", format(cfg$prereg_zip_expected_bytes, scientific = FALSE), format(fetch$bytes, scientific = FALSE)),
                   mk("md5", cfg$prereg_zip_earlier_md5, fetch$md5))
}

# The text of one member of the kept ZIP, extracted into a fresh temporary directory (never into the project tree).
# list(status, message, text): status "ok", or a reason and NA text, never an error.
prereg_zip_member_text <- function(fetch, member) {
  bad <- function(status, message) list(status = status, message = message, text = NA_character_)
  if (!fetch$status %in% c("fetched", "cached") || !file.exists(fetch$path)) {
    return(bad("no_zip", paste0("there is no kept copy of the ZIP (", fetch$status, ")")))
  }
  if (grepl("(^|/)\\.\\.(/|$)", member) || startsWith(member, "/")) {
    return(bad("bad_member", "the member path leaves the extraction directory"))
  }
  out_dir <- tempfile("prereg_zip_")
  dir.create(out_dir)
  on.exit(unlink(out_dir, recursive = TRUE), add = TRUE)
  got <- tryCatch(utils::unzip(fetch$path, files = member, exdir = out_dir), error = function(e) e, warning = function(w) w)
  if (inherits(got, "condition")) {
    # unzip() warns, rather than failing, when the member is not in the archive
    return(bad(if (grepl("not found", conditionMessage(got), ignore.case = TRUE)) "no_member" else "bad_zip",
               paste("ZIP read:", conditionMessage(got))))
  }
  if (length(got) != 1L) {
    return(bad("no_member", "the ZIP lacks the expected ephemeris file"))
  }
  list(status = "ok", message = NA_character_, text = paste(readLines(got, warn = FALSE), collapse = "\n"))
}

# Every field of the ephemeris JSON, as a table: signal (the top-level key), path (the key path inside it, "[]" for an
# array's elements, which are described by their first element), class, length, and a short example of a scalar. Nothing is
# judged here: whether a field is an uncertainty is read from this table.
prereg_json_fields <- function(text) {
  j <- tryCatch(jsonlite::fromJSON(text, simplifyVector = FALSE), error = function(e) e)
  empty <- tibble::tibble(signal = character(), path = character(), class = character(), n = integer(), example = character())
  if (inherits(j, "error") || !is.list(j)) {
    return(empty)
  }
  rows <- list()
  walk <- function(x, signal, path) {
    cls <- if (is.list(x)) (if (is.null(names(x))) "array" else "object") else class(x)[1L]
    ex <- if (is.list(x)) NA_character_ else substr(paste(format(x, digits = 15), collapse = " "), 1L, 60L)
    rows[[length(rows) + 1L]] <<- tibble::tibble(signal = signal, path = path, class = cls, n = length(x), example = ex)
    if (is.list(x) && length(x) > 0L) {
      if (is.null(names(x))) {
        walk(x[[1L]], signal, paste0(path, "[]"))
      } else {
        for (nm in names(x)) walk(x[[nm]], signal, if (nzchar(path)) paste0(path, ".", nm) else nm)
      }
    }
  }
  for (nm in names(j)) walk(j[[nm]], nm, "")
  dplyr::bind_rows(rows)
}

# ---- the uncertainty the file states (ISSUES.md #30) ------------------------------------------------------------------
# The field table (prereg_json_fields()) showed two kinds of stated uncertainty in ephemeris_final.json: per epoch,
# `epochs[].sigma_pred_min` (the 1-sigma uncertainty of the predicted transit time, in minutes; signals A and B), and for
# signal A the 2x2 covariance `cov_T0_P` of (T0, P) in days and days squared, from which A's per-epoch sigma follows as
# sqrt(V00 + 2 n V01 + n^2 V11) for epoch number n (tc = T0 + n P). Written after the file was read: the names are the file's.

# The uncertainty tables from the ephemeris JSON (text). Returns list(status, message, epochs, cov, check, outcome):
#   epochs   signal, epoch, tc_btjd, sigma_pred_min (as stated), sigma_d (days: minutes / 1440)
#   cov      signal A's covariance as rows: param (T0, P), then the matrix entries v_T0, v_P (days^2)
#   check    for signal A: the sigma recomputed from the covariance against the stated one, per epoch, with a verdict
#            CONSISTENT (within cfg$prereg_sigma_check_tol_min) or INCONSISTENT; INDETERMINATE without a covariance
#   outcome  per signal: FOUND (at least one finite stated sigma) or NONE_STATED, with the fields that were looked for
# A text that is not the expected JSON is a status with its reason and empty tables, never an error.
parse_prereg_uncertainty <- function(text, cfg) {
  e_epochs <- tibble::tibble(signal = character(), epoch = integer(), tc_btjd = numeric(), sigma_pred_min = numeric(), sigma_d = numeric())
  e_cov <- tibble::tibble(param = character(), v_T0 = numeric(), v_P = numeric())
  e_check <- tibble::tibble(signal = character(), epoch = integer(), sigma_from_cov_min = numeric(), sigma_stated_min = numeric(),
                            abs_diff_min = numeric(), verdict = character())
  e_out <- tibble::tibble(signal = character(), outcome = character(), n_epochs = integer(), n_sigma = integer(), fields = character(),
                          reason = character())
  fail <- function(status, message) {
    list(status = status, message = message, epochs = e_epochs, cov = e_cov, check = e_check, outcome = e_out)
  }
  j <- tryCatch(jsonlite::fromJSON(text, simplifyVector = FALSE), error = function(e) e)
  if (inherits(j, "error") || !is.list(j)) {
    return(fail("bad_reply", "the ephemeris file is not JSON"))
  }
  num <- function(x) if (is.null(x) || length(x) != 1L || is.list(x)) NA_real_ else suppressWarnings(as.numeric(x))
  rows <- list()
  outs <- list()
  for (sg in cfg$prereg_signals) {
    s <- j[[sg]]
    ep <- if (is.list(s)) s$epochs else NULL
    if (length(ep) == 0L) {
      outs[[sg]] <- tibble::tibble(signal = sg, outcome = "NONE_STATED", n_epochs = 0L, n_sigma = 0L,
                                   fields = cfg$prereg_sigma_field, reason = "the file has no epochs for this signal")
      next
    }
    d <- tibble::tibble(signal = sg, epoch = vapply(ep, function(e) as.integer(num(e$epoch)), integer(1)),
                        tc_btjd = vapply(ep, function(e) num(e$tc_btjd), numeric(1)),
                        sigma_pred_min = vapply(ep, function(e) num(e[[cfg$prereg_sigma_field]]), numeric(1)))
    d$sigma_d <- d$sigma_pred_min / cfg$prereg_minutes_per_day
    rows[[sg]] <- d
    n_sig <- sum(is.finite(d$sigma_pred_min))
    outs[[sg]] <- tibble::tibble(signal = sg, outcome = if (n_sig > 0L) "FOUND" else "NONE_STATED", n_epochs = nrow(d), n_sigma = n_sig,
                                 fields = cfg$prereg_sigma_field,
                                 reason = if (n_sig > 0L) NA_character_ else paste0("no epoch has a finite ", cfg$prereg_sigma_field))
  }
  epochs <- if (length(rows) == 0L) e_epochs else dplyr::bind_rows(rows)
  outcome <- if (length(outs) == 0L) e_out else dplyr::bind_rows(outs)
  # signal A's covariance, when the file has it, and the check of the stated sigma against it
  a <- j[[cfg$prereg_cov_signal]]
  cv <- if (is.list(a)) a[[cfg$prereg_cov_field]] else NULL
  cov_ok <- is.list(cv) && length(cv) == 2L && all(vapply(cv, function(r) is.list(r) && length(r) == 2L, logical(1)))
  m <- if (cov_ok) matrix(vapply(unlist(cv, recursive = FALSE), num, numeric(1)), nrow = 2L, byrow = TRUE) else NULL
  if (!is.null(m) && all(is.finite(m)) && isTRUE(all.equal(m[1L, 2L], m[2L, 1L]))) {
    cov <- tibble::tibble(param = c("T0", "P"), v_T0 = m[, 1L], v_P = m[, 2L])
    da <- epochs[epochs$signal == cfg$prereg_cov_signal, , drop = FALSE]
    from_cov <- sqrt(m[1L, 1L] + 2 * da$epoch * m[1L, 2L] + da$epoch^2 * m[2L, 2L]) * cfg$prereg_minutes_per_day
    diff <- abs(from_cov - da$sigma_pred_min)
    check <- tibble::tibble(signal = da$signal, epoch = da$epoch, sigma_from_cov_min = from_cov, sigma_stated_min = da$sigma_pred_min,
                            abs_diff_min = diff,
                            verdict = ifelse(is.finite(diff) & diff <= cfg$prereg_sigma_check_tol_min, "CONSISTENT",
                                             ifelse(is.finite(diff), "INCONSISTENT", "INDETERMINATE")))
  } else {
    cov <- e_cov
    check <- e_check
  }
  list(status = "ok", message = NA_character_, epochs = epochs, cov = cov, check = check, outcome = outcome)
}
