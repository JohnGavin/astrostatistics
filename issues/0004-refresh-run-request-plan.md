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

## Result (2026-11-08, after the run)

Run `20261108T125000Z-20c27bddf3a5` (stage label `refresh-20261108`): 74
targets built, 0 errored, 112 s. `other_fetched` built 2 branches in 1.0 s
and 1.2 s with no error: 2 MAST requests, within the budget (2 expected, at
most 6). `plans/claims_check.csv`, the other-years rows and
`plans/transit_*.csv` came out identical to the committed files.

Changed and committed: `plans/eb_vetting_checks.csv` (130 rows, 0 outcomes
changed: reason text only), `plans/min_events_*.csv` (P2 no longer holds;
note in plan 0013), `plans/variable_flag_*.csv` (65 flagged, 66 before;
note in plan 0015), the plan tables of 0011, 0013, 0015 and 0023,
`glossary/examples.json`, the run log and metrics.

Not committed: `plans/quality_flag_findings.csv` and
`plans/quality_flag_by_camera.csv`. The new target overwrote the stage 1b
evidence (100 stars, cited in plan 0007) with 1,000-star results: see issue
0005.
