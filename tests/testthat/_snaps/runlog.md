# run log rows are derived from the inputs, not retyped

    Code
      names(r)
    Output
       [1] "stage"            "run"              "step"             "n_stars"         
       [5] "n_workers"        "seconds_sum"      "seconds_per_star" "bytes_in"        
       [9] "bytes_out"        "timestamp_utc"    "git_sha"         

---

    Code
      print(as.data.frame(r[, c("step", "seconds_sum", "bytes_out")]))
    Output
                          step seconds_sum bytes_out
      1               download        3.50        NA
      2                 reduce        0.75        NA
      3                    bin        0.20        NA
      4               bls_real       10.00        NA
      5            bls_flipped        8.00        NA
      6              injection       16.00        NA
      7          write_parquet        0.20      1234
      8  parquet:stars.parquet        0.20      1234
      9    targets_seconds_sum       18.20        NA
      10            total_wall       99.00        NA

# append_run_log keeps earlier rows and refuses to overwrite

    Code
      append_run_log(b, csv, d)
    Condition
      Error in `append_run_log()`:
      x run_log already holds rows for this stage and run.
      i Rows are appended, never overwritten; use a new run label.

