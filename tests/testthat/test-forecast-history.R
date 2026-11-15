# plans/0029-forecast-history.md: the point-in-time history of the recomputed forecast. Files live in withr::local_tempdir();
# no test writes to plans/. Each numbered test of the plan names the stub it must be seen red against; the stubs are run
# from a scratch script (recorded in the plan's dated note), and the scratch-project tests carry their own negative controls.

fh_git <- list(git_sha = "abcdef123456", git_dirty = FALSE)

fh_table <- function(median = 4345.123456) {
  tibble::tibble(
    row_type = c("forecast", "forecast", "component", "component", "component"), star = 4206066, signal = "A",
    source = c("ours", "ours_naive", "ours", "ours", "ours_naive"), sector = 110L, cycle = 1L,
    alias = c(NA, NA, 1L, 2L, 1L), weight = c(NA, NA, 0.7, 0.3, 1), mean_btjd = c(NA, NA, median, median + 0.1, median),
    sd_d = c(NA, NA, 0.01, 0.02, 0.03), median_btjd = c(median, median + 0.01, NA, NA, NA),
    lo68_btjd = c(median - 0.1, median - 0.2, NA, NA, NA), hi68_btjd = c(median + 0.1, median + 0.2, NA, NA, NA),
    lo95_btjd = c(median - 0.3, median - 0.4, NA, NA, NA), hi95_btjd = c(median + 0.3, median + 0.4, NA, NA, NA),
    scale_s = c(1.1, NA, NA, NA, NA), n_alias = c(2L, 1L, NA, NA, NA))
}
fh_hyp <- function() tibble::tibble(source = "ours", cycle = 1L, alias = 1:2, hyp = c(3L, 5L))
fh_inputs <- function(flux_hash = "f1") {
  tibble::tibble(input = c("claims", "light_curve", "light_curve"), part = c("file", "32", "98"),
                 source = c("controls/article_claims.csv", "https://example.org/s0032", "https://example.org/s0098"),
                 content_hash = c("c1", flux_hash, "f2"))
}
fh_env <- function(dir, text = "env v1") {
  p <- file.path(dir, "default.nix")
  writeLines(text, p)
  p
}
fh_paths <- function(dir) c(file.path(dir, "forecast_history.csv"), file.path(dir, "forecast_history_sources.csv"))
fh_now <- function(i) as.POSIXct("2026-11-14 12:00:00", tz = "UTC") + 60 * i

# One run of the real append function with defaults a test overrides.
fh_run <- function(dir, i, table = fh_table(), code = "code1", settings = list(cfg_a = list(x = 1)), inputs = fh_inputs(),
                   env = file.path(dir, "default.nix"), tol = 1e-6) {
  p <- fh_paths(dir)
  forecast_history_append(table, fh_hyp(), code, settings, inputs, env, "frozen_sha", tol, p[1], p[2], now = fh_now(i), git = fh_git)
}
fh_groups <- function(csv) {
  d <- utils::read.csv(csv, colClasses = "character", na.strings = character(0))
  length(unique(paste(d$run_utc, d$run_key)))
}
fh_bytes <- function(path) readBin(path, "raw", n = file.size(path))

test_that("the canonical hash tells apart type, length and order, and ignores list order of names", {
  h <- forecast_history_hash
  expect_equal(h(1), h(1))
  expect_false(h(1) == h("1"))
  expect_false(h(1) == h(TRUE))
  expect_false(h(1) == h(c(1, 1)))
  expect_false(h(c("a\tb", "c")) == h(c("a", "b\tc")))
  expect_false(h(NA_character_) == h("NA"))
  expect_equal(h(list(a = 1, b = "x")), h(list(b = "x", a = 1)))
  expect_false(h(list(1, "x")) == h(list("x", 1)))
  expect_equal(h(-0), h(0))
  expect_equal(nchar(h(1)), 64L)
})

