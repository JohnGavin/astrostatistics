# The claim "the same dips appear in earlier years" (ISSUES.md #9, plans/0011,
# its amendment of 2026-11-02, written before the run).
#
# The claims file keeps the years as text ("2018;2020"). This file turns each
# year into the sectors that observed the star in it (a MAST query, the start
# date of each observation read from the reply), fetches the QLP light curve of
# each such sector with the pipeline's own fetch (only the sector changed),
# searches it with the pipeline's own search, and judges it with the
# control's own rule (control_verdict()). Nothing is tuned for these sectors.
#
# A failed request is a status with its reason, never "no such sector". The
# settings come in as arguments (cfg_other_years, cfg_fetch, cfg_search,
# cfg_control), never CONFIG.

# The name of the claims_check row for the post hoc variant (not the rule).
OTHER_YEARS_VARIANT_CHECK <- "other years (post hoc variant: segment minimum scaled to cadence)"

OTHER_YEARS_COLUMNS <- c("tic_id", "sector", "provenance", "exptime_s", "t_min_mjd", "year")

# The MAST catalogue request: every time-series product of one target.
mast_sectors_request_json <- function(tic_id) {
  as.character(jsonlite::toJSON(list(
    service = "Mast.Caom.Filtered", format = "json",
    params = list(
      columns = "obs_collection,provenance_name,target_name,sequence_number,dataproduct_type,t_min,t_exptime",
      filters = list(
        list(paramName = "target_name", values = list(sprintf("%.0f", tic_id))),
        list(paramName = "dataproduct_type", values = list("timeseries"))
      )
    )
  ), auto_unbox = TRUE))
}

# Calendar year of a Modified Julian Date (MJD 40587 is 1970-01-01).
mjd_year <- function(mjd) {
  as.integer(format(as.Date(floor(mjd) - 40587, origin = "1970-01-01"), "%Y"))
}

empty_sectors <- function() {
  tibble::tibble(tic_id = numeric(), sector = integer(), provenance = character(),
                 exptime_s = numeric(), t_min_mjd = numeric(), year = integer())
}

# Parse the MAST reply into one row per (sector, product). Returns
# list(status, message, sectors); a reply that is not the expected JSON is
# "bad_reply" with the reason.
parse_mast_sectors <- function(text, tic_id) {
  bad <- function(msg) list(status = "bad_reply", message = msg, sectors = empty_sectors())
  j <- tryCatch(jsonlite::fromJSON(text, simplifyVector = FALSE), error = function(e) e)
  if (inherits(j, "error") || !is.list(j) || is.null(j$status)) {
    return(bad(if (inherits(j, "error")) substr(conditionMessage(j), 1, 200) else "no status field"))
  }
  if (!identical(j$status, "COMPLETE")) {
    return(bad(paste("status", j$status)))
  }
  num <- function(x) if (is.null(x) || !is.numeric(x)) NA_real_ else as.numeric(x)
  rows <- lapply(j$data, function(r) {
    tibble::tibble(
      tic_id = tic_id, sector = as.integer(num(r$sequence_number)),
      provenance = if (is.null(r$provenance_name)) NA_character_ else as.character(r$provenance_name),
      exptime_s = num(r$t_exptime), t_min_mjd = num(r$t_min),
      year = if (is.finite(num(r$t_min))) mjd_year(num(r$t_min)) else NA_integer_
    )
  })
  sectors <- if (length(rows) == 0) empty_sectors() else dplyr::bind_rows(rows)
  list(status = "ok", message = NA_character_, sectors = sectors[order(sectors$sector, sectors$provenance), ])
}

