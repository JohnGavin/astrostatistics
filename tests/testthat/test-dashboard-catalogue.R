testthat::local_edition(3)

dash_dir <- file.path(project_root, "dashboard")

good_catalogue <- function() {
  data.frame(
    chart_name = c("sector_a", "star_b"),
    page = c("sector", "star"),
    hierarchy_level = c("sector", "star"),
    viz_type = c("dot", "line"),
    variables = c("best_snr;tic_id", "time;flux"),
    title = c("Which stars stand out?", "What does the light curve look like?"),
    tab_label = c("Stars", "Light curve"),
    tab_term = c("tic", "light-curve"),
    internal = c("no", "no"),
    repeats = c("none", "none"),
    stringsAsFactors = FALSE
  )
}

test_that("the shipped catalogue agrees with the renderers and the pages", {
  expect_no_error(validate_dashboard_catalogue(dash_dir))
  cat <- read_catalogue(file.path(dash_dir, "catalogue.csv"))
  expect_gt(nrow(cat), 5)
  expect_setequal(registry_names_from_js(file.path(dash_dir, "lib", "charts.js")), cat$chart_name)
})

test_that("a good catalogue has no problems, and each planted fault is named", {
  ok <- good_catalogue()
  expect_identical(catalogue_problems(ok, c("sector_a", "star_b")), character(0))

  bad <- good_catalogue()
  bad$viz_type[1] <- "bar"                     # no bar charts
  bad$hierarchy_level[2] <- "sector"           # not the page's unit of observation
  bad$variables[2] <- "time;nonsense_column"   # not in the hosted tables
  bad$tab_label[2] <- "A much too long tab label"
  bad$title[1] <- "Stars above 99 percent."    # not a question, typed number
  bad$chart_name[2] <- "sector_a"              # duplicate name
  problems <- catalogue_problems(bad, "sector_a")
  expect_gt(length(problems), 5)
  expect_snapshot(cat(problems, sep = "\n"))
})

test_that("tab labels are unique per page and short", {
  dup <- good_catalogue()
  dup$page[2] <- "sector"
  dup$hierarchy_level[2] <- "sector"
  dup$tab_label[2] <- "Stars"
  expect_match(catalogue_problems(dup, c("sector_a", "star_b")), "tab_label 'Stars' is used twice", all = FALSE)

  cat <- read_catalogue(file.path(dash_dir, "catalogue.csv"))
  expect_true(all(nchar(cat$tab_label) <= DASHBOARD_TAB_LABEL_MAX))
  expect_false(any(duplicated(paste(cat$page, cat$tab_label))))
  # the tabs each page opens with, written out so a change is reviewed
  expect_snapshot(print(cat[, c("page", "tab_label", "internal", "repeats")], row.names = FALSE))
})

test_that("a chart with no renderer, or a renderer with no chart, is reported", {
  ok <- good_catalogue()
  expect_match(catalogue_problems(ok, "sector_a"), "no renderer", all = FALSE)
  expect_match(catalogue_problems(ok, c("sector_a", "star_b", "orphan")), "not in the catalogue", all = FALSE)
})

test_that("a page file that never mounts its charts is reported", {
  ok <- good_catalogue()
  pages <- list(sector = 'charts.mountPage("sector", a)', star = "nothing here")
  expect_match(catalogue_problems(ok, c("sector_a", "star_b"), pages), "page star", all = FALSE)
  expect_length(catalogue_problems(ok, c("sector_a", "star_b"),
                                   list(sector = 'charts.mountPage("sector", a)',
                                        star = 'charts.mountPage("star", a)')), 0)
})

test_that("every page's charts sit at that page's hierarchy level", {
  cat <- read_catalogue(file.path(dash_dir, "catalogue.csv"))
  for (pg in unique(cat$page)) {
    expect_true(all(cat$hierarchy_level[cat$page == pg] == DASHBOARD_PAGES[[pg]]$level), info = pg)
  }
  expect_true(all(cat$hierarchy_level %in% DASHBOARD_LEVELS))
  expect_false(any(grepl("bar|pie", cat$viz_type)))
})

test_that("the dataset id and the library version have one home each", {
  dash_js <- readLines(file.path(dash_dir, "lib", "dash.js"), warn = FALSE)
  repo <- sub('^.*HF_REPO\\s*=\\s*"([^"]+)".*$', "\\1", grep("^export const HF_REPO", dash_js, value = TRUE))
  expect_identical(repo, CONFIG$hf_repo)
  timing <- readLines(file.path(project_root, "browser", "read_timing.html"), warn = FALSE)
  ver <- sub('^.*DUCKDB_WASM_VERSION\\s*=\\s*"([^"]+)".*$', "\\1", grep("^const DUCKDB_WASM_VERSION", timing, value = TRUE))
  expect_identical(unname(js_versions(dash_js)["duckdbWasm"]), ver)
})

test_that("every tab label names a glossary term, and an empty or unknown one is reported", {
  ok <- good_catalogue()
  ids <- c("tic", "light-curve", "snr")
  expect_identical(catalogue_term_problems(ok, ids), character(0))
  empty <- good_catalogue()
  empty$tab_term[1] <- ""
  expect_match(catalogue_term_problems(empty, ids), "sector_a: tab_term is empty", all = FALSE)
  unknown <- good_catalogue()
  unknown$tab_term[2] <- "no-such-term"
  expect_match(catalogue_term_problems(unknown, ids), "star_b: tab_term 'no-such-term' is not a glossary term", all = FALSE)
  expect_match(catalogue_problems(empty, c("sector_a", "star_b")), "tab_term is empty", all = FALSE)
  # the shipped catalogue against the shipped glossary
  cat <- read_catalogue(file.path(dash_dir, "catalogue.csv"))
  g <- jsonlite::read_json(file.path(dash_dir, "glossary.json"))
  expect_identical(catalogue_term_problems(cat, names(g$terms)), character(0))
})
