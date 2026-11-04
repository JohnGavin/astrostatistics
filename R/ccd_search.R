# Search of the whole detector (plans/0021-ccd-search.md, ISSUES #7). The light curves are
# the HOSTED shards of plans/0020 (cadences/shard-NNNNN.parquet), read one shard at a time;
# the search is search_one() of R/search.R, unchanged. One shard = one targets branch,
# which returns one small row per usable star and one row for the shard. No function here
# reads CONFIG: settings arrive as arguments. The only network access is through the
# `get_fn` the caller supplies (ccd_search_get() in the pipeline, a copy of a local file
# in tests).

CCD_SEARCH_SHARD_COLUMNS <- c("shard", "tic_min", "tic_max", "n_stars", "n_usable", "n_rows",
                              "bytes_cadences", "sha256_cadences")
CCD_SEARCH_CADENCE_COLUMNS <- c("tic_id", "time", "flux", "flux_err")
CCD_SEARCH_INDEX_COLUMNS <- c("tic_id", "shard", "cad_rows")

# ---- reading the hosted files -------------------------------------------------------

# Where the shards are read from: a local folder when `base` is set (tests), else the
# hosted prefix.
ccd_search_base <- function(cfg_source) {
  if (!is.null(cfg_source$base)) {
    return(cfg_source$base)
  }
  paste0("hf://datasets/", cfg_source$hf_repo, "/", cfg_source$hf_source_prefix)
}

# One GET of `url` into `dest`. HTTP 429 (rate limit), 5xx and network errors are tried
# again up to `tries` times with a doubling wait; any other status (a 404 is a statement
# about the file) stops at once. A local path (tests) is copied. Fails with class
# "ccd_search_http" and the last status in `status` (NA when no response came); returns
# list(status, bytes, attempts) on success.
ccd_search_get <- function(url, dest, tries, wait_s, timeout_s, sleep = Sys.sleep) {
  if (!grepl("^https?://", url)) {
    if (!file.exists(url)) {
      cli::cli_abort(c("x" = "No such file: {.file {basename(url)}}"),
                     class = "ccd_search_http", status = 404L)
    }
    file.copy(url, dest, overwrite = TRUE)
    return(invisible(list(status = 200L, bytes = as.numeric(file.size(dest)), attempts = 1L)))
  }
  tmp <- paste0(dest, ".part")
  on.exit(unlink(tmp), add = TRUE)
  last <- "no attempt was made"
  status <- NA_integer_
  attempts <- 0L
  for (k in seq_len(tries)) {
    attempts <- k
    h <- curl::new_handle(followlocation = TRUE, connecttimeout = 30, timeout = timeout_s)
    res <- tryCatch(curl::curl_fetch_disk(url, tmp, h), error = function(e) e)
    if (inherits(res, "error")) {
      status <- NA_integer_
      last <- conditionMessage(res)
    } else {
      status <- as.integer(res$status_code)
      if (status == 200L) {
        file.rename(tmp, dest)
        return(invisible(list(status = 200L, bytes = as.numeric(file.size(dest)), attempts = k)))
      }
      last <- paste("HTTP", status)
      if (status < 500L && status != 429L) break
    }
    unlink(tmp)
    if (k < tries) sleep(wait_s * 2^(k - 1))
  }
  cli::cli_abort(c("x" = "GET failed after {attempts} attempt{?s}: {last}",
                   "i" = "{.file {basename(url)}}"),
                 class = "ccd_search_http", status = status)
}

# A hosted parquet table as a data frame (one GET, a temporary file deleted at once).
read_hosted_table <- function(cfg_source, file) {
  p <- tempfile(fileext = ".parquet")
  on.exit(unlink(p), add = TRUE)
  ccd_search_get(hf_object_url(ccd_search_base(cfg_source), file), p,
                 cfg_source$source_tries, cfg_source$source_wait_s, cfg_source$source_timeout_s)
  as.data.frame(nanoparquet::read_parquet(p))
}

# The hosted shards.parquet (one row per shard: range, counts, bytes and SHA-256 of each file).
read_hosted_shards <- function(cfg_source) {
  x <- read_hosted_table(cfg_source, "shards.parquet")
  absent <- setdiff(CCD_SEARCH_SHARD_COLUMNS, names(x))
  if (length(absent) > 0L) {
    cli::cli_abort("The hosted {.file shards.parquet} lacks column{?s} {.field {absent}}.")
  }
  x[order(x$shard), , drop = FALSE]
}

