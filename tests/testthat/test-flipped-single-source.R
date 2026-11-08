testthat::local_edition(3)

# ISSUES #24 (plans/0022-flipped-tail.md): every setting of the work has ONE home, config.R (CONFIG_FLIPPED_TAIL).
# The scan (helper-zzsingle-source.R) reads the parse data of every #24 file and fails when a number or a string
# that equals a setting is typed there. Each exception is an (file, value, reason) row below; a stale row fails too.

scanned_files <- function() {
  # the retired scripts of the work are kept in scripts/archive/ and stay scanned
  archived <- c("amendment2_windows.R", "amendment4_probe.R", "check_flipped_asteroids.R", "check_flipped_asteroids_jpl.R",
                "diagnose_flipped_tail.R", "make_flipped_fetch_record.R")
  c(file.path("R", list.files(file.path(project_root, "R"), pattern = "^(flipped_.*|skybot|jpl|asteroid_limit)\\.R$")),
    file.path("scripts", "archive", archived), file.path("scripts", "flipped_tail_evidence.R"), "_targets_flipped_tail.R")
}

# 0 and 1 are structural everywhere: the empty or first element, an identity, a flag. Everything else needs a row.
STRUCTURAL <- c(0, 1)
row <- function(file, value, reason) tibble::tibble(file = file, value = value, reason = reason)
two <- "halving or doubling, a pair, the second element or a square: structural arithmetic, not a setting"
exit3 <- "exit status 3 = INDETERMINATE (the checks-must-distinguish-unknown convention), not a setting"
ALLOW <- dplyr::bind_rows(
  row("R/asteroid_limit.R", 2, two), row("R/flipped_evidence.R", 2, two), row("R/flipped_probe.R", 2, "at least two objects (a spread needs two)"),
  row("R/flipped_tail.R", 2, "the reversed light curve 2 - flux (flux median is 1) and halves of a window"), row("R/flipped_unexplained.R", 2, two),
  row("R/jpl.R", 2, two), row("R/skybot.R", 2, two),
  row("scripts/archive/amendment2_windows.R", 2, "the doubling of a retry wait (2^(k-1)): backoff shape, not a setting"),
  row("scripts/archive/diagnose_flipped_tail.R", 2, "the doubling of a retry wait (2^(k-1)) and half a duration"),
  row("scripts/archive/check_flipped_asteroids.R", 2, two), row("scripts/archive/check_flipped_asteroids_jpl.R", 2, two),
  row("R/flipped_evidence.R", 3, "the third element of the limit quantiles (q25) and the label bucket 'three or more' attempts"),
  row("R/flipped_evidence.R", 4, "the fourth element of the limit quantiles (the median)"),
  row("R/flipped_evidence.R", 5, "the fifth element of the limit quantiles; nsmall = 5 decimals of a Julian date in a cache file name"),
  row("R/flipped_evidence.R", 6, "the sixth element of the limit quantiles"),
  row("R/flipped_evidence.R", 100, "percent: the null probability times 100 in a label"),
  row("R/flipped_evidence.R", 1e-6, "ppm to a fraction (a unit conversion of the stored noise)"),
  row("R/flipped_tail.R", 3, "a 3 x 3 neighbourhood of grid cells"),
  row("R/jpl.R", 3, "the x, y, z components of a state vector and the three parts of a sexagesimal number"),
  row("R/jpl.R", 4, "column positions in the Horizons vector table and its minimum row count for interpolation"),
  row("R/jpl.R", 5, "column positions in the Horizons vector table"),
  row("R/jpl.R", 6, "column positions in the Horizons vector table"),
  row("R/jpl.R", 8, "the number of fields of a Horizons table row"),
  row("R/jpl.R", 15, "degrees per hour of right ascension (a unit conversion) and the digits of a number written into a URL"),
  row("R/skybot.R", 3, "the three parts of a sexagesimal number"),
  row("R/skybot.R", 15, "degrees per hour of right ascension (a unit conversion) and the digits of a number written into a URL"),
  row("scripts/archive/amendment2_windows.R", 3, exit3), row("scripts/archive/amendment4_probe.R", 3, exit3),
  row("scripts/archive/check_flipped_asteroids.R", 3, exit3), row("scripts/archive/check_flipped_asteroids_jpl.R", 3, exit3),
  row("scripts/archive/diagnose_flipped_tail.R", 3, exit3),
  row("scripts/archive/amendment4_probe.R", 15, "a placeholder magnitude of the invented object of the offline dry run (never a measured value)"),
  row("scripts/archive/check_flipped_asteroids.R", 5, "nsmall = 5 decimals of a Julian date in a cache file name"),
  row("scripts/archive/check_flipped_asteroids_jpl.R", 5, "nsmall = 5 decimals of a Julian date in a cache file name")
)

# a number as text, one by one (format() of a vector would give them a common format)
nkey <- function(x) vapply(x, function(v) format(v, digits = 15), character(1), USE.NAMES = FALSE)

all_hits <- function() {
  lv <- ss_leaves(CONFIG_FLIPPED_TAIL)
  dplyr::bind_rows(lapply(scanned_files(), function(f) {
    h <- ss_hits(ss_literals(file.path(project_root, f)), lv)
    if (nrow(h) == 0L) return(NULL)
    dplyr::mutate(h, file = f)
  }))
}
unallowed <- function(hits) {
  if (is.null(hits) || nrow(hits) == 0L) return(tibble::tibble(file = character(), line = integer(), value = character(), leaves = character()))
  num <- hits$kind == "number"
  v <- suppressWarnings(as.numeric(hits$value))
  keep <- !(num & v %in% STRUCTURAL)
  key <- paste(hits$file, ifelse(num, nkey(v), hits$value))
  ok <- key %in% paste(ALLOW$file, nkey(ALLOW$value))
  hits[keep & !(num & ok), c("file", "line", "value", "leaves")]
}

