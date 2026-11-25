# 0026: frozen Sector 110 forecasts for TIC 4206066 with uncertainty, scored by PIT, held in a project database and shown on the dashboard

Written and committed before any code for it exists, before any forecast in
this form was computed, and before any Sector 110 data is public (this file,
first commit of the branch `s110-forecast`, 2026-11-09). Issue: ISSUES.md #27.
Plans 0024 and 0025 stay as they are; nothing in their pre-registered text is
edited.

## Question

Sector 110 observes TIC 4206066 from 2026-10-31 to 2026-11-26, and its data is
expected on MAST from December. Before then, we want to state our own forecast
of each signal-A transit in that window, with an honest uncertainty. The
forecast is frozen in git and scored when the data arrives, against what
happened and against other people's forecasts. The scoring uses the PIT
(probability integral transform: the forecast's cumulative probability at the
observed time; a well-calibrated forecast gives PIT values spread evenly
between 0 and 1).

## Diagnosis: why our dates differ from the pre-registered ones by about 14 h

Read 2026-11-09 from main's committed `plans/transit_times.csv` and
`plans/transit_epoch_ephemeris.csv`, and from the `prereg_ephemeris` target
(`tar_read`, read only). It used a throwaway script; nothing was written.

- Our all-sector ephemeris (plan 0025, fit `all`) has period 3.17725 d. The
  pre-registered one (Zenodo 23175179, `ephemeris_final.json`) has 3.18278 d,
  with its reference time inside Sector 98.
- The two periods differ by 0.0055 d. That is exactly one cycle-count alias step
  between Sector 32 (2020) and Sector 98 (2025): (period squared) / (gap) =
  3.18^2 / 1839 d = 0.0055 d. The two ephemerides count one orbit more or one
  orbit fewer between 2020 and 2025. Both fit Sectors 32 and 98 equally well:
  the mean residual is under 0.5 h in each sector for either one.
- Carried about 110 cycles from Sector 98 to Sector 110, that one-cycle
  difference becomes 110 x 0.0055 d = about 14.6 h. That is the gap seen.
- Sector 6 (2018) should break the tie, but it has one timed transit. Neither
  ephemeris fits it: the residual is +21 h for ours and -25 h for theirs. So
  our choice of alias rests on one weak 2018 time, which is why plan 0025
  calls the cycle count not settled. The fit's reduced chi-squared is 43.
- Sector 98 on its own gives period 3.1821 +/- 0.0016 d. That is about 3
  standard errors from ours and well within 1 of theirs. So the most precise
  sector on its own leans towards their alias.
- Our quoted 1-sigma of about 2 h is therefore wrong as a forecast uncertainty.
  It is conditional on one alias, and it ignores a fit whose scatter is far
  larger than its error bars. The forecast below fixes both.

## Examples first (at most three)

The full loop (forecast, freeze, observe, score, store, show) is built for three
examples before any wider use:

1. **Signal A, Sector 110 (forward).** Nine transits, frozen now, scored from
   December.
2. **Signal A, Sector 98 held out (backtest).** The same method fitted to
   Sectors 6 and 32 only, forecasting Sector 98's timed transits. This can be
   scored now, so the scoring code is exercised and can go red before December.
3. **Signal B (11.13 d), Sector 110 (forward).** Only if the B plan below
   produces a forecast before the data is public. Otherwise the outcome is
   "no B forecast", which is recorded, not hidden.

PIT values from one star are correlated, because all nine transits share one
ephemeris. These examples test the machinery and give one forecast-versus-truth
comparison. They do not test calibration. A PIT histogram needs many
independent forecasts (many stars), which is later work.

## Forecast method (signal A)

1. **Cycle-count hypotheses.** Take the hypotheses plan 0025 already
   enumerates for the fit (`n_hyp` in `transit_epoch_ephemeris.csv`). Each
   hypothesis i gives a weighted linear ephemeris: t0_i, P_i, their covariance
   and chi-squared chi2_i. The same code and settings are used, unchanged.
2. **Scatter scale.** s^2 = max(1, reduced chi-squared of the best hypothesis).
   The fit's errors are multiplied by s, so the forecast admits the scatter the
   data actually show.
