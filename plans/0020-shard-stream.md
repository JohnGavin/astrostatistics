# Plan 0020: stream the full CCD in shards (ISSUES #7, step 2)

Written 2026-11-03, BEFORE any shard code was written or run. It implements the "Design proposal"
of `plans/0019-ccd-slice.md` (verdict there: the format scales, the pipeline does not: S1 failed on
memory and disk). The predictions below are not edited afterwards; results go in a separate commit,
under "Results".

## Question

Can the whole of one detector (camera 1, CCD 3, 63,412 stars by the rule of plan 0019) be fetched,
reduced, hosted on Hugging Face (HF) and read, with a working set that does not grow with the
number of stars? Plan 0019 measured on 5,000 stars: store 368 kB per star, `stacked` held 5.13 GB
(65 GB projected for the CCD on a 32 GiB machine), disk growth 31.3 GiB projected against 25 GiB headroom,
fetch 1.10 s download + 0.83 s reduce per star per worker (3.9 stars per second for 8 workers).

## Design

**Shard size: 250 stars.** Chosen from the measured numbers of plan 0019. A shard is then about 150 usable
stars (0.608 usable) x 7,780 rows = 1.17 M rows; in memory one shard's cadences are 5 columns x 8 bytes x 1.17 M =
47 MB, a few copies of it (binning, parquet write) stay under 0.5 GB, plus about 0.3 GB for the R worker. The
5,000-star slice held 23.7 M rows and used 5.13 GB, i.e. 220 bytes per row across the stack/sort/write copies; 1.17 M rows
at that rate is 0.26 GB, so 250 stars is well inside the 2 GB per-worker limit of the decision rule and a larger shard
(1,000 stars: about 1 GB) would leave little margin. On disk a shard is about 25 MB hosted (101.5 kB per star, measured),
so the unit of loss on a failure is 8 minutes of one worker, and there are 254 shards (63,412 / 250 = 253.6), 1,016 hosted
data files, far under HF's 10k entries per folder (each layer is its own folder, 254 files).

**Shard key: `tic_id` ranges.** The detector's stars (every target-list star whose nearest-neighbour label is
`1-3`, 63,412, no 'all neighbours agree' filter) are sorted by `tic_id` and cut into runs of 250. Shard `k` holds
ids `tic_min..tic_max` and no other shard's range overlaps it, so a reader finds a star's shard from `shards.parquet`
(shard, tic_min, tic_max) without the index, and the parquet statistics prune by range.

**What a shard writes** (one branch of the targets project `_targets_ccd_full.R`, no network upload inside it):

| Layer | File | Why |
|---|---|---|
| `cadences/shard-NNNNN.parquet` | full cadences, sorted by tic_id, time, row group 98,304, zstd | the analysis table |
| `cadences_10min/shard-NNNNN.parquet` | 10-minute bins | what a browser plots |
| `cadences_30min/shard-NNNNN.parquet` | 30-minute bins | plan 0019 hosted it |
| `by_star/shard-NNNNN.bin` | the per-star file (one small zstd parquet per star, laid end to end) | one-request star read |

