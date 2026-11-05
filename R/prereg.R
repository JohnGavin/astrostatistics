# Cross-check of the positive control's claims against a machine-readable
# source (ISSUES.md #9). The Zenodo record "A Pre-registered TESS Sector 110
# Test of Two Transit-like Signals in TIC 4206066" (CC BY 4.0) holds, inside
# its ZIP, ephemeris_final.json: the period of signal A and the predicted
# transit times in the Sector 110 window. This file reads that JSON and
# compares it with controls/article_claims.csv. It does not replace the claims
# file: the number of tests has no machine-readable source in what was read, so
# that claim is DROPPED (see ISSUES.md #9, R/control.R). The radius is read from a second Zenodo record (the
# supporting data, fetch_prereg_radius()); the other years are checked by the
# pipeline itself on earlier sectors (R/other_years.R).
# The settings come in as arguments (cfg_prereg, cfg_prereg_radius), never CONFIG.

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

# ---- the radius claim (ISSUES.md #9) -------------------------------------------
# The supporting-data record of the article (Zenodo, three ZIPs and a README)
# holds r03_derived.json, which gives the planet radius with its error. Only
# that one JSON member is read: as data, extracted into its own empty directory
# under the gitignored data tree, never executed.

prereg_radius_failed <- function(status, message, zip_key = NA_character_,
                                 zip_bytes = NA_real_, md5 = NA_character_) {
  list(status = status, message = message, title = NA_character_, zip_key = zip_key,
       zip_bytes = zip_bytes, md5 = md5, radius_earth = NA_real_,
       radius_err_earth = NA_real_)
}

# Parse r03_derived.json (text). `key` names the entry that holds
# [radius, error] in Earth radii. Aborts if the entry is not that.
parse_prereg_radius <- function(text, key) {
  j <- jsonlite::fromJSON(text, simplifyVector = FALSE)
  v <- if (is.list(j)) j[[key]] else NULL
  is_num <- function(x) is.numeric(x) && length(x) == 1L && is.finite(x)
  if (!is.list(v) || length(v) != 2L || !all(vapply(v, is_num, logical(1)))) {
    cli::cli_abort(c("x" = "The radius JSON has no usable entry {.field {key}}.",
                     "i" = "Expected two numbers: the radius and its error, in Earth radii."))
  }
  list(radius_earth = v[[1]], radius_err_earth = v[[2]])
}

# Fetch the supporting-data record's metadata, check the size of the ZIP that
# holds the radius file BEFORE downloading it (over prereg_radius_max_zip_bytes:
# status "too_large", nothing downloaded), download it, check its md5 against
# the record's, and read one member. cfg: prereg_radius_record_url,
# prereg_radius_zip_key, prereg_radius_member, prereg_radius_json_key,
# prereg_radius_max_zip_bytes, data_dir, download_tries, download_timeout_s.
# Any failure is a status other than "ok" with the reason, never an error.
fetch_prereg_radius <- function(cfg) {
  member <- cfg$prereg_radius_member
  zk <- cfg$prereg_radius_zip_key
  if (grepl("(^|/)\\.\\.(/|$)", member) || startsWith(member, "/")) {
    cli::cli_abort(c("x" = "The member path {.val {member}} leaves the extraction directory."))
  }
  meta_path <- tempfile(fileext = ".json")
  on.exit(unlink(meta_path), add = TRUE)
  why <- download_to(cfg$prereg_radius_record_url, meta_path, cfg)
  if (!is.null(why)) {
    return(prereg_radius_failed("request_failed", paste("record metadata:", why)))
  }
  rec <- tryCatch(jsonlite::fromJSON(meta_path, simplifyVector = FALSE),
                  error = function(e) e)
  if (inherits(rec, "error")) {
    return(prereg_radius_failed("bad_reply",
                                paste("record metadata is not JSON:", conditionMessage(rec))))
  }
  keys <- vapply(rec$files, function(f) as.character(f$key), character(1))
  hit <- which(keys == zk)
  if (length(hit) != 1L) {
    return(prereg_radius_failed("bad_reply", "the record does not list the expected ZIP exactly once",
                                zip_key = zk))
  }
  f <- rec$files[[hit]]
  size <- if (is.numeric(f$size) && length(f$size) == 1L) as.numeric(f$size) else NA_real_
  if (!is.finite(size)) {
    return(prereg_radius_failed("bad_reply", "the record gives no size for the ZIP", zip_key = zk))
  }
  if (size > cfg$prereg_radius_max_zip_bytes) {
    return(prereg_radius_failed(
      "too_large",
      sprintf("the ZIP is %s bytes, over the limit of %s; not downloaded",
              format(size, scientific = FALSE), format(cfg$prereg_radius_max_zip_bytes, scientific = FALSE)),
      zip_key = zk, zip_bytes = size))
  }
  title <- as.character(rec$metadata$title)
  zip_path <- tempfile(fileext = ".zip")
  on.exit(unlink(zip_path), add = TRUE)
  why <- download_to(f$links$self, zip_path, cfg)
  if (!is.null(why)) {
    return(prereg_radius_failed("request_failed", paste("ZIP:", why), zip_key = zk, zip_bytes = size))
  }
  want <- sub("^md5:", "", f$checksum)
  got <- unname(tools::md5sum(zip_path))
  if (!identical(got, want)) {
    return(prereg_radius_failed("checksum_mismatch", "the ZIP's md5 differs from the record's",
                                zip_key = zk, zip_bytes = size, md5 = got))
  }
  dir.create(cfg$data_dir, showWarnings = FALSE, recursive = TRUE)
  out_dir <- tempfile("prereg_radius_", tmpdir = cfg$data_dir)
  dir.create(out_dir)
  on.exit(unlink(out_dir, recursive = TRUE), add = TRUE)
  got_files <- tryCatch(
    utils::unzip(zip_path, files = member, exdir = out_dir),
    error = function(e) e, warning = function(w) w
  )
  if (inherits(got_files, "condition")) {
    return(prereg_radius_failed("bad_reply", paste("ZIP read:", conditionMessage(got_files)),
                                zip_key = zk, zip_bytes = size, md5 = got))
  }
  if (length(got_files) != 1L) {
    return(prereg_radius_failed("bad_reply", "the ZIP lacks the expected radius file",
                                zip_key = zk, zip_bytes = size, md5 = got))
  }
  parsed <- tryCatch(
    parse_prereg_radius(paste(readLines(got_files, warn = FALSE), collapse = "\n"),
                        cfg$prereg_radius_json_key),
    error = function(e) e
  )
  if (inherits(parsed, "error")) {
    return(prereg_radius_failed("bad_reply", conditionMessage(parsed),
                                zip_key = zk, zip_bytes = size, md5 = got))
  }
  c(list(status = "ok", message = NA_character_, title = title, zip_key = zk,
         zip_bytes = size, md5 = got), parsed)
}

