# injection design: 10 stars x 3 depths, periods in range, seeded

    Code
      names(d)
    Output
      [1] "tic_id" "depth"  "period"

# an injection branch refuses more than one star's data

    Code
      run_injection_row(row, cad, CONFIG)
    Condition
      Error in `run_injection_row()`:
      x Injection branch got rows of the wrong star(s).
      i Expected only tic_id 22; got 3 star(s) in 150 rows.

---

    Code
      run_injection_row(row, cad[cad$tic_id == 11, ], CONFIG)
    Condition
      Error in `run_injection_row()`:
      x Injection branch got rows of the wrong star(s).
      i Expected only tic_id 22; got 1 star(s) in 50 rows.

---

    Code
      run_injection_row(row, cad[0, ], CONFIG)
    Condition
      Error in `run_injection_row()`:
      x Injection branch got rows of the wrong star(s).
      i Expected only tic_id 22; got 0 star(s) in 0 rows.

# threshold quantiles and exceedance counts are exact

    Code
      print(as.data.frame(th))
    Output
                             metric   value
      1                   n_flipped 100.000
      2                 flipped_q50  50.500
      3                 flipped_q90  90.100
      4                 flipped_q95  95.050
      5                 flipped_q99  99.010
      6               flipped_q99_9  99.901
      7                 flipped_max 100.000
      8                      n_real 100.000
      9                 real_median   5.000
      10                   real_max 150.000
      11   n_real_above_flipped_q99   4.000
      12 n_real_above_flipped_q99_9   3.000
      13   n_real_above_flipped_max   3.000
      14   n_real_above_own_flipped   8.000

# threshold_table refuses an empty flipped distribution

    Code
      threshold_table(s, tibble::tibble(tic_id = s$tic_id, best_snr = 1), CONFIG)
    Condition
      Error in `threshold_table()`:
      ! No flipped light-curve SNR available for a threshold.

# assert_prefix passes for a prefix and fails otherwise

    Code
      assert_prefix(c(5, 6, 7, 8), c(6, 5))
    Condition
      Error in `assert_prefix()`:
      ! The sample does not start with the previous stage's sample.

