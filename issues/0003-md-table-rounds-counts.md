# Issue 0003 — `md_table()` rounds whole-number counts to 4 digits

- **Status:** merged to main 2026-11-08; awaiting owner close
- **Raised:** 2026-11-03 (roborev triage, from the travel session)
- **Area:** `R/segment_compare.R`
- **Source:** roborev job 14761 (rated high) — `roborev show 14761`

## Problem

ID columns were fixed: `_id` columns now print in full
(`R/segment_compare.R:~366`). Counts and mixed `value` columns still go
through `signif(x, 4)` (`~line 372`), so any cadence total above 9999 is
printed rounded, e.g. 12345 becomes 12350.

## Suggested fix

Apply `signif()` only when a column has non-integer values
(`any(x != round(x), na.rm = TRUE)`); otherwise print it whole.

Test: a column such as `c(6, 101.665631)` keeps `6` whole; a count
column `c(12345L, 7L)` prints unchanged.

## Status 2026-11-08

Merged to main on 2026-11-08 (merge e544478, branch fix/roborev-high-findings-20261104). Awaiting the owner to close.
