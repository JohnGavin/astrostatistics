# Issue 0004 — Request plan for the 2026-11-08 refresh run of the main pipeline

- **Status:** open — plan written before any request; run follows
- **Raised:** 2026-11-08
- **Area:** main pipeline (`_targets.R`), other-years check

## Why a run is needed

Today's merges changed the code behind 57 or more targets of the main
pipeline. Several committed CSVs and four plan tables are older than the
code (CHANGELOG 2026-11-08, Known Limitations). `scripts/run_pipeline.R
--offline` on main (2026-11-08) refuses a whole run because exactly one
network target would run: `other_fetched`.

## Requests (fixed before the run)

- Service: MAST (NASA's archive of telescope data), the same QLP
  (Quick-Look Pipeline) light-curve files the target fetched before.
- `other_fetched`: 2 branches (TIC 4206066, Sectors 6 and 32), one GET of
  a FITS file each, at most 3 tries each.
- Budget: 2 requests expected, at most 6. No other network target is
  outdated (`--offline` named only this one), so no SkyBoT, JPL, Gaia,
  ExoFOP, TIC or Hugging Face request is made.
- Why it refetches: the command of `other_fetched` changed (the
  empty-plan placeholder of issue 0002), not its inputs, so the files and
  everything computed from them are expected to be unchanged.

## Checks after the run

- The run log (`plans/run_log.csv`) and the pipeline metrics record the run.
- `plans/claims_check.csv` and `plans/control_*` other-years rows: any
  change from the committed version is reported, not hidden (expected:
  none, since the files are the same).
- The full test suite on main passes with 0 skips after the run.

Done when: the run has finished, the refreshed outputs are committed, and
the request count is recorded below.