test_that("the first run adds one group of rows, with hyp joined on the component rows only", {
  dir <- withr::local_tempdir()
  fh_env(dir)
  fh_run(dir, 1)
  p <- fh_paths(dir)
  d <- utils::read.csv(p[1], colClasses = "character", na.strings = character(0))
  expect_equal(nrow(d), nrow(fh_table()))
  expect_identical(names(d), FORECAST_HISTORY_HEADER)
  expect_equal(d$hyp, c("", "", "3", "5", ""))   # ours alias 1 -> hypothesis 3, alias 2 -> 5; forecast rows and the naive one: none
  expect_true(all(d$git_dirty == "FALSE"))
  s <- utils::read.csv(p[2], colClasses = "character")
  expect_equal(nrow(s), 3L)
  expect_true(all(s$run_key == d$run_key[1]))
  h <- forecast_history_read(p)
  expect_equal(unique(h$history$changed), "first record")
  expect_equal(h$history$hyp, c(NA, NA, 3L, 5L, NA))
})

test_that("test 1: a rerun with nothing changed adds no group and the bytes do not change", {
  dir <- withr::local_tempdir()
  fh_env(dir)
  fh_run(dir, 1)
  before <- lapply(fh_paths(dir), fh_bytes)
  fh_run(dir, 2)
  expect_identical(lapply(fh_paths(dir), fh_bytes), before)
  expect_equal(fh_groups(fh_paths(dir)[1]), 1L)
})

test_that("test 2: a changed setting with the same forecast adds a group whose cause is settings only", {
  dir <- withr::local_tempdir()
  fh_env(dir)
  fh_run(dir, 1)
  fh_run(dir, 2, settings = list(cfg_a = list(x = 2)))
  p <- fh_paths(dir)
  expect_equal(fh_groups(p[1]), 2L)
  h <- forecast_history_read(p)$history
  expect_equal(unique(h$changed), c("first record", "settings"))
  d <- utils::read.csv(p[1], colClasses = "character")
  a <- d[d$run_utc == format(fh_now(1), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), ]
  b <- d[d$run_utc == format(fh_now(2), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), ]
  expect_false(a$settings_hash[1] == b$settings_hash[1])
  expect_equal(a$code_hash[1], b$code_hash[1])
  expect_equal(a$inputs_hash[1], b$inputs_hash[1])
  expect_equal(a$forecast_hash[1], b$forecast_hash[1])
})

test_that("a change of the drift tolerance is attributed to settings, and a code or inputs change to those", {
  dir <- withr::local_tempdir()
  fh_env(dir)
  fh_run(dir, 1)
  fh_run(dir, 2, settings = list(cfg_a = list(forecast_drift_tol_d = 1e-3)), tol = 1e-3)
  fh_run(dir, 3, settings = list(cfg_a = list(forecast_drift_tol_d = 1e-3)), tol = 1e-3, code = "code2", inputs = fh_inputs("f9"))
  h <- forecast_history_read(fh_paths(dir))$history
  ch <- h$changed[!duplicated(paste(h$run_utc, h$run_key))]
  expect_equal(ch, c("first record", "settings", "code;inputs"))
})

test_that("test 3: A, B, A gives three groups; the sources of A are not added twice", {
  dir <- withr::local_tempdir()
  fh_env(dir)
  fh_run(dir, 1)
  fh_run(dir, 2, code = "code2")
  fh_run(dir, 3)
  p <- fh_paths(dir)
  expect_equal(fh_groups(p[1]), 3L)
  s <- utils::read.csv(p[2], colClasses = "character")
  expect_equal(anyDuplicated(paste(s$run_key, s$input, s$part)), 0L)
  d <- utils::read.csv(p[1], colClasses = "character")
  expect_true(all(d$run_key %in% s$run_key))      # every run has source rows
  expect_equal(length(unique(s$run_key)), 2L)
})

test_that("a lost sources file is re-added for the latest key even when the history needs no row", {
  dir <- withr::local_tempdir()
  fh_env(dir)
  fh_run(dir, 1)
  p <- fh_paths(dir)
  unlink(p[2])
  fh_run(dir, 2)
  expect_equal(fh_groups(p[1]), 1L)
  expect_equal(nrow(utils::read.csv(p[2])), 3L)
})

