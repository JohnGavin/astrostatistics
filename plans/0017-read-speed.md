# Plan 0017: one-star read from Hugging Face in under 2 s (ISSUES #14, status note for #7)

Measured 2026-11-02, R 4.5 with DuckDB 1.4.4 `httpfs`, one machine and network, the
hosted dataset at commit `33556bc65c111c7750f8d3ffc3cbbb3bbd27cd12`, star 201374538
(13,114 rows full, 4,467 rows binned). Not a browser: the browser path already reads one
star in 0.49 to 0.61 s (plans/0007, "Measured on Hugging Face", 2026-10-29).

## Premise (re-measured before any change)

`scripts/verify_hf.R` (existing code, run label `read-speed-premise`, stage
`1c-hf-verify`): STATUS PASS, `hf_read:one_star_full` 3.125 s, `hf_read:one_star_10min`
3.064 s, `hf_read:stars` 1.155 s. One run each. The 3.6 and 3.5 s of 2026-10-31 were
single runs too; the repeated medians below are 3.02 and 3.00 s. The premise holds.

## Where the time goes

Request log of one untimed read per variant (`plans/hf_read_requests.csv`, DuckDB's
`duckdb_logs_parsed('HTTP')`): the baseline makes 7 requests, in this order and one
after another: 1 HEAD, 1 footer read, 5 data reads (one per column chunk of the one
row group that the `tic_id` statistics leave), 1.13 MB in all. The requests add up to
2.99 to 3.01 s of a 3.0 s read. `LOAD httpfs` costs 0.011 s (median of 7). The
2026-10-27 split (plans/0007, "Read-time diagnosis") is unchanged: HEAD 0.35 s, footer
0.5 to 0.6 s, five data reads 2.5 to 2.8 s; about 0.5 s of fixed cost per request, 0.03 to
0.14 s per MB. Time follows the request count, not the bytes.
Row-group pruning already works: `parquet_metadata()` shows 101 row groups with
`tic_id` min/max statistics and one is read.

## Levers, one change at a time

Each lever is one change from the baseline (`SELECT *` on `hf://`), measured in the same
session. 7 rounds; every round runs every variant once in a seeded random order, so the
baseline is re-measured 7 times alongside. "Cold" means a new DuckDB connection (or curl
handle) per read, so no DuckDB cache and no open connection; the operating system's DNS
cache and the CDN's cache are not reached, so this is cold-ish. Every variant was first
checked to return the baseline's rows (same values) or the run stops. Medians in seconds,
(min to max); `plans/hf_read_speed.csv` has all columns, `plans/hf_read_speed_runs.csv`
every read, run-log stage `1c-hf-read`, run `read-speed-1`.

