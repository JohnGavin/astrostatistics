testthat::local_edition(3)

# A small ISSUES.md: header, a priority table (#1 open, #2 open, #3 CLOSED, #4 open
# but excluded), then four sections with `---` separators and trailing blanks.
fixture_lines <- function() {
  c(
    "# Open issues",
    "",
    "Header paragraph.",
    "",
    "## Priority order (2026-10-21)",
    "",
    "| Rank | Issue | Theme | Blocked by | Effort |",
    "|------|-------|-------|------------|--------|",
    "| 1 | #1 — charter | Scope | — | Small |",
    "| 2 | #2 — data products | Data | — | Done (survey); open for HF layout |",
    "| — | #3 — an old one — CLOSED 2026-10-31 | Data | — | Small |",
    "| — | #4 — personal notes | Housekeeping | — | Small |",
    "",
    "## Groups by similarity (superseded)",
    "",
    "| 9 | #3 — not a priority row | x | y | z |",
    "",
    "---",
    "",
    "## 1. Charter",
    "",
    "First body line.",
    "",
    "```",
    "code | with | pipes",
    "```",
    "",
    "---",
    "",
    "## 2. Data products",
    "Second body.",
    "",
    "## 3. An old one",
    "Old.",
    "",
    "---",
    "",
    "## 4. Personal notes",
    "Notes.",
    ""
  )
}

test_that("sections split on `## N.` headers and stop at `---`", {
  p <- parse_issues_md(fixture_lines())
  expect_equal(p$sections$local_id, 1:4)
  expect_equal(p$sections$title, c("Charter", "Data products", "An old one", "Personal notes"))
  expect_equal(p$bodies[[1]], c("", "First body line.", "", "```", "code | with | pipes", "```"))
  expect_equal(p$bodies[[2]], c("Second body."))
  expect_equal(p$bodies[[3]], "Old.")
  expect_equal(p$bodies[[4]], "Notes.")
  expect_true(any(p$header == "## Priority order (2026-10-21)"))
  expect_false(any(grepl("^## 1\\.", p$header)))
})

test_that("a file with no numbered section aborts", {
  expect_error(parse_issues_md(c("# x", "text")), "No `## N. Title` section")
})

test_that("the open set comes from the priority table only, and CLOSED rows are out", {
  expect_equal(derive_open_ids(fixture_lines()), c(1L, 2L, 4L))
})

test_that("check_open_set drops the explicit exclusion and passes on a match", {
  derived <- derive_open_ids(fixture_lines())
  expect_equal(check_open_set(derived, expected = c(1L, 2L), excluded = 4L), c(1L, 2L))
})

test_that("check_open_set fails on a planted mismatch, in both directions", {
  derived <- derive_open_ids(fixture_lines())
  # an issue was reopened in the table that the expected list does not know
  expect_error(check_open_set(derived, expected = 1L, excluded = 4L), "differ from the expected")
  # an expected issue is missing from the table
  expect_error(check_open_set(derived, expected = c(1L, 2L, 9L), excluded = 4L), "differ from the expected")
})

test_that("the real ISSUES.md derives exactly the expected open set", {
  real <- readLines(file.path(project_root, "ISSUES.md"), warn = FALSE)
  expect_equal(check_open_set(derive_open_ids(real)), ISSUES_MD_EXPECTED_OPEN_IDS)
  expect_false(6L %in% ISSUES_MD_EXPECTED_OPEN_IDS)
  expect_true(6L %in% derive_open_ids(real))
})

test_that("title and body carry the local ID, the first line and the hidden marker", {
  expect_equal(issue_github_title(27, "Sector 110"), "[local #27] Sector 110")
  b <- issue_github_body(27, c("", "Body line."), migrated_on = "2026-11-14")
  expect_equal(b[[1]], "Migrated from ISSUES.md #27 (frozen archive) on 2026-11-14.")
  expect_true("<!-- issues-md-local-id: 27 -->" %in% b)
  expect_equal(b[length(b)], "Body line.")
  expect_false(any(grepl("^## ", b)))
})

test_that("existing issues are matched by marker, also after gh escapes newlines", {
  bodies <- c(paste(issue_github_body(3, "x"), collapse = "\n"),
              "an unrelated issue",
              paste(issue_github_body(27, "y"), collapse = "\\n"))
  ex <- find_migrated(c("2", "5", "9"), c("u2", "u5", "u9"), bodies)
  expect_equal(ex$local_id, c(3L, 27L))
  expect_equal(ex$github_number, c(2L, 9L))
  expect_equal(ex$github_url, c("u2", "u9"))
})

test_that("find_migrated on no markers gives an empty table with the same columns", {
  ex <- find_migrated("1", "u1", "nothing here")
  expect_equal(nrow(ex), 0L)
  expect_equal(names(ex), c("local_id", "github_number", "github_url"))
})

test_that("the plan skips already migrated IDs and creates the rest (idempotent)", {
  ex <- find_migrated(c("2", "9"), c("u2", "u9"),
                      c(issues_md_marker(3), issues_md_marker(27)))
  plan <- plan_migration(c(1L, 3L, 27L, 28L), ex)
  expect_equal(plan$action, c("create", "skip", "skip", "create"))
  # after creating everything, a second plan creates nothing
  all_done <- find_migrated(as.character(1:4), paste0("u", 1:4), issues_md_marker(c(1, 3, 27, 28)))
  expect_true(all(plan_migration(c(1L, 3L, 27L, 28L), all_done)$action == "skip"))
})

test_that("the mapping table is rendered from the map, sorted, with links", {
  map <- data.frame(local_id = c(27L, 1L), github_number = c(5L, 2L),
                    github_url = c("https://x/issues/5", "https://x/issues/2"),
                    title = c("[local #27] B", "[local #1] A"),
                    migrated_on = "2026-11-14", stringsAsFactors = FALSE)
  expect_snapshot(cat(render_mapping_table(map), sep = "\n"))
})

test_that("the mapping block goes before Priority order and a re-run replaces it", {
  map <- data.frame(local_id = 1L, github_number = 2L, github_url = "https://x/issues/2",
                    title = "[local #1] A", migrated_on = "2026-11-14", stringsAsFactors = FALSE)
  once <- insert_mapping_table(fixture_lines(), render_mapping_table(map))
  at_map <- which(once == MAPPING_HEADING)
  at_prio <- grep("^## Priority order", once)
  expect_length(at_map, 1L)
  expect_lt(at_map, at_prio)
  map$github_number <- 7L
  twice <- insert_mapping_table(once, render_mapping_table(map))
  expect_length(which(twice == MAPPING_HEADING), 1L)
  expect_true(any(grepl("[#7](https://x/issues/2)", twice, fixed = TRUE)))
  expect_false(any(grepl("[#2](", twice, fixed = TRUE)))
  # everything else is untouched
  block <- which(twice == MAPPING_HEADING):(grep("^## Priority order", twice) - 1L)
  expect_equal(twice[-block], fixture_lines())
})
