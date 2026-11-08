# 0025: a sector epoch for a sector with too few timed transits, a settled cycle count, and a negative control that must be scored

Written and committed before any code for it exists and before any stacked
epoch, any ephemeris with a stacked epoch, or any placebo score was computed
(this file, first commit of the branch `timing-sector6`). Issue: ISSUES.md #26,
rows B (hold-out) and C (timing), the gap left by plans/0024-transit-timing.md.
Plan 0024 stays as it is; this plan adds rules, so it is a new plan, as 0024's
own Limits and ISSUES.md #26 said it must be. Nothing in 0024's pre-registered
text is edited.

## Question

Plan 0024 timed each predicted transit of TIC 4206066 (claimed period 3.18 d)
on its own. Sector 98 gave 7 timed transits, Sector 32 gave 5, Sector 6 gave 1.
Every hold-out was INDETERMINATE because no ephemeris could use a sector with one
timed transit. The Sector 32 + 98 period is about 3.177 d with the cycle count
between 2020 and 2026 unsettled (neighbouring cycle counts differ by about
0.005 d in period). The negative control never reached the scoring step, so it
could not have gone red.

Can three changes close this as far as the data allow?

1. A sector whose single transits are too weak to time one by one contributes
   one **sector epoch**: the common mid-time shift of all its covered predicted
   transits at once (a stacked fit), with its own injection-calibrated
   uncertainty.
2. The cycle count between sectors counts as **settled** only when the best
   count beats the next by a stated margin after the times' own scatter is taken
   into account; a hold-out can FAIL only on a settled count.
3. The negative control is **scored** in every one of its hold-outs, and a check
   FAILS (the pipeline stops) if any of them is not scored.

The answer may be "the data cannot settle it": that is an outcome, written as
INDETERMINATE with its reason, never as FAIL.

## Data

