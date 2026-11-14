# Pure helpers for moving the open issues from ISSUES.md (a frozen archive) to
# GitHub Issues. No network and no file writes here: scripts/migrate_issues_to_github.R
# does the I/O and calls these. Tested in tests/testthat/test-issues-migration.R.

# Local IDs that are open in the archive and migrate. Issue #6 is open in the
# table but is about the owner's personal notes outside the repo, so it stays in
# the archive only (ISSUES_MD_EXCLUDED_IDS).
ISSUES_MD_EXPECTED_OPEN_IDS <- c(1L, 2L, 3L, 4L, 5L, 7L, 27L, 28L, 29L, 30L,
                                 31L, 32L, 33L, 34L, 35L, 36L, 37L)
ISSUES_MD_EXCLUDED_IDS <- 6L

issues_md_marker <- function(local_id) {
  sprintf("<!-- issues-md-local-id: %d -->", as.integer(local_id))
}

# Split ISSUES.md lines into the header (everything before `## 1.`) and one
# entry per `## N. Title` section. A section ends before the next `## N.`
# header or a line that is exactly `---`; trailing blank lines are dropped.
parse_issues_md <- function(lines) {
  header_re <- "^## ([0-9]+)\\. (.*)$"
  starts <- grep(header_re, lines)
  if (length(starts) == 0L) {
    cli::cli_abort(c("x" = "No `## N. Title` section found in the issues file.",
                     "i" = "Expected lines matching {.code {header_re}}."))
  }
  ids <- as.integer(sub(header_re, "\\1", lines[starts]))
  titles <- sub(header_re, "\\2", lines[starts])
  if (anyDuplicated(ids) > 0L) {
    cli::cli_abort(c("x" = "Duplicate local issue ID(s): {unique(ids[duplicated(ids)])}."))
  }
  bodies <- vector("list", length(starts))
  for (k in seq_along(starts)) {
    from <- starts[[k]] + 1L
    to <- if (k < length(starts)) starts[[k + 1L]] - 1L else length(lines)
    chunk <- if (from <= to) lines[from:to] else character()
    stop_at <- which(chunk == "---")
    if (length(stop_at) > 0L) chunk <- chunk[seq_len(stop_at[[1L]] - 1L)]
    while (length(chunk) > 0L && !nzchar(trimws(chunk[[length(chunk)]]))) {
      chunk <- chunk[-length(chunk)]
    }
    bodies[[k]] <- chunk
  }
  list(
    header = lines[seq_len(starts[[1L]] - 1L)],
    sections = data.frame(local_id = ids, title = titles, stringsAsFactors = FALSE),
    bodies = bodies
  )
}

# Local IDs whose row in the first `## Priority order` table has no CLOSED.
derive_open_ids <- function(lines) {
  start <- grep("^## Priority order", lines)
  if (length(start) == 0L) {
    cli::cli_abort(c("x" = "No `## Priority order` section found.",
                     "i" = "The open set is derived from its table."))
  }
  rest <- lines[(start[[1L]] + 1L):length(lines)]
  nxt <- grep("^## ", rest)
  if (length(nxt) > 0L) rest <- rest[seq_len(nxt[[1L]] - 1L)]
  rows <- rest[grepl("^\\|", rest) & grepl("#[0-9]+", rest)]
  # The issue cell is the second column: `| rank | #N — ... | ...`.
  cells <- vapply(strsplit(rows, "|", fixed = TRUE), function(p) {
    if (length(p) >= 3L) trimws(p[[3L]]) else NA_character_
  }, character(1))
  keep <- !is.na(cells) & grepl("^#[0-9]+", cells)
  cells <- cells[keep]
  ids <- as.integer(sub("^#([0-9]+).*$", "\\1", cells))
  sort(ids[!grepl("CLOSED", cells, fixed = TRUE)])
}

