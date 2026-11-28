# 0036: a post hoc Sector 110 forecast of signal B (TIC 4206066, about 11.13 d), frozen before 2026-12-01

Written and committed alone, before any code or setting for it exists, before any B time of ours has been computed in
this form, and before any Sector 110 data is public or cached (2026-11-25, branch `feat/b-forecast-posthoc`, from origin/main
330bc38). Owner instruction 2026-11-25: "do this". Nothing in plans 0026, 0027, 0028 or 0032 is edited; plan 0026 gets one
dated note appended at the end of the work.

## Why it is labelled post hoc

Plan 0026 ("Signal B") fixed a detection gate before any B forecast: a peak with SNR at or above the survey cutoff, within
0.05 d of 11.13 d, in at least 2 of the 3 sectors. It failed (0 of 3, cutoff 52, peaks 11, 4 and 9;
`plans/signal_b_search.csv`), so the outcome of record is **"no B forecast"** (`plans/signal_b_outcome.csv`). That outcome
stands and is not edited. GitHub #21 (closed) says that a B forecast made now, after the gate failed, is post hoc for the
gate. This forecast is made on the owner's instruction to have something frozen before Sector 110's data is public. It is
therefore:

- not a pass of the gate, and never counted as one;
- never merged into plan 0026's outcome table, and not part of plan 0032 (the pre-registered confirmation test of B in
  Sector 110, `R/b110.R`), which is unchanged;
- labelled "post hoc" in its file names (`forecast_s110_b_posthoc.*`), in a `label` column on every row of the frozen file, in
  the database (example `s110_posthoc_b`, `record_status` "post hoc", a `note` on every row) and in every outcome table.
  The Predictions page charts only examples ending in `_forward`, so it does not show this example; no unlabelled copy exists
  anywhere.

What it can still be good for: a December comparison of three sources on the same rules, with the label saying the forecast
was not made under the pre-registered gate.

## The three sources frozen together

All three are for signal B, sector 110, in the sector window of `config.R` (`forecast_s110_start_utc` to
`forecast_s110_end_utc`). Each is one `source` in one file.

1. **ours (post hoc).** Plan 0026's "Signal B" steps 1, 2 and 4, with the gate's verdict ignored and recorded as failed:
   1. mask A's transits at every alias with weight of at least 0.001 (`signal_b_search()`, unchanged);
   2. the BLS search restricted to 10 to 12.5 d on Sectors 6, 32 and 98 (unchanged; its table is
      `plans/signal_b_search.csv`);
   3. B's per-transit timing (plan 0024, `timing_run()`) and sector epoch (plan 0025, `timing_epoch_run()`) with their code and
      settings unchanged, on the real light curve only, B's masked spectrum seeding them;
   4. the ephemeris fit on every sector, the cycle-count hypotheses, the scatter scale s, the alias weights and the mixture
      forecast exactly as for A (`forecast_aliases()`, `forecast_components()`, `forecast_forward()`), including the
      amended alias alignment of 2026-11-23 (every alias forecasts the transit of its own line nearest the best alias's).
   The existing `signal_b_forecast()` does steps 3 and 4 when it is handed a search whose outcome is "B forecast"; the new
   code hands it that, after copying the failed gate into the result, and edits none of the protected files.
2. **prereg.** The pre-registered record's B times (Zenodo 23175179), already parsed with their stated 1-sigma into
   `plans/prereg_uncertainty_epochs.csv` (sha256 `4c4c13af...`, rows for signal B, epochs 31 to 33): one component per transit,
   weight 1, mean their time, sd their stated sigma, used as given, as plan 0026's note of 2026-11-11 item 1 scores them.
3. **exofop.** ExoFOP's TOI 7930.01 ephemeris from `plans/exofop_rows.csv` (sha256 `fe42a0b1...`, fetched under plan 0027
   on 2026-11-07): one component per transit, weight 1, unscaled, mean t0 + n P, sd sqrt(t0_err^2 + n^2 P_err^2), as plan
   0027 did for A. The row is found by `b110_exofop_id_b` ("TOI 7930.01"), the existing home of that id.

No request of any kind is made. The inputs are committed files and the stored light curves of Sectors 6, 32 and 98; no Sector
110 data and no Sector 110 target list is read or fetched.

## Outcomes, decided now

For each source, one outcome, written to `plans/signal_b_posthoc_outcome.csv` and as a `status` row of the frozen file:

