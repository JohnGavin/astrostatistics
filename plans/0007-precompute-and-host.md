# Plan: precompute, host small tables, read them in the browser (ISSUES #7)

Status: agreed, 2026-10-22. Stages 1a and 1b built and run (see "Stage 1a
result" and "Stage 1b result"); later stages not started.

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

## Stage 1a result (measured 2026-10-22, 10 stars, one laptop, 2 crew workers)

Code: `_targets.R`, `config.R` (every setting, including `n_stars`), `R/`.
Environment: `default.R` generates `default.nix` (R 4.5.2, Python 3.13 with
astropy 7.1.1). The full run (`tar_make()`) took 52.9 s wall time, all
targets green. Tests: 64 pass, 0 fail, 0 skipped.

| Measurement | Value |
|---|---|
| Manifest status | 10 ok, 0 download_failed, 0 parse_failed |
| Bytes downloaded | 1,460,160 per star (14,601,600 in total) |
| Fetch + read + reduce | 2.13 s per star (mean of 10; includes the download) |
| Rows read / kept (`QUALITY == 0`, finite flux) | 241,641 / 102,203 (42%) |
| Stars with zero kept rows | 2 of 10 (every row flagged); recorded as `no_good_rows`, not searched |
| Binned points per searched star | 4,380 to 4,727 |
| BLS, real light curve (top 3 peaks) | 3.79 s per star (mean of 8) |
| BLS, flipped light curve (best peak) | 3.51 s per star (mean of 8) |
| Injection controls | positive 3.76 s, negative 3.73 s |
| Parquet sizes | cadences 1,326,507 B (102,203 rows); stars 3,055; signals 3,808; events 3,400; manifest 2,232; calibration 1,891 |
| Events | 103 rows for 24 signals |

BLS here is faster than the 10.35 s in `bench/bls_bench.py` because the
search runs on 10-minute bins (about 4,400 points) instead of 24,165.

Calibration at n = 10 (positive control on the quietest star, 308396776):

- Injected 3.18 d box, depth 2.09e-3 (2 times the binned point scatter):
  best period 3.1800 d, SNR 17.4, recovered.
- Same star, depth 0: best period 9.1644 d, SNR 5.2, not recovered at 3.18 d.
- Flipped light curves (8 stars) best SNR: 4.6, 4.9, 19.1, 24.3, 24.9, 33.9,
  38.4, 45.8.

Top real signal per star (period d, SNR; flipped-twin best SNR in brackets):

| TIC id | Top period | SNR | Flipped best SNR |
|---|---|---|---|
| 349519894 | 18.69 | 8.6 | 19.1 |
| 29828662 | 10.74 | 18.3 | 24.9 |
| 306506199 | 19.08 | 34.3 | 45.8 |
| 308396776 | 9.16 | 5.2 | 4.9 |
| 121504484 | 7.27 | 25.1 | 38.4 |
| 279641086 | 17.56 | 28.1 | 24.3 |
| 9341324 | 9.62 | 36.8 | 34.0 |
| 13914461 | 20.00 | 4.9 | 4.6 |
| 431695782, 434238040 | not searched | | |

Each check was made to fail once on purpose (break the code, run its test
file, confirm red for the expected reason, restore):

| Break | Test that went red |
|---|---|
| URL zero-pad 16 to 15 digits | `test-urls.R` (2 failures) |
| Sampler seed depends on n | `test-sample.R` superset test |
| Binning sums instead of averaging | `test-bin.R` (2 failures) |
| BLS reports period 5% too long | `test-bls.R` positive control |
| Reduction keeps flagged rows | `test-fetch.R` reduce test |
| Integrity ignores orphan signals | `test-integrity.R` orphan test |

The negative control (injected depth 0 must not be found at 3.18 d) was
checked in the other direction by the positive control: the same search
finds 3.18 d when depth is 2e-3 and does not when depth is 0.

What this shows and does not show:

- Every step runs end to end, including stars with no usable rows.
- In 4 of 8 stars the flipped light curve reaches a higher SNR than the real
  one, and in 3 more it is within 10% of it. At this sample size no real
  signal stands above the noise; this stage makes no detection claim. In 4
  of 8 stars the top period is 17 to 20 d (the search ceiling is 20 d) and
  in 5 of 8 the top duration is the 0.2 d top of the grid, which is what slow
  trends and single dips look like.
  Whether that is systematics in `DET_FLUX` is **INDETERMINATE** at n = 10;
  stage 1b's 100 flipped curves are the first place a threshold can be read.
- The `QUALITY == 0` rule removes 58% of rows and all rows of 2 stars.
  Which flag bits cause this is not yet measured.
- `crew` with 2 local workers worked; the parallel branches are why wall time
  (52.9 s) is less than the summed per-step times.

## Stage 1b result (measured 2026-10-24, 100 stars, 8 crew workers)

Two runs of `tar_make()` that differ in ONE `config.R` value, the BLS period
ceiling: run 1 `ceiling20` (control, 20 d), run 2 `ceiling28` (28 d). Both
searched the same 100 stars: the first 100 of the seeded shuffle, asserted to
start with stage 1a's 10 (target `superset_check`, green). Tests: 120 pass,
0 fail, 0 skipped, 0 warnings.

**Timings and sizes live in `plans/run_log.csv`** (also
`data/run_log.parquet`, derived from it): one row per stage, run and step, with
seconds (sum and per star), bytes in and out, UTC time and git commit. It is
appended to by `scripts/record_run.R` and never overwritten. Numbers below that
are in the log are not retyped; read them there. Stage 1a rows are NOT in the
log: 1a's per-step timings were not recorded per step and its data directory
is gone, so they cannot be regenerated from code.

Notes on reading the log: `download` and `reduce` are summed from the manifest
(per-star seconds); `bin`, `bls_real`, `bls_flipped` from the search summary,
over the 84 searched stars; `injection` from `targets` metadata, 30 runs (its
`n_stars` column counts runs); `total_wall` is the sum of the `ended pipeline`
times of every `tar_make()` call needed to finish the run (3 calls in run 1,
4 in run 2, because of the crash below, so it is not the time of one clean run:
**a clean single-call wall time is INDETERMINATE**). Per-star seconds at 8
workers are higher than at 2 (BLS about 4.6 s against 3.8 s); the workers
compete for cores.

### Manifest and quality accounting (identical in both runs)

| Measurement | Value |
|---|---|
| Manifest status | 100 ok, 0 download_failed, 0 parse_failed |
| Rows read / kept | 2,416,335 / 1,026,355 (42.5%) |
| Rows with `QUALITY != 0` | 1,152,162 (47.7%) |
| Rows with `QUALITY == 0` but non-finite time, flux or error | 237,818 (9.8%) |
| Rows with an undecodable `QUALITY` (NA, negative, 2^32 or more) | 0 |
| Stars searched / stars with zero kept rows | 84 / 16 |
| Orbit labels | from the `ORBITID` column (205 to 208), not derived |

The identity holds: 1,026,355 + 1,152,162 + 237,818 = 2,416,335. Stage 1a's
"58% of rows dropped by the QUALITY mask" mixed the two causes: about 48% is
`QUALITY != 0` and about 10% is non-finite values on rows that passed it.

Flag bits by rows with the bit set (`data/quality_bits.parquet`, one row per
star, orbit and bit; "alone" = that is the only bit set):

| Bit (value) | Rows with | Rows alone | Stars |
|---|---|---|---|
| 29 (536,870,912) | 1,028,804 | 753,106 | 100 |
| 30 (1,073,741,824) | 336,031 | 108,638 | 100 |
| 11 (2,048) | 155,317 | 2,940 | 49 |
| 5 (32) | 2,535 | 233 | 100 |
| 2 (4) | 535 | 0 | 100 |

No other bit occurs. Bit meanings are NOT stated: the FITS header gives column
names (`TTYPE6 = 'QUALITY'`) and no bit definitions, so the meaning column is NA.
Rows flagged in each orbit (flagged / total): 205 285,990 / 608,745; 206
266,776 / 590,445; 207 289,285 / 617,045; 208 310,111 / 600,100. Per the owner
decision the mask is unchanged. Bit 29 is set on 89% of flagged rows and bit
30 on 29%; whether either may be ignored needs its documented meaning first.

### Noise threshold from the 84 flipped light curves

| Quantity | Run 1 (20 d) | Run 2 (28 d) |
|---|---|---|
| Flipped best SNR, median | 5.354 | 5.354 |
| 90th percentile | 20.016 | 20.826 |
| 95th percentile | 34.106 | 34.106 |
| 99th percentile | 51.053 | 51.053 |
| Maximum | 76.750 | 76.750 |
| Real stars' top SNR, median / maximum | 5.200 / 51.858 | 5.414 / 51.858 |
| Real stars whose top SNR exceeds the flipped 99th percentile | 1 of 84 | 1 of 84 |
| Real stars whose top SNR exceeds the flipped maximum | 0 of 84 | 0 of 84 |
| Real stars whose top SNR exceeds their own flipped twin | 39 of 84 | 41 of 84 |

With 84 values the 99th percentile is an interpolation between the top two
or three values, not a measured 1-in-100 tail. The real stars' top SNR
does not stand above the flipped one (medians 5.2 and 5.4; real maximum 51.9
against flipped maximum 76.7). This stage makes no detection claim.

### Injection recovery (10 random searched stars x 3 depths, one random period in 1 to 10 d each; recovered = period within 1%)

| Depth | Run 1 recovered | Run 2 recovered |
|---|---|---|
| 1e-3 | 4 of 10 | 3 of 10 |
| 3e-3 | 9 of 10 | 9 of 10 |
| 1e-2 | 10 of 10 | 10 of 10 |

Controls (star 279088861, 3.18 d box at 2 times the binned scatter,
depth 7.36e-4): found at 3.1803 d, SNR 28.75, recovered in both runs; depth 0
is not found at 3.18 d (best 19.90 d in run 1, within 1% of the 20 d ceiling;
20.66 d in run 2; SNR 13.5 both times). Which 1e-3 injections were lost differs between runs
because the period grid changed; ten injections per depth cannot say more.

### Period ceiling, run 1 against run 2 (per star in `plans/ceiling_comparison.csv`)

| Quantity (84 searched stars, rank-1 signal) | Run 1 (20 d) | Run 2 (28 d) |
|---|---|---|
| Top period within 5% of the ceiling | 7 | 1 |
| Top period within 1% of the ceiling | 2 | 1 |
| Top duration at the 0.2 d edge of the grid | 39 | 41 |
| Top period unchanged (within 1%) between runs | 71 | 71 |
| Top period above 20 d | 0 | 13 |

(The 0.2 d grid value comes back from astropy as 0.201 d; the edge test
allows 0.005 d.) So the ceiling mattered: 13 stars moved their top peak into
20 to 28 d, and the pile-up near the ceiling shrank from 7 to 1. The top
duration at the grid edge did not change (39 to 41), so that pile-up is not a
ceiling effect: stage 1a's 5 of 8 became 39 of 84, which is what slow trends
and single dips look like. Whether the long-period peaks are systematics in
`DET_FLUX` is **INDETERMINATE** here; the data span was not measured in this
stage, so how many transits a 20 to 28 d period gives is not stated.

### Operational finding: crew workers crashed

Without a worker log directory the injection-recovery workers crashed ("the
crew worker ... crashed 6 consecutive time(s)") on 4 of 4 `tar_make()` attempts
(2 per run); each attempt completed some branches, and the cached results were
kept. With `log_directory` set both re-runs completed. `_targets.R` now sets it
(`data/crewlogs`, gitignored). Cause **INDETERMINATE**: the same 30 injections
run one after another in a plain R session without error, and no crash
message reached the worker logs. The controller is not part of any target hash,
so results are unaffected. In run 2, changing `config.R` re-ran everything
(`CONFIG` is a global every function depends on), so run 2 downloaded the 100
files again.

Checks made to fail once on purpose: bit decoding (shifted every bit by one):
`test-quality.R` went red with 8 failures, restored, green. Not falsified in
this stage: the threshold, injection-design, run-log and prefix tests.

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
5. (2026-10-23) Quality mask: keep `QUALITY == 0` for now. In stage 1b,
   count rows dropped per flag bit (and per orbit) before choosing which
   bits, if any, to ignore. Do not loosen the mask before that count.

## Out of scope here

Hosting every star's cadences; pixel data; vetting against Gaia neighbours;
the T migration; the Rust kernel (all tracked elsewhere in ISSUES.md).
