# search_one returns signals and events for a synthetic star

    Code
      names(r$summary)
    Output
      [1] "tic_id"              "search_status"       "n_binned"           
      [4] "noise_ppm"           "bin_seconds"         "bls_seconds"        
      [7] "flipped_best_snr"    "flipped_best_period" "flipped_seconds"    

---

    Code
      names(r$signals)
    Output
       [1] "tic_id"         "rank"           "period"         "t0"            
       [5] "duration"       "depth"          "depth_err"      "snr"           
       [9] "power"          "depth_odd"      "depth_even"     "odd_even_sigma"

---

    Code
      names(r$events)
    Output
      [1] "tic_id" "rank"   "time"   "depth"  "n_in"   "snr"   

