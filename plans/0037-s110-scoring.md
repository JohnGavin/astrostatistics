# 0037: scoring the frozen Sector 110 forecasts of signal A (TIC 4206066), and the order relative to plan 0032 (GitHub #11 item 1)

Written and committed alone, before any code for it exists and before any Sector 110 data is public or cached (2026-12-03,
branch `feat/s110-scoring`, from origin/main 0934e77). At the triage of #11 that preceded this plan, MAST listed no Sector 110
light curve of TIC 4206066 and the Sector 110 QLP target list returned 404. Nothing about Sector 110 has been seen by this
project. Plans 0024, 0025, 0026, 0027, 0028, 0032 and 0036 are not edited; their frozen files (`plans/forecast_s110*`) are never
rewritten.

## Question

When Sector 110 is public, how is each frozen forecast of signal A scored against what happened, so that the rule exists before
the data does? This plan fixes the product, the wait rule, how the observed times are measured and matched to forecast cycles,
the scores and their outcomes, what is INDETERMINATE, how the pre-registered record's own rule is reported, how the alias
weights are updated, and the order of this work relative to plan 0032 (signal B).

## Product of record: QLP

- **QLP is the single product of record for Sector 110** (owner decision in the review of this work). It is fetched by the
  existing fetch path (`fetch_reduce_sector()`, `R/other_years.R`, with `tic_to_url()` and the reader of `R/fetch.R`, unchanged),
  the same product plan 0032 uses for B.
- A TESS-SPOC 2-minute light curve, if one appears, is **not judged**. Any number from it is reported beside the QLP result
  and labelled unjudged. No SPOC reader is written for this plan.
- **Wait rule.** The scoring runs only when MAST lists a QLP Sector 110 light curve of TIC 4206066. Until then the switch
  `s110_score` (config.R, default FALSE) stays FALSE, and no Sector 110 file is fetched. The release is watched by a probe (below).

## The switches

- `s110_score` (FALSE): every Sector 110 target of signal A returns "switched off" and fetches nothing while it is FALSE. It is
  set TRUE only in a commit made after the probe records "present". Switched off is not a result: nothing is scored and no
  score row is written.
- `s110_b_posthoc_score` (FALSE): the post hoc B scoring (below) refuses while it is FALSE, **and** refuses unless plan 0032's
  step-3 result file (`plans/b110_result.csv`) exists.

## Measuring the Sector 110 times (signal A)

- The QLP light curve is prepared by plan 0024's own preparation (`timing_prepare_sector()`, the segment minimum scaled to the
  cadence of the searched sector exactly as `timing_prepare_all()` does), seeded at A's claimed period (`timing_seed()`), and
  timed by plan 0024's per-transit timing (`timing_sector_times()`, real variant) and plan 0025's sector epoch
  (`forecast_sector_epoch()`), all with their settings unchanged.
