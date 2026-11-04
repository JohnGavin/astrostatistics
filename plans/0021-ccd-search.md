# Plan 0021: search the whole CCD (ISSUES #7, step 3)

Written 2026-11-04, BEFORE any code for it was written or run. Plan 0020 fetched, reduced and hosted the 63,412
stars of camera 1 CCD 3 (35,039 have usable rows) and ran no transit search. This plan runs the main pipeline's
search on them. The predictions and the decision rule below are not edited afterwards; results go in a separate
commit, under "Results". Any variant tried after seeing a result is labelled "post hoc" in its own section.

## Question

Run the main pipeline's unchanged search (box least squares, BLS, from astropy: a fit of a repeating box-shaped dip
to a light curve) and its flipped twin (the same search on the light curve turned upside down, so any "transit" it
finds is noise) on every usable star of the detector. What is the noise cutoff at that scale, and how many real
stars rise above it? Main's numbers, from 821 searched stars (`data/threshold.parquet` of the main run, written
2026-11-04 after the two-pass grid became the default): `flipped_q99` = 52.04 (the 99th percentile of the flipped
best signal-to-noise ratio, SNR) and 9 real stars above it.

## Design

**A new targets project `ccd_search`**: script `_targets_ccd_search.R`, store `_targets_ccd_search/`, settings
`CONFIG_CCD_SEARCH` in `config.R`. It is `CONFIG_CCD_FULL` (which is `CONFIG` with changes) plus the new keys below,
so the search keys (`SEARCH_KEYS`: grid, durations, segment and trim settings, peak masking) are main's. They are
copied when `config.R` is read, so a change to main's search settings is seen by this project the next time it runs.
`tests/testthat/test-ccd-search.R` checks that the search settings of this project equal main's. Run only through
`Rscript --vanilla scripts/run_pipeline.R --project=ccd_search` (disk guard and per-target metrics apply). A smoke
project `ccd_search_smoke` (2 shards, never uploaded) runs the same script first.

**Input: the hosted shards, one at a time.** The branch list comes from the hosted `shards.parquet` (shard, tic range,
`n_usable`, `n_rows`, bytes and SHA-256 of each `cadences/shard-NNNNN.parquet`). A branch downloads its shard's file
into the project's work folder (one `GET`, retries with waiting on HTTP 429 and 5xx, as plan 0020 found necessary),
checks its size and SHA-256 against `shards.parquet`, reads it, searches each star, and deletes the local file
(`on.exit`), so disk use stays flat. A shard with no usable star has no file and is skipped; the skipped shard
numbers are reported. The search is `search_one()` of `R/search.R`, called unchanged on `list(manifest, cadences)`
per star: nothing of the search is copied.

**The targets store keeps only summaries**: one row per usable star per branch (`tic_id`, `shard`, search status,
number of binned points, noise in ppm, best period, SNR, depth, duration, `t0` of the strongest of the top three
peaks, number of signals, flipped best SNR and period, seconds of the search) and one row per shard (download, read
and search seconds, bytes). Estimated 40 kB per branch.

**Threshold at CCD scale**: `threshold_table()` of `R/calibrate.R`, the same code as main's `threshold` target, on
the per-star table (its `summary` and `stars` arguments both read it: it has `search_status`, `flipped_best_snr` and
`best_snr`). No vetting rule and no variable-star flag are applied, as in main's default (`min_events = 1`,
`variable_flag = FALSE`), so the 52.04 is comparable. A comparison table (CCD value, main value, ratio, and the share of
searched stars above `flipped_q99`) is written by code to `plans/ccd_search_comparison.csv`.

**Hosting**: `scripts/stage_ccd_search.R` stages `results.parquet` (the per-star table), `threshold.parquet`,
`README.md` (written by code from the files and the settings used) and `MANIFEST.csv` (bytes, rows, SHA-256, column
sums) in `data/ccd_search/final/`. `scripts/upload_hf.sh` uploads them to the NEW prefix
`ccd/s0098-cam1-ccd3-full-search/` only: dry run first, then `APPLY=1` with `ASTRO_HF_PREFIX` set (it refuses a prefix
that already exists). `scripts/verify_ccd_search.R` then fetches every hosted file (HTTP 200) and compares size and
SHA-256 with the manifest.