No new fetch. Inputs are targets that exist: `timing_prepared` (the three
prepared sectors of plan 0024), `timing_result` (plan 0024's four tables, read
for the per-transit times of the sectors that have enough), `control_claims`,
`cfg_timing` (plan 0024's settings, all unchanged) and the new
`cfg_timing_epoch`. 0024's tables are inputs, not outputs: this stage does not
write to any `plans/transit_*.csv` file; its files are
`plans/transit_epoch_{stacks,ephemeris,holdout,matches,negative}.csv`.

## Diagnosis (read before this plan was written)

Read from main's targets store (`tar_read`, read only), plus 0024's committed
`plans/transit_times.csv`. No new timing code ran.

Why Sector 6 has one timed transit. Sector 6 is the 1800 s product (bin width
30 min = 0.021 d, wider than the 0.030 d box). Its seed (BLS row at the
claimed period): P 3.157 d, duration 0.030 d, depth 471 ppm; per-bin scatter
208 ppm. It has 6 predicted transits (k = 0..5):

| k | in data (points in window) | 0024 status | 0024 delta chi-squared | covers |
|---|---|---|---|---|
| 0 | 39 | no_dip | 2.9 | window 1.00, box 1.00 |
| 1 | 38 | timed | 26 | 0.99, 1.00 |
| 2 | 2 | not_covered | | window 0.05 (a gap), box 0 |
| 3 | 36 | no_dip | 3.4 | 0.94, 1.00 |
| 4 | 36 | not_covered | | window 0.94, box 0.63 (under 0.8) |
| 5 | 33 | no_dip | 3.4 | 0.84, 1.00 |

So: 2 of 6 are excluded by the cover rule (a data gap and a box half-observed;
a limit of the data); 3 of the 4 covered ones fail `timing_min_dchi2` = 4 with
delta chi-squared 2.9 to 3.4. Cause: the signal in one Sector 6 window is
marginal for the rule. The model-expected delta chi-squared of one window with a
perfectly centred box, from the seed depth, duration, bin width and scatter
alone (sum of (depth x overlap)^2 / sigma^2 over its points; this is a
sensitivity calculation, not a fit), is 5.8, 5.6, 6.1 and 5.8 for k = 0, 1, 3, 5
(4.2 for the half-covered k = 4): about 1.5 above the single-transit bar of 4,
so noise alone moves roughly half of such windows below it. The same
calculation for Sector 32 gives about 6.2 per window and for Sector 98 12.5, so
those sectors time more of theirs. The four well-covered Sector 6 windows add to
23.3 when stacked.

Why the negative control never reached scoring. A hold-out is scored only if
the fit sectors have at least `timing_min_sector_times` (3) timed transits each
and the held-out sector at least `timing_min_holdout_times` (2). In the flipped
and shifted variants the timed counts per sector were 1, 3, 5 (flipped: sectors
6, 32, 98) and 3, 1, 3 (shifted), so every one of the six hold-outs failed one
of those counts (reasons in 0024's holdout table: "1 timed transits in the
held-out sector" or "ephemeris not fitted: fewer than 3 timed transits"). Whether
a placebo hold-out was scored thus depended on how many noise dips happened to
pass a gate, not on anything the control is meant to test.

This diagnosis informs the design below. It is not used as a result: the new
rules are applied for the first time after this commit. I have seen 0024's
per-window delta chi-squared of Sector 6 (the table above), so the rule below
for the stack is fixed from the signal-to-noise arithmetic, not from any stacked
fit, and its threshold would be the same had the three windows scored 1.0.

## Method

Settings are keys of `config.R`, stage `timing_epoch` (`cfg_timing_epoch`,
prefix `epoch_`); plan 0024's `timing_*` settings keep their meaning and values
(`cfg_timing`, passed as a second argument). Every rule applies to every sector
and to every variant (`real`, `flipped`, `shifted`, as in 0024 step 7) in the
same way.

### Rule 1: the entry of a sector

A sector's entry for a variant is, in this order:

- **per_transit** if 0024's times table for that variant and sector has at least
  `timing_min_sector_times` transits with status `timed`: its timed transits,
  unchanged (it needs no stack);
- **stacked** if not, and Rule 2 gives status `stacked`: one time (the sector
  epoch);
- **none** otherwise (the status of the stack is the reason).

### Rule 2: the stacked fit of a sector

Seed ephemeris, window half-width `timing_window_d`, grid step `timing_step_d`,
box depth and duration fixed from the sector's seed, point width, weights and the
free baseline per window: exactly as 0024 step 2. The predicted centres are
c_k = t0_s + k P_s, as in 0024 step 1 (for a variant, as moved by 0024's
variant rule). A predicted transit is **covered** when it passes 0024's cover
rule (window cover at least `timing_min_window_cover` and box cover at least
`timing_min_box_cover`). With the covered transits k in K, one shift delta is
searched on the grid over +/- `timing_window_d`: the model of window k is the
box at c_k + delta, and chi-squared(delta) is the sum over the windows of their
chi-squared (each with its own free baseline). The best delta is refined by a
parabola as in 0024. delta chi-squared is the sum of the windows' constant-baseline
chi-squared minus chi-squared at the best delta. Status, in this order, the first
that fails:

1. `not_covered`: fewer than `epoch_min_windows` covered transits;
2. `no_dip`: delta chi-squared below `epoch_min_dchi2`;
3. `at_window_edge`: the best delta is within two grid steps of the end of the grid;
4. `calibration_failed`: fewer than `timing_min_inject_accept` of the injection
   trials of Rule 3 were accepted by rules 1 to 3;
5. `sigma_too_large`: the calibrated uncertainty is above `timing_sigma_max_d`;
6. otherwise `stacked`.

The sector epoch is the time c_(k_ref) + delta of the reference transit
k_ref = round(mean of k over K), the transit nearest the middle of the covered
ones, so that a small error in the seed period does not move it to first order.
The stack uses the seed period P_s: it measures one common shift, not a
per-transit time and not a period.

### Rule 3: its uncertainty by injection

`timing_n_inject` trials. A trial draws an offset d uniformly from
[2 w, P_s - 2 w] (w = `timing_window_d`), so no injected window is within 2 w of
a predicted real one, and a true shift u uniformly from [-w/2, w/2]; the box
train (sector depth and duration) is injected into the sector's own flux at
c_k + d + u for every k in K; the fit of Rule 2 is run on the windows centred at
c_k + d; the trial is accepted when rules 1 to 3 of Rule 2 pass (covered
windows, delta chi-squared, not at the edge). The uncertainty is 1.4826 x MAD of
(fitted delta - u) over the accepted trials, floored at `timing_sigma_min_d`; the
median is reported as the bias (not subtracted). The stream is seeded from
`epoch_inject_seed` offset by the variant and the sector. This measures the
noise and the cover of the sector, not its seed period error (see Limits).

### Rule 4: the ephemeris and when the cycle count is settled

The fit is that of 0024 step 5 (a straight line T = T0 + n P by weighted least
squares; the cycle count between sectors searched over N_nom + j with
|j| at most ceil(`inj_tolerance` x N_nom) + 1; epoch 0 the first entry time of
the earliest fitted sector), on the entry times of the fitted sectors, with one
change in the requirement: a per_transit sector needs `timing_min_sector_times`
times, a stacked sector needs `epoch_stack_times` (one). Errors are scaled by
sqrt(chi-squared per degree of freedom) when that exceeds 1, as in 0024.

The cycle count is **settled** when the second-best count's delta chi-squared,
divided by max(1, chi-squared per degree of freedom), is at least
`epoch_settle_dchi2`; or when there is no second count. Dividing is what the
times' own scatter calls for: 0024 found chi-squared per degree of freedom 38 for
the Sector 32 + 98 fit, so a delta chi-squared of 13 there is 0.34 after scaling.
`n_alias` of 0024 (unscaled, `timing_alias_dchi2`) is still reported; it is no
longer used to decide FAIL.

### Rule 5: the hold-out

As 0024 step 6, fitted on the entries of the other two sectors, with these
changes:

- an observed entry is the held-out sector's per_transit timed transits (at
  least `timing_min_holdout_times`) or its one stacked epoch (`epoch_stack_times`
  of them); the transit's window for the chance calculation is the window of the
  seed transit k_ref (stacked) or of that transit (per_transit);
- PASS needs at least `timing_min_matched` matched transits for a per_transit
  held sector and at least `epoch_stack_times` for a stacked one, and, as before,
  a matched share of at least `timing_pass_frac` and `chance_p` at most
  `timing_chance_alpha`;
- a matched share below `timing_pass_frac` is FAIL only if the cycle count is
  settled (Rule 4); otherwise INDETERMINATE (the cycle count is not settled);
- the other outcomes and reasons are 0024's.

A stacked held-out sector therefore PASSes only if the prediction is sharp enough
that matching by chance (window length 2 w, match width 2 x `timing_match_k` x the
combined sigma) has probability at most `timing_chance_alpha`: about 0.0013 d. A
prediction that is no sharper than the window returns INDETERMINATE (chance not
excluded). That limit is by design.

### Rule 6: a negative control that is scored, and a check that FAILS if it is not

For each negative variant (`flipped`, `shifted`) and each held-out sector h: the
prediction is the **real** ephemeris fitted on the real entries of the other two
sectors (the same fit as the real hold-out). The observed times are placebo
times of sector h in the variant: for a per_transit sector, the best-fit
mid-time of every covered predicted window of the variant (every window passing
the cover rule, whatever its delta chi-squared or status: no dip gate), with the
sector's real sigma (the median calibrated sigma of its real timed transits);
for a stacked sector, the best-fit shift of the variant's stack (whatever its
status, if the stack was fitted), with the real sector epoch's sigma. They are
scored by Rule 5 (same thresholds, same outcomes, same settled rule).

