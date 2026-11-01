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

Not yet run.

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

Not yet run.

<!-- END table:headline -->

### Did the prediction hold

<!-- BEGIN table:prediction -->

Not yet run.

<!-- END table:prediction -->

### The stars above the cutoff, before and after

<!-- BEGIN table:above -->

Not yet run.

<!-- END table:above -->

### The two named stars and the control

<!-- BEGIN table:named -->

Not yet run.

<!-- END table:named -->

## What the results say

Not yet run.
