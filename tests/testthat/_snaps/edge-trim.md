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

# event_edge_context flags a centre in a gap and names the edges around it

    Code
      print(as.data.frame(ctx))
    Output
        centre_in_gap edge_before_t edge_after_t signed_edge_dist_d
      1         FALSE             0           10                1.5
      2          TRUE            10           20               -5.0
      3          TRUE            10           20               -1.5
      4         FALSE            20           20                0.0

# a centre in the trimmed edge is in a gap; cover_d still removes its box

    Code
      print(as.data.frame(sig))
    Output
        tic_id best_snr above_cutoff period_d n_events n_events_within_0_25d
      1      1       80         TRUE        2        2                     1
        n_events_centre_in_gap min_signed_edge_dist_d  min_cover_d max_cover_d
      1                      1            -0.05185185 -0.001851852    1.698148
        single_event_edge
      1             FALSE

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

