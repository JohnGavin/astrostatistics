# The dashboard's chart catalogue (dashboard/catalogue.csv) and the checks that
# keep it, the renderers in dashboard/lib/charts.js and the pages equal.
# One row per chart. The catalogue drives the tabs; nothing lists a chart twice.

DASHBOARD_CATALOGUE_COLUMNS <- c(
  "chart_name", "page", "hierarchy_level", "viz_type", "variables", "title",
  "tab_label", "tab_term", "internal", "repeats"
)

# The data hierarchy (plan 0008): one page per level. Transit and cadence pages
# are deferred, so no chart may name them yet.
DASHBOARD_LEVELS <- c("sector", "star", "signal", "transit", "cadence")

# Page -> the hierarchy level whose unit of observation its charts show, and the
# file that holds it. The Calibration page is sector-level (advanced).
DASHBOARD_PAGES <- list(
  sector = list(level = "sector", file = "index.qmd"),
  star = list(level = "star", file = "star.qmd"),
  signal = list(level = "signal", file = "signal.qmd"),
  calibration = list(level = "sector", file = "calibration.qmd"),
  # one star with a published signal, kept out of the sample (plans/0011)
  control = list(level = "star", file = "control.qmd"),
  # the frozen forecast of that star's next transits and its backtest (plans/0026)
  predictions = list(level = "star", file = "predictions.qmd")
)

# No bar charts and no pie charts: dot plots, lines, points, histograms (drawn
# as step lines) and tables.
DASHBOARD_VIZ_TYPES <- c("dot", "line", "point", "histogram", "table")

DASHBOARD_TAB_LABEL_MAX <- 14L

# Columns of the hosted tables (README of the Hugging Face dataset). Every
# variable a chart names must be one of these.
DASHBOARD_SCHEMA <- list(
  stars = c("tic_id", "status", "tessmag", "radius", "teff", "camera", "ccd",
            "ra", "dec", "search_status", "n_binned", "noise_ppm",
            "flipped_best_snr", "best_snr", "n_signals", "cad_offset",
            "cad_bytes", "cad_rows"),
  signals = c("tic_id", "rank", "period", "t0", "duration", "depth",
              "depth_err", "snr", "power", "depth_odd", "depth_even",
              "odd_even_sigma"),
  events = c("tic_id", "rank", "time", "depth", "n_in", "snr"),
  calibration = c("kind", "tic_id", "inj_period", "inj_depth", "best_period",
                  "best_snr", "recovered", "recovered_alias", "seconds"),
  threshold = c("metric", "value"),
  cadences = c("tic_id", "time", "flux", "flux_err", "quality"),
  # positive-control tables (R/control.R sets the controls columns)
  controls = CONTROL_COLUMNS,
  control_events = c("tic_id", "rank", "time", "depth", "n_in", "snr",
                     "edge_distance_days", "near_edge"),
  control_cadences = c("tic_id", "time", "flux", "flux_err", "segment"),
  # the project database's tables (plans/0026; R/forecast.R forecast_tables())
  forecasts = c("example", "star", "signal", "source", "sector", "cycle", "median", "lo68", "hi68", "lo95", "hi95",
                "scale_s", "n_alias", "frozen_sha256", "record_status", "note", "ours_label", "median_utc", "inner", "outer"),
  forecast_components = c("example", "source", "cycle", "alias", "weight", "mean", "sd", "mean_utc", "weight_cut"),
  observations = c("example", "star", "signal", "kind", "sector", "cycle", "t_obs", "sigma_obs", "status", "t_obs_utc"),
  scores = c("example", "source", "kind", "sector", "cycle", "cdf_at_obs", "log_score", "abs_error", "inside_68", "inside_95",
             "outcome", "reason", "cdf_at_obs_lo", "cdf_at_obs_hi"),
  # the forecast history (plan 0029; R/forecast_history.R): one row per run, forecast and component, with `changed` derived.
  # Typed out because R/ files load in name order, so FORECAST_HISTORY_HEADER does not exist yet here; test-forecast-history.R
  # fails when this list and that header differ.
  forecast_history = c("run_key", "run_utc", "git_sha", "git_dirty", "r_version", "code_hash", "settings_hash", "inputs_hash",
                       "env_hash", "forecast_hash", "frozen_sha256", "row_hash", "row_type", "star", "signal", "source", "sector",
                       "cycle", "alias", "weight", "mean_btjd", "sd_d", "median_btjd", "lo68_btjd", "hi68_btjd", "lo95_btjd",
                       "hi95_btjd", "scale_s", "n_alias", "hyp", "changed")
)

