# The committed evidence tables of the main pipeline (plans/*.csv) as functions of the tables the pipeline
# already wrote to data/ (parquet file targets). They are what the former scripts/record_claims_check.R and
# scripts/record_followup.R did by hand after tar_make(); the targets in _targets.R now call them, so a rerun
# of the pipeline rebuilds the evidence. Each reads the parquet file its target depends on (the bytes the old
# scripts read), takes every setting as an argument (config.R) and returns the path(s) written (file targets).
# ev_csv() (R/flipped_evidence.R) writes a table and returns its path.

# A parquet table as a data frame; `cols` limits the columns read.
rec_parquet <- function(path, cols = NULL) {
  as.data.frame(nanoparquet::read_parquet(path, col_select = cols))
}

# plans/<stem>.csv
rec_path <- function(plans_dir, stem) file.path(plans_dir, paste0(stem, ".csv"))

# plans/claims_check.csv: the claims_check table, as the pipeline stored it. The verdict of each claim is in
# the table (AGREES, DISAGREES, INDETERMINATE, NOT CHECKED, DROPPED); nothing is decided here.
rec_claims_check_csv <- function(claims_check_file, plans_dir) {
  ev_csv(rec_parquet(claims_check_file), rec_path(plans_dir, "claims_check"), na = "")
}

# plans/tic_<id>_result.csv, _verdict.csv and _queries.csv: the follow-up of one star (R/followup.R). Stops when
# the stored tables are not those of `tic_id` (one result row, at least one query).
rec_followup_csvs <- function(followup_file, queries_file, plans_dir, tic_id) {
  result <- rec_parquet(followup_file)
  queries <- rec_parquet(queries_file)
  if (nrow(result) != 1L || nrow(queries) == 0L || !identical(as.numeric(result$tic_id), as.numeric(tic_id))) {
    cli::cli_abort(c("x" = "The stored follow-up tables are not those of TIC {tic_id}.",
                     "i" = "Expected one result row ({nrow(result)} found) and at least one query ({nrow(queries)} found)."))
  }
  stem <- sprintf("tic_%.0f", tic_id)
  c(ev_csv(followup_result_long(result), rec_path(plans_dir, paste0(stem, "_result")), na = ""),
    ev_csv(followup_verdict_table(result), rec_path(plans_dir, paste0(stem, "_verdict")), na = ""),
    ev_csv(queries[, c("purpose", "url", "http_status", "status", "n_rows", "message")],
           rec_path(plans_dir, paste0(stem, "_queries")), na = ""))
}

# The overall status of the claims table, what the former scripts/record_claims_check.R turned into an exit code:
# "INDETERMINATE" when a checked claim could not be judged, else "DISAGREES" when a checked claim disagrees,
# else "AGREES". Not checked: a NOT CHECKED or DROPPED row and the post hoc variant row (plans/0011 amendment,
# not part of the rule). An indeterminate claim outranks a disagreeing one.
claims_check_status <- function(claims_check) {
  checked <- claims_check$verdict[!claims_check$verdict %in% c("NOT CHECKED", N_TESTS_VERDICT) &
                                    claims_check$check != OTHER_YEARS_VARIANT_CHECK]
  if (any(checked == "INDETERMINATE")) {
    "INDETERMINATE"
  } else if (any(checked == "DISAGREES")) {
    "DISAGREES"
  } else {
    "AGREES"
  }
}
