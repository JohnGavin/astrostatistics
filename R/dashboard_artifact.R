# The dashboard as one publishable folder (an Artifact): index.html with every
# dashboard page as a section shown by the address fragment, the dashboard's
# JavaScript modules, and a snapshot of the hosted tables as files beside it.
#
#   dashboard/_artifact/index.html        the page (CSS inlined; one outer wrapper)
#   dashboard/_artifact/lib/*.js          the dashboard modules (all but backend-live.js)
#   dashboard/_artifact/catalogue.csv     the chart catalogue the tabs are built from
#   dashboard/_artifact/glossary.json     popup data for the glossary links
#   dashboard/_artifact/data/<table>.json the hosted tables, as columnar JSON
#   dashboard/_artifact/data/lc_*.json    packed light curves (10-minute bins), base64 text
#   dashboard/_artifact/data/lc_index.json  where each star sits in those chunks
#   dashboard/_artifact/data/snapshot.json  when and from what the snapshot was taken, and the project version (VERSION)
#   dashboard/_artifact/data/MANIFEST.csv   every data file: bytes, sha256, source
#
# The pages' markup comes from the .qmd files, the nav from _nav.html, the head
# from _head.html and the glossary from the same builder as the glossary share
# page; nothing is copied by hand. The artifact_*_problems() functions are pure
# checks over the built text, each shown to fail on a planted fault in the tests.

ARTIFACT_DIR <- "dashboard/_artifact"
ARTIFACT_TITLE <- "Transit Search Dashboard"
# The tables the dashboard reads (dashboard/lib/dash.js TABLES; a test keeps the two equal): the staged dataset's
# tables, then the project database's (the Predictions page; plans/0026), which come from the project database.
ARTIFACT_STAGED_TABLES <- c("stars", "signals", "events", "calibration", "threshold", "manifest",
                            "controls", "control_signals", "control_events", "control_cadences")
ARTIFACT_FORECAST_TABLES <- c("forecasts", "forecast_components", "observations", "scores", "forecast_history")
ARTIFACT_TABLES <- c(ARTIFACT_STAGED_TABLES, ARTIFACT_FORECAST_TABLES)
# The manifest's source of a database table (it has no Hugging Face commit).
ARTIFACT_FORECAST_SOURCE <- "pipeline: the project database (forecast_db target)"
# Light curves are packed into chunk files, each a JSON text file of at most about
# this many bytes (a page opens the chunk of the star it shows, never all of them).
# The host serves no binary type, so the packed float32 bytes travel base64-encoded
# (4 text bytes per 3 packed bytes); the chunk count follows from this budget.
ARTIFACT_LC_CHUNK_TEXT_BYTES <- 6e6
ARTIFACT_LC_ENVELOPE_BYTES <- 100      # room for {"encoding":...,"bytes":N,"data":""}
ARTIFACT_LC_ENCODING <- "base64-float32-le"
# Packed (decoded) bytes that fit one chunk file of `text_bytes` once base64-encoded.
artifact_lc_chunk_budget <- function(text_bytes = ARTIFACT_LC_CHUNK_TEXT_BYTES) {
  3 * floor((text_bytes - ARTIFACT_LC_ENVELOPE_BYTES) / 4)
}
ARTIFACT_LC_CHUNK_BYTES <- artifact_lc_chunk_budget()
ARTIFACT_LC_BIN_SOURCE <- "cadences_10min"
# The publish limits of the Artifact tool: per publish 64 MB and 255 files, per
# text file 16 MB, per binary file 15 MB. The build stays under ARTIFACT_MARGIN of each.
ARTIFACT_LIMITS <- list(total_bytes = 64e6, text_file_bytes = 16e6, binary_file_bytes = 15e6, files = 255)
ARTIFACT_MARGIN <- 0.75
ARTIFACT_TEXT_EXT <- c("html", "js", "css", "json", "csv", "txt", "svg", "md")
# The file types the host serves, by extension. Source: the host's publish error of
# 2026-11-04, which refused data/lc_001.bin (application/octet-stream) with "Served
# types, by extension: pages .html; styles .css; scripts .js .mjs .wasm; data .json
# .map .geojson .webmanifest .txt .md .csv .xml; images .svg .png .jpg .jpeg .gif
# .webp .avif .ico; fonts .woff .woff2 .ttf .otf; media .mp3 .wav .ogg .mp4 .webm;
# documents .pdf." This is the one home of that list.
ARTIFACT_SERVED_EXT <- c(
  "html", "css", "js", "mjs", "wasm",
  "json", "map", "geojson", "webmanifest", "txt", "md", "csv", "xml",
  "svg", "png", "jpg", "jpeg", "gif", "webp", "avif", "ico",
  "woff", "woff2", "ttf", "otf",
  "mp3", "wav", "ogg", "mp4", "webm",
  "pdf")
# lib/ files that are not published, with the reason each is safe to leave out.
# Pages whose body is a qmd read by both builds (and not drawn by lib/artifact.js): page name -> file in dashboard/.
# The glossary is built separately from glossary/terms.yml. The nav, the link checks and the term usage all read this.
DASHBOARD_STATIC_PAGES <- c(faq = "faq.qmd", quiz = "quiz.qmd", details = "details.qmd")
# Pages exempt from the typed-number check of the artifact, each with its reason: the glossary's worked examples hold numbers
# computed by the glossary_examples target; the FAQ's words hold none (tests/testthat/test-faq-values.R fails if one is typed)
# and its numbers are filled in at build time from faq/values.json, which the faq_values_file target writes. The quiz's words hold none
# either (tests/testthat/test-quiz-pages.R scans quiz/quiz.yml, the page and the scripts); its questions, options and numbers are
# looked up in faq/values.json by the quiz_bank target and written to quiz/quiz.json, which the page carries as data.
ARTIFACT_NUMBER_EXEMPT_PAGES <- c("glossary", "faq", "quiz")

ARTIFACT_UNSHIPPED_JS <- c(
  "backend-live.js" = "the live backend (duckdb-wasm and Hugging Face); dash.js imports it only when no backend is configured, and the artifact configures its own first"
)
# Hosts a script may be loaded from (the page's own files are relative), and hosts
# that appear only as outbound links, each with the reason it is there.
ARTIFACT_LOAD_HOSTS <- "cdn.jsdelivr.net"
ARTIFACT_LINK_HOSTS <- c(
  "huggingface.co" = "link to the hosted dataset's page, shown on the Details page",
  "archive.stsci.edu" = "link to the QLP light curves and the target list, shown on the Details page",
  "doi.org" = "link to the data DOI, shown on the Details page"
)
# Files the viewer's localStorage is touched from: both guard every access.
ARTIFACT_STORAGE_FILES <- c("prefs.js", "textsize.js")

