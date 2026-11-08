# 0024: per-transit mid-times, a linear ephemeris and a hold-out prediction

Written and committed before any timing code exists and before any
per-transit time was measured (this file, first commit of the branch
`transit-timing`). Issue: ISSUES.md #26, rows B (other years, hold-out) and C
(timing), item 3 of "Proposed". It builds on plans/0011-positive-control.md
(the other-years sectors and the claimed period) and plans/0023-eb-vetting.md
(the structure of a pipeline stage: settings in their own `config.R` group,
pure functions in `R/`, file targets that write committed CSVs).

The published analysis (Zenodo 22999133) is described in words in ISSUES.md #26
and is not copied: it times 22 transits, fits an ephemeris, calibrates the error
by injection and hides one year to predict its dips from the other two. Every
function here is written from scratch for this pipeline.

## Question

Can the pipeline, from the light curves it already holds, measure the mid-time
of each individual transit of a candidate, fit a linear ephemeris (a straight
line, time = T0 + epoch x P) with uncertainties, and use that ephemeris from two
sectors to predict the transit times in the third, so that the predictions can be
scored against the times observed there? For the positive control TIC 4206066
(claimed period 3.18 d) the sectors are 6 (2018), 32 (2020) and 98 (2026), held
by `other_fetched` and `control_fetched`. The stage is a reusable function of a
candidate and its sector light curves; the control is its first use.

## Data

No new fetch. Inputs are targets that exist: `control_fetched` (Sector 98, 200 s
cadence), `other_fetched` (Sectors 6 at 1800 s and 32 at 600 s), `other_plan`
(sector, cadence), `control_claims` (the claimed period, 3.18 d), `cfg_search`
(the light-curve preparation) and the new `cfg_timing`.

Each sector goes through the search's own preparation, `prepare_binned()`: quality
mask (QUALITY == 0, already applied at fetch), per-segment normalisation, segment
edge trim, 10-minute bins. The segment minimum is rescaled to the cadence as in
plan 0011's post hoc variant (`scale_search_cfg()`; Sector 6 at 1800 s would
otherwise lose every segment). Nothing in the search settings changes.

Availability, read from stored tables before this commit (counts of predicted
events, not a timing result): in `controls`, Sector 98, 16 predicted events of the
rank-2 signal, 10 with data; in `other_years_tbl`, Sector 32, 8 predicted, 7 with
data. For Sector 6 the stored row describes the 11.12 d peak (2 events), not the
3.18 d signal, so its count for 3.18 d is not stored and is not read here. I also
read the stored per-bin scatter (Sector 98 370 ppm, Sector 32 391 ppm, Sector 6
208 ppm) and BLS depth (389 ppm at 98, 369 ppm at 32), which give a per-transit
signal-to-noise of roughly 3.6 at Sector 98 and 2 at Sector 32. I have not read
any per-transit time, any per-transit chi-squared, or any stored epoch of any
sector beyond the seed epochs the search already reports.

## Method

All settings are keys of `config.R`, group `timing` (`cfg_timing`).

### 1. Seed ephemeris of a sector

For each sector the BLS spectrum is computed on the pipeline's grid
(`bls_spectrum()`) and the row at the claimed period is taken
(`spectrum_at()`, tolerance `inj_tolerance`, the same function and rule as the
Sector 6 fold of plan 0011). That row gives the sector's seed (t0_s, P_s), the box
duration d_s and the box depth D_s. These are the "stacked fit": depth and
duration are fixed from the fold of all of a sector's transits and are NOT free in
the per-transit fit. Predicted centres are c_k = t0_s + k P_s for every integer k
whose c_k lies inside the prepared light curve. The same rule is used for every
sector, in the same way.

### 2. Per-transit mid-time

