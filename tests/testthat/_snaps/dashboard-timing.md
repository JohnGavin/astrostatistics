# a timing file becomes one run-log row per page and cold load

    Code
      print(as.data.frame(rows[, c("run", "step", "seconds_sum", "bytes_in")]),
      row.names = FALSE)
    Output
                                        run        step seconds_sum bytes_in
       dashboard-timing-20261029T160000Z-r1 page:sector      2.1000  1500000
       dashboard-timing-20261029T160000Z-r2 page:sector      1.9000  1490000
       dashboard-timing-20261029T160000Z-r1   page:star      2.4004  1800000
       dashboard-timing-20261029T160000Z-r2   page:star          NA       NA

# a missing, malformed or empty timing file is refused with a reason

    Code
      read_dashboard_timing(no_pages)
    Condition
      Error in `read_dashboard_timing()`:
      x The timing file holds no pages, so there is nothing to record.

