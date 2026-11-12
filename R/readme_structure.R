# The README's "Project structure" block, computed from a list of tracked files (the output of `git ls-files`).
# README.qmd calls this at render time and tests/testthat/test-readme-structure.R calls it to check the rendered
# README.md, so the block has one home: one line per top-level folder with its number of tracked files, then the
# top-level files.
readme_structure_lines <- function(files) {
  if (length(files) == 0L) cli::cli_abort("No tracked files given.")
  is_dir <- grepl("/", files)
  top <- ifelse(is_dir, sub("/.*$", "", files), files)
  counts <- table(top)
  dirs <- sort(unique(top[is_dir]), method = "radix")
  plain <- sort(unique(top[!is_dir]), method = "radix")
  n <- as.integer(counts[dirs])
  c(sprintf("%s/  (%d %s)", dirs, n, ifelse(n == 1L, "file", "files")), plain)
}