# ---- tables as JSON ----------------------------------------------------------------------------
artifact_write_json <- function(x, path, ...) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  jsonlite::write_json(x, path, digits = NA, na = "null", null = "null", pretty = FALSE, ...)
  invisible(path)
}

# A table as {n, columns: {name: [values]}}. A 64-bit integer column becomes a
# plain number when that is exact; a column class the dashboard has never read
# (dates, times) stops the build rather than being guessed at.
artifact_table_json <- function(df) {
  cols <- lapply(df, function(x) {
    if (inherits(x, "integer64")) {
      x <- as.numeric(x)
    }
    if (!(is.numeric(x) || is.character(x) || is.logical(x)) || !is.null(dim(x))) {
      cli::cli_abort("A column of class {.cls {class(x)}} has no JSON form in the artifact snapshot.")
    }
    if (is.numeric(x) && any(abs(x[is.finite(x)]) > 2^53)) {
      cli::cli_abort("A numeric column holds a value a JavaScript number cannot hold exactly.")
    }
    unname(x)
  })
  list(n = jsonlite::unbox(nrow(df)), columns = cols)
}

artifact_export_tables <- function(stage_dir, data_dir, tables = ARTIFACT_STAGED_TABLES) {
  rows <- lapply(tables, function(t) {
    src <- file.path(stage_dir, paste0(t, ".parquet"))
    if (!file.exists(src)) {
      cli::cli_abort(c("x" = "The staged table {.file {basename(src)}} is missing.", "i" = "Stage the dataset first: {.path {stage_dir}}."))
    }
    df <- as.data.frame(nanoparquet::read_parquet(src))
    artifact_write_json(artifact_table_json(df), file.path(data_dir, paste0(t, ".json")), auto_unbox = FALSE)
    data.frame(file = file.path("data", paste0(t, ".json")), source_file = basename(src), rows = nrow(df), stringsAsFactors = FALSE)
  })
  do.call(rbind, rows)
}

# The project database's tables as JSON, like the staged ones. `forecast_tables`: a named list of data frames
# (forecast_db_read()); NULL writes the tables empty, so a build without a database still has the files and the
# page says the snapshot holds no forecast.
artifact_export_forecast_tables <- function(forecast_tables, data_dir) {
  empty <- list(
    forecasts = data.frame(example = character(), star = numeric(), signal = character(), source = character(),
                           sector = integer(), cycle = integer(), median = numeric(), lo68 = numeric(), hi68 = numeric(),
                           lo95 = numeric(), hi95 = numeric(), scale_s = numeric(), n_alias = integer(),
                           frozen_sha256 = character(), record_status = character(), note = character(), ours_label = character(), median_utc = character(), source_label = character(), inner = numeric(), outer = numeric()),
    forecast_components = data.frame(example = character(), source = character(), cycle = integer(), alias = integer(),
                                     weight = numeric(), mean = numeric(), sd = numeric(), mean_utc = character(),
                                     weight_cut = numeric()),
    observations = data.frame(example = character(), star = numeric(), signal = character(), kind = character(),
                              sector = integer(), cycle = integer(), t_obs = numeric(), sigma_obs = numeric(),
                              status = character(), t_obs_utc = character()),
    scores = data.frame(example = character(), source = character(), kind = character(), sector = integer(),
                        cycle = integer(), cdf_at_obs = numeric(), log_score = numeric(), abs_error = numeric(),
                        inside_68 = logical(), inside_95 = logical(), outcome = character(), reason = character(), post_hoc = logical(),
                        cdf_at_obs_lo = numeric(), cdf_at_obs_hi = numeric()),
    forecast_history = as.data.frame(forecast_history_empty()$history))
  rows <- lapply(ARTIFACT_FORECAST_TABLES, function(t) {
    df <- if (is.null(forecast_tables)) empty[[t]] else as.data.frame(forecast_tables[[t]])
    if (is.null(df)) {
      cli::cli_abort(c("x" = "The forecast table {.val {t}} is missing from the database export."))
    }
    artifact_write_json(artifact_table_json(df), file.path(data_dir, paste0(t, ".json")), auto_unbox = FALSE)
    data.frame(file = file.path("data", paste0(t, ".json")), source_file = "project database", rows = nrow(df),
               stringsAsFactors = FALSE)
  })
  do.call(rbind, rows)
}

