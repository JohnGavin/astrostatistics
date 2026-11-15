# 0031: the confirmation cutoff with a capped spread, checked on sectors it was not designed on (GitHub #21)

Written and committed before any code for it exists and before any run (first commit of branch `b-confirm-cap`,
2026-11-15, owner "go" on the recommendation in the session of that date). Plan 0030 and its dated notes are not
edited; its result (no cutoff, INDETERMINATE, `plans/confirm_cutoffs.csv`) stands as the record of that rule.

**Charter limit (ISSUES.md #1, amendment 2026-11-14), unchanged.** This plan builds pipeline machinery and its
false-alarm evidence for any star and any named period. It computes nothing on TIC 4206066, compares nothing with
`plans/signal_b_search.csv`, runs no gate on real data, writes no pre-registration and freezes no forecast.

## Question

Plan 0030 made z undefined when the spread of a star's other windows (mad(s_off), the median absolute deviation, R's
scaled `stats::mad`) was under `confirm_mad_floor` (0.05) times their median, and counted every undefined z as a false
alarm. The floor was meant for the degenerate case (every window has the same best SNR: 20 stars), but it sat near the
20th percentile of ordinary stars, so 70 of 378 derivation stars were automatic false alarms and no cutoff could meet
the budget. With the spread **capped from below** instead of the star being dropped, is there a cutoff on z with the
stated per-sector false-alarm rate, and does it hold on held-out stars, in sectors whose data played no part in choosing
the rule?

## What changes, and what does not

**One change: the denominator.** z(P) = (s(P) - median(s_off)) / max(mad(s_off), f * median(s_off)), f =
`confirm_mad_floor`, value **unchanged at 0.05**. z is undefined only when fewer than `confirm_min_off_windows` off
windows are finite, or when median(s_off) is not positive (then no cap exists). Undefined z still counts as an
exceedance in derivation and check, and is INDETERMINATE at gate time.

Where plan 0030's z was defined the two rules agree exactly (there mad >= f median). For the stars 0030 dropped, the
capped z is at most the raw (s - med) / mad whenever s >= med, so a star cannot pass because its spread happens to be
tiny. The pooled false-alarm rate stays valid (the cutoff is an empirical quantile over exchangeable stars), but the cap
can move exceedances between low-spread and other stars, which the brightness-class check cannot see (low spread is
spread evenly over classes: 20/115, 23/130, 27/133 in `plans/confirm_cutoffs.csv`). So the check-half exceedances are
also reported by capped / not capped, unjudged (Limits).

**Everything else is plan 0030 as written**: the statistic s(P), the one Ofir grid over `confirm_range_d`, the lattice
of windows, the masked off windows, the named period drawn per star in [10 + w, 12.5 - w], the brightness classes at the
eligible stars' terciles, the per-sector budget p from P(Binomial(n, p) >= k) = `confirm_far` (0.0589 for 2 of 3 at
0.01), the cutoff rule (smallest observed z whose one-sided Clopper-Pearson upper bound at `confirm_conf` is at most p),
the three-outcome held-out check (FAIL if any class's or the overall lower bound exceeds p; else PASS if the overall
upper bound is at most 2p; else INDETERMINATE), the false-alarm rate of record from the worst class, the camera and
period-bin tables reported unjudged, power by injection reported only, and the gate and its pre-registration checks.

A new setting `confirm_spread_rule` ("undefined" = plan 0030, "cap" = this plan) selects the rule in the new code
only. Its value for every target in this plan is "cap". **Plan 0030's code is not edited** (`confirm_stat()`,
`confirm_stats_one()`, `confirm_cutoffs_tables()` and everything they call stay byte-identical), so its targets stay up
to date: the capped z is computed by a new function from the columns `confirm_stat()` already returns (`s`, `med_off`,
`mad_off`, `n_off`), and the new tables are built by new wrappers.

## Why the evidence comes from new sectors

The cap was chosen **after** seeing that plan 0030's floor removed ordinary Sector 98 stars, and after the spread's
quartiles on those stars (0.052, 0.064, 0.078) were read. A cutoff derived and checked on those stars is therefore post
hoc in its method, however the halves are split. So:

- **Part A (post hoc, labelled so): Sector 98 with the cap.** Recomputed from the committed `plans/confirm_stats.csv`
  (it holds s, median(s_off), mad(s_off), n_off, half and class for all 1,890 rows, so no light curve is re-read; it
  has no `tessmag`, so the class bounds are read from `plans/confirm_cutoffs.csv`): the cutoff, the check and power, written with `evidence = "post hoc: rule chosen after seeing these stars"`. It is reported, and the gate
  refuses it as a cutoff of record (`usable` is FALSE whatever its verdict, with that reason).