# The hosted star_index.parquet (tic_id, shard, cad_offset, cad_bytes, cad_rows).
read_hosted_index <- function(cfg_source) {
  x <- read_hosted_table(cfg_source, "star_index.parquet")
  absent <- setdiff(CCD_SEARCH_INDEX_COLUMNS, names(x))
  if (length(absent) > 0L) {
    cli::cli_abort("The hosted {.file star_index.parquet} lacks column{?s} {.field {absent}}.")
  }
  x
}

# ---- branches -------------------------------------------------------------------------

# The branch inputs, one list(shard, tic_min, tic_max, n_usable, n_rows, bytes, sha256) per
# shard that has usable stars (a shard without any has no cadences file). `max_shards`
# (NA = all) keeps the first few, for a smoke run.
make_search_jobs <- function(shards, max_shards = NA_integer_) {
  absent <- setdiff(CCD_SEARCH_SHARD_COLUMNS, names(shards))
  if (length(absent) > 0L) {
    cli::cli_abort("The shards table lacks column{?s} {.field {absent}}.")
  }
  if (nrow(shards) == 0L || anyNA(shards$shard) || anyDuplicated(shards$shard) > 0L) {
    cli::cli_abort("The shards table must hold each shard once, and at least one.")
  }
  s <- shards[order(shards$shard), , drop = FALSE]
  s <- s[!is.na(s$n_usable) & s$n_usable > 0, , drop = FALSE]
  if (anyNA(s$bytes_cadences) || anyNA(s$sha256_cadences) || anyNA(s$n_rows)) {
    cli::cli_abort("A shard with usable stars has no recorded size, SHA-256 or row count.")
  }
  if (!is.na(max_shards)) {
    s <- s[seq_len(min(nrow(s), max_shards)), , drop = FALSE]
  }
  lapply(seq_len(nrow(s)), function(i) {
    list(shard = as.integer(s$shard[i]), tic_min = s$tic_min[i], tic_max = s$tic_max[i],
         n_usable = as.integer(s$n_usable[i]), n_rows = as.numeric(s$n_rows[i]),
         bytes = as.numeric(s$bytes_cadences[i]), sha256 = s$sha256_cadences[i])
  })
}

# Shard numbers with no usable star (no cadences file, nothing to search).
shards_without_stars <- function(shards) {
  sort(as.integer(shards$shard[is.na(shards$n_usable) | shards$n_usable == 0]))
}

# TRUE when the file has the size and SHA-256 `shards.parquet` records for it; otherwise
# fails, naming which. `sha_fn` is replaceable for tests.
check_shard_file <- function(path, job, sha_fn = file_sha256) {
  size <- as.numeric(file.size(path))
  if (is.na(size) || size != job$bytes) {
    cli::cli_abort(c("x" = "Shard {job$shard}: the file has {size} bytes, shards.parquet records {job$bytes}."))
  }
  got <- sha_fn(path)
  if (!identical(got, job$sha256)) {
    cli::cli_abort(c("x" = "Shard {job$shard}: the SHA-256 of the file differs from the one in shards.parquet."))
  }
  invisible(TRUE)
}

# An error text with a local path in it is withheld (the results are published).
ccd_search_safe_message <- function(msg) {
  msg <- short_msg(msg)
  if (is_private_text(msg)) "(message withheld: it holds a local path)" else msg
}

