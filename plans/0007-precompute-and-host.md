# Plan: precompute, host small tables, read them in the browser (ISSUES #7)

Status: agreed, 2026-10-22. Stages 1a, 1b and 1c built and run (see "Stage 1a
result", "Stage 1b result", "Stage 1b fixes" and "Stage 1c result"); uploaded to Hugging Face
(see "Hugging Face upload" and "Read-time diagnosis"); the browser page is
built but not yet run; 1d not started.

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

**Superseded by "Stage 1b fixes" below:** the cause was found (a worker's
process handle being garbage collected) and logging was not the fix.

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

## Stage 1b fixes (measured 2026-10-24, same 100 stars, 8 crew workers)

Four problems left by stage 1b, fixed in this order, one change per
verification run. Timings and sizes of the two full runs are in
`plans/run_log.csv` (stage `1b`, runs `fixes_control` and `fixes_quality`).
No detection claim is made anywhere here; no bit meaning is stated.

**Reading the run log.** `fixes_control` is the clean timing run (one
`tar_make()` call, 159.6 s wall). `fixes_quality` ran while the machine was
heavily loaded by other jobs (`uptime` showed load averages of 82 on 12 cores),
its per-star BLS time is 46.5 s against 4.24 s in `fixes_control`, and 12 of
100 downloads failed (11 "Could not resolve host", 1 timeout, all recorded as
`download_failed`, none skipped). Those 12 branches were re-run in a second
`tar_make()` call (32.1 s); `total_wall` is the sum of the two calls (1,950.7
s). Do not compare its step seconds with other runs. Its `injection` row counts
60 runs because the injection design depends on which stars were searched, so it
ran twice. After the retry every output matches the reference exactly (below).

### 1. Each target depends only on the settings it uses

Cause: functions read the global `CONFIG` (often in default arguments), and
`targets` hashes every global a function uses, so any setting change made every
target outdated.

Change (`config.R`, `R/config_stage.R`, `_targets.R`, and the `R/` functions):
no function in `R/` mentions `CONFIG` any more; each takes the settings it needs
as an argument. `_targets.R` has eight small settings targets (`cfg_fetch`,
`cfg_search`, `cfg_calibrate`, ...), each a subset of `CONFIG` named in
`CONFIG_STAGES`. Fetch and reduce receive the star list and `cfg_fetch` (sector,
URL base, download tries and timeout, orbit gap) only. Calibration receives the
search settings as well as its own, because it runs the search. Settings
targets are the only targets that read `CONFIG`; they re-run on any edit, and a
target downstream of one re-runs only if the value changed.

Control run (settings identical to 1b run 2), one `tar_make()` call: 263
targets completed, wall 2 min 39.6 s. Compared with the 1b run-2 reference in
`stage-1b-pipeline/data/` by `identical()` on the parquet tables, after
re-downloading all 100 files:

| Table | Rows x columns | `identical()` | Max abs difference |
|---|---|---|---|
| signals | 252 x 12 | TRUE | 0 |
| stars | 100 x 13 | TRUE | 0 |
| events | 3,269 x 6 | TRUE | 0 |
| threshold | 12 x 2 | TRUE | 0 |
| quality_bits | 3,611 x 9 | TRUE | 0 |
| cadences | 1,026,355 x 5 | TRUE | 0 |
| calibration (116 rows) | without the `seconds` column | TRUE | not computed |

Proof that the fix works, three edits to `config.R` (each followed by
`tar_make()` of the settings targets only, then `tar_outdated()`; this order
matters, because `tar_outdated()` is static and cannot know that a setting
target's value is unchanged until that target has re-run):

| Edit | Outdated targets | `fetched`, `stacked`, `cadences`, `manifest` outdated |
|---|---|---|
| reorder two keys (no-op), full `tar_make()` | 8 completed (settings), 255 skipped, 2.7 s | not re-run |
| `bls_max_period` 28 to 30 | 15 (`searched`, `inj_*`, `calibration`, `threshold`, `stars`, ...) | no |
| `n_stars` 100 to 101 (falsification) | 26 | yes |
| `download_tries` 3 to 4 (falsification) | 23 | yes |
| all edits reverted | 0 | no |

Each of the three edits was reverted before the next, and the last row shows
all settings targets back in sync. `tests/testthat/test-config-deps.R` (13
expectations) fails if any function in `R/` mentions `CONFIG`, and checks that
every `CONFIG` key belongs to a stage or is listed as unused by targets. It was
seen to fail on purpose: a `CONFIG` default put back into `bin_lightcurve()`
gave "Expected `names(own)[uses]` to be identical to `character(0)`", restored.

### 2. crew workers died on the injection targets

Symptom reproduced: with the 1b controller minus its log directory, running
only `inj_results` (30 branches) failed 4 of 4 times in the first four attempts
(3 `tar_make()` calls and 1 in-process call) with `the crew worker of task
'inj_results_...' crashed 6 consecutive time(s)`, after 36 to 44 s. The failing
branch differed from run to run.

| # | Hypothesis | Experiment | Result |
|---|---|---|---|
| 1 | The task itself fails (Python, bad star, warnings) | All 30 design rows run one after another in a plain R session, capturing warnings, messages and stdout | 30 of 30 complete, 3.4 to 8.5 s each, 0 warnings, 0 messages, 0 stdout bytes. Rejected. |
| 2 | Memory | Sampled total resident memory of all `R` processes every 2 s during a crashing run | Largest single process 585 MB, all `R` processes together up to 4.1 GB on a 32 GB machine. Not shown to be the cause (an out-of-memory kill is not excluded by this alone). |
| 3 | Python or the payload in a fresh worker | `crew` alone, no `targets`: 8 workers, 30 injection tasks each shipping the full `cadences` table, no worker log | 30 of 30 succeed, 0 crashes, 140 s of summed task time, the same 8 worker processes throughout. Rejected: the failure needs `targets` plus `crew`. |
| 4 | Missing worker logs cause it | The same crashing run with a log directory, plus a per-task trace file (task start, task done, process id, resident memory) | Workers still died: 29 of 37 worker log files lack the final "finished normally" line, and tasks restarted on new process ids. The run completed only because `crew` retries a crashed task and each task survived within the limit of 5 retries. Logging is not the fix. The 1b note that logs were "required in practice" is withdrawn. |
| 5 | A process kills workers | Worker logs of the killed workers | End after the `dplyr` attach message; no error, no segfault text. A silent kill. |
| 6 | `crew` launches workers with `processx` `cleanup = TRUE` (kill the child when its handle object is garbage collected) and drops the handle | Replace the launcher's `launch_worker()` with an identical copy, three arms differing in one thing | see below |

Arm results (`inj_results` only, in-process `tar_make()`, no worker logs):

| Arm | Worker launches | Crashed tasks | Outcome |
|---|---|---|---|
| handles dropped, cleanup on (the `crew` default; control for the copy) | 39 | 28 | `tar_make()` error after 33.2 s |
| handles kept in a registry, cleanup on | 8 | 0 | 30 of 30, 23.8 s |
| handles dropped, `processx` cleanup off | 8 | 0 | 30 of 30, 23.4 s |

Conclusion: workers were killed when `processx` garbage-collected the handle
`crew` no longer held. The injection targets ship the 1,026,355-row `cadences`
table, so the main process collects garbage often; the search targets ship small
inputs, which is the likely reason only injection failed. That `crew` drops the
handle is inferred from the arms; I did not read where. The same picture fits
the 1b run, where I could not tell the cause.

**Superseded fix (removed 2026-10-24).** The first fix was `R/crew_handles.R`, a
copy of `crew` 1.3.0's internal `launch_worker()` (it called `crew:::`) that kept
the handles. The owner ruled that this is copied third-party code and
removed it: the file, its call in `_targets.R` and `test-crew-handles.R` are gone.
The arm measurements above stay as findings; the code does not.

**Fix (owner decision A, 2026-10-24): stop sending the whole table.** The
reason the main process collects garbage so often, and the likely reason only
injection failed, is the payload: each of the 30 injection branches was sent
the full 1,026,355-row `cadences` table. Design (`R/calibrate.R`, `_targets.R`):

- New target `inj_lcs` = `split_injection_lcs(cadences, inj_design)`: a list with
  one data frame per design row (that star's rows only, about 12,000 rows), in
  design order, `iteration = "list"`.
- `inj_results` is `run_injection_row(inj_design, inj_lcs, cfg_calibrate)` with
  `pattern = map(inj_design, inj_lcs)`, so each branch is sent one design row and
  one star's light curve. Chosen over a per-star split plus a lookup because
  `map()` over two aligned targets needs no lookup inside the branch and
  makes "a branch sees one star" checkable. A star used at 3 depths is
  held 3 times (about 30 x 12,000 rows, small).
- `run_injection_row()` aborts if its light curve holds anything other than
  exactly its own star.
- The search targets already ship one star (`fetched` branch); `calibration`
  is one target that needs the control star's rows and is sent `cadences`
  once; `inj_lcs` is also a single task sent `cadences` once. Neither is a
  per-star branch, and neither crashed.

Control (the crash is still reachable without the fix): with the copy removed
and the OLD payload (`inj_results` on the full table, the state just before the
change), `inj_results` invalidated, one `tar_make()` call: `tar_make()` error
"the crew worker of task 'inj_results_...' crashed 6 consecutive time(s)" after
33 s, 33 worker launches (8 expected), none of the 33 worker logs reaching
"finished normally". So the failure is reproducible with no patch.

Verification with the payload change, no patch, 8 workers, `inj_results`
invalidated, one `tar_make()` call each (launches = worker log files in
`data/crewlogs`, emptied before each run; a crash shows as a log without
"finished normally" and as launches above 8):

| Run | Outcome | Worker launches | Logs without "finished normally" | Wall | Load average at end |
|---|---|---|---|---|---|
| control (old payload, no patch) | error, crashed 6 times | 33 | 33 | 33.4 s | 5.4 |
| 1 (`inj_lcs` built too: 33 targets) | 30 of 30 | 8 | 0 | 33.7 s | 8.6 |
| 2 | 30 of 30 | 8 | 0 | 32.3 s | 12.5 |
| 3 | 30 of 30 | 8 | 0 | 31.9 s | 15.3 |

Crashes: 0 in 3 of 3 with the payload change, against a crash in the control.
Path taken: **payload only**; `deployment = "main"` was not needed. The
control was taken in the state just before the change (not by reverting the
change afterwards); the same code with the old payload had also crashed in 4
of 4 attempts earlier. Timings are not inflated by this stage's own load, but
other jobs were running (load rising from 5 to 15); the wall times are within 2
s of each other. Not shown: that the garbage collection of the handle is the
mechanism (the arms above show it for the old payload; this fix only shows
the smaller payload avoids it). Worker logs stay on, as a diagnostic.

Tests (`test-calibrate.R`): each branch gets one star's rows in design order;
`run_injection_row()` refuses the whole table, another star's rows and an empty
table; `_targets.R`'s `inj_results` definition maps over `inj_lcs` and does not
mention `cadences`. Seen to fail on purpose: guard disabled and the split
returning the whole table gave 10 failures (limit reached); `inj_results`
switched back to `cadences` gave "Expected `inj` to match regexp
`map\(inj_design, inj_lcs\)`" and "Expected `grepl("cadences", inj)` to be FALSE".
All restored.

### 3. Undocumented flag values 2^29, 2^30 and 2^11

The QLP data-product description (https://archive.stsci.edu/hlsps/qlp/hlsp_qlp_tess_ffi_all_tess_v1_data-prod-desc.pdf)
lists 9 bits, highest value 4096, so none of these values is defined there.
This section measures; it does not interpret.

New target `quality_cadences` (`data/quality_cadences.parquet`, 2,416,335 rows,
29,097,075 bytes, not hosted): one row per file row with `tic_id`, `cadenceno`,
`orbit`, `time`, `quality`, and `finite` (time, flux and flux error all finite).
`stars` and `manifest` now also carry `camera` and `ccd` from the FITS primary
header (cameras 1 to 4 hold 26, 23, 29 and 22 of the 100 stars). Row counts
flagged per item equal the independent per-bit accounting made at fetch time
(`quality_bits`) in all four cases (difference 0). Code: `R/flag_analysis.R`
(sharing and runs, tested on synthetic data), `scripts/flag_findings.R`; tables
`plans/quality_flag_findings.csv` and `plans/quality_flag_by_camera.csv`.

"Share" of a cadence = stars with the flag / stars that have a row at that
cadence. A whole-cadence flag would be near 1 for every flagged cadence; a flag
tied to one star's pixels would not.

| | 2^29 (bit 29) | 2^30 (bit 30) | 2^11 (bit 11) | non-finite rows with `QUALITY == 0` |
|---|---|---|---|---|
| Rows / stars | 1,028,804 / 100 | 336,031 / 100 | 155,317 / 49 | 237,818 / 25 |
| Cadences (of 24,165) flagged on at least one star | 11,687 | 6,319 | 5,757 | 13,979 |
| Share among those cadences, 10th / 50th / 90th percentile (all stars pooled) | 0.52 / 0.99 / 1.00 | 0.12 / 0.39 / 1.00 | 0.26 / 0.26 / 0.26 | 0.07 / 0.17 / 0.25 |
| Flagged rows on cadences with share >= 0.9, all stars pooled | 89.7% | 56.7% | 0% | 0% |
| ... share >= 0.9 within the star's camera | 88.3% | 88.2% | 100% | 31.6% |
| ... share >= 0.99 within the star's camera and CCD | 92.9% | 100% | 100% | 19.8% |
| Fraction of a star's rows flagged, range over stars | 0.314 to 0.468 | 0.085 to 0.230 | 0 to 0.238 | 0 to 0.533 |
| ... largest spread among stars on the same camera and CCD | 0.122 | 0 (identical) | 0 (identical) | 0.527 |
| Contiguous runs per star (consecutive `cadenceno`): total, median per star | 556, 5 | 73,457, 820.5 | 127, 4 | 10,755, 635 |
| Run length, median / maximum (cadences = 200 s) | 2,514.5 (5.82 d) / 2,984 (6.91 d) | 1 / 1,680 (3.89 d) | 1,215 (2.81 d) / 2,100 (4.86 d) | 2 / 2,643 (6.12 d) |
| Fraction of rows flagged, orbit 205 / 206 / 207 / 208 | 43.6% / 43.6% / 39.1% / 44.1% | 25.4% / 3.6% / 11.4% / 14.9% | 9.9% / 5.3% / 5.1% / 5.4% | 14.3% / 9.5% / 8.4% / 7.1% |
| Runs where >= 50% of stars have the flag (consensus) | 5 runs, 10,555 cadences | 757 runs, 2,829 cadences | none | none |

What the numbers show, and what they do not:

- **2^29** is set on about 43% of rows. It is mostly a cadence-level flag: the
  median flagged cadence is flagged on 99% of the stars that have it, and 93%
  of flagged rows are on cadences flagged on at least 99% of the stars on the
  same camera and CCD. It is not purely so: the flagged fraction differs by up
  to 0.122 between stars on the same camera and CCD, and 10% of flagged rows sit
  on cadences flagged on fewer than 90% of stars. It comes in long runs
  (median 5.8 d, about 5 per star) in every orbit.
- **2^30** is a camera-and-CCD-level flag: every star on the same camera and CCD
  has exactly the same flagged fraction (spread 0 to the printed digits) and
  100% of flagged rows are on cadences flagged on all stars of that CCD. The
  fraction differs between camera and CCD (cameras 1 to 4 means about 0.22,
  0.12, 0.09 and 0.11), and it is mostly single isolated cadences (median run
  1 cadence) with a few long runs (longest 3.89 d); orbit 205 has 25.4% flagged,
  orbit 206 only 3.6%.
- **2^11** appears only on cameras 1 (23.8% of rows, identical on all four CCDs)
  and 2 (1.0%), and on no star of cameras 3 and 4; so pooled over all stars its
  share is 0.26, which is camera 1's share of the sample, and within a camera it
  is 100%. It comes in long runs (about 4 per star, median 2.8 d).
- **Non-finite rows that pass `QUALITY == 0`** are star-level, not
  cadence-level: no cadence has a share of 0.5 across all stars, and none
  reaches 0.99 even within a camera. They are concentrated on camera 1 (24 of
  its 26 stars; the other is one star on camera 4, CCD 3). Thirteen stars have
  more than half their rows non-finite; all 16 stars with zero kept rows are on
  camera 1 (non-finite fraction 0.49 to 0.53 on those, the rest of their rows
  carry a non-zero `QUALITY`). Cameras 2, 3 and 4 searched 74 of 74 stars;
  camera 1 searched 10 of 26.
- Not shown: what any bit means, why camera 1 loses so many rows, whether
  masking or keeping these rows would change a result. Owner decision 5 stands:
  the mask is `QUALITY == 0`. The camera pattern (n = 100, 26 to 29 stars per
  camera, 2 to 12 per camera and CCD) is a description of this sample, not a
  test of a hypothesis; the Kruskal-Wallis p-values in the CSV (1.3e-7 for 2^29,
  4.6e-18 for 2^30, 2.5e-21 for 2^11 across cameras) only say the spread is not
  small.

The sharing and run code was tested on synthetic data (10 stars, a flag on
three cadences on every star, one on a single star, one star missing a
cadence, a two-camera case). Seen to fail on purpose twice: dividing the share
by the largest star count instead of the stars present gave `0.9 - 1 == -0.1`
at the cadence star 10 lacks; pooling all stars instead of splitting by group
in the grouped sharing gave `0 - 1 == -1`. Both restored.

### 4. Duration pile-up at the 0.2 d grid edge

One `config.R` value changed, `bls_durations`: 0.03, 0.05, 0.08, 0.12, 0.2 d
became 0.03, 0.05, 0.08, 0.12, 0.2, 0.3, 0.4 d. 0.6 d could not be added:
astropy refuses it ("ValueError: The maximum transit duration must be shorter
than the minimum period", checked on synthetic data with a 0.6 d duration and
`minimum_period = 0.5`), and raising `bls_min_period` would be a second change.
Run label `duration_grid`; the baseline is `fixes_quality` (identical settings
otherwise, same 84 searched stars).

Before running, after the settings targets were refreshed: `tar_outdated()`
listed 15 targets (`searched`, `inj_*`, `calibration`, `threshold`, `stars`,
`signals`, `events`, `search_tables`, `integrity` and their files);
`fetched`, `stacked`, `cadences` and `manifest` were not outdated. The run was
one `tar_make()` call: 143 completed, 122 skipped, 2 min 12.5 s wall, no
download, no crash. Table: `plans/duration_comparison.csv`
(`scripts/compare_durations.R`).

| Quantity (84 searched stars) | 5-value grid, max 0.2 d | 7-value grid, max 0.4 d |
|---|---|---|
| Top signal's duration at the grid's own maximum | 41 (0.2 d) | 38 (0.4 d) |
| ... at 0.2 d | 41 | 6 |
| ... at 0.3 d / 0.4 d | n/a | 4 / 38 |
| ... above 0.2 d | 0 | 42 |
| Median top duration (d) | 0.12 | 0.2505 |
| Top period, same star in both runs: unchanged within 1% / changed by 1% or more | 57 / 27 (of 84) | (same pairs) |
| Real top SNR, median / maximum | 5.414 / 51.858 | 5.659 / 62.333 |
| Flipped best SNR, 50th / 90th / 95th / 99th percentile | 5.354 / 20.826 / 34.106 / 51.053 | 5.672 / 22.978 / 42.434 / 60.440 |
| Flipped best SNR, maximum | 76.750 | 76.750 |
| Real stars above the flipped 99th percentile | 1 of 84 | 1 of 84 |
| Real stars above the flipped maximum | 0 of 84 | 0 of 84 |
| Real stars above their own flipped twin | 41 of 84 | 38 of 84 |
| Injection recovery, depth 1e-3 / 3e-3 / 1e-2 (same 30 injections) | 3 / 9 / 10 of 10 | 3 / 9 / 10 of 10 |
| Controls: positive, found at 3.18 d | SNR 28.751, recovered | SNR 28.751, recovered |
| Controls: depth 0, best period / SNR | 20.657 d / 13.47, not found at 3.18 d | 20.602 d / 15.95, not found at 3.18 d |

What this shows: the pile-up follows the edge of the grid. With 0.2 d as the
maximum, 41 of 84 top signals sat at 0.2 d; with 0.4 d as the maximum, 38 sit at
0.4 d, 4 at 0.3 d, and only 6 remain at 0.2 d. So the preference for the longest
allowed box is not about 0.2 d specifically: for about half the stars a wider
box always scores higher, up to whatever the grid allows. Longer boxes also raise
the whole flipped-noise distribution (95th percentile 34.1 to 42.4, 99th 51.1 to
60.4) and the real maximum (51.9 to 62.3), so the real-against-flipped counts do
not move (1 above the 99th percentile, 0 above the maximum; 41 to 38 above their
own twin). The 0.08 d injections are found equally often. 27 of 84 stars change
their top period when the grid changes. No detection claim. What the wide boxes
are fitting (slow trends left in `DET_FLUX`, a single long dip, or something else)
is **INDETERMINATE**; this run did not look at the light curves.

**Owner decision B (2026-10-24): reverted.** `bls_durations` is back to the 1b
grid (0.03, 0.05, 0.08, 0.12, 0.2 d). The longer limit raised the noise threshold
(flipped 99th percentile 51 to 60) without improving injection recovery
(3 / 9 / 10 of 10 either way). `plans/duration_comparison.csv` stays as the record
of the experiment. The next lever is detrending slow drifts before the search;
that is not done here.

Run-log caveat: because the download and reduce steps were skipped, the
`duration_grid` rows `download`, `reduce` and `targets_seconds_sum` repeat the
per-star seconds stored in the manifest (and the `targets` metadata) from the
earlier fetch; they are not time spent in this run, which is `total_wall`
(132.5 s). The `injection` row counts 60 runs because the metadata still holds
the 30 records of an earlier injection design; this run re-ran 30. `bin`,
`bls_real` and `bls_flipped` are fresh (4.51 s and 4.33 s per star).

### 5. Final run after decisions A and B (`fixes_nopatch`)

Settings equal to `fixes_control` (grid max 0.2 d, ceiling 28 d), no crew patch,
per-star injection payload. Before the run, after the settings targets were
refreshed, `tar_outdated()` listed 16 targets (`searched`, `inj_*`, `calibration`,
`threshold`, `stars`, `signals`, `events`, `search_tables`, `integrity` and their
files); `fetched`, `stacked`, `cadences`, `manifest`, `sampled` and `target_list`
were not outdated, and the run downloaded nothing. One `tar_make()` call: 143
completed, 123 skipped, 1 min 57.7 s wall, no crash. Load average 16.6 at the
start and 15.2 at the end (other jobs on the machine), so timings are inflated
by an unknown amount: per-star BLS 4.22 s (real) and 3.91 s (flipped), against
4.24 s in `fixes_control` for the real search. Run-log caveats: the `download`,
`reduce` rows repeat the manifest's seconds from the earlier fetch (not time spent
in this run); the `injection` row counts 70 runs because `targets` metadata still
holds records of earlier injection designs; this run re-ran 30. `total_wall` is
117.7 s.

Compared with the 1b run-2 reference in `stage-1b-pipeline/data/` by
`identical()`:

| Table | Rows x columns | `identical()` |
|---|---|---|
| signals | 252 x 12 | TRUE |
| events | 3,269 x 6 | TRUE |
| threshold | 12 x 2 | TRUE |
| cadences | 1,026,355 x 5 | TRUE |
| quality_bits | 3,611 x 9 | TRUE |
| calibration, without `seconds` | 116 x 7 | TRUE |
| stars | 100 x 15 against 100 x 13 | FALSE on all columns only because of the new `camera`, `ccd`; TRUE on the 13 shared columns |
| manifest | 100 x 14 against 100 x 12 | new `camera`, `ccd`; of the 12 shared columns only `seconds`, `download_seconds` and `reduce_seconds` differ (timings of a later fetch) |

So signals, stars (shared columns), events and threshold are identical to the
reference, and calibration differs only in `seconds`.

## Stage 1c result (measured 2026-10-24, 1,000 stars, 8 crew workers)

One `config.R` change for the pipeline: `n_stars` 100 to 1,000 (plus
`prev_stage_n` 10 to 100, `inj_n_stars` 10 to 100 and a 0.999 quantile in
`threshold_probs`; the settings that decide the search are unchanged: grid max
0.2 d, ceiling 28 d, `QUALITY == 0`, no detrending). `superset_check` (first
100 equal stage 1b's sample) and `integrity` are green. No detection claim.
Timings and sizes: `plans/run_log.csv` (stage `1c`, run `n1000`), not retyped
here except where used.

**Run.** One `tar_make()` call, 2,338 targets completed, `ended pipeline
[21m 9.3s]` (wall 1,269.3 s). The tool call that launched it hit its 600 s
limit and was moved to the background; the process was not restarted, so this
is one uninterrupted call and total wall = that call. Load average (1 min) at
the start 9.7, during the run 11 to 16, at the end 12.0; other jobs were
running, so timings are inflated by an unknown amount. Disk free: 14 GiB
before, 13 GiB after the run (`_targets/` 963 MB, `data/` 428 MB), 18 GiB after
the storage measurements and tests (other processes also write to the disk).
FITS files: none left in the worktree or in `/tmp`/`/var/folders` after the run
(deleted after reduce, as at n = 100).

| Manifest status | Count |
|---|---|
| ok | 1,000 |
| download_failed | 0 |
| parse_failed | 0 |

So no retry call was needed. Stars searched 821, zero kept rows
(`no_good_rows`) 179. Rows read / kept 24,163,536 / 9,908,365 (41.0%).
Crew: 8 worker logs, all ending in "finished normally"; no "crashed" line in the
`tar_make()` output. **Crew crashes: 0** (the 1b payload fix holds at 300
injection branches; 1b had 0 in 3 of 3 runs).

### Per camera (`plans/camera_summary_1c.csv`)

"Non-finite" = rows with `QUALITY == 0` but a non-finite time, flux or error,
as a fraction of all file rows of the camera's stars.

| Camera | Sampled | Searched | Zero-row | Rows | Flagged `QUALITY != 0` | Non-finite | Kept |
|---|---|---|---|---|---|---|---|
| 1 | 277 | 108 | 169 | 6,692,874 | 0.489 | 0.375 | 0.137 |
| 2 | 238 | 234 | 4 | 5,751,270 | 0.475 | 0.0100 | 0.515 |
| 3 | 211 | 208 | 3 | 5,098,182 | 0.468 | 0.0077 | 0.524 |
| 4 | 274 | 271 | 3 | 6,621,210 | 0.485 | 0.0076 | 0.508 |

Camera 1 holds 169 of the 179 zero-row stars and 37.5% non-finite rows (1b:
all 16 zero-row stars were on camera 1). Why is not shown.

### Noise threshold (821 flipped light curves; `threshold` target)

| Flipped best SNR | Value |
|---|---|
| 50th / 90th / 95th percentile | 5.67 / 24.31 / 38.95 |
| 99th / 99.9th percentile | 101.67 / 228.17 |
| Maximum | 235.57 |
| Real stars' top SNR, median / maximum | 5.56 / 274.95 |
| Real stars above flipped q99 (101.67) | 6 of 821 |
| Real stars above flipped q99.9 (228.17) | 2 of 821 |
| Real stars above flipped max (235.57) | 2 of 821 |
| Real stars above their own flipped twin | 383 of 821 |

The 99.9th percentile of 821 values is an interpolation between the top two
values (0.999 x 820 = 819.18th order statistic), so it is a single-tail estimate,
not a measured 1-in-1,000 rate. The flipped distribution is much longer-tailed
than at n = 84 (q99 51 to 102, max 77 to 236): the tail grows with the sample,
which a threshold from 100 curves understated. Medians of real and flipped
are about equal (5.56, 5.67). The 2 real stars above the flipped maximum are
the only candidates that exceed every noise value; whether they are transits
is **not tested** here and no claim is made.

Per camera (`plans/threshold_camera_1c.csv`), counted against the GLOBAL
thresholds; each camera's own quantiles are in the CSV:

| Camera | Flipped n | Flipped q99 (own) | Flipped max (own) | Real above global q99 / q99.9 / max |
|---|---|---|---|---|
| 1 | 108 | 121.6 | 235.6 | 2 / 1 / 1 |
| 2 | 234 | 66.9 | 209.1 | 2 / 1 / 1 |
| 3 | 208 | 64.5 | 79.8 | 0 / 0 / 0 |
| 4 | 271 | 104.6 | 226.5 | 2 / 0 / 0 |

Camera 3's noise tail is much shorter (max 80 against 209 to 236 elsewhere).
With 108 to 271 stars per camera, a per-camera q99.9 is the sample maximum
region and is not a placed threshold; per-camera thresholds are therefore not
recommended from this sample. Why camera 3 differs is **INDETERMINATE**.

Other 1c counts (same search settings as 1b): top duration at the 0.2 d grid
edge 392 of 821 (48%; 1b 41 of 84); top period within 5% of the 28 d ceiling 24
of 821.

### Injection recovery (100 random searched stars x 3 depths, one random period in 1 to 10 d each; recovered = period within 1%)

| Depth | Recovered |
|---|---|
| 1e-3 | 24 of 100 |
| 3e-3 | 70 of 100 |
| 1e-2 | 85 of 100 |

By TESS magnitude tercile of all 821 searched stars (breaks 5.32, 12.13, 13.06,
15.00 mag; the 300 injections fall 126 / 90 / 84 in the three bins, 42 / 30 / 28
per depth):

| Depth | Brightest tercile | Middle | Faintest |
|---|---|---|---|
| 1e-3 | 18 of 42 | 4 of 30 | 2 of 28 |
| 3e-3 | 34 of 42 | 21 of 30 | 15 of 28 |
| 1e-2 | 33 of 42 | 27 of 30 | 25 of 28 |

Controls (star 93168905, depth 5.73e-4): positive found at 3.18 d, SNR 19.7,
recovered; depth 0 best 18.3 d, SNR 10.6, not found at 3.18 d. Recovery at 1e-2
fell from 10 of 10 (1b) to 85 of 100, and the bright tercile loses 9 of 42 at
that depth. Why is **INDETERMINATE** (not examined; candidates not tested:
stellar variability on bright stars, periods near 1 d with the 0.08 d box,
the 1% tolerance).

### Storage (plan step 7a to 7c; `plans/storage_1c.csv`, files in gitignored `data/storage/`)

Settings: one row-group size, 98,304 rows (48 x DuckDB's 2,048-row vector; DuckDB
cuts row groups in whole vectors, so a request of 100,000 or of 250 rows is not
honoured exactly: seen in the tests), zstd compression, rows sorted by `tic_id`,
`time`. Binning: bin_cadences averages flux in bins from each star's first
cadence (10 or 30 min), output `tic_id, time, flux, flux_err, n_points`
(`quality`, constant 0, dropped); raw flux, not normalised.

| File | Rows | Bytes | Row groups |
|---|---|---|---|
| cadences, full cadence, pipeline's own file (nanoparquet, snappy) | 9,908,365 | 128,314,376 | 1 |
| cadences, full cadence, zstd | 9,908,365 | 101,775,233 | 101 |
| cadences, full cadence, snappy (DuckDB) | 9,908,365 | 128,246,735 | 101 |
| cadences, 10-min bins, zstd | 3,463,467 | 37,890,702 | 36 |
| cadences, 30-min bins, zstd | 1,171,599 | 13,564,012 | 12 |
| cadences, full, zstd, shuffled (falsification copy) | 9,908,365 | 132,401,405 | 101 |
| stars / signals / events / manifest / calibration / threshold (pipeline, snappy) | 1,000 / 2,463 / 28,392 / 1,000 / 1,123 / 14 | 67,149 / 183,147 / 549,502 / 45,441 / 33,560 / 777 | 1 each |

The pipeline's own `cadences.parquet` is ONE row group, so a reader cannot skip
anything in it: it must be rewritten with row groups before hosting. Sorting by
star also compresses better (shuffled zstd 132.4 MB against 101.8 MB sorted).
Bins took 4.7 s (10 min) and 4.3 s (30 min) for all stars. These are all
stars, not drill-down only; only 2 to 6 of 821 stars exceed the noise
thresholds above, so the drill-down table would be far smaller, but the
threshold is itself uncertain.

Query timings with DuckDB from R on the local files (median of 5; new in-memory
connection each run, OS file cache warm; no network):

| Query | Median s (min to max) |
|---|---|
| read all `stars` (1,000 rows) | 0.001 (0.001 to 0.003) |
| one star's cadences, full (11,882 rows), sorted file | 0.006 (0.005 to 0.007) |
| one star, 10-min file (4,155 rows) | 0.004 (0.004 to 0.004) |
| one star, 30-min file (1,399 rows) | 0.004 (0.003 to 0.004) |
| one star, full, SHUFFLED file | 0.041 (0.039 to 0.102) |
| full scan aggregate (count, mean, sd of flux), full | 0.024 (0.022 to 0.031) |
| full scan aggregate, 10-min | 0.009 (0.009 to 0.012) |

Row-group pruning, from parquet min/max statistics of `tic_id` (a group is
skipped when the star's id is outside [min, max]; bytes = compressed size of all
columns of the groups that remain), star 177240289, the median-position star:

| File | Row groups touched / total | Bytes touched | File bytes |
|---|---|---|---|
| full, sorted | 1 / 101 | 1,005,924 | 101,711,099 (row groups) |
| 10-min, sorted | 1 / 36 | 1,076,622 | 37,851,709 |
| 30-min, sorted | 1 / 12 | 1,133,163 | 13,506,605 |
| full, SHUFFLED (falsification) | 101 / 101 | 131,828,896 | 131,828,896 |

Over 20 random stars the sorted full file touches 1.25 row groups on average
(max 2); 10-min 1.15 (max 2); 30-min 1.0; the shuffled copy touches 101 of 101
for every one of the 20. So the sorted file lets a reader skip 99% of row
groups for one star and the unsorted copy lets it skip none; the one-star query
is also 7 times slower on the shuffled copy (0.041 s against 0.006 s).
DuckDB's `EXPLAIN ANALYZE` (`data/storage/explain_analyze.txt`) reports rows and
time but not row groups skipped, so the row-group counts come from the
metadata, and the timings confirm them. One row group at this size is about 1
MB, whatever the binning: for the 30-min file a smaller row group would cut the
bytes per star (not tried; one size by instruction).

### Browser proxy (step 7d): LOCAL PROXY, not the HF or browser measurement

`scripts/range_server.py` (Python standard library, 127.0.0.1 only) serves
`data/` with HTTP Range support and logs each request;
`scripts/storage_proxy_1c.R` queries it with DuckDB's httpfs extension
(already installed locally; nothing downloaded). No network latency, no CORS,
and DuckDB in R, not duckdb-wasm, so this counts requests and bytes only.

| Query (one star, 177240289, unless stated) | HTTP requests (with Range) | Bytes sent | File size |
|---|---|---|---|
| read all `stars` | 3 (2) | 67,145 | 67,149 |
| full cadences, sorted | 7 (6) | 1,136,996 | 101,775,233 |
| full cadences, SHUFFLED | 567 (566) | 132,153,440 | 132,401,405 |
| 10-min, sorted | 7 (6) | 1,142,158 | 37,890,702 |
| 30-min, sorted | 8 (7) | 1,149,691 | 13,564,012 |

So one star from the sorted full file costs 7 requests and 1.1 MB (1.1% of the
file), about the 1.0 MB of the one row group plus the footer; the shuffled copy
costs 567 requests and the whole file. The HF pass criteria (stars under 5 s,
one star under 2 s in the browser) are **INDETERMINATE**: they need network
latency and duckdb-wasm, neither measured. With 7 requests, a latency of 0.28 s
per round trip would be the limit for the 2 s criterion if requests were
sequential (7 x 0.28 = 1.96 s); that arithmetic is not a measurement.

### Projection (estimate, from the measured per-star numbers; not a measurement)

Inputs (`run_log.csv`, 1,000 stars): download + reduce + bin + real BLS +
flipped BLS = (876.678 + 866.848 + 5.857 + 3,147.593 + 3,074.354) / 1,000 =
7.971 CPU s per sampled star (821 of 1,000 searched); injection adds 1.306 s per
sampled star but is a fixed 300-run design, not per star; wall 1,269.3 s =
1.269 s per star at 8 workers (sum of target seconds / wall = 7.37, i.e. 8
workers kept 7.4 busy). Per star: 1,460,160 bytes downloaded; hosted bytes
101,775 (full), 37,891 (10 min), 13,564 (30 min).

| | Full sector 628,730 stars | ~39,000 slice (1d) |
|---|---|---|
| CPU hours (7.971 s x N / 3600) | 1,392 | 86.4 |
| At 8 workers (CPU h / 8) | 174 h = 7.3 days | 10.8 h |
| By measured wall per star (1.2693 s x N) | 221.7 h = 9.2 days | 13.8 h |
| Download (1,460,160 B x N) | 918 GB | 56.9 GB |
| Hosted cadences, all stars, full | 64.0 GB | 3.97 GB |
| ... 10-min bins | 23.8 GB | 1.48 GB |
| ... 30-min bins | 8.53 GB | 0.53 GB |
| Small tables (stars, signals, events, manifest) | 531 MB | 33.0 MB |

Caveats: timings were taken at load 10 to 16 from other jobs, so they may be
inflated; the 82% searched share is for this sample; the sector's 628,730 is
from the plan; hosted sizes scale linearly with stars (the unit is bytes per
sampled star) and ignore drill-down selection; download time is not projected
(0.88 s per file here, but MAST rate limits at scale are not known). The step-1 plan expected 1d at ~57 GB: confirmed (56.9 GB).

Tests: 206 pass, 0 fail, 0 skipped, 0 warnings. Seen to fail on purpose:
`quantile_label` rounding to whole percent (0.999 labelled "q100") gave 2
failures in `test-calibrate.R`; `row_groups_touched` counting every row group as
touched gave 2 failures in `test-storage.R`; the shuffled-copy test is itself
the pruning falsification (the same query must touch more than 10 of 20 row
groups on shuffled rows, and 1 on sorted rows). Restored.

### Hugging Face upload (step 6; status: uploaded 2026-10-27, read-back PASS; browser criteria INDETERMINATE)

The dataset is live at
https://huggingface.co/datasets/JohnGavin/tess-qlp-s0098-prototype (commit
`ff3b19281c72ca7ad18bf0dc7adcded3111f3d8a`). `scripts/verify_hf.R` was run
twice against it: STATUS PASS for all 11 files both times. The dry-run notes
below describe the state before the upload.

Read timings from R through DuckDB `hf://` (R/duckdb, not a browser; the browser
criteria of owner decision 4 are still **INDETERMINATE**). Two runs, rows in
`plans/run_log.csv` (stage `1c-hf`, runs `verify-20261027T191609` and
`verify-20261027T191719`):

| Read | Run 1 (s) | Run 2 (s) | Target |
|---|---|---|---|
| `stars`, full (1,000 rows) | 2.387 | 1.452 | under 5 s: met |
| one star, full resolution (13,114 rows) | 3.391 | 3.577 | under 2 s: **above** in R |
| one star, 10-minute (4,467 rows) | 3.562 | 3.457 | under 2 s: **above** in R |

The one-star reads are above the 2 s target in R. The cause is measured in
"Read-time diagnosis" below.

- `scripts/stage_hf.R` (code in `R/hf_stage.R`) builds the gitignored
  `data/hf_stage/` from the pipeline's parquet: the 7 small tables, `cadences`
  (full resolution) and `cadences_10min`, both rewritten with the existing
  `write_parquet_ordered()` (sorted by `tic_id`, `time`; zstd; 98,304-row
  groups, from `CONFIG$hf_row_group`), a generated dataset card `README.md` and
  `MANIFEST.csv` (file, bytes, rows, row groups, sha256, per-column sums). Not
  staged: `quality_cadences` and the 30-minute file. Every character column of
  every table is checked for a local path, user name or email; a column that
  holds one is dropped and named in the card (none was, for stage 1c). A second
  scan reads the decoded values of every staged parquet and aborts on a hit,
  because compressed bytes cannot be grepped. Sizes and the staging time are in
  `plans/run_log.csv` (stage `1c-hf`, run `stage`).
- `scripts/upload_hf.sh <dir>` is a dry run unless `APPLY=1`. It checks the
  files against `MANIFEST.csv`, refuses files holding a forbidden string, runs
  `hf auth whoami` every time (also when `HF_TOKEN` is set), then uploads the
  directory in one commit. Exit codes: 0 done or dry run, 1 failure, 2 usage,
  3 INDETERMINATE (no `hf` CLI or credentials absent/invalid). Real run on the
  staged directory with the current token: exit 3.
- `scripts/verify_hf.R` (run after a real upload) reads each hosted parquet
  back through DuckDB `hf://`, compares rows, row groups and per-column sums
  with `MANIFEST.csv`, compares the README and manifest text, times a full
  `stars` read and a one-star read of both cadence files, and appends those
  timings to the run log (stage `1c-hf`). Exit 0 PASS, 1 FAIL, 3 INDETERMINATE
  (unreachable). Its comparison logic is tested offline against a local
  directory; the `hf://` path was exercised on 2026-10-27 (PASS, above). Run
  it from any directory: it finds the project root from its own location, and
  a missing `MANIFEST.csv` exits 3, not 1.
- Tests (`test-hf-stage.R`, `test-hf-verify.R`, `test-hf-upload.R`; the upload
  tests put a fake `hf` on `PATH` that only records calls). Each guard was
  broken on purpose, its test file run, and the file restored:

  | Break | Result |
  |---|---|
  | sha256 comparison always true | `test-hf-upload.R`: 4 failures (tampered file uploaded, exit 0) |
  | forbidden-string scan disabled | 9 failures (README and parquet with a planted string uploaded) |
  | `whoami` skipped when `HF_TOKEN` is set | 4 failures |
  | dry run only when `APPLY=0` (so the default uploads) | 6 failures |
  | invalid credentials exit 1 instead of 3 | 2 failures |
  | `drop_private_columns()` drops nothing | 2 failures, and the decoded scan aborted staging (second defence) |
  | decoded parquet scan returns no hit | 2 failures |
  | row-count comparison disabled | 4 failures |
  | every read error treated as FAIL (never INDETERMINATE) | 7 failures |
  | column-sum tolerance 1e12 | 4 failures |

  One attempted break was inert (tolerance changed only in the inner
  function's default, which `verify_hosted()` overrides) and gave no failure;
  it was redone on `verify_hosted()` and went red. A first draft of the
  read-back also called a missing hosted README a FAIL (`read_text()` returns
  zero rows, not an error); the tests caught it and it is now INDETERMINATE.
- Next: run `browser/read_timing.html` in a browser (below), against the two
  criteria. The R-side cause of the 3.5 s is in "Read-time diagnosis".
- Not decided: the dataset license. The card says the sources are public
  NASA/MAST data and asks readers to follow the MAST citation request (QLP DOI
  confirmed on the MAST page); it does not choose a license.

### Read-time diagnosis (measured 2026-10-27, R/DuckDB 1.4.4 `httpfs`, one machine and network; not a browser)

Question: why does one star take about 3.5 s from `hf://` when the bytes read are
about 1 MB? Hypotheses: (A) bytes transferred, (B) the number of requests times
the time one request takes, (C) a one-off cost (connection, redirect, metadata).
`scripts/diagnose_hf_read.R` (pure parsing and arithmetic in `R/hf_diagnose.R`,
tested offline in `test-hf-diagnose.R`) switches on DuckDB's own request log
(`CALL enable_logging('HTTP')`, read back with `duckdb_logs_parsed('HTTP')`),
runs the same query for star 201374538 on a fresh connection, and records every
request with its start time, duration, byte range and size. Each cell is the
median of 3 runs; per-cell medians are in `plans/hf_read_diagnosis.csv`, the
curl hop probes in `plans/hf_read_hops.csv`, run-log rows in
`plans/run_log.csv` (stage `1c-hf`, run `diagnose-20261027T211853`, steps
`diag:<form>:<file>:<setting>:<query>`; `seconds_sum` is the median wall time,
`bytes_in` the body bytes).

**Cold one-star query** (first query on a new connection, default settings).
Every cell made 7 requests: 1 HEAD, 1 footer read (ranged GET ending at the last
byte; 131,072 bytes, the parquet footer) and 5 data reads. The requests were
strictly one after another in every run, and the time outside the requests
(planning, decoding) was at most 0.004 s.

| URL form | File | Wall (s) | HEAD (s) | Footer (s) | 5 data reads (s) | Body bytes |
|---|---|---|---|---|---|---|
| `hf://datasets/...` | full | 3.595 | 0.348 | 0.605 | 2.563 | 1,131,894 |
| `https://huggingface.co/.../resolve/main/...` | full | 3.522 | 0.352 | 0.532 | 2.495 | 1,131,894 |
| final CDN URL (signed, resolved by curl just before) | full | 1.957 | 0.208 | 0.308 | 1.448 | 1,131,894 |
| `hf://` | 10-min | 3.621 | 0.340 | 0.518 | 2.788 | 1,140,026 |
| `https://` resolve | 10-min | 3.404 | 0.305 | 0.524 | 2.543 | 1,140,026 |
| CDN URL | 10-min | 2.025 | 0.192 | 0.309 | 1.492 | 1,140,026 |

**Same connection, later queries** (default settings; seconds):

| Query on the open connection | Requests | Body bytes | `hf://` full / 10-min | `https://` full / 10-min | CDN full / 10-min |
|---|---|---|---|---|---|
| same star again | 1 (HEAD only) | 0 | 0.391 / 0.321 | 0.395 / 0.408 | 0.208 / 0.203 |
| next star in the file | 1 (HEAD only) | 0 | 0.356 / 0.393 | 0.371 / 0.338 | 0.207 / 0.200 |
| a star far down the file | 6 (HEAD + 5 data) | 1,018,443 / 1,083,416 | 2.927 / 2.935 | 2.929 / 2.922 | 1.735 / 1.698 |

So DuckDB keeps the footer and the bytes it has read (its external file cache is
on by default) but sends a HEAD for every query. The next star is likely in the
same row group (98,304 rows is about 8 stars), which would explain 0 body bytes;
that was not checked. A star in another row group costs 5 data reads again.

**Cache settings** (`SET enable_http_metadata_cache = true`; then also
`enable_object_cache = true`; both read back with `current_setting()`):

| Setting | Cold (s, full / 10-min, `hf://`) | Same star again | Far star |
|---|---|---|---|
| default | 3.595 / 3.621 | 1 request, 0.39 / 0.32 s | 6 requests, 2.93 / 2.94 s |
| metadata cache | 3.522 / 3.440 | 0 requests, 0.006 / 0.005 s | 5 requests (no HEAD), 2.59 / 2.59 s |
| metadata + object cache (`https://` only) | 3.503 / 3.309 | 0 requests, 0.006 / 0.004 s | 5 requests, 2.63 / 2.51 s |

The metadata cache removes the HEAD on later queries and does nothing for the
cold query. `enable_object_cache` added no further change in these runs; whether
it has any effect in this DuckDB version is **INDETERMINATE**.

**Request time against request size** (18 GET requests per cell, cold queries,
pooled; `duration ~ bytes` fit): the fixed cost per request is about 0.50 s
(0.50 to 0.64) through `hf://` and `https://`, about 0.27 to 0.29 s through the CDN URL; the cost
per MB is 0.03 to 0.14 s (the one negative slope, `hf://` 10-min at -0.12, shows
the fit is noisy). In one run the 152-byte read took 0.475 s and the 688,129-byte
read 0.617 s. The 1.1 MB the query reads therefore adds roughly 0.03 to 0.16 s
to a 3.5 s query.

**The redirect hop** (curl, Range 0-99, one hop not followed, median of 3).
Every request to a resolve URL first gets HTTP 302 from huggingface.co (the
`cache-control: no-store` response), then DuckDB follows it to the CDN:

| Probe | Connect + TLS (s) | First byte (s) | Total (s) |
|---|---|---|---|
| resolve URL, 302, new connection | 0.014 | 0.111 | 0.111 |
| resolve URL, 302, second request on the connection | 0 | 0.099 | 0.099 |
| CDN URL, 206, new connection | 0.037 | 0.206 | 0.366 |
| CDN URL, 206, second request on the connection | 0 | 0.101 | 0.243 |

**Which hypothesis the numbers support: (B), request count times per-request
latency, with a second cost from the redirect on every request. Not (A) and not
(C).**

- Bytes (A): the full and 10-minute files touch the same ~1.1 MB and take the same
  time (3.52 to 3.60 s against 3.40 to 3.62 s); a 152-byte and a 688,129-byte read both
  take about 0.5 s; bytes explain at most about 5% of the time.
- One-off cost (C): a second query on the open connection pays only the HEAD
  (0.2 to 0.4 s), but a star in another row group pays about 2.9 s again, so most
  of the cost recurs per query and is not set-up.
- Request count (B): 7 requests, sequential, each 0.3 to 0.7 s, sum to the wall
  time (outside the requests: at most 0.004 s). Five of the seven are data reads;
  the file has 5 columns and a row group read fetches each column chunk in its own
  request (consistent with the counts; which request is which column was not
  checked).
- Redirect: the CDN URL saves about 0.23 s per request (3.595 to 1.957 s over 7
  requests, 1.64 s). curl's 302 round trip is 0.10 to 0.11 s, so about half of
  the 0.23 s is the 302 itself; a plausible rest is a new connection to the CDN
  host per request (curl: new 0.366 s against reused 0.243 s), but that was not
  tested in DuckDB, so it is **INDETERMINATE**.
- Even without the redirect, the cold query is 1.96 s (full) and 2.03 s (10-min)
  against the 2 s target: no margin. A signed CDN URL expires (the `Expires` field
  was about an hour ahead) and must be resolved per session, so it is not a
  drop-in fix.
- Not tested, suggestions only: selecting fewer columns should cut the data
  requests (fewer columns, fewer requests); putting one star's rows in fewer,
  larger column chunks, or a per-star file, would cut them too.

Not measured (**INDETERMINATE**): the browser (duckdb-wasm may issue its requests
differently), other networks or times of day (one machine, one evening), the
split of the 0.5 s inside one request between DNS, TLS and the server, and the
cause of the 0.14 s CDN body delay for 100 bytes seen in curl.

### Browser read timing (step 7e; page runs in Chrome; timings not yet recorded)

`browser/read_timing.html` is one self-contained page (no build step).
`scripts/serve_browser.sh [port]` serves `browser/` on `127.0.0.1` (default
8765) and prints `http://127.0.0.1:8765/read_timing.html`; `?tic=<TIC id>`
changes the star (default 201374538).

Status: the page now runs in Chrome (duckdb-wasm is imported from jsDelivr's
`/+esm` build, because the `dist` `.mjs` imports `apache-arrow` by bare name,
which a browser cannot resolve). The numbers are recorded by the next run
(`?save=1`, below); none are quoted here yet, so the browser criteria stay
**INDETERMINATE** until then.

Recording a run (no hand transcription):

1. `scripts/serve_browser.sh` starts `scripts/serve_browser.py` (Python
   standard library, `127.0.0.1` only). Its only write is `POST /results`: JSON,
   at most 1 MB, same origin, written to `browser/results/<UTC>-<random>.json`
   (gitignored). It refuses a body holding `X-Amz`, `Signature` or `Expires=`, a
   URL with a query string, or a `?` in a url-named field.
2. Open `http://127.0.0.1:8765/read_timing.html?save=1`. When the run ends the page
   shows `saved: <filename>` or the error.
3. `Rscript --vanilla scripts/record_browser_timing.R browser/results/<file>.json`
   validates schema 1 (`R/browser_timing.R`), appends one row per step to
   `plans/run_log.csv` (stage `1c-hf`, run `browser-<started_utc>`, step
   `browser:<id>`) and one row per request to `plans/browser_read_timing.csv`
   (step, method, host class, file name, range start and end, status, bytes, ms),
   and prints PASS / FAIL / INDETERMINATE. Run-log columns: `seconds_sum` = the
   step's time (blank if it errored), `n_stars` = rows for the stars steps and 1
   for the one-star steps, `bytes_in` = body bytes received, `bytes_out` blank.
4. URLs: the redirect from `huggingface.co` goes to a signed CDN address (the
   signature and expiry are in its query string). The page keeps only scheme,
   host and path everywhere (table, JSON, console, saved file) and labels each
   request with a host class (`resolve` = huggingface.co, `cdn` = the redirect
   target, `jsdelivr`, `local`). The server, the recorder and a test each refuse
   a signed URL independently.

- duckdb-wasm `@duckdb/duckdb-wasm@1.29.0`, pinned in one constant, loaded from
  `cdn.jsdelivr.net`. Checked with `curl -I`: `dist/duckdb-browser.mjs`,
  `duckdb-eh.wasm` (35,659,694 bytes) and `duckdb-browser-eh.worker.js` all return
  200 and carry `access-control-allow-origin: *` and `timing-allow-origin: *`.
  The module is large, so "instantiate" depends on the browser's cache.
- Steps timed with `performance.now()`: instantiate, register the three files,
  `stars` full read (cold, warm), one star on `cadences.parquet` and on
  `cadences_10min.parquet` (each cold, warm). The query time includes turning
  the result into JavaScript values. A criterion is judged only on the cold
  steps: PASS under 5000 ms (stars) and 2000 ms (each one-star read), FAIL
  otherwise, INDETERMINATE when a step errored or fewer than three were judged.
- Requests and bytes per step are counted by a recorder prepended to the
  duckdb-wasm worker (it wraps `XMLHttpRequest` and `fetch` and reports over a
  `BroadcastChannel`), because the worker's requests are not in the page's
  `performance.getEntriesByType('resource')` list. The page also reads that list
  and shows a zero-size cross-origin entry as withheld (n/a), not as 0; neither
  the resolve URL nor the CDN sends `Timing-Allow-Origin`, so it would be 0.
  A request that follows the redirect is one recorder event.
- Output: a table, JSON in `<pre id="results">`, `window.__readTiming`,
  `document.body.dataset.state = "done"`, and one console line prefixed
  `READ_TIMING_JSON `. Tested offline: the script parses (`node --check`), the
  recorder is exercised against fake `XMLHttpRequest`/`fetch`
  (`scripts/check_read_timing_hook.mjs`), and the page's pinned values are
  checked (`test-hf-diagnose.R`). Whether duckdb-wasm 1.29.0 behaves as
  assumed in a real browser (including whether the recorder sees its requests)
  is **INDETERMINATE** until the page is run.

CORS and range support, `curl` with `Origin: http://localhost:8765` and
`Range: bytes=0-99` on `cadences.parquet`, no cookies or credentials:

| URL | Status | Headers seen |
|---|---|---|
| resolve URL, GET | 302 | `access-control-allow-origin: http://localhost:8765` (echoes the origin), `vary: Origin, Accept`, `access-control-expose-headers: ...Accept-Ranges,Content-Range...`, `accept-ranges: bytes`, `cache-control: no-store`, `location: <CDN URL>` |
| resolve URL, OPTIONS preflight | 200 | `access-control-allow-origin: http://localhost:8765`, `access-control-allow-headers: range`, `access-control-allow-methods: GET`, `access-control-max-age: 86400` |
| CDN URL, GET | 206 | `access-control-allow-origin: *`, `access-control-expose-headers: *`, `access-control-allow-headers: Content-Range, Content-Type, Content-Disposition, ETag`, `accept-ranges: bytes`, `content-range: bytes 0-99/101775233`, `content-length: 100` |
| CDN URL, OPTIONS preflight | 200 | `access-control-allow-origin: *`, `access-control-allow-headers: *`, `access-control-allow-methods: *` |
| CDN URL, HEAD | 200 | `access-control-allow-origin: *`, `accept-ranges: bytes`, `content-length: 101775233` |

So both hops allow cross-origin reads and the CDN answers byte ranges with 206.
The resolve URL answers a Range request with a redirect, not data: range support
is at the CDN. A browser fetch follows that redirect; whether duckdb-wasm's own
requests do is part of what the page tests. Neither answer carries
`Timing-Allow-Origin`. Resolves are rate limited (`ratelimit-policy: "fixed
window";"resolvers";q=3000;w=300`, 3,000 per 5 minutes, unauthenticated), and
each query sends one resolve per request (7 for a cold star).

### One-star read layout (measured 2026-10-29, LOCAL server; HF times are estimates)

Problem: one star cold in the browser took 3.0 to 3.7 s because duckdb-wasm makes
8 sequential range requests (a 1-byte probe, 3 footer reads, 4 data reads that grow
16 KB, 64 KB, 256 KB, 1 MB), each about 0.41 s through the HF resolve URL (median of
57 measured requests in `plans/browser_read_timing.csv`, 10th to 90th percentile
0.35 to 0.51 s). Bytes hardly matter, the request count does.

Three layouts were built and read in Chrome with duckdb-wasm 1.29.0 from
`scripts/serve_browser.py` (now serves `/data/` with byte ranges, HEAD and a
request log; the page is opened with `?data=local`). Star 201374538, 13,114 rows.
Request counts and bytes are measured (browser recorder and the server's own log
agree); a local server has no network latency, so no local time is a result.

| Layout | Requests for the star | Bytes | Estimated HF cold time |
|---|---|---|---|
| Today: `cadences.parquet` (step 5; same 8 requests as on HF) | 8 | 1,453,827 | 3.3 s (the model reproduces the measured 3.3 to 3.6 s) |
| A. footer read at page load, then the star (`cadences_a.parquet`) | footer 4 (61,187 B) at load, then 4 | 1,392,640 | 1.6 s (p90 2.0 s) after load; 3.3 s if the footer is not prefetched |
| **B. one Range request into `cadences_by_star.bin`** | **1** | **105,939** | **0.4 to 0.5 s** (up to about 0.9 s if the browser sends a CORS preflight) |
| B, a second star | 1 | 106,619 | same |
| C. one parquet file per star | 5 | 113,575 | 2.0 s (p90 2.5 s) |

Estimate basis: requests x 0.41 s (median measured HF request); for B the
requests beyond the range fetch cost local decoding only (31 ms measured
locally), and 0.457 s is the median of the measured requests of 200 KB or more.
The preflight bound adds one more request at 0.4 s; the HF resolve URL answers
OPTIONS with `access-control-max-age: 86400` (table above), so it is paid once per
day per browser at most. These are estimates: the HF time of B was not measured
because nothing was uploaded.

Findings:

- A removes 4 of 8 requests, not 7: duckdb-wasm does reuse what the footer read
  fetched (the 1-byte probe and the three tail reads, 61,187 B, are not repeated)
  but the four doubling data reads (16 KB, 64 KB, 256 KB, 1 MB) remain. About 1.6 s, with no margin under 2 s
  at the 90th percentile. It also reads 1.4 MB for a 106 KB star.
- C costs 5 requests (probe, tail, then 16 KB, 64 KB and the rest) and for ~39k stars
  means ~39k files in one repo; HF's file-count limits were not checked here.
- B needs no duckdb-wasm cooperation: the page does one `fetch()` with
  `Range: bytes=<cad_offset>-<cad_offset + cad_bytes - 1>`, checks status 206 and
  the length, `registerFileBuffer`s the bytes and queries them locally (works in
  duckdb-wasm 1.29.0, 13,114 rows read, row count checked against `cad_rows`).
  The offset and length come from the stars table, which the page already loads;
  they are DOUBLE columns, exact below 2^53 bytes.
- Not done and not needed for B: the 10-minute cadences have no per-star file;
  the page still reads them the old way.

Layout and cost of B (`R/star_blob.R`, `scripts/stage_hf.R`): each star is a
parquet file of `time, flux, flux_err` (one row group, zstd level 19; the
nanoparquet default wrote the bytes uncompressed: 190,885 B against 97,657 B at
level 19 for an 11,882-row star), laid end to end in `tic_id` order. 821 stars,
81.0 MB (the first attempt without compression was 159.2 MB; run
`byte-range-1`, kept in the run log), against 101.8 MB for `cadences.parquet`
with five columns. Staging builds it in 36 s and reads every star back and
compares it value for value with the source (`verify_star_blob`, also
`scripts/verify_star_blob.R`: exit 0 pass, 1 fail, 2 usage, 3 indeterminate). At
~39k stars it would be about 4 GB; stars are processed 250 at a time, so memory
does not grow with the star count.

Checks that can fail: the round-trip test covers the first and last star and
sizes from 1 to 2,065 rows; the verifier is tested against a moved offset, a
short length, a wrong count, a missing star and a flipped byte (each FAIL, with
a PASS control). Falsified: adding one stray byte to every offset in the
builder turned 8 tests red; making the server ignore `Range` turned 3 server
tests red; both restored.

Staging command (local files only, nothing uploaded):

    Rscript --vanilla scripts/stage_hf.R <input data dir> data/hf_stage <run label>
    Rscript --vanilla scripts/verify_star_blob.R data/hf_stage <input data dir>/cadences.parquet

Files that WOULD be uploaded (`data/hf_stage/`, run `byte-range-2`): the existing
ones with `stars.parquet` regenerated (three new columns, 64,765 B) and the new
`cadences_by_star.bin` (81.0 MB); `README.md` and `MANIFEST.csv` change. The
upload is `scripts/upload_hf.sh` (APPLY=1) and needs the owner. Full list with
sizes (bytes): `cadences.parquet` 101,775,233 and `cadences_10min.parquet`
37,890,702 (unchanged), `cadences_by_star.bin` 80,988,209 (new), `stars.parquet`
64,765, `signals.parquet` 160,402, `events.parquet` 489,856, `manifest.parquet`
34,946, `quality_bits.parquet` 85,930, `calibration.parquet` 28,445,
`threshold.parquet` 550, `README.md` 5,177, `MANIFEST.csv` 2,505. The approach-C
probe files (3 stars, `write_star_files`) were kept OUT of `data/hf_stage/`
(in `data/perstar_probe/`), because the upload check refuses unlisted files.
For a local run of step 13 they are moved into `data/hf_stage/perstar/` (the server
serves only real files inside its data dir) and must be moved back before an upload.

#### Measured on Hugging Face (2026-10-29, Chrome, duckdb-wasm 1.29.0, three runs)

After the owner uploaded the staged files (HF commit
`91a0f398397130485953e2a216ff45e13287ead8`; the hosted `cadences_by_star.bin`
sha256 equals `MANIFEST.csv`), the page was run three times against the hosted
dataset, star 201374538. Source: `plans/run_log.csv`, stage `1c-hf`, runs
`browser-20261029T143057`, `browser-20261029T143121` and `browser-20261029T143141`
(saved results `browser/results/20261029T143116Z-d925f845.json`,
`...143137Z-22338f9c.json`, `...143157Z-5633109e.json`). Seconds, in that run order:

| Step | Run 1 | Run 2 | Run 3 | Requests / bytes | Judged |
|---|---|---|---|---|---|
| `stars_cold` (stars table, limit 5 s) | 2.602 | 1.883 | 1.876 | 2.9 MB | yes |
| `blob_cold` (B, one Range request, limit 2 s) | 0.605 | 0.515 | 0.494 | 1 request, 105,939 B | yes |
| `blob_next` (B, a second star) | 0.392 | 0.518 | 0.391 | 1 request, 106,619 B | no |
| `prefetch_star` (A, after the footer read) | 1.689 | 1.981 | 1.697 | 1,392,640 B | no |
| `full_cold` (`cadences.parquet`, parquet range reads, superseded) | 3.763 | 3.322 | 3.493 | 8 requests, 1,453,827 B | no |
| `min10_cold` (`cadences_10min.parquet`, parquet range reads, superseded) | 3.250 | 2.923 | 3.089 | 1,419,919 B | no |

B is measured at 0.49 to 0.61 s cold against the 0.4 to 0.5 s estimate above (the
first run was about 0.1 s over it) and 6.2 to 7.1 times faster than `full_cold` run
for run (3.763 / 0.605, 3.322 / 0.515, 3.493 / 0.494).

Judging: the page and `R/browser_timing.R` now judge one-star loading on
`blob_cold` (limit 2,000 ms) and the stars table on `stars_cold` (5,000 ms);
`full_cold` and `min10_cold` are reported, labelled "parquet range reads,
superseded", and not judged. The three saved results were re-scored with
`Rscript --vanilla scripts/record_browser_timing.R --dry-run <file>` (no run-log
rows appended): all three PASS (the files themselves say FAIL, because they were
saved under the old rule that judged `full_cold`). A fixture with `blob_cold` at
2,500 ms gives FAIL (tests `test-browser-timing.R`; the page's own `overallOf()` is
exercised by `scripts/read_timing_overall.mjs`).

Hosted read-back (`scripts/verify_hf.R`, live): now also checks
`cadences_by_star.bin`: its HEAD size equals the manifest's bytes, and the first,
a middle and the last star by `cad_offset` (TIC 613256, 177240289, 766107955),
each read with one Range request, equal that star's rows in the hosted
`cadences.parquet`. STATUS: PASS.

Dataset card: README.md regenerated with a "Schema" section (every table's columns,
types read from the files, one-line meanings from `HF_COLUMN_MEANINGS`, and the
`.bin` layout); 11,792 B against 5,177 B. Run `byte-range-3` re-staged everything:
every data file is byte-identical to the uploaded one (same sha256); only
`README.md` and `MANIFEST.csv` differ, so the hosted README no longer matches
until the owner uploads it again.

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

## Note (2026-11-07): `scripts/flag_findings.R` moved into the pipeline

Added after the sections above; nothing above was edited. The script named in
Stage 1b fix 3 is retired. The same tables (`plans/quality_flag_findings.csv`,
`plans/quality_flag_by_camera.csv`) are now written by the target
`quality_flag_findings` (`rec_quality_flag_tables()`, `R/evidence_records.R`),
with its bits, quantiles and thresholds as `quality_flag_*` settings in
`config.R`. Run with `Rscript --vanilla scripts/run_pipeline.R --project=main`.