read_catalogue <- function(path) {
  if (!file.exists(path)) {
    cli::cli_abort(c("x" = "The chart catalogue {.path {path}} does not exist."))
  }
  utils::read.csv(path, stringsAsFactors = FALSE, colClasses = "character")
}

# Renderer names registered in the chart sources (`path`: one file or several,
# usually chart_sources(dir)): the keys of `export const REGISTRY = { name:
# renderFunction, ... };`, which must appear once across them.
registry_names_from_js <- function(path) {
  lines <- unlist(lapply(path, readLines, warn = FALSE))
  start <- grep("^export const REGISTRY = \\{", lines)
  if (length(start) != 1L) {
    cli::cli_abort(c("x" = "Expected exactly one REGISTRY block in {.path {path}}."))
  }
  end <- start + which(grepl("^\\};", lines[-seq_len(start)]))[1]
  body <- lines[(start + 1L):(end - 1L)]
  sub("^\\s*([a-z0-9_]+):.*$", "\\1", body[grepl("^\\s*[a-z0-9_]+:", body)])
}

# Everything wrong with a catalogue, as a character vector (empty = fine).
#   renderers: names registered in charts.js
#   page_text: named list, page -> text of its .qmd (NULL skips the page check)
catalogue_problems <- function(cat, renderers, page_text = NULL,
                               schema = DASHBOARD_SCHEMA) {
  p <- character()
  add <- function(...) p <<- c(p, paste0(...))
  missing_cols <- setdiff(DASHBOARD_CATALOGUE_COLUMNS, names(cat))
  if (length(missing_cols) > 0) {
    return(paste0("missing column: ", missing_cols))
  }
  if (nrow(cat) == 0) {
    return("the catalogue has no rows")
  }
  dup <- unique(cat$chart_name[duplicated(cat$chart_name)])
  for (d in dup) add("chart_name is not unique: ", d)
  bad_name <- cat$chart_name[!grepl("^[a-z][a-z0-9_]*$", cat$chart_name)]
  for (b in bad_name) add("chart_name is not snake_case: ", b)

  for (i in seq_len(nrow(cat))) {
    r <- cat[i, ]
    who <- paste0(r$chart_name, ": ")
    page <- DASHBOARD_PAGES[[r$page]]
    if (is.null(page)) {
      add(who, "unknown page '", r$page, "'")
    } else if (!identical(r$hierarchy_level, page$level)) {
      add(who, "hierarchy_level '", r$hierarchy_level, "' is not the page's unit of observation '", page$level, "'")
    }
    if (!r$hierarchy_level %in% DASHBOARD_LEVELS) {
      add(who, "hierarchy_level '", r$hierarchy_level, "' is not one of ", paste(DASHBOARD_LEVELS, collapse = ", "))
    }
    if (!r$viz_type %in% DASHBOARD_VIZ_TYPES) {
      add(who, "viz_type '", r$viz_type, "' is not allowed (no bar or pie charts): ", paste(DASHBOARD_VIZ_TYPES, collapse = ", "))
    }
    vars <- strsplit(r$variables, ";", fixed = TRUE)[[1]]
    if (length(vars) == 0 || any(!nzchar(vars))) {
      add(who, "variables is empty")
    }
    unknown <- setdiff(vars, unlist(schema, use.names = FALSE))
    if (length(unknown) > 0) {
      add(who, "variables not in the hosted tables: ", paste(unknown, collapse = ", "))
    }
    if (!grepl("\\?$", r$title)) add(who, "title is not phrased as a question (no trailing ?)")
    if (grepl("[0-9]", r$title)) add(who, "title holds a typed number")
    if (!nzchar(trimws(r$tab_label))) add(who, "tab_label is empty")
    if (nchar(r$tab_label) > DASHBOARD_TAB_LABEL_MAX) {
      add(who, "tab_label '", r$tab_label, "' is longer than ", DASHBOARD_TAB_LABEL_MAX, " characters")
    }
    if (!nzchar(trimws(r$tab_term))) add(who, "tab_term is empty: every tab label is a glossary link")
    if (!r$internal %in% c("yes", "no")) add(who, "internal must be yes or no")
    if (!r$repeats %in% c("none", "signal")) add(who, "repeats must be none or signal")
    if (identical(r$repeats, "signal") && !identical(r$page, "star")) {
      add(who, "repeats = signal only makes sense on the star page")
    }
  }

  # a tab label is unique within its page; a repeating tab is numbered at run
  # time, so its label is only the prefix
  for (pg in unique(cat$page)) {
    labs <- cat$tab_label[cat$page == pg]
    for (l in unique(labs[duplicated(labs)])) add("page ", pg, ": tab_label '", l, "' is used twice")
  }

  for (n in setdiff(cat$chart_name, renderers)) add(n, ": listed in the catalogue but has no renderer in charts.js")
  for (n in setdiff(renderers, cat$chart_name)) add(n, ": has a renderer in charts.js but is not in the catalogue")

  if (!is.null(page_text)) {
    for (pg in unique(cat$page)) {
      txt <- page_text[[pg]]
      if (is.null(txt)) {
        add("page ", pg, ": no page file was read")
      } else if (!grepl(sprintf("mountPage(\"%s\"", pg), txt, fixed = TRUE)) {
        add("page ", pg, ": its file does not call charts.mountPage(\"", pg, "\", ...)")
      }
    }
  }
  p
}

