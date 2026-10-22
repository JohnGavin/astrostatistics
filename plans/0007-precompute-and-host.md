# Plan: precompute, host small tables, read them in the browser (ISSUES #7)

Status: agreed, 2026-10-22. Nothing built yet.

## Goal

Answer #7 with measurements: can a sector's results live as parquet on
Hugging Face (HF) and be read by a static dashboard, with no server and no
live MAST access? Do it on one slice first.

## Facts this plan rests on (checked 2026-10-22)

| Fact | How checked |
|---|---|
| One QLP star = one 1.46 MB FITS file, 24,165 rows × 14 columns | downloaded 3 files, read headers (#2) |
| MAST sends no `Access-Control-Allow-Origin`, so browsers cannot fetch from it | `curl` with an `Origin` header |
| HF parquet answers browser requests (`access-control-allow-origin: *`) and serves byte ranges (`206 Partial Content`) | `curl` with `Origin` and `Range` headers on a public HF dataset |
| HF limits unauthenticated file resolves to 3,000 per 5 minutes | `ratelimit-policy` header on the same request |
| astropy box least squares (BLS) takes 10.35 s per star, one core, on a dense period grid | `bench/bls_bench.py` (#3) |

Byte-range reads mean a browser can fetch one star's rows from a large
parquet file without downloading the whole file, provided the file is
sorted by star so its row groups (blocks of rows with min/max statistics)
can be skipped.

## Shape of the pipeline

```
QLP target list ──► batches of 1,000 stars
                        │
         fetch (network) │  download FITS → keep 4 columns → delete FITS
                        ▼
                 cadences (local, temporary)
                        │
                 search │  bin to 10 min → BLS → top peaks per star
                        ▼
      stars ◄── signals ──► events          (small: always hosted)
                        │
         calibrate      │  injection-recovery + inverted light curves
                        ▼
        select drill-down stars (signal above calibrated threshold)
                        │
                        ▼
      cadences for drill-down stars only     (hosted, sorted by star)
                        │
                        ▼
            HF dataset repo ──► static dashboard (duckdb in the browser)
```

## Steps

### 1. Pick the slice

A random sample of the QLP target list (`s0098.csv`: TIC id, RA, Dec),
drawn by committed code with a fixed seed. Each stage is a superset of
the one before (take the first n rows of one shuffled list), so results
carry forward. Stages grow only when the previous one passes:

| Stage | Stars | Downloads | What it proves |
|---|---|---|---|
| 1a | 10 | ~15 MB | every step runs end to end, including the case where no star has a signal |
| 1b | 100 | ~150 MB | per-star time and failure modes (download errors, bad files); a rough false-alarm threshold |
| 1c | 1,000 | ~1.5 GB | storage and browser measurements (step 7) on files big enough to have many row groups; a false-alarm threshold good to about 1 in 1,000 |
| 1d | ~39,000 | ~57 GB (estimate) | only if 1c's measured cost projects to an acceptable run time |

10 and 100 stars are enough to test the pipeline. 1c exists because two
of #7's questions need more stars: whether the browser can skip most of a
large sorted file, and where the noise tail sits (100 flipped light
curves can't place a 1-in-1,000 threshold).

### 2. Fetch and reduce (the only step needing the network)

Per batch of 1,000 stars, as one `targets` dynamic branch run by `crew`
workers:

1. Download each FITS to a temporary directory.
2. Read it in R with `FITSio`; keep `TIME`, `DET_FLUX`, `DET_FLUX_ERR`,
   `QUALITY`, plus TIC id and the header's stellar values (TESS magnitude,
   radius, temperature).
3. Drop rows with a non-zero quality flag; write one parquet per batch.
4. Delete the FITS files.
5. Append to a manifest: star, rows kept, bytes downloaded, seconds, status
   (ok / download failed / parse failed). A failed star is recorded, never
   silently skipped.

Batches, not one file per star, keep HF file counts low and stay under the
3,000-per-5-minute limit when reading.

Under T (#4) this step sits outside the sandbox, because T nodes have no
network. For the prototype, plain `targets` is enough; the T decision does
not block this plan.

### 3. Search

1. Bin each light curve to 10 minutes (average consecutive points in
   software; transits last hours).
2. Run BLS. Prototype: astropy through `reticulate`, because it is the
   tested oracle. The Rust kernel via `rextendr` comes later and must match
   astropy on the same stars.
3. Keep the top 3 peaks per star. For each: period, mid-transit time,
   duration, depth, signal-to-noise ratio (SNR, depth divided by its
   uncertainty), BLS power.

Outputs, one table per level (option 1 in #4):

| Table | One row per | Main columns |
|---|---|---|
| `stars` | star | TIC id, RA, Dec, magnitude, noise level, best SNR, n signals |
| `signals` | star × peak | period, epoch, duration, depth, SNR, odd/even depth difference |
| `events` | single transit of a signal | time, depth, points in transit, per-event SNR |

### 4. Calibrate (the statistics)

- **Injection-recovery:** add synthetic transits of known period and depth
  to a random 10% of real light curves, rerun the search, record how often
  they come back. Gives detection efficiency against depth and period.
- **False alarms:** run the same search on flipped light curves (dips
  become bumps, so any "transit" found is noise). The SNR distribution of
  those peaks sets the threshold for a chosen false-alarm rate across all
  stars searched.

### 5. Select drill-down stars

Stars with at least one signal above the step-4 threshold. Measure what
fraction that is; it decides the size of the hosted `cadences` table.

### 6. Host on HF

One public HF dataset repo (TESS data is public domain; credit MAST and
QLP in the dataset card).

```
stars.parquet
signals.parquet
events.parquet
calibration.parquet
manifest.parquet
cadences/sector=98/part-0000.parquet ...   # drill-down stars only, sorted by TIC id
```

Upload with the HF token read from the environment (`Sys.getenv`), never
written to a file in the repo.

### 7. Measure (the deliverables for #7)

| Measurement | Why |
|---|---|
| parquet size of `cadences` for the slice at full cadence, 10-min and 30-min bins | decides binning and whether a full sector fits |
| size of `stars`, `signals`, `events` | expected small; confirm |
| upload time | operational cost per sector |
| duckdb (R) over `hf://`: one star; all of `stars`; a filter that scans everything | server-side query cost |
| duckdb-wasm in a browser: load `stars`; one star's cadences | the dashboard's real experience |

Pass criteria (agreed): in the browser, the `stars` table loads in under
5 s and one star's cadences in under 2 s.

### 8. Dashboard (only after step 7 passes)

A static page reading HF through duckdb-wasm, one page per level in #5.
Audit the existing dashboard's components first and give each a use /
not-applicable verdict.

## Checks that must be able to fail

- Injected transit at a known period is recovered (positive control);
  break it by injecting depth 0 and confirm it is not "found".
- Every TIC id in `signals` and `events` exists in `stars`.
- Row count of hosted `cadences` equals the sum over drill-down stars in
  the manifest.
- The manifest has a row for every star in the slice; none silently absent.

## Owner decisions (2026-10-22)

1. Slice: random sample, staged 10 → 100 → 1,000 (step 1).
2. Prototype search engine: astropy via `reticulate` first.
3. HF location: the owner's personal account.
4. Browser pass criteria: `stars` loads in under 5 s; one star's cadences
   in under 2 s.

## Out of scope here

Hosting every star's cadences; pixel data; vetting against Gaia neighbours;
the T migration; the Rust kernel (all tracked elsewhere in ISSUES.md).