Not written as shard files, but returned by the branch into the targets store (a few kB per shard): the shard's stars
rows (status, magnitude, radius, temperature, camera, CCD, position, `search_status`, and the index `shard`, `cad_offset`,
`cad_bytes`, `cad_rows` of the star inside its shard's `.bin`), its manifest rows, and its `quality_bits` counts
(measured 0.6 MB per 5,000 stars in plan 0019, about 8 MB for the detector). At the end three top-level hosted tables are
built from them: `stars.parquet` (with the index), `manifest.parquet`, `quality_bits.parquet`, plus `shards.parquet`
(shard, tic range, rows, bytes and SHA-256 of each file), `star_index.parquet` (the lean index: tic_id, shard,
cad_offset, cad_bytes, cad_rows) and the dataset card and `MANIFEST.csv`.

**Quality table: dropped.** The per-file-row quality table (`quality_cadences`, 215 MB of the prototype's 1,000-star store,
about 17 GB of the 23 GB store at the detector) was kept only for the flag analysis of ISSUES #15, which uses a sample. It was never hosted
and nothing downstream of this step reads it. The hosted `quality_bits` (counts per star, orbit and flag bit) stays.
If a whole-detector flag analysis is wanted, it is a separate step on its own shards.

**Targets store holds summaries only.** `shard_result` branches return the three small tables above and one row
per file (bytes, SHA-256, rows); the shard files are NOT targets (`format = "file"` would make the store outdated
the moment a file is deleted after upload). Store: about 30 kB per branch, under 10 MB for the detector, against 23.3 GB at plan 0019's rate.

**Combining shards for hosting: one file per shard per layer, no compaction.** Reading one star never touches more than one shard:
the index gives `(shard, offset, bytes)` and the reader sends one Range request to `by_star/shard-NNNNN.bin`;
a DuckDB query names the one shard file (`cadences/shard-NNNNN.parquet`, 7 requests as before, footer of a 12-row-group file).
Only a scan across the detector pays for the file count, and that is MEASURED here (glob over 254 files, with and without a
`tic_id` filter), not assumed. Compaction (merging into fewer, larger files) is not built; the decision rule below says when it would be.

**Restartability.** A shard is DONE iff its `state/shard-NNNNN-files.csv` (layer, file, bytes, rows, SHA-256) exists,
was written last, and every file it lists is either present locally with that size, or the shard is recorded as uploaded.
A branch writes into a temporary folder, verifies, renames into place, and only then writes the `files.csv` marker, so a kill
leaves no marker and the next run rebuilds that shard alone (and deletes its leftover temporary folder). A shard that is
done is skipped by the function itself (returns the small tables kept in `state/shard-NNNNN-tables.rds`), so a lost
targets store does not refetch finished shards; a surviving store skips completed branches before the function is called.

**Verification inside the shard** (before the marker): the cadences file read back has the row count and per-column sums of
the in-memory table; the per-star file is read back star by star against the shard's cadences file (`verify_star_blob`);
the binned files read back to the row counts of the bins; every manifest star appears in the stars rows once.

**Upload: a separate process, batched, verify then delete.** `scripts/upload_shards.R` runs beside `tar_make` (no
concurrent commits from 8 workers), every 90 s takes the done-but-not-uploaded shards, and when at least `batch` (8)
are waiting, or the run has ended, moves their files into one batch folder with the hosted layout and a `MANIFEST.csv`, calls
`scripts/upload_hf.sh` once (`APPLY=1`, `ASTRO_HF_PREFIX=ccd/s0098-cam1-ccd3-full`): one commit per batch, about 32 commits for the run.
`upload_hf.sh` gets two opt-in flags for this, both off by default: `ASTRO_HF_APPEND=1` accepts a prefix that already
exists (the first batch creates it and is checked as new) but refuses the upload if ANY path to be written is already on
the Hub, and `ASTRO_HF_EXCLUDE_MANIFEST=1` keeps the batch manifest out of the commit (the final manifest is uploaded once at the end). After
the upload the uploader lists the Hub folders (`/api/datasets/<repo>/tree/main/<prefix>/<layer>`) and requires every
file to be present with the local byte size, and the SHA-256 where the Hub reports one (files in Git LFS carry it); only then
are the local files removed and `state/shard-NNNNN-uploaded.txt` written. A failed or unverified batch stays on disk and is retried first.
Nothing outside the new prefix is written: every dry run lists the paths and the script refuses a path outside the prefix by construction
(the prefix is the `hf upload` destination folder).

**Per-shard memory and seconds** land in `data/metrics.duckdb` through `scripts/run_pipeline.R --project=ccd_full` (family
`shard_result`, per-branch seconds, worker peak RSS from the crew metrics).

## Predictions for the full CCD (from plan 0019's measured per-star numbers)

| Quantity | Prediction |
|---|---|
| shards | 254 (253 of 250 stars, the last 162) |
| per-shard seconds, one worker | 250 x (1.10 + 0.83) = 483 s fetch and reduce, plus about 20 s writing, verifying and hashing: about 500 s |
| fetch wall, 8 workers | 254 / 8 = 31.75 rounds x 500 s = 15,900 s = **4.4 h** (plan 0019 extrapolated 4.5 h linear); more if MAST does not scale with load |
| peak worker memory (RSS) | **under 1 GB** (0.3 GB baseline + 0.3 to 0.5 GB shard work); 8 workers under 8 GB in all; the main process 0.5 GB |
| peak disk growth, store + local shard files | **under 2 GiB**: store under 0.1 GB, plus the not-yet-uploaded shards (8 in flight + a batch of 8 waiting + one being uploaded, about 25 MB each: 0.5 GB); free space never below 58 GiB from 61 GiB at the start |
| hosted size | **6.4 GB** (101.5 kB per star x 63,412) in 1,016 shard files + 6 top-level files; largest file about 11 MB (a shard), top-level `stars.parquet` 2.4 MB |
| usable stars | about 0.608 x 63,412 = 38,550 (camera 1 CCD 3 plan 0019 rate); stars off the CCD (purity) about 0.02 % |
| fetch failures | under 0.5 % of stars after 3 retries (plan 0019: 0 of 5,000) |
| upload | 32 commits of about 200 MB; total upload time about 13 min at 8.5 MB/s, hidden behind the fetch; no HF rate limit (about 32 commits in 4.4 h, far under the documented hourly commit limit) |
| one star, per-star file, index read inside | 0.65 to 0.90 s (plan 0019: 0.60 s with a 190 kB index; `stars.parquet` at 63,412 rows is 2.4 MB: +0.07 to +0.3 s at 0.03 to 0.14 s per MB) |
| one star, per-star file, index in memory | 0.28 s |
| one star, DuckDB on the star's one shard file | 2.0 to 2.5 s (7 requests; plan 0019 2.36 s on a 204 MB file; a 10 MB file has fewer row groups) |
| CCD summary (`GROUP BY camera, ccd` on `stars.parquet`) | 1.3 to 1.7 s |
| filter by `tic_id` across all shards (glob, 254 footers) | 20 to 120 s (no single-file shortcut: every footer is read) |
| full scan of the flux column across all shards | 120 to 300 s (plan 0019 projected 112 s for one file; 254 footers add) |

## Decision rule (fixed before running)

**ACCEPT** the sharded design for the detector if ALL hold on the full run:

- **D1, complete.** Every one of the detector's stars has a manifest row (a `download_failed` row counts as a star
  that was tried, and is reported with its message); non-ok stars under 2 %; every shard's files are on the Hub with the
  local byte size (and SHA-256 where the Hub reports it); no shard is uploaded twice.
