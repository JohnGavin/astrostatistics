# 0030: a cutoff for confirming one named period, with a stated false-alarm rate (GitHub #21, ISSUES.md #37)

Written and committed before any code for it exists and before any run (first commit of branch `b-confirm-cutoff`,
2026-11-14). Plan 0026 and its dated notes are not edited; its pre-registered outcome for signal B ("no B forecast",
`plans/signal_b_outcome.csv`) stands.

**Charter limit (ISSUES.md #1, amendment 2026-11-14).** Work on TIC 4206066 is limited to what scoring the Sector 110
forecasts needs; new signals and new forecasts need an owner decision. This plan therefore builds the confirmation
cutoff as **pipeline machinery for any star and any named period**, from the sample stars, which serves the charter's
question ("honest false-alarm rates"). It computes nothing on TIC 4206066, compares nothing with
`plans/signal_b_search.csv`, runs no gate on real data and freezes no forecast. Applying the rule to signal B is a
separate, owner-approved, pre-registered test.

## Question

Plan 0026's B gate used the survey cutoff: the `flipped_q99` row of the `threshold` target, the 99th percentile of the
best SNR (signal-to-noise ratio, astropy's `depth_snr`) that the flipped search (the same BLS, box least squares, search
on the light curve turned upside down, so whatever it finds is noise) finds on any of about 800 stars over every period
from 0.5 to 28 d. Checking one star at one period named in advance is a far smaller search, so a much lower SNR is
significant. What cutoff on the best SNR in a narrow window around a named period gives a stated false-alarm rate (the
chance a star with no signal at that period passes), and does it hold that rate on stars it was not derived from?

## Prior work, and why its null is not used

Plan 0011's second amendment built a per-star null (`R/null_fap.R`: the star's own light curve, flipped, then shuffled in
1-day blocks). It is not used here. Every draw reuses one flipped realisation; the deepest bump survives every shuffle
and sub-day offsets are frozen, so at ~11 d periods in a 27 d sector (2-3 transits, a statistic carried by one or two
features) the draws vary only in block pairings, not in noise. Its p-values are over-dispersed, which a Monte Carlo
interval does not cover (plan 0011 already calls the flipped curve "one deterministic realisation per star"). Its
un-flipped twin keeps a real signal's own dips and disagreed with it by a factor of 80 (`plans/null_fap_estimates.csv`).

## Examples first (two)

1. **The cross-star null** on the Sector 98 sample stars with no known signal, each at one seeded random period in
   10-12.5 d: the cutoff from one half of the stars, its false-alarm rate checked on the other half, overall and per
   brightness class.
2. **Power.** The check-half stars with a box injected at their period: how often does the cutoff pass a real signal?
   Reported, not judged.

## Method

**The statistic (`confirm_stat()`, R/confirm.R, new).** For a binned light curve (`prepare_binned()`, as in
`search_one()`) and a named period P: `bls_spectrum()` with `cfg_search` overridden to the Ofir grid on [P - w, P + w]
(w = `confirm_window_d`) at `confirm_grid_oversample`, as `R/signal_b.R` already overrides the grid's range; objective
and durations unchanged. The raw statistic s(P) is the maximum `depth_snr` over the window's trial periods, every
duration and every phase. Every star, real or injected, goes through the same function.

**Standardised against the star's own other windows.** `depth_snr` is normalised by white noise only, so its tail
differs between quiet and noisy stars (round-2 review: the 94th percentile of the survey SNR runs from about 5 to 12 by
noise quartile). One grid: the Ofir grid over `confirm_range_d` (10-12.5 d) at `confirm_grid_oversample`, computed once
per light curve; it is cut into disjoint windows of width 2w on a fixed lattice, and P's window is the lattice window
re-centred on P (same trial periods drawn from the one grid). The statistic of record is
z(P) = (s(P) - median(s_off)) / mad(s_off), s_off the windows not overlapping P's window. It measures how unusual the
named period is for this star, so red noise and brightness that lift every window cancel. Real, injected and null stars
all use the same z.

**The off windows are computed with P's best box masked.** With free phase, any off-window period can lay a box on one
transit of a real signal at P, so without a mask s_off grows with s(P) and z saturates for deep signals. So the
in-transit cadences of the best box in P's window (its period, phase and duration, padded by one duration each side) are
removed before s_off is computed, identically for every star. About 10 effective references remain (adjacent windows are
correlated through the peak width); this costs power, not validity, because every star shares it.

