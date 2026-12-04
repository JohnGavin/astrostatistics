# The guard of the GitHub Actions shard pilot (plans/0038-actions-shard-pilot.md). The pilot writes to a NEW public
# dataset, in one folder per run under a pilot root; this file is the code that refuses anything else, before any
# request or write: the production dataset, an empty prefix, a prefix outside the pilot root, a prefix that equals,
# contains or lies inside a folder the project already publishes or reads, and (in preflight) a prefix that is
# already on the Hub or a Hub that cannot say. No function here reads CONFIG: the scripts pass the settings in.
# The one network call is `hub_fn`, which tests replace with a fake.

# Every prefix the project publishes or reads, derived (never typed) from two places: the `hf_prefix` and
# `hf_source_prefix` of every config object in `configs` (a named list of config lists), and every `ccd/...`
# path literal in the text of `code_files`. A match on a local path such as data/ccd/... only adds a prefix,
# which can only make the guard refuse more, never less.
pilot_published_prefixes <- function(configs, code_files) {
  from_config <- unlist(lapply(configs, function(cfg) {
    c(cfg[["hf_prefix"]], cfg[["hf_source_prefix"]])
  }), use.names = FALSE)
  files <- code_files[file.exists(code_files) & !dir.exists(code_files)]
  dirs <- code_files[dir.exists(code_files)]
  files <- c(files, unlist(lapply(dirs, list.files, pattern = "\\.(R|sh|qmd|yml|yaml)$", recursive = TRUE, full.names = TRUE)))
  from_code <- unlist(lapply(files, function(f) {
    txt <- readLines(f, warn = FALSE)
    m <- regmatches(txt, gregexpr("ccd/[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*", txt))
    unlist(m, use.names = FALSE)
  }), use.names = FALSE)
  out <- unique(c(from_config, from_code))
  sort(out[!is.na(out) & nzchar(out)])
}

# The dataset names of every config object: the repositories the pilot must never write to.
pilot_production_repos <- function(configs) {
  sort(unique(unlist(lapply(configs, function(cfg) cfg[["hf_repo"]]), use.names = FALSE)))
}

# The published prefixes that `prefix` equals, contains or lies inside.
pilot_prefix_conflicts <- function(prefix, published) {
  published[published == prefix |
              startsWith(prefix, paste0(published, "/")) |
              startsWith(published, paste0(prefix, "/"))]
}

# A run label: lower case letters, digits and hyphens, 1 to 24 characters, not starting with a hyphen.
pilot_label_ok <- function(label) {
  is.character(label) && length(label) == 1L && !is.na(label) && grepl("^[a-z0-9][a-z0-9-]{0,23}$", label)
}

# The folder of one run: <root>/s<sector>-cam<camera>-ccd<ccd>-<label>.
pilot_prefix_for <- function(sector, camera, ccd, label, root) {
  if (!pilot_label_ok(label)) {
    cli::cli_abort(c("x" = "The run label {.val {label}} is not allowed.",
                     "i" = "Use lower case letters, digits and hyphens, at most 24, not starting with a hyphen."))
  }
  sprintf("%s/s%04d-cam%d-ccd%d-%s", root, as.integer(sector), as.integer(camera), as.integer(ccd), label)
}

# HTTP status of one Hub API path under /api/datasets/ (the repo, or <repo>/tree/main/<prefix>): the code, or NA
# when no answer came; that NA carries the failure's message in attr(, "reason"). Reads only; no token is sent.
# `get_fn(url)` is replaceable for tests.
pilot_hub_status <- function(path, api = "https://huggingface.co/api/datasets",
                             get_fn = function(url) {
                               h <- curl::new_handle(followlocation = TRUE, connecttimeout = 30, timeout = 60)
                               as.integer(curl::curl_fetch_memory(url, h)$status_code)
                             }) {
  tryCatch(as.integer(get_fn(paste0(api, "/", path))),
           error = function(e) structure(NA_integer_, reason = conditionMessage(e)))
}

# One answer of `hub_fn(path)` as list(code, reason): the status when it is one whole number, else NA and why (the
# function failed, with its message; returned an NA, with the reason it carried; or returned something else).
pilot_hub_answer <- function(hub_fn, path) {
  r <- tryCatch(hub_fn(path), error = function(e) structure(NA_integer_, reason = conditionMessage(e)))
  reason <- attr(r, "reason", exact = TRUE)
  if (!is.numeric(r) || length(r) != 1L) {
    return(list(code = NA_integer_, reason = "the Hub function returned something that is not one status code"))
  }
  code <- as.integer(r)
  if (is.na(code)) {
    return(list(code = NA_integer_, reason = if (is.character(reason) && length(reason) == 1L) pilot_short(reason) else "no answer"))
  }
  list(code = code, reason = "")
}