- **Part B (the test): fresh stars in Sectors 6 and 32.** These are the sectors a future signal B test would need
  cutoffs for (plan 0030, Done when). For each sector separately: a new random sample of stars from that sector's QLP
  target list, never searched or scored by this project, split into derivation and check halves, cutoff and check by
  the rule above. These are the cutoffs of record.

## Part B in detail

**Stars.** For each sector S in `confirm_fresh_sectors` (6, 32): download the QLP target list
(`https://archive.stsci.edu/hlsps/qlp/target_lists/s000S.csv`, via the existing `download_target_list()`; the URL
pattern is a setting, not typed in code), shuffle with `confirm_fresh_seed` (4031L, arbitrary, fixed now; `withr::with_seed`), and take the first
`confirm_fresh_n` (1000) stars after removing: every star of the claims file (`control_claims_file`, which includes TIC
4206066), and every star in the Sector 98 sample (`sampled_tic`), so no star whose light curve this project has seen
enters the null. The number each exclusion removed is recorded. Not selected on any statistic; no variable-flag exclusion (the variable flag exists only for Sector 98; an
unflagged variable star raises the cutoff, which is conservative; Limits).

**Light curves.** Fetched with `fetch_reduce_sector(tic_id, S, cfg_fetch)` (the existing code, its retry and timeout
settings); a star whose file is missing or fails to reduce is recorded with its reason and left out (counted in the
cutoff table, not in the null; a fetch failure is not chosen on the statistic). **Stop rule:** if more than
`confirm_fetch_max_fail_share` (0.2) of a sector's fetches fail, that sector is not scored (INDETERMINATE, "fetch
failures": an outage is not a sample), and a dated note is written first.

**Preparation: the segment minimum scaled to the cadence, as the timing stage did for signal B's own Sectors 6 and 32**
(`timing_prepare_sector()`, R/transit_timing.R). `seg_min_points` (720) means one day at 200 s; unscaled it is 15 days
at 30 min, which drops every Sector 6 segment (plan 0011's record: `too_few_points` for Sector 6 with settings
unchanged). So inside the new `confirm_fresh_stats_one()`, each fresh star's light curve is prepared by
`prepare_lc()` and `bin_lightcurve()` with `scale_search_cfg(cfg_search, exptime_s, 200)` settings, then passed to the
unchanged `confirm_stat()` (which takes a binned curve). `exptime_s` = the median cadence spacing of that star's light
curve in seconds (`median(diff(time)) * 86400`, as `timing_prepare_sector()` takes it), **rounded to the nearest
second before scaling**, so floating point and barycentric spacing cannot change the minimum from star to star. Minima:
80 at 1800 s (Sector 6), 240 at 600 s (Sector 32). No other
setting changes; `bin_minutes` 10 leaves 30-min and 10-min points as they are.

**Eligible star** (fixed now; plan 0030 used `search_status == "ok"`, which fresh stars never get): fetch ok, at least
`min_binned_points` binned points after the scaled preparation, and a finite `TESSMAG` in the light curve header (for
the classes; `manifest$tessmag` from `fetch_reduce_sector()`). Each ineligible star is recorded with its reason. **Stop
rule:** if more than `confirm_fetch_max_fail_share` (0.2) of a sector's fetched stars have no finite `TESSMAG`, that
sector is not scored (INDETERMINATE, "no magnitude in the header") and a dated note is written first.

**Draw order.** The split, the named periods and the injection phases are drawn as `confirm_eligible()` draws them:
eligible stars ordered by `tic_id`, then the seeded draws, so the same stars and seeds give the same halves and periods.

**Everything else per sector**, unchanged from plan 0030: split
(`confirm_split_seed`), one named period per star (`confirm_period_seed`), classes at that sector's eligible stars'
terciles, cutoff, check, camera and period-bin tables, power with `confirm_inject_seed`. One cutoff table row set per
sector and cadence (`sector`, `cadence` columns). The cadence label names the native cadence, because the gate matches
on it: `sprintf("QLP %g s binned to %g min", exptime_s_median, bin_minutes)`, with the sector's median `exptime_s`
rounded to the nearest second (expected "QLP 1800 s binned to 10 min", "QLP 600 s binned to 10 min"). The sector
column is the fresh sector, not `cfg_confirm$sector`.

**Also reported per sector, unjudged:** check-half exceedances by capped / not capped and the capped share; the
distribution of `n_off`; the number of transits of the named period each star's light curve covers.

