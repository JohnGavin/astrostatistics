# bin_cadences averages flux and counts points per bin

    Code
      names(b)
    Output
      [1] "tic_id"   "time"     "flux"     "flux_err" "n_points"

# row-group size is the one requested

    Code
      print(g[, c("row_group_id", "rows", "min_tic", "max_tic")])
    Output
        row_group_id rows min_tic max_tic
      1            0 4096    1000    2000
      2            1 4096    3000    4000
      3            2 4096    5000    6000
      4            3 4096    7000    8000
      5            4 4096    9000   10000

