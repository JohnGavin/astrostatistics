# target rows: status, branches, memory attributed by task name and window

    Code
      print(as.data.frame(r[order(r$target), c("target", "family", "status", "worker",
        "worker_rss_peak_bytes", "n_samples")]))
    Output
            target     family    status worker worker_rss_peak_bytes n_samples
      1 unfinished unfinished   started   <NA>                    NA         0
      2          w          w   errored   <NA>                    NA         0
      3          x          x completed   main                    NA         0
      4      y_aaa          y completed     wA               7.0e+08         3
      5      y_bbb          y completed     wB               3.5e+08         2

# worker rows and the summary roll up the target rows

    Code
      names(sm)
    Output
       [1] "run_id"          "stage"           "family"          "n_built"        
       [5] "n_errored"       "n_warned"        "seconds_sum"     "seconds_max"    
       [9] "bytes_sum"       "peak_rss_mb_max" "timestamp_utc"   "git_sha"        