A placebo hold-out is **reached** when the real ephemeris exists and the placebo
has at least as many observed times as the real entry of h requires
(`timing_min_holdout_times` for per_transit, `epoch_stack_times` for stacked).
The check on the control has three outcomes: PASS when all six are reached; FAIL
when a real ephemeris exists for a hold-out but its placebo has too few times;
INDETERMINATE when a real ephemeris could not be fitted (nothing to score
against). The pipeline target that evaluates it **stops with an error on FAIL**.
The control itself is that no placebo hold-out PASSes.

The negative control tests whether the matching and chance rules produce
agreement from noise times; in the `shifted` variant the windows sit half a
period from the predictions, so no match is expected and a match would be a
fault. The control's power is the flipped variant, where windows are at the real
centres and the observed times are noise.

## Config keys (all defaults written now; none is changed after the run)

| key | value | meaning |
|---|---|---|
| `epoch_min_windows` | 2 | covered transits needed for a stack |
| `epoch_min_dchi2` | 16 | delta chi-squared of a stack against no dip |
| `epoch_settle_dchi2` | 9 | scaled delta chi-squared to the next cycle count for "settled" |
| `epoch_stack_times` | 1 | times a stacked sector contributes, and needs when held out or to PASS |
| `epoch_inject_seed` | 26099 | seed of the injection stream of the stack |