For each predicted transit k, take the binned points within `timing_window_d`
(half-width, days) of c_k. Model: a box of the sector's depth D_s and duration d_s,
with mid-time m free, times a free baseline level. A point is not an instant: it
integrates over the width of its bin or its cadence, whichever is wider (the
sector's median cadence spacing), so the model value of a point is
1 - D_s x (overlap of the point's interval with the box)/(point width). That makes
chi-squared continuous in m. Weights use one scatter for the sector, the robust
scatter (1.4826 MAD) of its binned flux, because the stored point errors are not
the observed scatter. m is searched on a grid of step `timing_step_d` over the
window; the best grid point is refined by a parabola through it and its two
neighbours. The formal error (change in chi-squared of 1) is reported but is not
the uncertainty used.

Delta chi-squared of a transit is the chi-squared of a constant baseline (no dip)
minus the chi-squared at the best m.

### 3. Which transits are timed (rule fixed now)

A predicted transit is TIMED only if all of these hold, tested in this order, and
its status in `transit_times.csv` is the first that fails:

1. `not_covered`: the share of the window covered by points (each point covers its
   own width) is at least `timing_min_window_cover`, and the share of the box
   (at the predicted centre) covered is at least `timing_min_box_cover`. This
   excludes a transit at a segment edge (the 0.35 d trim already removed those
   cadences), in a gap, or half-observed.
2. `no_dip`: Delta chi-squared at least `timing_min_dchi2`.
3. `at_window_edge`: the best m is more than one grid step inside the window.
4. `calibration_failed`: at least `timing_min_inject_accept` of the injection trials
   below were themselves accepted by rules 1 to 3.
5. `sigma_too_large`: the calibrated uncertainty is at most `timing_sigma_max_d`.

### 4. Uncertainty by injection

For each predicted transit that reaches rule 4, `timing_n_inject` trials: choose a
centre at random from the times within half a seed period (P_s/2) of c_k whose
window and box would contain no other predicted transit's window and which pass
rule 1 in this sector; inject the sector's box (D_s, d_s) into the sector's own
light curve with its true mid-time drawn uniformly within half a window of that
centre; fit it with exactly the function and settings used on the transit; accept
it by rules 1 to 3. The uncertainty is 1.4826 x MAD of (fitted minus injected)
over the accepted trials, floored at `timing_sigma_min_d`; the median of the same
differences is reported as the bias (not subtracted). The random stream is seeded
from `timing_inject_seed`, with the seed offset by the transit and by the
variant, so a rerun gives the same numbers. This is a different procedure from
the published one (which I have not copied); it measures what this method does on
this sector's noise, including its red noise.

### 5. Linear ephemeris

Times of the timed transits with uncertainties sigma_i. Within one sector the
cycle number of each time relative to the sector's seed is known (it is k). Between
sectors it is NOT known: the number of cycles N_s between the first fitted sector
and sector s is an integer, searched over N_s = N_nom + j, where N_nom is the seed
epochs' difference over the claimed period, rounded, and |j| is at most
ceil(`inj_tolerance` x N_nom) + 1, so that the implied period stays within the
claimed period's relative tolerance (the one setting already used to judge the
control). For every combination of integers (one for two sectors, two for three)
fit T = T0 + n P by weighted least squares (weights 1/sigma_i^2), n being N_s + k.
Epoch 0 is the first timed transit of the earliest fitted sector. Report chi-squared,
degrees of freedom and the covariance of (T0, P). The best combination is the one
of least chi-squared. `n_alias` is the number of combinations within
`timing_alias_dchi2` of the best (including it); the ephemeris is UNIQUE when it is 1.
The reported uncertainties of T0 and P are the formal ones for the chosen
combination, multiplied by sqrt(chi-squared per degree of freedom) when that
exceeds 1; they are conditional on the chosen cycle count and do not include the
alias ambiguity, which `n_alias` states.

A fit needs at least `timing_min_sector_times` timed transits in every fitted
sector, else it is not made (INDETERMINATE).

### 6. Hold-out prediction and its scoring (rule fixed now)

For each of the three choices of a held-out sector: fit the ephemeris on the other
two (step 5), predict the transit times in the held-out sector, and compare with
the times observed there (step 2 to 4, all timed transits of that sector). The
prediction does not use any time of the held-out sector. Its predicted times are
T0 + n P for every integer n whose time lies inside the held-out sector's span; the
uncertainty of a predicted time is sqrt(Var(T0) + n^2 Var(P) + 2 n Cov(T0, P)) from
step 5. For each observed timed transit take the nearest predicted time; O - C is
observed minus predicted, sigma_combined = sqrt(sigma_obs^2 + sigma_pred^2), and the
transit is MATCHED when |O - C| <= `timing_match_k` x sigma_combined.

Chance. A noise dip would land anywhere in the time window, not near the
prediction. For each observed transit, the chance of a match by luck is the length
of the part of [prediction +/- k sigma_combined] inside the transit's window,
divided by the window length (zero when the prediction lies outside the window).
`chance_p` is the probability that at least as many transits would match by luck
(a sum over the transits, each with its own chance; exact, by recursion). It
assumes a noise time is uniform in the window, which the negative control tests.

Outcome of a hold-out, tested in this order:

- INDETERMINATE: a fitting sector has fewer than `timing_min_sector_times` timed
  transits, or the held-out sector has fewer than `timing_min_holdout_times`, or
  the fit failed. The reason is written.
- PASS: the matched share is at least `timing_pass_frac`, at least
  `timing_min_matched` transits matched, and `chance_p` is at most `timing_chance_alpha`.
- INDETERMINATE (chance not excluded): the matched share is at least
  `timing_pass_frac` but the other two conditions of PASS are not met.
- FAIL: the matched share is below `timing_pass_frac` and the fitted ephemeris is
  unique (`n_alias` = 1): a sharp prediction missed.
- INDETERMINATE (ambiguous cycle count): the matched share is below
  `timing_pass_frac` and `n_alias` is more than 1: the prediction chosen may be
  the wrong alias; the data cannot tell a missed signal from a wrong cycle count.

This keeps data too weak to fix the cycle count from being scored as evidence
against the signal.

The three-sector ephemeris (all timed transits) is also fitted and reported. It is
not scored (no hold-out), and it is a descriptive summary, not a test.

### 7. Negative control

The identical procedure (steps 1 to 6, the same settings) is run on two variants of
the same input, written as the `variant` column:

- `flipped`: each sector's normalised flux f replaced by 2 - f (dips become
  bumps), with the seeds of the real light curve. There is no transit at the
  predicted times.
