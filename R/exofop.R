# The ExoFOP-TESS request of plans/0027-exofop-request.md (ISSUES.md #35): is the control star a TOI (TESS Object of
# Interest) and, if so, what ephemeris (period and epoch, with errors) does ExoFOP publish? Written from scratch for this
# pipeline. Pure functions and one fetch function: the settings come in as `cfg` (cfg_exofop), never CONFIG.
#
# Three outcomes, and an error and a "not a TOI" never share one:
#   FOUND          a row for the star with a period, an epoch and both errors, and a period within the claim's tolerance
#   NOT_A_TOI      a well-formed reply that identifies the star and holds no TOI or CTOI row for it
#   INDETERMINATE  anything else (a failed or refused request, a reply that is not what the parser reads, a row without
#                  an ephemeris), always with its reason
# Times are BTJD (BJD - 2457000, days); an epoch the reply gives as a BJD is converted and labelled.

# ---- one request, made once ------------------------------------------------------------------------------------------

# One GET of `url`, cached at `path`. Made at most once: when `path` exists it is read, never fetched again; when an
# earlier attempt failed (`path`.failed exists) nothing is requested and the failure is reported, until the owner deletes
# that file. No account, no key, no cookies; a generic User-Agent. At least cfg$exofop_min_gap_s seconds after the previous
# request (the time of which is kept in <cache>/last_request). A reply whose Content-Length is over `max_bytes` is refused
# by libcurl (maxfilesize) and nothing is written. A fresh fetch appends one row to the run log: its step names the sha256.
# Returns list(status, http, bytes, sha256, fetched_utc, path, message); status is "fetched", "cached", "refused" (no URL or
# too large), "request_failed" or "earlier_failure".
exofop_fetch_cached <- function(url, path, cfg, label, max_bytes = NA_real_, git_sha = NA_character_, now = Sys.time()) {
  res <- function(status, message = NA_character_, http = NA_integer_, bytes = NA_real_, sha = NA_character_,
                  at = NA_character_) {
    list(status = status, http = as.integer(http), bytes = bytes, sha256 = sha, fetched_utc = at, path = path,
         message = message)
  }
  if (file.exists(path)) {
    return(res("cached", bytes = as.numeric(file.size(path)), sha = file_sha256(path)))
  }
  failed <- paste0(path, ".failed")
  if (file.exists(failed)) {
    return(res("earlier_failure", paste("an earlier request failed and is not repeated:", readLines(failed, n = 1L, warn = FALSE))))
  }
  if (length(url) != 1L || is.na(url) || !nzchar(url)) {
    return(res("refused", "no documented URL for this request"))
  }
  if (!startsWith(url, "https://") && !startsWith(url, "file://")) {
    return(res("refused", "the URL is not https"))
  }
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  stamp_file <- file.path(dirname(path), "last_request")
  if (file.exists(stamp_file)) {
    last <- to_num(readLines(stamp_file, n = 1L, warn = FALSE))
    wait <- cfg$exofop_min_gap_s - (as.numeric(now) - last)
    if (is.finite(wait) && wait > 0) {
      Sys.sleep(wait)
    }
  }
  h <- curl::new_handle(timeout = cfg$exofop_timeout_s, followlocation = TRUE, useragent = cfg$exofop_user_agent)
  if (is.finite(max_bytes)) {
    curl::handle_setopt(h, maxfilesize_large = max_bytes)
  }
  tmp <- paste0(path, ".part")
  writeLines(sprintf("%.3f", as.numeric(Sys.time())), stamp_file)
  got <- tryCatch(curl::curl_fetch_disk(url, tmp, handle = h), error = function(e) e)
  unlink_part <- function() if (file.exists(tmp)) file.remove(tmp)
  if (inherits(got, "error")) {
    unlink_part()
    msg <- conditionMessage(got)
    too_big <- grepl("maximum file size|size limit|Maximum file size", msg, ignore.case = TRUE)
    if (!too_big) {
      writeLines(msg, failed)
    }
    return(res(if (too_big) "refused" else "request_failed", if (too_big) paste("over the size limit:", msg) else msg))
  }
  code <- as.integer(got$status_code)
  if (!(code == 200L || (startsWith(url, "file://") && code == 0L))) {
    unlink_part()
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
  size <- as.numeric(file.size(path))
  at <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  row <- run_log_row(cfg$exofop_log_stage, sprintf("%s-%s", label, format(Sys.time(), "%Y%m%dT%H%M%S", tz = "UTC")),
                     sprintf("fetch:%s http:%d sha256:%s", label, code, sha), NA_integer_, NA_integer_, NA_real_,
                     bytes_in = size, timestamp_utc = at, git_sha = git_sha)
  append_run_log(row, cfg$run_log_csv, cfg$data_dir)
  res("fetched", http = code, bytes = size, sha = sha, at = at)
}

# The text of a cached reply (the untrusted data the parser reads); NA when there is no reply.
exofop_read_reply <- function(fetch) {
  if (!fetch$status %in% c("fetched", "cached") || !file.exists(fetch$path)) {
    return(NA_character_)
  }
  txt <- rawToChar(readBin(fetch$path, "raw", n = file.size(fetch$path)))
  Encoding(txt) <- "UTF-8"
  txt
}

# The files of the three requests under the cache: list(help, target, toi_table). The target file's extension is the
# setting's ("csv" or "json").
exofop_paths <- function(cfg) {
  dir <- file.path(cfg$data_dir, cfg$exofop_cache_dir)
  ext <- if (is.na(cfg$exofop_target_ext)) "unknown" else cfg$exofop_target_ext
  list(help = file.path(dir, "help.html"), functions = file.path(dir, "functions.html"),
       target = file.path(dir, paste0("target.", ext)), toi_table = file.path(dir, "toi_table.csv"))
}

# The host of an https URL ("https://exofop.ipac.caltech.edu/tess/" -> "exofop.ipac.caltech.edu"); NA for anything else.
exofop_host <- function(url) {
  if (length(url) != 1L || is.na(url) || !grepl("^https://[^/?#]+", url)) {
    return(NA_character_)
  }
  tolower(sub("^https://([^/?#]+).*$", "\\1", url))
}

# `href` (as written in a page fetched from `base_url`) as an absolute https URL on the SAME host as `base_url`; NA when it
# is not (another host, another scheme, a fragment or script link, empty). The page is untrusted data: it can name only
# addresses of the site it came from.
exofop_resolve_href <- function(href, base_url) {
  href <- gsub("&#38;|&amp;", "&", trimws(href), ignore.case = TRUE)   # HTML writes "&" in an attribute as &amp;
  host <- exofop_host(base_url)
  if (length(href) != 1L || is.na(href) || !nzchar(href) || is.na(host) || grepl("^(#|javascript:|mailto:)", href, ignore.case = TRUE)) {
    return(NA_character_)
  }
  base_dir <- sub("[?#].*$", "", base_url)
  base_dir <- sub("[^/]*$", "", base_dir)
  abs <- if (grepl("^[a-z][a-z0-9+.-]*:", href, ignore.case = TRUE)) {
    href
  } else if (startsWith(href, "//")) {
    paste0("https:", href)
  } else if (startsWith(href, "/")) {
    paste0("https://", host, href)
  } else {
    paste0(base_dir, sub("^\\./", "", href))
  }
  if (!identical(exofop_host(abs), host) || grepl("\\.\\./", abs)) {
    return(NA_character_)
  }
  abs
}

# The one link of `html` whose text is `link_text` (whitespace and case ignored), as an absolute URL resolved against
# `base_url`. list(url, reason): url NA with the reason when there is no such link, more than one with different targets,
# or its address is not on the page's own site. Written for ExoFOP's page, whose anchors are not always closed: the text
# runs up to the next "<".
exofop_link_url <- function(html, link_text, base_url) {
  none <- function(why) list(url = NA_character_, reason = why)
  if (length(html) != 1L || is.na(html) || !nzchar(html)) {
    return(none("there is no reply to read the link from"))
  }
  m <- gregexpr("<a\\s[^>]*?href\\s*=\\s*[\"']([^\"']*)[\"'][^>]*>([^<]*)", html, ignore.case = TRUE, perl = TRUE)[[1L]]
  if (m[1L] == -1L) {
    return(none("the reply has no links"))
  }
  pieces <- regmatches(html, list(m))[[1L]]
  hrefs <- sub("(?s)^.*?href\\s*=\\s*[\"']([^\"']*)[\"'].*$", "\\1", pieces, ignore.case = TRUE, perl = TRUE)
  texts <- trimws(gsub("\\s+", " ", sub("^[^>]*>", "", pieces)))
  hit <- which(tolower(texts) == tolower(trimws(gsub("\\s+", " ", link_text))))
  if (length(hit) == 0L) {
    return(none(sprintf("the reply has no link with the text '%s'", link_text)))
  }
  urls <- unique(vapply(hrefs[hit], exofop_resolve_href, character(1), base_url = base_url))
  if (length(urls) != 1L) {
    return(none(sprintf("the link '%s' has %d different targets", link_text, length(urls))))
  }
  if (is.na(urls)) {
    return(none("the link's address is not an address on the page's own site"))
  }
  list(url = urls, reason = NA_character_)
}

# Every address a page documents, as a table (url, how it was found, the text around it). Found: each href, and each
# "name.php?query" or https address written in the text (a page that documents a function writes its address as text).
# Only addresses on the page's own site are kept. Nothing is requested and nothing is judged: which address is a target
# record and which the TOI table is read from this table, by the owner or a dated note, never guessed here.
exofop_documented_urls <- function(html, base_url, width = 80L) {
  empty <- tibble::tibble(url = character(), found_as = character(), context = character())
  if (length(html) != 1L || is.na(html) || !nzchar(html)) {
    return(empty)
  }
  plain <- gsub("\\s+", " ", gsub("<[^>]*>", " ", html))
  grab <- function(rx, hay, found_as) {
    m <- gregexpr(rx, hay, ignore.case = TRUE, perl = TRUE)[[1L]]
    if (m[1L] == -1L) {
      return(empty)
    }
    len <- attr(m, "match.length")
    raw <- substring(hay, m, m + len - 1L)
    val <- if (identical(found_as, "href")) sub("(?s)^.*?[\"']([^\"']*)[\"'].*$", "\\1", raw, perl = TRUE) else raw
    val <- sub("[.,;:)]+$", "", val)
    ctx <- trimws(substring(hay, pmax(1L, m - width), m + len - 1L + width))
    url <- vapply(val, exofop_resolve_href, character(1), base_url = base_url, USE.NAMES = FALSE)
    keep <- !is.na(url)
    tibble::tibble(url = url[keep], found_as = rep(found_as, sum(keep)), context = ctx[keep])
  }
  out <- dplyr::bind_rows(
    grab("href\\s*=\\s*[\"'][^\"']*[\"']", gsub("\\s+", " ", html), "href"),
    grab("https://[^\\s\"'<>()]+", plain, "text"),
    grab("(?<![A-Za-z0-9_/.:-])[A-Za-z0-9_/-]+\\.php\\?[^\\s\"'<>()]+", plain, "text")
  )
  out[!duplicated(out[c("url", "found_as")]), , drop = FALSE]
}

# The target URL for a TIC id ({id} filled with the digits); NA when the setting is NA.
exofop_target_url_for <- function(tic, cfg) {
  if (is.na(cfg$exofop_target_url)) {
    return(NA_character_)
  }
  sub("{id}", sprintf("%.0f", tic), cfg$exofop_target_url, fixed = TRUE)
}

# ---- reading a reply ------------------------------------------------------------------------------------------------

# Lower-case, only letters and digits: how a header name is compared ("Period (days) err" -> "perioddayserr").
exofop_norm <- function(x) gsub("[^a-z0-9]", "", tolower(x))

# A reply's text as a list of tables (data frames of text columns): the one table of a CSV, or every array of objects found
# anywhere in a JSON reply. Returns list(ok, reason, blocks). An HTML page, an empty body or a body that is neither is not ok.
exofop_blocks <- function(text, ext) {
  bad <- function(why) list(ok = FALSE, reason = why, blocks = list())
  if (length(text) != 1L || is.na(text) || !nzchar(trimws(text))) {
    return(bad("the reply is empty"))
  }
  head <- tolower(substr(trimws(text), 1L, 15L))
  if (startsWith(head, "<!doctype") || startsWith(head, "<html")) {
    return(bad("the reply is an HTML page, not the documented data format"))
  }
  if (identical(ext, "json")) {
    parsed <- tryCatch(jsonlite::fromJSON(text, simplifyVector = FALSE), error = function(e) e)
    if (inherits(parsed, "error")) {
      return(bad(paste("the reply is not valid JSON:", conditionMessage(parsed))))
    }
    blocks <- list()
    walk <- function(x) {
      if (!is.list(x)) {
        return(invisible())
      }
      is_rows <- length(x) > 0L && is.null(names(x)) && all(vapply(x, function(e) is.list(e) && !is.null(names(e)), logical(1)))
      if (is_rows) {
        cols <- unique(unlist(lapply(x, names)))
        df <- as.data.frame(stats::setNames(lapply(cols, function(cn) {
          vapply(x, function(e) {
            v <- e[[cn]]
            if (is.null(v) || length(v) != 1L || is.list(v)) NA_character_ else as.character(v)
          }, character(1))
        }), cols), stringsAsFactors = FALSE, check.names = FALSE)
        blocks[[length(blocks) + 1L]] <<- df
      }
      for (e in x) walk(e)
      invisible()
    }
    walk(parsed)
    return(list(ok = TRUE, reason = NA_character_, blocks = blocks))
  }
  df <- tryCatch(utils::read.csv(text = text, colClasses = "character", check.names = FALSE, strip.white = TRUE,
                                 na.strings = c("", "NA")), error = function(e) e)
  if (inherits(df, "error")) {
    return(bad(paste("the reply is not a CSV table:", conditionMessage(df))))
  }
  if (ncol(df) < 2L) {
    return(bad("the reply has fewer than two columns, so it is not a CSV table"))
  }
  list(ok = TRUE, reason = NA_character_, blocks = list(df))
}

# The column of `df` for each kept field (first candidate present), NA when none; named by field.
exofop_pick_columns <- function(df, cfg) {
  nn <- exofop_norm(names(df))
  vapply(cfg$exofop_columns, function(cands) {
    hit <- match(cands, nn)
    hit <- hit[!is.na(hit)]
    if (length(hit) == 0L) NA_character_ else names(df)[hit[1L]]
  }, character(1))
}

# An empty rows table (the columns every result has).
exofop_empty_rows <- function() {
  tibble::tibble(id = character(), tic_id = numeric(), period_d = numeric(), period_err_d = numeric(),
                 epoch_input = numeric(), epoch_scale = character(), epoch_btjd = numeric(), epoch_err_d = numeric(),
                 duration_h = numeric(), depth = numeric(), disposition = character(), source = character(),
                 source_date = character())
}

# The rows for the star from the tables of a reply: list(rows, tic_column, ephemeris_columns). A table that has a TIC column
# keeps only the rows whose TIC equals `tic`; a table with no TIC column (a record of one target) keeps all its rows, but only
# when it has a period or an epoch column (so a table of something else is not read as a TOI). Epochs above
# cfg$exofop_bjd_min are BJDs and become BTJD by subtracting `btjd_offset`; epoch_scale says which it was.
exofop_rows <- function(blocks, tic, source, cfg, btjd_offset) {
  out <- list()
  tic_col_seen <- FALSE
  for (df in blocks) {
    cols <- exofop_pick_columns(df, cfg)
    if (is.na(cols[["period"]]) && is.na(cols[["epoch"]])) {
      next
    }
    keep <- rep(TRUE, nrow(df))
    if (is.na(cols[["tic"]]) && identical(source, "toi_table")) {
      next # a table of many stars with no TIC column cannot say which row is ours
    }
    if (!is.na(cols[["tic"]])) {
      tic_col_seen <- TRUE
      ids <- to_num(df[[cols[["tic"]]]])
      keep <- !is.na(ids) & ids == tic
    }
    d <- df[keep, , drop = FALSE]
    if (nrow(d) == 0L) {
      next
    }
    get <- function(field) if (is.na(cols[[field]])) rep(NA_character_, nrow(d)) else d[[cols[[field]]]]
    epoch <- to_num(get("epoch"))
    is_bjd <- !is.na(epoch) & epoch > cfg$exofop_bjd_min
    # a row with neither a period nor an epoch is not an ephemeris row (ExoFOP's target record has a provenance row of
    # empty fields at the head of its parameters): it is dropped here, so it is never listed as a TOI
    has_eph <- !is.na(to_num(get("period"))) | !is.na(epoch)
    d <- d[has_eph, , drop = FALSE]
    if (nrow(d) == 0L) {
      next
    }
    epoch <- epoch[has_eph]
    is_bjd <- is_bjd[has_eph]
    out[[length(out) + 1L]] <- tibble::tibble(
      id = get("id"), tic_id = rep(tic, nrow(d)), period_d = to_num(get("period")), period_err_d = to_num(get("period_err")),
      epoch_input = epoch, epoch_scale = ifelse(is.na(epoch), NA_character_, ifelse(is_bjd, "BJD", "BTJD")),
      epoch_btjd = ifelse(is_bjd, epoch - btjd_offset, epoch), epoch_err_d = to_num(get("epoch_err")),
      duration_h = to_num(get("duration")), depth = to_num(get("depth")), disposition = get("disposition"),
      source = rep(source, nrow(d)), source_date = get("date"))
  }
  rows <- if (length(out) == 0L) exofop_empty_rows() else dplyr::bind_rows(out)
  list(rows = rows, tic_column_seen = tic_col_seen)
}

# ---- the outcome ----------------------------------------------------------------------------------------------------

# FOUND / NOT_A_TOI / INDETERMINATE for one reply. `fetch` is exofop_fetch_cached()'s result; `text` the reply; `kind`
# "target" (a record of one star) or "toi_table" (the whole TOI table); `claimed_period` and `tol` pick the row that is
# the signal (relative tolerance). Returns list(outcome, reason, rows, chosen) with `chosen` a one-row table or NULL.
exofop_classify <- function(fetch, text, kind, tic, claimed_period, tol, cfg, btjd_offset) {
  res <- function(outcome, reason, rows = exofop_empty_rows(), chosen = NULL) {
    list(outcome = outcome, reason = reason, rows = rows, chosen = chosen)
  }
  if (!fetch$status %in% c("fetched", "cached")) {
    return(res("INDETERMINATE", sprintf("no reply (%s): %s", fetch$status, fetch$message)))
  }
  ext <- if (identical(kind, "target")) cfg$exofop_target_ext else "csv"
  b <- exofop_blocks(text, ext)
  if (!b$ok) {
    return(res("INDETERMINATE", b$reason))
  }
  r <- exofop_rows(b$blocks, tic, kind, cfg, btjd_offset)
  if (nrow(r$rows) == 0L) {
    named <- grepl(sprintf("%.0f", tic), text, fixed = TRUE)
    mentions_toi <- grepl("toi", text, ignore.case = TRUE)
    if (identical(kind, "toi_table")) {
      # a table that has a TIC column and rows, none of them this star
      has_rows <- any(vapply(b$blocks, function(d) nrow(d) > 0L && !is.na(exofop_pick_columns(d, cfg)[["tic"]]), logical(1)))
      return(if (has_rows) res("NOT_A_TOI", "the TOI table has no row for this TIC id")
             else res("INDETERMINATE", "the reply has no table with a TIC id column"))
    }
    if (named && !mentions_toi) {
      return(res("NOT_A_TOI", "the target record names the TIC id and has no TOI or CTOI entry"))
    }
    return(res("INDETERMINATE", if (!named) "the reply does not name the TIC id" else
                 "the reply mentions TOI but the parser found no row with a period or an epoch"))
  }
  rows <- r$rows
  complete <- is.finite(rows$period_d) & is.finite(rows$epoch_btjd) & is.finite(rows$period_err_d) & is.finite(rows$epoch_err_d)
  near <- is.finite(rows$period_d) & abs(rows$period_d - claimed_period) / claimed_period <= tol
  ok <- complete & near
  if (any(ok)) {
    return(res("FOUND", sprintf("%d row(s); ephemeris of %s", sum(ok), rows$id[which(ok)[1L]]), rows, rows[which(ok)[1L], , drop = FALSE]))
  }
  why <- if (!any(complete)) {
    "rows exist but none has a period, an epoch and both errors"
  } else {
    sprintf("rows with an ephemeris exist but none has a period within %g of the claimed one", tol)
  }
  res("INDETERMINATE", why, rows)
}

# ---- the forecast ---------------------------------------------------------------------------------------------------

# The ExoFOP forecast for the sector window as plan 0026's forward forecast has it: one component per transit, weight 1,
# unscaled: mean t0 + n P, sd sqrt(t0_err^2 + n^2 P_err^2). `chosen` is the one-row table of a FOUND result; `eph` the
# fit that labels the cycle (the cycle of our best hypothesis nearest in time, as for the pre-registered times).
# Returns list(ok, reason, forecasts, components) shaped like forecast_forward()'s.
exofop_forward <- function(chosen, eph, tic, signal, cfg) {
  none <- function(why) list(ok = FALSE, reason = why, forecasts = tibble::tibble(), components = tibble::tibble())
  if (is.null(chosen) || nrow(chosen) != 1L) {
    return(none("no ephemeris row to forecast from"))
  }
  if (!all(is.finite(c(chosen$period_d, chosen$epoch_btjd, chosen$period_err_d, chosen$epoch_err_d))) || chosen$period_d <= 0) {
    return(none("the ephemeris is not finite and positive"))
  }
  start <- forecast_utc_to_btjd(cfg$forecast_s110_start_utc, cfg)
  end <- forecast_utc_to_btjd(cfg$forecast_s110_end_utc, cfg)
  lo <- ceiling((start - chosen$epoch_btjd) / chosen$period_d)
  hi <- floor((end - chosen$epoch_btjd) / chosen$period_d)
  n <- if (lo > hi) integer() else seq(lo, hi)   # seq() would count backwards when no transit is in the window
  if (length(n) == 0L) {
    return(none("no transit of this ephemeris falls in the sector window"))
  }
  rows <- list()
  comps <- list()
  for (k in n) {
    mean <- chosen$epoch_btjd + k * chosen$period_d
    sd <- sqrt(chosen$epoch_err_d^2 + k^2 * chosen$period_err_d^2)
    cycle <- if (isTRUE(eph$ok)) as.integer(round((mean - eph$t0) / eph$period)) else NA_integer_
    comp <- tibble::tibble(alias = 1L, hyp = NA_integer_, weight = 1, n_hyp_cycle = k, mean = mean, sd = sd)
    rows[[length(rows) + 1L]] <- dplyr::bind_cols(
      tibble::tibble(example = "s110_forward", star = tic, signal = signal, sector = as.integer(cfg$forecast_s110_sector),
                     source = "exofop", cycle = cycle),
      forecast_interval_row(comp, cfg), tibble::tibble(scale_s = NA_real_, n_alias = 1L))
    comps[[length(comps) + 1L]] <- tibble::tibble(source = "exofop", cycle = cycle, alias = 1L, weight = 1, mean = mean, sd = sd)
  }
  list(ok = TRUE, reason = NA_character_, forecasts = dplyr::bind_rows(rows), components = dplyr::bind_rows(comps))
}

# ---- the whole result -----------------------------------------------------------------------------------------------

# The result of the two possible requests: request 1's when it settled the question (FOUND or NOT_A_TOI) or when request 2
# was not made; request 2's otherwise. `r2` NULL = request 2 was not made. Returns list(outcome, reason, rows, chosen, from).
exofop_combine <- function(r1, r2) {
  pick <- if (r1$outcome %in% c("FOUND", "NOT_A_TOI") || is.null(r2)) "target_record" else "toi_table"
  r <- if (identical(pick, "target_record")) r1 else r2
  if (identical(pick, "toi_table") && r2$outcome == "INDETERMINATE") {
    r$reason <- paste0(r2$reason, " (target record: ", r1$reason, ")")
  }
  c(r[c("outcome", "reason", "rows", "chosen")], list(from = pick))
}

# Should request 2 be made? Only when request 1 got a reply and settled nothing (INDETERMINATE with a reply), never after a
# failed or refused request 1 (that is reported as it is) and never after FOUND or NOT_A_TOI.
exofop_need_toi_table <- function(fetch1, r1) {
  identical(r1$outcome, "INDETERMINATE") && fetch1$status %in% c("fetched", "cached")
}

# The requests the run log records (stage cfg$exofop_log_stage, step "fetch:<label> http:<code> sha256:<hash>"): the record of
# every request ever made, whatever a later build of the tables sees (a cached reply reports no fetch time). One row per
# logged request: label, http, sha256, bytes, fetched_utc.
exofop_logged_fetches <- function(cfg) {
  empty <- tibble::tibble(label = character(), http = integer(), sha256 = character(), bytes = numeric(), fetched_utc = character())
  if (!file.exists(cfg$run_log_csv)) {
    return(empty)
  }
  log <- utils::read.csv(cfg$run_log_csv, stringsAsFactors = FALSE,
                         colClasses = c(stage = "character", run = "character", step = "character", timestamp_utc = "character"))
  hit <- log$stage == cfg$exofop_log_stage & startsWith(log$step, "fetch:")
  if (!any(hit)) {
    return(empty)
  }
  l <- log[hit, , drop = FALSE]
  tibble::tibble(label = sub("^fetch:(\\S+) .*$", "\\1", l$step), http = as.integer(sub("^.* http:(\\d+) .*$", "\\1", l$step)),
                 sha256 = sub("^.* sha256:(\\S+)$", "\\1", l$step), bytes = as.numeric(l$bytes_in), fetched_utc = l$timestamp_utc)
}

# The outcome as a one-row table (what plans/exofop_outcome.csv holds): the outcome, its reason, where it came from, the
# requests' facts, and the chosen ephemeris when FOUND. `logged` (exofop_logged_fetches()) gives the number of requests ever
# made; without it, only the fetches of this build are counted.
exofop_outcome_table <- function(res, fetches, logged = NULL) {
  ch <- res$chosen
  tibble::tibble(
    outcome = res$outcome, reason = res$reason, from = res$from,
    requests_made = if (is.null(logged)) sum(vapply(fetches, function(f) !is.null(f) && identical(f$status, "fetched"), logical(1)))
                    else nrow(logged),
    id = if (is.null(ch)) NA_character_ else ch$id,
    period_d = if (is.null(ch)) NA_real_ else ch$period_d,
    period_err_d = if (is.null(ch)) NA_real_ else ch$period_err_d,
    epoch_btjd = if (is.null(ch)) NA_real_ else ch$epoch_btjd,
    epoch_err_d = if (is.null(ch)) NA_real_ else ch$epoch_err_d)
}

# The request log as a table: one row per request that has a fetch result (status, HTTP status, bytes, sha256, time). A
# reply read from the cache has no fetch of its own, so its HTTP status and time come from the run log (`logged`) when the
# logged sha256 is the cached file's; otherwise they stay NA (the file is not the one that was logged).
exofop_request_table <- function(fetches, urls, logged = NULL) {
  rows <- lapply(names(fetches), function(nm) {
    f <- fetches[[nm]]
    if (is.null(f)) {
      return(NULL)
    }
    http <- f$http
    at <- f$fetched_utc
    if (!is.null(logged) && identical(f$status, "cached") && !is.na(f$sha256)) {
      m <- logged[logged$label == nm & logged$sha256 == f$sha256, , drop = FALSE]
      if (nrow(m) >= 1L) {
        http <- m$http[1L]
        at <- m$fetched_utc[1L]
      }
    }
    tibble::tibble(request = nm, url = urls[[nm]], status = f$status, http = http, bytes = f$bytes, sha256 = f$sha256,
                   fetched_utc = at, message = f$message)
  })
  dplyr::bind_rows(rows)
}
