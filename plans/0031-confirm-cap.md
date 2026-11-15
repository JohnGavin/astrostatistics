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

### 2026-11-15: implementation, red runs, the run and its result

**Where the code differs from the plan (each the smallest change consistent with its intent, chosen before any result).**
1. Names. Functions: `confirm_z_rule()`, `confirm_capped()`, `confirm_fresh_sample()` (plus `confirm_fresh_stack()`), `confirm_fresh_fetch_one()`, `confirm_fresh_prepare()`, `confirm_fresh_prep_one()`, `confirm_fresh_sector_status()`, `confirm_fresh_eligible()`, `confirm_fresh_lc_list()`, `confirm_fresh_stats_one()`, `confirm_recompute()`, `confirm_fresh_cutoff_tables()`, `confirm_posthoc_tables()`, `confirm_fetch_projection()`, all in R/confirm_fresh.R. Two are not named as the plan names them (`confirm_fresh_lc_list`, `confirm_fresh_cutoff_tables`) because a function with the same name as a target would make the target depend on itself. The per-sector targets are generated from `confirm_fresh_sectors` (`confirm_fresh_listfile_s6`, `..._list_s6`, `..._sample_s6`, and the same for 32), not typed.
2. Plan 0030's own test 7 (tests/testthat/test-confirm.R) asserted that every `confirm_` key of CONFIG is in the stage `confirm`. The plan's new keys all start with `confirm_` and live in the stage `confirm_fresh`, so that test now accepts a key in either stage (one line; the assertion that no key is in neither stays). `CONFIG_STAGES$confirm` is unchanged, which test 6 of this plan checks. The config-deps snapshot was reviewed (`.new.md` diff): the only differences are the eight new keys (the index numbers after them shift), the stage `confirm_fresh` and the target `cfg_confirm_fresh`; accepted.
3. The new targets exclude the claims file's stars through targets of their own (`confirm_fresh_claims_file`, `confirm_fresh_exclude`), not through plan 0030's `confirm_exclude`, so that no plan 0030 computed target is an ancestor and none is built by this run. They read `cfg_confirm` as the plan says; that settings target is the one plan 0030 target that was built (below).
4. The first 50 fetches were timed by a pre-run script using the pipeline's own `confirm_fresh_sample()` and `confirm_fresh_fetch_one()` (25 per sector, the first 25 stars of each sample), not inside `tar_make()`, which cannot stop after 50 branches. Mean 0.612 s per fetch (6,912,000 bytes in all); `confirm_fetch_projection()` gives 0.0425 h on the 8 workers (0.340 h serial) against `confirm_fetch_max_hours` 2: no stop. The 50 files were then fetched again by the run (about 7 MB).
5. Eligible star: "fetch ok" means the file reduced to at least one cadence. Three stars fetched ok but kept no cadence after the quality and finite-row reduction (Sector 6: TIC 322818750, 119690785; Sector 32: TIC 170849433). They are ineligible, recorded with a reason, and counted under `n_ineligible_other` (not `n_fetch_failed`, which counts a fetch that did not return ok). The first run recorded their reason as "fetch ok: no message" (a wrong text: the reason string had no branch for them); a test for the right text was written and seen red (failed=2), the text was fixed, and Part B was rerun from the cached fetches (2,010 targets rebuilt, 144.5 s). Only `plans/confirm_fresh_fetch.csv`'s `reason` text for those three rows changed; the statistics, the draws and every cutoff table row are unchanged.
6. The stop rules are applied per sector inside the pipeline: `confirm_fresh_sector_status()` marks a sector not scored (its overall cutoff row INDETERMINATE with the reason, no cutoff, never usable, no statistic computed), rather than halting `tar_make()`. The failure share is of the sampled stars and the missing-TESSMAG share is of the fetched stars. Neither fired.
7. Columns beyond the plan's. Cutoff table: `spread_rule`, `evidence`, `usable_reason` (the post hoc text for Part A, else NA), `n_capped_derive`, `n_capped_check`, and per sector `n_target_list`, `n_removed_claims`, `n_removed_sampled`, `n_sampled`, `n_fetch_failed`, `n_no_tessmag`, `n_ineligible_other`, `n_eligible`. Statistics table: `sector`, `tessmag`, `exptime_s`, `n_transits`, and `z_0030` (confirm_stat()'s own z under the old rule; `z` is the capped one). `n_transits` is the number of epochs t0 + kP (t0 the star's own injection phase draw) inside the binned curve with a binned point within half the longest box duration. One extra evidence file, `plans/confirm_fresh_report.csv`, holds the unjudged splits the plan asks for (check-half exceedances by capped / not capped, by `n_off`, by transits covered); the camera and period-bin tables are `plans/confirm_fresh_by_camera.csv`. Part A's by-camera and report tables are computed by the target but only its cutoff and power tables are committed, as the plan names them.
8. The fetched items keep only the manifest (with the sector) and the four cadence columns the statistic reads (no quality-bit tables).

**Tests written first.** Before any of R/confirm_fresh.R existed, the new test file's first run gave `failed=4 error=14 skipped=0 passed=8` (no stage `confirm_fresh`, no function). With the code written, each test was made red once by a named planted fault in a scratch edit, restored after each (`cmp` of the three edited files against backups: identical every time); the filter was `confirm-fresh`:
- Test 1 (the cap): `min()` instead of `max()` in the denominator: failed=10 (the exactness and strict-inequality expectations; the strict test is the one the plan names); a cap that returns undefined for mad < f * median: failed=9.
- Test 2 (the old rule is reproducible): the rule ignored in `confirm_recompute()`: failed=9 (the committed-table reproduction and the synthetic equality); one column altered (the check upper bound plus 1e-3): failed=1 (the equality with the unchanged `confirm_cutoffs_tables()`).
- Test 3 (fresh stars are fresh): the Sector 98 sample exclusion removed: failed=1.
- Test 4 (part A is never usable): the override removed: failed=4 (`usable` TRUE, no `usable_reason`, and the gate decides instead of returning INDETERMINATE).
- Test 5 (the guard carried from 0030): `threshold` made an argument of `confirm_fresh_ids` in `_targets.R` and `signal_b_cutoff` written into R/confirm_fresh.R: failed=6 (five targets now have the survey cutoff upstream, and the text guard).
- Test 6 (settings): `4031L` typed in R/confirm_fresh.R: failed=1.
- Test 7 (fetch failures recorded): a fetch error returning NULL instead of a recorded status: failed=1 error=1.
- Test 8 (scaled preparation): scaling removed: failed=11; rounding removed (gives 81 at 1799.9999 s): failed=5.
- Test 9 (plan 0030 untouched): a scratch edit of R/confirm.R: failed=1.
- The empty-cadence reason test (item 5): failed=2 before the fix.
Green after restoring: the new test file passes (the last full-suite totals are in the CHANGELOG entry). Plan 0030's test file stays green (142 expectations).

**Before the run.** `parse("_targets.R")` succeeded. `tar_outdated()` in this clone's store: 129 targets; among the new targets' ancestors, only the new targets and `cfg_confirm` were outdated (28 listed). Plan 0030's own computed targets (12: `confirm_exclude`, `confirm_claims_file`, `confirm_ids`, `confirm_lcs`, `confirm_stats`, `confirm_cutoffs`, `confirm_verdict`, `confirm_tables`, the four `out_confirm_tables_*`) are outdated here before and after, because plan 0030's run was made in a worktree's store and main's store never held them; so "none outdated" cannot be shown literally, and what is shown instead is below. 25 `signal_b_*` / `forecast_*` targets were outdated before and are outdated after, none built.

**The run.** `scripts/run_pipeline.R confirm_fresh --names=` the six `out_confirm_fresh_tables_*` targets: 6,020 built, 10 skipped, 0 errored, 537.4 s wall on 8 workers (2,000 fetches, 276,373,440 bytes in the fetch table; free disk 89.0 GiB before). Rerun after item 5: 2,010 built, 4,023 skipped, 144.5 s. Part A: `confirm_posthoc` with the two committed files, 3 built, 6.9 s, no light curve read. Rows in `plans/run_log.csv` (stages `confirm_fresh` twice, `confirm_posthoc` once, append-only) and `plans/pipeline_metrics.csv`.

**Result, Part B (cutoffs of record).** No stop rule fired: 0 of 1,000 sampled stars failed to fetch in either sector, 0 fetched stars lacked TESSMAG.

| | Sector 6 (QLP 1800 s binned to 10 min) | Sector 32 (QLP 600 s binned to 10 min) |
|---|---|---|
| stars in the list / removed as claimed / removed as in the Sector 98 sample | 1,008,178 / 1 / 578 | 561,157 / 1 / 738 |
| sampled / fetch failures / no TESSMAG / eligible (derivation + check) | 1,000 / 0 / 0 / 998 (499 + 499) | 1,000 / 0 / 0 / 999 (500 + 499) |
| cutoff z | 5.811 | 3.392 |
| derivation exceedances | 20 of 499 (0.0401; upper bound 0.0577, at most p = 0.0589) | 20 of 500 (0.0400; 0.0576) |
| check exceedances | 21 of 499 (0.0421; 95% interval 0.0284 to 0.0600) | 24 of 499 (0.0481; 0.0334 to 0.0670) |
| verdict | **PASS** (overall upper bound 0.0600 <= 2p = 0.1178; no class lower bound above p) | **PASS** (0.0670; no class lower bound above p) |
| worst class upper bound | class 1: 0.0890 | class 2: 0.0961 |
| gate false-alarm rate of record | 0.0223 | 0.0259 |
| usable | TRUE | TRUE |

Predictions: Sector 32 70% PASS, Sector 6 55% PASS; both PASS (one observation each; it neither confirms nor refutes the stated probabilities). Both cutoffs are of record for the cadence and period range stated; neither is a gate result for any star (the gate was not run).

Unjudged, reported: the cap binds on many stars (capped: Sector 6 159 of 499 derivation and 150 of 499 check stars; Sector 32 89 of 500 and 90 of 499). Among check stars the exceedance rate is higher where the cap binds: Sector 6 capped 11 of 150 (0.073) against 10 of 349 (0.029); Sector 32 capped 10 of 90 (0.111; 95% interval 0.062 to 0.181) against 14 of 409 (0.034). The pooled rate is valid by construction; this is the movement of exceedances from other stars to low-spread stars that the plan said the brightness-class check could not see, and the Sector 32 capped group's interval lies wholly above p. By camera Sector 32 camera 2 has 10 of 104 (0.096). `n_off` is 23 for every star (25 lattice windows minus the two the named period's window overlaps). Transits of the named period covered by the check stars: Sector 6 zero 32, one 201, two 265, three or more 1; Sector 32 one 61, two 411, three or more 27. Power (reported only, injected box depths 1e-3, 3e-3, 1e-2, overall): Sector 6 0.112, 0.365, 0.822 (optimistic: the box is not smeared over the 30-minute exposure); Sector 32 0.212, 0.585, 0.948; by class it is far higher for the brightest class at the two shallow depths (Sector 6 class 1 at 1e-3: 0.270, classes 2 and 3 about 0.04).