# ---- light curves, packed -------------------------------------------------------------------
# Per star, `rows` little-endian float32 times (days after time_base) then `rows`
# float32 fluxes, stars end to end in tic order, closed into a new chunk file when
# the next star would take it past `chunk_bytes` packed bytes. Each chunk file is
# JSON, {"encoding":"base64-float32-le","bytes":N,"data":"<base64 of the N packed bytes>"},
# because the host serves no binary type. Float32 keeps a time to about half a
# second and a flux to seven digits, far finer than a ten-minute bin. The index
# offsets and `bytes` count the decoded bytes.
artifact_pack_lightcurves <- function(parquet_path, data_dir, tics, bin_minutes, chunk_bytes = ARTIFACT_LC_CHUNK_BYTES,
                                      max_file_bytes = ARTIFACT_LIMITS$text_file_bytes * ARTIFACT_MARGIN) {
  cad <- as.data.frame(nanoparquet::read_parquet(parquet_path, col_select = c("tic_id", "time", "flux")))
  cad <- cad[cad$tic_id %in% tics, , drop = FALSE]
  cad <- cad[order(cad$tic_id, cad$time), , drop = FALSE]
  if (nrow(cad) == 0L) {
    cli::cli_abort("No light-curve rows for the {length(tics)} requested star{?s} in {.file {basename(parquet_path)}}.")
  }
  base <- min(cad$time)
  by_star <- split(seq_len(nrow(cad)), factor(cad$tic_id, levels = unique(cad$tic_id)))
  text_size <- function(packed) 4 * ceiling(packed / 3) + ARTIFACT_LC_ENVELOPE_BYTES
  if (text_size(chunk_bytes) > max_file_bytes) {
    cli::cli_abort("A chunk of {chunk_bytes} packed bytes is {text_size(chunk_bytes)} bytes of text, over the per-file limit used here, {max_file_bytes}.")
  }
  dir.create(data_dir, recursive = TRUE, showWarnings = FALSE)
  chunk <- 0L
  parts <- NULL
  used <- 0
  chunks <- list()
  at <- list()
  close_chunk <- function() {
    if (!is.null(parts)) {
      packed <- do.call(c, parts)
      name <- sprintf("lc_%03d.json", chunk)
      b64 <- gsub("[\r\n]", "", jsonlite::base64_enc(packed))   # base64_enc wraps its lines; JSON strings cannot hold them
      txt <- sprintf('{"encoding":"%s","bytes":%d,"data":"%s"}', ARTIFACT_LC_ENCODING, length(packed), b64)
      writeBin(charToRaw(txt), file.path(data_dir, name))
      parts <<- NULL
      chunks[[chunk]] <<- list(file = name, bytes = used)
    }
  }
  for (tic in names(by_star)) {
    i <- by_star[[tic]]
    need <- length(i) * 8
    if (text_size(need) > max_file_bytes) {
      cli::cli_abort("One star's light curve ({need} bytes) is over the per-file limit.")
    }
    if (is.null(parts) || used + need > chunk_bytes) {
      close_chunk()
      chunk <- chunk + 1L
      parts <- list()
      used <- 0
    }
    parts[[length(parts) + 1L]] <- writeBin(as.numeric(cad$time[i] - base), raw(), size = 4L, endian = "little")
    parts[[length(parts) + 1L]] <- writeBin(as.numeric(cad$flux[i]), raw(), size = 4L, endian = "little")
    at[[tic]] <- c(chunk - 1L, used, length(i))
    used <- used + need
  }
  close_chunk()
  index <- list(bin_minutes = bin_minutes, time_base = base, chunks = chunks, stars = at)
  artifact_write_json(index, file.path(data_dir, "lc_index.json"), auto_unbox = TRUE)
  list(index = index, files = data.frame(
    file = file.path("data", c(vapply(chunks, function(x) x$file, character(1)), "lc_index.json")),
    source_file = paste0(ARTIFACT_LC_BIN_SOURCE, ".parquet"),
    rows = c(rep(NA_real_, length(chunks)), length(at)), stringsAsFactors = FALSE),
    time_range = list(lo = min(cad$time), hi = max(cad$time)), n_stars = length(at))
}

# A chunk file's packed bytes (raw vector), checked against the byte count it states.
artifact_read_chunk <- function(path) {
  j <- jsonlite::read_json(path)
  if (!identical(j$encoding, ARTIFACT_LC_ENCODING)) {
    cli::cli_abort("{.file {basename(path)}} has encoding {.val {j$encoding}}, not {.val {ARTIFACT_LC_ENCODING}}.")
  }
  packed <- jsonlite::base64_dec(j$data)
  if (length(packed) != j$bytes) {
    cli::cli_abort("{.file {basename(path)}} decodes to {length(packed)} bytes; it says {j$bytes}.")
  }
  packed
}

# One star's packed light curve, read back the way the page reads it (the other
# end of artifact_pack_lightcurves; the browser code in lib/backend-snapshot.js
# does the same cut). Returns data.frame(time, flux).
artifact_read_star <- function(data_dir, tic) {
  index <- jsonlite::read_json(file.path(data_dir, "lc_index.json"))
  at <- index$stars[[as.character(tic)]]
  if (is.null(at)) {
    cli::cli_abort("TIC {tic} has no light curve in the packed files.")
  }
  chunk <- index$chunks[[at[[1]] + 1L]]
  packed <- artifact_read_chunk(file.path(data_dir, chunk$file))
  if (length(packed) != chunk$bytes) {
    cli::cli_abort("{.file {chunk$file}} decodes to {length(packed)} bytes; the index says {chunk$bytes}.")
  }
  rows <- at[[3]]
  from <- at[[2]]
  time <- readBin(packed[from + seq_len(rows * 4)], "numeric", n = rows, size = 4L, endian = "little")
  flux <- readBin(packed[from + rows * 4 + seq_len(rows * 4)], "numeric", n = rows, size = 4L, endian = "little")
  data.frame(time = index$time_base + time, flux = flux)
}

# Every star read back from the packed files against the source rows: the
# problems (empty = the packing is faithful). Tolerances are the float32 limits.
artifact_lightcurve_problems <- function(parquet_path, data_dir, time_tol = 1e-5, flux_rel_tol = 1e-6) {
  cad <- as.data.frame(nanoparquet::read_parquet(parquet_path, col_select = c("tic_id", "time", "flux")))
  index <- jsonlite::read_json(file.path(data_dir, "lc_index.json"))
  cad <- cad[cad$tic_id %in% as.numeric(names(index$stars)), , drop = FALSE]
  cad <- cad[order(cad$tic_id, cad$time), , drop = FALSE]
  p <- character()
  for (tic in names(index$stars)) {
    src <- cad[cad$tic_id == as.numeric(tic), , drop = FALSE]
    got <- artifact_read_star(data_dir, tic)
    if (nrow(got) != nrow(src)) {
      p <- c(p, sprintf("TIC %s: %d rows packed, %d in the source", tic, nrow(got), nrow(src)))
    } else if (any(abs(got$time - src$time) > time_tol)) {
      p <- c(p, sprintf("TIC %s: a time differs by more than %g d", tic, time_tol))
    } else if (any(abs(got$flux - src$flux) > flux_rel_tol * abs(src$flux) + 1e-12, na.rm = TRUE)) {
      p <- c(p, sprintf("TIC %s: a flux differs by more than %g (relative)", tic, flux_rel_tol))
    }
  }
  p
}

# ---- where the snapshot came from -----------------------------------------------------------
# The Hub's current commit and the checksum of each LFS file there. Each lookup
# says why it failed instead of failing the build: the answer goes into
# snapshot.json and the manifest as "could not be read", never silently as a value.
artifact_hub_state <- function(repo, timeout = 20) {
  old <- options(timeout = timeout)
  on.exit(options(old), add = TRUE)
  get <- function(url) {
    tryCatch(jsonlite::fromJSON(url), error = function(e) paste("could not be read:", conditionMessage(e)))
  }
  info <- get(sprintf("https://huggingface.co/api/datasets/%s", repo))
  tree <- get(sprintf("https://huggingface.co/api/datasets/%s/tree/main", repo))
  commit <- if (is.list(info) && is.character(info$sha)) info$sha else NA_character_
  oids <- NULL
  if (is.data.frame(tree) && is.data.frame(tree$lfs)) {
    oids <- stats::setNames(tree$lfs$oid, tree$path)
  }
  list(
    commit = commit, oids = oids,
    status = if (!is.na(commit)) "read" else if (is.character(info)) info else "could not be read: no commit in the answer"
  )
}

