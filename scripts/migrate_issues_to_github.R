# Move the still-open issues from ISSUES.md (frozen archive) to GitHub Issues.
#
#   Rscript scripts/migrate_issues_to_github.R            dry run (default): prints the plan, writes nothing
#   Rscript scripts/migrate_issues_to_github.R --dry-run  the same
#   Rscript scripts/migrate_issues_to_github.R --apply    create the issues, then write
#                                                         plans/issues_md_github_map.csv and the
#                                                         "Mapping to GitHub issues" table in ISSUES.md
#
# Idempotent: a local ID whose marker `<!-- issues-md-local-id: N -->` is already in
# an existing issue (open or closed) is skipped, and its existing issue goes in the map.
# Parsing and formatting live in R/issues_migration.R (tested).
#
# Exit status: 0 ok, 1 a creation failed, 2 usage, 3 could not decide
# (gh missing or not authenticated, the list call failed, or the table does not
# match the expected open set).

REPO <- "JohnGavin/astrostatistics"
MIGRATED_ON <- "2026-11-14"

args <- commandArgs(trailingOnly = TRUE)
if (!all(args %in% c("--dry-run", "--apply")) || all(c("--dry-run", "--apply") %in% args)) {
  cat("usage: Rscript scripts/migrate_issues_to_github.R [--dry-run | --apply]\n")
  quit(save = "no", status = 2L)
}
apply <- "--apply" %in% args

file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
root <- normalizePath(file.path(dirname(sub("^--file=", "", file_arg[1L])), ".."))
source(file.path(root, "R", "issues_migration.R"))

indeterminate <- function(...) {
  cli::cli_alert_danger(paste0(...))
  cat("INDETERMINATE\n")
  quit(save = "no", status = 3L)
}

# Run the gh CLI; stdout and stderr go to files so a failure is a status, not a warning.
run_gh <- function(gh_args) {
  out <- tempfile("gh-out-")
  err <- tempfile("gh-err-")
  on.exit(unlink(c(out, err)), add = TRUE)
  # system2 does not quote: each argument goes through the shell, so quote it.
  status <- system2("gh", shQuote(gh_args), stdout = out, stderr = err)
  list(status = status, out = readLines(out, warn = FALSE), err = readLines(err, warn = FALSE))
}

if (!nzchar(Sys.which("gh"))) indeterminate("the gh CLI is not on PATH.")
auth <- run_gh(c("auth", "status"))
if (auth$status != 0L) {
  indeterminate("gh is not authenticated: ", paste(auth$err, collapse = " "))
}

issues_path <- file.path(root, "ISSUES.md")
lines <- readLines(issues_path, warn = FALSE)
parsed <- parse_issues_md(lines)
ids <- tryCatch(
  check_open_set(derive_open_ids(lines)),
  error = function(e) {
    indeterminate("open-set check failed: ", conditionMessage(e))
  }
)

# Existing issues, open or closed. @tsv keeps each issue on one line.
listing <- run_gh(c("issue", "list", "--repo", REPO, "--state", "all", "--limit", "1000",
                    "--json", "number,url,body",
                    "--jq", ".[] | [.number, .url, (.body // \"\")] | @tsv"))
if (listing$status != 0L) {
  indeterminate("gh issue list failed: ", paste(listing$err, collapse = " "))
}
parts <- strsplit(listing$out, "\t", fixed = TRUE)
existing <- find_migrated(
  numbers = vapply(parts, function(p) p[[1L]], character(1)),
  urls = vapply(parts, function(p) p[[2L]], character(1)),
  bodies = vapply(parts, function(p) if (length(p) >= 3L) p[[3L]] else "", character(1))
)

plan <- plan_migration(ids, existing)
pick <- function(id) match(id, parsed$sections$local_id)
cat(sprintf("Mode: %s   Repo: %s   Issues to consider: %d\n",
            if (apply) "APPLY" else "DRY RUN", REPO, nrow(plan)))
for (k in seq_len(nrow(plan))) {
  i <- pick(plan$local_id[[k]])
  title <- issue_github_title(plan$local_id[[k]], parsed$sections$title[[i]])
  body <- issue_github_body(plan$local_id[[k]], parsed$bodies[[i]], MIGRATED_ON)
  cat(sprintf("local #%-3d %-6s body lines: %-4d title: %s\n", plan$local_id[[k]],
              if (plan$action[[k]] == "create") "CREATE" else "SKIP", length(body), title))
}

if (!apply) {
  cat("Dry run: nothing written to GitHub, plans/ or ISSUES.md.\n")
  quit(save = "no", status = 0L)
}

rows <- list()
failed <- 0L
for (k in seq_len(nrow(plan))) {
  id <- plan$local_id[[k]]
  i <- pick(id)
  title <- issue_github_title(id, parsed$sections$title[[i]])
  if (plan$action[[k]] == "skip") {
    e <- existing[existing$local_id == id, , drop = FALSE][1L, ]
    rows[[length(rows) + 1L]] <- data.frame(local_id = id, github_number = e$github_number,
      github_url = e$github_url, title = title, migrated_on = MIGRATED_ON, stringsAsFactors = FALSE)
    next
  }
  body_file <- tempfile("issue-body-", fileext = ".md")
  writeLines(issue_github_body(id, parsed$bodies[[i]], MIGRATED_ON), body_file)
  res <- run_gh(c("issue", "create", "--repo", REPO, "--title", title, "--body-file", body_file))
  unlink(body_file)
  url <- trimws(res$out[nzchar(trimws(res$out))])
  url <- if (length(url) > 0L) url[[length(url)]] else ""
  if (res$status != 0L || !grepl("/issues/[0-9]+$", url)) {
    failed <- failed + 1L
    cli::cli_alert_danger("creating local #{id} failed: {paste(res$err, collapse = ' ')}")
    next
  }
  cli::cli_alert_success("local #{id} -> {url}")
  rows[[length(rows) + 1L]] <- data.frame(local_id = id,
    github_number = as.integer(sub("^.*/issues/([0-9]+)$", "\\1", url)),
    github_url = url, title = title, migrated_on = MIGRATED_ON, stringsAsFactors = FALSE)
}

# Write what exists, even after a failure, so a re-run (which skips these) loses nothing.
if (length(rows) > 0L) {
  map <- do.call(rbind, rows)
  map <- map[order(map$local_id), , drop = FALSE]
  utils::write.csv(map, file.path(root, "plans", "issues_md_github_map.csv"), row.names = FALSE)
  writeLines(insert_mapping_table(lines, render_mapping_table(map)), issues_path)
  cli::cli_alert_info("wrote plans/issues_md_github_map.csv and the mapping table in ISSUES.md")
}
if (failed > 0L) {
  cat(sprintf("%d creation(s) failed; re-run --apply to retry them.\n", failed))
  quit(save = "no", status = 1L)
}
quit(save = "no", status = 0L)
