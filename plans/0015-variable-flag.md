# 0015: flag smoothly varying stars, on the real and the flipped side alike

Status: prediction and decision rule written and committed before any code or
run (stage `1c-int`, run labels `variable-flag-*`). Tables between `BEGIN`/`END`
markers are filled by `scripts/render_plan_0015.R` from the CSVs that
`scripts/record_variable_flag.R` writes under `plans/variable_flag_*.csv` after
the run; none is typed. Issue: ISSUES.md #16; follows plans/0013-min-events.md
and plans/0014-inspect-six.md.

Result: do not adopt (the pre-written rule's first line fired); `variable_flag`
stays FALSE. See "What the results say".

## Problem

The noise cutoff is the 99th percentile of the best SNR (signal-to-noise
ratio) that BLS (box least squares, a search for repeating box-shaped dips)
finds on flipped light curves: the same star turned upside down, which has no
real dips and so is meant to measure noise. Flipping a smooth periodic wave
gives another smooth wave at the same period, so a smoothly varying star can
score highly on the flipped side as well as on the real side. Plan 0014 looked
at six stars and found five such stars, each with a flipped peak at the real
period (for TIC 317480955 the flipped peak, SNR 52.52, is stronger than the
real one and above the cutoff of 52.04). If variable stars sit at the top of
the flipped distribution they set the cutoff, and a genuine dip below it is
hidden: TIC 713222452 (2.526 d, SNR 46.8, flat-bottomed 2.5% dips, no flipped
feature) is the example. This plan measures it.

## Change (one change in this experiment)

One rule, a property of a star, computed in the same way from the stored real
and flipped search tables:

> A star is **variable** when its real rank-1 BLS peak and its flipped rank-1
> BLS peak have the same period: the flipped period divided by the real period
> is within `variable_flag_tol` (1%) of 1, of 0.5 or of 2.

Why this rule. A smooth wave flipped is a smooth wave, so the flipped search
finds its own top peak at the same period (or at half or double it, because a
wave with two equal minima per cycle folds at twice its period). A transit
flipped becomes a bump, which a search for dips does not favour, so its flipped
top peak is a noise peak at an unrelated period. The three ratios and the 1%
tolerance are the same ones the by-eye check used (`flipped_match_snr()` in
`R/inspect.R`, plan 0014 S4), so the number is not new; it is fixed here before
the run and is not tuned afterwards. Unlike S4 the rule uses rank 1 on both
sides only and no SNR condition, so it needs no second parameter.

Same footing. A flagged star is removed as a whole: its real signals leave the
list of stars compared with the cutoff, and its flipped signal leaves the
distribution the 99th percentile (type 7, as `threshold_table()`) is taken
from. The test is one pair of periods per star and is symmetric under
swapping the two sides, so the same stars are removed on both sides and
nothing is removed from one side only. The count of flagged stars is therefore
the same on each side by construction; the plan reports both counts (computed
from the real and the flipped columns separately) to show the plumbing keeps
them equal, not as evidence about the rule.

Stored data only. The real peaks are in `signals`, the flipped peaks in
`flipped_signals` (built for plan 0013, rank-1 SNR checked equal to the stored
`flipped_best_snr`). No new search runs on the sample. The one exception is the
positive control: the pipeline stored only its flipped best SNR, not its
flipped period, so one flipped search on that one star is repeated
(`flipped_signals_one()`, the same function and settings as the sample) to
apply the rule to it. Nothing else is searched.

Where it sits: a vetting step after the search. `stars`, `signals`, `events`,
`threshold`, `vetting` and `vetting_summary` are not changed; new targets and
parquet tables sit beside them (`variable_flags`, `variable_vetting`,
`variable_summary`, `control_variable`, plus the control's flipped signals).
Two settings of the existing `vet` stage: `variable_flag` (TRUE applies the
rule when the vetted columns are built, FALSE leaves every star in; default
FALSE until the evidence says otherwise) and `variable_flag_tol` (0.01). The
flags table is computed whatever `variable_flag` says, so with the setting off
the run still reports what the rule would do. Editing either setting marks only
`cfg_vet` and the vetting targets outdated.

Limits stated now. The rule misses a variable whose flipped top peak is at a
ratio other than 1, 0.5 or 2 (for example 1/3), and a variable whose flipped
rank-1 peak is not at its period. It flags by chance about 1.5% of stars with
no variability at all (three windows of width 2% in log period, over a period
range of ln(56) = 4.0), about 12 of 821; those are removed from both sides at
random, which does not bias the cutoff but could remove a genuine star (about
1.5% chance each).

## Baseline

From the committed results of plans 0010, 0013 and 0014: the cutoff
(`flipped_q99`) is 52.04 and nine of the 821 searched stars are above it.

<!-- BEGIN table:baseline -->

| tic_id | best_snr | period_d | flagged |
|---|---|---|---|
| 32829837 | 218.8 | 1.469 | TRUE |
| 180977390 | 97.51 | 0.8501 | FALSE |
| 358108279 | 71.78 | 7.2 | FALSE |
| 199754469 | 65.44 | 12.36 | FALSE |
| 140899863 | 62.34 | 0.5628 | TRUE |
| 201370911 | 59.96 | 0.6373 | TRUE |
| 766107955 | 54.48 | 0.6585 | TRUE |
| 38707720 | 53.72 | 3.348 | FALSE |
| 139670098 | 52.17 | 14.2 | FALSE |

<!-- END table:baseline -->

The stars named in the predictions: the nine above the baseline cutoff (TIC
32829837, 180977390, 358108279, 199754469, 140899863, 201370911, 766107955,
38707720, 139670098); the six of plan 0014 (317480955, 192853284, 713222452,
382266319, 271642504, 248614881); and the positive control TIC 4206066.

## Evidence the rule is a no-op when switched off

`variable_flag = FALSE` must reproduce the baseline cutoff (52.04) and the
nine stars above it exactly. This is checked in the run, not assumed.

## Prediction (written and committed before any code or run)

I have not computed the flags on any star. What I rely on is committed
evidence: for the five variables of plan 0014 the strongest flipped peak that
matches the real period (ratio 1, 0.5 or 2, 1%) has the same SNR as the star's
flipped rank-1 SNR, so those five matches are rank-1 matches. The rest is
judgement and the ranges are wide.

- V1. Switched off (`variable_flag = FALSE`) the cutoff is 52.04 and nine stars
  are above it, exactly as in the baseline.
- V2. The number of flagged stars among the 821 searched is 45, in the range 25
  to 80 (3% to 10%): about 12 by chance plus the variables.
- V3. The five variable stars of plan 0014 (317480955, 192853284, 382266319,
  271642504, 248614881) are all flagged.
- V4. The 99th percentile of the flipped rank-1 SNR over the unflagged
  searched stars (the new cutoff) is 40, in the range 33 to 48: lower than
  52.04.
- V5. At least 5 of the 10 highest flipped rank-1 SNRs belong to flagged stars:
  variable stars are what sets the top of the flipped distribution.
- V6. TIC 713222452 is not flagged and its SNR 46.79 is above the new cutoff.
- V7. Of the nine stars above 52.04, the four with real period under 1 d
  (180977390, 140899863, 201370911, 766107955), probably contact binaries and
  other smooth variables, are flagged and leave; the other five (32829837,
  358108279, 199754469, 38707720, 139670098) are not flagged and stay above the
  new cutoff. I am least sure of 32829837 (1.469 d, SNR 218.8).
- V8. The number of unflagged stars above the new cutoff is 8, in the range 6
  to 12: five that stay, TIC 713222452, and one to six more that were between
  the new and the old cutoff.
- V9. The positive control TIC 4206066 is not flagged and its verdict is still
  RECOVERED (its claimed period is its rank-2 signal; the rule looks at rank 1,
  11.13 d, SNR 8.66).
- V10. Fewer than 10% of searched stars (fewer than 83) are flagged. (Same
  event as the upper end of V2's range; it is the harm check of the decision
  rule below.)

## Decision rule (stated before any code or run)

Applied in this order; the first line that is true decides, and each case
below is excluded from the lines after it, so no run satisfies two lines.

1. **Do not adopt** (`variable_flag` stays FALSE) when any of these is true:
   V1 fails (the machinery is wrong); V9 fails (the control is flagged or its
   verdict changes); TIC 713222452 is flagged; 83 or more searched stars are
   flagged (V10 fails: the rule is removing a tenth of the sample or more).
2. **Adopt** (`variable_flag` set TRUE in `config.R`) when line 1 is false
   AND all three of these are true: the new cutoff is lower than 52.04; at
   least 5 of the 10 highest flipped rank-1 SNRs belong to flagged stars (V5);
   TIC 713222452 is above the new cutoff (V6).
3. **Ambiguous** (`variable_flag` stays FALSE) in every remaining case: line 1
   is false and at least one of the three conditions of line 2 is false.

V2, V3, V4 (its range), V7 and V8 are reported against their predictions but do
not enter the decision; failing them is recorded and explained in the results.
The tolerance is not changed after the results; if another tolerance, ratio
set or an SNR condition looks better it is proposed as a follow-up with its own
prediction.

What "adopt" changes: the `variable_vetting` and `variable_summary` tables are
built with the flagged stars removed, and the new cutoff there is the one to use
from now on. No hosted table changes (`stars`, `signals`, `events`, `threshold`,
the staged files), so no Hugging Face upload follows.

## Results

<!-- BEGIN table:headline -->

| quantity | value |
|---|---|
| variable_flag in config.R after the decision | 0 |
| tolerance (relative) | 0.01 |
| baseline cutoff (flipped q99) | 52.04 |
| new cutoff (flipped q99, flagged stars removed) | 30.87 |
| searched stars | 821 |
| stars flagged (each side) | 65 |
| stars above the baseline cutoff | 9 |
| stars above the new cutoff | 8 |
| stars above the baseline cutoff with the flag on the real side only | 5 |
| stars that leave the list | 4 |
| stars that enter the list | 3 |
| switched-off cutoff (variable_flag = FALSE) | 52.04 |
| switched-off stars above | 9 |
| TIC 713222452 best SNR | 46.79 |

<!-- END table:headline -->

### Did the prediction hold

<!-- BEGIN table:prediction -->

| id | prediction | observed | held |
|---|---|---|---|
| V1 | switched off, the cutoff and the count of stars above it equal the baseline | cutoff 52.038 vs 52.038; above 9 vs 9 | TRUE |
| V2 | 45 flagged stars among those searched (25 to 80) | 65 of 821 flagged | TRUE |
| V3 | the five variables of plan 0014 are all flagged (5 stars) | 5 of 5 flagged | TRUE |
| V4 | the new cutoff is 40 (33 to 48), below the baseline | new cutoff 30.872 vs baseline 52.038 | FALSE |
| V5 | at least 5 of the 10 highest flipped rank-1 SNRs belong to flagged stars | 4 of the 10 highest are flagged | FALSE |
| V6 | TIC 713222452 is not flagged and is above the new cutoff | flagged: yes; SNR 46.786 vs cutoff 30.872 | FALSE |
| V7 | the four short-period stars above the baseline leave (flagged); the other five stay above the new cutoff | 3 of 4 flagged, 1 still above; 4 of 5 stay above, 1 flagged | FALSE |
| V8 | 8 unflagged stars above the new cutoff (6 to 12) | 8 stars above 30.872 | TRUE |
| V9 | the positive control is not flagged and stays RECOVERED | flagged: no; verdict RECOVERED | TRUE |
| V10 | fewer than 10% of searched stars are flagged | 65 of 821 (7.9172%) | TRUE |

<!-- END table:prediction -->

### Decision, from the rule stated above

<!-- BEGIN table:decision -->

| decision | variable_flag | failed |
|---|---|---|
| do not adopt | FALSE | hero_flagged |

<!-- END table:decision -->

### The stars above the cutoff, before and after

<!-- BEGIN table:above -->

| tic_id | best_snr | flagged | period_d | above_baseline | above_new | change |
|---|---|---|---|---|---|---|
| 32829837 | 218.8 | TRUE | 1.469 | TRUE | FALSE | leaves |
| 180977390 | 97.51 | FALSE | 0.8501 | TRUE | TRUE | stays |
| 358108279 | 71.78 | FALSE | 7.2 | TRUE | TRUE | stays |
| 199754469 | 65.44 | FALSE | 12.36 | TRUE | TRUE | stays |
| 140899863 | 62.34 | TRUE | 0.5628 | TRUE | FALSE | leaves |
| 201370911 | 59.96 | TRUE | 0.6373 | TRUE | FALSE | leaves |
| 766107955 | 54.48 | TRUE | 0.6585 | TRUE | FALSE | leaves |
| 38707720 | 53.72 | FALSE | 3.348 | TRUE | TRUE | stays |
| 139670098 | 52.17 | FALSE | 14.2 | TRUE | TRUE | stays |
| 24521521 | 50.27 | FALSE | 14.19 | FALSE | TRUE | enters |
| 121504484 | 34.45 | FALSE | 14.4 | FALSE | TRUE | enters |
| 124773254 | 32.22 | FALSE | 7.202 | FALSE | TRUE | enters |

<!-- END table:above -->

### The named stars and the control

<!-- BEGIN table:named -->

| what | tic_id | flagged | period | snr | flipped_period | flipped_snr | match_factor | above_baseline | above_new |
|---|---|---|---|---|---|---|---|---|---|
| above the baseline, predicted to leave | 180977390 | FALSE | 0.8501 | 97.51 | 0.5667 | 26.87 |  | TRUE | TRUE |
| above the baseline, predicted to leave | 140899863 | TRUE | 0.5628 | 62.34 | 0.5628 | 75.01 | 1 | TRUE | FALSE |
| above the baseline, predicted to leave | 201370911 | TRUE | 0.6373 | 59.96 | 0.6377 | 65.71 | 1 | TRUE | FALSE |
| above the baseline, predicted to leave | 766107955 | TRUE | 0.6585 | 54.48 | 0.6586 | 39.43 | 1 | TRUE | FALSE |
| above the baseline, predicted to stay | 32829837 | TRUE | 1.469 | 218.8 | 0.7338 | 50.09 | 0.5 | TRUE | FALSE |
| above the baseline, predicted to stay | 358108279 | FALSE | 7.2 | 71.78 | 27.65 | 56.27 |  | TRUE | TRUE |
| above the baseline, predicted to stay | 199754469 | FALSE | 12.36 | 65.44 | 20.76 | 6.182 |  | TRUE | TRUE |
| above the baseline, predicted to stay | 38707720 | FALSE | 3.348 | 53.72 | 0.5602 | 9.893 |  | TRUE | TRUE |
| above the baseline, predicted to stay | 139670098 | FALSE | 14.2 | 52.17 | 17.78 | 15.7 |  | TRUE | TRUE |
| plan 0014 variable, predicted flagged | 317480955 | TRUE | 0.535 | 49.62 | 0.535 | 52.52 | 1 | FALSE | FALSE |
| plan 0014 variable, predicted flagged | 192853284 | TRUE | 0.9278 | 46.99 | 0.9273 | 43.19 | 1 | FALSE | FALSE |
| plan 0014 variable, predicted flagged | 382266319 | TRUE | 0.5164 | 46.26 | 0.5164 | 38.45 | 1 | FALSE | FALSE |
| plan 0014 variable, predicted flagged | 271642504 | TRUE | 0.8524 | 39.68 | 0.8525 | 38.42 | 1 | FALSE | FALSE |
| plan 0014 variable, predicted flagged | 248614881 | TRUE | 0.7087 | 39.32 | 0.7087 | 37.49 | 1 | FALSE | FALSE |
| plan 0014 real-looking dip | 713222452 | TRUE | 2.526 | 46.79 | 2.528 | 13.98 | 1 | FALSE | FALSE |
| positive control (rank-1 peak) | 4206066 | FALSE | 11.13 | 8.66 | 21.48 | 4.893 |  | FALSE | FALSE |

<!-- END table:named -->

### How the rule acts on the two sides

<!-- BEGIN table:sides -->

| quantity | value |
|---|---|
| searched stars | 821 |
| flagged (real rank-1 peak removed) | 65 |
| flagged (flipped rank-1 peak removed) | 65 |
| flagged by chance, flipped periods shuffled across stars (mean of 200) | 11.46 |
| flagged by chance, 95th percentile of the 200 shuffles | 17 |
| flagged with real period under 1 d | 44 |
| flagged with real period 1 d or over | 21 |
| flagged among the 10 highest flipped rank-1 SNRs | 4 |
| flagged among the stars above the baseline cutoff | 4 |

<!-- END table:sides -->

## What the results say

Decision: **do not adopt**; `variable_flag` stays FALSE in `config.R`. The
first line of the decision rule fired, on one condition: TIC 713222452, the one
real-looking dip, is itself flagged. The other three conditions of line 1 (V1,
V9, V10) held, so it is that star alone.

Why TIC 713222452 is flagged (`named` table). Its real rank-1 peak is at
2.5262 d and its flipped rank-1 peak at 2.5281 d, a ratio of 1.0008, so the
rule matches. The flipped peak is weak: SNR 14.0 against 46.8 on the real
side. Issue #17 said "no matching flipped feature"; plan 0014's S4 test
agreed because it also asked for a flipped SNR of at least half the real one.
This rule has no SNR condition (the plan chose that to keep one parameter and
named chance matches as its limit, not weak real-period peaks on a genuine
dip), so a weak flipped peak at the real period is enough. Why a flipped
flat-bottomed dip has any peak at its own period was not investigated.

What the other predictions did.

- Held: V1 (switched off, the cutoff is 52.04 and 9 stars are above, as in the
  baseline), V2 (66 stars flagged, above the 45 guessed but inside 25 to 80),
  V3 (all five variables of plan 0014 flagged), V8 (8 unflagged stars above the
  new cutoff), V9 (the control is not flagged and stays RECOVERED), V10 (66 of 821
  is 8.0%, under 10%).
- Failed, V4: the new cutoff is 30.88, lower than the 33 to 48 range, so the
  fall is larger than guessed.
- Failed, V5: only 4 of the 10 highest flipped rank-1 SNRs belong to flagged
  stars, not at least 5. The idea that variable stars with a matching flipped
  peak make up most of the top of the flipped distribution is not supported by
  this rule, although the cutoff does fall once they are removed. Why a removal
  of 66 stars (4 of them in the top ten) moves the 99th percentile by 21 was not
  investigated.
- Failed, V6: because TIC 713222452 is flagged. Its SNR (46.8) would be above
  the new cutoff (30.88) if it were kept; the rule itself removes it.
- Failed, V7: of the four short-period stars three are flagged and leave, but
  TIC 180977390 (0.85 d, SNR 97.5) is not flagged, because its flipped peak is
  at 0.567 d, a ratio of 0.67 that is not in the set; and of the five predicted
  to stay, TIC 32829837 (1.469 d, SNR 218.8, the one I was least sure of) is
  flagged, through the ratio 0.5 (flipped peak at 0.734 d, SNR 50.1).

Chance matching (`sides` table). Shuffling the flipped periods across stars
and matching again flags 11.1 stars on average (95th percentile 16), close to
the 12 estimated in the plan; the 66 observed are therefore mostly real
matches, not chance. 44 of the 66 have a real period under 1 d.

The two sides (`sides`, `headline`). Both sides lose the same 66 stars, as
designed; the equal counts only show the plumbing. Applying the flag to the
real side only, with the old cutoff kept, leaves 5 stars above 52.04
(`headline`); filtering both sides gives 8 above 30.88. Filtering the real
side alone would therefore have read as a smaller list, and the flipped side
is what lowers the bar.

Stars that enter (`above` table): TIC 24521521 (SNR 50.3, 14.19 d), 121504484
and 124773254 rise above the new cutoff. They were not looked at, so nothing
here says whether they are real.

Positive control. Its rank-1 peak (11.13 d, SNR 8.7) has a flipped rank-1 peak
at 21.48 d, so it is not flagged and stays RECOVERED; its claimed signal is the
rank-2 peak, which the rule does not look at. To apply the rule to it the
flipped search was run on that one star (5.1 s).

Cost and settings. `variable-flag-1` is the first run (7.8 s: the control's
flipped search and the new targets). To check the pipeline's own ON path,
`variable_flag` was set TRUE for `variable-flag-2` (3.9 s: ten vetting-side
targets reran; `fetched`, `searched` and the flipped search were skipped, as in
plan 0013) and the recorder confirmed the pipeline's `variable_summary` equals
the recomputed ON table; it was then set back to FALSE for `variable-flag-3`
(4.2 s). Timings are in `plans/run_log.csv`, stage `2-search`.

Hosting: no hosted table changed (`stars`, `signals`, `events`, `threshold`
and the staged files are untouched) and no table the dashboard reads changed,
so no Hugging Face upload and no dashboard rebuild is needed.

## Recommended next steps

- A follow-up experiment, its own prediction first, not run here: add the SNR
  condition of plan 0014's S4 (a match counts only if the flipped peak SNR is
  at least half the real SNR). From the committed `named` table it should leave
  TIC 713222452 unflagged (14.0 over 46.8 is 0.30), keep the five variables of
  plan 0014 flagged (their flipped peaks are 0.83 to 1.06 of the real SNR), and
  unflag TIC 32829837 (50.1 over 218.8 is 0.23). Whether the cutoff then still
  falls, and by how much, is the thing to predict.
- Look by eye at the three stars that enter (24521521, 121504484, 124773254)
  before any rule is adopted.

## Note (2026-11-07): `scripts/record_variable_flag.R` moved into the pipeline

Added after the sections above; nothing above was edited. The
`plans/variable_flag_*.csv` tables are now written by the target
`variable_flag_report` (`rec_variable_flag_tables()`, `R/evidence_records.R`)
and its file targets. The star ids, shuffle count, seed, percentile and top-N
the script typed are settings in `config.R`. `scripts/render_plan_0015.R` still
fills the tables above from those CSVs.

## Note (2026-11-08): `scripts/render_plan_0015.R` moved into the pipeline

Added after the sections above; nothing above was edited. The tables above are now filled by the file target `plan_0015` (`render_plan_tables()`, `R/plan_render.R`) from the `plans/variable_flag_*.csv` file targets of `variable_flag_report`. It replaces only the lines between the BEGIN/END table markers; a test checks that every other byte of the plan is written back unchanged.

## Note (2026-11-08): the tables above re-rendered on the current stored data

Added after the sections above; nothing above was edited. The pipeline run
of 2026-11-08 (run `20261108T125000Z-20c27bddf3a5`) rebuilt
`plans/variable_flag_*.csv` from the current stored tables: 65 stars flagged
(66 before) and a new cutoff of 30.87 (30.88 before). Every prediction keeps
its outcome (held or not held), and the decision is unchanged.
