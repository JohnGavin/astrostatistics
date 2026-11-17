# Build the dashboard: render it with Quarto, run the build checks, record the
# build time and output size in plans/run_log.csv (stage "dashboard").
# The checks fail the build on two stacked cards, a number typed into prose, an
# unpinned CDN version, a disallowed host, a colour outside the tokens, and a
# catalogue that disagrees with the charts or pages.
# Usage (inside the project's nix shell, which provides quarto):
#   Rscript --vanilla scripts/build_dashboard.R [--no-render] [--no-log]
# Exit codes: 0 built and checked, 1 a check failed, 2 usage or setup,
# 3 INDETERMINATE (quarto is missing or the render failed; nothing was recorded).
args <- commandArgs(trailingOnly = TRUE)
if (length(setdiff(args, c("--no-render", "--no-log"))) > 0) {
  message("usage: build_dashboard.R [--no-render] [--no-log]")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
dir <- "dashboard"

# The glossary page body, popup data and standalone page are built from
# glossary/terms.yml first (an invalid glossary stops the build here); the
# standalone page is copied into the rendered site again after the render.
invisible(build_glossary_files("."))
# The FAQ page body, dashboard/_faq.md, is built from faq/faq.yml and faq/values.json (written by the faq_values_file target);
# both builds read it. A word/value mismatch stops the build here.
invisible(build_faq_files("."))
# The quiz page body, dashboard/_quiz.md, from quiz/quiz.json (written by the quiz_bank_file target); it stops here when that file is
# not what faq/values.json, the glossary and quiz/quiz.yml build, so the two dashboard builds cannot carry a stale quiz.
invisible(build_quiz_files(".", stage_cfg(CONFIG, CONFIG_STAGES$quiz)))

render_seconds <- NA_real_
if (!"--no-render" %in% args) {
  if (!nzchar(Sys.which("quarto"))) {
    message("INDETERMINATE: quarto is not on the PATH; run this inside the project's nix shell")
    quit(status = 3)
  }
  t0 <- Sys.time()
  status <- system2("quarto", c("render", dir))
  render_seconds <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
  if (!identical(status, 0L)) {
    message("INDETERMINATE: quarto render exited with status ", status)
    quit(status = 3)
  }
  invisible(build_glossary_files(".")) # a full render empties _site; put the standalone page back
}

t1 <- Sys.time()
problems <- tryCatch(
  {
    validate_dashboard_catalogue(dir)
    NULL
  },
  error = function(e) conditionMessage(e)
)
found <- check_dashboard(dir)
check_seconds <- as.numeric(difftime(Sys.time(), t1, units = "secs"))
if (!is.null(problems)) cat("catalogue:\n", problems, "\n")
if (nrow(found) > 0) {
  cat(sprintf("%s | %s | %s\n", found$check, found$file, found$detail), sep = "")
}
if (!is.null(problems) || nrow(found) > 0) {
  cat("build checks FAILED\n")
  quit(status = 1)
}
site_bytes <- dir_bytes(file.path(dir, "_site"))
n_pages <- length(list.files(file.path(dir, "_site"), pattern = "\\.html$"))
cat(sprintf("build checks passed: %d pages, %.0f bytes rendered\n", n_pages, site_bytes))

if (!"--no-log" %in% args && !is.na(render_seconds)) {
  sha <- tryCatch(
    system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE),
    error = function(e) NA_character_,
    warning = function(w) NA_character_
  )
  now <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  rows <- dashboard_run_log_rows(paste0("dashboard-", format(Sys.time(), "%Y%m%dT%H%M%S", tz = "UTC")),
                                 render_seconds, check_seconds, site_bytes, sha, now)
  append_run_log(rows, CONFIG$run_log_csv, CONFIG$data_dir)
  cat(sprintf("run log: appended %d rows for stage dashboard\n", nrow(rows)))
}
quit(status = 0)