Reasons for the values. `epoch_min_dchi2` = 16: one free shift searched over about
16 independent positions in the window (2 w divided by roughly a box plus a bin)
at delta chi-squared 16 (4 sigma) gives a false-alarm of about 0.1% per stack,
stricter than a single transit's 4 because the stack is the only evidence the
sector brings. The model-expected delta chi-squared of the four well-covered
Sector 6 windows stacked is 23. `epoch_settle_dchi2` = 9 (3 sigma): the best cycle
count must beat each of 15 or more rivals by this much after scaling.
`epoch_min_windows` = 2: one window is a per-transit time, which 0024 handles.

All other settings are plan 0024's (`timing_*`, `inj_tolerance`), unchanged. The
settings of this plan's predictions are the stage `timing_epoch_prediction`
(`epoch_pred_*`, below). Editing a `epoch_*` setting outdates the `timing_epoch_*`
targets only.

## Predictions (written before any stack or epoch was computed)

1. Sector 6 enters the real ephemeris as a stacked epoch (status `stacked`,
   at least `epoch_min_windows` covered transits); Sectors 32 and 98 stay
   per_transit.
2. The stack of Sector 6 does not pass its gate (status `stacked`) in either
   negative variant: at most 0 of the 2 (`epoch_pred_max_negative_stack`).
3. The negative control is scored in all six placebo hold-outs (the check
   PASSes), and no placebo hold-out PASSes (at most 0,
   `epoch_pred_max_negative_pass`).
4. The three-sector real ephemeris is fitted (all three sectors have an entry)
   and its period is within `inj_tolerance` of the claimed 3.18 d. I make no
   prediction of whether its cycle count is settled, nor of the exact period.
5. No real hold-out FAILs: at most 0 (`epoch_pred_max_holdout_fail`).
6. At least 1 of the 3 real hold-outs PASSes (`epoch_pred_min_holdout_pass`). From
   the arithmetic of Rule 5 (a Sector 6 epoch cannot be predicted to 0.001 d from
   Sectors 32 and 98, whose period is uncertain by about 0.005 d over 220 cycles),
   I expect this prediction most likely does not hold; it is registered because
   it is what the published hold-out claims and what rows B and C ask.

If a prediction fails, it is reported as failed. No setting is changed to make it
hold, and no rule is changed after the run; a different rule is a new plan.

## Tests and falsifications

Synthetic light curves and times with known injected values, in
`tests/testthat/test-transit-timing.R`:

