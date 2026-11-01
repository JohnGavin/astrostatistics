# count_events_with_data counts events with a binned point in the box

    Code
      print(as.data.frame(n))
    Output
        tic_id rank period t0 duration snr n_events_data
      1      1    1     10  0      0.1  90             1
      2      1    2      2  0      0.1  40             3
      3      1    3      3  0      0.1  30             2
      4      2    1      4  0      0.1  60             2
      5      2    2      5  0      0.1  50             0
      6      2    3      6  0      0.1  20             1

# switched off (min_events = 1) the vetted values equal the unvetted ones

    Code
      print(as.data.frame(s3), digits = 6)
    Output
                            metric    value
      1                 min_events   3.0000
      2            cutoff_baseline  29.8847
      3              cutoff_vetted  29.8847
      4                 n_searched 200.0000
      5     n_flipped_with_passing 200.0000
      6       n_flipped_no_passing   0.0000
      7           n_above_baseline 157.0000
      8             n_above_vetted 147.0000
      9  n_above_rule_on_real_only 147.0000
      10               n_left_list  10.0000
      11            n_entered_list   0.0000

# the repeated flipped search reproduces the stored flipped SNR and counts events

    Code
      names(fl)
    Output
      [1] "tic_id"        "rank"          "period"        "t0"           
      [5] "duration"      "snr"           "n_events_data"

# the control keeps its verdict only if the matched signal passes the rule

    Code
      print(as.data.frame(v2))
    Output
        tic_id       verdict reported_rank n_events_data_matched passes_rule
      1     10     RECOVERED             2                     2        TRUE
      2     11     RECOVERED             1                     1       FALSE
      3     12 NOT RECOVERED            NA                    NA       FALSE
                     verdict_with_rule min_events
      1                      RECOVERED          2
      2 NOT RECOVERED (fails the rule)          2
      3                  NOT RECOVERED          2

