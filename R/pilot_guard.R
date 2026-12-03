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
# when no answer came. Reads only; no token is sent. `get_fn(url)` is replaceable for tests.
pilot_hub_status <- function(path, api = "https://huggingface.co/api/datasets",
                             get_fn = function(url) {
                               h <- curl::new_handle(followlocation = TRUE, connecttimeout = 30, timeout = 60)
                               as.integer(curl::curl_fetch_memory(url, h)$status_code)
                             }) {
  tryCatch(as.integer(get_fn(paste0(api, "/", path))), error = function(e) NA_integer_)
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
      ask <- function(path) tryCatch(as.integer(hub_fn(path)), error = function(e) NA_integer_)
      repo_code <- ask(repo)
      if (is.na(repo_code) || !repo_code %in% c(200L, 404L)) {
        unsure <- c(unsure, paste0("the Hub could not say whether the dataset exists (HTTP ",
                                   if (is.na(repo_code)) "none" else repo_code, ")"))
      } else if (repo_code == 404L) {
        refuse <- c(refuse, "the pilot dataset does not exist on the Hub: create it (public) first")
      } else {
        code <- ask(paste0(repo, "/tree/main/", prefix))
        if (is.na(code) || !code %in% c(200L, 404L)) {
          unsure <- c(unsure, paste0("the Hub could not say whether the prefix exists (HTTP ",
                                     if (is.na(code)) "none" else code, ")"))
        } else if (code == 200L) {
          refuse <- c(refuse, paste0("the prefix already exists on the Hub: ", prefix, " (use a new run label)"))
        }
      }
    }
  }
  state <- if (length(refuse) > 0L) "REFUSE" else if (length(unsure) > 0L) "INDETERMINATE" else "PASS"
  list(state = state, reasons = c(refuse, unsure))
}

# Abort unless the guard passed. The classes let a script map them to its exit code (3 for both).
pilot_assert_guard <- function(result) {
  if (identical(result$state, "PASS")) {
    return(invisible(result))
  }
  cls <- if (identical(result$state, "REFUSE")) "pilot_guard_refused" else "pilot_guard_indeterminate"
  head <- if (cls == "pilot_guard_refused") {
    "The pilot guard refuses this write."
  } else {
    "The pilot guard could not decide, so it does not allow this write."
  }
  # a reason may hold a user-supplied prefix: braces are doubled so cli does not read them as markup
  reasons <- gsub("}", "}}", gsub("{", "{{", result$reasons, fixed = TRUE), fixed = TRUE)
  cli::cli_abort(c("x" = head, stats::setNames(reasons, rep("i", length(reasons)))), class = cls)
}
