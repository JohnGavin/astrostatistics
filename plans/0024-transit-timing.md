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