- **The prepared list is separate.** `forecast_sector_epoch()` is called on a list holding the Sector 110 sector only. Sector 110
  is **never** added to `other_plan` or `timing_prepared`: those targets and their commands are unchanged, so the signal B search
  (`signal_b_search_result`, which reads `timing_prepared`) can never see Sector 110 data through this plan (plan 0032, "What
  'before B was seen' means here"). A test checks the target graph.
- **Nothing at B's period.** The unchanged preparation computes a BLS spectrum over the search's whole period range, which
  includes B's period; A's seed is read from it at A's claimed period only. The Sector 110 target keeps the times, the epoch and
  A's seed row, never the spectrum, and no code reads the spectrum at any other period. No B-period target (`signal_b_*`,
  `bph_*`, `b110_*`, or this plan's own B targets) is downstream of a Sector 110 target of A; a test checks the graph. This is the
  closest reading of plan 0032's "must not compute anything at B's period" that keeps the preparation unchanged; the owner may
  ask for the spectrum not to be computed at all, which would need a new preparation path.

## Observations and cycle matching

- **Observation builder (input: a measured transit-times table; output: per-cycle observations).** Each timed transit (status
  `timed`) gives an observation of kind `transit`: t_obs = its mid-time, sigma_obs = its calibrated sigma. The sector epoch gives
  one observation of kind `epoch` (t_obs = its `mid`, sigma_obs = its `sigma_d` when the stack status is `stacked`; otherwise
  t_obs NA with the status as the reason). This is `forecast_backtest_observations()`'s rule, unchanged, with the example label
  `s110_forward`.
- **Cycle matching.** The cycle of an observation is round((t_obs - t0) / P) of the ephemeris fit `all` (`forecast_fit_all`, on
  Sectors 6, 32 and 98; asserted equal to plan 0025's committed table by `forecast_assert_fit_matches()`). That is the rule that
  labelled every forecast row of the frozen files (ours, ours_naive, prereg, exofop). Because Sector 110 is not in
  `timing_prepared`, the fit and therefore the labels cannot change when Sector 110 arrives.
- An observation is scored against every source's forecast of the same cycle.

## Sources of record

| source | file | how its forecast is used |
|---|---|---|
| ours | `plans/forecast_s110_amended.csv` (hash in its `.sha256`) | the mixture as frozen; **ours is the amended file** (plan 0026, note of 2026-11-23); the original `plans/forecast_s110.csv` is superseded and not scored |
| prereg | the prereg rows of the same amended file, with the stated 1-sigma joined from `plans/prereg_uncertainty_epochs.csv` (plan 0026, note of 2026-11-11 item 1) | one normal component, weight 1, mean their time, sd their sigma, used as given |
| exofop | `plans/forecast_s110_exofop.csv` (hash in its `.sha256`) | as frozen, its published errors unscaled |
| ours_naive | the amended file | scored and shown, never of record, no outcome (plan 0026 item 5, note 2026-11-11 item 4) |

The frozen files are read by `forecast_read_frozen()` (hash checked by the pipeline's existing freeze targets) and never
rewritten.

## Scores: one scoring path

- **The prereg rows have no bounds in the frozen file** (they were frozen as point forecasts), but plan 0026's note of
  2026-11-11 item 1 says they are scored with their stated sigma. So, at scoring time only, each prereg row's bounds (68% and 95%)
  are filled from its single component by `forecast_interval_row()`; the median stays their time. Nothing is written back to
  the frozen file. A prereg row with no matching component stays a point forecast and gets the absolute error only.
- Then the **unchanged** `forecast_score_all()` scores every source: `cdf_at_obs` (the forecast's cumulative probability at the
  observed time, sigma_obs added in quadrature), the log score (log predictive density at t_obs), the absolute error of the
  median, `inside_68`, `inside_95`, and, for ours at the sector epoch only, the outcome. No new code computes any of these.
- **Primary comparison:** the log score at the Sector 110 sector epoch, per source (ours, prereg, exofop), as plan 0026's note of
  2026-11-11 item 5 says. A sharp forecast on the wrong cycle count scores far worse than a wide one; that is intended.
- **Secondary:** `cdf_at_obs`, the absolute error, `inside_68`, `inside_95` per source at the epoch and at every timed transit; the
  per-transit rows are correlated (one ephemeris) and are not a calibration claim.

## Outcomes and INDETERMINATE

- **Ours (primary, sector epoch):** `forecast_outcome()` unchanged: PASS if `cdf_at_obs` is in [`forecast_cdf_at_obs_lo`,
  `forecast_cdf_at_obs_hi`], FAIL outside, INDETERMINATE (too wide) when the central 95% interval is wider than
  `forecast_wide_period_share` of the period.
- **Our outcome is already INDETERMINATE (too wide), stated now.** Every ours row of the amended file has a central 95% interval
  wider than `forecast_wide_period_share` times the period of the fit `all` (`plans/transit_epoch_ephemeris.csv`, row `all`).
  The widths come from `hi95_btjd - lo95_btjd` of the file; a test of this plan computes both sides from the committed files, so
  no number is typed here. Whatever Sector 110 shows, ours cannot PASS or FAIL. The informative results are the per-source log
  score at the sector epoch and the alias reweight below.
- **No sector epoch** (stack status other than `stacked`): ours INDETERMINATE with the status as the reason (as the backtest).
- **What "no Sector 110 data" means:** with `s110_score` TRUE, any of: MAST lists no QLP Sector 110 light curve of TIC 4206066;
  the fetch fails or the file cannot be read; the light curve has fewer binned points than `min_binned_points`. Each is
  INDETERMINATE ("no Sector 110 data: <reason>"), never FAIL. If MAST lists no QLP Sector 110 file by 2027-02-28 (the date the
  pre-registration names for the public QLP release, quoted below), #11 item 1 ends INDETERMINATE and a new plan is needed.
- prereg and exofop carry no PASS/FAIL of ours (the unchanged scorer gives an outcome to ours only); they are compared by the
  log score.

## The pre-registered record's four-outcome rule (quoted)

Source: Zenodo record 23175179 (doi:10.5281/zenodo.23175179), version 1.1, file `PREREG_S110_FINAL.pdf` (sha256
`1d23034d76041356022895ad3b775ad36d6d10168b2e6c5e60e5aaa02d98cb99`, the value listed for that file in the record's
`SHA256SUMS.txt`), fetched 2026-12-03 by a read-only GET of `https://zenodo.org/api/records/23175179/files/PREREG_S110_FINAL.pdf/content`;
text extracted with `pdftotext -layout`. Quoted verbatim from its Sections 4.3 and 4.4. Text extraction flattens subscripts
(`ddet` is d with subscript det, `dlo` and `dhi` likewise, `σpred`, `σmeas`), and the PDF's ligature is kept as extracted. The
one typeset formula of Section 4.4 is written on one line, marked [formula].

```
4.3. Four outcomes
Each signal receives exactly one outcome (Table 4).

Table 4. Outcome of each signal. All quantities are computed for the n counted transits.

Outcome            Condition                                                    Meaning
O1 recovered       d > ddet , dlo ≤ d ≤ dhi , and the timing is consistent      a dip consistent with the prediction is
                   (Section 4.4)                                                present
O2 inconsistent    d > ddet , and at least one of: d < dlo ; d > dhi ; the      a dip is present, but not the predicted
                   timing is inconsistent                                       one (the failed condition is recorded)
O3 excluded        d ≤ ddet , d < dlo , and S ≥ 0.95                            the predicted signal is not present at the
                                                                                predicted depth, and the data had at
                                                                                least 95 % sensitivity to it
O4 insuﬀicient     anything else: fewer than 10 usable cadences, or no          the data cannot decide
                   registered QLP flux column (Appendix I); n = 0; a
                   noise pool of fewer than 100 windows; or d ≤ ddet and
                   either d ≥ dlo or S < 0.95

Transits that are not tested reduce n; they never count against the signal. O1 and O2 do not depend on the
sensitivity: a d above ddet gives O1 or O2 whatever the sensitivity; its false-detection level is the one in Table 5 for
that n. The sensitivity matters only when d ≤ ddet .

4.4. Timing rule
The timing is checked only when d > ddet .
• The common time shift ∆t of all counted transits is the shift between −30 and +30 min, in steps of 0.5 min, that
  maximises their mean depth. [...]
• σmeas is the standard deviation of the recovered shift over 300 injections of a box of depth d into n random noise-pool
  windows, with a true shift of 0 and a fixed seed.
• σpred is the mean of the prediction uncertainties (Tables 1 and 2) of the counted epochs.
• The timing is consistent if [formula: |∆t| ≤ 3 √(σpred² + σmeas²)]. For A this tolerance is at least 12.3 min.
• The shift of each counted transit alone is reported. It does not enter the outcome.
```

([...] marks one sentence left out, on plateaus of the shift grid, which concerns how ∆t is found, not the rule.) The record
also says (its Section 7, point 1): "If this text and the frozen code disagree on how an outcome is computed from valid inputs,
the code defines the outcome." And (Appendix G.2): its primary run is on the SPOC 2-min light curve; "A fallback run is valid
only if the record was made on or after 2027 February 28 and lists no SPOC 2-min light curve (fallback 1, QLP)".

**How it is used here.** The record's outcome of record is what the record's own frozen code posts (its README: "The outputs of
the frozen scripts and their sha256 will be posted as new versions of this Zenodo record"). This project does not recompute d,
d_det, d_lo, d_hi, S or ∆t with its own code: those are the record's quantities, on the record's product. Here, a pure function
applies Table 4 and the Section 4.4 tolerance to given values, one test per branch, as a cross-check of the posted outcome
when it is posted. Its constants (the 3 of the timing tolerance, S ≥ 0.95, 10 usable cadences, 100 noise windows) are settings
in `config.R`, each with a comment naming this quote; a test reads them back from the quote above. Reading the posted outputs
is a later parser (a later PR), not part of this plan's code.

## Alias reweight after Sector 110 (method fixed now)

- **What it fits:** the weights of the aliases (cycle-count hypotheses) of our frozen mixture, at the Sector 110 sector epoch.
- **Method:** the posterior weight of alias i is proportional to w_i times the normal density at t_obs with mean mu_i and sd
  sqrt(sd_i^2 + sigma_obs^2), where w_i, mu_i, sd_i are alias i's frozen component of the epoch's cycle (the amended file). This is
  Bayes' rule with the mixture's own predictive density; nothing is refitted and no new fit's settings are chosen.
- **Labels, fixed now:** "ours" is alias 1 of the frozen file (the heaviest, the best hypothesis of plan 0025's fit); "theirs" is
  the alias whose mean is nearest the pre-registered time of the same cycle (the distance is reported in minutes; if that is
  alias 1, it is labelled "ours and theirs"); every other alias is "another". The alias with the largest posterior weight is
  reported with its label.
- **INDETERMINATE** when there is no sector epoch (no t_obs), or the epoch's cycle has no frozen ours components.

## sigma_obs sensitivity (reported, unjudged)

Plan 0025's Limits say the calibrated errors are optimistic (times scatter about 6 times more than the errors say). The epoch's
scores are therefore also computed with sigma_obs multiplied by the scatter scale s of the frozen ours forecast (`scale_s` of
the amended file, the value the forecast itself uses), beside the scores with sigma_obs as measured (factor 1). The scaled rows
are labelled unjudged and never change an outcome.

## Signal B: the post hoc rows, after plan 0032 (order)

- Plan 0032 orders: step 2 (the null cutoffs), then #11 item 1 (this plan's scoring of signal A) committed, then step 3 (B's own
  Sector 110 light curve and z_B). This plan's A scoring computes nothing at B's period (above).
- The post hoc B forecast (plan 0036, `plans/forecast_s110_b_posthoc.csv`) is scored **only after** plan 0032's step 3 result
  file exists, behind `s110_b_posthoc_score` (FALSE), which refuses otherwise. It uses B's Sector 110 light curve as step 3
  fetched it (`b110_b_lc`), never a fetch of this plan's own, with A's catalogue mask on the raw cadences (`b110_mask_a()`, plan
  0032), then plan 0024's timing and plan 0025's sector epoch with B's catalogue period as the seed period, unchanged.
- Each B observation is matched to the plan 0036 `transit` number (the nearest ExoFOP reference time within
  `b_posthoc_match_period_share` of B's period, `b_posthoc_transits()`), and every source of that transit is scored by the
  unchanged `forecast_score_all()`. Every row carries the label "post hoc" and is reported apart from plan 0032's
  pre-registered test, in its own file.

## Release watch (probe)

`R/s110_watch.R` (tested parser) reads MAST's catalogue reply for TIC 4206066 (`mast_sectors_request_json()` and
`parse_mast_sectors()`, `R/other_years.R`, unchanged) and the HTTP status of the Sector 110 QLP target list
(`confirm_target_list_pattern`). Outcome: present (MAST lists a QLP Sector 110 light curve of the star), absent (the reply is
valid and lists none), INDETERMINATE (the reply failed or is not the expected JSON). The target list's status and any non-QLP
Sector 110 product are reported beside it, unjudged. A script runs it and appends one row to `plans/s110_watch_log.csv`; exit
0 present, 1 absent, 3 INDETERMINATE. The scheduled workflow that would run it weekly is a separate owner decision (not this
plan).

## Where it lives

- `config.R`, stage `s110` (`cfg_s110`): the two switches, the result file of plan 0032 step 3, the output stems, and the
  four-outcome constants.
- `R/s110_score.R` (new): bound filling, the observation builder, scoring, the four-outcome rule, the alias reweight, the
  sensitivity, the post hoc B scoring, the database wrapper (outside `R/forecast.R`, like `b_posthoc_add_tables()`).
- `R/s110_watch.R` (new) and `scripts/s110_watch.R` (new).
- `_targets.R`: a section of Sector 110 targets behind the switches; `forecast_db` gets the Sector 110 rows through the wrapper
  (none while switched off).
- Not edited: `R/forecast*.R`, `R/signal_b.R`, `R/fetch.R`, `R/bin.R`, `R/confirm.R`, `R/confirm_fresh.R`, `plans/forecast_s110*`.

## Tests (written first; each seen red)

1. A prereg row with no bounds and one component gets a finite `cdf_at_obs` and log score through the new path (red against
   the unchanged path, which treats it as a point).
2. The observation builder: timed transits and a stacked epoch become per-cycle observations; an unstacked epoch is
   INDETERMINATE with its reason; cycles follow the fit's rule.
3. Scoring every source through `forecast_score_all()`; "no Sector 110 data" is INDETERMINATE, never FAIL; switched off writes
   nothing.
4. Our outcome is INDETERMINATE (too wide), computed from the committed files.
5. The four-outcome rule: one test per branch, and the constants read back from this plan's quote.
6. The alias reweight on synthetic aliases (an observation at one alias moves the weight to it; labels).
7. The post hoc B scoring refuses with the switch off, and with the switch on but no step-3 result file; its rows say post hoc.
8. The graph: no B-period target downstream of a Sector 110 A target; `timing_prepared` and `other_plan` have no Sector 110
   target upstream and their commands are unchanged.
9. The watch parser on fixtures (present, absent, INDETERMINATE); no live HTTP in tests.

## Limits

- One star; one sector; not a calibration claim. Per-transit scores share one ephemeris.
- Our outcome is INDETERMINATE (too wide) before the data; only the log score and the reweight can be informative.
- QLP's cadence and noise differ from the 2-min data the pre-registration was built for; their rule is reported from their own
  posted outputs, not recomputed.
- The reweight uses the frozen components of one cycle and one epoch time; it does not refit the ephemeris.

## Dated notes

Nothing above this heading is edited. Each note is dated and only appended.

### 2026-12-03: review of PR #50 (still before any Sector 110 data; the probe of this day recorded "absent")

1. **The log score of record is exact (owner decision 2026-12-03, "Exact log score of record").** "Scores: one scoring path" above
   says the log score comes from the unchanged `forecast_score_all()` and that no new code computes it. That value,
   `forecast_logscore()` in `R/forecast.R`, sums the densities directly, so a sharp forecast many sd from the observed time
   underflows to -Inf (the prereg row of cycle 903 scored at ours' median does). Amended: the log score **of record** for Sector
   110 is the mixture's log predictive density computed in log space, log sum_k w_k N(t_obs; mu_k, sqrt(sd_k^2 + sigma_obs^2)) by
   log-sum-exp (`s110_logscore_exact()`, `R/s110_score.R`), each component widened by sigma_obs exactly as `forecast_logscore()`
   widens it. It equals `forecast_logscore()` wherever that is finite (a test) and stays finite where it gives -Inf. It fills
   `log_score` of every Sector 110 score row (A's rows, the sigma_obs sensitivity rows and the post hoc B rows); the direct value
   is kept beside it as `log_score_direct_check`, a labelled check that is not of record. `R/forecast.R` is not edited; the other
   columns (`cdf_at_obs`, the absolute error, `inside_68/95`, the outcome) still come from `forecast_score_all()` unchanged.
2. **Alias reweight.**
   - The table gives each alias's z-distance, (t_obs - t) / sqrt(sd^2 + sigma_obs^2), against its frozen component of the
     epoch's cycle (`z_frozen`) and against the transit used (`z`).
   - **Phase wrap-around.** An alias's frozen component of a cycle is that alias's transit nearest the time the best hypothesis
     predicts, so the observed epoch can lie nearer another transit of the same alias. Example (a test computes it from the
     amended file, so no number of that file is typed here): an invented epoch at BTJD 4346.6, cycle 903, is about one period
     from alias 6's component of cycle 903 but within a few hours of that alias's next transit. The reweight therefore uses, for each alias, its transit nearest t_obs: mean + k P_i with k =
     round((t_obs - mean) / P_i), where P_i is the alias's period read from its own frozen means ((mean at its last frozen cycle
     - mean at its first) / (the cycle difference)) and the sd is the frozen sd of the epoch's cycle. With one frozen cycle the
     period is unknown: k = 0 and `period_alias` is NA in the table.
   - The posterior is **conditional on the seven frozen components (aliases) of that cycle label**. There is no "none of the
     above" component: a time far from every alias still puts almost all the weight on the least far one. The z columns show
     how far that is; the weights alone do not.
   - The reweight is repeated with sigma_obs multiplied by the frozen scale s (`scale_s`, as in the sensitivity section above),
     labelled unjudged, beside the factor-1 reweight. The alias reported as top is the factor-1 one.
3. **The quote of Sections 4.3 and 4.4 is truncated, and two layout changes were not marked.** The quoted paragraph stops at
   "The sensitivity matters only when d ≤ ddet ." In the PDF the paragraph continues [...] with: "In the dry run on the archival
   Sector 32 data the sensitivity for A was 0.92, below the 0.95 needed for O3 (Appendix J)." It then has further sentences on
   B and a paragraph on what O4 and O1 mean, not quoted. The PDF's page header between "Each signal receives exactly one outcome
   (Table 4)." and Table 4 ("Pre-registered Sector 110 Follow-up of TIC 4206066", page 5) was dropped, and the Table 4 caption,
   two lines in the PDF, was reflowed onto one line. Re-verified 2026-12-03 by a new read-only GET of the same URL: the sha256
   of the PDF equals the value the record's `SHA256SUMS.txt` lists for `PREREG_S110_FINAL.pdf` (the value quoted above).
4. **Two readings of Table 4 are interpretations.** `s110_prereg_outcome()` checks the "cannot decide" conditions (usable
   cadences, flux column, n, noise pool) before d > d_det, so d above d_det with too few cadences is O4 here; Table 4 lists them
   under "anything else" and does not order them against O1 and O2. And "d > d_det, d inside [d_lo, d_hi], timing not known"
   gives O4 here; Table 4 has no row for it. Both are this project's reading; the record's frozen code is of record (its
   Section 7, point 1, quoted above). When S is not available the reason says "S unavailable", not "S < 0.95".
5. **The fetch waits for the probe.** With `s110_score` TRUE, `s110_fetch()` still fetches nothing, and Sector 110 is
   INDETERMINATE with that reason, unless the last row of `plans/s110_watch_log.csv` says "present". This makes the wait rule
   mechanical as well as a commit rule.
6. **The probe has a positive control.** Its outcome is INDETERMINATE unless the reply lists a QLP light curve of the star in the
   sector the pipeline searched (the claims file's `sector`, read, not typed) and the reply's `paging.rowsTotal` equals the
   rows it returned: an empty or truncated reply can no longer say "absent". The probe row of 2026-12-03 was recorded before
   this control. Any error the script does not catch now exits 3 (INDETERMINATE), never 1 (absent).
7. **Timing errors.** Only the preparation's known "no data" refusals (no cadences; fewer binned points than the minimum) become
   "no Sector 110 data". A BLS grid with no trial period near A's claimed period (`spectrum_at()`, through `timing_seed()`) is
   INDETERMINATE with that reason. Any other error stops the pipeline instead of being reported as missing data.
8. The 2027-02-28 date above is read by no code; its one home stays this plan.
9. A test comment cited "plan 0037 dated note" before any note existed; it now cites note 1.

### 2026-12-04: the weekly watch on GitHub Actions, and the scoring guards that land before `s110_score` is switched on

1. **A scheduled release watch (owner decision: a scheduled workflow is allowed only with a `# schedule-ok: <reason>` line).**
   "Release watch" above left the scheduled workflow to a separate decision; the owner has allowed one. `.github/workflows/s110-watch.yml`
   runs once a week and on demand: it runs `scripts/s110_watch.R` (the same R code a session runs, not a second parser) through
   `scripts/s110_watch_ci.sh`. Exit mapping: probe exit 0 (present) opens ONE issue and the run is green; exit 1 (absent) is a green run that
   reports nothing; exit 3 (INDETERMINATE), any other status, or a failure to write, search or open the issue makes the run red, so
   "could not decide" is never shown as "absent". The issue is found by its exact title (sector, star and product, no date), counting open
   and closed issues, so no second issue is opened. The guard test `tests/testthat/test-ci-budget.R` now allows a `schedule` trigger
   only in a file that carries a comment line `# schedule-ok:` followed by a reason; every other rule (timeout, cancel-in-progress, the
   `# hosted-ok: public repo` line above `runs-on`, triggers limited to main) is unchanged.
2. **It runs without Nix.** A cold build of the project's Nix shell takes about an hour, so the job installs plain R and the five
   packages the probe's code path loads (a test checks that nothing else is loaded), as binaries from a dated package snapshot.
3. **How a "present" result becomes the committed row the fetch gate reads.** The workflow commits and pushes nothing (no push to
   main; `contents: read`), and the row the probe appends exists only in the runner's checkout. When the issue appears, a session
   runs `Rscript --vanilla scripts/s110_watch.R`, which appends the present row to `plans/s110_watch_log.csv`, and opens a pull
   request with that row. After it merges, the owner switches `s110_score` on in `config.R` through a pull request. The fetch gate
   (`s110_fetch()`) still reads only the last row of the committed log.
4. **The probe log is a tracked input (review S6).** `plans/s110_watch_log.csv` is a `tar_target(..., format = "file")`
   (`s110_watch_file`) passed into `s110_fetch()`, so a new row invalidates `s110_lc` and everything after it; a test reads the
   target graph. A later row that is not "present" closes the gate again, deliberately: the fetch gate follows the last row.
5. **The alias period needs equal per-cycle steps (review N1).** The reweight reads each alias's period from its first and last frozen
   cycles. That is that alias's per-cycle step only if the step is the same between every pair of consecutive frozen cycles, so the
   reweight now checks it (`s110_alias_period_check()`, the spread of the steps at most `s110_alias_step_tol` in `config.R`) and is
   INDETERMINATE, with the alias named, when it is not. A test checks the steps of the frozen amended file by consecutive
   differences, and a fixture that shifts one middle cycle of one alias, which the first-to-last reading would not see.
6. **Row-wise checks of the exact log score (review N2).** The sensitivity rows and the post hoc B rows are each compared with
   `s110_logscore_exact()` for their own source, cycle and sigma_obs, as the rows of A already were.
7. **Which log score is in the database (reviews N3, N4).** The `log_score` column of the database holds the direct value
   (`forecast_logscore()`) for the Sector 98 backtest rows, and the exact value (`s110_logscore_exact()`) for the Sector 110 rows;
   the two are equal wherever the direct value is finite. The database has no column for the direct value of a Sector 110 row; the
   file `plans/<s110_stem>_scores.csv` keeps it as `log_score_direct_check`. The two kinds of row are told apart by their `example`.

### 2026-12-05: review of the weekly watch (PR #52); a second environment for the same probe code

1. **A second environment.** The weekly job does not run the project's Nix shell. It runs R from `r-lib/actions/setup-r` (R 4.5.2) and
   installs `jsonlite`, `curl`, `tibble`, `dplyr` and `cli` as binaries from the dated Posit package snapshot
   `https://packagemanager.posit.co/cran/__linux__/noble/2026-11-30`. That is a second environment for the same probe code
   (`scripts/s110_watch.R` and the R files it sources), next to the pinned Nix environment in which the tests and sessions run it.
   The package versions can differ between the two, so three tests tie them together: the workflow's install list equals the five
   packages exactly; a static walk from the probe's functions finds no `pkg::` namespace outside those five, base and utils; and a
   fresh R process running the probe loads no namespace outside them and their dependencies. The install step fails, naming the
   package, when one did not install.
2. **Token only where it is used.** The job has two steps with different rights: `probe` (no token, no `gh`) writes its result to the step
   output and the issue text to the runner's temporary folder; `issue` is the only step with `GH_TOKEN` and runs only on a `present`
   result. Absent leaves the job green; INDETERMINATE fails the probe step.
3. **The duplicate check lists, it does not search.** `gh issue list` is asked for every state with a large limit (1000), the titles are
   compared exactly, and a list as long as the limit ends the step as INDETERMINATE (the title cannot be shown absent). The earlier
   `--search` form depends on a search index and can answer for a different title. The job script runs with `set -euo pipefail` and
   a failed issue creation is red.
4. **The alias check refuses what it cannot compute.** An alias with two or more frozen cycles whose per-cycle steps cannot be computed
   (an NA mean in a middle cycle, a cycle listed twice) is INDETERMINATE in `s110_alias_period_check()`; before, the NA spread was
   read as "no change". One frozen cycle still has no step and is not refused.
5. **The `schedule` marker is tied to the trigger.** `# schedule-ok: <reason>` must be the line directly above `schedule:` (as
   `# hosted-ok: public repo` is above `runs-on:`), with a reason of at least three words; the placeholder `<reason>` and a marker
   elsewhere in the file do not count.
6. **The issue text** now says to disable the `s110-watch` workflow once the scoring is on, and shows the other products of the sector in
   backticks.
