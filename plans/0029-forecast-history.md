# 0029: a point-in-time history of every recomputed forecast, the score renamed `cdf_at_obs`, and the Predictions artifact republished

Written and committed before any code for it exists (branch `forecast-history`, fresh from main, 2026-11-14). Issues:
GitHub #20 (ISSUES.md #36) and GitHub #15 (ISSUES.md #31). Plans 0026 and 0028 are not edited above their "Dated
notes" headings. Charter (ISSUES.md #1, amendment 2026-11-14): recording and showing the Sector 110 forecasts is in
scope; this plan makes no new forecast.

## Question

The forecast of record for Sector 110 is the frozen file `plans/forecast_s110.csv`; it never changes. The pipeline also
recomputes the same forecast from the current code, settings and data on every run that rebuilds it (`forecast_table`).
Today that recomputed forecast is compared with the frozen one (`forecast_drift`) and thrown away. We want to keep it:
how does our forecast of each transit move over time as code, settings and input data change, and which of those caused
each move? That needs a record, written at the point in time of each run, of what the forecast was and what it was made
from.

Naming: the scoring code calls the probability integral transform "PIT"; issue #36 uses "PIT" for point in time. From
this plan on, "PIT" means only point in time. The score is `cdf_at_obs`, the forecast's cumulative probability at the
observed time (the glossary already has "CDF at observed time", `cdf-at-obs`). No new name uses the letters "PIT"; the
record is called the forecast history.

## Where it runs

In this worktree, against an APFS clone (`cp -cR`, copy-on-write) of the main checkout's `_targets/` and `data/`, made
by the orchestrator on 2026-11-14 before any code; main's store is never written. Before the first real run the
implementer records `targets::tar_outdated()` in the dated note. No network target (`fetched`, `control_fetched`,
`other_fetched`, `prereg_ephemeris`; `config.R` network list) may be outdated, so `--offline` passes; if one is, the run
stops and the reason is written first (expected: only the renamed and new forecast targets and their dependants).

## Examples first

1. **The first row group.** The first pipeline run after the history target exists, with the code committed, adds one
   run's rows: one per row of the recomputed forward table. `plans/forecast_drift.csv` is empty today, so every median
   should sit at 0 h from the frozen median: a check on the first row, not an assumption.
2. **A rerun with nothing changed** straight after example 1 adds no row; the CSV's bytes are unchanged. Run for real.
3. **A changed setting, in a test's scratch project.** Changing `forecast_weight_cut` adds one run group whose
   `settings_hash` differs and whose `code_hash` and `inputs_hash` do not. Changing it back adds a third group (A, B, A
   gives three runs). The real `config.R` is not changed to show this.

## Part 1: the rename (its own commit, before the history exists)

The rename goes first so the history's first row is not followed at once by a row caused only by the rename.

| Where | Now | After |
|---|---|---|
| `R/forecast.R` | `forecast_pit()`; `pit` column of `scores`; argument `pit` of `forecast_outcome()`; locals in `forecast_shift_check()`; `pit_lo` / `pit_hi`; "PIT" in comments and `reason` strings | `forecast_cdf_at_obs()`; `cdf_at_obs`; `cdf_at_obs_lo` / `_hi`; text says "CDF at the observed time" |
| `config.R` | `forecast_pit_lo`, `forecast_pit_hi`, "scored by PIT", both keys in `CONFIG_STAGES$forecast` | `forecast_cdf_at_obs_lo`, `forecast_cdf_at_obs_hi` (values unchanged) |
| `R/dashboard_artifact.R` | empty `scores` frame (`pit`, `pit_lo`, `pit_hi`) | renamed |
| `R/dashboard_catalogue.R` | `DASHBOARD_SCHEMA$scores` | renamed |
| `dashboard/catalogue.csv` | `predictions_backtest` variables `pit;pit_lo;pit_hi` | `cdf_at_obs;cdf_at_obs_lo;cdf_at_obs_hi` |
| `dashboard/lib/charts-predictions.js` | `r.pit`, `pit_lo`, `pit_hi`, column key `"pit"` | renamed |
| `tests/testthat/test-forecast.R` | `forecast_pit(...)`, `$pit`, settings, "PIT" in test names | renamed |

