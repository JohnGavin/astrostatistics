# The scan behind test 7 of plans/0029-forecast-history.md: the score is called `cdf_at_obs`, and the old three-letter name now means only
# point in time. The old name is built from fragments so that this file does not contain it and cannot report itself.

score_name_old_token <- function() paste0("p", "i", "t")

# Every line of `paths` holding the old token as a whole word or joined by underscores (any case).
# Returns a data frame: path, line, text. Zero rows when none.
old_score_name_uses <- function(paths) {
  pattern <- paste0("(^|[^A-Za-z0-9])", score_name_old_token(), "([^A-Za-z0-9]|$)")
  rows <- lapply(paths, function(p) {
    lines <- readLines(p, warn = FALSE)
    hit <- grepl(pattern, lines, ignore.case = TRUE, perl = TRUE, useBytes = TRUE)
    if (!any(hit)) {
      return(NULL)
    }
    data.frame(path = p, line = which(hit), text = lines[hit], stringsAsFactors = FALSE)
  })
  rows <- Filter(Negate(is.null), rows)
  if (length(rows) == 0L) {
    return(data.frame(path = character(), line = integer(), text = character(), stringsAsFactors = FALSE))
  }
  do.call(rbind, rows)
}

# The tracked files in scope: R/, tests/, dashboard/lib/, dashboard/*.qmd, dashboard/catalogue.csv, glossary/terms.yml,
# config.R, _targets.R, scripts/. Out of scope: plans/, ISSUES.md, CHANGELOG.md. Binary files are skipped.
score_name_scope_files <- function(root = project_root) {
  specs <- c("R", "tests", "dashboard/lib", "dashboard/*.qmd", "dashboard/catalogue.csv", "glossary/terms.yml",
             "config.R", "_targets.R", "scripts")
  out <- system2("git", c("-C", root, "ls-files", "--", specs), stdout = TRUE)
  status <- attr(out, "status")
  if (!is.null(status) && status != 0L) {
    cli::cli_abort(c("x" = "{.code git ls-files} failed (status {status}) in {.path {root}}",
                     "i" = "the rename scan needs a git checkout; this is INDETERMINATE, not a pass"))
  }
  files <- file.path(root, out)
  files <- files[file.exists(files) & !grepl("\\.(png|jpg|jpeg|gif|ico|woff2?|parquet|rds|zip|gz|pdf)$", files)]
  files
}
