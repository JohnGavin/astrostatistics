# After the search: stage the summary files of the detector search from the targets store
# (results.parquet, threshold.parquet, README.md, MANIFEST.csv) and, with --upload, upload
# them to the NEW prefix hf_prefix (plans/0021-ccd-search.md).
#   Rscript --vanilla scripts/stage_ccd_search.R --project=ccd_search [--upload]
# Without --upload it only builds the files and runs scripts/upload_hf.sh as a dry run (it
# lists every path it would write and refuses a prefix that already exists). With --upload
# it uploads once (APPLY=1) and then compares the Hub's listing of the prefix with the staged
# files (size, and SHA-256 where the Hub reports one, and nothing else in the folder).
# scripts/verify_ccd_search.R then fetches every file. Reads the store; writes the folder
# hf_stage_dir. Exit: 0 done, 1 a check failed, 2 usage.
args <- commandArgs(trailingOnly = TRUE)
flags <- grep("^--", args, value = TRUE)
project <- "ccd_search"
for (fl in flags) if (grepl("^--project=", fl)) project <- sub("^--project=", "", fl)
upload <- "--upload" %in% flags
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
if (!project %in% c("ccd_search", "ccd_search_smoke") ||
      length(setdiff(flags, c("--upload", grep("^--project=", flags, value = TRUE)))) > 0L) {
  message("usage: stage_ccd_search.R --project=ccd_search|ccd_search_smoke [--upload]")
  quit(save = "no", status = 2L)
}
if (upload && project != "ccd_search") {
  message("the smoke project is never uploaded for real")
  quit(save = "no", status = 2L)
}
proj <- PIPELINE_PROJECTS[[project]]
cfg <- get(proj$config)
rd <- function(name) targets::tar_read_raw(name, store = proj$store)
results <- rd("search_results")
threshold <- rd("threshold")
jobs <- rd("search_jobs")
index <- rd("hosted_index")
cfg_search <- rd("cfg_search")
cfg_source <- rd("cfg_source")

# camera and CCD of the detector: the commonest pair in the hosted stars table (read, not typed)
stars <- read_hosted_table(cfg_source, "stars.parquet")
pair <- table(paste(stars$camera, stars$ccd))
cc <- strsplit(names(pair)[which.max(pair)], " ", fixed = TRUE)[[1]]
shards <- vapply(jobs, function(j) j$shard, integer(1))
# a full run covers every shard of the index (including shards with no usable star); a smoke run only its own
in_scope <- if (is.na(cfg$max_shards)) rep(TRUE, nrow(index)) else index$shard %in% shards
meta <- list(sector = cfg$sector, camera = as.integer(cc[1]), ccd = as.integer(cc[2]),
             source_prefix = cfg$hf_source_prefix, n_shards = length(jobs),
             n_unusable = sum(in_scope & (is.na(index$cad_rows) | index$cad_rows == 0)))
check_search_results(results, index, jobs)
dir <- cfg$hf_stage_dir
m <- ccd_search_stage(results, threshold, dir, cfg_search, meta, row_group = cfg$hf_row_group)
print(m[, c("file", "bytes", "rows", "row_groups")], row.names = FALSE)

r <- hf_upload_via_script(dir, "Add the transit search results of the detector", cfg$hf_prefix, cfg$hf_repo,
                          append = FALSE, apply = upload, script = file.path(root, "scripts", "upload_hf.sh"),
                          exclude_manifest = FALSE)
cat(r$stdout, sep = "\n")
if (!identical(r$status, 0L)) {
  cat("upload script exit", r$status, ":", r$stderr, "\n")
  quit(save = "no", status = 1L)
}
if (upload) {
  files <- data.frame(file = c(m$file, "MANIFEST.csv"),
                      bytes = c(m$bytes, as.numeric(file.size(file.path(dir, "MANIFEST.csv")))),
                      sha256 = c(m$sha256, file_sha256(file.path(dir, "MANIFEST.csv"))), stringsAsFactors = FALSE)
  chk <- shard_verify_listing(files, cfg$hf_prefix, function(p) hf_tree_listing(cfg$hf_repo, p))
  print(chk[, c("file", "on_hub", "reason")], row.names = FALSE)
  hosted <- hf_tree_listing(cfg$hf_repo, cfg$hf_prefix)
  extra <- setdiff(hosted$path, paste0(cfg$hf_prefix, "/", files$file))
  if (length(extra) > 0L) cat("unexpected files in the prefix:", extra, "\n")
  if (!all(chk$on_hub) || length(extra) > 0L) quit(save = "no", status = 1L)
  cat("the four files are on the Hub under the new prefix and nothing else is there\n")
}
quit(save = "no", status = 0L)
