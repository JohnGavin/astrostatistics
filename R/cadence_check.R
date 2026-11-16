# Validation of the in-memory `cadences` table at the data boundary (plan 0034, findings 1-3).
#
# `reduce_cadences()` keeps any finite flux_err (0 and negative included) and `normalise_lc()` accepts tied
# times; editing either would outdate every built light curve, so the guarantee is stated here, in a new
# function nothing existing calls, and enforced by a leaf target (`cadences_check`) that no other target reads.
#
# One row per rule: rule, status (PASS / FAIL / INDETERMINATE), n_bad, n_stars_bad, detail.
# INDETERMINATE means the rule could not be decided (no rows, a column it needs is absent or of the wrong
# type); it is never reported as PASS. check_cadences() never aborts on bad data; assert_cadences() does.

CADENCE_CHECK_RULES <- c("columns", "types", "flux_err_positive", "flux_positive",
                         "quality_zero", "time_strictly_increasing")

CADENCE_CHECK_COLUMNS <- c("tic_id", "time", "flux", "flux_err", "quality")

cadence_rule_row <- function(rule, status, n_bad = 0L, n_stars_bad = 0L, detail = "") {
  tibble::tibble(rule = rule, status = status, n_bad = as.integer(n_bad),
                 n_stars_bad = as.integer(n_stars_bad), detail = detail)
}

check_cadences <- function(cadences) {
  if (!is.data.frame(cadences)) {
    return(dplyr::bind_rows(lapply(CADENCE_CHECK_RULES, function(r) {
      cadence_rule_row(r, "INDETERMINATE", detail = "the input is not a data frame")
    })))
  }
  n <- nrow(cadences)
  absent <- setdiff(CADENCE_CHECK_COLUMNS, names(cadences))
  col_rule <- if (length(absent) == 0L) {
    cadence_rule_row("columns", "PASS", detail = "all five columns present")
  } else {
    cadence_rule_row("columns", "FAIL", n_bad = length(absent),
                     detail = paste("absent:", paste(absent, collapse = ", ")))
  }

  # types: a column that is present and of the wrong type fails; an absent one is the columns rule's finding
  numeric_cols <- intersect(c("time", "flux", "flux_err"), names(cadences))
  whole_cols <- intersect(c("tic_id", "quality"), names(cadences))
  wrong <- c(
    numeric_cols[!vapply(numeric_cols, function(nm) is.numeric(cadences[[nm]]), logical(1))],
    whole_cols[!vapply(whole_cols, function(nm) is_whole_or_na(cadences[[nm]]),
                       logical(1))]
  )
  type_rule <- if (length(wrong) == 0L) {
    cadence_rule_row("types", "PASS", detail = "time, flux, flux_err numeric; tic_id and quality whole numbers")
  } else {
    cadence_rule_row("types", "FAIL", n_bad = length(wrong), detail = paste("wrong type:", paste(wrong, collapse = ", ")))
  }

  # The data rules need their column present, numeric and at least one row.
  usable <- function(cols) {
    all(cols %in% names(cadences)) && all(vapply(cols, function(nm) is.numeric(cadences[[nm]]), logical(1)))
  }
  undecided <- function(rule, cols) {
    why <- if (n == 0L) "the table has no rows" else paste("needs numeric column(s):", paste(cols, collapse = ", "))
    cadence_rule_row(rule, "INDETERMINATE", detail = why)
  }
  stars_bad <- function(bad) {
    if ("tic_id" %in% names(cadences)) length(unique(cadences$tic_id[bad])) else NA_integer_
  }
  per_row <- function(rule, cols, is_bad, what) {
    if (n == 0L || !usable(cols)) {
      return(undecided(rule, cols))
    }
    bad <- is_bad(cadences)
    cadence_rule_row(rule, if (any(bad)) "FAIL" else "PASS", n_bad = sum(bad), n_stars_bad = stars_bad(bad),
                     detail = what)
  }

  err_rule <- per_row("flux_err_positive", "flux_err",
                      function(d) !(is.finite(d$flux_err) & d$flux_err > 0),
                      "every flux_err must be finite and above 0")
  flux_rule <- per_row("flux_positive", "flux",
                       function(d) !(is.finite(d$flux) & d$flux > 0),
                       "every flux must be finite and above 0")
  quality_rule <- per_row("quality_zero", "quality",
                          function(d) is.na(d$quality) | d$quality != 0,
                          "every kept quality must be 0")

  time_rule <- if (n == 0L || !usable(c("tic_id", "time"))) {
    undecided("time_strictly_increasing", c("tic_id", "time"))
  } else {
    # each star's rows in table order; a stable radix order keeps a star's rows in the order the table holds them
    ord <- order(cadences$tic_id, method = "radix")
    id <- cadences$tic_id[ord]
    tm <- cadences$time[ord]
    if (n < 2L) {
      cadence_rule_row("time_strictly_increasing", "PASS", detail = "fewer than two rows: no step to judge")
    } else {
      same <- id[-1L] == id[-n]
      step <- diff(tm)
      bad <- same & (step <= 0)        # a tie, a step back or an NA time is not strictly increasing
      bad[is.na(bad)] <- TRUE
      cadence_rule_row("time_strictly_increasing", if (any(bad)) "FAIL" else "PASS", n_bad = sum(bad),
                       n_stars_bad = length(unique(id[-1L][bad])),
                       detail = "within each star, time must strictly increase in table order")
    }
  }
  dplyr::bind_rows(col_rule, type_rule, err_rule, flux_rule, quality_rule, time_rule)
}

# A column that holds only whole numbers and NA still has a whole-number type (its NA is the data rules' finding).
is_whole_or_na <- function(x) {
  is.numeric(x) && all(is.na(x) | (is.finite(x) & x == round(x)))
}

# Abort when any rule is not PASS; otherwise return the table (the target stores it as the proof).
assert_cadences <- function(result) {
  if (!is.data.frame(result) || !all(c("rule", "status") %in% names(result))) {
    cli::cli_abort(c("x" = "assert_cadences() needs the table that check_cadences() returns.",
                     "i" = "Got {.cls {class(result)[1]}}."))
  }
  bad <- result[result$status != "PASS", , drop = FALSE]
  if (nrow(bad) > 0L) {
    lines <- gsub("([{}])", "\\1\\1", sprintf("%s: %s (n_bad = %s) %s", bad$rule, bad$status, bad$n_bad, bad$detail))
    names(lines) <- rep("x", length(lines))
    cli::cli_abort(c("The cadences table failed its checks; the run stops and no result is stored.", lines))
  }
  result
}