- **Frozen files.** Neither `plans/forecast_s110.csv` nor `plans/forecast_s110_exofop.csv` has a `pit` column; no score
  is stored in a frozen file. Not touched; their hash checks must still pass after the rename.
- **Derived committed files.** `plans/forecast_backtest_scores.csv` (header `pit`) and `plans/forecast_checks.csv` are
  rewritten by their `rec_out_targets` on the next run, never by hand.
- **Append-only prose.** Plan 0026 gets a dated note: "PIT" above means the CDF at the observed time, now `cdf_at_obs`,
  settings `forecast_cdf_at_obs_lo`/`_hi`. Plan 0028 gets a one-line pointer. ISSUES.md (frozen) and past CHANGELOG
  entries stay as written.
- **Glossary.** `cdf-at-obs` gains a link to the new term `forecast-history`; `scripts/build_glossary.R` regenerates.
- **Snapshot.** `tests/testthat/_snaps/config-deps.md` (3 hits) is regenerated, not hand-edited.
- **Test (must go red).** `old_score_name_uses(paths)` (its pattern built from string fragments, so the scanner's own
  file does not contain the token) lists every whole-word or `_`-joined `pit` token, any case, in tracked
  files under `R/`, `tests/`, `dashboard/lib/`, `dashboard/*.qmd`, `dashboard/catalogue.csv`, `glossary/terms.yml`,
  `config.R`, `_targets.R`, `scripts/`; the test asserts the list is empty. Seen red on main first; a planted temporary
  file containing the old setting name (built from fragments in the test, so the test file does not report itself) must
  be reported. Out of scope: `plans/`, `ISSUES.md`, `CHANGELOG.md`.

## Part 2: the history

### Which forecast is recorded

The recomputed forward forecast of signal A for Sector 110, exactly as `forecast_table` holds it, in the frozen file's
format: sources `ours`, `ours_naive`, `prereg`, forecast rows and component rows. Each component row also gets `hyp`, the
cycle-count hypothesis number joined from `forecast_fwd$components`; `hyp` is a stable identity, `alias` only a rank by
weight within one run. Not recorded: the frozen file (it never changes; recorded on every row as `frozen_sha256` and
drawn as the zero line), ExoFOP (a write-once copy of someone else's ephemeris), the backtest (a check, already rewritten
each run under `plans/forecast_backtest_*.csv`, past versions in git), signal B (no forecast of ours).

### The committed home