- `shifted`: the real light curves, with every seed epoch moved by
  `timing_neg_shift_phase` of a seed period (half a period), so the windows sit at
  phase 0.5, where the folded signal has no dip.

Neither variant may produce a PASS in any of its hold-outs. A PASS in either would
mean the procedure finds ephemeris agreement in noise, and the real result would be
reported as untrustworthy.

## Config keys (all defaults written now; none is changed after the run)

| key | value | meaning |
|---|---|---|
| `timing_window_d` | 0.4 | half-width of the window of one transit (days) |
| `timing_step_d` | 0.005 | grid step of the trial mid-time (days) |
| `timing_min_window_cover` | 0.8 | share of the window covered by data |
| `timing_min_box_cover` | 0.8 | share of the box covered by data |
| `timing_min_dchi2` | 4 | Delta chi-squared of the dip against no dip |
| `timing_n_inject` | 100 | injection trials per transit |
| `timing_min_inject_accept` | 30 | accepted trials needed |
| `timing_inject_seed` | 26098 | seed of the injection stream |
| `timing_sigma_min_d` | 0.01 | floor of the uncertainty (days) |
| `timing_sigma_max_d` | 0.1 | largest uncertainty of a timed transit (days) |
| `timing_min_sector_times` | 3 | timed transits needed in each fitted sector |
| `timing_min_holdout_times` | 2 | timed transits needed in the held-out sector |
| `timing_alias_dchi2` | 4 | cycle counts within this of the best are aliases |
| `timing_match_k` | 3 | a match is within k combined sigma |
| `timing_pass_frac` | 0.5 | share of matched transits for PASS |
| `timing_min_matched` | 2 | matched transits needed for PASS |
| `timing_chance_alpha` | 0.01 | PASS needs chance_p at most this |
| `timing_neg_shift_phase` | 0.5 | phase shift of the `shifted` variant |