test_that("no #24 setting is typed as a literal in R/, scripts/ or the targets script outside the allow-list", {
  bad <- unallowed(all_hits())
  expect_identical(nrow(bad), 0L, info = paste(utils::capture.output(print(as.data.frame(bad))), collapse = "\n"))
})

test_that("every allow-list row has a reason and is still needed", {
  expect_false(any(is.na(ALLOW$reason) | !nzchar(ALLOW$reason)))
  expect_false(anyDuplicated(paste(ALLOW$file, nkey(ALLOW$value))) > 0)
  hits <- all_hits()
  used <- paste(hits$file, nkey(suppressWarnings(as.numeric(hits$value))))
  stale <- ALLOW[!(paste(ALLOW$file, nkey(ALLOW$value)) %in% used), ]
  expect_identical(nrow(stale), 0L, info = paste(stale$file, stale$value, collapse = "; "))
})

test_that("the scan can fail: a setting typed in a file is caught, a structural number is not", {
  lv <- ss_leaves(CONFIG_FLIPPED_TAIL)
  planted <- ss_hits(ss_literals(text = 'seed <- 24099L\nobs <- "@tess"\nf <- function(x) x / 2 + 0\n'), lv)
  expect_true(all(c("24099", "@tess") %in% planted$value))
  # the number 2 is a setting too (shift_days), so only the allow-list lets it through
  expect_true("2" %in% ss_hits(ss_literals(text = "y <- 2"), lv)$value)
  expect_identical(nrow(unallowed(dplyr::mutate(planted, file = "R/skybot.R"))), 2L)
  # a value that is no setting passes
  expect_identical(nrow(ss_hits(ss_literals(text = "z <- 123456"), lv)), 0L)
})

test_that("every file that mentions the #24 settings or evidence is scanned", {
  scripts <- list.files(file.path(project_root, "scripts"), pattern = "\\.R$", full.names = TRUE)
  mention <- scripts[vapply(scripts, function(p) any(grepl("CONFIG_FLIPPED_TAIL|flipped_tail", readLines(p, warn = FALSE))), logical(1))]
  expect_setequal(setdiff(file.path("scripts", basename(mention)), file.path("scripts", c("run_pipeline.R"))),
                  intersect(file.path("scripts", basename(mention)), scanned_files()))
})

test_that("every setting of CONFIG_FLIPPED_TAIL is read somewhere (a dead or misspelled one fails)", {
  lv <- ss_leaves(CONFIG_FLIPPED_TAIL)
  name_of <- function(p) sub("\\.[0-9]+$", "", sub("^.*\\.", "", sub("\\.[0-9]+$", "", p)))
  # the last element of the path that is a name, not a vector position
  leaf <- unique(vapply(strsplit(lv$path, ".", fixed = TRUE), function(x) {
    x <- x[!grepl("^[0-9]+$", x)]
    x[length(x)]
  }, character(1)))
  files <- c(file.path(project_root, scanned_files()), list.files(file.path(project_root, "tests", "testthat"), pattern = "\\.R$", full.names = TRUE))
  text <- paste(unlist(lapply(files, readLines, warn = FALSE)), collapse = "\n")
  unread <- leaf[!vapply(leaf, function(n) grepl(paste0("\\b", n, "\\b"), text), logical(1))]
  expect_identical(unread, character(0))
  expect_false(grepl("\\bno_such_setting_name\\b", text)) # the search can come back empty
})

test_that("every ft_* setting belongs to a stage of the flipped-tail project or is declared unused by targets", {
  ft <- names(CONFIG_FLIPPED_TAIL)[startsWith(names(CONFIG_FLIPPED_TAIL), "ft_")]
  covered <- c(unlist(CONFIG_STAGES_FLIPPED_TAIL, use.names = FALSE), CONFIG_FLIPPED_TAIL_NOT_IN_TARGETS)
  expect_identical(setdiff(ft, covered), character(0))
  expect_identical(setdiff(unlist(CONFIG_STAGES_FLIPPED_TAIL, use.names = FALSE), names(CONFIG_FLIPPED_TAIL)), character(0))
  gl <- stage_cfg_globals(CONFIG_FLIPPED_TAIL, CONFIG_STAGES_FLIPPED_TAIL)
  expect_identical(names(gl), paste0("CFG_", toupper(names(CONFIG_STAGES_FLIPPED_TAIL))))
})

test_that("a #24 file calls the functions of R/ with arguments they have and all they require", {
  fenv <- new.env()
  for (f in list.files(file.path(project_root, "R"), pattern = "\\.R$", full.names = TRUE)) sys.source(f, fenv)
  probs <- dplyr::bind_rows(lapply(scanned_files(), function(f) {
    p <- ss_call_problems(file = file.path(project_root, f), fenv = fenv)
    if (nrow(p) > 0L) dplyr::mutate(p, file = f) else NULL
  }))
  expect_identical(if (is.null(probs)) 0L else nrow(probs), 0L, info = paste(utils::capture.output(print(as.data.frame(probs))), collapse = "\n"))
  # the check can fail: a missing required argument and an argument the function lacks
  bad <- ss_call_problems(text = 'sb_fetch_cached("u", "p", f)\nsb_btjd_to_jd(1, 2, nope = 3)\n', fenv = fenv)
  expect_identical(nrow(bad), 2L)
  expect_match(bad$problem[1], "missing required")
})