- **FROZEN**: its transits in the window were computed and frozen.
- **INDETERMINATE (with its reason)**: for ours, whenever B cannot be timed well enough for plan 0025's own conditions: fewer
  entry times than that plan needs in some fitted sector (B's SNR was 11, 4 and 9, so this is likely), no ephemeris, no
  alias above the cut, no transit in the window, or any error in the computation (the error message is the reason). Nothing of
  ours is frozen in that case, but the INDETERMINATE row with its reason is, so ours is never silently dropped. The same for
  prereg and exofop if their file or row is missing or not finite.

If ours is INDETERMINATE, prereg and exofop are still frozen: what can be frozen is. If all three are INDETERMINATE nothing is
written (there is nothing to freeze) and that is reported.

## Transit labels

Each source keeps its own `cycle` (ours: the best alias's index, as for A; prereg: the record's epoch number; exofop: its
own n). A column `transit` numbers the window's transits 1, 2, ... in time order of the ExoFOP times (the reference
ephemeris, the one source that always has one when its row exists), and each other source's time is matched to the nearest
reference time; a time farther than half a period from every reference time is not matched and is reported.

## Freezing

- Files: `plans/forecast_s110_b_posthoc.csv` and `plans/forecast_s110_b_posthoc.sha256`, written once by
  `forecast_freeze()` (unchanged: the write-once, deadline and cached checks) with
  `s110_cached = forecast_s110_cached(...)`; never `FALSE` typed by hand. The write is refused when that is TRUE or NA, and
  after `forecast_freeze_deadline` (2026-12-01). Present, the hash is verified and the file is never rewritten.
- Format: the columns of `forecast_frozen_table()` plus `transit`, `label` ("post hoc") and `reason`.
- Not touched: `plans/forecast_s110.*` (original), `plans/forecast_s110_amended.*`, `plans/forecast_s110_exofop.*`,
  `plans/signal_b_outcome.csv`, `plans/signal_b_search.csv`.
- Hashes: the `.sha256` file is the home; the run's report table and the pull request quote them.

## Scoring in December (identical to A's, stated now)

When Sector 110's data is public, B is timed in Sector 110 as plans 0024 and 0025 time it, then, per source, as plan 0026's
note of 2026-11-11 says for A:

- `cdf_at_obs` (the forecast's cumulative probability at the observed time, with the observation's sigma added in quadrature),
  the log score, the absolute error of the median, inside_68 and inside_95, per transit and for B's Sector 110 sector epoch;
- the primary score is the log score at the sector epoch, per source;
- outcome for the sector epoch: PASS if `cdf_at_obs` is in [0.025, 0.975] (`forecast_cdf_at_obs_lo` and `_hi`), FAIL if outside,
  INDETERMINATE if there is no sector epoch;
- **too wide**: a forecast whose central 95% interval is wider than 0.5 of the period (`forecast_wide_period_share`, here
  about 5.6 d) is INDETERMINATE (too wide), still scored by the log score;
- every score row of this forecast carries the label "post hoc" and is reported apart from plan 0032's pre-registered test.

## Tests (written before the code; run against the committed files, no network)

1. `forecast_freeze()` through the new freeze refuses (writes nothing) when `s110_cached` is TRUE and when it is NA, and after
   the deadline; it writes once when FALSE; a second call verifies and never rewrites.
2. Every row of the frozen table has the label "post hoc"; the file stem, the database example and `record_status` say post hoc.
3. The original A files (hash against their `.sha256`), the amended and exofop files, `plans/signal_b_outcome.csv` and
   `plans/signal_b_search.csv` are byte-identical to origin/main.
4. INDETERMINATE path: when B cannot be timed (a stub search whose sectors have no usable light curve) ours is INDETERMINATE
   with its reason, prereg and exofop are still frozen, and the status row is in the table.
5. prereg and exofop B forecasts reproduce a hand computation on a synthetic input; unequal inputs are not matched.
6. The forecast built from the stored light curves is deterministic (two runs, identical table).
7. Falsification: at least one new test is made to fail on purpose once (for example a table with one label removed, or a
   `s110_cached = TRUE` freeze that is let through), the red result is recorded in the run notes, then restored.

## Where it runs

In this worktree, against APFS clones (`cp -cR`) of the main checkout's gitignored `_targets/` and `data/`, as plan 0029
did; main is read, never written. Only the new targets and their ancestors run, with `scripts/run_pipeline.R --offline`; no
target of `PIPELINE_NETWORK_TARGETS` may be outdated among them, or the run stops and the reason is written down. The
database `data/astro.duckdb` and the forecast history are not rebuilt by this work; the `forecast_db` target is changed so
that its next run carries the post hoc rows.

## Limits