test_that("test 4: an edited past row stops the append, naming the row, and nothing is written", {
  dir <- withr::local_tempdir()
  fh_env(dir)
  fh_run(dir, 1)
  p <- fh_paths(dir)
  txt <- readLines(p[1])
  txt[3] <- sub("ours", "oursX", txt[3], fixed = TRUE)
  writeLines(txt, p[1])
  before <- lapply(p, fh_bytes)
  expect_error(fh_run(dir, 2, code = "code2"), "row_hash")
  expect_identical(lapply(p, fh_bytes), before)
  expect_error(fh_run(dir, 2, code = "code2"), "line 3")
})

test_that("test 4b: an append that rewrites earlier bytes is caught by the prefix check and the original bytes are put back", {
  dir <- withr::local_tempdir()
  fh_env(dir)
  fh_run(dir, 1)
  p <- fh_paths(dir)
  before <- lapply(p, fh_bytes)
  local_override("forecast_history_write_rows", function(csv, rows) {
    txt <- readLines(csv)
    txt[2] <- paste0(txt[2], " ")
    writeLines(txt, csv)
    utils::write.table(rows, csv, append = TRUE, sep = ",", quote = TRUE, row.names = FALSE, col.names = FALSE)
  })
  expect_error(fh_run(dir, 2, code = "code2"), "changed bytes")
  expect_identical(lapply(p, fh_bytes), before)
})

test_that("a history with a different header stops the run before anything is written", {
  dir <- withr::local_tempdir()
  fh_env(dir)
  p <- fh_paths(dir)
  writeLines('"a","b"', p[1])
  expect_error(fh_run(dir, 1), "expected columns")
  expect_false(file.exists(p[2]))
})

test_that("the code hash ignores comments and whitespace, follows the call graph, and changes with a body", {
  env <- new.env()
  eval(parse(text = "leaf <- function(x) {\n  x + 1   # one\n}\nroot <- function(x) leaf(x) * K\nK <- 2", keep.source = TRUE), env)
  base <- forecast_history_code_hash("root", env)
  eval(parse(text = "leaf <- function(x) {\n\n    x   +   1\n  # a different comment\n}", keep.source = TRUE), env)
  expect_equal(forecast_history_code_hash("root", env), base)
  expect_equal(forecast_history_code_walk("root", env), c("leaf", "root"))
  eval(parse(text = "leaf <- function(x) x + 2", keep.source = TRUE), env)
  expect_false(forecast_history_code_hash("root", env) == base)
  eval(parse(text = "leaf <- function(x) {\n  x + 1\n}", keep.source = TRUE), env)
  expect_equal(forecast_history_code_hash("root", env), base)
  assign("K", 3, envir = env)                 # a project constant the functions name
  expect_false(forecast_history_code_hash("root", env) == base)
  expect_error(forecast_history_code_hash("no_such_function", env), "not functions")
})

test_that("test 12: a median near 4345 BTJD moved by more than the tolerance changes forecast_hash, one moved by far less does not", {
  tol <- 1e-6
  h <- function(m) forecast_history_forecast_hash(fh_table(m), tol)
  expect_false(h(4345.123456) == h(4345.123456 + 1e-3))
  expect_false(h(4345.123456) == h(4345.123456 + 5e-6))
  expect_equal(h(4345.123456), h(4345.123456 + 2e-9))
  expect_equal(h(4345.123456), h(4345.123456 - 2e-9))
  t_na <- fh_table()
  t_nan <- t_na
  t_na$weight[1] <- NA_real_
  t_nan$weight[1] <- NaN
  expect_equal(forecast_history_forecast_hash(t_na, tol), forecast_history_forecast_hash(t_nan, tol))   # NA and NaN are one
  expect_error(forecast_history_forecast_hash(fh_table(), 0), "positive")
  # the drift file and the hash compare the same columns
  expect_identical(FORECAST_COMPARED_COLUMNS, c("weight", "mean_btjd", "sd_d", "median_btjd", "lo68_btjd", "hi68_btjd",
                                               "lo95_btjd", "hi95_btjd", "scale_s"))
})