3. **Alias weights.** w_i is proportional to exp(-(chi2_i - chi2_min) / (2 s^2)).
   Hypotheses with w_i < 0.001 are dropped and the rest renormalised.
4. **Forecast of transit n.** A mixture of normals: the sum over i of
   w_i N(t0_i + n P_i, s^2 var_i(n)), where
   var_i(n) = var(t0_i) + n^2 var(P_i) + 2 n cov_i.
   It is reported as the mixture median, the central 68% and 95% intervals,
   and every component's mean, sd and weight.
5. **Naive forecast, for contrast only.** The best hypothesis with unscaled
   errors (what the 2026-11-09 table showed). It is stored and shown labelled
   "naive", and is never the score of record.
6. **Other forecasts.** The pre-registered times (Zenodo 23175179, signal A)
   are stored as given. If that record states no uncertainty, they are a point
   forecast: scored by absolute error, with no PIT. An ExoFOP (TESS follow-up
   site) ephemeris enters only through plan 0027 and is scored the same way as
   ours if it gives errors.

## Freezing

- The forward forecast (examples 1 and, if any, 3) is written once to
  `plans/forecast_s110.csv`. Its sha256 goes in `plans/forecast_s110.sha256`,
  and both are committed before 2026-12-01 and before any Sector 110 fetch.
- A target reads the frozen file and checks its hash. It never rewrites it. If
  the file is missing it writes it once, and that commit is the freeze. If the
  hash differs, the pipeline stops.
- A second check recomputes the forecast from the current code and reports any
  difference from the frozen file as drift. Drift is shown, but the frozen
  values stay the forecast of record.

## Observation and scoring (from December, under #27 item 1)

- Sector 110 is timed with plan 0024's per-transit timing and plan 0025's
  sector epoch, with settings unchanged. Each timed transit gives t_obs and
  sigma_obs.
- **PIT** for a transit is the sum over i of
  w_i Phi((t_obs - mu_i) / sqrt(s^2 var_i + sigma_obs^2)).
  It is also computed for the Sector 110 sector epoch. That one is the primary
  score, because it is one independent unit.