**When z is undefined (fixed now, not after seeing data).** z is undefined when fewer than `confirm_min_off_windows`
off windows are finite, or when mad(s_off) is below `confirm_mad_floor` times median(s_off). In derivation and check, an
undefined z counts as an exceedance (so dropping such stars cannot lower the cutoff); at gate time the sector is
INDETERMINATE.

**The null: the real statistic on stars with no known signal (cross-star).** Eligible stars: Sector 98 sample stars with
search status `ok`, excluding TIC 4206066 and stars with a variable flag (`variable_flags`). No exclusion uses the
survey cutoff (the guard in test 1 forbids any path from `threshold`). Not selected on the statistic. A star with an
unknown real signal at P inflates the null, which makes the cutoff conservative (Limits). The stars are split in two
halves with `confirm_split_seed` (`withr::with_seed`): **derivation** and **check**.

**The named period per star.** Each eligible star gets one period drawn uniformly in [10 + w, 12.5 - w] (so P's window
is never truncated) with
`confirm_period_seed`, so each star contributes one independent value, no period is a whole number of days by design,
and the cutoff applies to any period in the range (the check half's periods differ from the derivation half's). B's
period is not special-cased.

**Brightness classes.** Three classes by TESS magnitude (`tessmag`, from the catalogue, not the light curve), cut at the
eligible stars' terciles (derived in code, written to the cutoff table). Used to check homogeneity, not to set separate
cutoffs (about 126 stars per class-half are too few for a class cutoff at this budget).

**From the gate's target to a per-sector budget.** The gate passes when at least k of n sectors pass (k =
`confirm_min_sectors`, n from the pre-registration). With independent sectors each at false-alarm rate p, the gate's
rate is P(Binomial(n, p) >= k); for n = 3, k = 2, 3p^2 - 2p^3. `confirm_sector_far(alpha, n, k)` solves it for p with
`uniroot()`, alpha = `confirm_far` (0.01 gives p ≈ 0.059; the value of record comes from code).

**The cutoff (`confirm_cutoff()`).** On the derivation half: the smallest observed z, c, whose one-sided
Clopper-Pearson (exact binomial) upper bound on the share of stars at or above c, at `confirm_conf`, is at most p.
Written with K, N, the estimate and its interval. If no c qualifies (for example when undefined z, which counts as an
exceedance at every c, outnumber what the bound allows), there is no cutoff: usable FALSE, verdict INDETERMINATE with
the reason; never `min()` of an empty set or the largest z.

**The check on the other half (three outcomes, as `fap_verdict()` does; one-sided bounds at `confirm_conf`; FAIL takes
precedence).** Overall and in each brightness class, the share of check-half stars at or above c:

- **FAIL** if the lower bound is above p (the cutoff lets through more noise than budgeted), overall or in any class;
- else **PASS** if the overall upper bound is at most 2p;
- else **INDETERMINATE** (too few stars to tell), with the reason.

Fixed now. By camera the exceedances are reported, not judged (stars on one camera share systematics, so the intervals
assume independence that may not hold; Limits). The false-alarm rate **of record** is not `confirm_far`: it is the
largest over classes of P(Binomial(n, u_class) >= k), u_class the class's upper bound, because a star keeps its class in
every sector. It may be several times `confirm_far` (a class with 12 of 126 does not FAIL and gives about 0.06; the null
expectation is about 0.02-0.035; reaching 0.01 needs at most 2 exceedances in every class) and states what the data
support. A FAIL or INDETERMINATE marks the cutoff not usable, and the gate refuses it. Exceedances by period bin are
reported beside the camera table, unjudged.

**Power (example 2).** Each check-half star with `inject_box()` at its period, `inj_duration`, each depth in
`cfg_calibrate$inj_depths`, t0 drawn uniformly over one period with its own `confirm_inject_seed`: the share with z at or above
c, per depth and brightness class. Reported only.

**Prediction.** 70% PASS.

## Where it lives

