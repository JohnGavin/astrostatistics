# Stage the built dashboard artifact (dashboard/_artifact/) for a publish: check it,
# list what changed since the last publish, copy it outside the repo and write the
# files map. The publish call itself (the Artifact tool) is the orchestrating
# session's; this does everything around it. Logic: R/artifact_publish.R.
# Usage (inside the project's nix shell, any working directory):
#   Rscript --vanilla scripts/stage_artifact_publish.R --dest DIR [--build]
#   Rscript --vanilla scripts/stage_artifact_publish.R --record VERSION_ID --dest DIR
# --dest DIR   an empty or new folder outside the repo; gets the page, the files and
#              files_map.json ({published path: path under DIR, removed path: null}) and
#              staged_hashes.csv (the sha256 of every copied file)
# --build      rebuild first with scripts/build_dashboard_artifact.R
# --record ID  after a successful publish, append the STAGED copy's hashes (from the
#              --dest folder it was published from) to plans/artifact_published.csv as
#              version ID (the new "last publish"); exit 3 if the copy no longer matches
#              staged_hashes.csv (stage and publish again); a live folder that has moved
#              on since staging is only a note in the message
# Exit codes: 0 ready (or recorded), 1 a check failed (a content problem, or a build folder
# holding files_map.json or staged_hashes.csv), 2 usage, 3 could not decide (folder missing
# or empty, no sha256 tool, unreadable record or run log, a staged copy that no longer matches
# its manifest, a manifest, files map, record or run log that cannot be written, and any
# other uncaught R error).
args <- commandArgs(trailingOnly = TRUE)
usage <- function(why) {
  message("usage: stage_artifact_publish.R --dest DIR [--build] | --record VERSION_ID --dest DIR", if (nzchar(why)) paste0("\n  ", why))
  quit(status = 2)
}
value_of <- function(flag) {
  at <- match(flag, args)
  if (is.na(at)) {
    return(NULL)
  }
  if (at == length(args) || startsWith(args[at + 1L], "--")) usage(paste(flag, "needs a value"))
  args[at + 1L]
}
dest <- value_of("--dest")
record <- value_of("--record")
build <- "--build" %in% args
rest <- args[!args %in% c("--dest", "--record", "--build", dest, record)]
if (length(rest) > 0) usage(paste("unknown argument:", rest[1]))
if (is.null(dest)) usage("--dest is needed (with --record, the folder that was staged and published)")
if (!is.null(record) && build) usage("--build goes with staging, not with --record")
dest <- normalizePath(dest, mustWork = FALSE)   # relative to the caller's directory

this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
if (!file.exists(file.path(root, "config.R"))) {
  message("stage_artifact_publish.R: no config.R in the project root ", root)
  quit(status = 2)
}
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

status <- tryCatch({
  if (!is.null(record)) {
    record_artifact_publish(record, file.path(root, ARTIFACT_DIR), file.path(root, ARTIFACT_RECORD_CSV), staged = dest)$status
  } else {
    stage_artifact_publish(root, dest, build = build, run_log_csv = CONFIG$run_log_csv, run_log_dir = CONFIG$data_dir)$status
  }
}, error = function(e) {
  message("INDETERMINATE: stage_artifact_publish.R stopped on an uncaught error: ", gsub("\n", " ", conditionMessage(e)))
  3L
})
quit(status = status)
