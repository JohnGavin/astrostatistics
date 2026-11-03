# Glossary link check (ISSUES.md #21). Requests each external reference URL in
# glossary/terms.yml and classes it as
#   reachable      a 2xx or 3xx final answer (redirects are followed)
#   broken         404 or 410, or a host name that does not exist
#   could not tell 401/403/429/5xx or another status, a timeout, a TLS or network
#                  error: the site may be fine, or may refuse a script; the
#                  reason is kept
# The check needs the network, so it is a script (scripts/check_glossary_links.R),
# not a pipeline target. No function here reads the global CONFIG.

GLOSSARY_LINK_USER_AGENT <- "tess-transit-search-linkcheck/1.0 (research project; polite link check, one request per address)"
GLOSSARY_LINK_TIMEOUT_S <- 20
GLOSSARY_LINK_PAUSE_S <- 0.5
# A host that must resolve for "this name does not exist" to mean the name, not our network.
GLOSSARY_LINK_CONTROL_HOST <- "www.wikipedia.org"
GLOSSARY_LINK_VERDICTS <- c("reachable", "broken", "could not tell")

# One row per distinct address: url, the label(s) it carries and the term ids that use it.
glossary_link_table <- function(g) {
  rows <- list()
  for (t in g$terms) {
    for (l in t$links) {
      rows[[length(rows) + 1L]] <- data.frame(url = l$url, label = l$label, term = t$id, stringsAsFactors = FALSE)
    }
  }
  all <- do.call(rbind, rows)
  urls <- unique(all$url)
  data.frame(
    url = urls,
    label = vapply(urls, function(u) paste(unique(all$label[all$url == u]), collapse = "; "), character(1)),
    terms = vapply(urls, function(u) paste(unique(all$term[all$url == u]), collapse = ";"), character(1)),
    stringsAsFactors = FALSE, row.names = NULL
  )
}

# One request. `method` is "HEAD" or "GET" (GET asks for the first kilobyte only).
# Returns list(status = integer or NA, error = message or NA, final_url = ...).
glossary_link_fetch <- function(url, method = "HEAD", timeout = GLOSSARY_LINK_TIMEOUT_S) {
  h <- curl::new_handle(followlocation = TRUE, maxredirs = 10L, timeout = timeout, connecttimeout = timeout,
                        useragent = GLOSSARY_LINK_USER_AGENT, nobody = identical(method, "HEAD"))
  if (identical(method, "GET")) curl::handle_setheaders(h, Range = "bytes=0-1023")
  res <- tryCatch(curl::curl_fetch_memory(url, handle = h), error = function(e) e)
  if (inherits(res, "error")) {
    return(list(status = NA_integer_, error = trimws(gsub("[[:space:]]+", " ", conditionMessage(res))), final_url = url))
  }
  list(status = as.integer(res$status_code), error = NA_character_, final_url = res$url)
}

# Does this host name exist? TRUE / FALSE, or NA when the control host does not
# resolve either (our network is down, so the question has no answer).
glossary_host_exists <- function(host, control = GLOSSARY_LINK_CONTROL_HOST) {
  if (is.null(curl::nslookup(control, error = FALSE))) {
    return(NA)
  }
  !is.null(curl::nslookup(host, error = FALSE))
}

# Pure: the verdict and reason for one answer. `host_exists` is TRUE/FALSE/NA and
# only read for a "could not resolve" error.
classify_link_answer <- function(status, error, host_exists = NA) {
  if (!is.na(error)) {
    if (grepl("resolve host", error, ignore.case = TRUE)) {
      if (identical(host_exists, FALSE)) {
        return(list(verdict = "broken", reason = "the host name does not exist (DNS lookup fails while a control host resolves)"))
      }
      return(list(verdict = "could not tell", reason = paste0("host name did not resolve, but ", if (is.na(host_exists)) "the control host did not either (network down?)" else "the name exists on a second lookup", ": ", error)))
    }
    return(list(verdict = "could not tell", reason = error))
  }
  if (is.na(status)) {
    return(list(verdict = "could not tell", reason = "no status and no error"))
  }
  if (status >= 200L && status < 400L) {
    return(list(verdict = "reachable", reason = paste0("HTTP ", status)))
  }
  if (status %in% c(404L, 410L)) {
    return(list(verdict = "broken", reason = paste0("HTTP ", status)))
  }
  note <- if (status %in% c(401L, 403L, 429L)) " (the site may refuse scripts or rate-limit)" else if (status >= 500L) " (server error)" else ""
  list(verdict = "could not tell", reason = paste0("HTTP ", status, note))
}

# Check one address: HEAD first, then a ranged GET unless HEAD already gave a
# definite answer (reachable, or broken by 404/410 or a missing host).
check_glossary_link <- function(url, fetch = glossary_link_fetch, host_exists = glossary_host_exists) {
  host <- sub("^https?://([^/:?#]+).*$", "\\1", url)
  judge <- function(ans) {
    he <- if (!is.na(ans$error) && grepl("resolve host", ans$error, ignore.case = TRUE)) host_exists(host) else NA
    classify_link_answer(ans$status, ans$error, he)
  }
  a <- fetch(url, "HEAD")
  v <- judge(a)
  method <- "HEAD"
  if (identical(v$verdict, "could not tell") && !(!is.na(a$error) && grepl("resolve host", a$error, ignore.case = TRUE))) {
    a <- fetch(url, "GET")
    v <- judge(a)
    method <- "GET"
  }
  data.frame(url = url, verdict = v$verdict, status = a$status, method = method, reason = v$reason,
             final_url = a$final_url, stringsAsFactors = FALSE)
}

check_glossary_links <- function(g, date = Sys.Date(), fetch = glossary_link_fetch,
                                 host_exists = glossary_host_exists, pause_s = GLOSSARY_LINK_PAUSE_S) {
  tab <- glossary_link_table(g)
  res <- vector("list", nrow(tab))
  for (i in seq_len(nrow(tab))) {
    if (i > 1L && pause_s > 0) Sys.sleep(pause_s)
    res[[i]] <- check_glossary_link(tab$url[i], fetch = fetch, host_exists = host_exists)
  }
  out <- cbind(date = format(date, "%Y-%m-%d"), tab[, c("url", "label", "terms")],
               do.call(rbind, res)[, c("verdict", "status", "method", "reason", "final_url")])
  rownames(out) <- NULL
  out
}

# 0 none broken and none could-not-tell; 1 any broken; 3 none broken, some could not tell.
glossary_link_exit_code <- function(results) {
  if (any(results$verdict == "broken")) {
    return(1L)
  }
  if (any(results$verdict == "could not tell")) {
    return(3L)
  }
  0L
}

glossary_link_csv_path <- function(date = Sys.Date(), dir = "plans") {
  file.path(dir, paste0("glossary_links_", format(date, "%Y-%m-%d"), ".csv"))
}