test_that("forecast_tables carries the history tables, empty when none is given", {
  dir <- withr::local_tempdir()
  fh_env(dir)
  fh_run(dir, 1)
  fh_run(dir, 2, code = "code2")
  hist <- forecast_history_read(fh_paths(dir))
  expect_equal(nrow(hist$history), 10L)
  expect_equal(names(hist$history)[length(names(hist$history))], "changed")
  e <- forecast_history_empty()
  expect_equal(nrow(e$history), 0L)
  expect_identical(names(e$history), names(hist$history))
  expect_identical(names(e$sources), names(hist$sources))
  expect_identical(sapply(e$history, class), sapply(hist$history, class))
})

test_that("the dashboard schema, the export's empty frame and the history table have the same columns", {
  cols <- c(FORECAST_HISTORY_HEADER, "changed")
  expect_identical(DASHBOARD_SCHEMA$forecast_history, cols)
  expect_identical(names(forecast_history_empty()$history), cols)
  expect_true("forecast_history" %in% ARTIFACT_FORECAST_TABLES)
})

# ---- git: across commits (test 11) -------------------------------------------------------------------------------------------

fh_git_cmd <- function(dir, ...) {
  r <- forecast_history_run_git(c("-c", "user.name=t", "-c", "user.email=t@example.org", ...), dir)
  if (r$status != 0L) {
    cli::cli_abort(c("x" = "scratch git failed: {.code git {paste(c(...), collapse = ' ')}}", "i" = "status {r$status}: {paste(r$out, collapse = ' / ')}"))
  }
  invisible(r$out)
}
fh_repo <- function() {
  dir <- withr::local_tempdir(.local_envir = parent.frame())
  fh_git_cmd(dir, "init", "-q", "-b", "main")
  dir
}

test_that("test 11: a branch that only appends passes, a rewritten old row fails, no prior history passes, an unresolved ref is indeterminate", {
  skip_if(nzchar(Sys.which("git")) == FALSE, "git is not installed")
  dir <- fh_repo()
  f <- "forecast_history.csv"
  writeLines(c("h", "row1", "row2"), file.path(dir, f))
  fh_git_cmd(dir, "add", f)
  fh_git_cmd(dir, "commit", "-q", "-m", "base")
  fh_git_cmd(dir, "update-ref", "refs/remotes/origin/main", "HEAD")
  # the branch appends
  fh_git_cmd(dir, "checkout", "-q", "-b", "feature")
  cat("row3\n", file = file.path(dir, f), append = TRUE)
  fh_git_cmd(dir, "commit", "-q", "-am", "append")
  # main moves on with its own append; the merge base is still the base commit
  fh_git_cmd(dir, "checkout", "-q", "main")
  cat("main-row\n", file = file.path(dir, f), append = TRUE)
  fh_git_cmd(dir, "commit", "-q", "-am", "main-append")
  fh_git_cmd(dir, "update-ref", "refs/remotes/origin/main", "HEAD")
  fh_git_cmd(dir, "checkout", "-q", "feature")
  ok <- forecast_history_prefix_check(dir, f)
  expect_equal(ok$status, "PASS")
  # a branch-side rewrite of a past row (planted)
  writeLines(c("h", "row1-edited", "row2", "row3"), file.path(dir, f))
  bad <- forecast_history_prefix_check(dir, f)
  expect_equal(bad$status, "FAIL")
  expect_match(bad$reason, "forecast_history.csv")
  # a file absent at the merge base: this branch's own case
  writeLines("new", file.path(dir, "other.csv"))
  none <- forecast_history_prefix_check(dir, "other.csv")
  expect_equal(none$status, "PASS")
  expect_match(none$reason, "no prior history")
  # the ref does not resolve: INDETERMINATE with the reason, never a pass
  nf <- forecast_history_prefix_check(dir, f, ref = "origin/nope")
  expect_equal(nf$status, "INDETERMINATE")
  expect_match(nf$reason, "does not resolve")
})

