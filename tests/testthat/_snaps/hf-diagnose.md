# requests are labelled head, footer (ends at the last byte) or data

    Code
      print(tab, digits = 6, row.names = FALSE)
    Output
         role start_s duration_s  bytes
         head 1000.00      0.388      0
       footer 1000.39      0.758  65536
         data 1001.16      0.546    254
         data 1001.71      0.529 687039
         data 1002.24      0.572 363460
         data 1002.82      0.465  19147
         data 1003.29      0.488   4590

# a log missing a column is refused with the column named

    Code
      diag_classify(bad)
    Condition
      Error in `diag_classify()`:
      x The HTTP log is missing columns: range, content_length, content_range, and status.
      i Expected columns: type, start_s, duration_ms, range, content_length, content_range, and status.

# a query summary counts requests, bytes and seconds by role

    Code
      print(t(s), digits = 6)
    Output
                        [,1]
      n_requests       7.000
      n_head           1.000
      n_footer         1.000
      n_data           5.000
      bytes      1140026.000
      request_s        3.746
      head_s           0.388
      footer_s         0.758
      data_s           2.600
      span_s           3.776
      wall_s           3.760
      outside_s        0.000
      sequential       1.000

# medians are taken per combination of keys across repeats

    Code
      print(m, row.names = FALSE)
    Output
       form query wall_s footer_s reps
         hf  cold    3.4       NA    3
        cdn  cold    2.2      0.3    3

---

    Code
      diag_medians(runs[0, ], c("form", "query"), "wall_s")
    Condition
      Error in `diag_medians()`:
      ! `runs` has no rows.

# a curl timing line is parsed, and a malformed line is an error

    Code
      diag_parse_curl_w("code=302 connect=oops")
    Condition
      Error in `diag_parse_curl_w()`:
      x Cannot read curl timing line "code=302 connect=oops".
      i Missing or non-numeric fields: connect, tls, ttfb, total, redirects, and bytes.