# Ask MAST which sectors observed one star, and with which products. cfg:
# tic_api_url (the MAST API address), download_tries, download_timeout_s.
fetch_mast_sectors <- function(tic_id, cfg) {
  msg <- NA_character_
  for (i in seq_len(cfg$download_tries)) {
    h <- curl::new_handle(timeout = cfg$download_timeout_s)
    curl::handle_setopt(h, postfields = paste0("request=", curl::curl_escape(mast_sectors_request_json(tic_id))))
    res <- tryCatch(curl::curl_fetch_memory(cfg$tic_api_url, handle = h), error = function(e) e)
    if (inherits(res, "error")) {
      msg <- conditionMessage(res)
    } else if (res$status_code == 200L) {
      txt <- tryCatch(rawToChar(res$content), error = function(e) e)
      if (inherits(txt, "error")) {
        return(list(status = "bad_reply", message = paste("reply is not text:", conditionMessage(txt)),
                    sectors = empty_sectors()))
      }
      return(parse_mast_sectors(txt, tic_id))
    } else {
      msg <- paste("HTTP", res$status_code)
    }
    Sys.sleep(i)
  }
  list(status = "request_failed", message = msg, sectors = empty_sectors())
}

# fetch_mast_sectors() for each star named in the claims, combined: the status
# is "ok" only if every query was; otherwise the first failure's status and
# reason (a partial answer must not read as "no sectors").
fetch_mast_sectors_claims <- function(claims, cfg) {
  res <- lapply(unique(claims$tic_id), fetch_mast_sectors, cfg = cfg)
  bad <- Filter(function(r) !identical(r$status, "ok"), res)
  list(status = if (length(bad) == 0) "ok" else bad[[1]]$status,
       message = if (length(bad) == 0) NA_character_ else bad[[1]]$message,
       sectors = if (length(res) == 0) empty_sectors() else dplyr::bind_rows(lapply(res, `[[`, "sectors")))
}

# The years in the claim text ("2018;2020" -> 2018, 2020). Anything that is not
# a four-digit year is ignored; none found gives integer(0).
parse_claim_years <- function(text) {
  if (length(text) != 1L || is.na(text)) {
    return(integer())
  }
  y <- regmatches(text, gregexpr("(?<![0-9])(19|20)[0-9]{2}(?![0-9])", text, perl = TRUE))[[1]]
  sort(unique(as.integer(y)))
}

# The sectors to search: for each claim and each claimed year, the sectors of
# that year with the product `provenance` (QLP), other than the sector the
# pipeline already searched (claim$sector). `query` is fetch_mast_sectors()'s
# result for the claims' stars: list(status, message, sectors). Returns a
# tibble tic_id, sector, year, exptime_s, and ref_exptime_s (the cadence of the
# searched sector's own light curve, NA if MAST does not list it); empty when
# the query failed.
other_years_plan <- function(claims, query, provenance) {
  empty <- tibble::tibble(tic_id = numeric(), sector = integer(), year = integer(),
                          exptime_s = numeric(), ref_exptime_s = numeric())
  if (!identical(query$status, "ok") || nrow(query$sectors) == 0) {
    return(empty)
  }
  out <- lapply(seq_len(nrow(claims)), function(i) {
    cl <- claims[i, ]
    yrs <- parse_claim_years(cl$other_years)
    s <- query$sectors
    s <- s[s$tic_id == cl$tic_id & !is.na(s$provenance) & s$provenance == provenance &
             !is.na(s$year) & s$year %in% yrs & s$sector != cl$sector, , drop = FALSE]
    s <- s[!duplicated(s$sector), c("tic_id", "sector", "year", "exptime_s"), drop = FALSE]
    ref <- query$sectors$exptime_s[query$sectors$tic_id == cl$tic_id & !is.na(query$sectors$provenance) &
                                     query$sectors$provenance == provenance &
                                     query$sectors$sector == cl$sector]
    s$ref_exptime_s <- if (length(ref) > 0) ref[1] else NA_real_
    s[order(s$sector), , drop = FALSE]
  })
  dplyr::bind_rows(c(list(empty), out))
}

