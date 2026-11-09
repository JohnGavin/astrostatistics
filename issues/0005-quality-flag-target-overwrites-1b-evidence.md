# Issue 0005 — The quality-flag target overwrites the stage 1b evidence, and its self-check fails at 1,000 stars

- **Status:** CLOSED by the owner 2026-11-09
- **Raised:** 2026-11-08 (refresh run, issue 0004)
- **Area:** `rec_quality_flag_tables()` (`R/evidence_records.R`), target `quality_flag_findings`, plan 0007 (Stage 1b fix 3)

## Problem

1. `plans/quality_flag_findings.csv` and `plans/quality_flag_by_camera.csv`
   are the stage 1b evidence: 100 stars, 2,416,335 rows, quoted in plan
   0007. The former `scripts/flag_findings.R` wrote them once on the 1b
   data. Since 2026-11-08 the target `quality_flag_findings` rewrites the
   same paths from whatever is stored now (1,000 stars, 24,163,536 rows), so
   every run overwrites frozen evidence (the same defect as #23). The
   refresh run did this; the two files were restored and not committed.
2. On the 1,000-star data the built-in check
   `rows_flagged_minus_quality_bits` (flagged rows per item minus the
   independent per-bit accounting made at fetch time) is 5,481,797 for
   `nonfinite_q0`, not 0. Plan 0007 reports it as 0 for all four items at
   stage 1b. The other three items (bits 29, 30, 11) are still 0. Not yet
   diagnosed: whether the two counts define "non-finite with QUALITY 0"
   differently at 1c (for example rows dropped or masked after the fetch),
   or whether one count is wrong.

## Fix wanted

- The target writes to stage-named files (for example
  `plans/quality_flag_findings_<stage>.csv`), path from `config.R`; the 1b
  files stay frozen and a test fails if a target's output path equals a
  committed evidence file that a plan quotes as a past stage.
- Diagnose the `nonfinite_q0` difference with a query that could falsify
  each explanation, before changing either count.

Done when: a pipeline run leaves the 1b files untouched, and the 1c check
is 0 or its difference is explained and recorded.

## Note (2026-11-08): the nonfinite_q0 difference is a parquet round-trip fault in the stored `finite` column; the target's output is now stage-named

Added after the sections above; nothing above was edited.

**Part 1 (overwrite) is fixed on branch `qflag-stage`.** The target writes
`plans/quality_flag_findings_<stage>.csv` and `plans/quality_flag_by_camera_<stage>.csv`
(now `..._1c.csv`); the stage name is `quality_flag_stage` in `config.R` (group
`quality_findings`). `FROZEN_EVIDENCE` in `config.R` lists the two 1b files, and
`tests/testthat/test-frozen-evidence.R` fails if any target built with `rec_path()` writes to a
listed path (made red once on purpose: output pointed back at the 1b names, 3 failures; restored,
green). A run no longer touches the 1b files. The `_1c.csv` files are not yet written: that needs
a pipeline run, which this branch did not do.

**Part 2 (diagnosis).** Data read: main checkout `data/*.parquet` and `_targets` store, read-only.
The difference reproduces exactly: findings count 8,137,883 minus per-bit accounting 2,656,086
= 5,481,797.

| # | Hypothesis | Query that would falsify it | Result |
|---|---|---|---|
| H1 | The two counts define "non-finite with QUALITY 0" differently | Compare the two expressions: `quality_accounting()` uses `valid & q == 0 & !rows_finite(time, flux, flux_err)`; the findings use `quality_valid(q) & q == 0 & !finite` with `finite = rows_finite(...)` stored at fetch | Same expression. REFUTED as a definition difference. |
| H2 | Different stars or rows behind the two tables | Star sets, row totals, per-star totals | Both 1,000 stars (setdiff 0 both ways); `rows_total` sum 24,163,536 = `nrow(quality_cadences)`; per-star row totals differ in 0 stars. REFUTED. |
| H3 | Rows were dropped or masked after the fetch | Compare `cadences.parquet` (kept rows) with accounting `rows_kept` | `cadences.parquet` has 9,908,365 rows, all QUALITY 0, equal to accounting `rows_kept` 9,908,365; `quality_bits` and the findings' `q == 0` rows (12,564,451) agree (9,908,365 + 2,656,086). REFUTED: the accounting is internally consistent. |
| H4 | The stored `finite` column of `quality_cadences.parquet` differs from the `quality_cadences` target in the store | Compare the file with `tar_read(quality_cadences)` | CONFIRMED. Store object: `finite` TRUE 19,043,074; QUALITY 0 and finite 9,908,365 (= accounting). File: `finite` TRUE 8,509,290; QUALITY 0 and finite 4,426,568. `time`, `quality`, `orbit`, `cadenceno` are identical in all 24,163,536 rows; `finite` differs in 12,500,790 rows. 603 of 1,000 stars differ between the two counts (for example TIC 349519894: store 24,162 finite of 24,165, file 2,443). |
| H5 | The parquet write or read loses the logical column | Round-trip the store column through `nanoparquet` | CONFIRMED. The current writer (`write_parquet_file()`) on the store object returns `finite` TRUE 8,509,290 (input 19,043,074). The same column cut to its first 1e6 rows round-trips exactly (770,264 / 770,264). A synthetic random logical of 1e6 values round-trips exactly; one of 24,163,536 values does not (12,084,297 in, 7,082,824 out). A fresh copy of the store column gave 15,178,281 on another write, so the loss is not even the same each time. nanoparquet 0.4.3. |

Conclusion: not a definition difference and not rows dropped after the fetch. The stored
`finite` BOOLEAN column of the 24-million-row `quality_cadences.parquet` is corrupted by the
nanoparquet 0.4.3 write or read at that size (fine at 1e6 rows, which is why stage 1b, 2.4
million rows, reported 0). Both the accounting (`quality_bits`) and the store object are
right; the findings read the corrupted file, so the findings' `nonfinite_q0` rows (8,137,883) and
every other number in those tables that depends on `finite` are suspect at 1,000 stars. The
bit 29/30/11 items do not use `finite`, which is why their checks are still 0. Not yet
falsified: whether the fault is in the write or in the read (the row-count threshold between
1e6 and 24e6 was not searched).

**Fix to decide (not applied, the owner decides):** store `finite` as an integer column
(0/1, through `as_whole_integer()` or a `finite` entry in `WHOLE_NUMBER_TYPES`) or write the
file in row groups, then re-run the `quality_cadences_file` and `quality_flag_findings`
targets; add a test that round-trips a logical column of at least 24 million rows (or a check
in `write_parquet_file()` that reads the file back and compares the sum of each logical column).
Any other 24-million-row table with a logical column (grep the `*_file` targets) should be
checked the same way. Neither count's definition was changed.

## Note (2026-11-08, later): `finite` stored as integer; the writer checks logical columns

Added after the sections above; nothing above was edited.

Premise confirmed: nothing in the repository guarded a logical column on write. Orchestrator
measurements: logical columns round-trip wrongly above about 8e6 rows (n=8e6: 0 wrong; 16e6:
6,251,257 wrong; 24,163,536: 10,834,332 wrong), integer columns at every size. The wrong values
come back as NA, not as flipped bits.

Fix (branch `qflag-stage`):
- `finite` in `quality_cadences` is a 0/1 integer: `as.integer(rows_finite(...))` in `R/fetch.R` and
  `R/other_years.R`. Its one consumer, `rec_quality_flag_tables()` in `R/evidence_records.R`, reads
  it with `!as.logical(qc$finite)`, so the logic is unchanged. It is not in `WHOLE_NUMBER_TYPES`
  (that table is for ids and also drives the hosted-file casts and a snapshot).
- `write_parquet_file()` reads every logical column back after writing and compares it with what it wrote
  (`check_logical_round_trip()`, `R/tables.R`). On any mismatch it deletes the file and stops, naming the
  column and the number of wrong values. This was chosen over refusing logical columns: the other 30 or so
  logical columns (calibration, controls, eb_stars, followup, variable_flags and others) are all at most
  1,123 rows, below the size where the fault appears, and converting them would touch hundreds of consumers
  and the hosted BOOLEAN schema for no gain. If one of them ever grows past the threshold, the check stops
  the write.
- Tests: `tests/testthat/test-parquet-logical.R` (16e6-row logical column is refused; the integer form
  round-trips with the identical TRUE count; the check stops on a file that differs), and an integer-type
  assertion in `test-other-years.R`.

Historical `data/runs/*/quality_cadences.parquet` files written before this carry a corrupted `finite`
column and are left in place. The 1c quality-flag numbers (`plans/quality_flag_*_1c.csv`) must be
regenerated by a pipeline run; no pipeline was run for this change.

## Note (2026-11-08, result of the pipeline run)

Added after the sections above; nothing above was edited. Run `20261108T201334Z-23ea48de95c1` (`scripts/run_pipeline.R --offline` on main `23ea48d`): 58 targets built, 0 errored, no network target ran.

- The 1b files are untouched: the sha256 of `plans/quality_flag_findings.csv` and `plans/quality_flag_by_camera.csv` was the same before and after the run.
- The 1c files are new: `plans/quality_flag_findings_1c.csv` and `plans/quality_flag_by_camera_1c.csv`.
- At 1,000 stars `rows_flagged_minus_quality_bits` is 0 for `nonfinite_q0` (it was 5,481,797), and still 0 for bits 29, 30 and 11. `nonfinite_q0` `rows_flagged` is 2,656,086 of 24,163,536 rows, in 255 stars; this equals the per-bit accounting reproduced in the diagnosis note.

Both "Done when" conditions hold. Awaiting the owner's close.
