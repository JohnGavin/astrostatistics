# scripts/archive/ holds the retired scripts (see its README.md). They are history, but they must stay honest:
# every one parses, finds the project root from its new place, is described in the README, and nothing live
# still points at the old path (scripts/<name>.R).
testthat::local_edition(3)

archive_dir <- function() file.path(project_root, "scripts", "archive")
archived_scripts <- function() {
  expect_tracked(archive_dir()) # tracked by git: a missing directory is a failure, not a skip (plan 0034)
  list.files(archive_dir(), pattern = "\\.R$")
}

test_that("every archived script parses", {
  for (f in archived_scripts()) {
    expect_no_error(parse(file.path(archive_dir(), f)))
  }
})

test_that("every archived script finds the project root three directories up from its own path", {
  for (f in archived_scripts()) {
    txt <- paste(readLines(file.path(archive_dir(), f)), collapse = "\n")
    uses <- gregexpr("normalizePath\\(this_file\\)", txt)[[1]]
    n_uses <- sum(uses > 0)
    if (n_uses == 0L) next # started from the project root; no own-path lookup
    three <- gregexpr("dirname\\(dirname\\(dirname\\(normalizePath\\(this_file\\)\\)\\)\\)", txt)[[1]]
    expect_identical(sum(three > 0), n_uses, label = paste(f, "uses dirname three times at every lookup"))
  }
  # and three dirnames of a script in scripts/archive/ is the project root
  expect_identical(normalizePath(dirname(dirname(dirname(file.path(archive_dir(), "README.md"))))), normalizePath(project_root))
})

test_that("the README of the archive has one line for every archived script and none for another", {
  readme <- readLines(file.path(archive_dir(), "README.md"))
  listed <- sub("^- `([^`]+)`.*$", "\\1", grep("^- `", readme, value = TRUE))
  expect_setequal(listed, archived_scripts())
  expect_false(anyDuplicated(listed) > 0)
})

test_that("nothing live points at the old path of an archived script", {
  scripts <- archived_scripts()
  live <- c(list.files(file.path(project_root, "R"), pattern = "\\.R$", full.names = TRUE),
            list.files(file.path(project_root, "tests", "testthat"), pattern = "\\.R$", full.names = TRUE),
            list.files(file.path(project_root, "scripts"), pattern = "\\.(R|sh|mjs|py)$", full.names = TRUE),
            list.files(project_root, pattern = "^(_targets.*|config|default)\\.(R|nix)$", full.names = TRUE))
  live <- setdiff(live, file.path(project_root, "tests", "testthat", "test-archive.R")) # this file names the pattern
  old_paths <- paste0("scripts/", scripts)
  for (f in live) {
    txt <- paste(readLines(f, warn = FALSE), collapse = "\n")
    for (p in old_paths) {
      expect_false(grepl(p, txt, fixed = TRUE), label = paste(basename(f), "cites", p, "(now scripts/archive/)"))
    }
  }
})
