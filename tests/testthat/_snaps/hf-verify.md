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
                        cadences_by_star.bin  PASS
       cadences_by_star.bin range, star 1001  PASS
       cadences_by_star.bin range, star 2002  PASS
                         calibration.parquet  PASS
                    control_cadences.parquet  PASS
                      control_events.parquet  PASS
                     control_signals.parquet  PASS
                            controls.parquet  PASS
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
                  1            15             2 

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

# the per-star file is checked: size from the manifest, up to three stars by byte range

    Code
      print(b, row.names = FALSE)
    Output
                                        file state
                        cadences_by_star.bin  PASS
       cadences_by_star.bin range, star 1001  PASS
       cadences_by_star.bin range, star 2002  PASS

# a wrong offset is a FAIL; a valid range for another star is a FAIL too (falsification)

    Code
      print(data.frame(case = c("offset+7", "other star", "cad_rows+1"), state = c(
        wrong$state, swapped$state, off_by_one$state)))
    Output
              case state
      1   offset+7  FAIL
      2 other star  FAIL
      3 cad_rows+1  FAIL