test_that("test 11 on this checkout: the committed history is a byte prefix of the working copy at the merge base with origin/main", {
  res <- forecast_history_prefix_check(project_root, c("plans/forecast_history.csv", "plans/forecast_history_sources.csv"))
  if (identical(res$status, "INDETERMINATE")) {
    skip(paste("INDETERMINATE:", res$reason))
  }
  expect_equal(res$status, "PASS", info = res$reason)
})

# ---- the pipeline's own wiring (tests 6 and 8) -------------------------------------------------------------------------------

fh_ancestors <- function(edges, x) {
  seen <- character()
  todo <- x
  while (length(todo) > 0L) {
    t <- todo[1L]
    todo <- todo[-1L]
    new <- setdiff(edges$from[edges$to == t], c(seen, x))
    seen <- c(seen, new)
    todo <- c(todo, new)
  }
  unique(seen)
}
# The cfg_* lists a command passes in its `settings` argument, and what is missing from `wanted`.
fh_settings_named <- function(command) {
  call <- parse(text = command)[[1]]
  names(as.list(call$settings))[-1]
}
fh_uncovered <- function(named, wanted) setdiff(wanted, named)

test_that("test 6: the settings hashed are exactly the cfg_* ancestors of forecast_table, and the code roots cover its commands", {
  skip_if_not_installed("callr")
  net <- withr::with_dir(project_root, targets::tar_network(targets_only = TRUE, outdated = FALSE, callr_function = callr::r))
  man <- withr::with_dir(project_root, targets::tar_manifest(fields = c("name", "command"), callr_function = callr::r))
  anc <- fh_ancestors(net$edges, "forecast_table")
  cfgs <- sort(grep("^cfg_", anc, value = TRUE))
  expect_gt(length(cfgs), 5L)
  named <- fh_settings_named(man$command[man$name == "forecast_history_file"])
  expect_setequal(named, cfgs)
  expect_length(fh_uncovered(named, cfgs), 0L)
  # a planted extra cfg_* ancestor in a scratch copy of the manifest is reported
  expect_equal(fh_uncovered(named, c(cfgs, "cfg_planted")), "cfg_planted")
  # every project function named in those ancestors' commands is a code root
  fns <- Filter(function(n) is.function(get(n, envir = globalenv())), ls(globalenv()))
  cmds <- man$command[man$name %in% c(anc, "forecast_table")]
  used <- sort(unique(unlist(lapply(cmds, function(cmd) intersect(all.names(parse(text = cmd)[[1]]), fns)))))
  expect_gt(length(used), 5L)
  expect_length(setdiff(used, FORECAST_HISTORY_CODE_ROOTS), 0L)
  expect_equal(setdiff(c(used, "planted_function"), FORECAST_HISTORY_CODE_ROOTS), "planted_function")
  expect_length(setdiff(FORECAST_HISTORY_CODE_ROOTS, fns), 0L)
})

test_that("test 8: one database writer, one history writer inside forecast_history_file, and forecast_db names that target", {
  skip_if_not_installed("callr")
  calls <- function(path, fn) {
    pd <- utils::getParseData(parse(path, keep.source = TRUE))
    sum(pd$token == "SYMBOL_FUNCTION_CALL" & pd$text == fn)
  }
  files <- c(file.path(project_root, "_targets.R"), list.files(file.path(project_root, "R"), "\\.R$", full.names = TRUE),
             list.files(file.path(project_root, "scripts"), "\\.R$", full.names = TRUE))
  expect_equal(sum(vapply(files, calls, numeric(1), fn = "forecast_db_write")), 1L)
  expect_equal(sum(vapply(files, calls, numeric(1), fn = "forecast_history_append")), 1L)
  man <- withr::with_dir(project_root, targets::tar_manifest(fields = c("name", "command"), callr_function = callr::r))
  owner <- man$name[grepl("forecast_history_append(", man$command, fixed = TRUE)]
  expect_equal(owner, "forecast_history_file")
  uses_target <- function(cmd) grepl("forecast_history_file", cmd, fixed = TRUE)
  expect_true(uses_target(man$command[man$name == "forecast_db"]))
  # a planted forecast_db that reads the CSV by path is reported
  planted <- 'forecast_db_write(forecast_tables(x, history = forecast_history_read(c("plans/forecast_history.csv", "plans/s.csv"))), path)'
  expect_false(uses_target(planted))
})

