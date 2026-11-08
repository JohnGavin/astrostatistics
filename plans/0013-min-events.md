# 0013: a signal counts only if it has at least N events with data

Status: prediction and decision rule written and committed before the run
(stage `1c-int`, run labels `min-events-*`). Tables between `BEGIN`/`END`
markers are filled by `scripts/render_plan_0013.R` from the CSVs that
`scripts/record_min_events.R` writes under `plans/min_events_*.csv` after the
run; none is typed. Issue: ISSUES.md #15.

## Problem

After the edge trim (plans/0010) nine stars are above the noise cutoff, the
99th percentile of the best SNR (signal-to-noise ratio) that BLS (box least
squares, a search for repeating box-shaped dips) finds on flipped light
curves, which contain no real dips and so measure noise. Two of the nine have
a rank-1 signal with a single event that has data: TIC 139670098 (just above
the cutoff) and TIC 199754469. One dip cannot show that a signal repeats, and
a single dip is the shape of a one-off artefact (a flare, a level step, a ramp
after a gap). Plan 0010 trimmed segment edges to remove edge dips; it did not
ask whether a signal repeats.

## Change (one change in this experiment)

A signal counts as a detection only if at least `min_events` of its events have
in-transit data (`n_in > 0` in the events table: at least one 10-minute bin
inside the BLS box). The proposed value is `min_events = 2`.

Why 2: two events are the least that can show repetition (a period). A higher
value would also ask for consistent spacing and depth, which is a different and
stronger test; it would be a second experiment. The value is fixed before the
run and is not tuned after seeing the results. If another value looks better
the report says so and it becomes its own experiment.

Where it sits: a vetting step AFTER the search. The real BLS search is not
rerun and the `stars`, `signals`, `events` and `threshold` tables are not
changed. New tables are added beside them (`vetting`, `vetting_summary`,
`flipped_signals`); no hosted table changes.

Same footing: the cutoff comes from flipped (null) light curves. If the rule
removes real signals, it must remove null signals by the same test before the
99th percentile is taken, or the cutoff and the stars compared with it are on
different footings. So:

- Real side: a star's vetted best SNR is the largest SNR among its rank 1 to 3
  signals that pass the rule (none passing: no value, not above any cutoff).
- Null side: the same on the flipped light curve's top three peaks (the same
  `bls_top_n` as the real search), and the vetted cutoff is the 99th
  percentile (type 7) of the vetted flipped best SNR over the stars that have
  at least one passing flipped peak. Stars with none are counted and reported.
- The pipeline stored only the flipped light curve's rank-1 SNR and period, not
  the peak's `t0` or duration, which events need. A new target repeats the
  FLIPPED search only (same function, same prepared light curve, top three
  peaks) and keeps `t0`, duration and event counts. Its rank-1 SNR must equal
  the stored `flipped_best_snr` or the target aborts (BLS is deterministic, so
  a mismatch means the two searches differ).
- `min_events` is a setting of its own stage (`vet`), so editing it marks only
  `cfg_vet` and the vetting targets outdated.

Controls: the positive control (TIC 4206066) stays in its separate targets. The
rule is applied to its signals only to check that the verdict does not change;
it never enters the cutoff.

## Evidence the rule is a no-op when switched off

`min_events = 1` must reproduce the existing cutoff and the existing count of
stars above it exactly (every signal has at least one event with data). This is
checked in the run, not assumed.

## Prediction (written and committed before the run)

Baseline, from the committed results of plan 0010 (`plans/edge_trim_headline.csv`,
`plans/edge_trim_above_new.csv`): cutoff and nine stars above it, listed in
that table.

<!-- BEGIN table:baseline -->

| tic_id | best_snr | period_d | n_events_data_rank1 |
|---|---|---|---|
| 32829837 | 218.8 | 1.469 | 19 |
| 180977390 | 97.51 | 0.8501 | 34 |
| 358108279 | 71.78 | 7.2 | 3 |
| 199754469 | 65.44 | 12.36 | 1 |
| 140899863 | 62.34 | 0.5628 | 49 |
| 201370911 | 59.96 | 0.6373 | 48 |
| 766107955 | 54.48 | 0.6585 | 44 |
| 38707720 | 53.72 | 3.348 | 8 |
| 139670098 | 52.17 | 14.2 | 1 |

<!-- END table:baseline -->

With `min_events = 2`:

- P1. The switched-off check (`min_events = 1`) reproduces the baseline cutoff
  and the baseline count of stars above it exactly.
- P2. TIC 139670098 (one event with data) leaves the list of stars above the
  cutoff.
