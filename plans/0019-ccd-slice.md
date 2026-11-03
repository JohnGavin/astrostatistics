# Plan 0019: a 5,000-star slice of one detector (ISSUES #7, step 1)

Written 2026-11-03 BEFORE any light-curve file of the slice was fetched. The only data
read so far are the target list (local copy), the prototype's stars table (header values of
1,000 stars) and the prototype's recorded sizes and timings. Results are added below in a
separate commit, under "Results", and the predictions here are not edited afterwards.

## Question

Does parquet plus DuckDB on Hugging Face (HF) scale to one detector (CCD) of one sector?
Plan 0017 projected one CCD at about 39,000 stars from the 1,000-star prototype
(3.97 GB parquet at full cadence). This step measures a 5,000-star slice of one real CCD,
so the projection is replaced by a measurement five times larger, and says what the pipeline
store does at that size, because the store, not the format, may be the limit (free disk is
about 65 GiB; the machine-wide floor is 40 GiB).

## Which CCD (a rule, fixed before fetching)

The QLP target list has only `TIC_ID, RA, DEC`; the camera and CCD of a star are in its FITS
header, which is not read until the star is fetched. So the CCD is chosen in two steps, both
in code (`R/ccd_slice.R`, run by `scripts/select_ccd.R`; numbers in `plans/ccd_slice_selection.csv`,
`plans/ccd_slice_loo.csv`):

1. **Label** every target-list star (628,730) with the majority camera-CCD of its 7 nearest
   labelled stars on the sky. The labelled stars are the prototype's 1,000 sampled stars with
   camera and CCD from their headers (`plans/ccd_slice_training_labels.csv`, public TIC ids and
   positions only). Leave-one-out check on those 1,000 stars: 97.6% are labelled correctly, and
   100% of the 704 whose 7 neighbours all agree.
2. **Rule:** the CCD with the most target-list stars by that label; ties go to the lowest
   camera, then the lowest CCD. Result: **camera 1, CCD 3, 63,412 stars** (10.1% of the sector;
   next is camera 4 CCD 4 with 53,503). So one CCD is not 1/16 of the sector (about 39,000) but
   up to 10%; the 39,000 figure of ISSUES #2 is an average.

The sample is drawn only from the stars of that CCD whose 7 neighbours all agree (55,764 stars,
the pool), so a star near a detector edge is unlikely to be a wrong-CCD star. After the fetch the
headers say what share of the 5,000 really are on camera 1 CCD 3 (the purity); a star from another
CCD stays in the data and is reported, not dropped.