# The tab_term of each chart against the glossary's term ids: empty or unknown.
catalogue_term_problems <- function(cat, term_ids) {
  p <- character()
  for (i in seq_len(nrow(cat))) {
    t <- trimws(cat$tab_term[i])
    if (!nzchar(t)) {
      p <- c(p, paste0(cat$chart_name[i], ": tab_term is empty: every tab label is a glossary link"))
    } else if (!t %in% term_ids) {
      p <- c(p, paste0(cat$chart_name[i], ": tab_term '", t, "' is not a glossary term"))
    }
  }
  p
}

# Read the catalogue, the renderers and the pages of a dashboard directory and
# abort with every problem found.
validate_dashboard_catalogue <- function(dir) {
  cat <- read_catalogue(file.path(dir, "catalogue.csv"))
  files <- vapply(DASHBOARD_PAGES, function(x) x$file, character(1))
  text <- lapply(files, function(f) {
    path <- file.path(dir, f)
    if (file.exists(path)) paste(readLines(path, warn = FALSE), collapse = "\n") else NULL
  })
  problems <- catalogue_problems(cat, registry_names_from_js(chart_sources(dir)), text)
  glossary <- file.path(dir, "glossary.json")
  if (file.exists(glossary)) {
    problems <- unique(c(problems, catalogue_term_problems(cat, names(jsonlite::read_json(glossary)$terms))))
  }
  if (length(problems) > 0) {
    cli::cli_abort(c("x" = "The dashboard catalogue has {length(problems)} problem{?s}.",
                     stats::setNames(problems, rep("i", length(problems)))))
  }
  invisible(cat)
}