- P3. TIC 199754469 (one event with data, period about 12.4 d) leaves the list,
  unless a lower-ranked signal that passes the rule exceeds the vetted cutoff;
  I do not expect one.
- P4. TIC 358108279 (three events with data) stays above the cutoff.
- P5. No star whose rank-1 signal has 8 or more events with data leaves the
  list (TIC 32829837, 180977390, 140899863, 201370911, 766107955, 38707720).
- P6. The vetted cutoff is lower than the baseline cutoff and not below 35.
  (Failing flipped peaks are replaced by lower, passing ones, so the 99th
  percentile can only fall or stay; a fall of more than a third would mean most
  flipped peaks are single events, which I do not expect.)
- P7. The number of stars above the vetted cutoff is 7 (range 6 to 8): the nine,
  minus the two single-event stars, plus at most one star that crosses the lower
  cutoff.
- P8. Fewer than 5% of searched stars have no passing flipped peak among the top
  three.
- P9. The positive control stays RECOVERED, at rank 2, with at least 2 events
  with data (it had 10 in plan 0011), so the rule does not change its verdict.
- P10. Footing: applying the rule to the real side only and keeping the baseline
  cutoff leaves the same stars above as applying it to both sides (the cutoff
  change moves no star across it).

## Decision rule (stated before the run)

- Add the rule (leave `min_events = 2` in `config.R`) if P1, P2, P3, P4, P5 and
  P9 hold and P8 holds (so the null cutoff is not built from a thin sample).
- Do not add the rule (set `min_events = 1`, which is a no-op) if any of P1, P4,
  P5, P8 or P9 fails: a switched-off check that disagrees means the machinery is
  wrong; losing a repeating star, the control or most of the null sample is
  harmful.
- If only P2, P3, P6, P7 or P10 fail the result is ambiguous: report it, and set
  `min_events = 1`, because an unexplained effect is not evidence for the rule.
- Either outcome is a valid result for ISSUES.md #15.

## Results

<!-- BEGIN table:headline -->

| quantity | value |
|---|---|
| min_events proposed | 2 |
| min_events in config.R after the decision | 1 |
| baseline cutoff (flipped q99) | 52.04 |
| vetted cutoff (flipped q99, rule on both sides) | 38.57 |
| stars above the baseline cutoff | 9 |
| stars above the vetted cutoff | 14 |
| stars above the baseline cutoff with the rule on the real side only | 7 |
| stars that leave the list | 1 |
| stars that enter the list | 6 |
| searched stars | 821 |
| stars with no passing flipped peak | 33 |
| switched-off cutoff (min_events = 1) | 52.04 |
| switched-off stars above | 9 |

<!-- END table:headline -->

### Did the prediction hold

<!-- BEGIN table:prediction -->

| id | prediction | observed | held |
|---|---|---|---|
| P1 | min_events = 1 reproduces the baseline cutoff and the count of stars above it | cutoff 52.038 vs 52.038; above 9 vs 9 | TRUE |
| P2 | TIC 139670098 leaves the list | above after the rule: yes | FALSE |
| P3 | TIC 199754469 leaves the list | above after the rule: no | TRUE |
| P4 | TIC 358108279 stays above the cutoff | above after the rule: yes | TRUE |
| P5 | no star whose rank-1 signal has 8 or more events with data leaves the list | 6 such stars above before; 6 still above | TRUE |
| P6 | the vetted cutoff is lower than the baseline cutoff and not below 35 | vetted cutoff 38.575 vs baseline 52.038 | TRUE |
| P7 | 7 stars (range 6 to 8) are above the vetted cutoff | 14 stars above 38.575 | FALSE |
| P8 | fewer than 5% of searched stars have no passing flipped peak | 33 of 821 (4.0195%) | TRUE |
| P9 | the positive control stays RECOVERED at rank 2 with at least 2 events with data | RECOVERED, rank 2, 10 events with data | TRUE |
| P10 | rule on the real side only (baseline cutoff) leaves the same stars above as both sides | 7 stars above 52.038 vs 14 above 38.575; same set: no | FALSE |

<!-- END table:prediction -->

### Decision, from the rule stated above

<!-- BEGIN table:decision -->

| decision | min_events | failed |
|---|---|---|
| ambiguous | 1 | P2, P7, P10 |

<!-- END table:decision -->

### The stars above the cutoff, before and after

<!-- BEGIN table:above -->