Caution that matters for the numbers: the prototype found camera 1 the worst camera, with
169 of 277 sampled stars having no usable row (heavy scattered light; ISSUES #15 group). For
camera 1 CCD 3 the prototype sample has 94 stars, 55 with usable rows (0.585), against 0.821
over the whole sample. The usable share is the main driver of every size below.

## Sample

`sample_ids()` (the same function as the main pipeline): the first 5,000 rows of ONE seeded
shuffle of the pool. `CONFIG_CCD$seed = 5098`, `n_stars = 5000` (`config.R`, the only home).

## What is built (a separate targets project; the main pipeline is untouched)

`_targets_ccd.R`, store `_targets_ccd/`, config `CONFIG_CCD`; the main `_targets.R`, its store and
`CONFIG` do not change. Targets: the target list, the labelling and the pool, the sample, one
`fetched` branch per star (`fetch_reduce_sector()` of `R/other_years.R`, which reads the flux
through `read_qlp_fits_any()`, ISSUES #9; the same download, retries, reduction and quality
accounting as `fetch_reduce_star()`), the stacked manifest, cadences and quality bits, the stars table
and four parquet files. No search (the BLS search is the expensive part and is not what this tests).
Run only through `scripts/run_pipeline.R --project=ccd`, so the disk guard and the per-target
metrics apply. Staging uses `R/hf_stage.R` (full, 10-minute and 30-minute cadences, the per-star file
with its index in the stars table, a dataset card, MANIFEST.csv). The upload goes into the NEW
folder `ccd/s0098-cam1-ccd3-5k/` of `JohnGavin/tess-qlp-s0098-prototype` only; `scripts/upload_hf.sh`
refuses a prefix that already exists on HF and a dry run lists every path first.

## What is measured

| Quantity | How |
|---|---|
| fetch seconds per star, and wall for the 5,000 | per-star `download_seconds`, `reduce_seconds` in the manifest; wall from `plans/pipeline_metrics.csv` / `data/metrics.duckdb` (8 workers) |
| store bytes per star | `_targets_ccd/objects` bytes after the run, per branch and total (run_pipeline's `store_end_bytes`) |
| main-process and worker memory | the metrics tables (peak resident set, `peak_rss_mb_max`) |
| parquet sizes, rows, row groups, footer bytes | `MANIFEST.csv` and `parquet_info()` of the staged files; footer = last 8 bytes of each file |
| usable share, purity | manifest `rows_kept`; header camera/CCD against the chosen CCD |
| upload time, limits hit | wall clock of the one `APPLY=1` upload; any error text |
| hosted query times | median of 7 reads (`CONFIG$read_speed_reps`): one star by DuckDB query on `cadences.parquet`; one star from the per-star file (index read inside the timer, and index in memory); the CCD summary from `stars.parquet`; a row-group-pruning filter (`WHERE tic_id = x`) against a full scan (`SELECT count(*), avg(flux)` over all of `cadences.parquet`) |

## Predictions (made from the 1,000-star prototype, per usable star, scaled to 5,000 stars with 0.585 usable)

Usable stars expected: 5,000 x 0.585 = 2,926 (the sample's 55 of 94 has a spread of about
plus or minus 0.05, i.e. 2,700 to 3,200). Prototype per usable star (821 usable): 123,960 B full
cadences, 46,150 B 10-minute, 16,570 B 30-minute (13.6 MB / 821), 98,650 B per-star file, 12,069 rows.

| Quantity | Prediction for the slice |
|---|---|
| `cadences.parquet` | 363 MB, 35.3 M rows, about 360 row groups of 98,304 rows, footer about 160 KB |
| `cadences_10min.parquet` | 135 MB |
| `cadences_30min.parquet` | 48 MB |
| `cadences_by_star.bin` | 289 MB |
| `stars.parquet` with index | at most 330 KB (65 KB per 1,000 stars with the search columns; fewer columns here) |
| all hosted files | about 835 MB |
| download seconds per star per worker | 0.88 mean (prototype mean 0.877, median 0.798); camera 1 CCD 3 prototype stars: 0.881 |
| fetch wall, 5,000 stars, 8 workers | (0.877 + 0.867) x 5,000 / 8 = about 1,090 s (18 min) IF MAST throughput scales with workers; longer if it does not |
| store bytes per star | 0.46 to 0.53 MB: the `fetched` branch is 323 KB per star (all stars), plus the stacked and sorted cadences about 0.2 MB per 1,000 usable-star-equivalents (prototype `stacked` 314 MB minus the 215 MB `quality_cadences` it holds, `cadences` 99 MB; x 0.71 for the lower usable share); about 2.3 to 2.6 GB for the slice |
| staging time | about 145 s (prototype 40.5 s per 1,000 stars, x 3.56 usable stars, plus the 30-minute file) |
| one star, DuckDB query, full cadence | 3.0 to 3.1 s (7 requests; footer 160 KB instead of 45 KB adds under 0.02 s) |
| one star, per-star file, first (index read inside) | 0.76 to 0.80 s; later stars 0.42 s |
| CCD summary from `stars.parquet` | 1.2 to 1.5 s (prototype `hf_read:stars` 1.16 to 1.44 s) |
| pruning filter | about 3 s (one row group read) |
| full scan of `cadences.parquet` | 10 to 50 s (363 MB at the measured 0.03 to 0.14 s per MB) |
| upload time | no earlier measurement exists; order of magnitude 10 min (835 MB), set by the uplink |

## Decision rule (fixed before fetching)

The full CCD is the chosen CCD's predicted size, 63,412 stars, scaled from the MEASURED per-star numbers of the
slice (not from the prototype). "Scales" needs all three:

- **S1, disk.** Store + parquet + staging for the full CCD, at the slice's measured bytes per star,
  grow by at most 25 GiB (65 GiB free now minus the 40 GiB floor). Otherwise the pipeline store is
  the limit and a streaming design is proposed (not built).
- **S2, hosting.** The upload finishes with no HF limit hit, and the full CCD's hosted bytes (slice
  bytes per star x 63,412) fit HF's published limits (checked where the page can be read; if not
  readable it is reported as not checked, never as passed).