artifact_manifest <- function(root_dir, files, repo, hub, stage_manifest) {
  files$bytes <- as.numeric(file.size(file.path(root_dir, files$file)))
  files$sha256 <- vapply(file.path(root_dir, files$file), file_sha256, character(1), USE.NAMES = FALSE)
  commit <- if (is.na(hub$commit)) "unknown-commit" else substr(hub$commit, 1, 12)
  files$source <- sprintf("%s@%s:%s", repo, commit, files$source_file)
  files$source_sha256 <- stage_manifest$sha256[match(files$source_file, stage_manifest$file)]
  hub_oid <- if (is.null(hub$oids)) rep(NA_character_, nrow(files)) else unname(hub$oids[files$source_file])
  files$hub_match <- ifelse(is.na(hub_oid) | is.na(files$source_sha256), "unknown",
                            ifelse(hub_oid == files$source_sha256, "yes", "no"))
  files[, c("file", "bytes", "rows", "sha256", "source", "source_sha256", "hub_match")]
}

# ---- the page ---------------------------------------------------------------------------------
# The YAML front matter of a .qmd as a list (empty when it has none).
qmd_front_matter <- function(lines) {
  if (length(lines) == 0L || !identical(trimws(lines[1]), "---")) {
    return(list())
  }
  close <- which(trimws(lines[-1]) == "---")[1]
  if (is.na(close)) {
    cli::cli_abort("The front matter is not closed.")
  }
  if (close == 1L) list() else yaml::yaml.load(paste(lines[2:close], collapse = "\n"))
}

# A page .qmd as Quarto renders it: each `{{< include F >}}` line replaced by the lines of F (relative to `dir`,
# nested includes expanded the same way), then each `{{< meta key >}}` replaced by the page's front-matter value of
# `key`, with markdown backslash escapes removed (a value is markdown: `\'` keeps Quarto from curling the
# apostrophe). The six chart pages share their shell this way (dashboard/_page-*.qmd); the artifact and the checks
# read what Quarto reads.
qmd_expand <- function(lines, dir, meta = qmd_front_matter(lines), depth = 0L) {
  if (depth > 5L) {
    cli::cli_abort("Includes nest more than five deep; is one including itself?")
  }
  inc_re <- "^\\{\\{<\\s*include\\s+(\\S+)\\s*>\\}\\}\\s*$"
  out <- list()
  for (ln in lines) {
    if (grepl(inc_re, ln, perl = TRUE)) {
      path <- file.path(dir, sub(inc_re, "\\1", ln, perl = TRUE))
      if (!file.exists(path)) {
        cli::cli_abort("The included file {.path {path}} does not exist.")
      }
      out[[length(out) + 1L]] <- qmd_expand(readLines(path, warn = FALSE, encoding = "UTF-8"), dir, meta = NULL, depth = depth + 1L)
    } else {
      out[[length(out) + 1L]] <- ln
    }
  }
  out <- unlist(out)
  if (is.null(meta)) {
    return(out)   # an included file: the page that includes it fills the meta values
  }
  meta_re <- "\\{\\{<\\s*meta\\s+([A-Za-z0-9_-]+)\\s*>\\}\\}"
  for (key in unique(sub(meta_re, "\\1", unlist(regmatches(out, gregexpr(meta_re, out, perl = TRUE))), perl = TRUE))) {
    v <- meta[[key]]
    if (!is.character(v) || length(v) != 1L) {
      cli::cli_abort("The page's front matter has no text value {.field {key}}.")
    }
    # regmatches<- puts the value in literally (a gsub replacement would read its backslashes as escapes)
    m <- gregexpr(sprintf("\\{\\{<\\s*meta\\s+%s\\s*>\\}\\}", key), out, perl = TRUE)
    regmatches(out, m) <- lapply(regmatches(out, m), function(x) rep(gsub("\\\\(.)", "\\1", v), length(x)))
  }
  out
}

# Raw HTML a .qmd writes in its ```{=html} blocks (after qmd_expand(), a page has several), in order.
qmd_html_blocks <- function(lines) {
  start <- grep("^```\\s*\\{=html\\}", lines)
  if (length(start) == 0L) {
    cli::cli_abort("Expected at least one {.code {{=html}}} block, found none.")
  }
  unlist(lapply(start, function(s) {
    end <- s + which(trimws(lines[-seq_len(s)]) == "```")[1]
    if (is.na(end)) {
      cli::cli_abort("The {{=html}} block is not closed.")
    }
    if (end == s + 1L) character() else lines[(s + 1L):(end - 1L)]
  }))
}

# Pages in nav order, from the pill links of _nav.html: data.frame(page, label, internal).
artifact_nav <- function(nav_lines) {
  pill <- nav_lines[grepl('<a class="pill" href="[a-z]+\\.html"', nav_lines)]
  if (length(pill) == 0L) {
    cli::cli_abort("The nav has no pill links.")
  }
  stem <- sub('^.*<a class="pill" href="([a-z]+)\\.html".*$', "\\1", pill)
  data.frame(
    page = ifelse(stem == "index", "sector", stem),
    label = sub("^.*>([^<]+)</a>.*$", "\\1", pill),
    internal = grepl("data-internal", pill, fixed = TRUE), stringsAsFactors = FALSE)
}

# The nav with page links as fragments, a data-page on each pill.
artifact_nav_html <- function(nav_lines, nav) {
  html <- paste(nav_lines, collapse = "\n")
  html <- gsub('<a class="brand" href="index.html">', '<a class="brand" href="#sector">', html, fixed = TRUE)
  for (p in nav$page) {
    file <- if (p == "sector") "index.html" else paste0(p, ".html")
    html <- sub(sprintf('<a class="pill" href="%s"', file), sprintf('<a class="pill" data-page="%s" href="#%s"', p, p), html, fixed = TRUE)
  }
  html
}

# A page's markup with links to other pages as fragments and ids made unique to
# the page (every page body uses id "tabs" and "chips").
artifact_rewrite_page <- function(html, page, pages) {
  html <- gsub('href="glossary.html#term-', 'href="#term-', html, fixed = TRUE)
  for (p in pages) {
    file <- if (p == "sector") "index.html" else paste0(p, ".html")
    html <- gsub(sprintf('href="%s"', file), sprintf('href="#%s"', p), html, fixed = TRUE)
  }
  html <- gsub('id="tabs"', sprintf('id="tabs-%s"', page), html, fixed = TRUE)
  html <- gsub('id="chips"', sprintf('id="chips-%s"', page), html, fixed = TRUE)
  if (page == "star") {
    html <- sub(sprintf('<div id="chips-%s"', page), '<div id="picker-star"></div>\n  <div id="chips-star"', html, fixed = TRUE)
  }
  html
}