**Prediction (fixed now).** Sector 32: 70% PASS. Sector 6: 55% PASS (30-min cadence, fewer points per transit, so
more single-feature stars and wider spreads of the statistic). Part A: not predicted (post hoc).

## Where it lives

- **config.R, new stage `confirm_fresh`** (`cfg_confirm_fresh`, in `CONFIG_STAGES`), so `cfg_confirm` and every plan
  0030 target stay unchanged and up to date: `confirm_spread_rule` ("cap"), `confirm_fresh_sectors` c(6L, 32L),
  `confirm_fresh_n` 1000L, `confirm_fresh_seed` 4031L, `confirm_target_list_pattern`
  ("https://archive.stsci.edu/hlsps/qlp/target_lists/s%04d.csv"), `confirm_fetch_max_hours` 2,
  `confirm_fetch_max_fail_share` 0.2, `confirm_ref_exptime_s` 200. The new targets read
  `cfg_confirm` and `cfg_confirm_fresh`; the 0030 targets read only `cfg_confirm`, and the 0030 functions
  are not edited.
- **R/confirm_fresh.R (new file; R/confirm.R is not edited)**: `confirm_z_rule(s, med_off, mad_off, n_off, rule,
  cfg_confirm)`; `confirm_fresh_sample()`; `confirm_fresh_stats_one()` (scaled preparation, then the unchanged
  `confirm_stat()`, then `confirm_z_rule()`); `confirm_recompute()` (cutoff, check, camera, power from a stats table and
  class bounds), reusing the unchanged `confirm_cutoff()` and `confirm_check()`.
- **_targets.R, section 10i**: per fresh sector, a target-list file target, `confirm_fresh_ids`, fetched and reduced
  light curves (dynamic branches over stars, as `fetched`; split so no worker receives a whole sector), `confirm_fresh_stats`,
  cutoffs and verdict; `confirm_posthoc` for Part A. Plan 0030's targets and committed outputs are not changed (they stay
  the record of the "undefined" rule); `tar_outdated()` before and after must show none of them outdated.
- **Committed evidence**: `plans/confirm_fresh_stats.csv`, `plans/confirm_fresh_cutoffs.csv`,
  `plans/confirm_fresh_by_camera.csv`, `plans/confirm_fresh_power.csv`, `plans/confirm_fresh_fetch.csv` (per star:
  sector, status, reason, bytes, seconds), `plans/confirm_posthoc_cutoffs.csv`, `plans/confirm_posthoc_power.csv`.
  Light curves stay in `data/` (gitignored), not committed.
- **Run log**: `plans/run_log.csv` rows with stage `confirm_fresh` and `confirm_posthoc`.

## Tests (written first; each seen red, the red run recorded in the dated note)

1. **The cap.** On synthetic inputs: mad = 0 gives finite z = (s - m) / (f m); mad >= f m gives exactly the raw
   (s - m) / mad (and 0030's z); for 0 < mad < f m and s >= m, capped z <= raw (s - m) / mad (property test over random
   inputs) and strictly below it when s > m (a stub using min() instead of max() returns the raw value and fails the
   strict test); median <= 0 or too few windows: undefined. Red: the min() stub, and a stub returning undefined for
   mad < f m.
2. **The old rule is reproducible.** With rule "undefined", `confirm_recompute()` on the committed
   `plans/confirm_stats.csv` and the class bounds of `plans/confirm_cutoffs.csv` reproduces that table: verdict,
   reason, n_derive and n_undefined_derive per row exactly, far target and sector budget to 1e-12. Red: rule ignored.
   **And where a cutoff exists:** on synthetic statistics with a cutoff, `confirm_recompute(rule = "undefined")` equals
   the unchanged `confirm_cutoffs_tables()` on every column except sector and cadence (check bounds, class verdicts,
   rate of record, camera table, power). Red: one column of the re-implementation altered.
8. **Scaled preparation.** In `confirm_fresh_stats_one()`, on a synthetic 30-min light curve of 27 d in two orbits
   (times built by floating-point steps, so the raw median spacing is just under 1800 s), unscaled settings leave fewer
   than `min_binned_points` points and the scaled ones keep both orbits; the scaled minimum is exactly 80 at 1800 s and
   240 at 600 s. Red: scaling removed; rounding removed (gives 81).
9. **Plan 0030 untouched.** `git diff --no-ext-diff origin/main -- R/confirm.R` is empty and `tar_outdated()` lists
   no 0030 target (checked in the run, recorded in the note).