- **S3, reading.** One star from the per-star file, first read including the index, is under
  `CONFIG$read_one_star_target_s` (2 s) on the hosted slice, and still under it when the index is
  scaled to the full CCD and to the sector (628,730 stars) at the measured seconds per MB of the slice.

Verdicts: **scales** if S1, S2 and S3 pass for the full CCD; **format scales, pipeline does not**
if only S1 fails (the cause is the targets store, not parquet or HF); **does not scale** if S2 or S3
fails at the full CCD with no read-side lever. The sector (628,730 stars) is extrapolated the same way
and reported, not judged.

## Reproduce

    Rscript --vanilla scripts/select_ccd.R <stars.parquet> <target_list.csv>   # no network
    Rscript --vanilla scripts/run_pipeline.R --project=ccd                      # network, about 25 min
    Rscript --vanilla scripts/record_ccd_run.R <run_id>                         # plans/ccd_slice_run.csv
    Rscript --vanilla scripts/stage_hf.R data/ccd data/ccd/hf_stage ccd-5k --project=ccd
    ASTRO_HF_PREFIX=ccd/s0098-cam1-ccd3-5k [APPLY=1] bash scripts/upload_hf.sh data/ccd/hf_stage "<message>"
    Rscript --vanilla scripts/verify_hf.R hf://datasets/<repo>/ccd/s0098-cam1-ccd3-5k data/ccd/hf_stage ccd-5k
    Rscript --vanilla scripts/measure_ccd_hosted.R ccd/s0098-cam1-ccd3-5k ccd-5k-1   # plans/ccd_slice_reads/
    Rscript --vanilla scripts/extrapolate_ccd.R <run_id> ccd-5k-1               # plans/ccd_slice_extrapolation.csv

---

# Results (2026-11-03, added after the run; the predictions above are unchanged)

Evidence: `plans/ccd_slice_run.csv`, `plans/ccd_slice_footers.csv`, `plans/ccd_slice_extrapolation.csv`,
`plans/ccd_slice_reads/hf_read_*.csv` (run `ccd-5k-1`), `plans/pipeline_metrics.csv` and
`data/metrics.duckdb` (run `20261103T175603Z-210b39f3a3a6`), `plans/run_log.csv` (stages `ccd-5k`,
`1c-hf-stage`, `1c-hf-read`). A 20-star smoke run (`ccd-smoke-20`) came first and is in the same tables.

## What ran

