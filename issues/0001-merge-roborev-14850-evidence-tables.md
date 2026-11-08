# Issue 0001 — Merge the fix for roborev 14850 (min-events cutoff)

- **Status:** merged to main 2026-11-08; awaiting owner close
- **Raised:** 2026-11-03 (roborev triage, from the travel session)
- **Area:** plan 0013 (min events) evidence tables
- **Source:** roborev job 14850 (rated high) — `roborev show 14850`

## Problem

`scripts/record_min_events.R` builds its tables with the cutoff that has
been switched off (`vet_cut`), so the evidence tables never show any
"enters" rows. On `main` this is still at lines 42, 71 and 75.

## Fix already written

Branch `fix/roborev-14850-evidence-tables`, commits `d847183` and
`fa20dab`. The owner's comment on 2 Nov says it is waiting to be merged.

## To close

1. Owner says "merge" for `fix/roborev-14850-evidence-tables`.
2. Re-run the min-events stage and confirm `plans/min_events_*.csv` now
   contain "enters" rows.
3. `roborev comment 14850 "<merge SHA>"`, then `roborev close 14850`.

## Status 2026-11-08

Merged to main on 2026-11-08 (merge 098f300, branch fix/roborev-14850-evidence-tables). Awaiting the owner to close. Left to do before closing: re-run the min-events stage and confirm plans/min_events_*.csv contain "enters" rows, then roborev comment and close 14850.