3. **Fresh stars are fresh.** `confirm_fresh_sample()` never returns a star in the claims file or in `stars`; same seed,
   same sample; the sample does not depend on any statistic (the function's only inputs are the target list, the two
   exclusion lists, n and the seed: checked by its formals). Red: exclusion removed.
4. **Part A is never usable.** `confirm_recompute()` sets `usable = FALSE` (reason "post hoc: rule chosen after seeing
   these stars") whenever `evidence` starts with "post hoc", whatever the verdict, so the unchanged `confirm_gate()`
   returns INDETERMINATE for it (the gate reads `usable`, not `evidence`). Red: the override removed.
5. **Guard carried from 0030.** Plan 0030's test 1 (no path from `threshold`, no survey cutoff in R/confirm.R) extended
   to every new target.
6. **Settings.** Every new key in `CONFIG_STAGES$confirm_fresh`; no setting value typed in R/confirm.R (0030's test 7).
7. **Fetch failures are recorded, not dropped silently.** A fake fetch returning an error for one star: the star appears
   in the fetch table with its reason and is counted in the cutoff table's excluded count.

Plan 0030's tests stay green.

## Cost

Part A: seconds (a recomputation from a committed CSV). Part B: plan 0030 took 135 s wall for 1,890 statistics on 8
workers, so about 4,000 statistics per sector take under 5 min. The fetch dominates: 2,000 light-curve files. Plan
0030 did not fetch; the Sector 98 stage-1c fetch in `plans/run_log.csv` gives the per-file rate (read it, do not
assume). The first 50 fetches are timed; if they project more than `confirm_fetch_max_hours`, the run stops and a dated
note is written first. Disk: the Sector 98 sample's cadences are 128 MB for 1000 stars at 200 s; Sectors 6 and 32 have
fewer cadences per star, so under 128 MB each is expected; `df` is checked first (the project's disk guard).

## Done when

- Tests 1-9 seen red and green; plan 0030's tests green.
- Part A table committed, labelled post hoc, refused by the gate.
- Part B: a cutoff, its held-out verdict overall and per class, and the gate rate of record for each of Sectors 6 and
  32, or the reason there is none; camera, period-bin, power and fetch tables committed.
- A dated note records the run, the red runs, the predictions against the outcome, and `tar_outdated()` showing no
  `signal_b_*`, `forecast_*` or plan 0030 target changed, and A's frozen hash still matching.
- #21: states which criteria are met for which sectors and cadences. Applying the gate to signal B is still a separate
  owner decision and pre-registration; any test of B on Sectors 6, 32 or 98 is post hoc for B (its values were seen
  first), so only Sector 110 onward is a clean test of B.

## Limits

- Nothing here says whether signal B is real.
- The cap is a choice made after seeing Sector 98, so Part B, not Part A, is the evidence for it; Part B is clean only
  in the sense that its stars and sectors were not seen. The 0.05 value was not re-chosen.
- Each cutoff is for one sector and cadence and periods 10-12.5 d; QLP's reduction differs between early and later
  sectors, which is why the cutoffs are per sector.
- No variable-star exclusion in Sectors 6 and 32 (conservative).
- The cap keeps the pooled rate but may move exceedances from low-spread to other stars; the capped / not capped table
  shows how much, unjudged.
- Sector 6 is a different regime: the shortest box (0.03 d) holds one or two 30-min points, and with periods of
  10-12.5 d most stars show one or two transits, so z there largely measures one dip standing out. The null stays
  valid; power and meaning are weaker. `inject_box()` does not smear the box over the 30-min exposure, so Sector 6
  power is optimistic.
- Stars on one camera share systematics; the intervals assume independence (camera table unjudged).
- The 2-of-3 combination assumes independent sectors.
- No 2-of-3 gate can run from this plan's outputs alone: the gate needs one cutoff table holding every pre-registered
  sector, with `n_sectors` equal to their count, and this plan gives cutoffs of record for Sectors 6 and 32 only (Sector
  98's is post hoc). A future B test must say which sectors it uses and assemble that table in its pre-registration.
- A PASS bounds the per-sector rate only to about the check half's upper bound; the gate rate of record says what that
  allows.

## Review

Reviewed before commit in two rounds on a stronger model (2026-11-15). Round 1: one critical (unscaled segment minimum
would leave Sector 6 with no stars), one major (editing plan 0030's functions would outdate its targets), six minor;
all fixed above. Round 2: pass, six minor (wording of where the scaling happens, rounding of `exptime_s`, a falsifier
that could not fail, a reproduction test that missed the cutoff branch, the gate's `usable` mechanism and sector set,
missing magnitudes); all fixed above.

## Dated notes

Nothing above this heading is edited. Each note is dated and only appended.