# ---- older QLP files ----------------------------------------------------------------------
# QLP names its detrended flux DET_FLUX (error DET_FLUX_ERR) in the sector-98
# files and KSPSAP_FLUX (error KSPSAP_FLUX_ERR) in older sectors (6 and 32 were
# read: both columns are normalised to a median of 1 and are far less noisy
# than SAP_FLUX). read_qlp_fits() in R/fetch.R knows only the first pair, and it
# is not edited here because every fetch target depends on it: changing it
# would mark the 1,000-star sample outdated. read_qlp_fits_any() is the same
# reader with the flux columns picked from the pair present; when the sample is
# next rebuilt for another reason, read_qlp_fits() should become a call to it.
QLP_FLUX_COLUMNS <- list(c("DET_FLUX", "DET_FLUX_ERR"), c("KSPSAP_FLUX", "KSPSAP_FLUX_ERR"))

read_qlp_fits_any <- function(path, orbit_gap_days) {
  z <- FITSio::readFITS(path, hdu = 1)
  pair <- Find(function(p) all(p %in% z$colNames), QLP_FLUX_COLUMNS)
  need <- c("TIME", "CADENCENO", "QUALITY")
  absent <- setdiff(need, z$colNames)
  if (is.null(pair) || length(absent) > 0) {
    cli::cli_abort(c("x" = "FITS table lacks the expected columns.",
                     "i" = "Needs {need} and one of the flux pairs {.val {vapply(QLP_FLUX_COLUMNS, paste, character(1), collapse = ' + ')}}."))
  }
  col <- function(nm) as.numeric(z$col[[match(nm, z$colNames)]])
  has_orbit <- "ORBITID" %in% z$colNames
  data <- tibble::tibble(
    time = col("TIME"),
    cadenceno = col("CADENCENO"),
    flux = col(pair[1]),
    flux_err = col(pair[2]),
    quality = col("QUALITY"),
    orbit = if (has_orbit) as.integer(col("ORBITID")) else NA_integer_
  )
  if (!has_orbit) {
    data$orbit <- derive_orbit(data$time, orbit_gap_days)
  }
  con <- file(path, "rb")
  on.exit(close(con), add = TRUE)
  cards <- parse_fits_cards(FITSio::readFITSheader(con))
  list(data = data, stellar = header_stellar(cards),
       orbit_source = if (has_orbit) "ORBITID" else "time_gap", flux_column = pair[1])
}

# The search settings with the segment minimum rescaled to the sector's cadence.
# seg_min_points counts cadences and means one day at the searched sector's
# cadence ("720 = 1 day at 200 s" in config.R); at a longer cadence the same
# count is many days and drops every orbit segment. Scaled by ref/own, rounded
# up; unchanged when either cadence is unknown. The ONLY change to the settings.
scale_search_cfg <- function(cfg, exptime_s, ref_exptime_s) {
  if (!is.finite(exptime_s) || !is.finite(ref_exptime_s) || exptime_s <= 0 || ref_exptime_s <= 0) {
    return(cfg)
  }
  cfg$seg_min_points <- as.integer(ceiling(cfg$seg_min_points * ref_exptime_s / exptime_s))
  cfg
}

# search_one() on one fetched sector with the segment minimum rescaled (the
# post hoc variant of plans/0011's amendment).
search_sector_scaled <- function(item, exptime_s, ref_exptime_s, cfg) {
  search_one(item, scale_search_cfg(cfg, exptime_s, ref_exptime_s))
}