- **Also recorded:** the log score (log predictive density at t_obs), the
  absolute error of the median, and whether t_obs is inside the 68% and 95%
  intervals. The pre-registered times get the absolute error and their own
  four-outcome rule (#27).
- **Which alias:** after Sector 110, the weights are recomputed with the new
  times added. The alias that takes over is reported, together with whether it
  is ours, theirs or another.
- **Outcome for our forecast (primary, sector epoch):** PASS if the sector
  epoch's PIT is in [0.025, 0.975]; FAIL if it is outside; INDETERMINATE
  (with its reason) if Sector 110 gives no sector epoch.
- **Must go red once:** a test shifts the backtest's observed times by one
  period / 2 and must give PIT outside [0.025, 0.975] (FAIL), and a test with
  an empty mixture must give INDETERMINATE.

## Storage: one project database

- `data/astro.duckdb` is gitignored and derived. It is written only by the
  `forecast_db` target, the single writer, and rebuilt every run from committed
  files and targets. It holds:
  - `forecasts`: star, signal, source (ours / ours_naive / prereg / exofop),
    sector, cycle n, median, the 68% and 95% bounds, frozen_sha256
  - `forecast_components`: per forecast and alias: weight, mean, sd
  - `observations`: star, signal, sector, cycle n, t_obs, sigma_obs, status
  - `scores`: forecast and observation keys, PIT, log score, absolute error,
    inside_68, inside_95, outcome
- The homes are the committed frozen CSV and the pipeline's tables. The
  database is a derived view and is never edited by hand.

## Dashboard

A "Predictions" page, built from an export of the four tables:

- per transit: date and time (UTC) and BTJD (BJD - 2457000); our median with
  68% and 95% intervals and alias weights; the pre-registered time; ExoFOP when
  present; the observed time and the PIT when present
- an interval chart per transit: one row per source, a dot at the median, bars
  for 68% and 95%, and the observed time when present
- the backtest panel (example 2) with its PIT now
- one sentence on why the sources differ, with every number taken from the
  tables (`data-fact`)
- glossary links: PIT, alias, cycle count, BTJD, predictive interval

## Signal B (11.13 d): how a forecast would be made

No B search output has been looked at for this plan. The 11.12 d peak seen as
the top Sector 6 peak in a post hoc variant (#9) means this search is not blind
to B. The result says so.

1. **Mask A.** Mask A's transits at every alias with w_i >= 0.001 (the window
   is +/- 1.5 durations).
2. **Search.** Run the same BLS search and settings on Sectors 6, 32 and 98,
   with periods restricted to 10 to 12.5 d. Record the peak nearest 11.13 d in
   each sector.
3. **Detection gate (fixed now).** SNR at or above the project's threshold
   (the `threshold` target), with period within 0.05 d of 11.13 d, in at least
   2 of the 3 sectors. Otherwise the outcome is "no B forecast".
4. **Timing and ephemeris.** Use plan 0024's timing and plan 0025's sector
   epoch, unchanged, with B's depth and duration as seed. Then the cycle-count
   hypotheses and the mixture forecast exactly as for A. The alias step between
   2020 and 2025 is about 11.13^2 / 1839 = 0.067 d, so a wide, many-alias
   forecast is expected and is reported as it is.
5. **Their B times.** The parser for the already-fetched ZIP is extended to read
   their B transits. No new request.
6. **Deadline.** A B forecast counts only if frozen (as for A) before the
   Sector 110 data is public. A later one is labelled post hoc and is not
   scored.

## Limits

- This is one star. These results are not a calibration claim.
- The scale s assumes the excess scatter is the same for every transit. If
  Sector 6's single time is wrong, rather than noisy, this is too generous to
  aliases that fit it badly.
- Settings come from config.R (`cfg_forecast`, new); no value in this plan is
  typed into code.

## Dated notes

Nothing above this heading is edited. Each note is dated and only appended.

### 2026-11-10: signal B searched as written; outcome "no B forecast"

The "Signal B" section was run exactly as written, for TIC 4206066, by the
targets `signal_b_search_result` and `signal_b_fc` (ISSUES.md #34). Settings are
in `config.R` under `signal_b_*`; the search, timing and forecast settings are
the project's, unchanged. The values are in `plans/signal_b_search.csv` (one row
per sector) and the outcome in `plans/signal_b_outcome.csv`.

- Mask: signal A's transits at every alias with weight of at least 0.001, within
  1.5 of A's durations of each time (A's duration in that sector, from the
  search spectrum the timing already uses).
- Search: the same BLS settings on Sectors 6, 32 and 98, periods 10 to 12.5 d.
  The peak nearest 11.13 d among the three the search reports, per sector:

| Sector | Peak period (d) | SNR | Depth (ppm) | Duration (d) |
|---|---|---|---|---|
| 6 | 11.12 | 11 | 1100 | 0.05 |
| 32 | 11.51 (the strongest trial period within 0.05 d of 11.13 d is 11.09, SNR 4) | 4 | 560 | 0.03 |
| 98 | 11.13 | 9 | 940 | 0.05 |

- Gate (fixed in this plan): SNR at or above the project's threshold, within
  0.05 d of 11.13 d, in at least 2 of 3 sectors. The threshold is the
  `flipped_q99` row of the `threshold` target, the cutoff the controls use: 52.
  No sector passes (0 of 3), so the outcome is **no B forecast**. The outcome
  would be the same under the 95th-percentile row (14): the two sectors with a
  peak at the right period (6 and 98) stay below it.
- No B forecast was computed or frozen, so no file `plans/forecast_s110_b.csv`
  exists. Had the gate passed, B would have been frozen in that file and not in
  `plans/forecast_s110.csv`, because A's freeze (sha256 beginning f49544e0)
  predates B and is never rewritten; the pipeline checks A's hash on every run
  and it matched.
