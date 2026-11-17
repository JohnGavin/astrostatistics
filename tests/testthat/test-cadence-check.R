testthat::local_edition(3)

# check_cadences() (R/cadence_check.R, plan 0034 findings 1-3) judges the in-memory `cadences`
# table at the data boundary: one row per rule, PASS / FAIL / INDETERMINATE, never a bare TRUE.
# Nothing existing calls it, so no built target changes.

# A small valid table, ordered by (tic_id, time) as the `cadences` target orders it. The second star's clock
# starts below the first star's last time on purpose (stars share a sector, not a row order).
good_cadences <- function() {
  data.frame(
    tic_id = c(1L, 1L, 1L, 2L, 2L), time = c(1, 2, 3, 1.5, 2.5),
    flux = c(1, 1.001, 0.999, 1, 1.002), flux_err = rep(0.001, 5), quality = rep(0L, 5)
  )
}

status_of <- function(res, rule) res$status[res$rule == rule]
rule_row <- function(res, rule) res[res$rule == rule, , drop = FALSE]

test_that("a valid table passes every rule, and the result is a table of rules, not a bare TRUE", {
  res <- check_cadences(good_cadences())
  expect_s3_class(res, "data.frame")
  expect_identical(names(res), c("rule", "status", "n_bad", "n_stars_bad", "detail"))
  expect_identical(res$rule, c("columns", "types", "flux_err_positive", "flux_positive",
                               "quality_zero", "time_strictly_increasing"))
  expect_true(all(res$status == "PASS"), info = paste(res$rule[res$status != "PASS"], collapse = ", "))
  expect_true(all(res$n_bad == 0L))
  expect_identical(assert_cadences(res), res)
})

test_that("finding 1: flux_err of 0 or below fails, positive passes", {
  cad <- good_cadences()
  cad$flux_err <- c(1, 0, -1, 2, 3)
  res <- check_cadences(cad)
  expect_identical(status_of(res, "flux_err_positive"), "FAIL")
  expect_identical(rule_row(res, "flux_err_positive")$n_bad, 2L)
  expect_identical(rule_row(res, "flux_err_positive")$n_stars_bad, 1L)   # rows 2 and 3 are both star 1
  ok <- good_cadences()
  ok$flux_err <- c(1, 2, 3, 4, 5)
  expect_identical(status_of(check_cadences(ok), "flux_err_positive"), "PASS")
  # non-finite is bad too (what reduce_cadences() already refuses, so a regression there shows here)
  nf <- good_cadences()
  nf$flux_err[c(1, 4)] <- c(NA, Inf)
  expect_identical(rule_row(check_cadences(nf), "flux_err_positive")$n_bad, 2L)
})

test_that("flux must be finite and above 0", {
  cad <- good_cadences()
  cad$flux[2] <- 0
  cad$flux[5] <- -3
  cad$flux[1] <- NA
  res <- check_cadences(cad)
  expect_identical(status_of(res, "flux_positive"), "FAIL")
  expect_identical(rule_row(res, "flux_positive")$n_bad, 3L)
})

test_that("finding 2: a doubled star (tied times) fails time_strictly_increasing with one tie per row", {
  cad <- good_cadences()
  one_star <- cad[cad$tic_id == 1L, ]
  dbl <- rbind(one_star, one_star)
  dbl <- dbl[order(dbl$tic_id, dbl$time), ]
  res <- check_cadences(dbl)
  expect_identical(status_of(res, "time_strictly_increasing"), "FAIL")
  expect_identical(rule_row(res, "time_strictly_increasing")$n_bad, nrow(one_star))
  expect_identical(rule_row(res, "time_strictly_increasing")$n_stars_bad, 1L)
  # two different stars with interleaved clocks are not ties
  expect_identical(status_of(check_cadences(good_cadences()), "time_strictly_increasing"), "PASS")
  # a time that steps backwards inside a star fails as well
  back <- good_cadences()
  back$time[3] <- 1.5
  expect_identical(status_of(check_cadences(back), "time_strictly_increasing"), "FAIL")
  # an NA time cannot be shown to increase
  na <- good_cadences()
  na$time[2] <- NA
  expect_identical(status_of(check_cadences(na), "time_strictly_increasing"), "FAIL")
})

test_that("a star's rows are judged in table order even when the star is not contiguous", {
  cad <- good_cadences()
  scattered <- cad[c(1, 4, 2, 5, 3), ]            # tic 1, 2, 1, 2, 1 in that row order
  expect_identical(status_of(check_cadences(scattered), "time_strictly_increasing"), "PASS")
  scattered$time[3] <- scattered$time[1]          # star 1's second row ties its first
  expect_identical(status_of(check_cadences(scattered), "time_strictly_increasing"), "FAIL")
})

