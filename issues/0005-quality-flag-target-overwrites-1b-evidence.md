# Issue 0005 — The quality-flag target overwrites the stage 1b evidence, and its self-check fails at 1,000 stars

- **Status:** open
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
