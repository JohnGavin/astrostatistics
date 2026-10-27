# a hosted copy identical to the manifest passes

    Code
      print(r$table[order(r$table$file, method = "radix"), c("file", "state")],
      row.names = FALSE)
    Output
                         file state
                 MANIFEST.csv  PASS
                    README.md  PASS
             cadences.parquet  PASS
       cadences_10min.parquet  PASS
          calibration.parquet  PASS
               events.parquet  PASS
             manifest.parquet  PASS
         quality_bits.parquet  PASS
              signals.parquet  PASS
                stars.parquet  PASS
            threshold.parquet  PASS

# a wrong row count is a FAIL naming the file

    Code
      print(bad, row.names = FALSE)
    Output
                   file state                 detail
       cadences.parquet  FAIL rows 600, manifest 601

# a mismatch outranks an unreachable file

    Code
      print(table(r$table$state))
    Output
      
               FAIL INDETERMINATE          PASS 
                  1             8             2 

# time_hosted_reads reads stars and one star's cadences

    Code
      names(t)
    Output
      [1] "step"    "n"       "seconds" "tic_id" 

# verify_hf.R exits 0 on PASS, 1 on a mismatch, 3 when unreachable

    Code
      cat(usage$stderr)
    Output
      usage: verify_hf.R [base] [stage_dir] [run label]