| Variant (one change) | Full cadence | 10-minute | Requests | Under 2 s |
|---|---|---|---|---|
| baseline `SELECT *` | 3.018 (2.987 to 3.068) | 2.998 (2.954 to 3.422) | 7 | no |
| projection (`time, flux, flux_err`) | 2.680 (2.579 to 2.783) | 2.666 (2.600 to 2.895) | 6 | no |
| pinned revision `https://.../resolve/<sha>/` | 2.983 (2.914 to 3.110) | 3.125 (2.996 to 8.438) | 7 | no |
| `enable_http_metadata_cache` | 3.052 (2.959 to 3.351) | 3.144 (3.008 to 3.197) | 7 | no |
| `prefetch_all_parquet_files` | 3.050 (2.989 to 3.133) | 3.016 (3.004 to 3.086) | 7 | no |
| `httpfs_client_implementation = 'httplib'` | 3.089 (3.038 to 3.143) | 3.078 (2.943 to 3.115) | 7 | no |
| `httpfs_client_implementation = 'curl'` | 2.443 (2.397 to 2.600) | 2.456 (2.357 to 2.542) | 7 | no |
| curl client + projection (two levers) | 2.103 (2.064 to 2.778) | 2.109 (2.064 to 2.218) | 6 | no |
| R reader of the per-star file, index read inside the timer | 0.758 (0.695 to 0.879) | n/a | 2 | yes |
| same, index already in memory (a session's later stars) | 0.415 (0.339 to 0.459) | n/a | 1 | yes |
| same, binned to 10 minutes in R | n/a | 0.424 (0.365 to 0.468) | 1 | yes |

What helped, and what did not:

- The per-star file (`cadences_by_star.bin`, already hosted since 2026-10-29) read with
  `read_hf_star()` (R/read_speed.R): 4.0 times faster including the index read, 7.3 times
  with the index in memory. It needs one GET of `stars.parquet` (65 KB, 0.34 s) for the
  star's byte range, then one Range request. The 10-minute rows are the star's full-cadence
  rows binned with `bin_cadences()`, equal to the hosted `cadences_10min.parquet` rows
  (checked for this star by the measurement script, and for the fixture in the tests), so
  no second file and no upload are needed.
- `curl` client: 0.57 s faster at the same 7 requests, well outside the spread of both;
  `httplib`, the default, is the same as the baseline. Why the curl client is faster was not
  investigated. Projection removes one request (the `quality` column
  chunk) and 0.34 s. Stacked, the two reach 2.10 s: still over 2 s.
- No effect: pinned-revision URL, metadata cache, `prefetch_all_parquet_files` (all within
  0.05 s of the baseline, inside its spread). Measured on 2026-10-27 (plans/0007) and not
  repeated: `enable_object_cache` (no effect) and the signed CDN URL (1.96 s, but it expires
  within the hour, so it is not a drop-in).

## Verdict

Under 2 s is reached for both reads, in R, with a read-side lever only. The layout change
of step 3 of the issue (clustering by star, small row groups, one file per bucket) is not
needed, so none was built; nothing has to be uploaded for #14. The DuckDB query path itself
stays above 2 s whatever setting is used (best 2.10 s). `scripts/verify_hf.R` now also times
the per-star read (`hf_read:one_star_blob`, `hf_read:one_star_10min_blob`, each with its own
index read) next to the old query steps, which stay as the reference.
The 2 s target stays; it has one home, `CONFIG$read_one_star_target_s`, and a test keeps the
browser page's millisecond limit equal to it.

Limits of this measurement: one machine, one evening, one star; the CDN cache and the
operating system's DNS cache were not cold; the browser is a separate measurement (above).
The `blob_*` variants were not run on a second star.

## Projection for ISSUES #7: one CCD (~39,000 stars), a projection, not a measurement

Method: bytes and rows per sampled star from the 1,000-star prototype (hosted file sizes in
`data/hf_stage/MANIFEST.csv`, `plans/storage_1c.csv`), multiplied by 39,000. Parquet footer
size: 44,966 B for 101 row groups (445 B per row group; last 8 bytes of the staged file),
scaled with the number of row groups of 98,304 rows. Read times start from the measured
numbers above and add the extra footer or index bytes at the measured 0.03 to 0.14 s per MB
(plans/0007). Read times here are estimates with that single assumption.

| Quantity | 1,000 stars (measured) | ~39,000 stars (projection) |
|---|---|---|
| `cadences.parquet`, full cadence | 101.8 MB, 101 row groups | 3.97 GB, about 3,930 row groups |
| `cadences_10min.parquet` (10-min bins) | 37.9 MB, 36 row groups | 1.48 GB, about 1,370 |
| 30-min bins | 13.6 MB, 12 row groups | 0.53 GB, about 465 |
| `cadences_by_star.bin` | 81.0 MB | 3.16 GB (offsets stay exact; one file; hosting limits not checked) |
| `stars.parquet` with the index | 65.4 KB | 2.55 MB |
| footer, full / 10-min | 45.0 KB / 16.4 KB | 1.75 MB / 0.62 MB |
| one star, DuckDB query, full cadence | 3.0 s | about 3.1 to 3.8 s (7 or more requests; larger footer) |
| one star, per-star file, first star incl. index | 0.76 s | about 0.9 to 1.1 s (index 2.55 MB instead of 65 KB) |
| one star, per-star file, later stars | 0.42 s | 0.42 s (one request, 100 KB) |

So the per-star file is the layout that scales; a DuckDB query on the sorted parquet
files would move further from 2 s with the star count. The one-CCD slice itself still needs
an "upload" before any of this can be measured on Hugging Face.

## Reproduce

    Rscript --vanilla scripts/measure_read_speed.R [tic_id] [run label]   # network, ~6 min
    Rscript --vanilla scripts/verify_hf.R                                 # now also times the per-star read