# One sector of one star through the pipeline's fetch steps (download with
# retries, reduce to QUALITY == 0 and finite rows): the fetch settings with
# only the sector replaced. It is fetch_reduce_star() of R/fetch.R with
# read_qlp_fits_any() as the reader (see above); the manifest gains the sector
# and the flux column used. Returns the same list as fetch_reduce_star().
fetch_reduce_sector <- function(tic_id, sector, cfg, tmp_dir = tempdir()) {
  sector <- as.integer(sector)
  t0 <- proc.time()[["elapsed"]]
  elapsed <- function() proc.time()[["elapsed"]] - t0
  dest <- tempfile(pattern = sprintf("tic%.0f_s%d_", tic_id, sector), tmpdir = tmp_dir, fileext = ".fits")
  on.exit(unlink(dest), add = TRUE)
  tag <- function(res, flux_column = NA_character_) {
    res$manifest$sector <- sector
    res$manifest$flux_column <- flux_column
    res
  }
  dl <- download_with_retry(tic_to_url(tic_id, sector, cfg$mast_base), dest,
                            cfg$download_tries, cfg$download_timeout_s)
  dl_seconds <- elapsed()
  if (!dl$ok) {
    return(tag(list(
      manifest = manifest_row(tic_id, "download_failed", seconds = dl_seconds,
                              download_seconds = dl_seconds, message = dl$message),
      cadences = NULL, quality_bits = NULL, quality_cadences = NULL
    )))
  }
  parsed <- tryCatch(read_qlp_fits_any(dest, cfg$orbit_gap_days), error = function(e) e)
  if (inherits(parsed, "error")) {
    return(tag(list(
      manifest = manifest_row(tic_id, "parse_failed", bytes = dl$bytes, seconds = elapsed(),
                              download_seconds = dl_seconds, reduce_seconds = elapsed() - dl_seconds,
                              message = conditionMessage(parsed)),
      cadences = NULL, quality_bits = NULL, quality_cadences = NULL
    )))
  }
  d <- parsed$data
  bits <- quality_accounting(tic_id, d$quality, d$orbit, d$time, d$flux, d$flux_err, parsed$orbit_source)
  flags <- tibble::tibble(
    tic_id = rep(tic_id, nrow(d)), cadenceno = as.integer(d$cadenceno),
    orbit = d$orbit, time = d$time, quality = d$quality,
    finite = rows_finite(d$time, d$flux, d$flux_err)
  )
  kept <- reduce_cadences(d)
  kept <- data.frame(tic_id = rep(tic_id, nrow(kept)), time = kept$time,
                     flux = kept$flux, flux_err = kept$flux_err,
                     quality = as.integer(kept$quality))
  total <- elapsed()
  tag(list(
    manifest = manifest_row(tic_id, "ok", bytes = dl$bytes, rows_total = nrow(d),
                            rows_kept = nrow(kept), seconds = total, download_seconds = dl_seconds,
                            reduce_seconds = total - dl_seconds, stellar = parsed$stellar),
    cadences = tibble::as_tibble(kept), quality_bits = bits, quality_cadences = flags
  ), parsed$flux_column)
}

# One row per searched (or not searched) sector: the control's verdict rule on
# its top signals, and the numbers the plan reports. `plan` has tic_id, sector,
# year, exptime_s; `fetched` and `searched` are in plan order (search_one()
# results); `cutoff` is the sample's noise cutoff, shown for orientation only.
other_years_sector_rows <- function(plan, claims, fetched, searched, cutoff, cfg) {
  if (nrow(plan) == 0) {
    return(NULL)
  }
  dplyr::bind_rows(lapply(seq_len(nrow(plan)), function(i) {
    cl <- claims[claims$tic_id == plan$tic_id[i], , drop = FALSE]
    sr <- searched[[i]]
    sigs <- sr$signals
    status <- sr$summary$search_status
    v <- control_verdict(sigs, status, cl$claimed_period_days, cfg$inj_tolerance, cfg$control_alias_factors)
    rep_rank <- if (!is.na(v$matched_rank)) v$matched_rank else if (!is.null(sigs) && nrow(sigs) > 0) min(sigs$rank) else NA_integer_
    s <- if (is.na(rep_rank)) NULL else sigs[sigs$rank == rep_rank, , drop = FALSE]
    g <- function(col) if (is.null(s)) NA_real_ else s[[col]][1]
    ev <- sr$events
    ev <- if (is.null(ev)) NULL else ev[ev$rank == rep_rank, , drop = FALSE]
    tibble::tibble(
      tic_id = plan$tic_id[i], year = plan$year[i], sector = plan$sector[i],
      product = "QLP", exptime_s = plan$exptime_s[i],
      fetch_status = fetched[[i]]$manifest$status, search_status = status,
      rows_kept = fetched[[i]]$manifest$rows_kept, n_binned = sr$summary$n_binned,
      claimed_period_days = cl$claimed_period_days,
      verdict = v$verdict, verdict_reason = v$reason, matched_rank = v$matched_rank,
      match_factor = v$match_factor, period_rel_error = v$period_rel_error,
      reported_rank = as.integer(rep_rank), period = g("period"), depth = g("depth"),
      depth_err = g("depth_err"), snr = g("snr"),
      best_snr = if (is.null(sigs) || nrow(sigs) == 0) NA_real_ else max(sigs$snr),
      flipped_best_snr = sr$summary$flipped_best_snr, noise_ppm = sr$summary$noise_ppm,
      cutoff_snr = cutoff, above_cutoff = is.finite(g("snr")) & g("snr") > cutoff,
      n_events_predicted = if (is.null(ev)) 0L else nrow(ev),
      n_events_with_data = if (is.null(ev)) 0L else sum(ev$n_in > 0)
    )
  }))
}