**Controls.**

- *Published control*: TIC 4206066 (`controls/article_claims.csv`) is checked against the hosted `stars.parquet` of the
  detector: 0 of its 63,412 rows are that star (looked up on 2026-11-04 before this plan). It is therefore NOT on
  camera 1 CCD 3 and no published control falls on this detector. Main's control result is not repeated here.
- *Injection control through the hosted-read path* (a stand-in, not a published signal): in the lowest-noise searched
  star of shard 1, inject a 3.18-day box (depth = 2 x the binned scatter, duration 0.08 d: main's `inj_*`
  settings) with `run_injection()`; the same star with depth 0 is the negative control. Done by
  `scripts/ccd_search_controls.R` on the star read from the hosted file.
- *Determinism*: five stars of shard 1 searched twice give identical per-star rows.
- *Fidelity*: three stars of shard 1 fetched again from MAST by `fetch_reduce_sector()` (the main pipeline's own fetch)
  have the hosted cadences (same rows, same flux) and the same search result. A MAST failure is INDETERMINATE for this
  check alone.

**Checks made to fail once on purpose** (each recorded in the results, with how): a shard file with one byte changed
(SHA-256 check), a star missing from the results, a star twice, a star from the wrong shard (completeness check), a
control that cannot recover (a pure-noise star with a huge required depth), an empty flipped column (threshold), a
tampered hosted manifest (verify script), a changed search setting (settings-equality test).

## Predictions for the full CCD (from main's measured numbers and plan 0020)

| Quantity | Prediction |
|---|---|
| branches (shards with usable stars) | 254 (the detector's shards each hold usable stars, as plan 0020's `n_usable` column shows); smoke 2 |
| stars searched (status `ok`) | **at least 34,900 of 35,039** (99.6 %): main searched 821 of the 821 stars with rows, minimum 930 binned points against the 200 needed |
| stars not `ok` | under 0.4 %, all `too_few_points` or `no_good_rows` after segment dropping; none `download_failed` (no network fetch of MAST here) |
| search seconds per star (median of `search_one` wall time) | **1.6 s** (range for the median 1.0 to 2.6). Main: 1.53 s real + 0.79 s flipped = 2.3 s; this detector's stars have a median 8,806 rows (about 20 days) against main's median 4,061 binned points (about 28 days), and the grid size follows the baseline, so a lower value |
| wall time, 8 workers | **2.5 h** (range 1.5 to 3.5 h): 35,039 x 1.6 s / 8 = 1.9 h of search, plus downloads (2.04 GB) and uneven shards |
| worker peak memory (RSS) | median **0.8 GB**, max under 1.5 GB (R, reticulate and astropy about 0.45 GB; one shard of about 1.5 M rows in several copies about 0.3 GB) |
| peak disk growth, store plus work folder | **under 0.5 GiB** (8 workers x one 13.5 MB file in flight, store under 10 MB); free space never below 58 GiB from 59 GiB |
| shard downloads needing a retry | under 2 % of 254; none fail after the retries |
| hosted size of the new prefix | 1 to 5 MB (results about 35,000 rows x 18 columns) |
| **`flipped_q99` at CCD scale** | **50** (range 30 to 90). The 821-star estimate rests on about 8 stars above it, so it is noisy; camera 1 was the noisiest in the earliest 108-star analysis (plans/threshold_camera_1c.csv) |
| `flipped_q95` | 14 (range 9 to 25); `flipped_q50` 4.4 (range 3.5 to 6) |
| **real stars above `flipped_q99`** | **450** (1.3 % of searched; range 1.0 to 2.0 %, i.e. 350 to 700). By construction 1 % of the flipped values are above their own q99; main's 9 of 821 (1.1 %) is about what noise alone gives, and variable stars add a little |
| real stars above `flipped_q99_9` | 70 (range 35 to 150) |
| injection control | positive: recovered (the same function and settings recovered it in main's calibration); negative: not recovered |
| determinism | 5 of 5 identical |
| fidelity | 3 of 3 identical to the MAST fetch (plan 0020 verified the shard files against the in-memory tables) |

## Decision rule (fixed before running)

**PASS** if ALL hold on the full run:

- **S1, complete.** Every one of the detector's usable stars (the rows of the hosted `star_index.parquet` with
  `cad_rows > 0`) has exactly one row in the results, in the shard the index names; 0 errored branches; stars with status
  `ok` are at least 99 % of them; the others are listed by status.
- **S2, faithful.** Every shard file read has the size and SHA-256 recorded in `shards.parquet`, and the row and star
  counts recorded there; the determinism check passes 5 of 5; the fidelity check passes 3 of 3 (or is INDETERMINATE
  because MAST could not be reached, which is stated and does not fail S2); the settings used equal main's search
  settings (test).
- **S3, controls.** The positive injection control is recovered and the negative one is not.
- **S4, cutoff.** `threshold_table()` ran on at least 30,000 flipped values and `flipped_q99` is finite and positive.
- **S5, hosted.** The four files are on the Hub under the new prefix and nothing else was written; each fetched with HTTP
  200, with size and SHA-256 equal to `MANIFEST.csv`.

**PASS, with a note** if S1 to S5 hold and only a resource limit is missed: wall time over 4 h, worker peak RSS over 2 GB
or peak disk growth over 5 GiB. **FAIL** if any of S1, S2 (except an INDETERMINATE fidelity), S3, S4 or S5 fails; the
numbers say which. **INDETERMINATE** if a shard still cannot be downloaded after the retries and a second run, so S1
cannot be decided (the missing shards are listed); nothing is uploaded then.

The comparison with main is a measurement, not part of the verdict: the CCD `flipped_q99` and the count of real stars
above it are reported next to 52.04 and 9. The prediction table above is scored line by line in the results. If the CCD
`flipped_q99` is outside 30 to 90, the report says so as a missed prediction.

## Reproduce

    Rscript --vanilla scripts/run_pipeline.R --project=ccd_search_smoke    # 2 shards
    Rscript --vanilla scripts/run_pipeline.R --project=ccd_search          # the full detector
    Rscript --vanilla scripts/ccd_search_controls.R                        # controls, determinism, fidelity
    Rscript --vanilla scripts/stage_ccd_search.R --project=ccd_search      # stage the four files
    APPLY=1 ASTRO_HF_PREFIX=ccd/s0098-cam1-ccd3-full-search bash scripts/upload_hf.sh data/ccd_search/final   # dry run without APPLY
    Rscript --vanilla scripts/verify_ccd_search.R                          # the hosted copy

## Results (run 20261104T143501Z-2fe5a432ed97, 2026-11-04 14:35 to 15:36 UTC)

Predictions above are unchanged. Evidence: `plans/ccd_search_run.csv`, `_shards.csv`, `_branches.csv`, `_disk.csv`,
`_status.csv`, `_seconds.csv`, `_threshold.csv`, `_main_threshold.csv`, `_comparison.csv`, `_measured.csv` (the numbers
below are read from these), the smoke run `plans/ccd_search_smoke_*.csv`, and the checks `plans/ccd_search_controls.csv`,
`_determinism.csv`, `_fidelity.csv`, `_published_control.csv`. Hosted copy:
https://huggingface.co/datasets/JohnGavin/tess-qlp-s0098-prototype/tree/main/ccd/s0098-cam1-ccd3-full-search
(all four files fetched with HTTP 200; `scripts/verify_ccd_search.R`: PASS, listing 4 files, 0 extra, 0 absent).

| Quantity | Predicted | Measured | Scored |
|---|---|---|---|
| branches | 254 | 254 built (269 targets), 0 errored | hit |
| stars with status ok | at least 34,900 of 35,039 | 35,039 of 35,039 | hit |
| stars not ok | under 0.4 % | 0 | hit |
| median search seconds per star | 1.6 (1.0 to 2.6) | 0.836 (real 0.410, flipped 0.401) | MISSED, below |
| wall, 8 workers | 2.5 h (1.5 to 3.5) | 1.01 h | MISSED, below |
| worker peak RSS | median 0.8 GB, max under 1.5 | median 0.70, max 0.96 GB | hit |
| peak disk growth | under 0.5 GiB | free space fell 3.94 GiB; the project's own folders hold 12 MB (store 8 MB, work folder 3.6 MB) | MISSED; the cause of the machine-wide fall was not identified |
| shards needing a retry | under 2 % | 0 | hit |
| hosted size | 1 to 5 MB | 2.26 MB (4 files) | hit |
| `flipped_q99` | 50 (30 to 90) | 95.38 | MISSED, above |
| `flipped_q95` | 14 (9 to 25) | 21.89 | hit |
| `flipped_q50` | 4.4 (3.5 to 6) | 4.46 | hit |
| real stars above `flipped_q99` | 450 (350 to 700) | 248 (0.71 %) | MISSED, below |
| real stars above `flipped_q99_9` | 70 (35 to 150) | 7 | MISSED, below |
| injection control | positive recovered, negative not | positive recovered (SNR 12.2), negative not | hit |
| determinism | 5 of 5 | 5 of 5 | hit |
| fidelity | 3 of 3 | 3 of 3 (0 difference in time, flux, flux error; same search row) | hit |

Main, same code and settings, 821 stars: `flipped_q99` 52.04, 9 real stars above it (1.10 %). This detector, 35,039 stars:
`flipped_q99` 95.38 (1.83 times main's), 248 above (0.71 %), 7 above `flipped_q99_9` (1,874), none above the flipped maximum
(9,770). The flipped tail is much heavier than main's (`flipped_q99_9` 1,874, maximum 9,770, against main's 84.8 and
112.7): not explained here. Fewer real stars than 1 % lie above the cutoff, so the real stars do not stand out from the
flipped noise at this cutoff.

### Decision rule

- S1 complete: PASS. 35,039 of 35,039 usable stars have one row, in the shard the index names (the `verified_search_results`
  target built); 0 errored branches; 100 % ok.
- S2 faithful: PASS. Every branch checked its file's size and SHA-256 against `shards.parquet` (a mismatch stops the
  branch; none did); determinism 5 of 5; fidelity 3 of 3 against a fresh MAST fetch; settings equal main's (test).