artifact_section <- function(page, body) {
  static <- if (page %in% ARTIFACT_NUMBER_EXEMPT_PAGES) ' data-static="1"' else ""   # written by the build: lib/artifact.js mounts nothing
  paste0('<section class="page" id="page-', page, '" data-page="', page, '"', static, ">\n", body, "\n</section>")
}

# Function name registered for each chart in REGISTRY (lib/charts.js): chart_name -> function.
# `lines` are the chart sources (chart_sources()), one after another.
artifact_registry_functions <- function(lines) {
  start <- grep("^export const REGISTRY = \\{", lines)
  end <- start + which(grepl("^\\};", lines[-seq_len(start)]))[1]
  body <- lines[(start + 1L):(end - 1L)]
  body <- body[grepl("^\\s*[a-z0-9_]+:", body)]
  stats::setNames(sub("^\\s*[a-z0-9_]+:\\s*([A-Za-z0-9_]+).*$", "\\1", body), sub("^\\s*([a-z0-9_]+):.*$", "\\1", body))
}

# Source text of a top-level function: from its `function name(` line to the next line starting with }.
artifact_function_body <- function(lines, name) {
  start <- grep(sprintf("^(async )?function %s\\(", name), lines)
  if (length(start) != 1L) {
    cli::cli_abort("Expected one function {.fn {name}} in the chart source, found {length(start)}.")
  }
  end <- start + which(grepl("^\\}", lines[-seq_len(start)]))[1]
  lines[start:end]
}

# term id -> the pages (in nav order) whose markup or charts link to it, as
# list(list(href, label), ...). A chart's terms are the gl() links in its renderer.
artifact_term_usage <- function(root, nav) {
  dir <- file.path(root, "dashboard")
  rd <- function(...) readLines(file.path(dir, ...), warn = FALSE)
  uses <- list()
  add <- function(page, ids) uses[[page]] <<- unique(c(uses[[page]], ids))
  qmd <- c(vapply(DASHBOARD_PAGES, function(p) p$file, character(1)), DASHBOARD_STATIC_PAGES)
  # a page that is only front matter and an include (the FAQ, the quiz) is read as Quarto reads it, with the include filled in
  for (pg in names(qmd)) add(pg, find_glossary_term_refs(if (pg %in% names(DASHBOARD_STATIC_PAGES)) qmd_expand(rd(qmd[[pg]]), dir) else rd(qmd[[pg]])))
  # the quiz builds its glossary links when it runs, from ids in quiz/quiz.json, so the terms it links are read from there
  quiz_json <- file.path(root, QUIZ_JSON_PATH)
  if (file.exists(quiz_json)) add("quiz", names(jsonlite::read_json(quiz_json)$terms))
  add("details", find_glossary_term_refs(rd("lib", "details.js")))
  charts <- unlist(lapply(chart_sources(dir), readLines, warn = FALSE))   # REGISTRY and the renderers, wherever they sit
  fn <- artifact_registry_functions(charts)
  cat <- read_catalogue(file.path(dir, "catalogue.csv"))
  for (i in seq_len(nrow(cat))) {
    add(cat$page[i], find_glossary_term_refs(artifact_function_body(charts, fn[[cat$chart_name[i]]])))
  }
  ids <- unique(unlist(uses))
  stats::setNames(lapply(ids, function(id) {
    pg <- nav$page[nav$page %in% names(uses) & vapply(nav$page, function(p) id %in% uses[[p]], logical(1))]
    lapply(pg, function(p) list(href = paste0("#", p), label = nav$label[nav$page == p]))
  }), ids)
}

# The head of index.html: _head.html with the stylesheet link replaced by the
# inlined CSS (and no favicon link, the host supplies its own).
artifact_head_html <- function(head_lines, css) {
  keep <- head_lines[!grepl('rel="icon"', head_lines, fixed = TRUE)]
  at <- grep('href="css/dashboard.css"', keep, fixed = TRUE)
  if (length(at) != 1L) {
    cli::cli_abort("_head.html must link css/dashboard.css exactly once.")
  }
  c(keep[seq_len(at - 1L)], "<style>", css, "</style>", keep[-seq_len(at)])
}

artifact_index_html <- function(root, g, ex, built_with) {
  dir <- file.path(root, "dashboard")
  rd <- function(...) readLines(file.path(dir, ...), warn = FALSE, encoding = "UTF-8")
  nav_lines <- rd("_nav.html")
  nav <- artifact_nav(nav_lines)
  usage <- artifact_term_usage(root, nav)
  body <- vapply(nav$page, function(p) {
    html <- if (p == "glossary") {
      glossary_fragment(g, ex, dashboard_links = FALSE, usage = usage)
    } else {
      file <- if (p %in% names(DASHBOARD_STATIC_PAGES)) DASHBOARD_STATIC_PAGES[[p]] else DASHBOARD_PAGES[[p]]$file
      paste(artifact_rewrite_page(qmd_html_blocks(qmd_expand(rd(file), dir)), p, nav$page), collapse = "\n")
    }
    artifact_section(p, html)
  }, character(1))
  css <- c(rd("css", "dashboard.css"), rd("css", "quiz.css"), rd("css", "artifact.css"))
  paste(c(
    sprintf("<title>%s</title>", ARTIFACT_TITLE),
    '<meta name="claude:viewport-fit-sides" content="cover">',
    sprintf('<meta name="generator" content="%s">', built_with),
    artifact_head_html(rd("_head.html"), css),
    '<div class="shell">',
    '<p class="eyebrow" id="eyebrow"></p>',
    artifact_nav_html(nav_lines, nav),
    "<main>", body, "</main>",
    "</div>",
    rd("_foot.html"),
    '<script src="lib/glossary-page.js" defer></script>',
    '<script src="lib/quiz-core.js" defer></script>',
    '<script src="lib/quiz.js" data-build="artifact" defer></script>',
    '<script type="module" src="lib/artifact.js"></script>',
    ""), collapse = "\n")
}

