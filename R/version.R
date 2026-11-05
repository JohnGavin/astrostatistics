# The project version. Its only home is the VERSION file at the repo root; every
# place that shows the version calls read_version() instead of typing it.

# TRUE for a string of exactly three dot-separated numbers (major.minor.patch,
# no leading zeros, no "v" prefix, no pre-release suffix). NA and non-strings
# are FALSE.
is_semver <- function(x) {
  is.character(x) && length(x) == 1L && !is.na(x) &&
    grepl("^(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)$", x)
}

# The version in the VERSION file as a string; an error if the file is missing,
# empty, has more than one line of text, or is not major.minor.patch.
read_version <- function(root = ".", file = file.path(root, "VERSION")) {
  if (!file.exists(file)) {
    cli::cli_abort("The version file {.file {file}} does not exist.")
  }
  lines <- trimws(readLines(file, warn = FALSE))
  lines <- lines[nzchar(lines)]
  if (length(lines) != 1L || !is_semver(lines)) {
    cli::cli_abort(c(
      "{.file {file}} must hold exactly one version, written major.minor.patch.",
      "x" = "Found {length(lines)} non-empty line{?s}: {.val {lines}}."
    ))
  }
  lines
}
