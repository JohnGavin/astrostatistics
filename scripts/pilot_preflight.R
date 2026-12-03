# Preflight of the GitHub Actions shard pilot (plans/0038-actions-shard-pilot.md). Runs first, in the workflow's
# `preflight` job, and by hand: it checks the settings and the guard and prints the plan, and writes nothing to the
# Hub. It asks the Hub two read-only questions: does the pilot dataset exist, and is the run's folder still absent.
#   Rscript --vanilla scripts/pilot_preflight.R [--label=<label>] [--shards=<n>]
# An empty --label or --shards means the default of CONFIG_PILOT. With GITHUB_OUTPUT set (Actions), it also writes
#   shards=<JSON list of shard numbers>, label=<label>, prefix=<folder>
# for the matrix. Prints one PILOT_TIMING line with phase "plan" (n_shards, label, detector), which the recorder reads.
# Exit codes: 0 the plan is allowed, 2 usage (a bad label or shard count), 3 the guard refused or could not decide.
args <- commandArgs(trailingOnly = TRUE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

flag <- function(name) {
  hit <- grep(paste0("^--", name, "="), args, value = TRUE)
  if (length(hit) == 0L) "" else sub(paste0("^--", name, "="), "", hit[length(hit)])
}
known <- c("label", "shards")
bad <- args[!vapply(args, function(a) any(startsWith(a, paste0("--", known, "="))), logical(1))]
if (length(bad) > 0L) {
  message("usage: pilot_preflight.R [--label=<label>] [--shards=<n>]")
  quit(save = "no", status = 2L)
}
cfg <- CONFIG_PILOT
label <- if (nzchar(flag("label"))) flag("label") else cfg$pilot_label
shards_txt <- if (nzchar(flag("shards"))) flag("shards") else as.character(cfg$pilot_shards)
n_shards <- suppressWarnings(as.integer(shards_txt))
if (!pilot_label_ok(label) || is.na(n_shards) || n_shards < 1L || n_shards > cfg$pilot_max_shards ||
      !grepl("^[0-9]+$", shards_txt)) {
  message("usage: the label is lower case letters, digits and hyphens (at most 24); shards is a whole number from 1 to ",
          cfg$pilot_max_shards)
  quit(save = "no", status = 2L)
}

# the detector, by rank, from the committed table (each shard job checks the live star count against it)
selection <- utils::read.csv(cfg$pilot_selection_csv)
sel <- selection[order(-selection$n_stars, selection$camera, selection$ccd), , drop = FALSE]
row <- sel[cfg$pilot_detector_rank, , drop = FALSE]
prefix <- pilot_prefix_for(cfg$sector, row$camera, row$ccd, label, cfg$pilot_prefix_root)

configs <- Filter(is.list, mget(grep("^CONFIG", ls(globalenv()), value = TRUE), envir = globalenv()))
published <- pilot_published_prefixes(configs, c("R", "scripts", "tests"))
verdict <- pilot_guard_check(cfg$pilot_hf_repo, prefix, cfg$pilot_prefix_root, pilot_production_repos(configs), published,
                             mode = "preflight", hub_fn = pilot_hub_status)
cat("pilot dataset:", cfg$pilot_hf_repo, "\nrun folder:   ", prefix, "\ndetector:     ", row$label, "(", row$n_stars,
    "stars )\nshards:       ", n_shards, "of", cfg$shard_size, "stars\nguard:        ", verdict$state, "\n")
if (!identical(verdict$state, "PASS")) {
  for (r in verdict$reasons) cat(verdict$state, ": ", r, "\n", sep = "")
  quit(save = "no", status = 3L)
}
cat(pilot_json_line(list(phase = "plan", n_shards = n_shards, label = label, detector = as.character(row$label))), "\n", sep = "")
out <- Sys.getenv("GITHUB_OUTPUT")
if (nzchar(out)) {
  cat(paste0("shards=", jsonlite::toJSON(seq_len(n_shards))), paste0("label=", label), paste0("prefix=", prefix),
      file = out, sep = "\n", append = TRUE)
}
quit(save = "no", status = 0L)