# Run-log rows for one artifact build (scripts/build_dashboard_artifact.R): seconds to build the folder, its size and
# seconds to check it. Stage "dashboard-artifact", the artifact's half of the two-builds cost (R/two_builds_cost.R,
# config.R DASHBOARD_COST); the site's half is stage "dashboard" (R/dashboard_build.R).
artifact_run_log_rows <- function(run, build_seconds, check_seconds, folder_bytes, git_sha, timestamp_utc) {
  mk <- function(step, secs, bout = NA_real_) {
    run_log_row("dashboard-artifact", run, step, n_stars = NA_integer_, n_workers = NA_integer_,
                seconds_sum = secs, bytes_out = bout, timestamp_utc = timestamp_utc, git_sha = git_sha)
  }
  dplyr::bind_rows(mk("artifact:build", build_seconds), mk("artifact:folder", NA_real_, bout = folder_bytes),
                   mk("artifact:checks", check_seconds))
}

# ---- the build -------------------------------------------------------------------------------------
artifact_js_files <- function(root) {
  setdiff(list.files(file.path(root, "dashboard", "lib"), pattern = "\\.js$"), names(ARTIFACT_UNSHIPPED_JS))
}

# Build the folder `out_dir` from the project files and the staged dataset in
# `stage_dir`. `hub` FALSE skips the Hub lookups (tests, no network). Returns the
# manifest; the checks are artifact_problems(), run by the script after the build.
build_dashboard_artifact <- function(root = ".", stage_dir = file.path(root, "data", "hf_stage"),
                                     out_dir = file.path(root, ARTIFACT_DIR), repo, bin_minutes,
                                     hub = TRUE, now = Sys.time(), forecast_tables = NULL) {
  if (basename(out_dir) != "_artifact") {
    cli::cli_abort("The output folder must be named {.file _artifact}: it is emptied and rebuilt.")
  }
  g <- read_glossary(file.path(root, GLOSSARY_TERMS_PATH))
  ex <- read_glossary_examples(file.path(root, GLOSSARY_EXAMPLES_PATH))
  assert_glossary(g, ex)
  stage_manifest <- read_hf_manifest(file.path(stage_dir, "MANIFEST.csv"))
  hub_state <- if (hub) artifact_hub_state(repo) else list(commit = NA_character_, oids = NULL, status = "not looked up (--no-hub)")

  unlink(out_dir, recursive = TRUE)             # a generated folder, rebuilt from its inputs
  data_dir <- file.path(out_dir, "data")
  dir.create(file.path(out_dir, "lib"), recursive = TRUE)
  file.copy(file.path(root, "dashboard", "lib", artifact_js_files(root)), file.path(out_dir, "lib"))
  file.copy(file.path(root, c(GLOSSARY_JSON_PATH, "dashboard/catalogue.csv")), out_dir)

  tables <- rbind(artifact_export_tables(stage_dir, data_dir), artifact_export_forecast_tables(forecast_tables, data_dir))
  stars <- as.data.frame(nanoparquet::read_parquet(file.path(stage_dir, "stars.parquet")))
  lc <- artifact_pack_lightcurves(file.path(stage_dir, paste0(ARTIFACT_LC_BIN_SOURCE, ".parquet")), data_dir,
                                  tics = stars$tic_id[!is.na(stars$cad_offset)], bin_minutes = bin_minutes)
  manifest <- artifact_manifest(out_dir, rbind(tables, lc$files), repo, hub_state, stage_manifest)
  manifest$source[manifest$file %in% file.path("data", paste0(ARTIFACT_FORECAST_TABLES, ".json"))] <- ARTIFACT_FORECAST_SOURCE
  utils::write.csv(manifest, file.path(data_dir, "MANIFEST.csv"), row.names = FALSE, na = "")

  artifact_write_json(list(
    taken_utc = format(now, "%Y-%m-%d %H:%M UTC", tz = "UTC"), repo = repo,
    project_version = read_version(root),
    hub_commit = if (is.na(hub_state$commit)) NULL else hub_state$commit, hub_status = hub_state$status,
    stage_manifest_sha256 = file_sha256(file.path(stage_dir, "MANIFEST.csv")),
    bin_minutes = bin_minutes, n_stars_lc = lc$n_stars, time_range = lc$time_range),
    file.path(data_dir, "snapshot.json"), auto_unbox = TRUE)

  built_with <- sprintf("scripts/build_dashboard_artifact.R, R %s", getRversion())
  write_text_utf8(file.path(out_dir, "index.html"), artifact_index_html(root, g, ex, built_with))
  manifest
}

# ---- checks ----------------------------------------------------------------------------------------
# Every check is a pure function over text or a folder and returns the problems
# (a character vector; empty = clean).

# A px font size outside the token that sets the base: such a size would not
# follow the text-size buttons. (The default itself is the token --fs-base.)
find_px_font_sizes <- function(css) {
  css <- gsub("(?s)/\\*.*?\\*/", "", paste(css, collapse = "\n"), perl = TRUE)
  decl <- regmatches(css, gregexpr("(?<![-\\w])font-size\\s*:\\s*[^;}]+", css, perl = TRUE))[[1]]
  decl[grepl("[0-9.]px\\b", decl)]
}

# `<style>` text of the built page.
artifact_page_css <- function(html) {
  html <- paste(html, collapse = "\n")
  m <- regmatches(html, gregexpr("(?s)<style>.*?</style>", html, perl = TRUE))[[1]]
  gsub("(?s)^<style>|</style>$", "", m, perl = TRUE)
}

artifact_markup_problems <- function(html) {
  html <- paste(html, collapse = "\n")
  p <- character()
  if (!grepl(sprintf("<title>%s</title>", ARTIFACT_TITLE), html, fixed = TRUE)) p <- c(p, "the page has no title of the agreed name")
  if (!grepl('<meta name="claude:viewport-fit-sides" content="cover">', html, fixed = TRUE)) p <- c(p, "the viewport-fit-sides meta is missing")
  for (tag in unique(tolower(regmatches(html, gregexpr("(?i)<!doctype\\b|</?(html|head|body)\\b", html, perl = TRUE))[[1]]))) {
    p <- c(p, paste("the page holds the document tag", tag, "(the host adds its own skeleton)"))
  }
  if (!grepl("padding-left:\\s*max\\(16px, env\\(safe-area-inset-left", html, perl = TRUE) ||
      !grepl("padding-right:\\s*max\\(16px, env\\(safe-area-inset-right", html, perl = TRUE)) {
    p <- c(p, "the outer wrapper has no safe-area side gutter")
  }
  for (pat in c("<iframe\\b", "\\bdownload\\s*=", "\\b(alert|confirm|prompt)\\(", "window\\.print\\(")) {
    if (grepl(pat, html, perl = TRUE)) p <- c(p, paste("the page uses a feature the host blocks:", pat))
  }
  p
}