# Number of decimals a claim was written with ("3.18" -> 2).
claim_decimals <- function(x) {
  s <- format(x, scientific = FALSE, trim = TRUE, digits = 15)
  if (!grepl(".", s, fixed = TRUE)) 0L else nchar(sub("^[^.]*\\.", "", s))
}

# The radius claim against the supporting-data record: AGREES when the claim
# equals the source's radius to the claim's own rounding (half its last
# digit), DISAGREES otherwise, INDETERMINATE (with the reason) when the source
# could not be read, NOT CHECKED when it was not asked for or the claim is empty.
radius_claim_row <- function(cl, radius_src, no_source) {
  mk <- function(source, verdict, reason) {
    tibble::tibble(tic_id = cl$tic_id, check = "radius (Earth radii)",
                   claimed = format(cl$claimed_radius_earth), source = source,
                   verdict = verdict, reason = reason)
  }
  if (is.null(radius_src)) {
    return(mk(NA_character_, "NOT CHECKED", no_source))
  }
  if (!is.finite(cl$claimed_radius_earth)) {
    return(mk(NA_character_, "NOT CHECKED", "the claims file has no radius"))
  }
  if (!identical(radius_src$status, "ok")) {
    return(mk(NA_character_, "INDETERMINATE",
              paste0(radius_src$status, ": ", radius_src$message)))
  }
  half <- 0.5 * 10^(-claim_decimals(cl$claimed_radius_earth))
  diff <- abs(cl$claimed_radius_earth - radius_src$radius_earth)
  mk(sprintf("%s +/- %s", format(signif(radius_src$radius_earth, 5)),
             format(signif(radius_src$radius_err_earth, 2))),
     if (diff <= half) "AGREES" else "DISAGREES",
     sprintf("|claim - source| = %s, limit %s (half the claim's last digit); source: %s, %s",
             format(signif(diff, 3)), format(half), radius_src$zip_key,
             radius_src$title))
}

# Compare the claims with the source, one row per checked claim:
# tic_in_title (the record names the star), period (the claimed period equals
# the source's to the claim's own rounding), window (every predicted transit
# date falls inside the claimed prediction window). Verdict AGREES, DISAGREES
# or INDETERMINATE (with the reason). The claims not covered by the source are
# listed as NOT CHECKED so nothing looks verified that was not; the number of
# tests is DROPPED (R/control.R N_TESTS_REASON), whatever the source did.
# radius_src: fetch_prereg_radius()'s result (NULL = not read: NOT CHECKED).
# years_src: other_years_table()'s result (NULL = not searched: NOT CHECKED).
# years_scaled_src: the same table for the post hoc variant (segment minimum
# scaled to the cadence); NULL adds no row.
claims_vs_source <- function(claims, src, radius_src = NULL, years_src = NULL,
                             years_scaled_src = NULL) {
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
    not_checked <- function(check, claimed, reason) {
      tibble::tibble(tic_id = cl$tic_id, check = check, claimed = claimed,
                     source = NA_character_, verdict = "NOT CHECKED", reason = reason)
    }
    no_source <- "no machine-readable source for this value was read (ISSUES.md #9)"
    dplyr::bind_rows(
      checks,
      radius_claim_row(cl, radius_src, no_source),
      tibble::tibble(tic_id = cl$tic_id, check = "number of tests", claimed = format(cl$n_tests),
                     source = NA_character_, verdict = N_TESTS_VERDICT, reason = N_TESTS_REASON),
      if (is.null(years_src)) {
        not_checked("other years", cl$other_years,
                    "the earlier sectors were not searched (R/other_years.R)")
      } else {
        other_years_claim_row(cl, years_src)
      },
      if (!is.null(years_scaled_src)) {
        other_years_claim_row(cl, years_scaled_src, check = OTHER_YEARS_VARIANT_CHECK)
      }
    )
  }
  dplyr::bind_rows(lapply(seq_len(nrow(claims)), function(i) one(claims[i, ])))
}