# One star's row of the results from search_one()'s result. `best` is the strongest of the
# top peaks (largest SNR; the first on a tie); its period, t0, duration and depth are
# reported. Every number is NA when the star was not searched.
search_star_row <- function(res, tic_id, shard, seconds, message = NA_character_) {
  s <- res$summary
  sig <- res$signals
  best <- if (is.null(sig) || nrow(sig) == 0L) NA_integer_ else which.max(sig$snr)
  if (length(best) == 0L) best <- NA_integer_
  pick <- function(col) if (is.na(best)) NA_real_ else as.numeric(sig[[col]][best])
  tibble::tibble(
    tic_id = as.numeric(tic_id), shard = as.integer(shard), search_status = s$search_status,
    message = message, n_binned = as.integer(s$n_binned), noise_ppm = s$noise_ppm,
    n_signals = if (is.null(sig)) 0L else nrow(sig),
    period = pick("period"), t0 = pick("t0"), duration = pick("duration"), depth = pick("depth"),
    best_snr = pick("snr"),
    flipped_best_snr = s$flipped_best_snr, flipped_best_period = s$flipped_best_period,
    bin_seconds = s$bin_seconds, bls_seconds = s$bls_seconds, flipped_seconds = s$flipped_seconds,
    seconds = as.numeric(seconds)
  )
}

# The row of a star whose search raised an error: status "search_error" and the message.
search_error_row <- function(tic_id, shard, seconds, message) {
  res <- list(summary = tibble::tibble(
    search_status = "search_error", n_binned = NA_integer_, noise_ppm = NA_real_,
    bin_seconds = NA_real_, bls_seconds = NA_real_, flipped_best_snr = NA_real_,
    flipped_best_period = NA_real_, flipped_seconds = NA_real_), signals = NULL)
  search_star_row(res, tic_id, shard, seconds, message)
}

# One star through the search: list(manifest, cadences) in, one results row out. A failure
# inside the search is a row with status "search_error", never a missing star.
search_item_row <- function(item, cfg_search, shard, search_fn = search_one) {
  tic <- as.numeric(item$manifest$tic_id)
  t0 <- proc.time()[["elapsed"]]
  res <- tryCatch(search_fn(item, cfg_search), error = function(e) e)
  seconds <- proc.time()[["elapsed"]] - t0
  if (inherits(res, "error")) {
    return(search_error_row(tic, shard, seconds, ccd_search_safe_message(conditionMessage(res))))
  }
  search_star_row(res, tic, shard, seconds)
}

