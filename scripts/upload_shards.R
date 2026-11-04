# Upload finished shards to Hugging Face in batches, verify against the Hub's own
# listing, then delete the local files (plans/0020-shard-stream.md). Run it beside
# the pipeline:
#   Rscript --vanilla scripts/upload_shards.R --project=ccd_full [--dry-run] [--once] [--final]
# Every poll (config upload_poll_seconds) it uploads ONE batch of config upload_batch
# finished shards as one commit (scripts/upload_hf.sh with ASTRO_HF_APPEND=1, into the
# new folder hf_prefix only). It stops when the file STOP_UPLOADER exists in the run's
# data folder and nothing is pending (the last, short batch is flushed first).
#   --dry-run  upload_hf.sh without APPLY: prints every path it would write, marks and
#              deletes nothing; implies --once
#   --once     one pass, flushing whatever is pending, then exit
# Appends one row per batch to <data_dir>/upload_log.csv. Exit: 0 done, 1 an upload or
# its verification failed 5 times in a row, 2 usage.
args <- commandArgs(trailingOnly = TRUE)
flags <- grep("^--", args, value = TRUE)
project <- "ccd_full"
for (fl in flags) if (grepl("^--project=", fl)) project <- sub("^--project=", "", fl)
dry <- "--dry-run" %in% flags
once <- dry || "--once" %in% flags
known <- c("--dry-run", "--once", grep("^--project=", flags, value = TRUE))
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
if (length(setdiff(flags, known)) > 0L || !project %in% c("ccd_full", "ccd_full_smoke")) {
  message("usage: upload_shards.R --project=ccd_full|ccd_full_smoke [--dry-run] [--once]")
  quit(save = "no", status = 2L)
}
cfg <- get(PIPELINE_PROJECTS[[project]]$config)
dirs <- shard_dirs(cfg$data_dir)
stop_file <- file.path(dirs$root, "STOP_UPLOADER")
log_file <- file.path(dirs$root, if (dry) "upload_log_dry.csv" else "upload_log.csv")
script <- file.path(root, "scripts", "upload_hf.sh")
upload_fn <- function(dir, message, append) {
  hf_upload_via_script(dir, message, cfg$hf_prefix, cfg$hf_repo, append = append,
                       apply = !dry, script = script)
}
list_fn <- function(path) hf_tree_listing(cfg$hf_repo, path)

fails <- 0L
repeat {
  flush <- once || file.exists(stop_file)
  row <- tryCatch(
    shard_upload_step(dirs, cfg$hf_prefix, cfg$upload_batch, flush, upload_fn, list_fn, apply = !dry),
    error = function(e) e
  )
  if (inherits(row, "error")) {
    fails <- fails + 1L
    cat(format(Sys.time(), "%H:%M:%S"), "upload step failed (", fails, "): ", conditionMessage(row), "\n", sep = "")
    if (fails >= 5L) quit(save = "no", status = 1L)
    Sys.sleep(cfg$upload_poll_seconds)
    next
  }
  fails <- 0L
  if (!is.null(row)) {
    cat(format(Sys.time(), "%H:%M:%S"), " batch ", row$status, ": shards ", row$shard_first, " to ",
        row$shard_last, ", ", row$n_files, " files, ", round(row$bytes / 1e6, 1), " MB, upload ",
        round(row$upload_seconds, 1), " s, verify ", round(row$verify_seconds, 1), " s\n", sep = "")
    utils::write.table(as.data.frame(row), log_file, sep = ",", row.names = FALSE,
                       col.names = !file.exists(log_file), append = file.exists(log_file))
  }
  if (dry || (once && is.null(row))) break
  if (once) next
  if (is.null(row) && file.exists(stop_file) && length(shard_pending(dirs)) == 0L) break
  if (is.null(row)) Sys.sleep(cfg$upload_poll_seconds)
}
cat("uploader finished\n")
quit(save = "no", status = 0L)
