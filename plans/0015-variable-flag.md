# 0015: flag smoothly varying stars, on the real and the flipped side alike

Status: prediction and decision rule written and committed before any code or
run (stage `1c-int`, run labels `variable-flag-*`). Tables between `BEGIN`/`END`
markers are filled by `scripts/render_plan_0015.R` from the CSVs that
`scripts/record_variable_flag.R` writes under `plans/variable_flag_*.csv` after
the run; none is typed. Issue: ISSUES.md #16; follows plans/0013-min-events.md
and plans/0014-inspect-six.md.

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

Not yet run.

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

Not yet run.

<!-- END table:headline -->

### Did the prediction hold

<!-- BEGIN table:prediction -->

Not yet run.

<!-- END table:prediction -->

### Decision, from the rule stated above

<!-- BEGIN table:decision -->

Not yet run.

<!-- END table:decision -->

### The stars above the cutoff, before and after

<!-- BEGIN table:above -->

Not yet run.

<!-- END table:above -->

### The named stars and the control

<!-- BEGIN table:named -->

Not yet run.

<!-- END table:named -->

### How the rule acts on the two sides

<!-- BEGIN table:sides -->

Not yet run.

<!-- END table:sides -->

## What the results say

Not yet run.
