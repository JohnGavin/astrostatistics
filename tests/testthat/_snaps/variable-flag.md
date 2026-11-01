# a star is flagged when the flipped rank-1 period is at ratio 1, 0.5 or 2

    Code
      print(as.data.frame(fl))
    Output
        tic_id period snr flipped_period flipped_snr period_ratio match_factor
      1      1      2  90          2.018          60        1.009          1.0
      2      2      2  80          4.000          55        2.000          2.0
      3      3      2  70          1.000          50        0.500          0.5
      4      4      2  60          2.100          45        1.050           NA
      5      5      2  50          2.022          30        1.011           NA
      6      6      2  40             NA          NA           NA           NA
        flagged
      1    TRUE
      2    TRUE
      3    TRUE
      4   FALSE
      5   FALSE
      6   FALSE

# the summary table gives the cutoff without flagged stars and a no-op when off

    Code
      print(as.data.frame(s_on), digits = 6)
    Output
                            metric    value
      1              variable_flag   1.0000
      2            cutoff_baseline  70.0000
      3             cutoff_flagged  19.9226
      4                 n_searched 300.0000
      5                  n_flagged  30.0000
      6        n_removed_real_side  30.0000
      7     n_removed_flipped_side  30.0000
      8    n_flagged_top10_flipped  10.0000
      9   n_flagged_above_baseline  30.0000
      10          n_above_baseline  30.0000
      11           n_above_flagged   0.0000
      12 n_above_rule_on_real_only   0.0000
      13               n_left_list  30.0000
      14            n_entered_list   0.0000

# the control is flagged only if its flipped rank-1 period matches

    Code
      print(as.data.frame(on))
    Output
        tic_id       verdict period snr flipped_period flipped_snr match_factor
      1     10     RECOVERED     11   8           4.20           5           NA
      2     11     RECOVERED      5   8           5.01           5            1
      3     12 NOT RECOVERED      3   8           3.00           5            1
        flagged                verdict_with_flag
      1   FALSE                        RECOVERED
      2    TRUE NOT RECOVERED (flagged variable)
      3    TRUE                    NOT RECOVERED