# An id used twice in one document (every page body is merged into one).
artifact_duplicate_ids <- function(html) {
  html <- paste(html, collapse = "\n")
  html <- gsub("(?s)<script\\b.*?</script>|<style>.*?</style>", " ", html, perl = TRUE)
  ids <- sub('^id="(.*)"$', "\\1", regmatches(html, gregexpr('(?<=\\s)id="[^"]*"', html, perl = TRUE))[[1]])
  unique(ids[duplicated(ids)])
}

# Page links left in the old form, and fragments that point nowhere. `terms` are
# the glossary term ids, `pages` the page names.
artifact_link_problems <- function(html, pages, terms) {
  html <- paste(html, collapse = "\n")
  html <- gsub("(?s)<script\\b.*?</script>|<style>.*?</style>", " ", html, perl = TRUE)
  hrefs <- sub('^href="(.*)"$', "\\1", regmatches(html, gregexpr('(?<=\\s)href="[^"]*"', html, perl = TRUE))[[1]])
  ids <- sub('^id="(.*)"$', "\\1", regmatches(html, gregexpr('(?<=\\s)id="[^"]*"', html, perl = TRUE))[[1]])
  p <- character()
  for (h in unique(hrefs)) {
    if (grepl("^https?://", h)) next
    if (!startsWith(h, "#")) {
      p <- c(p, paste0("a link to a file, not a fragment: ", h))
    } else if (startsWith(h, "#term-")) {
      if (!substring(h, 2) %in% ids) p <- c(p, paste0("a glossary link with no entry: ", h))
    } else if (!substring(h, 2) %in% pages || !paste0("page-", substring(h, 2)) %in% ids) {
      p <- c(p, paste0("a page link with no page: ", h))
    }
  }
  for (t in setdiff(sub("^term-", "", ids[startsWith(ids, "term-")]), terms)) p <- c(p, paste0("an entry for a term not in glossary.json: ", t))
  p
}

# Absolute URLs in the shipped JavaScript: hosts that load code must be allowed;
# any other host must be listed as an outbound link with a reason; and a load call
# (fetch, import, importScripts, Worker) may only name an allowed host.
artifact_js_host_problems <- function(js_lines, load_hosts = ARTIFACT_LOAD_HOSTS, link_hosts = names(ARTIFACT_LINK_HOSTS)) {
  text <- paste(js_lines, collapse = "\n")
  text <- gsub("http://www.w3.org/[A-Za-z0-9/.]*", " ", text, perl = TRUE)   # XML namespace names, not addresses that are fetched
  urls <- regmatches(text, gregexpr("https?://[A-Za-z0-9.-]+", text))[[1]]
  hosts <- unique(sub("^https?://", "", urls))
  p <- character()
  for (h in setdiff(hosts, c(load_hosts, link_hosts))) p <- c(p, paste0("a host that is neither allowed for scripts nor listed as a link: ", h))
  calls <- regmatches(text, gregexpr("(fetch|import|importScripts|Worker)\\(\\s*[`\"']https?://[A-Za-z0-9.-]+", text, perl = TRUE))[[1]]
  for (h in setdiff(unique(sub("^.*https?://", "", calls)), load_hosts)) p <- c(p, paste0("a load call to a host that is not allowed: ", h))
  if (grepl("resolve/main|@duckdb", text)) p <- c(p, "the shipped code names the live data address or the database engine")
  p
}

# Relative imports that name a file the folder lacks. A dynamic import of an
# unshipped file is named unless it is listed in ARTIFACT_UNSHIPPED_JS with a reason.
artifact_import_problems <- function(lib_files, js_by_file, unshipped = names(ARTIFACT_UNSHIPPED_JS)) {
  p <- character()
  for (f in names(js_by_file)) {
    text <- paste(js_by_file[[f]], collapse = "\n")
    static <- sub('^.*"\\./(.*)"$', "\\1", regmatches(text, gregexpr('from\\s+"\\./[^"]+"', text, perl = TRUE))[[1]])
    dynamic <- sub('^.*"\\./(.*)"\\)$', "\\1", regmatches(text, gregexpr('import\\("\\./[^"]+"\\)', text, perl = TRUE))[[1]])
    for (m in setdiff(static, lib_files)) p <- c(p, sprintf("%s imports ./%s, which is not in the folder", f, m))
    for (m in setdiff(dynamic, c(lib_files, unshipped))) p <- c(p, sprintf("%s imports ./%s, which is not in the folder", f, m))
  }
  p
}

# Sizes against the publish limits, with the build's own margin.
artifact_size_problems <- function(dir, limits = ARTIFACT_LIMITS, margin = ARTIFACT_MARGIN) {
  files <- list.files(dir, recursive = TRUE, full.names = TRUE, all.files = TRUE)
  bytes <- file.size(files)
  text <- tolower(tools::file_ext(files)) %in% ARTIFACT_TEXT_EXT
  cap <- ifelse(text, limits$text_file_bytes, limits$binary_file_bytes) * margin
  p <- character()
  for (i in which(bytes > cap)) {
    p <- c(p, sprintf("%s is %.1f MB, over %.1f MB (the %s-file limit with margin)", sub(paste0("^", dir, "/?"), "", files[i]),
                      bytes[i] / 1e6, cap[i] / 1e6, if (text[i]) "text" else "binary"))
  }
  if (sum(bytes) > limits$total_bytes * margin) p <- c(p, sprintf("the folder is %.1f MB, over %.1f MB (the publish limit with margin)", sum(bytes) / 1e6, limits$total_bytes * margin / 1e6))
  if (length(files) > limits$files * margin) p <- c(p, sprintf("the folder has %d files, over %d (the publish limit with margin)", length(files), floor(limits$files * margin)))
  p
}

# Every file's extension is one the host serves (ARTIFACT_SERVED_EXT); a file with
# none, or an unlisted one, would be refused at publish time.
artifact_extension_problems <- function(dir, served = ARTIFACT_SERVED_EXT) {
  files <- list.files(dir, recursive = TRUE, all.files = TRUE)
  ext <- tolower(tools::file_ext(files))
  bad <- files[!ext %in% served]
  sprintf("%s: the host does not serve this file type (extension '%s')", bad, tolower(tools::file_ext(bad)))
}

