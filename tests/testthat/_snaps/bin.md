# binning averages points inside each 10-minute bin

    Code
      print(b)
    Output
      # A tibble: 3 x 4
           time  flux   err     n
          <dbl> <dbl> <dbl> <int>
      1 0.00231     2  1.73     3
      2 0.00926    11  1.73     3
      3 0.0162    101  1.73     3

# normalise_lc rejects non-positive medians

    Code
      normalise_lc(1:3, c(-1, -2, -3), c(1, 1, 1), gap_days = Inf, min_points = 1L)
    Condition
      Error in `normalise_lc()`:
      x Median flux of segment 1 must be positive and finite, got -2.
      i Segments failing: 1 of 1.

