# BLS recovers an injected 3.18-day transit (positive control)

    Code
      names(res)
    Output
       [1] "rank"           "period"         "t0"             "duration"      
       [5] "depth"          "depth_err"      "snr"            "power"         
       [9] "depth_odd"      "depth_even"     "odd_even_sigma"

# recovered() applies the tolerance both ways

    Code
      args(recovered)
    Output
      function (found_period, inj_period, tol) 
      NULL

# transit_events counts transits and points in each

    Code
      names(ev)
    Output
      [1] "time"  "depth" "n_in"  "snr"  