test_that("finding 3: column types are checked (character flux, fractional tic_id, logical quality)", {
  chr <- good_cadences()
  chr$flux <- as.character(chr$flux)
  expect_identical(status_of(check_cadences(chr), "types"), "FAIL")
  frac <- good_cadences()
  frac$tic_id <- frac$tic_id + 0.5
  expect_identical(status_of(check_cadences(frac), "types"), "FAIL")
  lgl <- good_cadences()
  lgl$quality <- rep(FALSE, 5)
  expect_identical(status_of(check_cadences(lgl), "types"), "FAIL")
  # whole doubles are fine: the in-memory target holds doubles, the parquet holds integers
  dbl <- good_cadences()
  dbl$tic_id <- as.numeric(dbl$tic_id)
  dbl$quality <- as.numeric(dbl$quality)
  expect_identical(status_of(check_cadences(dbl), "types"), "PASS")
  # a rule that needs a column of the wrong type is INDETERMINATE, not PASS
  expect_identical(status_of(check_cadences(chr), "flux_positive"), "INDETERMINATE")
})

test_that("quality_zero: a kept row with quality 32 fails, so does an NA", {
  cad <- good_cadences()
  cad$quality[3] <- 32L
  res <- check_cadences(cad)
  expect_identical(status_of(res, "quality_zero"), "FAIL")
  expect_identical(rule_row(res, "quality_zero")$n_bad, 1L)
  na <- good_cadences()
  na$quality[1] <- NA
  expect_identical(status_of(check_cadences(na), "quality_zero"), "FAIL")
})

test_that("INDETERMINATE, never PASS: zero rows, a missing column", {
  empty <- good_cadences()[0, ]
  res <- check_cadences(empty)
  expect_false(any(res$status == "PASS" & res$rule %in% c("flux_err_positive", "flux_positive",
                                                          "quality_zero", "time_strictly_increasing")))
  expect_true(all(res$status[res$rule %in% c("flux_err_positive", "flux_positive", "quality_zero",
                                             "time_strictly_increasing")] == "INDETERMINATE"))
  miss <- good_cadences()
  miss$flux_err <- NULL
  res2 <- check_cadences(miss)
  expect_identical(status_of(res2, "columns"), "FAIL")
  expect_match(rule_row(res2, "columns")$detail, "flux_err")
  expect_identical(status_of(res2, "flux_err_positive"), "INDETERMINATE")
  expect_identical(status_of(res2, "flux_positive"), "PASS")   # a rule is not undecided by an unrelated column
  # something that is not a table at all is also not a pass
  res3 <- check_cadences(NULL)
  expect_false(any(res3$status == "PASS"))
})

test_that("assert_cadences() aborts on any rule that is not PASS, naming the rule, and returns the table otherwise", {
  bad <- good_cadences()
  bad$flux_err[2] <- 0
  expect_error(assert_cadences(check_cadences(bad)), "flux_err_positive")
  expect_error(assert_cadences(check_cadences(good_cadences()[0, ])), "INDETERMINATE|flux_positive")
  expect_error(assert_cadences("not a result"), "check_cadences")
})

test_that("on the held data/cadences.parquet every rule passes; one planted flux_err of 0 in a copy fails it", {
  path <- file.path(project_root, "data", "cadences.parquet")
  skip_if_not(file.exists(path), "data/cadences.parquet is not in this checkout (gitignored; CI has no data)")
  cad <- as.data.frame(nanoparquet::read_parquet(path))
  res <- check_cadences(cad)
  expect_true(all(res$status == "PASS"), info = paste(utils::capture.output(print(res)), collapse = "\n"))
  # control: a copy that is not edited stays PASS, so the FAIL below comes from the plant
  copy <- cad
  expect_true(all(check_cadences(copy)$status == "PASS"))
  copy$flux_err[1000L] <- 0
  planted <- check_cadences(copy)
  expect_identical(status_of(planted, "flux_err_positive"), "FAIL")
  expect_identical(rule_row(planted, "flux_err_positive")$n_bad, 1L)
})

test_that("wiring: cadences_check is a leaf whose only upstream target is cadences; no existing code names the new functions", {
  tgt <- file.path(project_root, "_targets.R")
  expect_true(file.exists(tgt), info = "_targets.R is tracked by git and must be present")
  skip_if_not_installed("targets")
  skip_if_not_installed("callr")
  net <- withr::with_dir(project_root, targets::tar_network(
    targets_only = TRUE, outdated = FALSE, callr_function = callr::r
  ))
  edges <- net$edges
  expect_true("cadences_check" %in% net$vertices$name)
  expect_identical(sort(edges$from[edges$to == "cadences_check"]), "cadences")
  expect_identical(edges$to[edges$from == "cadences_check"], character(0))   # nothing takes it as an input
  expect_false("cfg_cadence_check" %in% net$vertices$name)                   # no setting, no stage (review F1)
  expect_false("cadence_check" %in% names(CONFIG_STAGES))
  # no function in R/ other than the new file mentions the new names
  r_files <- list.files(file.path(project_root, "R"), pattern = "\\.R$", full.names = TRUE)
  r_files <- r_files[basename(r_files) != "cadence_check.R"]
  mentions <- vapply(r_files, function(f) any(grepl("check_cadences|assert_cadences|cadences_check", readLines(f))), logical(1))
  expect_identical(unname(basename(r_files)[mentions]), character(0))
})
