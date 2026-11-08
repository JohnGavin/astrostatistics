# Where does the one-star read from Hugging Face spend its time? (plan 0007,
# "Read-time diagnosis"). For one star on each cadence file this runs the same
# query through three URL forms and a few DuckDB cache settings, logs every HTTP
# request DuckDB makes (CALL enable_logging('HTTP')), and reports requests,
# body bytes and the time split into head / footer / data requests. It also
# times the redirect hop with curl. Reads the network; writes nothing to
# Hugging Face.
#
# Usage (any working directory):
#   Rscript --vanilla scripts/archive/diagnose_hf_read.R [tic_id] [reps]
# Defaults: tic_id 201374538, reps 3. Medians over reps are reported.
# Exit codes: 0 done, 2 usage (also: project root not found), 3 INDETERMINATE
# (a read or probe failed; successful cells are still written).
# Outputs: plans/hf_read_diagnosis.csv and plans/hf_read_hops.csv (committed,
# small), and rows in the run log (stage "1c-hf", run "diagnose-<UTC>").
# ASTRO_DIAG_NOLOG=1 skips the CSV and run-log writes.
args <- commandArgs(trailingOnly = TRUE)
if (length(args) > 2 || (length(args) >= 1 && !grepl("^[0-9]+$", args[1])) ||
    (length(args) == 2 && !grepl("^[1-9][0-9]*$", args[2]))) {
  message("usage: diagnose_hf_read.R [tic_id] [reps]")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
if (!file.exists(file.path(root, "config.R"))) {
  cli::cli_alert_danger("diagnose_hf_read.R: no config.R in the project root {.path {root}}")
  quit(status = 2)
}
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

tic <- if (length(args) >= 1) as.numeric(args[1]) else 201374538
reps <- if (length(args) >= 2) as.integer(args[2]) else 3L
repo <- CONFIG$hf_repo
resolve_base <- paste0("https://huggingface.co/datasets/", repo, "/resolve/main/")
files <- c(full = "cadences.parquet", min10 = "cadences_10min.parquet")

# --- helpers that touch the network --------------------------------------

# The signed CDN URL a resolve URL redirects to (one hop, not followed).
resolve_cdn <- function(url) {
  r <- processx::run("curl", c("-s", "--max-redirs", "0", "-o", "/dev/null",
                               "-w", "%{redirect_url}", url),
                     error_on_status = FALSE)
  if (r$status != 0 || !grepl("^https://", r$stdout)) {
    cli::cli_abort(c("x" = "No redirect target found for {.url {url}} (curl exit {r$status})."))
  }
  r$stdout
}

url_for <- function(form, file) {
  switch(form,
    hf = paste0("hf://datasets/", repo, "/", file),
    https = paste0(resolve_base, file),
    cdn = resolve_cdn(paste0(resolve_base, file)),
    cli::cli_abort("Unknown URL form {.val {form}}.")
  )
}

read_http_log <- function(con) {
  DBI::dbGetQuery(con, paste(
    "SELECT request.type AS type, epoch_us(request.start_time) / 1e6 AS start_s,",
    "request.duration_ms AS duration_ms, request.headers['Range'] AS range,",
    "response.headers['content-length'] AS content_length,",
    "response.headers['content-range'] AS content_range,",
    "response.status AS status FROM duckdb_logs_parsed('HTTP')"))
}

set_setting <- function(con, name, value) {
  DBI::dbExecute(con, sprintf("SET %s = %s", name, value))
  got <- DBI::dbGetQuery(con, sprintf("SELECT current_setting('%s') AS v", name))$v
  if (!identical(tolower(as.character(got)), tolower(value))) {
    cli::cli_abort(c("x" = "Setting {.field {name}} is {.val {got}}, not {.val {value}}."))
  }
}

new_connection <- function(setting) {
  con <- DBI::dbConnect(duckdb::duckdb())
  duckdb_enable_httpfs(con)
  if (setting %in% c("meta_cache", "meta_obj_cache")) {
    set_setting(con, "enable_http_metadata_cache", "true")
  }
  if (setting == "meta_obj_cache") set_setting(con, "enable_object_cache", "true")
  DBI::dbExecute(con, "CALL enable_logging('HTTP')")
  con
}

# One timed query with its request log summarised.
timed_query <- function(con, sql) {
  DBI::dbExecute(con, "CALL truncate_duckdb_logs()")
  t0 <- proc.time()[["elapsed"]]
  res <- DBI::dbGetQuery(con, sql)
  wall <- proc.time()[["elapsed"]] - t0
  if (nrow(res) == 0) {
    cli::cli_abort(c("x" = "The query returned no rows, so its time means nothing.",
                     "i" = "{.code {sql}}"))
  }
  tab <- diag_classify(read_http_log(con))
  cbind(data.frame(rows = nrow(res)), diag_summarise(tab, wall), attr_tab = I(list(tab)))
}

# --- the other star: the next tic_id present in the 10-minute file ---------
ids_con <- new_connection("default")
ids <- hf_capture(function() {
  DBI::dbGetQuery(ids_con, sprintf(
    "SELECT DISTINCT tic_id FROM read_parquet(%s) ORDER BY tic_id",
    sql_quote(paste0(resolve_base, files[["min10"]]))))$tic_id
})
DBI::dbDisconnect(ids_con, shutdown = TRUE)
if (!is.null(ids$error)) {
  message("INDETERMINATE: cannot list stars in the hosted file: ", short_msg(ids$error))
  quit(status = 3)
}
if (!(tic %in% ids$value)) {
  message("INDETERMINATE: tic_id ", format(tic, scientific = FALSE),
          " has no rows in the hosted 10-minute file")
  quit(status = 3)
}
pos <- match(tic, ids$value)
other <- ids$value[if (pos < length(ids$value)) pos + 1L else pos - 1L]
# A star far down the sorted file, so in a different row group from `tic`.
far <- ids$value[if (pos > length(ids$value) / 2) max(1L, round(0.1 * length(ids$value)))
                 else round(0.9 * length(ids$value))]

# --- the grid ---------------------------------------------------------------
grid <- expand.grid(
  combo = seq_len(6), file = names(files), rep = seq_len(reps),
  stringsAsFactors = FALSE
)
combos <- data.frame(
  form = c("hf", "https", "cdn", "hf", "https", "https"),
  setting = c("default", "default", "default", "meta_cache", "meta_cache", "meta_obj_cache"),
  stringsAsFactors = FALSE
)
grid$form <- combos$form[grid$combo]
grid$setting <- combos$setting[grid$combo]

queries <- list(
  cold = tic,         # first query on a fresh connection
  repeat_same = tic,  # the same query again on that connection
  other_star = other, # the next star in the file (likely the same row group)
  far_star = far      # a star far away in the file (a different row group)
)

errors <- character()
runs <- list()
all_requests <- list()
for (i in seq_len(nrow(grid))) {
  g <- grid[i, ]
  cat(sprintf("PROGRESS: %d/%d %s %s %s rep %d\n", i, nrow(grid), g$form, g$file, g$setting, g$rep))
  out <- hf_capture(function() {
    url <- url_for(g$form, files[[g$file]])
    con <- new_connection(g$setting)
    on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
    lapply(names(queries), function(q) {
      r <- timed_query(con, sprintf("SELECT * FROM read_parquet(%s) WHERE tic_id = %.0f",
                                    sql_quote(url), queries[[q]]))
      tab <- r$attr_tab[[1]]
      r$attr_tab <- NULL
      tab$query <- rep(q, nrow(tab))
      list(row = cbind(data.frame(form = g$form, file = g$file, setting = g$setting,
                                  rep = g$rep, query = q), r),
           requests = if (nrow(tab) > 0) {
             cbind(data.frame(form = g$form, file = g$file, setting = g$setting, rep = g$rep), tab)
           })
    })
  })
  if (!is.null(out$error)) {
    errors <- c(errors, sprintf("%s %s %s rep %d: %s", g$form, g$file, g$setting, g$rep,
                                short_msg(out$error)))
    next
  }
  for (x in out$value) {
    runs[[length(runs) + 1L]] <- x$row
    all_requests[[length(all_requests) + 1L]] <- x$requests
  }
}
if (length(runs) == 0) {
  message("INDETERMINATE: no run succeeded; first error: ", errors[1])
  quit(status = 3)
}
runs <- do.call(rbind, runs)
requests <- do.call(rbind, all_requests)

num_cols <- c("rows", "n_requests", "n_head", "n_footer", "n_data", "bytes", "request_s",
              "head_s", "footer_s", "data_s", "span_s", "wall_s", "outside_s")
med <- diag_medians(runs, c("form", "file", "setting", "query"), num_cols)
# TRUE = every repeat had its requests strictly one after another; NA = no
# repeat made two or more requests, so nothing can be said.
seq_ok <- stats::aggregate(sequential ~ form + file + setting + query, data = runs,
                           FUN = function(x) if (all(is.na(x))) NA else all(x %in% TRUE | is.na(x)),
                           na.action = stats::na.pass)
med <- merge(med, seq_ok, by = c("form", "file", "setting", "query"), sort = FALSE)
med$query <- factor(med$query, levels = names(queries))
med <- med[order(med$file, med$form, med$setting, med$query), ]
med$query <- as.character(med$query)

options(width = 200)
cat("\n== DuckDB requests per query (median of", reps, "runs; seconds) ==\n")
print(transform(med[, c("form", "file", "setting", "query", "n_requests", "n_head", "n_footer",
                        "n_data", "bytes", "head_s", "footer_s", "data_s", "wall_s",
                        "outside_s", "sequential", "reps")],
                bytes = round(bytes), head_s = round(head_s, 3), footer_s = round(footer_s, 3),
                data_s = round(data_s, 3), wall_s = round(wall_s, 3),
                outside_s = round(outside_s, 3)), row.names = FALSE)

# --- request time against request size (cold queries, default setting) -----
cold <- requests[requests$query == "cold", ]
fit_rows <- lapply(split(cold, list(cold$form, cold$file)), function(d) {
  d <- d[d$setting == "default", ]
  f <- diag_latency_fit(d)
  data.frame(form = d$form[1], file = d$file[1], state = f$state, n_gets = f$n,
             intercept_s = if (f$state == "MEASURED") f$intercept_s else NA_real_,
             slope_s_per_mb = if (f$state == "MEASURED") f$slope_s_per_mb else NA_real_,
             median_get_s = if (f$state == "MEASURED") f$median_duration_s else NA_real_,
             median_get_bytes = if (f$state == "MEASURED") f$median_bytes else NA_real_)
})
cat("\n== duration ~ bytes over GET requests of cold queries (pooled reps) ==\n")
print(do.call(rbind, fit_rows), row.names = FALSE, digits = 3)
cat("\n== all request durations (cold, hf, full file, default): bytes and seconds ==\n")
ex <- cold[cold$form == "hf" & cold$file == "full" & cold$setting == "default" & cold$rep == 1, ]
print(ex[order(ex$start_s), c("role", "bytes", "duration_s")], row.names = FALSE, digits = 3)

# --- the redirect hop, with curl ---------------------------------------------
curl_fmt <- paste("code=%{http_code} connect=%{time_connect} tls=%{time_appconnect}",
                  "ttfb=%{time_starttransfer} total=%{time_total}",
                  "redirects=%{num_redirects} bytes=%{size_download}\n")
curl_lines <- function(urls) {
  a <- c("-s", "--max-redirs", "0", "-H", "Range: bytes=0-99", "-w", curl_fmt,
         unlist(lapply(urls, function(u) c("-o", "/dev/null", u))))
  r <- processx::run("curl", a, error_on_status = FALSE)
  if (r$status != 0) {
    cli::cli_abort(c("x" = "curl exited {r$status} for {.url {urls[1]}}."))
  }
  lines <- strsplit(trimws(r$stdout), "\n", fixed = TRUE)[[1]]
  t(vapply(lines, diag_parse_curl_w, numeric(length(CURL_FIELDS))))
}
hop_out <- hf_capture(function() {
  rows <- list()
  for (rep in seq_len(reps)) {
    res <- paste0(resolve_base, files[["min10"]])
    cdn <- resolve_cdn(res)
    add <- function(probe, m) {
      rows[[length(rows) + 1L]] <<- cbind(data.frame(probe = probe, rep = rep), as.data.frame(m))
    }
    add("resolve_302_fresh", curl_lines(res))
    add("cdn_206_fresh", curl_lines(cdn))
    two <- curl_lines(c(cdn, cdn))
    add("cdn_206_reused", two[2, , drop = FALSE])
    twor <- curl_lines(c(res, res))
    add("resolve_302_reused", twor[2, , drop = FALSE])
  }
  do.call(rbind, rows)
})
hops <- NULL
if (!is.null(hop_out$error)) {
  errors <- c(errors, paste("curl hop probe:", short_msg(hop_out$error)))
} else {
  hops <- diag_medians(hop_out$value, "probe", c("code", "connect", "tls", "ttfb", "total"))
  hops <- hops[match(c("resolve_302_fresh", "resolve_302_reused", "cdn_206_fresh",
                       "cdn_206_reused"), hops$probe), ]
  cat("\n== curl, Range 0-99, one hop not followed (median seconds; reused = 2nd request on the same connection) ==\n")
  print(hops, row.names = FALSE, digits = 3)
}

# --- write -------------------------------------------------------------------
if (!identical(Sys.getenv("ASTRO_DIAG_NOLOG"), "1")) {
  utils::write.csv(med, file.path("plans", "hf_read_diagnosis.csv"), row.names = FALSE, na = "")
  if (!is.null(hops)) {
    utils::write.csv(hops, file.path("plans", "hf_read_hops.csv"), row.names = FALSE, na = "")
  }
  sha <- system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE)
  if (!is.null(attr(sha, "status"))) sha <- NA_character_
  now <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  run <- format(Sys.time(), "diagnose-%Y%m%dT%H%M%S", tz = "UTC")
  rows <- dplyr::bind_rows(lapply(seq_len(nrow(med)), function(i) {
    run_log_row("1c-hf", run,
                sprintf("diag:%s:%s:%s:%s", med$form[i], med$file[i], med$setting[i], med$query[i]),
                1L, NA_integer_, med$wall_s[i], bytes_in = med$bytes[i],
                timestamp_utc = now, git_sha = sha)
  }))
  append_run_log(rows, CONFIG$run_log_csv, CONFIG$data_dir)
  cat("run log: appended", nrow(rows), "rows for 1c-hf /", run, "\n")
}

if (length(errors) > 0) {
  message("INDETERMINATE for ", length(errors), " cell(s):\n", paste(errors, collapse = "\n"))
  quit(status = 3)
}
quit(status = 0)