plus the existing `inj_tolerance` (the claim's relative period tolerance). Editing
any of them outdates the `timing_*` targets only (`tests/testthat/test-config-deps.R`);
the group also reads `cfg_search` and the claimed period, as arguments.

## Predictions (written before any time was measured)

1. Timed transits: Sector 98 at least 6 of its predicted transits are timed; Sector
   32 at least 3; Sector 6 at least 2. (Sector 32 is the weakest at about 2 sigma
   per transit; if it falls under `timing_min_sector_times`, two of three hold-outs
   are INDETERMINATE for that reason, which would be a limit of the data and be
   reported as such.)
2. The control: at least 2 of the 3 hold-outs PASS (the published analysis reports 3
   of 3 with better data), and none FAILs.
3. Negative control: no hold-out of `flipped` or `shifted` PASSes.
4. The three-sector ephemeris is unique (`n_alias` = 1) and its period lies within
   `inj_tolerance` of the claimed 3.18 d. I make no prediction of its exact value.

If a prediction fails, it is reported as failed. No setting is changed to make it
hold, and no rule is changed after the run; a different rule is a new plan.

## Tests and falsifications

Tests (synthetic light curves with known injected mid-times, in
`tests/testthat/test-transit-timing.R`):

- a box injected at a known time is recovered within three of its calibrated
  uncertainties, over a set of seeded trials;
- a transit in a gap or at a data edge is `not_covered`, and a flat light curve gives
  `no_dip` for all transits;
- a hold-out on three synthetic sectors with an exactly linear ephemeris PASSes;
  the same data with the held-out sector shifted by 0.3 d (a known period error)
  must NOT PASS (FAIL when the fit is unique);
- the chance probability of a known case is computed by hand;
- every settings key of the group is a `config.R` key (one home).

Each test is made to fail once on purpose (a deliberately wrong expectation or a
deliberately broken function, restored) and the commit message says how.

Pipeline-level falsification: the negative control of step 7.

## Limits

- QLP light curves are 10 to 30 minute samples at a few sigma per transit; the
  published analysis used a better product. A limit of the data, not of the signal,
  shows as INDETERMINATE, never as FAIL.
- Depth and duration are fixed from the sector's fold: the timing does not test the
  shape of the transit.
- The error is calibrated against this method's own box model, so a real transit
  with a different shape (limb darkening, a longer ingress) has an unmodelled
  systematic that the injection does not see.
- One candidate, three sectors, one outcome per hold-out. No claim about other
  stars. This plan does not test the 11.13 d signal (#26 row H), Sector 110 (row K),
  or the shape.
- The cycle count between sectors is searched, not measured; a unique answer is
  conditional on the claimed period tolerance.
- The pipeline run on main (`tar_make()` through `scripts/run_pipeline.R` after
  the merge) is what makes the committed CSVs final. Until then, values in the
  Results section come from the same functions on the same stored inputs.

## Results (run of 2026-11-08; the text above is unchanged)

Tables and sentences between `BEGIN` and `END` markers are filled by
`scripts/render_plan_0024.R` from `plans/transit_*.csv`; none is typed. The CSVs
were written by `scripts/run_transit_timing.R`, which calls the stage's functions
(`timing_prepare_all()`, `timing_run()`) on the stored inputs of main's targets
store (`control_fetched`, `other_fetched`, `other_plan`, `control_claims`, read
only; no target was built and nothing was fetched). **The pipeline run on main
(`tar_make()` through `scripts/run_pipeline.R`, after the merge) is what makes
these CSVs final**; the values here come from the same functions, the same
settings and the same stored inputs, so that run should reproduce them. The
plan's rules, thresholds and predictions are exactly those above; none was
changed after the run.

### Predicted transits and why each was or was not timed

<!-- BEGIN table:status_counts -->

| variant | sector | predicted | timed | not_covered | no_dip | at_window_edge | calibration_failed | sigma_too_large |
|---|---|---|---|---|---|---|---|---|
| real | 6 | 6 | 1 | 2 | 3 | 0 | 0 | 0 |
| real | 32 | 8 | 5 | 2 | 1 | 0 | 0 | 0 |
| real | 98 | 16 | 7 | 8 | 0 | 0 | 0 | 1 |
| flipped | 6 | 6 | 1 | 2 | 0 | 0 | 0 | 3 |
| flipped | 32 | 8 | 3 | 2 | 2 | 0 | 0 | 1 |
| flipped | 98 | 16 | 5 | 8 | 2 | 1 | 0 | 0 |
| shifted | 6 | 7 | 3 | 3 | 1 | 0 | 0 | 0 |
| shifted | 32 | 8 | 1 | 2 | 3 | 1 | 0 | 1 |
| shifted | 98 | 16 | 3 | 9 | 4 | 0 | 0 | 0 |

<!-- END table:status_counts -->

<!-- BEGIN table:timed_real -->

| sector | k | centre | mid | sigma_d | dchi2 | bias_d | n_accept |
|---|---|---|---|---|---|---|---|
| 6 | 1 | 1473.74 | 1473.74 | 0.02 | 26 | 0.00 | 97 |
| 32 | 0 | 2174.99 | 2175.10 | 0.01 | 11 | 0.00 | 79 |
| 32 | 1 | 2178.18 | 2178.19 | 0.01 | 16 | 0.00 | 87 |
| 32 | 2 | 2181.36 | 2181.36 | 0.01 | 15 | 0.00 | 88 |
| 32 | 6 | 2194.10 | 2193.89 | 0.01 | 6.5 | 0.00 | 94 |
| 32 | 7 | 2197.28 | 2197.37 | 0.02 | 13 | 0.00 | 96 |
| 98 | 1 | 3998.74 | 3998.73 | 0.01 | 17 | 0.00 | 93 |
| 98 | 5 | 4011.47 | 4011.47 | 0.01 | 9.1 | 0.00 | 85 |
| 98 | 6 | 4014.65 | 4014.65 | 0.01 | 15 | 0.00 | 92 |
| 98 | 10 | 4027.38 | 4027.38 | 0.01 | 10 | 0.00 | 97 |
| 98 | 11 | 4030.57 | 4030.51 | 0.01 | 16 | 0.00 | 89 |
| 98 | 14 | 4040.11 | 4040.11 | 0.01 | 15 | 0.00 | 95 |
| 98 | 15 | 4043.29 | 4043.29 | 0.01 | 13 | 0.00 | 97 |

<!-- END table:timed_real -->

### Ephemeris

<!-- BEGIN table:ephemeris -->

| variant | fit | fit_sectors | n_times | period | period_err | alias_spacing | ambiguous | t0_err | chi2_red | n_hyp | n_alias | dchi2_second | dchi2_second_scaled | reason |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| real | all | 6;32;98 |  |  |  |  |  |  |  |  |  |  |  | fewer than 3 timed transits in sector 6 |
| real | holdout_s6 | 32;98 | 12 | 3.177 | 0.005 | 0.005 | yes | 0.03 | 38 | 15 | 1 | 13 | 0.34 |  |
| real | holdout_s32 | 6;98 |  |  |  |  |  |  |  |  |  |  |  | fewer than 3 timed transits in sector 6 |
| real | holdout_s98 | 6;32 |  |  |  |  |  |  |  |  |  |  |  | fewer than 3 timed transits in sector 6 |
| flipped | all | 6;32;98 |  |  |  |  |  |  |  |  |  |  |  | fewer than 3 timed transits in sector 6 |
| flipped | holdout_s6 | 32;98 | 8 | 3.217 | 0.006 | 0.006 | yes | 0.2 | 368 | 15 | 1 | 78 | 0.21 |  |
| flipped | holdout_s32 | 6;98 |  |  |  |  |  |  |  |  |  |  |  | fewer than 3 timed transits in sector 6 |
| flipped | holdout_s98 | 6;32 |  |  |  |  |  |  |  |  |  |  |  | fewer than 3 timed transits in sector 6 |
| shifted | all | 6;32;98 |  |  |  |  |  |  |  |  |  |  |  | fewer than 3 timed transits in sector 32 |
| shifted | holdout_s6 | 32;98 |  |  |  |  |  |  |  |  |  |  |  | fewer than 3 timed transits in sector 32 |
| shifted | holdout_s32 | 6;98 | 6 | 3.180 | 0.004 | 0.004 | yes | 0.08 | 124 | 19 | 2 | 3.8 | 0.031 |  |
| shifted | holdout_s98 | 6;32 |  |  |  |  |  |  |  |  |  |  |  | fewer than 3 timed transits in sector 32 |

<!-- END table:ephemeris -->

<!-- BEGIN table:ephemeris_note -->

Epoch 0 is the first timed transit of the earliest fitted sector; errors are scaled by the square root of chi2_red when it exceeds 1; they are conditional on the chosen cycle count. Where ambiguous is yes (the next cycle count is within the alias threshold once the errors are scaled), period_err is the alias spacing (P squared over the span of the fitted mid-times), not the formal error, and the period is shown to the same decimal.

<!-- END table:ephemeris_note -->

### Hold-out

<!-- BEGIN table:holdout -->

| variant | held_sector | fit_sectors | n_fit_times | n_held_times | n_alias | n_matched | chance_p | outcome | reason |
|---|---|---|---|---|---|---|---|---|---|
| real | 6 | 32;98 | 12 | 1 | 1 |  |  | INDETERMINATE | 1 timed transits in the held-out sector; at least 2 needed |
| real | 32 | 6;98 |  | 5 |  |  |  | INDETERMINATE | ephemeris not fitted: fewer than 3 timed transits in sector 6 |
| real | 98 | 6;32 |  | 7 |  |  |  | INDETERMINATE | ephemeris not fitted: fewer than 3 timed transits in sector 6 |
| flipped | 6 | 32;98 | 8 | 1 | 1 |  |  | INDETERMINATE | 1 timed transits in the held-out sector; at least 2 needed |
| flipped | 32 | 6;98 |  | 3 |  |  |  | INDETERMINATE | ephemeris not fitted: fewer than 3 timed transits in sector 6 |
| flipped | 98 | 6;32 |  | 5 |  |  |  | INDETERMINATE | ephemeris not fitted: fewer than 3 timed transits in sector 6 |
| shifted | 6 | 32;98 |  | 3 |  |  |  | INDETERMINATE | ephemeris not fitted: fewer than 3 timed transits in sector 32 |
| shifted | 32 | 6;98 | 6 | 1 | 2 |  |  | INDETERMINATE | 1 timed transits in the held-out sector; at least 2 needed |
| shifted | 98 | 6;32 |  | 3 |  |  |  | INDETERMINATE | ephemeris not fitted: fewer than 3 timed transits in sector 32 |

<!-- END table:holdout -->

<!-- BEGIN table:verdict_sentence -->

Real light curves, 3 hold-outs: 0 PASS, 0 FAIL, 3 INDETERMINATE. The pre-registered statement 'at least 2 of 3 hold-outs PASS' did not hold.

Reasons given by the rule: 1 timed transits in the held-out sector; at least 2 needed (1); ephemeris not fitted: fewer than 3 timed transits in sector 6 (2).

<!-- END table:verdict_sentence -->

### Negative control

<!-- BEGIN table:negative_sentence -->

Negative control (flipped and shifted variants), 6 hold-outs: 0 PASS, 0 FAIL, 6 INDETERMINATE; 0 of them reached the scoring step (an ephemeris was fitted and the held-out sector had at least 2 timed transits). The rule 'no hold-out of a variant PASSes' held, but only because no hold-out was scored: the control could not have gone red this run, so it does not yet show that the procedure rejects noise.

<!-- END table:negative_sentence -->

### Against the predictions

<!-- BEGIN table:predictions -->

| prediction | observed | held |
|---|---|---|
| 1. Sector 98: at least 6 transits timed | 7 | held |
| 1. Sector 32: at least 3 transits timed | 5 | held |
| 1. Sector 6: at least 2 transits timed | 1 | did not hold |
| 2. at least 2 of the 3 hold-outs PASS | 0 | did not hold |
| 2. no hold-out FAILs | 0 | held |
| 3. no negative-control hold-out PASSes | 0 | held |
| 4. the three-sector ephemeris is unique and its period is within the claim's tolerance | not fitted: fewer than 3 timed transits in sector 6 | could not be tested |

<!-- END table:predictions -->

### Findings (read from the tables above; no rule changed)

<!-- BEGIN table:findings -->

- Sector 6 gave 1 timed transit(s) of 6 predicted (statuses: no_dip 3, not_covered 2, timed 1); the other sectors gave 5 (Sector 32) and 7 (Sector 98).
- 1 fit(s) of the real light curves could be made (holdout_s6). Their chi-squared per degree of freedom is 38; a value above 1 means the times scatter more than the injection-calibrated uncertainties say.
- 62% of the timed real transits have an uncertainty at the floor (timing_sigma_min_d = 0.01 d): the injection scatter was below the floor, so the floor, not the calibration, set the weight.
- The column dchi2_second_scaled above is dchi2_second divided by chi2_red: the change in chi-squared to the next cycle count if the errors were as large as the times' scatter shows. The stage's n_alias uses the unscaled value, as pre-registered, so a 'unique' fit with chi2_red far above 1 is less certain than n_alias says.
- A change that would let Sector 6 enter (for example a window or cover rule written for its 30-minute cadence) is a different rule and needs a new plan; none was applied here.

<!-- END table:findings -->

## Note (2026-11-08): the renderer and the thresholds moved

Added after the sections above; nothing above was edited. The tables between the markers are now written by the pipeline target `plan_0024` (`plan_0024_text()` in `R/plan_render.R`), from the file targets `out_timing_result_times`, `out_timing_result_ephemeris` and `out_timing_result_holdout`; `scripts/render_plan_0024.R` is deleted, and `scripts/run_transit_timing.R`, which wrote the CSVs before the stage had run in the pipeline, is in `scripts/archive/`. Rendering the committed CSVs gives this file byte for byte. The thresholds of the Predictions above are the settings `timing_pred_*` in `config.R` (the Predictions section stays the record; `tests/testthat/test-plan-render.R` checks that each setting appears there with its meaning).