Written only by `forecast_history_append()` (new `R/forecast_history.R`), called only from the target
`forecast_history_file`, which returns `c(history_csv, sources_csv)` with `format = "file"` and `deployment = "main"`
(it calls git and writes `plans/`, as `_targets.R`'s other plans writers do). Because it is a file target, an
out-of-band change to either CSV (checkout, merge, revert) makes it outdated, so the row-hash check reruns and the
current state is re-recorded.

- **`plans/forecast_history.csv`**, one row per run, forecast and component: `run_key`, `run_utc`, `git_sha`,
  `git_dirty`, `r_version`; `code_hash`, `settings_hash`, `inputs_hash`, `env_hash`, `forecast_hash`; `frozen_sha256`,
  `row_hash`; then the frozen-format columns and `hyp`.
- **`plans/forecast_history_sources.csv`**: `run_key`, `input`, `part`, `source`, `content_hash`, `row_hash`. Written
  before the history rows, and only when that `run_key` is absent anywhere in the sources file (the same key implies the
  same sources, because `inputs_hash` is in the key); this check runs on every run of the target, independently of the
  history's latest-key gate (so restoring only the sources file re-adds its rows); a crash between the appends, a restore or an A, B, A revert
  never duplicates them. Tests: `(run_key, input, part)` is unique, and every `run_key` in the history has source rows.

The database (`data/astro.duckdb`) stays derived: `forecast_db`, still its only writer, gets the history through an
argument, `forecast_tables(..., history = forecast_history_read(forecast_history_file))`, so targets orders it after the
append in the same run; it writes tables `forecast_history` and `forecast_history_sources`.

### What each stamp is

All hashes are sha256 of a canonical byte form (`forecast_history_hash()`): numbers as
`writeBin(as.double(x), raw(), endian = "little")`, text as UTF-8 joined with tabs and newlines, lists as sorted names
plus their elements' hashes. Not `serialize()` or `rlang::hash()`, whose bytes change across R versions.

- **`settings_hash`**: every `cfg_*` target upstream of `forecast_table` (today `cfg_forecast`, `cfg_timing`,
  `cfg_timing_epoch`, `cfg_search`, `cfg_fetch`, `cfg_control`, `cfg_prereg`, `cfg_other_years`), passed as arguments so targets tracks
  them. A test compares this list with the `cfg_*` ancestors of `forecast_table` from `tar_network()`. The history's own
  settings (new stage `forecast_history`) are not hashed. Every key of a hashed list counts, including ones that do not
  move the forecast; such a row is attributed to settings.
- **`code_hash`**: target `forecast_history_code`, `cue = tar_cue(mode = "always")`, `deployment = "main"` (so it walks
  the functions `tar_source()` loaded), walking the call graph with
  `codetools::findGlobals()` as `function_call_cycles()` in `R/function_graph.R` does, from
  `FORECAST_HISTORY_CODE_ROOTS` (the project functions named in the commands of `forecast_table`'s ancestors). Each
  function is hashed deparsed without source references, so comments and whitespace do not count. A test checks every
  project function in those ancestors' commands (from `tar_manifest()` / `tar_network()`) is in the walked set.
- **`inputs_hash`**: target `forecast_history_inputs`, one row per input. Light curves: one row per sector of
  `timing_prepared`, `source` the QLP address `tic_to_url()` builds, `content_hash` the hash of the reduced time and flux
  arrays (the FITS file is deleted after reading, so no file hash exists). The claims file by file sha256. The
  pre-registered record by its md5 plus the hash of its parsed values.
- **`env_hash`**: sha256 of `default.nix`, through a new file target `env_file` (`format = "file"`) passed as an
  argument, so an environment-only change adds a row of its own (`changed = "env"`). Every stamp that is part of
  `run_key` reaches the target as a tracked argument; nothing is read by path.
- **`forecast_hash`**: hash of the recorded forecast rows, with exactly the numeric columns `forecast_drift()` compares
  (one shared constant naming them, used by both functions) hashed as `round(x / tol)` kept as a double through the
  canonical `writeBin(as.double())` (with `+ 0` to normalise -0, and NA and NaN mapped to one sentinel, as
  `forecast_drift()` treats them alike), never `as.integer()` (times near 4345 / 1e-6 overflow R's integers; test 12), tol =
  `cfg_forecast$forecast_drift_tol_d` (no new setting), so last-bit floating-point noise adds no row and the history
  uses the same tolerance as `forecast_drift.csv` (grid rounding, so a value straddling a grid edge can still count as a
  move). A change of the tolerance is attributed to "settings" (tested).
- **`git_sha`**: `git rev-parse --short=12 HEAD` (joins `plans/run_log.csv` with `run_utc`). **`git_dirty`**: TRUE
  when `git status --porcelain` over `R`, `config.R`, `_targets.R`, `default.nix` (a setting) is non-empty; NA without
  git. Stamps only, not in `run_key`; a dirty run is still identified exactly by `code_hash`.
- **`run_utc`**: when the target ran (`now` is an argument, for tests).

### When a row is added

`run_key` = hash of (`code_hash`, `settings_hash`, `inputs_hash`, `env_hash`, `forecast_hash`); time, commit and dirty
flag are not part of it. Rows are added only when the file has no run yet or `run_key` differs from the latest
run's key (latest `run_utc`), so a return to an earlier state is recorded. targets skips the target when none of its
arguments changed, so a `tar_make()` that does not rebuild the forecast adds no row; the key check is a second guard. The
target depends on `forecast_freeze_status`, so a run whose frozen hash check stops records nothing.

### Append-only, enforced

Before appending, every existing row's `row_hash` is recomputed; a mismatch stops the run and names the row, nothing
written. Rows are appended (`write.table(append = TRUE, col.names = FALSE)`), never rewritten; afterwards the sha256 of
the file's first N bytes (N = size before) must equal the whole file's hash before, else the run stops. Across commits a
test (test 11) asserts that each CSV at `git merge-base HEAD origin/main` is a byte prefix of the working copy, so a
branch-side rewrite of past rows is caught before merge, while rows main appended after the branch was cut raise no false
alarm. Three outcomes: the ref does not resolve (`git rev-parse --verify` fails, e.g. a shallow CI clone): skip with its
reason (INDETERMINATE, never a pass), and likewise when `git merge-base` fails with a resolvable ref; the ref
resolves but the file is absent there: pass, reason "no prior history"
(this branch's own case); otherwise the prefix check. Seen red in a scratch git repo with a planted edit to an old row.
The dated note records whether `.github/workflows/tests.yml`'s checkout resolves the ref (no workflow is changed here).

**Branches.** On a merge conflict in either CSV, main's file is kept byte for byte and the pipeline is rerun after the
merge: the file target is then outdated, the state is re-recorded once, and the file stays a byte prefix of itself.
Rows are ordered by `run_utc` at read time only. No merge script.

### What the database adds

`forecast_tables()` gains `history` (`forecast_history_read()`) and derives `changed` per run: the names of the cause
hashes that differ from the previous run ("settings", "code;inputs"), "first record" for the first, or "none" when only
the forecast moved (an unexplained cause; see Limits). Computed, not stored in the CSV.

## Part 3: the dashboard

- **Plumbing.** `forecast_history` added to `ARTIFACT_FORECAST_TABLES`, the empty frames in
  `artifact_export_forecast_tables()`, `DASHBOARD_SCHEMA`, `dash.js TABLES`, the `predictions` list in `charts.js`, and
  `forecast_db_read()`'s default `names`.
- **Tab.** Catalogue row `predictions_history`, viz `line`, label "History", term `forecast-history` (new glossary
  entry).
- **Renderer** `renderPredictionHistory()`, pure helpers in new `dashboard/lib/history.js`. Top panel: per transit
  (source `ours`), median minus the frozen median in hours against run date, one line per cycle, zero line = forecast of
  record. Lower panel: each hypothesis's weight (`hyp`, from the lowest cycle; weights are the same in every cycle)
  against run date. Caption figures (number of runs, first and latest run dates, latest `changed`) read from rows,
  marked `data-fact`. Table view: `run_utc`, `git_sha`, `git_dirty`, `changed`.
- **One run.** Single points, no lines; the caption says one run is recorded so far. Not an error.
- **Prose.** One sentence on the History tab in `predictions.qmd`.
- **Tests.** `dashboard/tests/history.test.mjs`: one run, two runs, a missing frozen median (helper throws).

## Tests that must be seen red (each against the stub named)

In `tests/testthat/test-forecast-history.R`, files in `withr::local_tempdir()`; no test writes to `plans/`.

1. **Unchanged rerun** adds no group, bytes unchanged. Red against a stub that always appends.
2. **Changed setting**, same forecast table, adds a group whose cause is "settings". Red against a stub keyed on
   `forecast_hash` only.
3. **Revert** A, B, A gives three groups. Red against a stub that looks for the key anywhere in the file.
4. **Edited past row** stops the append, file unchanged. Red against a stub without the `row_hash` check; a rewrite that
   changes earlier bytes is caught by the prefix check.
5. **A real tar_make** in a scratch `targets` project with a toy forecast and the real history functions: two runs give
   one group and the second skips the history target; a changed `cfg_*` global gives two. Red against a version whose
   target does not take the `cfg_*` lists as arguments.
6. **Coverage** of the settings list and `FORECAST_HISTORY_CODE_ROOTS`. Red after a planted extra `cfg_*` argument in a
   scratch copy of the manifest.
7. **The rename** (`old_score_name_uses()`, Part 1).
8. **Single writer and order.** `forecast_db_write(` once in `_targets.R` (existing); `forecast_history_append(` once,
   inside `forecast_history_file`; `forecast_db`'s command names `forecast_history_file`. Red against a planted
   `forecast_db` that reads the CSV by path.
9. **Out-of-band restore.** In the scratch project, restore the CSV to its previous bytes and rerun: the row is
   re-appended exactly once. Red against a target without `format = "file"`.
10. **Environment only.** Change only the scratch `default.nix`: one new row, `changed = "env"`. Red against a target
    without the `env_file` argument.

## Seeding

No back-fill: a past run's code can be checked out but not its data (FITS deleted, no hash kept), nor its uncommitted
state or environment; a rebuilt row would claim provenance we cannot show. The first row group is example 1, from the
first run after Parts 1-3 are committed (`git_dirty` FALSE), committed on this branch.

## Part 4: rebuild, check and republish (#15)

The artifact was last published on the last version in `plans/artifact_published.csv`, before the peak chart merged.

1. `Rscript --vanilla scripts/run_pipeline.R --offline` (database, renamed score files, first history rows).
2. `Rscript --vanilla scripts/build_dashboard_artifact.R` and its `artifact_problems()` checks.
3. `node scripts/check_artifact_browser.mjs` → `plans/artifact_browser_check.csv`: 1280 px and 400 px, light and dark, no
   console error, no failed request, every page and tab including History; every row PASS. An INDETERMINATE (exit 3,
   e.g. no Chrome) blocks publishing, as a FAIL does.
4. `Rscript --vanilla scripts/stage_artifact_publish.R --dest <scratch dir>`; read every file in its files map (`scores.json`
   has `cdf_at_obs` and no `pit`; `forecast_history.json` row count equals the CSV's); list the files read in the
   CHANGELOG entry.
5. The orchestrator publishes to the same address with the Artifact tool, then `stage_artifact_publish.R --record <id> --dest <the same scratch dir>`.

## Done when

- Rename complete; test 7 green after being seen red on main.
- Frozen hash checks pass; frozen files byte-identical.
- `plans/forecast_history.csv` and `plans/forecast_history_sources.csv` committed with the first row group;
  `forecast_db` writes `forecast_history`.
- Tests 1-12 green, each seen red against its stub (test 12: a median near 4345 BTJD moved by more than the tolerance
  changes `forecast_hash`, one moved by far less does not; red against an `as.integer()` stub).
- History tab shows each transit's median and each hypothesis's weight against run date; browser check passes; artifact
  republished at the same address and recorded.
- Dated notes on plans 0026 and 0028; CHANGELOG entry.

## Limits

- **Causes outside the hashes** (a package update not in `default.nix`, a MAST product replaced at the same address)
  show as `changed = none`: reported, not explained.
- **Coarse settings**: some rows record a settings change with an unchanged forecast; that shows it had no effect.
- **Cycle labels**: if the best hypothesis changes, transits are numbered differently and lines jump; `changed` and `hyp`
  show why. `hyp` is stable only while the list of hypotheses is the same.
- **Tampering**: row hashes catch accidental rewrites; a deliberate edit that recomputes them is caught only by the
  git-prefix test at review.
- **Branch rows**: on a merge conflict main's file wins, so a branch's rows are dropped when main also appended (the
  rerun after the merge re-records the merged state once); when main did not append, they survive the merge.
- **R upgrades**: `deparse()` output can change across R versions, so an R upgrade shows as "code;env", not "env".
- **One star**: the history shows how the forecast moved, not whether it is calibrated.

## Dated notes

Nothing above this heading is edited. Each note is dated and only appended.

### 2026-11-14: implementation stopped before any code (network targets outdated)

Before any change, `targets::tar_outdated()` in this worktree (APFS clone of main's `_targets/`) listed 70 targets. Five
of them are in `PIPELINE_NETWORK_TARGETS$main` (config.R), which the plan's "Where it runs" says must not happen:

- `prereg_zip_file`
- `exofop_help_file`
- `exofop_functions_file`
- `exofop_target_file`
- `exofop_toi_file`

`fetched`, `control_fetched`, `other_fetched` and `prereg_ephemeris` are not outdated. The other outdated targets are the
forecast, exofop, prereg-zip, signal-B and timing-epoch ones that plans 0026-0028 added after main's store was last built
(including `forecast_table`, `forecast_db`, `forecast_freeze_status`). `scripts/run_pipeline.R --offline` would refuse
(exit 2, naming the five). No code was written; Parts 1-4 are not started. Needs an owner decision: either allow those five
network downloads once (they are write-once caches of ExoFOP pages and the pre-registered ZIP), or provide a store in which
they are already built.

### 2026-11-14: proceeding on owner instruction; the five network targets are built once from their caches

Owner instruction 2026-11-14 to proceed without stopping. The five targets (`prereg_zip_file`, `exofop_help_file`,
`exofop_functions_file`, `exofop_target_file`, `exofop_toi_file`) are cache-first and their caches exist
(`data/exofop/{help.html,functions.html,target.json}`, `data/prereg/tic4206066_S110_prereg_final.zip`). They are built
once with `--names` and without `--offline`, and the run is accepted only if every one reports status "cached" (no
request). If any reports "fetched", "request_failed" or "refused", work stops and the reason is recorded here.

Result of the run (`scripts/run_pipeline.R --names=...`, no `--offline`; "10 built, 4 skipped, 0 errored"): `tar_read()` status
of `prereg_zip_file` = cached, `exofop_help_file` = cached, `exofop_functions_file` = cached, `exofop_target_file` =
cached. `exofop_toi_file` is NULL: the fetcher was not called, because the target request is not INDETERMINATE
(`exofop_need_toi_table` is FALSE). No request was made. `tar_outdated()` afterwards lists 72 targets and none of
`PIPELINE_NETWORK_TARGETS$main`, so `--offline` passes. Remaining outdated (all derived, no network): out_forecast_report_drift,
out_signal_b_report_outcome, out_forecast_bt_tables_forecasts, plan_0024, out_timing_result_holdout, forecast_report,
plan_0025, exofop_toi_result, out_prereg_uncertainty_epochs, prereg_uncertainty, forecast_in, prereg_zip_json, forecast_db,
timing_epoch_result, timing_negative_ok, exofop_documented, out_forecast_bt_tables_observations, cfg_signal_b,
out_prereg_uncertainty_check, signal_b_freeze_status, out_exofop_tables_outcome, forecast_fit_bt, forecast_freeze_files,
out_quality_flag_findings_findings, prereg_zip_tables, out_signal_b_report_search, out_forecast_bt_tables_scores,
out_quality_flag_findings_by_camera, signal_b_stem, forecast_fwd, exofop_tables, signal_b_freeze_files,
out_timing_epoch_result_stacks, out_prereg_uncertainty_outcome, exofop_frozen, forecast_table, out_timing_result_matches,
forecast_fit_all, forecast_bt, forecast_bt_tables, forecast_freeze_status, quality_flag_findings, signal_b_frozen,
out_forecast_bt_tables_components, signal_b_fc, forecast_shift_status, out_prereg_zip_tables_check, signal_b_cutoff_snr,
exofop_freeze_files, in_run_log, out_exofop_tables_urls, prereg_ephemeris_b, out_timing_epoch_result_matches,
signal_b_report, out_timing_epoch_result_holdout, out_timing_result_times, exofop_result, out_timing_result_ephemeris,
plan_0011, forecast_frozen, forecast_s98_epoch, timing_result, out_timing_epoch_result_ephemeris,
timing_epoch_negative_status, out_prereg_zip_tables_fields, out_exofop_tables_requests, out_forecast_report_checks, out_timing_epoch_result_negative, out_prereg_uncertainty_cov,
out_exofop_tables_rows, signal_b_search_result, exofop_fwd.

### 2026-11-14: implementation notes (red runs, deviations, first run)

**Red before green.** Each test was run against a named stub (a file overriding one function, sourced after the project code) and
failed for the stated reason, then passed against the real code:
- Test 7 (rename): red on the tree before the rename, 68 lines holding the old token across R/, config.R, dashboard/lib, the
  catalogue, the config-deps snapshot and test-forecast.R; a planted file with the old setting name is reported.
- Test 1: stub `forecast_history_should_append <- TRUE` (always appends): the bytes changed and a second group appeared.
- Test 2: stub `run_key = forecast_hash` only: the changed setting added no group (6 failures).
- Test 3: stub gate "key anywhere in the file": A, B, A gave two groups, not three.
- Test 4: stub `forecast_history_verify` that checks nothing: the edited row was accepted and the append went ahead (3 failures).
  Test 4b: stub `forecast_history_append_rows` without the prefix check: the rewrite of earlier bytes was not caught.
- Test 5: scratch project whose target does not take the cfg_* list (`pass_cfg = FALSE`): the changed setting gave 1 group, not 2.
  Test 9: target without `format = "file"`: the restored CSV was not noticed. Test 10: target without the `env_file`
  argument: the default.nix change was not noticed. Each has a control test that asserts the broken behaviour.
- Test 6: stub with `timing_run` removed from FORECAST_HISTORY_CODE_ROOTS (2 failures), and `_targets.R` with `cfg_timing_epoch`
  removed from the settings list (3 failures). Test 8: `_targets.R` with `forecast_db` reading the CSV by path (1 failure).
- Test 11: stub `forecast_history_prefix_check` that always passes: the planted rewrite of an old row, the FAIL case, was not
  reported (5 failures). Test 12: stub using `as.integer(round(x / tol))`: a median near 4345 BTJD overflowed to NA, so
  moving it by 1e-3 did not change the hash (3 failures).
- JavaScript: stub helper that turns a missing frozen median into 0: "Missing expected exception".

**CI and test 11.** `.github/workflows/tests.yml` checks out with `actions/checkout` at its default depth (no `fetch-depth`), so
`origin/main` does not resolve there: test 11 on the real files is INDETERMINATE (skipped with its reason) in CI, and runs
locally. No workflow was changed.

**Deviations from the plan (smallest change consistent with its intent).**
1. `forecast_history_bytes()` writes each text element with its byte length in front (`<n>:<text>`), joined by tabs, so
   `c("a\tb","c")` and `c("a","b\tc")` differ. Elements of a list are hashed inside the same function, because two functions that
   call each other (hash and bytes) are a call cycle that `tar_make()` refuses.
2. The function that builds the inputs table is `forecast_history_collect_inputs()`; the target keeps the plan's name
   `forecast_history_inputs` (a function and a target of one name would depend on themselves).
3. The history's two path settings are `history_stem` and `history_sources_stem` (stage `forecast_history`): a key starting
   `forecast_` is required by test-forecast.R to be in the forecast stage, which would have hashed them into settings_hash.
4. `DASHBOARD_SCHEMA$forecast_history` is typed out (R/ files load in name order, so `FORECAST_HISTORY_HEADER` does not exist yet
   in dashboard_catalogue.R); a test fails when it and the header differ.
5. The glossary term `forecast-history` and the link from `cdf-at-obs` were added in the Part 3 commit, not Part 1 (the term
   describes a record that did not exist yet).
6. `tests/testthat/test-frozen-evidence.R` gained `cfg_forecast_history` in its evaluation environment (the new target uses
   `rec_path()` with that list).
7. Before the first real run `exofop_toi_file` was outdated again (its upstream `exofop_target_result` depends on `cfg_forecast`,
   whose keys were renamed). It was rebuilt with `--names`: still NULL, no request (outcome FOUND).

**First run (git_dirty FALSE, commit 78f842b9d49d).** `run_pipeline.R --offline`: 57 built, 0 errored. The history holds one group
of 99 rows (27 forecast rows, 72 component rows; `hyp` set on the 63 components of ours, none on the 9 naive ones), 6 source rows;
every median is 0 h from the frozen file's; `plans/forecast_drift.csv` stayed empty. Example 2: a rerun left both files'
sha256 unchanged. The frozen files were not touched.
