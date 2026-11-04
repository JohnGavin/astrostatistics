# After the shards are uploaded: build the detector's top-level hosted files from the targets
# store (stars with the index, the lean star_index, manifest, quality_bits, shards, dataset
# card, MANIFEST.csv) and upload them into the same prefix (plans/0020-shard-stream.md).
#   Rscript --vanilla scripts/finalise_shards.R --project=ccd_full [--upload]
# Without --upload it only builds the files and runs the upload script as a dry run (it
# lists every path; append mode refuses any path already on the Hub). With --upload it
# uploads once and then checks the Hub's listing of the prefix (size, and SHA-256 where reported).
# Reads the store; writes <data_dir>/final/. Exit: 0 done, 1 a check failed, 2 usage.
args <- commandArgs(trailingOnly = TRUE)
flags <- grep("^--", args, value = TRUE)
project <- "ccd_full"
for (fl in flags) if (grepl("^--project=", fl)) project <- sub("^--project=", "", fl)
upload <- "--upload" %in% flags
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
if (!project %in% c("ccd_full", "ccd_full_smoke", "ccd_full_resume") ||
      length(setdiff(flags, c("--upload", grep("^--project=", flags, value = TRUE)))) > 0L) {
  message("usage: finalise_shards.R --project=ccd_full|ccd_full_smoke|ccd_full_resume [--upload]")
  quit(save = "no", status = 2L)
}
proj <- PIPELINE_PROJECTS[[project]]
cfg <- get(proj$config)
dirs <- shard_dirs(cfg$data_dir)

tabs <- targets::tar_read(shard_tables_all, store = proj$store)
ccd_choice <- targets::tar_read(ccd_choice, store = proj$store)
jobs <- targets::tar_read(shard_jobs, store = proj$store)
expect <- sort(unlist(lapply(jobs, `[[`, "tic_ids")))
check_shard_integrity(expect, tabs)
cat(sprintf("%d shards, %d stars, %d with usable rows, %s rows\n", nrow(tabs$summary), nrow(tabs$stars),
            sum(!is.na(tabs$stars$cad_rows) & tabs$stars$cad_rows > 0),
            format(sum(tabs$summary$rows_kept), big.mark = ",")))

on <- sum(tabs$stars$camera == ccd_choice$camera & tabs$stars$ccd == ccd_choice$ccd, na.rm = TRUE)
known <- sum(!is.na(tabs$stars$camera) & !is.na(tabs$stars$ccd))
note <- sprintf(paste0("**This is a one-detector dataset, stored in shards.** All %s stars of the target list that ",
                       "fall on one detector of Sector %s (camera %s, CCD %s: the detector with the most target-list stars; ",
                       "%s of the %s stars with a header value are on it) were fetched from the QLP light-curve files. ",
                       "No transit search was run: it tests how a detector's light curves are hosted and read."),
                format(nrow(tabs$stars), big.mark = ",", trim = TRUE), cfg$sector, ccd_choice$camera, ccd_choice$ccd,
                format(on, big.mark = ",", trim = TRUE), format(known, big.mark = ",", trim = TRUE))
unlink(list.files(dirs$final, full.names = TRUE))
m <- shard_write_top_level(tabs, dirs$final, cfg$hf_repo, cfg$hf_prefix, cfg$sector, cfg$shard_size,
                           cfg$hf_row_group, note)
print(m[, c("file", "bytes", "rows", "row_groups")], row.names = FALSE)

r <- hf_upload_via_script(dirs$final, "Add the detector's top-level tables, dataset card and manifest",
                          cfg$hf_prefix, cfg$hf_repo, append = TRUE, apply = upload,
                          script = file.path(root, "scripts", "upload_hf.sh"), exclude_manifest = FALSE)
cat(r$stdout, sep = "\n")
if (!identical(r$status, 0L)) {
  cat("upload script exit", r$status, ":", r$stderr, "\n")
  quit(save = "no", status = 1L)
}
if (upload) {
  files <- data.frame(file = m$file, bytes = m$bytes, sha256 = m$sha256, stringsAsFactors = FALSE)
  files <- rbind(files, data.frame(file = "MANIFEST.csv", bytes = as.numeric(file.size(file.path(dirs$final, "MANIFEST.csv"))),
                                   sha256 = file_sha256(file.path(dirs$final, "MANIFEST.csv"))))
  chk <- shard_verify_listing(files, cfg$hf_prefix, function(p) hf_tree_listing(cfg$hf_repo, p))
  print(chk[, c("file", "on_hub", "reason")], row.names = FALSE)
  if (!all(chk$on_hub)) quit(save = "no", status = 1L)
  cat("top-level files confirmed on the Hub\n")
}
quit(save = "no", status = 0L)