# The table the claim check reads: one row per searched sector (above) plus one
# row per claimed year that has no searched sector, with the reason (the MAST
# query failed, or MAST lists no QLP light curve for the star in that year).
# query: fetch_mast_sectors()'s result; threshold: the sample's noise table,
# read only for the cutoff value (as build_control_tables() does).
other_years_table <- function(plan, claims, fetched, searched, query, threshold, cfg, provenance) {
  cutoff <- threshold$value[threshold$metric == cfg$control_cutoff_metric]
  if (length(cutoff) != 1L || !is.finite(cutoff)) {
    cli::cli_abort("The threshold table has no finite {.val {cfg$control_cutoff_metric}}.")
  }
  sector_rows <- other_years_sector_rows(plan, claims, fetched, searched, cutoff, cfg)
  gaps <- dplyr::bind_rows(lapply(seq_len(nrow(claims)), function(i) {
    cl <- claims[i, ]
    yrs <- parse_claim_years(cl$other_years)
    have <- if (is.null(sector_rows)) integer() else sector_rows$year[sector_rows$tic_id == cl$tic_id]
    miss <- setdiff(yrs, have)
    if (length(miss) == 0) {
      return(NULL)
    }
    why <- vapply(miss, function(y) {
      if (!identical(query$status, "ok")) {
        sprintf("the MAST sector query failed (%s: %s)", query$status, query$message)
      } else {
        others <- query$sectors[query$sectors$tic_id == cl$tic_id & !is.na(query$sectors$year) &
                                  query$sectors$year == y, , drop = FALSE]
        sprintf("MAST lists no %s light curve of the star in %d%s", provenance, y,
                if (nrow(others) == 0) "" else sprintf(" (other products: %s)",
                  paste(unique(sprintf("%s sector %d", others$provenance, others$sector)), collapse = ", ")))
      }
    }, character(1))
    tibble::tibble(tic_id = cl$tic_id, year = miss, sector = NA_integer_, product = provenance,
                   exptime_s = NA_real_, fetch_status = NA_character_, search_status = NA_character_,
                   verdict = "INDETERMINATE", verdict_reason = why)
  }))
  dplyr::bind_rows(sector_rows, gaps)
}