| tic_id | best_snr | best_snr_vetted | n_events_data_rank1 | above_baseline | above_vetted | change |
|---|---|---|---|---|---|---|
| 32829837 | 218.8 | 218.8 | 19 | TRUE | TRUE | stays |
| 180977390 | 97.51 | 97.51 | 34 | TRUE | TRUE | stays |
| 358108279 | 71.78 | 71.78 | 3 | TRUE | TRUE | stays |
| 199754469 | 65.44 |  | 1 | TRUE | FALSE | leaves |
| 140899863 | 62.34 | 62.34 | 49 | TRUE | TRUE | stays |
| 201370911 | 59.96 | 59.96 | 48 | TRUE | TRUE | stays |
| 766107955 | 54.48 | 54.48 | 44 | TRUE | TRUE | stays |
| 38707720 | 53.72 | 53.72 | 8 | TRUE | TRUE | stays |
| 139670098 | 52.17 | 47.55 | 1 | TRUE | TRUE | stays |
| 317480955 | 49.62 | 49.62 | 55 | FALSE | TRUE | enters |
| 192853284 | 46.99 | 46.99 | 33 | FALSE | TRUE | enters |
| 713222452 | 46.79 | 46.79 | 11 | FALSE | TRUE | enters |
| 382266319 | 46.26 | 46.26 | 55 | FALSE | TRUE | enters |
| 271642504 | 39.68 | 39.68 | 34 | FALSE | TRUE | enters |
| 248614881 | 39.32 | 39.32 | 40 | FALSE | TRUE | enters |

<!-- END table:above -->

### The two named stars and the control

<!-- BEGIN table:named -->

| what | tic_id | rank | period | snr | n_events_data | passes_rule |
|---|---|---|---|---|---|---|
| single-event star (leaves, predicted) | 139670098 | 1 | 14.2 | 52.17 | 1 | FALSE |
| single-event star (leaves, predicted) | 139670098 | 2 | 14.52 | 52.17 | 1 | FALSE |
| single-event star (leaves, predicted) | 139670098 | 3 | 15.35 | 47.55 | 2 | TRUE |
| single-event star (leaves, predicted) | 199754469 | 1 | 12.36 | 65.44 | 1 | FALSE |
| single-event star (leaves, predicted) | 199754469 | 2 | 12.62 | 65.44 | 1 | FALSE |
| single-event star (leaves, predicted) | 199754469 | 3 | 12.88 | 65.44 | 1 | FALSE |
| three-event star (stays, predicted) | 358108279 | 1 | 7.2 | 71.78 | 3 | TRUE |
| three-event star (stays, predicted) | 358108279 | 2 | 22.57 | 65.12 | 2 | TRUE |
| three-event star (stays, predicted) | 358108279 | 3 | 20.5 | 59.67 | 2 | TRUE |
| positive control | 4206066 | 1 | 11.13 | 8.66 |  |  |
| positive control | 4206066 | 2 | 3.182 | 7.999 | 10 | TRUE |
| positive control | 4206066 | 3 | 5.304 | 6.962 |  |  |

<!-- END table:named -->

### How the rule acts on the two sides

<!-- BEGIN table:sides -->

| quantity | value |
|---|---|
| flipped rank-1 peaks | 821 |
| flipped rank-1 peaks failing the rule | 37 |
| flipped rank-1 failing, among the 10 highest | 4 |
| real rank-1 signals (all searched stars) | 821 |
| real rank-1 signals failing the rule | 37 |
| real rank-1 failing, among stars above the baseline cutoff | 2 |

<!-- END table:sides -->

## What the results say

Decision: ambiguous, so `min_events` stays at 1 (no rule) in `config.R`.

Reading the decision rule. The rule written before the run has two bullets
that overlap when the only failed predictions are P6, P7 or P10: the first says
add if P1 to P5, P8 and P9 hold; the third says an effect that fails only
P2, P3, P6, P7 or P10 is ambiguous. P7 and P10 failed and everything else
held, so both bullets apply. I read it conservatively (an effect nobody
predicted is not evidence for the rule, which is the third bullet's own
reason), after seeing the results and before changing `config.R`. Read
literally, the first bullet alone would have said add. `min_events_decision()`
in `R/vetting_report.R` now applies the conservative reading and its test
covers the overlap. The owner can overrule it by setting `min_events = 2L`; only
the vetting targets rerun (`cfg_vet`, `vetting`, `vetting_summary`, the
control check and their files).

What worked, as predicted (prediction table): the switched-off check
reproduces the old cutoff and count exactly (P1), so the machinery adds
nothing when off; both single-event stars leave (P2, P3); the three-event star
and the stars with many events stay (P4, P5); the positive control stays
RECOVERED at rank 2 with several events with data (P9); few searched stars
have no passing flipped peak (P8); the vetted cutoff is lower (P6).