**Result, Part A (post hoc, never usable).** Sector 98 with the cap, from the committed statistics: z is defined for all 756 stars (70 derivation and 81 check stars are capped); cutoff z 6.582; derivation 14 of 378 (0.037, upper bound 0.0573); check 9 of 378 (0.024; interval 0.0125 to 0.0412); verdict PASS, gate rate of record 0.0211, and `usable` FALSE with `usable_reason` "post hoc: rule chosen after seeing these stars". The unchanged `confirm_gate()` returns INDETERMINATE for it (tested). Power overall 0.235, 0.741, 0.937. Because the cap was chosen after seeing these stars, this is not evidence for the rule; Part B is.

**What is shown about plan 0030 and the frozen evidence.** (a) `git diff --no-ext-diff origin/main -- R/confirm.R` is empty. (b) The commands and patterns of all 269 targets of origin/main (extracted with `git archive`) are identical to the same targets here (13 plan 0030 targets compared: all identical); 31 targets exist only here and all are `confirm_fresh_*`, `confirm_posthoc_*`, `cfg_confirm_fresh` or their `out_` files. (c) Every one of the 3,491 targets in the store before the run is unchanged after it in data hash, command, dependencies, time and size. (d) `tar_outdated()` after: 99 targets, the 129 before minus the 30 of them that were built (29 new targets and `cfg_confirm`; the two exclusion targets of item 3 were added after that list was taken and are also built and up to date); nothing became outdated; the 12 plan 0030 computed targets and the 25 `signal_b_*` / `forecast_*` targets are exactly as before and none was built. (e) `plans/forecast_s110.sha256` still matches `plans/forecast_s110.csv` (f49544e0c980152fa443f1e6d52002b68e7efe4afcc1b4a0ae4c41a2958a4bca).

**INDETERMINATE and not done.** Nothing in this plan says whether signal B is real, and no gate was run. A future test needs one cutoff table holding every pre-registered sector (the gate needs the table's `n_sectors` to equal their count); this run gives usable cutoffs for Sectors 6 and 32 only, so it cannot be assembled from these outputs alone. The 2-of-3 combination still assumes independent sectors. #21: criteria 1 and 2 are met for Sector 6 at QLP 1800 s (binned to 10 min) and Sector 32 at QLP 600 s (binned to 10 min), for periods 10 to 12.5 d, with the rates of record above; Sector 98 has no usable cutoff (Part A is post hoc, plan 0030's is INDETERMINATE).
