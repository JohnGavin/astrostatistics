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
    Rscript --vanilla scripts/run_pipeline.R --project=ccd                      # network, about 20 to 40 min
