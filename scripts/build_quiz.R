# Build the quiz page body, dashboard/_quiz.md, from quiz/quiz.json (written by the quiz_bank_file target from faq/values.json,
# glossary/terms.yml, quiz/quiz.yml and faq/faq.yml). Both dashboard builds read it, as they read dashboard/_faq.md: the Quarto site
# through dashboard/quiz.qmd, the single-page artifact through the same include (plans/0035-faq-quiz.md).
# Usage (inside the project's nix shell):
#   Rscript --vanilla scripts/build_quiz.R [--check]
# Without --check it writes dashboard/_quiz.md and stops when quiz/quiz.json is not what the inputs build (run the quiz_bank_file
# target). --check writes nothing and has four outcomes:
#   0  quiz/quiz.json and dashboard/_quiz.md are byte-identical to the build from the inputs (only the keys the quiz reads are
#      compared: a rebuild that changes only scalars.orbit_fetched or scalars.commit_at_rebuild leaves it 0)
#   1  stale: the message names the newer input
#   2  usage error
#   3  INDETERMINATE, with the reason: an input is missing or unreadable, or the bank cannot be built. Never 0.
args <- commandArgs(trailingOnly = TRUE)
if (length(setdiff(args, "--check")) > 0) {
  message("usage: build_quiz.R [--check]")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
cfg <- stage_cfg(CONFIG, CONFIG_STAGES$quiz)

if (!"--check" %in% args) {
  written <- build_quiz_files(".", cfg)
  cat("Quiz page built:", written, "\n")
  quit(status = 0)
}
res <- quiz_check_files(".", cfg)
cat(res$message, "\n")
quit(status = res$code)