- the stacked fit recovers a known common shift of a train within three of its
  calibrated uncertainties on a seeded set; a stack of a flat curve is `no_dip`;
  fewer than `epoch_min_windows` covered windows is `not_covered`;
- the calibration is reproducible from its seed;
- Rule 1 picks per_transit when enough transits were timed, stacked otherwise,
  and none when the stack fails;
- an ephemeris with a stacked sector fits and recovers the true period of an
  exactly linear synthetic set; the same data with ambiguous cycle counts
  (errors 20 times larger) is not settled, and a hold-out on it is INDETERMINATE,
  never FAIL; with sharp errors and a known period error the hold-out FAILs;
- the settled rule is computed by hand on a known case (dchi2_second 13.16,
  chi-squared per degree of freedom 38 gives 0.35, not settled);
- the negative control: a placebo hold-out with enough times is reached; one with
  too few is not and the check returns FAIL; no real ephemeris returns
  INDETERMINATE; the target function stops on FAIL; the check can go red (made
  to fail on purpose, below);
- every `epoch_*` setting is a `config.R` key in the stages `timing_epoch` or
  `timing_epoch_prediction`, and the prediction thresholds appear in this plan's
  section "Predictions" (as test-plan-render.R does for 0024).

Each test is made to fail once on purpose (a deliberately wrong expectation or a
deliberately broken function, restored) and the commit message says how.

Pipeline-level falsification: the negative control of Rule 6 and its check.

## Limits

- One candidate and three sectors. The sector epoch uses the sector's seed
  period for all its windows: a seed period error moves individual windows away
  from the common shift, and the injection (which uses the same period) does not
  see that; for Sector 6, whose seed period (3.157 d) differs from the claimed
  3.18 d by 0.7%, this is a systematic that its stated sigma does not include.
- A stacked epoch carries one number per sector, so no slope: the period comes
  only from the other sectors and from the gaps between sectors, which is the
  cycle-count problem itself.
- The calibrated errors are optimistic (0024: times scatter about 6 times more
  than the errors say). The scaling by chi-squared per degree of freedom handles
  this only for the fitted line; the PASS rule's chance probability uses the
  scaled errors.
- The placebo of Rule 6 uses the real sector's sigma, not the placebo's own.
- INDETERMINATE for every real hold-out is a possible, honest result: it says the
  2018 to 2026 data cannot fix the cycle count, not that the signal is wrong.
- The pipeline run on main (`tar_make()` through `scripts/run_pipeline.R`, after
  the merge) is what makes the committed CSVs final. Until then, values in the
  Results section come from the same functions on the same stored inputs.

## Results

Tables and sentences between `BEGIN` and `END` markers are filled by the
pipeline target `plan_0025` (`plan_0025_text()` in `R/plan_render.R`) from
`plans/transit_epoch_*.csv`; none is typed.

### Sector entries and stacks

<!-- BEGIN table:stacks -->

Not yet run.

<!-- END table:stacks -->

### Ephemeris

<!-- BEGIN table:ephemeris -->

Not yet run.

<!-- END table:ephemeris -->

<!-- BEGIN table:ephemeris_note -->

Not yet run.

<!-- END table:ephemeris_note -->

### Hold-out

<!-- BEGIN table:holdout -->

Not yet run.

<!-- END table:holdout -->

<!-- BEGIN table:verdict_sentence -->

Not yet run.

<!-- END table:verdict_sentence -->

### Negative control

<!-- BEGIN table:negative -->

Not yet run.

<!-- END table:negative -->

<!-- BEGIN table:negative_sentence -->

Not yet run.

<!-- END table:negative_sentence -->

### Against the predictions

<!-- BEGIN table:predictions -->

Not yet run.

<!-- END table:predictions -->

### Findings (read from the tables above; no rule changed)

<!-- BEGIN table:findings -->

Not yet run.

<!-- END table:findings -->