- **D2, bounded memory.** The highest worker peak RSS of a `shard_result` branch is at most 2 GB (a quarter of
  the 8 GB that 8 workers may use of the 32 GiB machine) and does not rise with the shard number (the last shard's peak is within
  25 % of the first shards' median).
- **D3, bounded disk.** The peak of (disk used at start minus free space during the run) is at most 5 GiB, i.e. independent of the size
  of the detector (plan 0019 projected 31.3 GiB).
- **D4, time.** Wall time at most 6 h (the prediction plus 35 %); beyond that the run is complete but the fetch rate is a decision for the owner, not a pass.
- **D5, reading.** One star from the per-star file, first read including the index, is under `CONFIG$read_one_star_target_s`
  (2 s), with the index being `stars.parquet` of the full detector; if it is over, the lean `star_index.parquet` is measured and
  the verdict names which file a reader must use.

**Compaction** (not built) is recommended if the `tic_id` filter across all shards takes more than 10 times the DuckDB read of the one
shard file the index names, AND a reader needs it (the one-star paths do not). It is a read-side finding, not a failure of D1 to D5.

**Verdict labels:** `accepted` (D1 to D5), `accepted, with a note` (D4 or D5 only fails), `rejected` (D1, D2 or D3 fails; the numbers say which).

The sector (628,730 stars, 9.9 times the detector) is extrapolated from the full-detector numbers: disk and per-worker memory are
constant by construction, fetch wall and hosted bytes scale linearly with the sector's stars, shard count (2,515) and hosted
file count (about 10,000 shard files, to be split into sub-folders by detector). Reported, not judged. What would need to change for the
sector is listed in the results.

## Reproduce

    Rscript --vanilla scripts/run_pipeline.R --project=ccd_full_smoke    # 2 shards of 50 stars (smoke)
    Rscript --vanilla scripts/run_pipeline.R --project=ccd_full          # the full detector, about 4.5 h
    Rscript --vanilla scripts/upload_shards.R --config=ccd_full          # beside the run; --dry-run lists, does not upload
    Rscript --vanilla scripts/measure_ccd_hosted.R   # per-star reads on the full prefix (shard-aware, see the results)
