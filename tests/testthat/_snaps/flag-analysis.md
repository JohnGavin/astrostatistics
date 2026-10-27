# share_summary separates cadence-level from star-level flags

    Code
      print(s)
    Output
      # A tibble: 2 x 4
        threshold n_cadences_flagged_any n_cadences_at_or_above frac_rows_on_such_ca~1
            <dbl>                  <int>                  <int>                  <dbl>
      1       0.5                      4                      3                  0.967
      2       0.9                      4                      3                  0.967
      # i abbreviated name: 1: frac_rows_on_such_cadences

# runs need consecutive cadence numbers; a missing row splits a run

    Code
      names(r)
    Output
      [1] "group"  "start"  "end"    "length"

# cadence_share rejects mismatched inputs

    Code
      cadence_share(1:3, c(TRUE, FALSE))
    Condition
      Error in `cadence_share()`:
      ! cadenceno and flag must have the same length.

