# Check the HOSTED copy of the detector search results (plans/0021-ccd-search.md): fetch every
# file of the staged MANIFEST.csv, and MANIFEST.csv itself, from the Hub (HTTP status per file),
# compare size and SHA-256 with the staged manifest, and compare the Hub's listing of the prefix
# with the staged file set (nothing missing, nothing extra). Reads the network; writes nothing
# to the Hub.
#   Rscript --vanilla scripts/verify_ccd_search.R [--project=ccd_search]
# Exit: 0 PASS, 1 FAIL (a file is missing, differs, or an extra file is there), 3 INDETERMINATE
# (a read could not be made), 2 usage.
args <- commandArgs(trailingOnly = TRUE)
flags <- grep("^--", args, value = TRUE)
project <- "ccd_search"
for (fl in flags) if (grepl("^--project=", fl)) project <- sub("^--project=", "", fl)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
if (length(pos <- setdiff(args, flags)) > 0L || length(setdiff(flags, grep("^--project=", flags, value = TRUE))) > 0L ||
      !project %in% c("ccd_search", "ccd_search_smoke")) {
  message("usage: verify_ccd_search.R [--project=ccd_search|ccd_search_smoke]")
  quit(save = "no", status = 2L)
}
cfg <- get(PIPELINE_PROJECTS[[project]]$config)
dir <- cfg$hf_stage_dir
man_path <- file.path(dir, "MANIFEST.csv")
if (!file.exists(man_path)) {
  message("INDETERMINATE: no staged MANIFEST.csv in ", dir, " (run scripts/stage_ccd_search.R first)")
  quit(save = "no", status = 3L)
}
m <- read_hf_manifest(man_path)
files <- data.frame(file = c(m$file, "MANIFEST.csv"), bytes = c(m$bytes, as.numeric(file.size(man_path))),
                    sha256 = c(m$sha256, file_sha256(man_path)), stringsAsFactors = FALSE)
base <- paste0("hf://datasets/", cfg$hf_repo, "/", cfg$hf_prefix)
cfg_source <- list(source_tries = cfg$source_tries, source_wait_s = cfg$source_wait_s,
                   source_timeout_s = cfg$source_timeout_s)
res <- verify_search_hosted(base, files, cfg_source, file.path(cfg$data_dir, "work"))
res$url <- hf_object_url(base, res$file)
options(width = 200)
print(res[, c("url", "http", "state", "detail")], row.names = FALSE)

listing <- tryCatch(hf_tree_listing(cfg$hf_repo, cfg$hf_prefix), error = function(e) e)
extra_state <- "PASS"
if (inherits(listing, "error")) {
  extra_state <- "INDETERMINATE"
  cat("listing of the prefix could not be read:", short_msg(conditionMessage(listing)), "\n")
} else {
  want <- paste0(cfg$hf_prefix, "/", files$file)
  extra <- setdiff(listing$path, want)
  absent <- setdiff(want, listing$path)
  cat(sprintf("listing of %s: %d files, %d extra, %d absent\n", cfg$hf_prefix, nrow(listing), length(extra), length(absent)))
  if (length(extra) > 0L || length(absent) > 0L) extra_state <- "FAIL"
}
states <- c(res$state, extra_state)
verdict <- if ("FAIL" %in% states) "FAIL" else if ("INDETERMINATE" %in% states) "INDETERMINATE" else "PASS"
cat("hosted copy:", verdict, "\n")
quit(save = "no", status = switch(verdict, PASS = 0L, FAIL = 1L, 3L))
