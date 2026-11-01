# the prediction table reads each prediction off the tables

    Code
      print(as.data.frame(p[, c("id", "observed", "held")]))
    Output
          id                                                    observed  held
      1   V1                         cutoff 59.9 vs 59.9; above 10 vs 10  TRUE
      2   V2                                            8 of 211 flagged FALSE
      3   V3                                              5 of 5 flagged  TRUE
      4   V4                          new cutoff 19.789 vs baseline 59.9 FALSE
      5   V5                             8 of the 10 highest are flagged  TRUE
      6   V6                        flagged: no; SNR 46 vs cutoff 19.789  TRUE
      7   V7 4 of 4 flagged, 0 still above; 2 of 2 stay above, 0 flagged  TRUE
      8   V8                                        3 stars above 19.789 FALSE
      9   V9                              flagged: no; verdict RECOVERED  TRUE
      10 V10                                          8 of 211 (3.7915%)  TRUE

# each decision line can be reached and the lines do not overlap

    Code
      print(as.data.frame(d))
    Output
        decision variable_flag      failed
      1    adopt          TRUE none failed

