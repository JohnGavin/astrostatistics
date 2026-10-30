# a non-positive, non-finite median or unsorted time aborts clearly

    Code
      normalise_lc(d$time, bad, d$err, gap_days = 0.5, min_points = 10L)
    Condition
      Error in `normalise_lc()`:
      x Median flux of segment 2 must be positive and finite, got -5.
      i Segments failing: 1 of 3.

---

    Code
      normalise_lc(rev(d$time), d$flux, d$err, gap_days = 0.5, min_points = 10L)
    Condition
      Error in `normalise_lc()`:
      x Cadence times must be sorted to find segments.
      i Sort each star by time before normalising.

# prepare_binned removes a level step between segments

    Code
      print(round(range(b$flux), 6))
    Output
      [1] 1 1

