# camera_summary counts stars and shares rows per camera

    Code
      names(cs)
    Output
       [1] "camera"                 "n_sampled"              "n_searched"            
       [4] "n_zero_row"             "n_download_failed"      "n_other_unsearched"    
       [7] "rows_total"             "rows_kept"              "frac_flagged"          
      [10] "frac_nonfinite_dropped" "frac_kept"             

---

    Code
      print(as.data.frame(cs[, c("camera", "n_sampled", "n_searched", "rows_total")]))
    Output
         camera n_sampled n_searched rows_total
      1       1         3          1        300
      2       2         1          1        100
      3 unknown         1          0          0