# One shard, end to end: download its cadences file, check size and SHA-256 against the
# hosted shards table, check the file's row and star counts, search every star, delete the
# file. Returns list(stars = one row per star, summary = one row for the shard). The local
# file is deleted whatever happens (on.exit), so disk use does not grow with the detector.
search_shard <- function(job, cfg_search, cfg_source, work_dir, search_fn = search_one,
                         get_fn = ccd_search_get, sha_fn = file_sha256, now = Sys.time) {
  dir.create(work_dir, showWarnings = FALSE, recursive = TRUE)
  local <- file.path(work_dir, paste0("search-", shard_name(job$shard), ".parquet"))
  unlink(local)
  on.exit(unlink(local), add = TRUE)
  elapsed <- function(t0) proc.time()[["elapsed"]] - t0
  t0 <- proc.time()[["elapsed"]]
  got <- get_fn(hf_object_url(ccd_search_base(cfg_source), shard_file_path("cadences", job$shard)),
                local, cfg_source$source_tries, cfg_source$source_wait_s, cfg_source$source_timeout_s)
  t_get <- elapsed(t0)
  t1 <- proc.time()[["elapsed"]]
  check_shard_file(local, job, sha_fn)
  t_check <- elapsed(t1)
  t2 <- proc.time()[["elapsed"]]
  cad <- as.data.frame(nanoparquet::read_parquet(local))
  absent <- setdiff(CCD_SEARCH_CADENCE_COLUMNS, names(cad))
  if (length(absent) > 0L) {
    cli::cli_abort("Shard {job$shard}: the file lacks column{?s} {.field {absent}}.")
  }
  if (nrow(cad) != job$n_rows) {
    cli::cli_abort("Shard {job$shard}: the file holds {nrow(cad)} rows, shards.parquet records {job$n_rows}.")
  }
  ids <- unique(cad$tic_id)
  if (length(ids) != job$n_usable) {
    cli::cli_abort("Shard {job$shard}: the file holds {length(ids)} stars, shards.parquet records {job$n_usable}.")
  }
  rows_of <- split(seq_len(nrow(cad)), cad$tic_id)
  t_read <- elapsed(t2)
  t3 <- proc.time()[["elapsed"]]
  stars <- dplyr::bind_rows(lapply(names(rows_of), function(id) {
    ix <- rows_of[[id]]
    item <- list(manifest = tibble::tibble(tic_id = as.numeric(id)),
                 cadences = tibble::as_tibble(cad[ix, CCD_SEARCH_CADENCE_COLUMNS, drop = FALSE]))
    search_item_row(item, cfg_search, job$shard, search_fn)
  }))
  t_search <- elapsed(t3)
  summary <- tibble::tibble(
    shard = job$shard, n_stars = nrow(stars), n_ok = sum(stars$search_status == "ok"),
    n_error = sum(stars$search_status == "search_error"), n_rows = nrow(cad), bytes = job$bytes,
    attempts = as.integer(got$attempts), download_seconds = t_get, check_seconds = t_check,
    read_seconds = t_read, search_seconds = t_search, star_seconds = sum(stars$seconds),
    seconds = elapsed(t0), finished_utc = format(now(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  )
  list(stars = stars, summary = summary)
}

# Stack the branches' results.
search_bind <- function(results) {
  list(stars = dplyr::bind_rows(lapply(results, `[[`, "stars")),
       summary = dplyr::bind_rows(lapply(results, `[[`, "summary")))
}

# Fails unless the results hold each usable star of the jobs' shards exactly once, in the
# shard the hosted index names, with a status. `index`: tic_id, shard, cad_rows.
check_search_results <- function(results, index, jobs) {
  shards <- vapply(jobs, function(j) j$shard, integer(1))
  expected <- index[!is.na(index$cad_rows) & index$cad_rows > 0 & index$shard %in% shards, , drop = FALSE]
  problems <- character()
  dup <- sum(duplicated(results$tic_id))
  if (dup > 0L) problems <- c(problems, sprintf("%d star row(s) are repeated", dup))
  missing <- setdiff(expected$tic_id, results$tic_id)
  if (length(missing) > 0L) problems <- c(problems, sprintf("%d usable star(s) have no row (first: %.0f)", length(missing), missing[1]))
  extra <- setdiff(results$tic_id, expected$tic_id)
  if (length(extra) > 0L) problems <- c(problems, sprintf("%d row(s) are not usable stars of these shards (first: %.0f)", length(extra), extra[1]))
  m <- match(results$tic_id, expected$tic_id)
  wrong <- !is.na(m) & expected$shard[m] != results$shard
  if (any(wrong)) problems <- c(problems, sprintf("%d star(s) are in a different shard than the index says", sum(wrong)))
  if (anyNA(results$search_status)) problems <- c(problems, "a row has no search status")
  if (length(problems) > 0L) {
    cli::cli_abort(c("x" = "The search results do not match the hosted star index.",
                     stats::setNames(problems, rep("i", length(problems)))))
  }
  invisible(TRUE)
}

# `results` itself when check_search_results() passes (it fails otherwise), so a target can
# hold the verified table and everything built from it depends on the check.
verified_search_results <- function(results, index, jobs) {
  check_search_results(results, index, jobs)
  results
}

# Counts of the search statuses: status, n, share.
search_status_table <- function(results) {
  n <- table(results$search_status)
  tibble::tibble(status = names(n), n = as.integer(n), share = as.numeric(n) / nrow(results))
}

# CCD value, main value and their ratio for every metric both threshold tables hold, plus
# the share of searched real stars above flipped_q99 in each. Both tables are
# threshold_table() output (metric, value).
ccd_search_comparison <- function(ccd, main) {
  metrics <- intersect(ccd$metric, main$metric)
  out <- tibble::tibble(metric = metrics,
                        ccd = ccd$value[match(metrics, ccd$metric)],
                        main = main$value[match(metrics, main$metric)])
  share <- function(t) t$value[t$metric == "n_real_above_flipped_q99"] / t$value[t$metric == "n_real"]
  out <- dplyr::bind_rows(out, tibble::tibble(metric = "share_real_above_flipped_q99",
                                              ccd = share(ccd), main = share(main)))
  out$ratio <- out$ccd / out$main
  out
}

# ---- controls and checks that need the hosted light curves ----------------------------------

# The positive and negative injection controls on one star's cadences: the positive must be
# recovered, the negative must not. `pos` and `neg` are run_injection() rows.
ccd_search_control_verdict <- function(pos, neg) {
  tibble::tibble(
    control = c("positive", "negative"), kind = c(pos$kind, neg$kind), tic_id = c(pos$tic_id, neg$tic_id),
    inj_period = c(pos$inj_period, neg$inj_period), inj_depth = c(pos$inj_depth, neg$inj_depth),
    best_period = c(pos$best_period, neg$best_period), best_snr = c(pos$best_snr, neg$best_snr),
    recovered = c(pos$recovered, neg$recovered),
    recovered_alias = c(pos$recovered_alias, neg$recovered_alias),
    expected_recovered = c(TRUE, FALSE),
    pass = c(pos$recovered, neg$recovered) == c(TRUE, FALSE)
  )
}

ccd_search_injection_controls <- function(cadences, cfg) {
  ccd_search_control_verdict(
    run_injection(cadences, cfg$inj_depth_sigma, cfg, "positive_control"),
    run_injection(cadences, 0, cfg, "negative_control")
  )
}

# Two searches of the same stars must give the same rows: every column except the seconds.
# `items`: list(manifest, cadences). One row per star: tic_id, identical.
ccd_search_determinism <- function(items, cfg_search, shard, search_fn = search_one) {
  keep <- function(r) r[, setdiff(names(r), c("seconds", "bin_seconds", "bls_seconds", "flipped_seconds"))]
  dplyr::bind_rows(lapply(items, function(it) {
    a <- search_item_row(it, cfg_search, shard, search_fn)
    b <- search_item_row(it, cfg_search, shard, search_fn)
    tibble::tibble(tic_id = a$tic_id, identical = isTRUE(all.equal(keep(a), keep(b), tolerance = 0)))
  }))
}

# The hosted cadences of a star against the same star fetched again by the main pipeline's
# own fetch (both data frames: time, flux, flux_err): same row count and the largest
# absolute differences. `same` needs the row count equal and every difference at most `tol`.
ccd_search_fidelity <- function(hosted, fetched, tic_id, tol = 0) {
  n <- nrow(hosted)
  same_rows <- n == nrow(fetched)
  d <- function(col) if (same_rows && n > 0L) max(abs(hosted[[col]] - fetched[[col]])) else NA_real_
  out <- tibble::tibble(tic_id = as.numeric(tic_id), rows_hosted = n, rows_fetched = nrow(fetched),
                        max_diff_time = d("time"), max_diff_flux = d("flux"), max_diff_flux_err = d("flux_err"))
  out$same <- same_rows && n > 0L &&
    all(c(out$max_diff_time, out$max_diff_flux, out$max_diff_flux_err) <= tol)
  out
}

# ---- staging the hosted summary files -----------------------------------------------------

CCD_SEARCH_MEANINGS <- list(
  results = c(
    tic_id = "TESS Input Catalog (TIC) identifier of the star",
    shard = "number of the shard of the detector dataset that holds the star's light curve",
    search_status = "ok (searched); too_few_points (under the minimum of binned points after segment trimming); no_good_rows; search_error (the search raised an error, see message)",
    message = "the error message of a search_error row; empty otherwise",
    n_binned = "number of binned points the search used",
    noise_ppm = "scatter of the binned flux (robust standard deviation), parts per million",
    n_signals = "number of peaks the search kept (the top three)",
    period = "orbital period in days of the strongest kept peak (largest SNR); empty when not searched",
    t0 = "time of one transit centre of that peak, BTJD (BJD - 2457000, days)",
    duration = "transit duration of that peak in days",
    depth = "transit depth of that peak, fractional flux",
    best_snr = "signal-to-noise ratio (SNR) of that peak: the real star's best SNR",
    flipped_best_snr = "best SNR of the same search on the flipped light curve (a noise measurement)",
    flipped_best_period = "period in days of that flipped peak",
    bin_seconds = "seconds spent normalising, trimming and binning",
    bls_seconds = "seconds of the search on the real light curve",
    flipped_seconds = "seconds of the search on the flipped light curve",
    seconds = "seconds the whole search of the star took on one worker"
  ),
  threshold = c(
    metric = "name of the summary: flipped quantiles, counts, and how many real stars lie above them",
    value = "its value (SNR for quantiles and maxima, a count for n_ metrics)"
  )
)

# Columns of a staged table without a written meaning; an empty result is required.
ccd_search_meaning_gaps <- function(columns, meanings) setdiff(columns, names(meanings))

# The README of the staged files. Every number comes from the tables and the settings.
ccd_search_card_lines <- function(info, results, threshold, cfg_search, meta) {
  n <- function(x) format(x, big.mark = ",", scientific = FALSE, trim = TRUE)
  val <- function(m) threshold$value[threshold$metric == m]
  fmt <- function(x) paste(format(x, trim = TRUE, digits = 12), collapse = ", ")
  settings <- vapply(names(cfg_search), function(k) paste0("- `", k, "` = ", fmt(cfg_search[[k]])), character(1))
  status <- search_status_table(results)
  table_section <- function(tbl) {
    i <- info[[tbl]]
    mean <- unname(CCD_SEARCH_MEANINGS[[tbl]][i$columns])
    c(sprintf("### `%s.parquet`", tbl), "", "| Column | Type | Meaning |", "|---|---|---|",
      sprintf("| `%s` | %s | %s |", i$columns, i$types, mean), "")
  }
  c(
    "---", "pretty_name: TESS QLP Sector 98, one detector, transit search results", "tags:", "  - astronomy",
    "  - tess", "  - light-curves", "  - prototype", "---", "",
    sprintf("# TESS QLP Sector %s, one detector: transit search results", meta$sector), "",
    sprintf(paste0("The result of searching every usable star of one detector of Sector %s (camera %s, CCD %s) for transits ",
                   "with the main pipeline's box least squares search (BLS, from astropy) and the same search on the flipped ",
                   "light curve. The light curves are the shard files of `%s` in this repository; each shard was downloaded, ",
                   "checked against its recorded size and SHA-256, searched and deleted."),
            meta$sector, meta$camera, meta$ccd, meta$source_prefix), "",
    "## Files", "",
    "| File | Rows | Contents |", "|---|---|---|",
    sprintf("| `results.parquet` | %s | one row per usable star: best peak, flipped best SNR, status, seconds |", n(info$results$rows)),
    sprintf("| `threshold.parquet` | %s | the noise cutoff and the counts above it, from `threshold_table()` of the main pipeline |",
            n(info$threshold$rows)),
    "| `README.md` | | this card |",
    "| `MANIFEST.csv` | | size, rows, SHA-256 and column sums of the other files |", "",
    "## What was run", "",
    sprintf("%s stars were searched in %s shards (%s with status ok). Stars of the detector without a usable row (%s) are not in `results.parquet`.",
            n(nrow(results)), n(meta$n_shards), n(sum(results$search_status == "ok")), n(meta$n_unusable)),
    "", "Search statuses:", "",
    "| Status | Stars | Share |", "|---|---|---|",
    sprintf("| %s | %s | %.3f %% |", status$status, n(status$n), 100 * status$share), "",
    "The search settings are those of the main pipeline's `config.R` at the time of the run:", "", settings, "",
    "## Noise cutoff", "",
    sprintf(paste0("The flipped light curves of %s stars have a 99th percentile best SNR of %s (`flipped_q99`) and a maximum of %s; ",
                   "%s real stars have a best SNR above `flipped_q99`, %s above `flipped_q99_9`, %s above the flipped maximum."),
            n(val("n_flipped")), fmt(signif(val("flipped_q99"), 6)), fmt(signif(val("flipped_max"), 6)),
            n(val("n_real_above_flipped_q99")), n(val("n_real_above_flipped_q99_9")),
            n(val("n_real_above_flipped_max"))), "",
    "## Schema", "",
    "Column types are read from the files in this repository. \"Empty\" means a missing value.", "",
    unlist(lapply(names(info), table_section), use.names = FALSE),
    "## Data origin and citation", "",
    sprintf("- Light curves: the sharded detector dataset `%s` of this repository.", meta$source_prefix),
    sprintf("- QLP target list: https://archive.stsci.edu/hlsps/qlp/target_lists/s%04d.csv", as.integer(meta$sector)),
    "- QLP light curves (MAST High Level Science Product): https://archive.stsci.edu/hlsp/qlp",
    "- Cite the QLP data as the MAST HLSP page asks: DOI 10.17909/t9-r086-e880 (https://doi.org/10.17909/t9-r086-e880).", "",
    "## License", "",
    paste0("The source light curves are public data from NASA's Mikulski Archive for Space Telescopes (MAST). ",
           "This derived prototype adds no restriction of its own; follow the citation request on the MAST page above."),
    ""
  )
}

# Write results.parquet, threshold.parquet, README.md and MANIFEST.csv into `out` (emptied
# first). Fails when a column has no written meaning or a file holds private text. Returns
# the manifest data frame. `meta`: sector, camera, ccd, source_prefix, n_shards, n_unusable.
ccd_search_stage <- function(results, threshold, out, cfg_search, meta, row_group = 98304L) {
  gaps <- c(ccd_search_meaning_gaps(names(results), CCD_SEARCH_MEANINGS$results),
            ccd_search_meaning_gaps(names(threshold), CCD_SEARCH_MEANINGS$threshold))
  if (length(gaps) > 0L) {
    cli::cli_abort("No written meaning for column{?s} {.field {gaps}}.")
  }
  unlink(out, recursive = TRUE)
  dir.create(out, recursive = TRUE)
  put <- function(df, name, order_by) {
    write_parquet_ordered(as.data.frame(df), file.path(out, paste0(name, ".parquet")),
                          order_by, row_group, types = SHARD_TYPES)
  }
  put(results[order(results$tic_id), , drop = FALSE], "results", "tic_id")
  put(threshold, "threshold", "")
  for (f in c("results.parquet", "threshold.parquet")) {
    hits <- scan_parquet_private(file.path(out, f))
    if (nrow(hits) > 0L) {
      print(hits)
      cli::cli_abort("{.file {f}} holds a local path, user name or email.")
    }
  }
  info <- list(results = parquet_info(file.path(out, "results.parquet")),
               threshold = parquet_info(file.path(out, "threshold.parquet")))
  card <- file.path(out, "README.md")
  writeLines(ccd_search_card_lines(info, results, threshold, cfg_search, meta), card)
  assert_clean_text_file(card)
  m <- shard_top_manifest(out)
  write_hf_manifest(m, file.path(out, "MANIFEST.csv"))
  assert_clean_text_file(file.path(out, "MANIFEST.csv"))
  m
}

# ---- the hosted copy ------------------------------------------------------------------------

# Fetch every file of `files` (data frame: file, bytes, sha256; the caller adds the row
# of MANIFEST.csv itself) from `base` and compare size and SHA-256. One row per file: file,
# http (the status of the last GET; NA when none came), state (PASS / FAIL / INDETERMINATE), detail. A 404 or a difference is FAIL; a failure to
# read (rate limit, network, 5xx after the retries) is INDETERMINATE, never PASS.
verify_search_hosted <- function(base, files, cfg_source, work_dir, get_fn = ccd_search_get,
                                 sha_fn = file_sha256) {
  dir.create(work_dir, showWarnings = FALSE, recursive = TRUE)
  dplyr::bind_rows(lapply(seq_len(nrow(files)), function(i) {
    f <- files$file[i]
    dest <- file.path(work_dir, paste0("verify-", gsub("[^A-Za-z0-9.]", "_", f)))
    on.exit(unlink(dest), add = TRUE)
    r <- tryCatch(
      get_fn(hf_object_url(base, f), dest, cfg_source$source_tries, cfg_source$source_wait_s,
             cfg_source$source_timeout_s),
      error = function(e) e
    )
    if (inherits(r, "error")) {
      st <- if (!is.null(r$status)) r$status else NA_integer_
      state <- if (!is.na(st) && st == 404L) "FAIL" else "INDETERMINATE"
      return(tibble::tibble(file = f, http = as.integer(st), state = state, detail = short_msg(conditionMessage(r))))
    }
    size <- as.numeric(file.size(dest))
    problems <- character()
    if (size != files$bytes[i]) problems <- c(problems, sprintf("size %.0f, manifest %.0f", size, files$bytes[i]))
    if (!identical(sha_fn(dest), files$sha256[i])) problems <- c(problems, "SHA-256 differs from the manifest")
    tibble::tibble(file = f, http = as.integer(r$status), state = if (length(problems) == 0L) "PASS" else "FAIL",
                   detail = paste(problems, collapse = "; "))
  }))
}