# The claim `other_years` for one claim, from the table above. Per claimed year:
# AGREES if some searched sector of that year is RECOVERED, DISAGREES if it has
# searched sectors and none is, INDETERMINATE otherwise. The claim: DISAGREES if
# any year does, else INDETERMINATE if any year is, else AGREES. Returns a
# one-row tibble in claims_vs_source()'s format; `check` names the row.
other_years_claim_row <- function(cl, tbl, check = "other years") {
  yrs <- parse_claim_years(cl$other_years)
  mk <- function(source, verdict, reason) {
    tibble::tibble(tic_id = cl$tic_id, check = check, claimed = cl$other_years,
                   source = source, verdict = verdict, reason = reason)
  }
  if (length(yrs) == 0) {
    return(mk(NA_character_, "NOT CHECKED", "the claim names no year"))
  }
  t <- tbl[tbl$tic_id == cl$tic_id, , drop = FALSE]
  per_year <- lapply(yrs, function(y) {
    r <- t[!is.na(t$year) & t$year == y, , drop = FALSE]
    searched <- r[!is.na(r$sector) & r$verdict != "INDETERMINATE", , drop = FALSE]
    desc <- if (nrow(r) == 0) "no row" else paste(
      ifelse(is.na(r$sector), "no sector", sprintf("sector %d", r$sector)), r$verdict, sep = " ", collapse = ", ")
    v <- if (any(searched$verdict == "RECOVERED")) "AGREES" else if (nrow(searched) > 0) "DISAGREES" else "INDETERMINATE"
    list(year = y, verdict = v, text = sprintf("%d: %s", y, desc))
  })
  vs <- vapply(per_year, `[[`, character(1), "verdict")
  overall <- if (any(vs == "DISAGREES")) "DISAGREES" else if (any(vs == "INDETERMINATE")) "INDETERMINATE" else "AGREES"
  why <- vapply(per_year, function(p) {
    r <- t[!is.na(t$year) & t$year == p$year & t$verdict == "INDETERMINATE", , drop = FALSE]
    if (p$verdict == "INDETERMINATE" && nrow(r) > 0) paste0(p$year, ": ", r$verdict_reason[1]) else NA_character_
  }, character(1))
  reason <- paste(c(sprintf("per year: %s", paste(sprintf("%d %s", yrs, vs), collapse = ", ")),
                    if (any(!is.na(why))) paste(why[!is.na(why)], collapse = "; "),
                    "rule: plans/0011-positive-control.md, amendment of 2026-11-02"), collapse = "; ")
  mk(paste(vapply(per_year, `[[`, character(1), "text"), collapse = "; "), overall, reason)
}

# Run-log rows of the other-years stage (names as control_run_log_rows()).
other_years_run_log_rows <- function(stage, run, n_workers, query_seconds, manifest, summary,
                                     parquet, wall_seconds, git_sha, timestamp_utc,
                                     summary_scaled = NULL) {
  mk <- function(step, n, secs, bin = NA_real_, bout = NA_real_) {
    run_log_row(stage, run, step, n, n_workers, secs, bin, bout, timestamp_utc, git_sha)
  }
  ssum <- function(x) if (length(x) == 0 || all(is.na(x))) NA_real_ else sum(x, na.rm = TRUE)
  ok <- summary[summary$search_status == "ok", , drop = FALSE]
  sizes <- vapply(parquet, function(p) as.numeric(file.size(p)), numeric(1))
  rows <- list(
    mk("other_years:mast_query", 1L, query_seconds),
    mk("other_years:download", nrow(manifest), ssum(manifest$download_seconds), bin = ssum(manifest$bytes)),
    mk("other_years:reduce", sum(manifest$status == "ok"), ssum(manifest$reduce_seconds)),
    mk("other_years:bin", nrow(ok), ssum(ok$bin_seconds)),
    mk("other_years:bls_real", nrow(ok), ssum(ok$bls_seconds)),
    mk("other_years:bls_flipped", nrow(ok), ssum(ok$flipped_seconds))
  )
  if (!is.null(summary_scaled)) {
    oks <- summary_scaled[summary_scaled$search_status == "ok", , drop = FALSE]
    rows <- c(rows, list(
      mk("other_years_scaled:bin", nrow(oks), ssum(oks$bin_seconds)),
      mk("other_years_scaled:bls_real", nrow(oks), ssum(oks$bls_seconds)),
      mk("other_years_scaled:bls_flipped", nrow(oks), ssum(oks$flipped_seconds))
    ))
  }
  for (i in seq_along(parquet)) {
    rows[[length(rows) + 1L]] <- mk(paste0("parquet:", basename(parquet[[i]])), 1L, NA_real_, bout = sizes[[i]])
  }
  rows[[length(rows) + 1L]] <- mk("total_wall", nrow(manifest), wall_seconds)
  dplyr::bind_rows(rows)
}