# A message on one line, cut to 200 characters.
pilot_short <- function(msg) {
  msg <- gsub("[[:space:]]+", " ", msg)
  if (nchar(msg) > 200L) paste0(substr(msg, 1L, 197L), "...") else msg
}

# The reason of a Hub question that could not be answered (a code other than 200 and 404, or none).
pilot_hub_unsure <- function(what, ans) {
  paste0("the Hub could not say whether the ", what, " exists (HTTP ", if (is.na(ans$code)) "none" else ans$code,
         if (nzchar(ans$reason)) paste0(": ", ans$reason),
         if (!is.na(ans$code) && ans$code %in% c(401L, 403L)) "; is the dataset public?", ")")
}

# The guard. Returns list(state, reasons): state is "PASS", "REFUSE" (a rule is broken: never write) or
# "INDETERMINATE" (the Hub could not say: not a pass). A REFUSE outranks an INDETERMINATE. `mode = "shard"`
# applies the static rules only (the first shard to upload creates the prefix and the others append to it, and
# upload_hf.sh still refuses any single path that exists); `mode = "preflight"` also asks the Hub, through
# `hub_fn(path)` returning an HTTP status or NA, whether the dataset exists and the prefix is still absent.
pilot_guard_check <- function(repo, prefix, root, production_repos, published, mode = c("shard", "preflight"),
                              hub_fn = NULL) {
  mode <- match.arg(mode)
  refuse <- character()
  unsure <- character()
  repo_ok <- is.character(repo) && length(repo) == 1L && !is.na(repo) && grepl("^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$", repo)
  if (!repo_ok) {
    refuse <- c(refuse, "the pilot dataset is not set (expected owner/name)")
  } else if (repo %in% production_repos) {
    refuse <- c(refuse, paste0("the pilot dataset is a production dataset: ", repo))
  }
  prefix_ok <- is.character(prefix) && length(prefix) == 1L && !is.na(prefix) && nzchar(prefix) &&
    startsWith(prefix, paste0(root, "/")) &&
    grepl("^[a-z0-9][a-z0-9._-]*$", substring(prefix, nchar(root) + 2L))
  if (!prefix_ok) {
    refuse <- c(refuse, paste0("the prefix does not match ", root, "/<one folder of letters, digits, . _ ->: '",
                               if (is.character(prefix) && length(prefix) == 1L) prefix else "", "'"))
  } else {
    hit <- pilot_prefix_conflicts(prefix, published)
    if (length(hit) > 0L) {
      refuse <- c(refuse, paste0("the prefix equals, contains or lies inside a published folder: ",
                                 paste(utils::head(hit, 3L), collapse = ", ")))
    }
  }
  if (mode == "preflight" && length(refuse) == 0L) {
    if (is.null(hub_fn)) {
      unsure <- c(unsure, "no Hub function was given, so the dataset and the prefix could not be checked")
    } else {
      repo_ans <- pilot_hub_answer(hub_fn, repo)
      if (is.na(repo_ans$code) || !repo_ans$code %in% c(200L, 404L)) {
        unsure <- c(unsure, pilot_hub_unsure("dataset", repo_ans))
      } else if (repo_ans$code == 404L) {
        refuse <- c(refuse, "the pilot dataset does not exist on the Hub: create it (public) first")
      } else {
        ans <- pilot_hub_answer(hub_fn, paste0(repo, "/tree/main/", prefix))
        if (is.na(ans$code) || !ans$code %in% c(200L, 404L)) {
          unsure <- c(unsure, pilot_hub_unsure("prefix", ans))
        } else if (ans$code == 200L) {
          refuse <- c(refuse, paste0("the prefix already exists on the Hub: ", prefix, " (use a new run label)"))
        }
      }
    }
  }
  state <- if (length(refuse) > 0L) "REFUSE" else if (length(unsure) > 0L) "INDETERMINATE" else "PASS"
  list(state = state, reasons = c(refuse, unsure))
}

# The guard of one run, built the same way by every script: the production datasets and the published folders are
# derived from `configs` (a named list of config lists) and the text of the code files in `code_paths`, the dataset,
# prefix root and the rest from `cfg` (a CONFIG_PILOT-like list). `hub_fn` is used in preflight mode only.
pilot_guard_run <- function(cfg, prefix, configs, code_paths, mode = c("shard", "preflight"), hub_fn = NULL) {
  mode <- match.arg(mode)
  pilot_guard_check(cfg$pilot_hf_repo, prefix, cfg$pilot_prefix_root, pilot_production_repos(configs),
                    pilot_published_prefixes(configs, code_paths), mode = mode, hub_fn = hub_fn)
}

# Print the guard's reasons, one per line, each behind its state (REFUSE or INDETERMINATE). A script then exits 3.
pilot_guard_report <- function(result) {
  for (r in result$reasons) cat(result$state, ": ", r, "\n", sep = "")
  invisible(result)
}