- This search is not blind to B. The 11.12 d peak in Sector 6 is the one seen as
  the top Sector 6 peak in the post hoc variant (ISSUES.md #9), before this plan
  was written. Its SNR here, with A masked, is far under the cutoff, so the
  result is a failed gate, not a missed one.
- The pre-registered record's B transits: not read. The record's ZIP is
  downloaded to a temporary file and deleted after signal A is read, so no copy
  is held locally and no request was made. `parse_prereg_ephemeris_b()` and the
  target `prereg_ephemeris_b` (R/prereg_b.R) read B from the same ZIP member
  after one request; the outcome for this item is INDETERMINATE until then.
- Not exercised on real data: B's timing, sector epoch and mixture forecast,
  because the gate failed. Those paths are tested on stand-in fits only
  (`tests/testthat/test-signal-b.R`).

### 2026-11-11: scoring rules fixed before any Sector 110 data (owner "go"; ISSUES.md #30, #32)

Written before any Sector 110 data is public and before any Sector 110 fetch.
Nothing above is edited; where this note and the text above differ, this note
governs the Sector 110 scoring.

1. **The pre-registered times are scored with their stated uncertainty (#30).**
   The re-downloaded record (plan 0028) states a 1-sigma uncertainty for every
   predicted time of both signals (`sigma_pred_min`; parsed into
   `plans/prereg_uncertainty_epochs.csv`, outcome FOUND for A and B in
   `plans/prereg_uncertainty_outcome.csv`). Their forecast of each transit is
   therefore one normal component, weight 1, mean their time, sd their stated
   sigma, used as given (not rescaled). It is scored exactly as ours: the
   cumulative probability at t_obs (the probability integral transform, with
   sigma_obs added in quadrature), the log score, the absolute error, and
   inside_68 / inside_95. Their own four-outcome rule (#27) is still reported
   beside it. The frozen file `plans/forecast_s110.csv` is not rewritten: their
   rows there keep no bounds, and the sd is joined at scoring time from the
   parsed table, whose source file sha256 is in `plans/run_log.csv`.
2. **The ExoFOP forecast** (`plans/forecast_s110_exofop.csv`, plan 0027) is
   scored the same way, with its published errors, unscaled.
3. **Too wide to test (#28, #32).** A forecast whose central 95% interval is
   wider than half the period is too wide to test: its outcome is INDETERMINATE
   (reason: too wide), not PASS or FAIL. It is still scored by the log score,
   which rewards a sharp forecast. For Sector 110 this rule is set before the
   data exists. For the Sector 98 backtest it is set after its result was seen,
   so the backtest's outcome under this rule is labelled post hoc.
4. **The naive forecast (#29)** uses plan 0025's already-scaled errors, not
   unscaled ones as method step 5 says. It stays a labelled contrast and is never
   the score of record; its label says "best alias, scaled errors".
5. **Comparison.** With all sources scored on the same rules, the primary
   comparison is the log score at the Sector 110 sector epoch, per source (ours,
   prereg, exofop). A sharp forecast on the wrong cycle count scores far worse
   than a wide one; that is intended.

### 2026-11-14: the score is renamed `cdf_at_obs`

"PIT" above means the forecast's cumulative probability at the observed time (the CDF at the observed time). It is now
called `cdf_at_obs`: the function `forecast_cdf_at_obs()`, the `cdf_at_obs`, `cdf_at_obs_lo` and `cdf_at_obs_hi` columns
of the scores, and the settings `forecast_cdf_at_obs_lo` / `forecast_cdf_at_obs_hi` (values unchanged, 0.025 and 0.975).
"PIT" is reserved for "point in time". No frozen file holds a score, so none changed (plan 0029).

### 2026-11-23: amended freeze: the aliases now forecast the same transit (GitHub #30, #31)

**What changed.** `forecast_components()` chose the cycle of each alias (cycle-count hypothesis) as `n + (offset of the last fitted sector - the best alias's)`. That is one transit of the right physical event only near the last fitted sector. The periods of the aliases differ, so hundreds of cycles away the old index lands several periods from the best alias's transit (in the Sector 98 backtest, alias means of one target 7.9 d apart for a 3.18 d period). Each alias now uses the cycle of its own line nearest the time the best alias predicts, `n_i = round((t_best(n) - t0_i) / P_i)`, recorded as `n_hyp_cycle`; every component mean of one target is within half a period of the others (`tests/testthat/test-forecast.R`, on synthetic aliases and on the committed tables). Three more changes, same issues: (a) a backtest PASS is withdrawn (INDETERMINATE, naming the check) when a shift check is FAIL or INDETERMINATE (#31 finding 2); (b) a second shift check moves the observed time by `forecast_shift_sd_multiple` (4) predictive sd of the backtest's own epoch forecast, beside the pre-registered half-period shift, which is kept (#30 finding 4); a shift of half a period or more cannot be judged and is INDETERMINATE; (c) `forecast_freeze()` writes a first file only when no Sector 110 data is cached (`forecast_s110_cached()`: file or folder names under `data/` with the QLP tag `s0110`, or the fetch stage set to Sector 110); cached or undecidable refuses, nothing is written (#30 finding 5).

**Why a second freeze.** The corrected code changes the forward forecast (each median and 95% bound moves by under two minutes, `plans/forecast_drift.csv`; one alias component moves by a whole period), so the recomputed table no longer equals the frozen file. Owner decision, 2026-11-23: do not edit the frozen record; freeze the corrected forecast beside it.

**The two records.** Both are made before any Sector 110 data exists (no Sector 110 file is under `data/`; the check above returned FALSE) and before the deadline in `config.R`.

| | file | sha256 (first 8) | status |
|---|---|---|---|
| original, 2026-11-09 | `plans/forecast_s110.csv`, hash in `plans/forecast_s110.sha256` | `f49544e0` | superseded; never modified, still verified on every run |
| amended, 2026-11-23 | `plans/forecast_s110_amended.csv`, hash in `plans/forecast_s110_amended.sha256` | `bdb7b2b4` | the forecast of record |

The amended file is written by the pipeline's write-once `forecast_freeze()` path (stem `forecast_amended_stem` in `config.R`); the full hashes are in the two `.sha256` files and in `plans/forecast_checks.csv` (rows `freeze`, `freeze_amended`). The drift of the corrected code from the original file is `plans/forecast_drift.csv`, generated by the pipeline. The project database carries both: rows of the original have the example `s110_superseded` and `record_status` "superseded", rows of the amended file `s110_forward` and "of record", each with its own file's hash. Scoring from December uses the amended forecast.

**Not changed.** The scoring rules of the 2026-11-11 note, the cutoff and the too-wide rule (0.5 of a period). The Sector 98 backtest is still INDETERMINATE (too wide): its central 95% interval is far wider than half a period, so it cannot pass or fail, and both shift checks say so (half-period shift: FAIL, the forecast cannot be contradicted; predictive-sd shift: INDETERMINATE, 4 predictive sd is more than half a period).

**A limit of the fix.** Choosing, for each alias, the transit nearest the best alias's time makes the mixture agree on which transit it forecasts; it does not say which alias's period is right. Where the aliases genuinely predict transits more than half a period apart, that disagreement is now folded into the nearest transit, not shown as separate peaks.

### 2026-11-25: a post hoc Sector 110 forecast of signal B was frozen (plan 0036)

On the owner's instruction (2026-11-25) a forecast of signal B for Sector 110 was frozen before 2026-12-01 and before any Sector 110
data was cached: `plans/forecast_s110_b_posthoc.csv` (sha256 `f627d0e7...`). It is **post hoc** for this plan's gate: the gate above
failed, and the outcome of record, "no B forecast" (`plans/signal_b_outcome.csv`), stands and was not edited. Nothing above this note
changed. The file holds the pre-registered record's B times (frozen) and ExoFOP's TOI 7930.01 ephemeris (frozen); ours is
INDETERMINATE: B could not be timed in Sectors 6, 32 or 98 by plans 0024 and 0025's code (no entry in any sector), so there is no
mixture of ours. It is scored in December on the rules of the note of 2026-11-11, reported apart from plan 0032's pre-registered
test, and every row says post hoc. Details: `plans/0036-b-forecast-posthoc.md`.