- S3 controls: PASS. Positive recovered, negative not. No published control is on this detector (TIC 4206066: 0 of 63,412
  hosted stars).
- S4 cutoff: PASS. 35,039 flipped values, `flipped_q99` = 95.38.
- S5 hosted: PASS. Four files under the new prefix, nothing else, HTTP 200, size and SHA-256 equal to `MANIFEST.csv`.
- Resource limits: wall 1.01 h (limit 4 h), worker RSS max 0.96 GB (limit 2 GB), free-space fall 3.94 GiB (limit 5 GiB).

Verdict: **PASS**.

### Checks made to fail once on purpose

A shard file with one byte changed (SHA-256 error, same size); a truncated file (size error); a star missing, repeated,
extra, in the wrong shard, or without status (completeness check, each its own message); an empty flipped column (threshold
aborts); a positive control with a box 0.01 times the noise (not recovered, `pass` FALSE); a search that differs run to run
(determinism flags it); a changed flux value and a dropped row (fidelity `same` FALSE); a tampered manifest hash, a wrong
size, a missing hosted file and a read that fails with 429 (verify: FAIL, FAIL, FAIL, INDETERMINATE); a changed
`bls_max_period` in `config.R` (the project follows it); a column without a meaning and a path inside a text value
(staging stops); and the verify script run on the smoke prefix, which was never uploaded (404, FAIL, exit 1).