What did not (P7, P10): the vetted cutoff fell far enough that more stars rise
above it than leave (`headline`: stars that enter versus leave). The entering
stars have many events with data (`above`, column `n_events_data_rank1`), so the
rule did not remove them; they were simply below the old cutoff, and the old
cutoff was set in part by flipped peaks that are themselves single events
(`sides`: flipped rank-1 peaks failing the rule, including among the ten
highest). My reasoning for P6 ("the cutoff can only fall or stay") ignored that
dropping a star with no passing flipped peak can move a quantile either way;
the unit test that checked it failed once for that reason (commit body). Why
the entering stars sit between the two cutoffs was not investigated: they could
be real, or periodic systematics that the old cutoff happened to hide. Nothing
here says which.

The real-side-only variant (rule on real signals, old cutoff kept;
`headline`) is shown for comparison. It would not be on the same footing as
its cutoff, which is the point of the plan, so it is not a candidate.

Not tried, by design: another N. N = 3 would keep the three-event star by one
event and N = 4 would lose it; either is its own experiment with its own
prediction.

Cost: the flipped search had to be repeated for the events (the search stored
only its rank-1 SNR and period). Timings are in `plans/run_log.csv` under stage
`2-search`, run `min-events-1`; the second run, `min-events-2`, changed only
`min_events` and reran seven vetting targets (the setting isolation of #10
held: `fetched`, `searched` and the flipped search were skipped).

Hosting: no hosted table changed (`stars`, `signals`, `events`, `threshold` and
the staged files are untouched), so no Hugging Face upload is needed.

## Recommended next steps

- By eye: look at the stars that enter the list at the vetted cutoff
  (`artefact_flags()` in `R/segment_compare.R` gives the edge and level-step
  flags) before deciding whether the vetted cutoff finds real signals or
  hides systematics.
- If the rule is wanted, decide the reading of the overlap above and set
  `min_events = 2L`; add vetted columns to the `stars` and `signals` tables only
  then (that change would need a dashboard rebuild and an upload).

## Correction (roborev 14850), 2026-11-02

Review job 14850 found two defects in the evidence tables written by
`scripts/record_min_events.R`. The plan's prose, predictions and decision above
are unchanged; only the committed CSVs were regenerated.

- `plans/min_events_above.csv`: the before/after table took its vetted cutoff
  from the stored summary of the configured `min_events` (by then 1, rule off,
  cutoff 52.04) instead of the N = 2 summary (cutoff 38.57). It had 9 rows and no
  'enters' row. It now has 15 rows: 7 stays, 2 leaves, 6 enters, which matches
  the headline (6 stars enter). The `above` table printed in the Results section
  of this plan was rendered from the old CSV and is not rewritten; read
  `plans/min_events_above.csv` for the current list.
- `plans/min_events_named.csv`: control ranks 1 and 3 of TIC 4206066 have no rows
  in `control_events` (it holds only the reported signal's transits), so they had
  been written as `n_events_data = 0`, `passes_rule = FALSE`. They are now empty
  (NA, not computed). Rank 2 (10 events, passes) is unchanged.

No prediction (P1 to P10) or the decision depends on either table, so the
decision is unchanged. Code: `vetting_above_table()` and
`control_named_signals()` in `R/vetting_report.R`, with tests.

## Note (2026-11-08): `scripts/record_min_events.R` and `scripts/render_plan_0013.R` moved into the pipeline

Added after the sections above; nothing above was edited. The `plans/min_events_*.csv` tables are now written by the target `min_events_report` (`rec_min_events_tables()`, `R/evidence_records.R`) and its file targets `out_min_events_report_<table>`. The proposed value of `min_events` and the stars the prediction names are settings in `config.R` (`min_events_proposed`, `min_events_single`, `min_events_stays`). The tables of this plan are filled by the file target `plan_0013` (`render_plan_tables()`, `R/plan_render.R`), which replaces only the lines between the BEGIN/END table markers. On the data of 2026-11-08 the old script and the new function wrote the same seven CSVs byte for byte.

## Note (2026-11-08): the tables above re-rendered on the current stored data

Added after the sections above; nothing above was edited. The pipeline run
of 2026-11-08 (run `20261108T125000Z-20c27bddf3a5`, stage label
`refresh-20261108`) rebuilt `plans/min_events_*.csv` from the stored tables,
which were rebuilt after this plan's run. On that data one outcome changed:
P2 (TIC 139670098 leaves the list) no longer holds: the star stays above the
vetted cutoff, so 14 stars are above it (13 before) and 1 leaves (2 before).
The decision by the rule is unchanged: ambiguous, min_events 1 (failed: P2,
P7, P10). The prose written after the first run describes that run; the
tables between the markers now show the current data.
