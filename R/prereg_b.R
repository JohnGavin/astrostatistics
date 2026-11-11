# The pre-registered record's times for signal B (plans/0026-s110-forecast.md "Signal B", item 5; ISSUES.md #34).
# The record's ephemeris_final.json holds an entry B beside A (R/prereg.R reads A only). These functions read B from the
# same ZIP member, as separate functions: editing fetch_prereg_ephemeris() would outdate the prereg_ephemeris target, and
# with it every target that reads it, which could then only be rebuilt with a network request.
# Nothing here is called by a target that feeds the frozen forecasts yet: the ZIP is downloaded to a temporary file and
# deleted after A is read, so B's times need one more request, which prereg_ephemeris_b (a network target) makes.
# The settings come in as arguments (cfg_prereg), never CONFIG.

# A result when nothing could be read: the reason is kept, never a silent empty.
prereg_b_failed <- function(status, message) {
  list(status = status, message = message, title = NA_character_, md5 = NA_character_, present = NA,
       period_b = NA_real_, t0_b = NA_real_,
       epochs_b = tibble::tibble(epoch = integer(), tc_btjd = numeric(), tc_utc_calendar = character()))
}

# Parse ephemeris_final.json (text) for signal B: present = FALSE (and no epochs) when the file has no B entry or the
# entry lacks P and T0; otherwise its period, T0 and epochs (an empty `epochs` is a B with no predicted transit in the
# record, which is a finding, not an error).
parse_prereg_ephemeris_b <- function(text) {
  j <- jsonlite::fromJSON(text, simplifyVector = FALSE)
  b <- j$B
  empty <- tibble::tibble(epoch = integer(), tc_btjd = numeric(), tc_utc_calendar = character())
  if (!is.list(b) || !all(c("P", "T0") %in% names(b))) {
    return(list(present = FALSE, period_b = NA_real_, t0_b = NA_real_, epochs_b = empty))
  }
  ep <- b$epochs
  list(
    present = TRUE, period_b = as.numeric(b$P), t0_b = as.numeric(b$T0),
    epochs_b = if (length(ep) == 0L) empty else tibble::tibble(
      epoch = vapply(ep, function(e) as.integer(e$epoch), integer(1)),
      tc_btjd = vapply(ep, function(e) as.numeric(e$tc_btjd), numeric(1)),
      tc_utc_calendar = vapply(ep, function(e) as.character(e$tc_utc_calendar), character(1))
    )
  )
}

# The ephemeris JSON of the record as text: the metadata, then the ZIP (md5 checked against the record's), then the one
# member. cfg as for fetch_prereg_ephemeris(). Returns list(status, message, title, md5, text); a status other than "ok"
# carries the reason and no text.
prereg_member_text <- function(cfg) {
  bad <- function(status, message, title = NA_character_, md5 = NA_character_) {
    list(status = status, message = message, title = title, md5 = md5, text = NA_character_)
  }
  meta_path <- tempfile(fileext = ".json")
  on.exit(unlink(meta_path), add = TRUE)
  why <- download_to(cfg$prereg_record_url, meta_path, cfg)
  if (!is.null(why)) {
    return(bad("request_failed", paste("record metadata:", why)))
  }
  rec <- tryCatch(jsonlite::fromJSON(meta_path, simplifyVector = FALSE), error = function(e) e)
  if (inherits(rec, "error")) {
    return(bad("bad_reply", paste("record metadata is not JSON:", conditionMessage(rec))))
  }
  keys <- vapply(rec$files, function(f) as.character(f$key), character(1))
  hit <- which(keys == cfg$prereg_file_key)
  if (length(hit) != 1L) {
    return(bad("bad_reply", "the record does not list the expected ZIP exactly once"))
  }
  f <- rec$files[[hit]]
  title <- as.character(rec$metadata$title)
  zip_path <- tempfile(fileext = ".zip")
  on.exit(unlink(zip_path), add = TRUE)
  why <- download_to(f$links$self, zip_path, cfg)
  if (!is.null(why)) {
    return(bad("request_failed", paste("ZIP:", why), title))
  }
  want <- sub("^md5:", "", f$checksum)
  got <- unname(tools::md5sum(zip_path))
  if (!identical(got, want)) {
    return(bad("checksum_mismatch", "the ZIP's md5 differs from the record's", title, got))
  }
  out_dir <- tempfile("prereg_b_")
  on.exit(unlink(out_dir, recursive = TRUE), add = TRUE)
  got_files <- tryCatch(utils::unzip(zip_path, files = cfg$prereg_member, exdir = out_dir),
                        error = function(e) e, warning = function(w) w)
  if (inherits(got_files, "condition")) {
    return(bad("bad_reply", paste("ZIP read:", conditionMessage(got_files)), title, got))
  }
  if (length(got_files) != 1L) {
    return(bad("bad_reply", "the ZIP lacks the expected ephemeris file", title, got))
  }
  list(status = "ok", message = NA_character_, title = title, md5 = got,
       text = paste(readLines(got_files, warn = FALSE), collapse = "\n"))
}

# Signal B's pre-registered times: prereg_member_text() then parse_prereg_ephemeris_b(). Any failure is a status other
# than "ok" with the reason, never an error.
fetch_prereg_ephemeris_b <- function(cfg) {
  raw <- prereg_member_text(cfg)
  if (!identical(raw$status, "ok")) {
    return(prereg_b_failed(raw$status, raw$message))
  }
  parsed <- tryCatch(parse_prereg_ephemeris_b(raw$text), error = function(e) e)
  if (inherits(parsed, "error")) {
    return(prereg_b_failed("bad_reply", conditionMessage(parsed)))
  }
  c(list(status = "ok", message = NA_character_, title = raw$title, md5 = raw$md5), parsed)
}

# Signal B's pre-registered times from the kept copy of the ZIP: prereg_zip_member_text()'s result parsed by
# parse_prereg_ephemeris_b(). No request is made. A member that could not be read is a status with its reason.
prereg_b_from_text <- function(raw) {
  if (!identical(raw$status, "ok")) {
    return(prereg_b_failed(raw$status, raw$message))
  }
  parsed <- tryCatch(parse_prereg_ephemeris_b(raw$text), error = function(e) e)
  if (inherits(parsed, "error")) {
    return(prereg_b_failed("bad_reply", conditionMessage(parsed)))
  }
  c(list(status = "ok", message = NA_character_, title = NA_character_, md5 = NA_character_), parsed)
}
