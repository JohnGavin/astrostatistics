# Request every external reference link in glossary/terms.yml and class it as
# reachable, broken or could not tell (with the reason). Needs the network, so it
# is a script, not a pipeline target. Results go to plans/glossary_links_<date>.csv.
# Usage (inside the project's nix shell):
#   Rscript --vanilla scripts/check_glossary_links.R
# Exit codes: 0 every link reachable; 1 at least one broken; 2 usage;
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
