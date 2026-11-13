# README.md's "Project structure" block must agree with `git ls-files` (README.qmd renders it with
# readme_structure_lines()). A stale README fails here, so it cannot be committed again.

readme_structure_block <- function(readme) {
  start <- grep("^## Project structure", readme)
  stopifnot(length(start) == 1L)
  rest <- readme[-seq_len(start)]
  end <- grep("^## ", rest)
  if (length(end) > 0L) rest <- rest[seq_len(end[1] - 1L)]
  sub("^    ", "", rest[grepl("^    ", rest)])
}

test_that("readme_structure_lines counts files per top-level folder and lists top-level files", {
  files <- c("R/a.R", "R/b.R", "plans/x.md", "README.md", "config.R", ".gitignore")
  expect_equal(
    readme_structure_lines(files),
    c("R/  (2 files)", "plans/  (1 file)", ".gitignore", "README.md", "config.R")
  )
  expect_error(readme_structure_lines(character()), "No tracked files")
})

test_that("README.md's project structure block agrees with git ls-files", {
  skip_if(Sys.which("git") == "", "git is not available")
  files <- suppressWarnings(system2("git", c("-C", shQuote(project_root), "ls-files"),
                                    stdout = TRUE, stderr = FALSE))
  skip_if(!is.null(attr(files, "status")) || length(files) == 0L,
          "not inside a git work tree with tracked files")
  readme <- readLines(file.path(project_root, "README.md"), warn = FALSE)
  expect_equal(readme_structure_block(readme), readme_structure_lines(files))
})