# ---- a real tar_make in a scratch project (tests 5, 9, 10) ----------------------------------------------------------------

# A scratch project with a toy forecast whose table ignores the setting, the real history functions, and a history target that
# takes the cfg_* list, the code hash and default.nix as arguments. `pass_cfg`, `as_file` and `pass_env` build the negative
# controls: a target without the cfg_* argument, without format = "file", or without the env_file argument.
fh_scratch <- function(pass_cfg = TRUE, as_file = TRUE, pass_env = TRUE, x = 1) {
  dir <- withr::local_tempdir(.local_envir = parent.frame())
  dir.create(file.path(dir, "R"))
  dir.create(file.path(dir, "plans"))
  file.copy(file.path(project_root, "R", c("forecast.R", "forecast_history.R")), file.path(dir, "R"))
  writeLines(c("toy_table <- function(cfg) {",
               "  tibble::tibble(row_type = 'forecast', star = 1, signal = 'A', source = 'ours', sector = 110L, cycle = 1L,",
               "                 alias = NA_integer_, weight = NA_real_, mean_btjd = NA_real_, sd_d = NA_real_, median_btjd = 4345.5,",
               "                 lo68_btjd = 4345.4, hi68_btjd = 4345.6, lo95_btjd = 4345.3, hi95_btjd = 4345.7, scale_s = 1, n_alias = 1L)",
               "}"), file.path(dir, "R", "toy.R"))
  writeLines("env v1", file.path(dir, "default.nix"))
  writeLines(c(
    "library(targets)",
    "tar_source('R')",
    "tar_option_set(packages = c('tibble', 'dplyr'))",
    sprintf("CFG_A <- list(x = %s)", x),
    "list(",
    "  tar_target(cfg_a, CFG_A),",
    "  tar_target(toy_forecast, toy_table(cfg_a)),",
    "  tar_target(env_file, 'default.nix', format = 'file'),",
    "  tar_target(history_code, forecast_history_code_hash('toy_table'), cue = tar_cue(mode = 'always'), deployment = 'main'),",
    "  tar_target(",
    "    history_file,",
    sprintf("    forecast_history_append(toy_forecast, tibble::tibble(source = character(), cycle = integer(), alias = integer(), hyp = integer()),"),
    sprintf("                            history_code, %s,", if (pass_cfg) "list(cfg_a = cfg_a)" else "list()"),
    "                            tibble::tibble(input = 'claims', part = 'file', source = 'c.csv', content_hash = 'c1'),",
    sprintf("                            %s, 'frozen_sha', 1e-6, 'plans/forecast_history.csv', 'plans/forecast_history_sources.csv'),",
            if (pass_env) "env_file" else "'default.nix'"),
    sprintf("    %sdeployment = 'main'", if (as_file) "format = 'file', " else ""),
    "  )",
    ")"
  ), file.path(dir, "_targets.R"))
  dir
}
fh_make <- function(dir) {
  withr::with_dir(dir, targets::tar_make(callr_function = callr::r, reporter = "silent"))
  withr::with_dir(dir, targets::tar_progress())
}
fh_edit <- function(dir, file, from, to) {
  p <- file.path(dir, file)
  writeLines(sub(from, to, readLines(p), fixed = TRUE), p)
}
fh_scratch_hist <- function(dir) file.path(dir, "plans", "forecast_history.csv")

