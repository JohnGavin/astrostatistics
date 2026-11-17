testthat::local_edition(3)

# Plan 0034, finding 6: 247 of the 272 committed plans/**/*.csv tables were named by no test. One loop test runs the
# structural checks of helper-plan-csv.R over every tracked table; synthetic files show each check can fail.

# Write `lines` to a CSV called `name` in a fresh directory and return its path.
csv_file <- function(name, lines) {
  p <- file.path(withr::local_tempdir(.local_envir = parent.frame()), name)
  writeLines(lines, p)
  p
}

test_that("a well-formed table has no problems", {
  expect_identical(plan_csv_problems(csv_file("ok.csv", c("a,b", "1,x", "2,y"))), character(0))
})

test_that("a repeated header row is found (a doubled header from a bad append)", {
  p <- plan_csv_problems(csv_file("dbl.csv", c("a,b", "1,x", "a,b", "2,y")))
  expect_match(p, "repeat the header")
})

test_that("a duplicated column name is found", {
  p <- plan_csv_problems(csv_file("dup.csv", c("a,a,b", "1,2,3")))
  expect_match(p, "duplicated column name: a")
})

test_that("a header-only table is a problem unless it is on the list of legitimately empty tables", {
  expect_match(plan_csv_problems(csv_file("nodata.csv", "a,b")), "no data rows")
  expect_identical(plan_csv_problems(csv_file("confirm_power.csv", "depth,class,n,n_pass,share,ci_lo,ci_hi")), character(0))
  expect_true(all(c("confirm_power.csv", "forecast_drift.csv", "transit_matches.csv") %in% PLAN_CSV_MAY_BE_EMPTY))
})

test_that("an unterminated quote (a parse warning) is found", {
  p <- plan_csv_problems(csv_file("quote.csv", c("a,b", '1,"unterminated', "2,y")))
  expect_match(paste(p, collapse = " "), "parse warning")
})

test_that("family: a status table's share must be n / sum(n) and sum to 1", {
  expect_identical(plan_csv_problems(csv_file("ccd_search_x_status.csv", c("status,n,share", "ok,3,0.75", "bad,1,0.25"))), character(0))
  p <- plan_csv_problems(csv_file("ccd_search_x_status.csv", c("status,n,share", "ok,3,0.5", "bad,1,0.25")))
  expect_match(paste(p, collapse = " "), "share is not n / sum\\(n\\)")
  p2 <- plan_csv_problems(csv_file("ccd_search_y_status.csv", c("status,n,share", "ok,3,0.5", "bad,1,0.5")))
  expect_match(paste(p2, collapse = " "), "share is not n / sum\\(n\\)")
})

test_that("family: a cutoffs table keeps its verdict words, a reason for INDETERMINATE and a finite cutoff for PASS", {
  hdr <- "scope,class,verdict,cutoff_z,reason"
  ok <- csv_file("confirm_x_cutoffs.csv", c(hdr, "overall,NA,PASS,5.8,fine", "class_1,1,,,", "class_2,2,,,"))
  expect_identical(plan_csv_problems(ok), character(0))
  # verdicts of the class rows may be NA (a verdict is required on overall rows only), as in confirm_cutoffs.csv
  ind <- csv_file("confirm_y_cutoffs.csv", c(hdr, "overall,NA,INDETERMINATE,,no cutoff: reason"))
  expect_identical(plan_csv_problems(ind), character(0))
  maybe <- plan_csv_problems(csv_file("confirm_z_cutoffs.csv", c(hdr, "overall,NA,MAYBE,5.8,fine")))
  expect_match(paste(maybe, collapse = " "), "verdict outside PASS/FAIL/INDETERMINATE: MAYBE")
  noreason <- plan_csv_problems(csv_file("confirm_a_cutoffs.csv", c(hdr, "overall,NA,INDETERMINATE,,")))
  expect_match(paste(noreason, collapse = " "), "INDETERMINATE verdict has no reason")
  nocut <- plan_csv_problems(csv_file("confirm_b_cutoffs.csv", c(hdr, "overall,NA,PASS,,fine")))
  expect_match(paste(nocut, collapse = " "), "no finite cutoff_z")
  noverdict <- plan_csv_problems(csv_file("confirm_c_cutoffs.csv", c(hdr, "overall,NA,,,")))
  expect_match(paste(noverdict, collapse = " "), "overall row has no verdict")
  nocols <- plan_csv_problems(csv_file("confirm_d_cutoffs.csv", c("scope,verdict", "overall,PASS")))
  expect_match(paste(nocols, collapse = " "), "needs the columns")
})

test_that("family: by_camera and power tables keep k <= n, n_pass <= n and ci_lo <= share <= ci_hi where present", {
  ok <- csv_file("confirm_x_power.csv", c("depth,class,n,n_pass,share,ci_lo,ci_hi", "0.001,1,10,4,0.4,0.2,0.6"))
  expect_identical(plan_csv_problems(ok), character(0))
  # k NA in every row is allowed (confirm_by_camera.csv), so the check applies only where k is present
  nak <- csv_file("confirm_x_by_camera.csv", c("by,group,n,k,share,ci_lo,ci_hi", "camera,1,10,NA,NA,NA,NA"))
  expect_identical(plan_csv_problems(nak), character(0))
  kn <- plan_csv_problems(csv_file("confirm_y_by_camera.csv", c("by,group,n,k,share,ci_lo,ci_hi", "camera,1,10,11,0.5,0.3,0.7")))
  expect_match(paste(kn, collapse = " "), "k <= n")
  pn <- plan_csv_problems(csv_file("confirm_y_power.csv", c("depth,class,n,n_pass,share,ci_lo,ci_hi", "0.001,1,10,11,0.5,0.3,0.7")))
  expect_match(paste(pn, collapse = " "), "n_pass <= n")
  ci <- plan_csv_problems(csv_file("confirm_z_power.csv", c("depth,class,n,n_pass,share,ci_lo,ci_hi", "0.001,1,10,4,0.4,0.5,0.6")))
  expect_match(paste(ci, collapse = " "), "ci_lo <= share <= ci_hi fails")
})

test_that("every tracked plans/**/*.csv passes the structural checks (and the loop cannot run over nothing)", {
  listed <- tryCatch(
    suppressWarnings(system2("git", c("-C", shQuote(project_root), "ls-files", "plans"), stdout = TRUE, stderr = FALSE)),
    error = function(e) character(0)
  )
  if (length(listed) == 0L || !is.null(attr(listed, "status"))) {
    # no git (an exported tree): the directory holds only tracked tables
    listed <- file.path("plans", list.files(file.path(project_root, "plans"), recursive = TRUE))
  }
  csvs <- listed[grepl("\\.csv$", listed)]
  # not a typed count: at least one table, and named tables that must be there
  expect_gt(length(csvs), 0L)
  sentinels <- c("plans/forecast_s110.csv", "plans/claims_check.csv", "plans/confirm_stats.csv", "plans/confirm_power.csv")
  expect_identical(setdiff(sentinels, csvs), character(0))
  paths <- file.path(project_root, csvs)
  expect_true(all(file.exists(paths)), info = "every listed table is present")
  problems <- unlist(lapply(paths, plan_csv_problems))
  expect_identical(as.character(problems), character(0))
})