# The set that migrates: derived open set minus the explicit exclusions. Aborts
# when it differs from the expected list, so a later edit of the table cannot
# silently change what is migrated.
check_open_set <- function(derived, expected = ISSUES_MD_EXPECTED_OPEN_IDS,
                           excluded = ISSUES_MD_EXCLUDED_IDS) {
  got <- sort(setdiff(as.integer(derived), excluded))
  want <- sort(as.integer(expected))
  if (!identical(got, want)) {
    cli::cli_abort(c(
      "x" = "The open issues derived from the priority table differ from the expected list.",
      "i" = "Missing from the table: {setdiff(want, got)}.",
      "i" = "Unexpected in the table: {setdiff(got, want)}.",
      "i" = "Edit ISSUES_MD_EXPECTED_OPEN_IDS only after deciding that on purpose."
    ))
  }
  got
}

issue_github_title <- function(local_id, title) {
  sprintf("[local #%d] %s", as.integer(local_id), title)
}

issue_github_body <- function(local_id, body_lines, migrated_on = "2026-11-14") {
  c(sprintf("Migrated from ISSUES.md #%d (frozen archive) on %s.", as.integer(local_id), migrated_on),
    issues_md_marker(local_id),
    "",
    body_lines)
}

# Pull the migrated local IDs out of existing GitHub issues. `bodies` may hold
# newlines or the escaped `\n` that `gh --jq @tsv` leaves; the marker is the
# same either way. Returns one row per marker found.
find_migrated <- function(numbers, urls, bodies) {
  re <- "<!-- issues-md-local-id: ([0-9]+) -->"
  out <- list()
  for (k in seq_along(bodies)) {
    m <- regmatches(bodies[[k]], gregexpr(re, bodies[[k]]))[[1L]]
    if (length(m) > 0L) {
      out[[length(out) + 1L]] <- data.frame(
        local_id = as.integer(sub(re, "\\1", m)),
        github_number = as.integer(numbers[[k]]),
        github_url = urls[[k]],
        stringsAsFactors = FALSE
      )
    }
  }
  if (length(out) == 0L) {
    return(data.frame(local_id = integer(), github_number = integer(),
                      github_url = character(), stringsAsFactors = FALSE))
  }
  do.call(rbind, out)
}

# One row per local ID to migrate: action is "create" or "skip".
plan_migration <- function(local_ids, existing) {
  data.frame(
    local_id = as.integer(local_ids),
    action = ifelse(as.integer(local_ids) %in% existing$local_id, "skip", "create"),
    stringsAsFactors = FALSE
  )
}

MAPPING_HEADING <- "## Mapping to GitHub issues (2026-11-14)"

# Markdown block (heading, one-line note, table) from the mapping data frame
# (local_id, github_number, github_url, title, migrated_on).
render_mapping_table <- function(map) {
  map <- map[order(map$local_id), , drop = FALSE]
  c(MAPPING_HEADING,
    "",
    "Local ID in this archive, and the GitHub issue that carries it forward.",
    "",
    "| Local | GitHub | Title |",
    "|------:|--------|-------|",
    sprintf("| #%d | [#%d](%s) | %s |", map$local_id, map$github_number,
            map$github_url, map$title),
    "")
}

# Insert (or replace) the mapping block right before `## Priority order`.
insert_mapping_table <- function(lines, block) {
  drop_old <- function(x) {
    s <- which(x == MAPPING_HEADING)
    if (length(s) == 0L) return(x)
    rest <- which(grepl("^## ", x) & seq_along(x) > s[[1L]])
    e <- if (length(rest) > 0L) rest[[1L]] - 1L else length(x)
    x[-(s[[1L]]:e)]
  }
  lines <- drop_old(lines)
  at <- grep("^## Priority order", lines)
  if (length(at) == 0L) {
    cli::cli_abort(c("x" = "No `## Priority order` section to insert the mapping before."))
  }
  append(lines, block, after = at[[1L]] - 1L)
}
