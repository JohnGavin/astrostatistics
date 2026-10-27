# bits are decoded per orbit, multi-bit and bit 31 included

    Code
      names(acc)
    Output
      [1] "tic_id"         "orbit_id"       "orbit_source"   "kind"          
      [5] "bit"            "n_rows_with"    "n_rows_only"    "bit_meaning"   
      [9] "meaning_source"

# row accounting adds up within each orbit; NA quality is invalid

    Code
      print(as.data.frame(acc[acc$kind != "bit", c("orbit_id", "kind", "n_rows_with")]))
    Output
         orbit_id              kind n_rows_with
      1         1        rows_total           6
      2         1       flagged_any           4
      3         1 nonfinite_dropped           1
      4         1   quality_invalid           0
      5         1         rows_kept           1
      6         2        rows_total           5
      7         2       flagged_any           4
      8         2 nonfinite_dropped           0
      9         2   quality_invalid           1
      10        2         rows_kept           0

