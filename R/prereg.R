# Cross-check of the positive control's claims against a machine-readable
# source (ISSUES.md #9). The Zenodo record "A Pre-registered TESS Sector 110
# Test of Two Transit-like Signals in TIC 4206066" (CC BY 4.0) holds, inside
# its ZIP, ephemeris_final.json: the period of signal A and the predicted
# transit times in the Sector 110 window. This file reads that JSON and
# compares it with controls/article_claims.csv. It does not replace the claims
# file: the radius, the number of tests and the other years have no
# machine-readable source in what was read (see ISSUES.md #9).
# The settings come in as arguments (cfg_prereg), never CONFIG.

# A row of the fetch result when nothing could be read: the reason is kept so
# the comparison says INDETERMINATE and why, never a silent pass.
prereg_failed <- function(status, message) {
  list(status = status, message = message, title = NA_character_,
       md5 = NA_character_, period_a = NA_real_, t0_a = NA_real_,
       epochs_a = tibble::tibble(epoch = integer(), tc_btjd = numeric(),
                                 tc_utc_calendar = character()))
}

# Parse ephemeris_final.json (text). Returns the period and epochs of signal A,
# or aborts if the structure is not the expected one.
parse_prereg_ephemeris <- function(text) {
  j <- jsonlite::fromJSON(text, simplifyVector = FALSE)
  a <- j$A
  need <- c("P", "T0", "epochs")
  if (!is.list(a) || !all(need %in% names(a)) || length(a$epochs) == 0) {
    cli::cli_abort(c("x" = "The ephemeris JSON has no usable signal A.",
                     "i" = "Expected fields {.field {need}} under {.field A}."))
  }
  ep <- a$epochs
  list(
    period_a = as.numeric(a$P), t0_a = as.numeric(a$T0),
    epochs_a = tibble::tibble(
      epoch = vapply(ep, function(e) as.integer(e$epoch), integer(1)),
      tc_btjd = vapply(ep, function(e) as.numeric(e$tc_btjd), numeric(1)),
      tc_utc_calendar = vapply(ep, function(e) as.character(e$tc_utc_calendar),
                               character(1))
    )
  )
}

# One GET to a file. Returns NULL on success, the reason otherwise.
download_to <- function(url, path, cfg) {
  msg <- NA_character_
  for (i in seq_len(cfg$download_tries)) {
    h <- curl::new_handle(timeout = cfg$download_timeout_s, followlocation = TRUE)
    res <- tryCatch(curl::curl_fetch_disk(url, path, handle = h), error = function(e) e)
    if (inherits(res, "error")) {
      msg <- conditionMessage(res)
    } else if (res$status_code == 200L ||
               (startsWith(url, "file://") && res$status_code == 0L)) {
      # a file:// address (used by the tests) reports status 0
      return(NULL)
    } else {
      msg <- paste("HTTP", res$status_code)
    }
    Sys.sleep(i)
  }
  msg
}

# Fetch the record's metadata, then its ZIP (checked against the record's own
# md5), and read one member. cfg: prereg_record_url (a Zenodo records API
# address), prereg_file_key (the ZIP's name in the record), prereg_member (the
# JSON inside it), download_tries, download_timeout_s. Any failure is a
# status other than "ok" with the reason, never an error.
fetch_prereg_ephemeris <- function(cfg) {
  meta_path <- tempfile(fileext = ".json")
  on.exit(unlink(meta_path), add = TRUE)
  why <- download_to(cfg$prereg_record_url, meta_path, cfg)
  if (!is.null(why)) {
    return(prereg_failed("request_failed", paste("record metadata:", why)))
  }
  rec <- tryCatch(jsonlite::fromJSON(meta_path, simplifyVector = FALSE),
                  error = function(e) e)
  if (inherits(rec, "error")) {
    return(prereg_failed("bad_reply", paste("record metadata is not JSON:", conditionMessage(rec))))
  }
  keys <- vapply(rec$files, function(f) as.character(f$key), character(1))
  hit <- which(keys == cfg$prereg_file_key)
  if (length(hit) != 1L) {
    return(prereg_failed("bad_reply", "the record does not list the expected ZIP exactly once"))
  }
  f <- rec$files[[hit]]
  title <- as.character(rec$metadata$title)
  zip_path <- tempfile(fileext = ".zip")
  on.exit(unlink(zip_path), add = TRUE)
  why <- download_to(f$links$self, zip_path, cfg)
  if (!is.null(why)) {
    return(prereg_failed("request_failed", paste("ZIP:", why)))
  }
  want <- sub("^md5:", "", f$checksum)
  got <- unname(tools::md5sum(zip_path))
  if (!identical(got, want)) {
    return(prereg_failed("checksum_mismatch", "the ZIP's md5 differs from the record's"))
  }
  out_dir <- tempfile("prereg_")
  on.exit(unlink(out_dir, recursive = TRUE), add = TRUE)
  got_files <- tryCatch(
    utils::unzip(zip_path, files = cfg$prereg_member, exdir = out_dir),
    error = function(e) e, warning = function(w) w
  )
  if (inherits(got_files, "condition")) {
    return(prereg_failed("bad_reply", paste("ZIP read:", conditionMessage(got_files))))
  }
  if (length(got_files) != 1L) {
    return(prereg_failed("bad_reply", "the ZIP lacks the expected ephemeris file"))
  }
  parsed <- tryCatch(parse_prereg_ephemeris(paste(readLines(got_files, warn = FALSE),
                                                  collapse = "\n")),
                     error = function(e) e)
  if (inherits(parsed, "error")) {
    return(prereg_failed("bad_reply", conditionMessage(parsed)))
  }
  c(list(status = "ok", message = NA_character_, title = title, md5 = got), parsed)
}

