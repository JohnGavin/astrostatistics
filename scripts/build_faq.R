# Build the FAQ page body, dashboard/_faq.md, from faq/faq.yml (the words) and faq/values.json (every number and sector fact,
# written by the faq_values_file target). Both dashboard builds read it, as they read dashboard/_glossary.md: the Quarto site
# through dashboard/faq.qmd, the single-page artifact through the same include (plans/0033-faq-page.md).
# Usage (inside the project's nix shell):
#   Rscript --vanilla scripts/build_faq.R [--check [--store <path to a _targets store>]]
# Without --check it writes dashboard/_faq.md and stops with every problem if the words and the values do not fit (an unknown or
# unused placeholder, a value with no source, a number typed in the words). --check writes nothing and has three outcomes:
#   0  the page is byte-identical to the build from the two files (and, with --store, faq/values.json equals the faq_values
#      target of that store)
#   1  it differs (stale): the message names the newer file
#   3  INDETERMINATE, with the reason: faq/values.json is missing or unreadable, or --store names no store, or the store's gate
#      fails (anything outside faq_*, cfg_faq and cheap cfg_* targets is outdated beyond the baseline faq/outdated_baseline.txt),
#      or faq_values is not built there. Never 0.
# 2 is a usage error.
args <- commandArgs(trailingOnly = TRUE)
store <- NULL
if ("--store" %in% args) {
  at <- match("--store", args)
  store <- args[at + 1L]
  args <- args[-c(at, at + 1L)]
}
if (length(setdiff(args, "--check")) > 0 || (!is.null(store) && is.na(store)) || (!is.null(store) && !"--check" %in% args)) {
  message("usage: build_faq.R [--check [--store <path>]]")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

if (!"--check" %in% args) {
  written <- build_faq_files(".")
  cat("FAQ page built:", written, "\n")
  quit(status = 0)
}

res <- faq_check_files(".")
cat(res$message, "\n")
if (res$code != 0L) {
  quit(status = res$code)
}
if (!is.null(store)) {
  if (!file.exists(file.path(store, "meta", "meta"))) {
    cat("INDETERMINATE: no _targets store at", store, "- faq/values.json was not compared with the targets\n")
    quit(status = 3L)
  }
  baseline_file <- file.path("faq", "outdated_baseline.txt")
  if (!file.exists(baseline_file)) {
    cat("INDETERMINATE:", baseline_file, "is missing, so the outdated gate cannot be applied\n")
    quit(status = 3L)
  }
  now <- targets::tar_outdated(names = tidyselect::starts_with("faq"), store = store, script = "_targets.R", callr_function = NULL)
  bad <- faq_gate_problems(now, readLines(baseline_file), always = c("forecast_history_code", "forecast_db"))
  if (length(bad) > 0L) {
    cat("INDETERMINATE: the outdated gate fails; outside faq_*, cfg_faq and cheap cfg_* targets:", paste(bad, collapse = ", "), "\n")
    quit(status = 3L)
  }
  built <- tryCatch(targets::tar_read(faq_values, store = store), error = function(e) e)
  if (inherits(built, "error")) {
    cat("INDETERMINATE: faq_values cannot be read from the store:", conditionMessage(built), "\n")
    quit(status = 3L)
  }
  on_disk <- faq_read_values(FAQ_VALUES_PATH)
  commit <- on_disk$scalars$commit_at_rebuild$value
  same <- identical(faq_values_json(built, if (is.null(commit)) NA_character_ else commit),
                    rawToChar(readBin(FAQ_VALUES_PATH, "raw", file.size(FAQ_VALUES_PATH))))
  if (!same) {
    cat("faq/values.json differs from the faq_values target of", store, "- run the faq_values_file target\n")
    quit(status = 1L)
  }
  cat("faq/values.json equals the faq_values target of", store, "\n")
}
quit(status = 0L)