- One star, one signal. Nothing here is a calibration claim, and a post hoc forecast is not evidence for B.
- B's SNR in the three sectors is 11, 4 and 9 against a cutoff of 52. Where the timing needs a transit that is not seen, the
  honest result is INDETERMINATE.
- Settings are in `config.R` (`signal_b_posthoc_*`, new); the timing, epoch and forecast settings are unchanged.

## Dated notes

Nothing above this heading is edited. Each note is dated and only appended.

### 2026-11-25: frozen (plan 0036 followed as written; deviations listed)

Run in this worktree against APFS clones (`cp -cR`) of the main checkout's `_targets/` and `data/` (main read only, never written),
with `scripts/run_pipeline.R --names=bph_report,out_bph_report_outcome,out_bph_report_comparison,out_bph_report_components --offline`
(`--offline` passed: no `PIPELINE_NETWORK_TARGETS` target was among those that ran). `forecast_s110_cached()` on the cloned `data/`
returned FALSE (no `s0110` name; the pre-registered record's `S110` zip is not data); today is before `forecast_freeze_deadline`.
No request was made and no Sector 110 data or target list was read.

- `plans/forecast_s110_b_posthoc.csv`, sha256 `f627d0e7761ff58ca44cd5442bd529d585bacf3df21fee91bbec3f7f08c5ac5f` (also in
  `plans/forecast_s110_b_posthoc.sha256`).
- **prereg: FROZEN**, 3 transits (record epochs 31 to 33). **exofop: FROZEN**, 3 transits (n = 28 to 30). They agree to 0.12 to
  0.18 min; their central 95% intervals are 0.0111 d (record) and 0.0072 d (ExoFOP).
- **ours: INDETERMINATE.** Reason, as frozen: "post hoc, with the failed gate's verdict set aside: there is no ephemeris:
  ephemeris not fitted: no entry in sector 6, 32, 98 (not_covered, calibration_failed, calibration_failed)". B could not be timed
  in any of the three sectors by plans 0024 and 0025's code with unchanged settings, so no cycle count, alias weight or mixture
  exists for B. Nothing of ours is frozen, and the status row says so.
- The gate stays failed (`plans/signal_b_outcome.csv` and `plans/signal_b_search.csv` unchanged); every outcome row repeats it.

Deviations from the plan above:

1. The first run wrote the file with the reason worded "the gate passed but there is no ephemeris" (the wording of
   `signal_b_forecast()`, which assumes a passed gate). That was false here. Before anything was committed, the reason was changed
   (commit `bb8f24a`, with a test that no reason says the gate passed), the five untracked outputs of that run (sha256
   `6933d43d...`) were deleted and the targets were run again, giving the hash above. Both runs are in `plans/run_log.csv` and
   `plans/pipeline_metrics.csv`. The numbers in the first file are the ones in the second; only the status text differs.
2. Test 6 (determinism) is on the committed CSV inputs with stand-in stages for ours, not on the stored light curves, because on the
   stored light curves ours is INDETERMINATE and has no table to compare. The two real-data runs gave the same INDETERMINATE reason.
3. The database `data/astro.duckdb` and the forecast history were not rebuilt (the plan says so). `forecast_db` is changed to carry
   the rows on its next run through `b_posthoc_add_tables()`; that path is tested on stand-in tables only. The Predictions page
   charts only examples ending in `_forward` and is not changed.
4. Falsification (a scratch change to the code, then restored): with the `label` column set to NA, 4 of the new tests failed
   (`test-signal-b-posthoc.R` lines 163, 164, 237, 336: the labelled table, its read-back and the report); with `forecast_freeze()`
   handed a typed `s110_cached = FALSE`, 8 failed (the refusal tests when Sector 110 data is cached or undecidable, and after the
   deadline). Both restored; `[ FAIL 0 | PASS 122 ]`.
5. Full suite (`scripts/run_tests.R`, dashboard-timing excluded): the first run had one error, `test-frozen-evidence.R` (its stand-in
   settings did not know `cfg_b_posthoc`; fixed in commit `8f8af68`), and one failure, `test-faq-values.R` test 15 ("against the
   real store"), which is not from this change: the same test fails identically (`forecast_bt_gated`, `forecast_amended_files`,
   `forecast_amended_status`, `forecast_amended_frozen`, `forecast_shift_sd_status` outdated beyond `faq/outdated_baseline.txt`) on an
   unpacked `origin/main` with a clone of the main checkout's untouched `_targets/` and `data/`. Those five targets came with the
   amended freeze (#36) and were never built in main's store; the baseline file predates them.