# Number of decimals a claim was written with ("3.18" -> 2).
claim_decimals <- function(x) {
  s <- format(x, scientific = FALSE, trim = TRUE, digits = 15)
  if (!grepl(".", s, fixed = TRUE)) 0L else nchar(sub("^[^.]*\\.", "", s))
}

# Compare the claims with the source, one row per checked claim:
# tic_in_title (the record names the star), period (the claimed period equals
# the source's to the claim's own rounding), window (every predicted transit
# date falls inside the claimed prediction window). Verdict AGREES, DISAGREES
# or INDETERMINATE (with the reason). The claims not covered by the source are
# listed as NOT CHECKED so nothing looks verified that was not.
claims_vs_source <- function(claims, src) {
  one <- function(cl) {
    tic <- sprintf("%.0f", cl$tic_id)
    if (!identical(src$status, "ok")) {
      why <- paste0(src$status, ": ", src$message)
      mk <- function(check, claimed) {
        tibble::tibble(tic_id = cl$tic_id, check = check, claimed = claimed,
                       source = NA_character_, verdict = "INDETERMINATE", reason = why)
      }
      checks <- dplyr::bind_rows(
        mk("record names the star", tic),
        mk("period", format(cl$claimed_period_days)),
        mk("predicted dates inside the window",
           paste(cl$prediction_start, "to", cl$prediction_end))
      )
    } else {
      dec <- claim_decimals(cl$claimed_period_days)
      half <- 0.5 * 10^(-dec)
      diff <- abs(cl$claimed_period_days - src$period_a)
      dates <- as.Date(substr(src$epochs_a$tc_utc_calendar, 1, 10))
      inside <- !is.na(dates) & dates >= cl$prediction_start & dates <= cl$prediction_end
      checks <- tibble::tibble(
        tic_id = cl$tic_id,
        check = c("record names the star", "period", "predicted dates inside the window"),
        claimed = c(tic, format(cl$claimed_period_days),
                    paste(cl$prediction_start, "to", cl$prediction_end)),
        source = c(src$title, format(signif(src$period_a, 8)),
                   paste(format(min(dates)), "to", format(max(dates)))),
        verdict = c(
          if (grepl(tic, src$title, fixed = TRUE)) "AGREES" else "DISAGREES",
          if (diff <= half) "AGREES" else "DISAGREES",
          if (all(inside)) "AGREES" else "DISAGREES"
        ),
        reason = c(
          "the record title contains the TIC id",
          sprintf("|claim - source| = %s, limit %s (half the claim's last digit)",
                  format(signif(diff, 3)), format(half)),
          sprintf("%d of %d predicted dates inside the window", sum(inside), length(inside))
        )
      )
    }
    manual <- tibble::tibble(
      tic_id = cl$tic_id,
      check = c("radius (Earth radii)", "number of tests", "other years"),
      claimed = c(format(cl$claimed_radius_earth), format(cl$n_tests), cl$other_years),
      source = NA_character_, verdict = "NOT CHECKED",
      reason = "no machine-readable source for this value was read (ISSUES.md #9)"
    )
    dplyr::bind_rows(checks, manual)
  }
  dplyr::bind_rows(lapply(seq_len(nrow(claims)), function(i) one(claims[i, ])))
}
