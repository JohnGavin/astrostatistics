# a results file is refused when it still holds a signature or a query string

    Code
      browser_assert_clean("see https://x.test/a?X-Amz-Signature=abc")
    Condition
      Error in `browser_assert_clean()`:
      x The results file contains a signature or expiry marker, so it was not used.
      i Signed URLs must never be stored; the page strips them before saving.

---

    Code
      browser_assert_clean("see https://x.test/a?page=2")
    Condition
      Error in `browser_assert_clean()`:
      x The results file contains a URL with a query string, so it was not used.
      i Only scheme, host and path may be kept.

# schema 1 is required and missing fields are named

    Code
      read_browser_results(write_json_file(bad_schema))
    Condition
      Error in `validate_browser_results()`:
      x Results must be a JSON object with `schema: 1`.
      i Got schema "2".

# steps and the run label are read from the file, not retyped

    Code
      print(as.data.frame(st[, c("step", "ms", "rows", "limit_ms", "verdict",
        "requests", "body_bytes")]), row.names = FALSE)
    Output
              step     ms  rows limit_ms verdict requests body_bytes
       instantiate 4210.4    NA       NA     n/a        1   35659694
          register    3.2    NA       NA     n/a        0          0
        stars_cold 3200.7   100     5000    PASS        2      69001
        stars_warm   40.1   100       NA     n/a        0          0
         full_cold 2600.3 18000     2000    FAIL        2      69001
         full_warm   35.9 18000       NA     n/a        0          0
        min10_cold 1500.8  3100     2000    PASS        2      69001
        min10_warm   22.5  3100       NA     n/a        0          0
         blob_cold  650.2 11882     2000    PASS        1      97657
         blob_next  600.4  9000       NA     n/a        0          0

# per-request rows split the Range header and keep host classes only

    Code
      print(tab[tab$step == "stars_cold" | tab$step == "instantiate", c("step",
        "host_class", "requested_host_class", "range_start", "range_end", "status",
        "bytes", "ms")], row.names = FALSE)
    Output
              step host_class requested_host_class range_start range_end status
       instantiate   jsdelivr             jsdelivr          NA        NA    200
        stars_cold        cdn              resolve        1000     65535    206
        stars_cold        cdn              resolve       65536     70000    206
          bytes   ms
       35659694 3900
          64536  620
           4465  481

# run-log rows map each step to seconds, stars and body bytes

    Code
      print(as.data.frame(r[, c("step", "n_stars", "seconds_sum", "bytes_in")]),
      row.names = FALSE)
    Output
                      step n_stars seconds_sum bytes_in
       browser:instantiate      NA      4.2104 35659694
          browser:register      NA      0.0032        0
        browser:stars_cold     100      3.2007    69001
        browser:stars_warm     100      0.0401        0
         browser:full_cold       1      2.6003    69001
         browser:full_warm       1      0.0359        0
        browser:min10_cold       1      1.5008    69001
        browser:min10_warm       1      0.0225        0
         browser:blob_cold       1      0.6502    97657
         browser:blob_next       1      0.6004        0

# the summary names the verdict and says when fewer than two criteria were judged

    Code
      cat(browser_summary_lines(res), sep = "\n")
    Output
      Browser read timing browser-20261027T214512: PASS
        stars_cold       3201 ms (limit 5000 ms): PASS
        blob_cold         650 ms (limit 2000 ms): PASS
        full_cold        2600 ms (limit 2000 ms): FAIL [parquet range reads, superseded; reported, not judged]
        min10_cold       1501 ms (limit 2000 ms): PASS [parquet range reads, superseded; reported, not judged]

# one-star loading is judged on blob_cold: 2500 ms against the 2000 ms limit is FAIL

    Code
      cat(slow, sep = "\n")
    Output
      Browser read timing browser-20261027T214512: FAIL
        re-scored: the file says PASS
        stars_cold       3201 ms (limit 5000 ms): PASS
        blob_cold        2500 ms (limit 2000 ms): FAIL
        full_cold        2600 ms (limit 2000 ms): FAIL [parquet range reads, superseded; reported, not judged]
        min10_cold       1501 ms (limit 2000 ms): PASS [parquet range reads, superseded; reported, not judged]

# candidate layout steps are recorded but never change the verdict

    Code
      print(as.data.frame(st[9:12, c("step", "candidate", "requests", "body_bytes")]),
      row.names = FALSE)
    Output
                  step candidate requests body_bytes
             blob_cold     FALSE        1      97657
             blob_next     FALSE        0          0
       prefetch_footer     FALSE        1      14209
         prefetch_star      TRUE        1      97657

