# Two checks on the glossary's links.
# 1. Offline, first: every technical label a page shows (column heads, chips, legend
#    entries in dashboard/lib/*.js, tab labels in dashboard/catalogue.csv) carries a
#    glossary term, or is in glossary/label_allow.json with a reason, and every term
#    it names is in glossary/terms.yml. A label with neither fails the script (exit 1)
#    before any request is made. The same rule is checked on the rendered pages by
#    scripts/check_artifact_browser.mjs.
# 2. Request every external reference link in glossary/terms.yml and class it as
#    reachable, broken or could not tell (with the reason). Needs the network, so it
#    is a script, not a pipeline target. Results go to plans/glossary_links_<date>.csv.
# Usage (inside the project's nix shell):
#   Rscript --vanilla scripts/check_glossary_links.R
# Exit codes: 0 every label linked and every link reachable; 1 a label without a
# link, or at least one link broken; 2 usage;
# 3 none broken but at least one could not be told (403, 429, 5xx, timeout, TLS or
# network error): the CSV says why. A "could not tell" is not "broken".
args <- commandArgs(trailingOnly = TRUE)
if (length(args) > 0) {
  message("usage: check_glossary_links.R   (no arguments)")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

g <- read_glossary(GLOSSARY_TERMS_PATH)

# ---- 1. every technical label is a glossary link (offline)
allow <- read_label_allow(LABEL_ALLOW_PATH)
term_ids <- vapply(g$terms, function(t) t$id, character(1))
bad_labels <- character()
for (f in list.files("dashboard/lib", pattern = "\\.js$", full.names = TRUE)) {
  lines <- readLines(f, warn = FALSE, encoding = "UTF-8")
  h <- find_unlinked_labels(lines, allow)
  if (nrow(h) > 0) bad_labels <- c(bad_labels, sprintf("%s:%d: label '%s' has no glossary term and is not in %s", f, h$line, h$label, LABEL_ALLOW_PATH))
  for (id in setdiff(unique(find_glossary_term_refs(lines)), term_ids)) bad_labels <- c(bad_labels, sprintf("%s: names the term '%s', which is not in the glossary", f, id))
}
bad_labels <- c(bad_labels, catalogue_term_problems(read_catalogue("dashboard/catalogue.csv"), term_ids))
if (length(bad_labels) > 0) {
  cat(bad_labels, sep = "\n")
  cat(sprintf("%d label problem(s): every technical label needs a glossary link\n", length(bad_labels)))
  quit(status = 1)
}
cat("labels: every label is linked or allowed with a reason\n")

# ---- 2. the reference links answer
res <- check_glossary_links(g)
path <- glossary_link_csv_path()
dir.create(dirname(path), showWarnings = FALSE)
utils::write.csv(res, path, row.names = FALSE)
counts <- table(factor(res$verdict, levels = GLOSSARY_LINK_VERDICTS))
cat(sprintf("%d addresses: %s\n", nrow(res), paste(names(counts), counts, sep = " = ", collapse = ", ")))
bad <- res[res$verdict != "reachable", , drop = FALSE]
if (nrow(bad) > 0) cat(sprintf("%s | %s | %s\n", bad$verdict, bad$url, bad$reason), sep = "")
cat("written:", path, "\n")
quit(status = glossary_link_exit_code(res))