`scripts/run_pipeline.R --project=ccd`: guard OK (free 68.0 GiB at the start, no per-branch projection on a
first run, so only the floor was checked), 5,000 stars fetched, 0 failed, 0 errored targets, **1,442 s wall**
(57 s of it labelling the 628,730 stars, 1,283 s the fetch phase, under 1 s stacking and sorting). Free space
fell from 68.0 to 65.8 GiB at its lowest (the watcher's minimum sample was 70.6 GB = 65.8 GiB).

- **Camera 1, CCD 3.** Header check: 4,999 of 5,000 stars are on camera 1 CCD 3 (purity 99.98%).
- **Usable stars:** 3,041 of 5,000 (0.608; predicted 0.585). All 5,000 files carried `DET_FLUX` (none `KSPSAP_FLUX`).
- **Rows:** 23.66 M kept rows, **7,780 per usable star**; the prediction used the prototype's 12,069. Camera 1
  loses far more rows to non-finite flux (ISSUES #15 group), so a usable camera-1 star is a short one.

## Measured against predicted

| Quantity | Predicted | Measured |
|---|---|---|
| download seconds per star, per worker (8 workers) | 0.88 mean | **1.10 mean**, median 0.96, 90th percentile 1.74; reduce 0.83 |
| fetch wall, 5,000 stars | about 1,090 s | **1,283 s** (0.257 s per star, 3.9 stars per second for the whole pool of 8 workers) |
| store bytes per star | 0.46 to 0.53 MB | **0.368 MB** (1.84 GB for the slice); the `fetched` branch alone 0.271 MB (predicted 0.323) |
| parquet written by the pipeline | not predicted | 306 MB (`cadences.parquet` 305 MB) |
| `cadences.parquet` (staged, zstd) | 363 MB, 35.3 M rows, 360 row groups, footer 160 KB | **204 MB**, 23.66 M rows, 241 row groups, footer 108,565 B |
| `cadences_10min.parquet` | 135 MB | **80.3 MB**, 89 row groups |
| `cadences_30min.parquet` | 48 MB | **29.0 MB**, 31 row groups |
| `cadences_by_star.bin` | 289 MB | **193.5 MB** (3,041 stars) |
| `stars.parquet` with index | at most 330 KB | **189,764 B** |
| `manifest.parquet`, `quality_bits.parquet` | not predicted | 139,366 B, 270,180 B |
| all hosted files | about 835 MB | **507.6 MB** (9 files incl. README and MANIFEST) |
| staging time | about 145 s | **88.6 s** (of it 70.7 s the per-star file at zstd level 19) |
| upload time | about 10 min | **about 60 s** for 507.6 MB in one commit (18:23:16 to 18:24:17 UTC; includes two shell round trips, so an upper bound) |
| peak worker memory | not predicted | **5.13 GB** in target `stacked` (then `cadences_file` 4.70 GB, `cadences` 2.42 GB); the main process peaked at 0.50 GB |

The size predictions were all high by the same factor (about 0.6 to 0.7) because of the rows per usable star
(7,780, not 12,069), not because the format compresses better. The fetch was slower than predicted (1.10 s, not
0.88 s per star): the prototype's number was from the same 8 workers, so the cause (MAST throughput, evening load,
or per-worker contention) is not separated by this measurement.

## Upload and hosting

Upload: `scripts/upload_hf.sh` with `ASTRO_HF_PREFIX=ccd/s0098-cam1-ccd3-5k`, dry run first. It listed 9 paths, every
one under `ccd/s0098-cam1-ccd3-5k/`, and the Hub said the folder was new (HTTP 404); then `APPLY=1` once. One
commit, [3967644](https://huggingface.co/datasets/JohnGavin/tess-qlp-s0098-prototype/commit/3967644dc9c783d2993acc39a009ad98dda743c9);
folder: <https://huggingface.co/datasets/JohnGavin/tess-qlp-s0098-prototype/tree/main/ccd/s0098-cam1-ccd3-5k>.
No error, no limit hit. The prototype's root files were not touched (the Hub's root listing is unchanged; the only
new path is the folder).
`scripts/verify_hf.R` on the hosted folder: all 12 checks PASS (8 files equal to the manifest byte for byte or by column
sums, the per-star file's size, and three Range reads equal to the hosted `cadences.parquet`). Its timing step then
stopped (exit 3, INDETERMINATE: "Star 293513831 has no per-star file"), because it times the median star of ALL stars and
here 39% of stars have no rows; `scripts/measure_ccd_hosted.R` picks the median star among those with rows. Found and fixed
on the way: `hf_object_url()` put `/resolve/main` after the folder for an `hf://datasets/<repo>/<folder>` base (test added).

HF's published limits (<https://huggingface.co/docs/hub/storage-limits>, read 2026-11-03): no per-repo size limit for
datasets, public storage "best-effort" for a free account ("Beyond the first few gigabytes, please use this resource
responsibly"); recommended under 100k files per repo, under 10k entries per folder, files under 200 GB (hard limit 500 GB).
The slice hit none of them; a full detector (largest file 2.6 GB, 9 files) would not either.

## Hosted reads (median of 7 cold-ish reads; star 247680507 with 8,725 rows)

| Read | Median s (min to max) | HTTP requests | Predicted |
|---|---|---|---|
| one star, DuckDB query on `cadences.parquet` | 2.357 (2.321 to 2.413) | 7 | 3.0 to 3.1 |
| one star, per-star file, index read inside the timer | **0.601** (0.521 to 0.653) | 2 | 0.76 to 0.80 |
| one star, per-star file, index in memory | 0.282 (0.242 to 0.347) | 1 | 0.42 |
| CCD summary (`GROUP BY camera, ccd` on `stars.parquet`) | 1.265 (1.216 to 1.286) | 4 | 1.2 to 1.5 |
| pruning filter (5 stars, `WHERE tic_id BETWEEN`) | 1.319 (1.306 to 1.391) | 6, 0.91 MB | about 3 |
| full scan (`count(*), avg(flux)`, all 23.7 M rows) | 8.873 (8.786 to 9.147) | 243, 76.7 MB | 10 to 50 |

Every read returned the row count the stars table gives (checked before timing). The DuckDB one-star read makes the
same 7 requests as on the prototype; the per-star file is 3.9 times faster including the index, as it was (4.0 times)
on the prototype. The absolute times are lower than the prototype's: the network on this evening was faster, and the
prototype's 3.0 s was not re-measured in the same session, so "the slice reads faster" is NOT claimed. A filter that
prunes row groups reads 0.91 MB; a full scan 76.7 MB (the flux column only): 6.7 times slower.

## Extrapolation (linear in stars from the measured slice; `scripts/extrapolate_ccd.R`)

Full CCD = 63,412 stars (the rule's predicted count); sector = 628,730. Both multiply the slice's per-star numbers,
so they carry camera 1 CCD 3's low usable share and short stars: the prototype's whole-sample staged size is 222 kB per
star against this slice's 102 kB, so a sector of mixed cameras is up to 2.2 times larger than the sector column.

| Quantity | Slice (5,000) | Full CCD | Sector |
|---|---|---|---|
| fetch wall, 8 workers | 21 min | 4.5 h | 44.8 h |
| pipeline store objects | 1.84 GB | 23.3 GB | 231 GB |
| parquet in the data dir | 0.31 GB | 3.9 GB | 38 GB |
| hosted files (the staging dir) | 0.51 GB | 6.4 GB | 63.8 GB |
| **disk growth, store + parquet + staging** | **2.47 GiB** | **31.3 GiB** | 311 GiB |
| peak worker memory | 5.13 GB | 65 GB | 645 GB |
| `cadences.parquet` | 204 MB, 241 row groups | 2.59 GB, 3,056 row groups, footer 1.38 MB | 25.7 GB, 30,300 row groups |
| `cadences_by_star.bin` | 193 MB | 2.45 GB | 24.3 GB |
| upload time at 8.5 MB/s | 1 min | 12.7 min | 2.1 h |
| `stars.parquet` as the index | 190 KB | 2.4 MB | 23.9 MB |
| lean 4-column index file | 46.9 KB | 0.59 MB | 5.9 MB |
| one star, per-star file, first read, `stars.parquet` as index | 0.60 s | 0.67 to 0.91 s | 1.3 to 3.9 s |
| same, lean index file | 0.60 s | 0.61 to 0.66 s | 0.77 to 1.40 s |
| one star, DuckDB query | 2.36 s | 2.4 s | up to 4.3 s |
| full scan of the flux column | 8.9 s | 112 s | 1,116 s |

Read-time scaling adds the extra index (or footer) megabytes at 0.03 to 0.14 s per MB, the range of plan 0007's
read-time diagnosis; that rate was not re-measured here, so those rows are estimates, not measurements. The upload rate
comes from one upload.

## Verdict by the rule

- **S1, disk: FAILS.** A full detector grows the disk by 31.3 GiB; the headroom was 28.1 GiB at the start of this run
  (68.0 GiB free minus the 40 GiB floor) and is 25 GiB now (65 GiB free, `df` after the run). It fails even before that:
  the stacking step held 5.13 GB in one worker at 5,000 stars, so 65 GB at 63,412 stars, on a 32 GiB machine. Memory,
  not disk, stops it first. The store is the biggest part: 23.3 of the 33.6 GB (69%), most of it the `fetched` branches
  (0.271 MB per star, 17 GB) that hold every star's cadences AND the per-file-row quality table.
- **S2, hosting: passes.** The upload finished in about a minute with no limit hit; a full detector's hosted bytes (6.4 GB,
  largest file 2.6 GB) are far inside every published limit. Open, not a limit: public storage for a free account is
  "best-effort", and a whole sector (64 to 140 GB) is a request to HF, not something this test can settle.
- **S3, reading: passes at the full detector.** The first star from the per-star file reads in 0.60 s here, and an
  estimated 0.67 to 0.91 s with a 2.4 MB index. At the sector size the index inside `stars.parquet` (24 MB) puts the
  estimate at 1.3 to 3.9 s, possibly over 2 s; a separate lean index file (5.9 MB) keeps it at 0.77 to 1.40 s. The
  DuckDB query stays at about 2.4 s, over the 2 s target, as in plan 0017.

**Verdict: the format scales, the pipeline does not (rule: S1 fails, S2 and S3 pass for the full CCD).** Parquet on
Hugging Face with the per-star file reads one star in well under 2 s and hosts a detector in a few GB. What does not
scale is the way the pipeline keeps everything in the targets store and in memory at once. The sector extrapolation
(reported, not judged) has the same split: 64 to 140 GB hosted, 45 hours of fetching at the measured rate, and a
store that would be 231 GB.

Caveats: one detector, one evening; camera 1 is the worst camera for usable rows, so every size per star is low for
a typical camera (the sector columns are lower bounds on hosted bytes); the fetch rate may be limited by MAST, by the
8 workers or by this network, and was not separated; the extrapolations are linear.

## Design proposal (not built): stream in shards, keep only summaries in the store

1. **Shard by `tic_id` range** (for example 250 stars, about 12 MB hosted). A shard is one targets branch (or one
   plain loop iteration): fetch each star, reduce, quality-account, then write the shard's files straight to a
   work directory: `cadences` and `cadences_10min` for the shard (parquet, sorted), its per-star file and its slice of
   the stars index. The per-file-row quality table and the raw cadences are not kept after the shard is written.
2. **The targets store holds only summaries:** one small row-table per shard (manifest rows, quality bits, the shard's
   byte ranges, sizes, sha256). Measured here: `manifest` + `quality_bits` + `stars` are 0.6 MB per 5,000 stars, so
   about 8 MB for a detector, against 23 GB of store. The shard files are the format-`file` outputs of the
   branches, not objects.
3. **Upload per shard and delete the local copy** after the upload returns and a read-back of its sha256 matches; the
   working set is then a few shards (tens of MB), independent of the detector's size, and the disk guard needs only the
   floor. A shard that fails is rebuilt alone.
4. **Hosted layout:** shards are `tic_id`-ranges, so the row-group statistics prune by range and a filter touches one
   shard; a lean index file (`tic_id`, shard, offset, length, rows: 5.9 MB for a sector) is the only file a reader
   needs to start; a detector is about 260 shard files per 63,000 stars, far under the per-folder 10k limit, and a sector about
   2,500 (put them in sub-folders by detector). The sector's `stars.parquet` would no longer carry the index columns.
5. **Memory:** per-shard, so bounded by the shard (a few hundred MB), instead of 5 GB at 5,000 stars growing with the sample.
6. **To decide before building:** whether the per-file-row quality table is needed for a whole detector (it is 215 MB of
   the prototype's 1,000-star store; the flag analysis of ISSUES #15 used it) or only for a sample; the shard size;
   and whether MAST, the workers or the network sets the 3.9 stars per second (a 4.5 h detector fetch is acceptable, a
   45 h sector fetch is a different decision).