test_that("test 5: two tar_make runs give one group and the second skips the history target; a changed cfg_* global gives two", {
  skip_if_not_installed("targets")
  skip_if_not_installed("callr")
  dir <- fh_scratch()
  fh_make(dir)
  expect_equal(fh_groups(fh_scratch_hist(dir)), 1L)
  prog <- fh_make(dir)
  expect_equal(prog$progress[prog$name == "history_file"], "skipped")
  expect_equal(fh_groups(fh_scratch_hist(dir)), 1L)
  fh_edit(dir, "_targets.R", "CFG_A <- list(x = 1)", "CFG_A <- list(x = 2)")
  fh_make(dir)
  expect_equal(fh_groups(fh_scratch_hist(dir)), 2L)
  h <- forecast_history_read(c(fh_scratch_hist(dir), file.path(dir, "plans", "forecast_history_sources.csv")))$history
  expect_equal(h$changed, c("first record", "settings"))
})

test_that("test 5 control: a target that does not take the cfg_* list misses the setting change", {
  skip_if_not_installed("targets")
  skip_if_not_installed("callr")
  dir <- fh_scratch(pass_cfg = FALSE)
  fh_make(dir)
  fh_edit(dir, "_targets.R", "CFG_A <- list(x = 1)", "CFG_A <- list(x = 2)")
  fh_make(dir)
  expect_equal(fh_groups(fh_scratch_hist(dir)), 1L)    # the real wiring gives 2 (test 5)
})

test_that("test 9: restoring the CSV to its previous bytes re-appends the current state exactly once", {
  skip_if_not_installed("targets")
  skip_if_not_installed("callr")
  dir <- fh_scratch()
  fh_make(dir)
  keep <- fh_bytes(fh_scratch_hist(dir))
  fh_edit(dir, "_targets.R", "CFG_A <- list(x = 1)", "CFG_A <- list(x = 2)")
  fh_make(dir)
  expect_equal(fh_groups(fh_scratch_hist(dir)), 2L)
  writeBin(keep, fh_scratch_hist(dir))
  expect_equal(fh_groups(fh_scratch_hist(dir)), 1L)
  fh_make(dir)
  expect_equal(fh_groups(fh_scratch_hist(dir)), 2L)
  d <- utils::read.csv(fh_scratch_hist(dir), colClasses = "character")
  expect_equal(nrow(d), 2L)
  s <- utils::read.csv(file.path(dir, "plans", "forecast_history_sources.csv"), colClasses = "character")
  expect_equal(anyDuplicated(paste(s$run_key, s$input, s$part)), 0L)
})

test_that("test 9 control: without format = 'file' a restored CSV is not noticed", {
  skip_if_not_installed("targets")
  skip_if_not_installed("callr")
  dir <- fh_scratch(as_file = FALSE)
  fh_make(dir)
  keep <- fh_bytes(fh_scratch_hist(dir))
  fh_edit(dir, "_targets.R", "CFG_A <- list(x = 1)", "CFG_A <- list(x = 2)")
  fh_make(dir)
  writeBin(keep, fh_scratch_hist(dir))
  fh_make(dir)
  expect_equal(fh_groups(fh_scratch_hist(dir)), 1L)    # the real wiring gives 2
})

test_that("test 10: changing only default.nix adds one group, changed = env", {
  skip_if_not_installed("targets")
  skip_if_not_installed("callr")
  dir <- fh_scratch()
  fh_make(dir)
  writeLines("env v2", file.path(dir, "default.nix"))
  fh_make(dir)
  expect_equal(fh_groups(fh_scratch_hist(dir)), 2L)
  h <- forecast_history_read(c(fh_scratch_hist(dir), file.path(dir, "plans", "forecast_history_sources.csv")))$history
  expect_equal(h$changed, c("first record", "env"))
})

test_that("test 10 control: a target without the env_file argument does not see a default.nix change", {
  skip_if_not_installed("targets")
  skip_if_not_installed("callr")
  dir <- fh_scratch(pass_env = FALSE)
  fh_make(dir)
  writeLines("env v2", file.path(dir, "default.nix"))
  fh_make(dir)
  expect_equal(fh_groups(fh_scratch_hist(dir)), 1L)    # the real wiring gives 2
})
