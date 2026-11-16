# Structural checks of the committed plans/**/*.csv tables (plan 0034, finding 6). A test helper, not package code.
# plan_csv_problems(path) returns a character vector, one element per problem; character(0) means none found.
#
# Universal invariants (measured on every tracked table on 2026-11-16, all hold):
#   1. it parses with read.csv and no warning;
#   2. at least one column and no duplicated column name;
#   3. no data row equal to the header (a doubled header from a bad append);
#   4. at least one data row, except the tables on PLAN_CSV_MAY_BE_EMPTY.
# Deliberately NOT universal (too loud): "no all-NA column" (22 tables have one for a legitimate reason) and a fixed
# set of verdict words (27 tables have a `verdict` column with more than 12 different value sets).
#
# Per-family invariants, each measured on the committed files of its family before it was written (review F2):
#   ccd_search*_status.csv        share == n / sum(n) (1e-9), and the shares sum to 1
#   confirm*_cutoffs.csv          columns scope, verdict, cutoff_z, reason present (the three files have 31, 44 and 36
#                                 columns, so no larger column set is assumed); a verdict is one of PASS, FAIL,
#                                 INDETERMINATE; an `overall` row has a verdict; INDETERMINATE has a non-empty reason;
#                                 PASS and FAIL have a finite cutoff_z. (class_1..3 rows of confirm_cutoffs.csv have
#                                 verdict NA: a verdict is required on overall rows only.)
#   confirm*_by_camera.csv, confirm*_power.csv
#                                 k <= n and n_pass <= n where those columns are present and not NA (confirm_by_camera.csv
#                                 has k NA in every row); ci_lo <= share <= ci_hi where all three are present and not NA.

# Tables whose zero data rows are a legitimate, committed result (each named in its plan).
PLAN_CSV_MAY_BE_EMPTY <- c("confirm_power.csv", "forecast_drift.csv", "transit_matches.csv")

plan_csv_problems <- function(path) {
  nm <- basename(path)
  problems <- character()
  add <- function(msg) problems <<- c(problems, paste0(nm, ": ", msg))
  warns <- character()
  d <- tryCatch(
    withCallingHandlers(
      utils::read.csv(path, stringsAsFactors = FALSE, check.names = FALSE, colClasses = "character", na.strings = c("NA", "")),
      warning = function(w) {
        warns <<- c(warns, conditionMessage(w))
        invokeRestart("muffleWarning")
      }
    ),
    error = function(e) {
      add(paste("does not parse:", conditionMessage(e)))
      NULL
    }
  )
  if (length(warns) > 0L) add(paste("parse warning:", paste(unique(warns), collapse = "; ")))
  if (is.null(d)) return(problems)
  if (ncol(d) < 1L) add("no columns")
  if (anyDuplicated(names(d)) > 0L) add(paste("duplicated column name:", paste(unique(names(d)[duplicated(names(d))]), collapse = ", ")))
  if (nrow(d) == 0L && !nm %in% PLAN_CSV_MAY_BE_EMPTY) add("no data rows (not on the list of legitimately empty tables)")
  if (nrow(d) > 0L && ncol(d) >= 1L) {
    same_as_header <- vapply(seq_len(nrow(d)), function(i) identical(unname(as.character(unlist(d[i, ]))), names(d)), logical(1))
    if (any(same_as_header)) add(sprintf("%d data row(s) repeat the header", sum(same_as_header)))
  }
  if (nrow(d) == 0L) return(problems)
  num <- function(col) plan_csv_num(d[[col]])
  has <- function(...) all(c(...) %in% names(d))

  if (grepl("^ccd_search.*_status\\.csv$", nm)) {
    if (!has("n", "share")) {
      add("a status table needs the columns n and share")
    } else {
      n <- num("n")
      share <- num("share")
      if (any(is.na(n)) || any(is.na(share))) {
        add("n or share is not a number")
      } else {
        if (max(abs(share - n / sum(n))) > 1e-9) add("share is not n / sum(n)")
        if (abs(sum(share) - 1) > 1e-9) add("the shares do not sum to 1")
      }
    }
  }

  if (grepl("^confirm.*_cutoffs\\.csv$", nm)) {
    if (!has("scope", "verdict", "cutoff_z", "reason")) {
      add("a cutoffs table needs the columns scope, verdict, cutoff_z and reason")
    } else {
      v <- d$verdict
      known <- c("PASS", "FAIL", "INDETERMINATE")
      if (any(!is.na(v) & !v %in% known)) add(paste("verdict outside PASS/FAIL/INDETERMINATE:", paste(unique(v[!is.na(v) & !v %in% known]), collapse = ", ")))
      if (any(d$scope == "overall" & is.na(v))) add("an overall row has no verdict")
      ind <- which(v %in% "INDETERMINATE")
      if (any(is.na(d$reason[ind]) | !nzchar(d$reason[ind]))) add("an INDETERMINATE verdict has no reason")
      dec <- which(v %in% c("PASS", "FAIL"))
      cz <- num("cutoff_z")[dec]
      if (any(!is.finite(cz))) add("a PASS or FAIL verdict has no finite cutoff_z")
    }
  }

  if (grepl("^confirm.*_(by_camera|power)\\.csv$", nm)) {
    le <- function(a, b, label) {
      if (has(a, b)) {
        x <- num(a)
        y <- num(b)
        ok <- !is.na(x) & !is.na(y)
        if (any(x[ok] > y[ok])) add(sprintf("%s: %d row(s) with %s > %s", label, sum(x[ok] > y[ok]), a, b))
      }
    }
    le("k", "n", "k <= n")
    le("n_pass", "n", "n_pass <= n")
    if (has("ci_lo", "share", "ci_hi")) {
      lo <- num("ci_lo")
      s <- num("share")
      hi <- num("ci_hi")
      ok <- !is.na(lo) & !is.na(s) & !is.na(hi)
      if (any(lo[ok] > s[ok] + 1e-12 | s[ok] > hi[ok] + 1e-12)) add("ci_lo <= share <= ci_hi fails")
    }
  }
  problems
}

# as.numeric on text read as character, with NA where the text is not a number (no warning, so a bad cell is
# reported by the caller's own check and not by a muffled coercion warning).
plan_csv_num <- function(x) {
  out <- rep(NA_real_, length(x))
  ok <- !is.na(x) & grepl("^[-+]?([0-9]+\\.?[0-9]*|\\.[0-9]+)([eE][-+]?[0-9]+)?$|^[-+]?Inf$", x)
  out[ok] <- as.numeric(x[ok])
  out
}
