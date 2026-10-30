# cadences closer than the margin to either edge of each segment go

    Code
      print(pl$time)
    Output
       [1]  2  3  4  5  6  7  8 22 23 24 25 26 27 28 42 43 44 45 46 47 48

# a bad margin aborts clearly

    Code
      trim_edges(d$time, d$seg, -1)
    Condition
      Error in `trim_edges()`:
      x `trim_days` must be one finite number >= 0.
      i Got -1.

# edge tables: single-event edge signals and the margin that removes them

    Code
      print(as.data.frame(loss))
    Output
        margin_d cadences_before cadences_dropped share_dropped segments
      1      0.0            8000                0         0.000        4
      2      0.1            8000              352         0.044        4
        segments_emptied
      1                0
      2                0

