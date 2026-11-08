# Issue 0002 — Empty other-years plan crashes the pipeline

- **Status:** merged to main 2026-11-08; awaiting owner close
- **Raised:** 2026-11-03 (roborev triage, from the travel session)
- **Area:** other-years check (`R/other_years.R`, `_targets.R`)
- **Source:** roborev job 14931 (rated high) — `roborev show 14931`

## Problem

`other_years_plan()` returns an empty tibble when the MAST (NASA's
archive of telescope data) query fails, and also when MAST lists no QLP
(Quick-Look Pipeline) sector for the claimed years. `_targets.R`
branches with `map()` over `other_tic` / `other_sector`, and targets
stops with "cannot branch over empty target". So the run errors on the
exact paths that `other_years_table()` is written to report as
INDETERMINATE with a reason. `claims_check` and everything downstream
then fail to build.

Easy to reach: a MAST timeout, or a star with no QLP light curve in
2018 or 2020.

Not run to confirm: the "cannot branch" error comes from the review;
the code shape was checked on `main` (tip 1288764) on 2026-11-03.

## Suggested fix

Keep a one-row placeholder (sector NA) that `fetch_reduce_sector()` and
`search_one()` turn into a no-op status, then drop it in
`other_years_sector_rows()`. Or do the fetch and search in one
non-branched target that `lapply()`s over the plan.

Test: a zero-row plan gives INDETERMINATE rows, not an error.

## Also in the same review (lower severity)

- Medium: `other_years_run_log_rows()` is never called, so this stage
  logs no timings or file sizes to `plans/run_log.csv`.
- Low: `fetch_prereg_radius()` (`R/prereg.R:~171`) still errors on
  odd record shapes instead of returning `bad_reply`.
- Low: `parse_mast_sectors()` can yield NA sectors, which add an all-NA
  row to the plan; filter `!is.na(s$sector)`.

## Status 2026-11-08

Merged to main on 2026-11-08 (merge e544478, branch fix/roborev-high-findings-20261104). Awaiting the owner to close.
