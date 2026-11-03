# Build the glossary outputs from glossary/terms.yml and glossary/examples.json:
#   dashboard/glossary.json            popup data
#   dashboard/_glossary.md             page body (included by dashboard/glossary.qmd)
#   glossary/glossary_standalone.html  one self-contained page (also copied to
#                                      dashboard/_site/ when that directory exists)
#   glossary/glossary_share.html       the same page without document wrapper tags or
#                                      the dashboard-only link, for a host that adds its
#                                      own skeleton (the shared Artifact)
# Stops with the list of problems if terms.yml is invalid (an unknown link, a
# missing field, a typed number, a placeholder without a value, a non-https link).
# Usage (inside the project's nix shell):
#   Rscript --vanilla scripts/build_glossary.R [--check]
# --check writes nothing: it exits 1 when an output is stale or missing, the share
# page holds a wrapper tag or a dashboard-only link, or the page name is typed
# outside terms.yml.
# Exit codes: 0 built (or fresh), 1 stale under --check, 2 usage,
# the build itself aborts (non-zero) on an invalid glossary.
args <- commandArgs(trailingOnly = TRUE)
if (length(setdiff(args, "--check")) > 0) {
  message("usage: build_glossary.R [--check]")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

if ("--check" %in% args) {
  problems <- glossary_check_problems(".")
  if (length(problems) > 0) {
    cat(problems, sep = "\n")
    quit(status = 1)
  }
  cat("glossary outputs are up to date; the share page has no wrapper tag or dashboard-only link; the page name has one home\n")
  quit(status = 0)
}
written <- build_glossary_files(".")
cat("glossary built:", paste(written, collapse = ", "), "\n")
quit(status = 0)