- **config.R, new stage `confirm`** (`cfg_confirm`, in `CONFIG_STAGES`): `confirm_far` 0.01, `confirm_min_sectors` 2,
  `confirm_window_d` 0.05 (plan 0026's match tolerance; about one resolution element at 11 d over 27 d),
  `confirm_grid_oversample` 10, `confirm_conf` 0.95, `confirm_range_d` c(10, 12.5), `confirm_period_seed`,
  `confirm_split_seed`, `confirm_inject_seed`, `confirm_n_classes` 3, `confirm_min_off_windows` 15,
  `confirm_mad_floor` 0.05, `confirm_mask_pad_durations` 1, `confirm_max_wall_hours` 1, `confirm_prereg_stem` "confirm_prereg".
- **R/confirm.R (new)**: `confirm_stat()`, `confirm_eligible()`, `confirm_sector_far()`, `confirm_cutoff()`,
  `confirm_check()`, `confirm_gate()`, `confirm_prereg_read()`. R/signal_b.R is not edited.
- **_targets.R, section 10i**: `cfg_confirm`, `confirm_ids` (eligible stars and their half), `confirm_lcs` (one light
  curve per star, split like `split_injection_lcs()` so no worker gets the whole `cadences` table), `confirm_stats`
  (mapped per star: the statistic at each period, real and injected), `confirm_cutoffs`, `confirm_verdict`; files via
  `rec_out_targets()`.
- **Committed evidence**: `plans/confirm_stats.csv` (tic_id, half, class, camera, period_d, kind real/injected, depth,
  t0, s, z), `plans/confirm_cutoffs.csv` (one row overall and one per class: sector 98, cadence, range_d, window_d,
  class bounds, n_derive, n_undefined_derive, n_undefined_check, k, cutoff_z, far_hat, far_ci_hi, n_check, check_k, check_ci_lo, check_ci_hi, verdict,
  gate_far_of_record, usable, source "confirm_null"), `plans/confirm_by_camera.csv`, `plans/confirm_power.csv`.
- **Run log**: `plans/run_log.csv` rows with stage `confirm`.

## The gate and pre-registration (defined and tested; not run on real data)

**`confirm_gate(stats, cutoffs, prereg, cfg_confirm)`.** A sector passes when its statistic is at or above that sector's
cutoff of record; CONFIRMED when at least `confirm_min_sectors` pass, else NOT CONFIRMED; INDETERMINATE with the reason
when a sector has no finite statistic or no usable cutoff for its sector and cadence. It refuses when `cutoffs` is not a
`confirm_cutoffs` table (a bare number, or `source` not "confirm_null"), when the period is outside `confirm_range_d`,
when the target star's brightness class is outside the calibrated class bounds, or when the cutoff table's hash differs
from the pre-registration's.

**Pre-registration, by the project's write-once freeze pattern** (as `forecast_freeze()` / `signal_b_freeze()`): a
future plan writes `plans/confirm_prereg_<test>.csv` (tic_id, signal, named_period_d, sectors, cutoff_file,
cutoff_sha256, owner_decision) and its `.sha256` once, committed before the test's data is fetched. `confirm_gate()`
reads it through `confirm_prereg_read()`, which checks the hash and a non-empty `owner_decision`, and the gate's result
file is itself write-once (refused if it already exists). No git state is read. This plan writes no pre-registration.

## Tests (written first; each seen red, the red run recorded in the dated note)

1. **Guard: the gate never reuses the survey cutoff** (tests/testthat/test-confirm.R). (a) `confirm_gate()` errors when
   given `signal_b_cutoff(threshold, "flipped_q99")`, a bare number or a threshold table (this carries #21). (b) Graph
   check like test-control.R: nothing upstream of `confirm_cutoffs` matches `threshold`, `threshold_file`,
   `signal_b_cutoff_snr` or `cfg_control`; falsification: `signal_b_search_result` does depend on `threshold`. (c)
   R/confirm.R, comments removed, never mentions `control_cutoff_metric`, `flipped_q` or `signal_b_cutoff`. Seen red: in
   a scratch copy, feed `signal_b_cutoff_snr` into `confirm_cutoffs`; (b) and (c) fail; revert.
2. **The budget.** `confirm_sector_far(0.01, 3, 2)` satisfies the binomial equation to 1e-10; k = n = 1 gives alpha. Red:
   Bonferroni alpha / n fails.
3. **The cutoff rule.** On synthetic statistics 1:N the cutoff is the expected order statistic and the next lower value
   breaks the bound.
4. **The check can go red.** On synthetic check-half statistics drawn with a known excess (rate 3p) the verdict is FAIL;
   with the excess in one class only it is FAIL; at rate p it is PASS; with 20 stars it is INDETERMINATE.
5. **The statistic.** On a synthetic light curve with a box at P, z exceeds that of the same curve without it; the trial
   grid is identical for both; multiplying the noise by 3 leaves the null z distribution's quantiles unchanged within
   Monte Carlo error (the standardisation works), while raw s moves. z is non-decreasing across the `inj_depths` above the synthetic noise level and exceeds
   a fixed high value at depth 1e-2; seen red with the off-window mask removed.
8. **Undefined z.** Too few finite off windows, a MAD under the floor: z is undefined, counted as an exceedance in
   `confirm_cutoff()` / `confirm_check()`, and the gate returns INDETERMINATE; red against a stub that drops such stars.
   With more undefined stars than the bound allows, `confirm_cutoff()` returns no cutoff, usable FALSE, INDETERMINATE.
6. **Pre-registration.** A missing file, a changed hash, an empty `owner_decision`, an existing result file each refuse;
   a clean one passes.
7. **Settings.** Every `confirm_` key is in `CONFIG_STAGES$confirm`; no setting value typed in R/confirm.R.

## Cost (from plans/run_log.csv)

Plan 0011's null draws took 210.66 s wall on 6 workers for 1,000 draws of two nulls: about 0.63 CPU-s per full-grid
spectrum (1.3 in Sector 32). The window holds about 0.5% of the full grid, so per-call overhead dominates; bound 0.63 s.
756 eligible stars (round-2 review count) x (1 real + 3 injected depths) spectra over 10-12.5 d (about 1% of the full
grid's frequencies), each twice (unmasked for s(P), masked for s_off) = about 6,000 spectra: at most 1.1 CPU-hours,
about 32 min wall on the project's 2 crew workers. The first 20 timed spectra are logged; if they project more than `confirm_max_wall_hours`, the run
stops and a dated note is written first. Offline, in this worktree against an APFS clone (copy-on-write) of the main
checkout's `_targets/` and `data/`; `tar_outdated()` recorded first, and no network target may be outdated.

## Done when

- `cfg_confirm` in config.R; tests 1-8 seen red and green.
- `plans/confirm_cutoffs.csv` committed: a Sector 98 cutoff on z for periods in 10-12.5 d with its estimated
  false-alarm rate and interval, the held-out verdict overall and per class, and the gate's false-alarm rate of record;
  `plans/confirm_by_camera.csv` and `plans/confirm_power.csv` committed.
- `confirm_gate()` and `confirm_prereg_read()` exist and are tested; no target calls the gate.
- A dated note records the run, the red runs, and `tar_outdated()` showing no `signal_b_*` or `forecast_*` target
  changed, A's frozen hash still matching.
- #21 status stated in the PR: criterion 1 met for Sector 98 QLP cadence and periods 10-12.5 d only; criterion 2 met;
  criterion 3 met as a mechanism. Applying it to signal B needs cutoffs for Sectors 6 and 32 (population light curves
  for those sectors are not held offline: a request plan) and an owner decision, so the issue stays open with that as its
  remaining step.

## Limits

- Nothing here says whether TIC 4206066's signal B is real.
- B's values in `plans/signal_b_search.csv` were seen before this rule was written (the 11.12 d Sector 6 peak even
  earlier, #9), so any B test on Sectors 6, 32 or 98 is post hoc whatever the cutoff; only sectors unseen at
  pre-registration (110 onward) give a clean test.
- The cutoff is for one star population, one sector and one cadence (Sector 98, QLP 200 s binned to 10 min), periods
  10-12.5 d. The standardisation and the class check reduce, but do not remove, star-to-star differences: the rate is
  checked per brightness class, not per star.
- Stars on one camera share systematics, so exceedances may cluster and the intervals are too narrow; the by-camera
  table shows it, unjudged.
- z uses the star's own other windows as its reference; a star with a real signal elsewhere in 10-12.5 d has a wider
  reference (conservative for P).
- Eligible stars with an unknown real signal at a named period raise the cutoff (conservative).
- The 2-of-3 combination assumes independent sectors and does not require a consistent phase across sectors.
- A PASS bounds the per-sector rate only to about the check half's upper bound; the gate rate of record says what that
  allows.

## Dated notes

Nothing above this heading is edited. Each note is dated and only appended.