# The manifest against the files: every data file listed with its bytes and
# checksum, no data file unlisted, and the table JSONs holding the rows the
# manifest says.
artifact_manifest_problems <- function(dir) {
  data_dir <- file.path(dir, "data")
  mf_path <- file.path(data_dir, "MANIFEST.csv")
  if (!file.exists(mf_path)) {
    return("data/MANIFEST.csv is missing")
  }
  mf <- utils::read.csv(mf_path, stringsAsFactors = FALSE, colClasses = c(sha256 = "character", source_sha256 = "character"))
  p <- character()
  for (i in seq_len(nrow(mf))) {
    f <- file.path(dir, mf$file[i])
    if (!file.exists(f)) {
      p <- c(p, paste("listed but absent:", mf$file[i]))
      next
    }
    if (file.size(f) != mf$bytes[i]) p <- c(p, paste("size differs from the manifest:", mf$file[i]))
    if (!identical(file_sha256(f), mf$sha256[i])) p <- c(p, paste("checksum differs from the manifest:", mf$file[i]))
    if (grepl("\\.json$", mf$file[i]) && !is.na(mf$rows[i]) && !grepl("lc_index", mf$file[i])) {
      n <- jsonlite::read_json(f)$n
      if (!identical(as.numeric(n), as.numeric(mf$rows[i]))) p <- c(p, paste("row count differs from the manifest:", mf$file[i]))
    }
  }
  on_disk <- file.path("data", setdiff(list.files(data_dir), c("MANIFEST.csv", "snapshot.json")))
  for (f in setdiff(on_disk, mf$file)) p <- c(p, paste("in data/ but not in the manifest:", f))
  p
}

# Everything checked about a built folder, as data.frame(check, file, detail) like
# check_dashboard(); zero rows = clean. `allow_path` is the label allow list
# (file.path(root, LABEL_ALLOW_PATH)), passed in because the folder may be built
# anywhere; a missing list is a problem row (the label check cannot run), not a
# skipped check.
artifact_problems <- function(dir, allow_path) {
  rows <- list()
  add <- function(check, file, detail) {
    for (d in detail) rows[[length(rows) + 1L]] <<- data.frame(check = check, file = file, detail = d, stringsAsFactors = FALSE)
  }
  label_allow <- if (file.exists(allow_path)) {
    read_label_allow(allow_path)
  } else {
    add("label allow list not found", "glossary", sprintf("%s: the check for labels without a glossary link did not run", allow_path))
    NULL
  }
  index <- file.path(dir, "index.html")
  if (!file.exists(index)) {
    # keep the rows found so far (a missing allow list), then the missing page
    add("page", "index.html", "not found: build the artifact first")
    return(do.call(rbind, rows))
  }
  html <- paste(readLines(index, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  lib <- file.path(dir, "lib")
  js <- stats::setNames(lapply(list.files(lib, pattern = "\\.js$", full.names = TRUE), readLines, warn = FALSE), list.files(lib, pattern = "\\.js$"))
  terms <- names(jsonlite::read_json(file.path(dir, "glossary.json"))$terms)
  nav_pages <- sub("^.*data-page=\"([a-z]+)\".*$", "\\1", regmatches(html, gregexpr('<a class="pill" data-page="[a-z]+"', html))[[1]])

  add("markup", "index.html", artifact_markup_problems(html))
  add("duplicate id", "index.html", artifact_duplicate_ids(html))
  add("link", "index.html", artifact_link_problems(html, nav_pages, terms))
  add("external host not allowed", "index.html", find_external_hosts(html))
  css <- artifact_page_css(html)
  add("css tokens", "index.html", css_token_problems(css))
  add("px font size", "index.html", find_px_font_sizes(css))
  add("type scale", "index.html", css_type_scale_problems(css))
  vis <- sub("(?s)^.*<main>(.*)</main>.*$", "\\1", html, perl = TRUE)
  # the glossary's worked examples hold computed numbers; every other page must have none typed
  parts <- strsplit(vis, '<section class="page" id="page-', fixed = TRUE)[[1]]
  exempt <- vapply(parts, function(x) any(startsWith(x, ARTIFACT_NUMBER_EXEMPT_PAGES)), logical(1))
  vis <- paste(parts[!exempt], collapse = '<section class="page" id="page-')
  h <- find_typed_numbers_qmd(c("```{=html}", strsplit(vis, "\n")[[1]], "```"))
  add("typed number in prose", "index.html", sprintf("line %d: %s", h$line, h$text))
  s <- find_stacked_cards(html)
  add("stacked cards", "index.html", sprintf("%s card at character %d", s$kind, s$at))
  add("page not in the page", "index.html", setdiff(c("sector", "star", "signal", "control", "predictions", "calibration", "faq", "quiz", "glossary", "details"), nav_pages))

  for (f in names(js)) {
    add("external host", file.path("lib", f), artifact_js_host_problems(js[[f]]))
    add("typed number in a sentence", file.path("lib", f), {
      h <- find_typed_numbers_js(js[[f]], DASHBOARD_NUMBER_ALLOW)
      sprintf("line %d: %s", h$line, h$text)
    })
    add("glossary term", file.path("lib", f), setdiff(unique(find_glossary_term_refs(js[[f]])), terms))
    if (!is.null(label_allow)) {
      h <- find_unlinked_labels(js[[f]], label_allow)
      add("label without a glossary link", file.path("lib", f), sprintf("line %d: %s", h$line, h$label))
    }
    code <- gsub("(?m)(?<![:\"'\\w])//.*$", " ", paste(js[[f]], collapse = "\n"), perl = TRUE)   # comments may name it
    if (!f %in% ARTIFACT_STORAGE_FILES && grepl("localStorage", code, fixed = TRUE)) {
      add("storage", file.path("lib", f), "localStorage is used outside the guarded modules")
    }
    pages_named <- sub('^.*"([a-z]+)".*$', "\\1", regmatches(paste(js[[f]], collapse = "\n"), gregexpr('links\\.page\\("[a-z]+"\\)', paste(js[[f]], collapse = "\n")))[[1]])
    add("link", file.path("lib", f), setdiff(pages_named, nav_pages))
  }
  add("import", "lib", artifact_import_problems(names(js), js))
  add("size", ".", artifact_size_problems(dir))
  add("file type not served", ".", artifact_extension_problems(dir))
  add("manifest", "data", artifact_manifest_problems(dir))
  if (length(rows) == 0) {
    return(data.frame(check = character(), file = character(), detail = character(), stringsAsFactors = FALSE))
  }
  do.call(rbind, rows)
}
