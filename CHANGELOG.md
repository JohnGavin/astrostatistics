# Changelog

## 2026-12-05 (GitHub Actions shard pilot: result of run 47533762038, verdict GO; refs GitHub #10)

### Completed
- The pilot of plan 0038 ran once, [run 47533762038](https://github.com/JohnGavin/tess-transit-search/actions/runs/47533762038) (`workflow_dispatch`, default inputs, 4 shard jobs). `scripts/record_actions_pilot.R` wrote `plans/actions_pilot_shards.csv` and `plans/actions_pilot_verdict.csv` from the job logs (not edited by hand). The verdict is GO: all 4 jobs reported, no non-ok star, no search error, no star failed on a 429, 4 of 4 uploaded at the first try and read back equal, fetch ratio 1.04 (bound 2), peak memory 0.975 x 10^9 bytes (bound 2 x 10^9).
- Plan 0038 has a dated section "Result of run 47533762038" (appended; nothing above it is edited): each judged check against its bound, the Hub check, and the reported-only findings.
- Hub check, anonymous: the pilot dataset's `pilot` folder holds one run folder, `s0098-cam4-ccd4-p1`, with 16 files, 4 per shard, as the upload rows record.
- `VERSION` 0.1.2 to 0.1.3 (patch, docs); the rendered `README.md` shows it.

### Findings that shape the next plan (reported, not judged)
- The search is about 6.4 times slower per shard on the runner than the laptop median, while fetch, reduce and write ran at about the laptop rate: search dominates a runner job.
- Usable share and rows per usable star are above the laptop baseline (a different CCD, and the first 4 shards hold the lowest `tic_id`s, not a random sample); the plan predicted the laptop's values, so this prediction missed. Nothing about the stars is concluded.
- Projected sector wall time depends on the concurrent-job limit, which 4 jobs cannot show.

### Deliberately left
- GO allows a full-sector PLAN, not a full-sector run. Nothing started one.

### Known Limitations
- The `hf_429_text_count` is reported only (it can over- and under-count). The concurrent-job figure of 20 is a manual figure to confirm in GitHub's documentation.

## 2026-12-05 (repo renamed to tess-transit-search; refs GitHub #34)

### Completed
- The GitHub repo `astrostatistics` was renamed `tess-transit-search` (owner decision on #34; GitHub redirects the old URLs). The local checkout moved to `astrostatistics/tess-transit-search/`, one subproject of an umbrella folder that is not a repo. Subprojects share nothing directly: no relative-path imports, no shared store, config or data; they meet only through published APIs, public data or a read-only clone of a public repo.
- `README.qmd` (and the rendered `README.md`): the GitHub Issues link points at the new repo; one sentence says this is the TESS transit-search subproject of an astrostatistics umbrella, kept separate from its siblings.
- `.claude/CLAUDE.md`: title, Visibility row (renamed from `astrostatistics` on 2026-12-05, public since 2026-11-29) and a new Location row. The file is on the auto-merge exclusion list, so the PR needs an explicit "merge".
- `VERSION` 0.1.1 to 0.1.2 (patch, chore).

### Deliberately left
- Dated records keep the old name: `ISSUES.md`, `plans/issues_md_github_map.csv`, earlier CHANGELOG entries, plan 0035, `scripts/migrate_issues_to_github.R` (a completed one-off), `tests/expected_skips.csv` and test header comments.
- `config.R` is untouched: changing a value would make the targets outdated.

## 2026-12-05 (review of the weekly Sector 110 watch, PR #52; merged origin/main; refs GitHub #11)

### Completed
- Merged `origin/main`: CHANGELOG kept both sides' entries; `config.R` auto-merged with both sides' keys; the config-deps snapshot needed no change (the snapshot test passes on the merged tree and `tests/testthat/_snaps/config-deps.md` is identical to main's); README structure counts refreshed.
- S1 `scripts/s110_watch_ci.sh` duplicate check: no `--search`; `gh issue list --state all --limit 1000` and an exact-title match; a list as long as the limit is exit 3 (the title cannot be shown absent). The test stub answers `gh issue list` as the real one does for its arguments (state, limit, 30 rows by default) and refuses `--search`, so a `--search` regression fails the tests.
- S2 the script runs with `set -euo pipefail`; the probe's expected non-zero exit is captured explicitly; an empty title is exit 3; a failed `gh issue create` prints `::error::could not open the issue` and is exit 3 (the test now expects exactly 3).
- S3 the workflow is two steps: `probe` (no token, no `gh`; writes `result=` to `$GITHUB_OUTPUT` and the issue text to `$RUNNER_TEMP`) and `issue` (the only step with `GH_TOKEN`; runs only on `result == 'present'`). Absent: green; INDETERMINATE: the probe step is red; present: the issue step runs. Tests check the step layout and that no other step, nor the workflow or job `env`, mentions a token.
- S4 a static test walks from the functions `scripts/s110_watch.R` names through the `R/` files and checks the `pkg::` namespaces of what it reaches are within the five packages, base and utils (the walker is itself tested on a synthetic table); the workflow's install list is now one `pkgs <- c(...)` that a test requires to equal `watch_packages` exactly.
- S5 the install step checks `installed.packages()` after `install.packages()` and ends with exit 1 and `::error::these R packages did not install: <names>`; a test runs that check against an invented package name.
- S6 `s110_alias_period_check()`: an alias with two or more cycles and a spread that is not finite (an NA middle mean, a cycle listed twice) is not ok (INDETERMINATE), with its own reason; one frozen cycle is still ok. Test `6i`.
- S7 `helper-ci-budget.R`: `# schedule-ok:` must be directly above `schedule:`, with a reason of at least three words; the placeholder `<reason>` and a marker elsewhere fail. New fixtures `fail-schedule-ok-elsewhere.yml`, `fail-schedule-ok-placeholder-reason.yml`, `fail-schedule-ok-short-reason.yml`. Header prose updated.
- Nits: plan 0037 dated note of 2026-12-05 (second environment: setup-r with the Posit snapshot `https://packagemanager.posit.co/cran/__linux__/noble/2026-11-30`); the issue next steps say to disable the `s110-watch` workflow; the other products of the sector are in backticks in the issue body.
- Red first: `ci-budget` failed=6; `s110-score` failed=7 (test 6i); `s110-watch` failed=27 error=3 before the script, workflow and issue-text changes. A planted `readr::` call in a reached function made the namespace test, the loaded-packages test and four others fail, then was reverted.
- Full suite (`--all`, local, after all changes): `TOTALS failed=0 error=1 skipped=9 passed=19159`. The one error is `test-forecast-history.R` test 11 (blocked by the global identity hook, not bypassed); the 5 unlisted skips are the local ones (no `data/`, no `_targets` store). The no-mode test goes through the stubbed `PATH`: an earlier version ran the real probe against MAST when the script ignored its mode, and appended a row to the committed log; that row was removed.

### Known Limitations
- The workflow has still not run on GitHub; the job script is tested with stubbed `Rscript` and `gh`. `gh`'s `--jq` does the title listing, so the exact-title match is `grep -Fx` in the script rather than `jq` (so the tests do not need `jq`).

## 2026-12-04 (weekly Sector 110 release watch on GitHub Actions; scoring guards before switch-on; refs GitHub #11)

### Completed
- `.github/workflows/s110-watch.yml`: a weekly (and on-demand) run of the release probe `scripts/s110_watch.R` through `scripts/s110_watch_ci.sh`. Exit mapping: present opens ONE issue (found by its exact title, open or closed) and is green; absent is green with nothing to report; INDETERMINATE, any other status, or a failure to open the issue is red. It commits and pushes nothing (`contents: read`, `issues: write` for the one job), every action is pinned to a full SHA, `persist-credentials: false`. It runs on plain R with five packages from a dated package snapshot, not Nix (a cold Nix build is about an hour); a test checks that the probe's code path loads nothing else. The issue text is `s110_watch_issue_text()` (`R/s110_watch.R`) through `scripts/s110_watch_issue.R`. The workflow file needs an explicit "merge" from the owner.
- `tests/testthat/helper-ci-budget.R`: a `schedule` trigger is allowed only in a file with a comment line `# schedule-ok: <reason>` (a non-empty reason); every other rule is unchanged. New fixtures: `pass-schedule-ok.yml`, `fail-schedule-ok-empty-reason.yml`, `fail-schedule-ok-blank-reason.yml`; `fail-schedule.yml` still fails.
- Review of PR #50, second round (plan 0037, dated note of 2026-12-04):
  - S6: `plans/s110_watch_log.csv` is a tracked file target (`s110_watch_file`) passed into `s110_fetch()`, so a new row invalidates `s110_lc`; a test reads the target graph.
  - N1: `s110_alias_period_check()` (setting `s110_alias_step_tol`): an alias whose per-cycle step changes across the frozen cycles makes the reweight INDETERMINATE. Tested on the frozen amended file and on a fixture with one middle cycle of one alias shifted, which the first-to-last reading does not see. `s110_reweight()` takes `cfg_s110`.
  - N2: row-wise equality of `log_score` with `s110_logscore_exact()` on the sensitivity rows and the post hoc B rows.
  - N3, N4: dated note on which log score the database holds, and that a later non-present probe row closes the fetch gate again.
- Red first: `Rscript scripts/run_tests.R ci-budget` gave failed=3 before the helper change; the two new Sector 110 test files gave failed=5 error=20 before the code.

### Known Limitations
- The workflow has not run on GitHub yet: its first run is a manual `workflow_dispatch` after the owner merges it. The tests check the file's structure, the job script with stubbed `Rscript` and `gh`, and the package set, not a real runner.
- A present result still needs a session to run `scripts/s110_watch.R` and open a pull request with the log row before `s110_score` can be switched on.

## 2026-12-03 (GitHub Actions shard pilot: plan 0038, workflow, prefix guard; refs GitHub #10)

### Completed
- `plans/0038-actions-shard-pilot.md`, committed alone before any code: can a shard run as one job of a GitHub Actions matrix. Pre-registers the scope (4 shards, 1,000 stars, of the second detector by star count in `plans/ccd_slice_selection.csv`, camera 4 CCD 4, taken by rank and not named by hand), what is measured (seconds against the medians of `plans/ccd_full_branches.csv` and `plans/ccd_search_shards.csv`, peak memory, 429 counts, upload time), the decision rules (GO, NO-GO, INDETERMINATE), the verification and what is left for a full-sector plan.
- `R/pilot_guard.R`: the guard. Refuses, before any request or write, the production dataset, an empty prefix, a prefix outside `pilot/<one folder>`, a prefix that equals, contains or lies inside any folder the project publishes or reads (derived from every `hf_prefix` and `hf_source_prefix` of `config.R` and every `ccd/...` literal in `R/`, `scripts/` and `tests/`), and, in preflight, a prefix already on the Hub, a dataset that does not exist, or a Hub that cannot say (INDETERMINATE). `CONFIG_PILOT` drops `hf_repo`, `hf_prefix` and `hf_source_prefix`, so nothing can inherit them. Red first: 13 errors (`could not find function`) with the file moved away, then 96 expectations pass.
- `R/pilot_shard.R`, `scripts/pilot_shard.R`, `scripts/pilot_preflight.R`: one shard as one job, using the functions of plans 0020 and 0021 unchanged (`fetch_reduce_sector`, `process_shard`, `search_shard`, `shard_upload_batch`). The compute phase has no token. The upload phase retries a failed upload with a doubling wait, counts the 429s in its output, checks the Hub listing, and reads the hosted cadences file back (`compare_hosted_file`). Red first: 21 errors with the file moved away.
- `R/pilot_record.R`, `scripts/record_actions_pilot.R`: the parser of the jobs' `PILOT_TIMING` log lines into `plans/actions_pilot_shards.csv` and the verdict of the plan's rules into `plans/actions_pilot_verdict.csv` (refuses to overwrite). The baseline is computed from the laptop run's committed tables, not typed. Tested on synthetic logs only; no real result exists. Red first: 12 errors with the file moved away; each rule shown to fail the verdict on its own, each bound at its edge.
- `.github/workflows/shard-pilot.yml`: `workflow_dispatch` only; `preflight` and a `shard` matrix; the token (`ASTRO_PILOT_HF_TOKEN`, passed as `HF_TOKEN`) only in the upload step; actions pinned to the SHAs of `tests.yml`; `timeout-minutes` 150 for a shard job (the config's value, with the sizing in the plan). `nix/pilot-hf.nix` provides the `hf` program on the same pinned package set as `default.nix` (its address is read from that file); `default.nix` and its cache key are unchanged.
- `config.R`: `CONFIG_PILOT` and `CONFIG_STAGES_PILOT`. `tests/testthat/test-pilot-plan.R` keeps the settings table of the plan equal to the config (checked red by changing a bound) and checks the workflow (checked red by putting the token in the fetch step).
- `README.md` structure counts updated.

### Review fixes (plan 0038 Amendment 1, written first in its own commit; every new test seen red before the code)
- Verdict: `pilot_verdict()` now judges the search (`search_error_share`, `n_search_error` over `n_search_ok + n_search_error`, under the new setting `pilot_search_error_max_share` 0.02; no star handled is INDETERMINATE). Before, a broken astropy gave GO. Red first: with the old code the new tests found no such check and the log with every search erroring was GO.
- Memory: the bound applies to the whole process (`VmHWM`, comparable with plan 0020 D2's worker peak). The compute line has a new field `setup_rss_bytes` (peak after the setup, before the shard's work); the verdict reports the shard's increment and the setup peak, not judged. A reported phase with an NA peak (compute, upload or read back) is INDETERMINATE (a known peak over the bound is still a FAIL); the old `na.rm = TRUE` dropped it. `PILOT_BYTES_PER_GB` names the 1e9 conversion.
- The read back is its own phase and workflow step (`--phase=readback`, no `HF_TOKEN`, anonymous): the upload step keeps the token and no longer reads back. The local row of the cadences file is saved before the upload (which deletes the staged files) and read by the read back step. New log phase `readback`, parsed into `readback_*` columns. A shard with no usable star has the status `no_usable_star` (no upload call, exit 3, INDETERMINATE in the verdict) instead of ending 1 through `already_on_hub`.
- Guard wiring: a process test copies the project with a production dataset, or a production folder, in `config.R` and shows `pilot_shard.R` (compute and upload) and `pilot_preflight.R` exit 3 with the REFUSE reasons before any request. Red first: with the guard bypassed in the scripts, 16 expectations failed. `pilot_assert_guard()` was unused and is deleted; the scripts share `pilot_guard_run()` and `pilot_guard_report()`, and `pilot_run_target()` / `pilot_order_by_stars()` hold the detector order and the run folder once (the detector check, both scripts).
- Banned patterns replaced: `suppressWarnings(as.*)` by check-then-convert (`pilot_peak_rss_bytes`, `pilot_whole_number`, `pilot_num`), `suppressWarnings(max())` by `pilot_max_or_na()`, `stop(e)` by `rlang::cnd_signal(e)`, `stopifnot` by `cli::cli_abort()` naming the column, and the guard's silent `NA_integer_` now carries the condition's message into the reason (`pilot_hub_status()` returns NA with a `reason` attribute; a 401 or 403 adds "is the dataset public?"). Also fixed: `job_seconds_median` added vectors of different length when a compute line was missing.
- `config.R`: the pilot's number of concurrent jobs in the projection comes from `pilot_shards`; the other two (20, 256) are marked `# MANUAL: no machine-readable source ... see #51`.
- Workflow: `persist-credentials: false` on both checkouts. Tests: the secret check also finds `toJSON(secrets)`, an index into `secrets`, a function of `secrets` and `secrets: inherit` (shown red by planting each in the fetch step).
- `n_429_hf` is documented as reported only (it can over-count and misses silent retries); the report row is now `hf_429_text_count`. The amendment says P4 detects HTTP 429 only.
- Full suite (`--all`, local): `TOTALS failed=0 error=1 skipped=9 passed=18270`. The one error is `test-forecast-history.R` test 11 (blocked by the global identity hook, not bypassed); the 5 unlisted skips are the local ones (no `data/`, no `_targets` store). Pilot files alone: `failed=0 error=0 passed=603`; `test-ci-budget.R` passes.
- Left as they were: the 68-minute figure (it has no machine-readable home: a comment in `tests.yml`) and the prose numbers.

### Known Limitations
- The pilot has NOT been run, and nothing was uploaded or triggered. The owner must first create the public dataset `CONFIG_PILOT$pilot_hf_repo`, create a fine-grained Hugging Face token with write access to that dataset only, store it as the repository secret `ASTRO_PILOT_HF_TOKEN`, merge the workflow, and start it by hand.
- `scripts/verify_hf.R` is not applied to the new prefix: it reads the single-file layout of plan 0019 (`cadences.parquet`, a README, a MANIFEST with row groups and column sums), which the sharded layout does not have, so it would end INDETERMINATE for a reason that has nothing to do with the data. The plan says so and uses the function it calls (`compare_hosted_file`) on the shard layout instead.
- The 429 counts are lower bounds: `R/fetch.R` (protected) records only a star's last download failure, and the `hf` program's own retries are silent. The decision uses the exact part (stars that FAILED on a 429).
- The pilot dataset must be public: the uploader's Hub listing check sends no token.
- The concurrent-job limit of the owner's GitHub plan is not assumed; 4 jobs cannot show it.

## 2026-12-03 (Sector 110 scoring of signal A: plan 0037, switched off; release probe; refs GitHub #11)

### Completed
- `plans/0037-s110-scoring.md`, committed alone before any code: QLP is the product of record, the wait rule, one scoring path, the sources of record (ours from the amended frozen file, ours_naive, prereg, exofop), INDETERMINATE reasons, the pre-registered record's four-outcome rule quoted verbatim from the Zenodo PDF (its sha256 in the plan), the alias reweight, the sigma_obs sensitivity, the post hoc B rows after plan 0032, and the release watch.
- `R/s110_score.R`: the prereg rows get bounds from their single stated-sigma component (`forecast_interval_row()`), then every source is scored by the unchanged `forecast_score_all()`. Also the observation builder (over `forecast_backtest_observations()`), the reweight, the sensitivity, the four-outcome rule as a cross-check, the post hoc B gate / timing / scoring, and `s110_add_tables()` (the database wrapper, outside `R/forecast.R`). No protected file is edited.
- `_targets.R`: `cfg_s110`; section 10k (`s110_lc` .. `out_s110`) and 10k' (`s110_bph_*`). `config.R`: stage `s110` with `s110_score = FALSE` and `s110_b_posthoc_score = FALSE`; while off every A target returns "off", fetches and writes nothing, and the B gate refuses. Graph tests: no B-period target downstream of an A target; `timing_prepared` and `other_plan` read nothing new and their commands equal origin/main's.
- `R/s110_watch.R` and `scripts/s110_watch.R`: the release probe (present / absent / INDETERMINATE; exit 0 / 1 / 3). First record in `plans/s110_watch_log.csv`: absent.
- Red first: both new test files failed with `could not find function` before any code. After green, planted faults (bounds not filled, `>` for `>=` in O3, no reweight update, B gate without the file check, the switch ignored, an unreadable reply called absent, an A target feeding `timing_prepared` and B's timing, a retyped constant) each turned their test red; all restored.
- Review of PR #50 (plan 0037, dated note of 2026-12-03, committed before the code):
  - Owner decision "Exact log score of record": `s110_logscore_exact()` computes the mixture log density by log-sum-exp; it fills `log_score` of every Sector 110 row (A, the sensitivity rows, post hoc B). It equals `forecast_logscore()` wherever that is finite and stays finite where that gives `-Inf`; the direct value stays as the labelled check column `log_score_direct_check`. `R/forecast.R` is untouched.
  - Alias reweight: z and z_frozen per alias; each alias is scored at its own transit nearest the epoch (phase wrap-around, period read from its frozen means); repeated at sigma_obs times the frozen scale s, unjudged.
  - `s110_fetch()` refuses (INDETERMINATE) unless the last row of `plans/s110_watch_log.csv` says present (`s110_watch_stem` moves into the `s110` stage).
  - Release probe: a positive control (the star's QLP light curve in the claims file's searched sector, and `paging.rowsTotal` equal to the rows returned) or INDETERMINATE; any uncaught error in `scripts/s110_watch.R` exits 3, never 1.
  - Timing: only the preparation's known no-data refusals are "no Sector 110 data"; no trial period near A's (`spectrum_at()`) is INDETERMINATE; other errors stop. "S unavailable" reason; an explicit reason for a post hoc B light curve with no manifest; the `# MANUAL` comment cites #51; test 10 checks the pinned hashes instead of a two-dot diff against origin/main.
  - Red first: 23 of 46 tests in the two files failed before the code (for example `could not find function "s110_logscore_exact"`, `unused argument (present)`, the script exiting 1 instead of 3 on a broken `config.R`); then 0 of 46. Full local suite (`scripts/run_tests.R --all`): `TOTALS failed=0 error=1 skipped=9 passed=17845`; the error is `test-forecast-history.R` test 11 blocked by a global commit-identity hook on this laptop, and the 5 unlisted skips need `data/` or a `_targets` store.

### Known Limitations
- The four-outcome rule's constants are hand entries from the record's PDF (`# MANUAL` in `config.R`, tracked in #51); a test ties each to the quote in plan 0037. The outcome of record is what the record's own frozen code posts; parsing it is a later change.
- The unchanged timing preparation computes a full BLS spectrum of the Sector 110 light curve; only the value at A's period is used and the spectrum is not kept.
- The alias reweight is conditional on the seven frozen components of the cycle (no "none of the above"); the z columns show how far the epoch is from each.
- Not in this change: the scheduled workflow that runs the probe, and the dashboard page.

## 2026-12-03 (review of the staged-hash record; refs GitHub #1)

### Completed
- `record_artifact_publish()` has no silent default: it needs `staged` (the `--dest` folder), or the named opt-in `source = "live"` for the old live-folder path (used by the existing tests); the success message names the source ("from the staged copy ..." or "from the live folder"). Neither given, or both, is exit 2.
- Decision: what was published is the staged copy, so the record holds the copy's hashes once the copy agrees with `staged_hashes.csv`. A live folder that has moved on since staging no longer blocks the record; it is a `note:` in the message (the next stage then lists those files as CHANGED/NEW). A staged copy that disagrees with its manifest is still exit 3, with "stage and publish again".
- Rows come from the freshly hashed copy (not the manifest's unchecked `bytes`). A manifest that lists a file twice, has the wrong columns, is unreadable, or an empty staged copy with a header-only manifest is exit 3 with a message.
- A sha256 failure now shows the real error text (it was flattened by `c(copy, live)`).
- The stage guards the manifest and files-map writes (exit 3, not an uncaught error) and refuses a build folder that holds `staged_hashes.csv` or `files_map.json` (exit 3).
- `plans/0029-forecast-history.md` step 5 shows `--record <id> --dest <dir>`.
- Tests: a real-Rscript test of `--record` (exit 0 / 3 / 2, no record on 3), the stage-time race and unhashable-copy branches, the write guard, malformed and duplicated manifests, messages asserted in the exit-3 tests.
- Second review (same day): a live folder that differs from the staged copy (or is missing, or cannot be hashed) is now a `WARNING: ...` line on its own, printed to stderr and in the message, so a wrong `--dest` is seen before the record is committed (plan 0029 step 5); a missing live folder no longer refuses a staged record (only `source = "live"` needs it). The record file is written beside itself and renamed, and a failed write is exit 3 with a message and no partial record; the script maps any uncaught R error to exit 3. A build folder holding `files_map.json` or `staged_hashes.csv` is now exit 1 (a definite finding). `staged` must be one non-empty string (else exit 2). A literal NA hash in the manifest says "the manifest has a missing hash for <file>". `.DS_Store` is ignored when comparing `--dest`, the manifest and the live build, and never recorded. Exit-code headers list the exit-3 causes. Script test added for `--record v --dest D --build` (exit 2; the check already existed, so that test was green from the start).
- Red first (second review): 16 failures and 3 errors before the code change, `TOTALS failed=16 error=3 passed=154` for the file; after it, the file is green.
- Red first (first review): with the old `R/artifact_publish.R` the new file gave `TOTALS failed=23 error=10`; with `staged = dest` dropped from the script the script test gave `TOTALS failed=5 error=1` (exit 2 instead of 0/3).

### Known Limitations
- The artifact checks run on the live folder, not on the copy (pre-existing).
- Two exits (copy hash failure, a changed live file during the copy) leave a non-empty `--dest` behind (pre-existing).
- The stage-time content checks (`artifact_problems()` and the chunk checks) still run on the live folder, not on the copy that is then made: a file that changes in between is caught only by the manifest comparison, not by the content checks (pre-existing; not changed here).

## 2026-12-01 (artifact publish records the staged copy's hashes; roborev 15222, refs GitHub #1)

### Completed
- `stage_artifact_publish.R --dest` now writes `staged_hashes.csv` (file, bytes, sha256 of every copied file) into the dest folder, taken from the copy itself; a live file that changes during the copy is exit 3.
- `--record VERSION_ID` now needs `--dest DIR` (the folder that was published) and records the staged copy's hashes from that manifest, not a fresh hash of the live `dashboard/_artifact/`. If the staged copy no longer matches the manifest it exits 3 (INDETERMINATE) and records nothing (changed on 2026-12-03: a moved-on live folder is now only a note). Exit codes are unchanged: 0 / 1 / 2 / 3.
- `record_artifact_publish()` has a `staged` argument (see 2026-12-03: the live-folder path is now the named opt-in `source = "live"`).
- Red first: the four new tests in `test-artifact-publish.R` failed (`unused argument (staged = ...)`, `object 'ARTIFACT_STAGED_MANIFEST' not found`).

### Known Limitations
- No root `DESCRIPTION` exists, so there is no `Version:` to bump.

## 2026-11-30 (Signal B first freeze takes the cached-data probe; the drift table reports the amended forecast; refs GitHub #42)

### Completed
- Finding 2 (owner approved changing protected `R/signal_b.R`): `signal_b_freeze()` has a new argument `s110_cached = NA` and passes it to `forecast_freeze()`. Before, a first write of B's file would abort ("cannot be decided") once the B gate passed. The `signal_b_freeze_files` target passes `forecast_s110_cached(...)` like the other freeze targets. Status "none" for an empty table and verification of an existing file are unchanged. The protected-file check for `R/signal_b.R` in `test-b110.R` and `test-quiz-pages.R` is now a pinned hash (`tests/testthat/helper-protected-files.R`), updated in the same commit. Red first: the new test failed with `unused argument (s110_cached = NA)`; `FALSE` writes B's file in a tempdir, `NA` and `TRUE` refuse and write nothing.
- Finding 3: `forecast_report$drift` held only the drift against the superseded original file. New `forecast_drift_table()` stacks the drift of the original and the amended freeze, with a first column `frozen_file` naming the file each row is compared with. Red first: `could not find function "forecast_drift_table"`.

### Known Limitations
- `plans/forecast_drift.csv` is not regenerated in this change (it keeps its old columns until the next pipeline run): its input `forecast_table` needs the full forecast fit chain over the light curves, and this checkout has no store for it. Follow-up: run the pipeline and commit the regenerated file (never edit it by hand). The frozen `plans/forecast_s110*` files are untouched.
- No root `DESCRIPTION` exists, so there is no `Version:` to bump.

## 2026-11-29 (tests back on GitHub-hosted runners now the repo is public; GitHub #39 step 3)

### Completed
- `.github/workflows/tests.yml`: `runs-on: ubuntu-24.04` under the line `# hosted-ok: public repo` (hosted minutes are free for a public repo). The Install Nix step and the Nix store cache restore and save steps are back, with the same pinned SHAs as before PR #40 (a cold Nix build takes 57-68 minutes without the cache). `timeout-minutes` 90. `fetch-depth: 0`, the draft skip, the concurrency cancel, the paths filters and `permissions` are unchanged. The header says why, that a public repo has 10 GB of cache storage, and that a self-hosted runner must never be attached to this public repo (fork pull requests could run code on it).
- `tests/testthat/helper-ci-budget.R` comments updated for a public repo; no assertion or fixture changed.
- `.claude/CLAUDE.md` Visibility row: public since 2026-11-29.

## 2026-11-29 (tests workflow: full-history checkout; refs #39)

### Completed
- `.github/workflows/tests.yml`: the checkout step uses `fetch-depth: 0`. On a pull request run the default depth of 1 left no merge base with `origin/main`, so test 11 of `test-forecast-history.R` was an unlisted INDETERMINATE skip and the run exited 3 (run 46258356184). The skip is not added to `expected_skips.csv`; the check now runs in CI.

## 2026-11-29 (quiz-bank tests: roborev 15860 findings still open; 16067 checked)

### Completed
- `tests/testthat/test-quiz-bank.R` only. Test 2 now also checks the stem and explanation of every question: no raw 6-decimal value, the correct option's text appears in a number question's explanation, and each pair question's explanation shows both sectors' lengths formatted from `values.json`. Tests 4, 5 and 6 assert that pair questions exist before looping over them (the loops no longer pass on none). Test 3's rounding-collision case uses five factors that all round to the truth's text (1.00001 .. 1.000035), so only the collision, not the option count, can cause the skip.
- Seen red first, each by changing the input and not the code: planting `0.662747877410766` in an explanation fails test 2 (2 failed); a ratio window that yields no pair question fails test 4 (1 failed); distinct factors in the test 3 case fail it (3 failed). Restored: 9 tests, 286 expectations, 0 failed.
- Roborev 15860 findings 1 and 2 (unreachable thresholds) were already fixed on main (`expect_gte(checked, 6L)`, `expect_gte(n_mc, 5L)`).
- Roborev 16067 checked: finding 1 already fixed (the amended files are tracked on main; `test-forecast.R` 39 tests, 253 expectations, 0 failed), findings 2 and 3 not changed (`R/signal_b.R` is protected; the drift table schema needs an owner decision).

## 2026-11-28 (tests run on the self-hosted Mac runner; guard test against hosted minutes; GitHub #39)

### Completed
- `.github/workflows/tests.yml`: `runs-on: [self-hosted, macOS, ARM64, nix]` (runner `mac-astro`), so the repo uses 0 GitHub-hosted minutes while private (1,512 of the shared 2,000 went here in November; llm#1873). The Install Nix step and both Nix cache steps are gone; setup-node stays (Node is not in the project shell). `timeout-minutes` 20 (suite measured at 526 s). Both paths filters now list `.github/workflows/**`.
- `tests/testthat/test-ci-budget.R` with `helper-ci-budget.R` (`ci_budget_check()`) and 13 fixtures in `tests/testthat/fixtures/ci-budget/`. Every job must run on `self-hosted` (unless `# hosted-ok: public repo` is the line above its `runs-on:`), set `timeout-minutes`, and the workflow or job must set `cancel-in-progress: true`; triggers are only `pull_request` and `push` on `main`, and `workflow_dispatch`. Both the `TRUE` key (a bare `on:`) and a quoted `"on":` are read.
- `tests/expected_skips.csv`: a row for `test-faq-values.R` test 15 in CI (no `_targets` store); it was the one unlisted skip, so the suite exited 3 in a CI-like checkout. `README.md` tests/ file count updated.

### Known Limitations
- No test runs before a push, so a PR that adds a hosted job can run it once on hosted before the guard goes red.
- When the repo goes public the job returns to a hosted runner with `# hosted-ok: public repo` (step 3 of #39); the Nix install and cache steps then need restoring.

## 2026-11-25 (post hoc Sector 110 forecast of signal B, frozen before 2026-12-01; plan 0036, GitHub #21)

### Completed
- Owner instruction 2026-11-25. Plan 0036 written and committed alone first. `R/signal_b_posthoc.R` (new) freezes three sources for signal B in `plans/forecast_s110_b_posthoc.{csv,sha256}` (sha256 `f627d0e7...`), once, through `forecast_freeze()` with `s110_cached = forecast_s110_cached(...)` (FALSE on this data): the pre-registered record's B times with their stated sigma (FROZEN, 3 transits), ExoFOP's TOI 7930.01 ephemeris (FROZEN, 3 transits; within 0.18 min of the record's) and ours (INDETERMINATE: B could not be timed in Sectors 6, 32 or 98, "no entry in sector 6, 32, 98 (not_covered, calibration_failed, calibration_failed)"; a status row with the reason is frozen, nothing else of ours).
- Every row, the file name, the database rows (example `s110_posthoc_b`, `record_status` "post hoc", a `note`) and the outcome tables (`plans/signal_b_posthoc_{outcome,comparison,components}.csv`) say post hoc. Plan 0026's outcome of record, "no B forecast" (`plans/signal_b_outcome.csv`), is unchanged, as are A's three freezes, `R/signal_b.R`, `R/b110.R`, `R/forecast*.R` and plan 0032.
- Settings `b_posthoc_*` (new stage `b_posthoc`, target `cfg_b_posthoc`); `config-deps` snapshot accepted for the new keys only. Targets `bph_*` in `_targets.R`; `forecast_db` now wraps `forecast_tables()` in `b_posthoc_add_tables()` (not run: the database and the forecast history were not rebuilt).
- Tests (`test-signal-b-posthoc.R`, 122 expectations): written first; falsified twice on purpose (label dropped: 4 failed; refusal bypassed by a typed `s110_cached = FALSE`: 8 failed), restored.
- Plan 0026 got a dated note; plan 0036 has its own dated note with the deviations.

### Failed Approaches
- The first run wrote the frozen file with the reason "the gate passed but there is no ephemeris" (wording of `signal_b_forecast()`, false here). Fixed before any commit (`bb8f24a`), the untracked outputs of that run (sha256 `6933d43d...`) deleted and the targets re-run. Both runs are in `plans/run_log.csv`.

### Known Limitations
- Ours is INDETERMINATE, so December can score only the record's and ExoFOP's B times; they are a post hoc comparison, not a test of B (plan 0032 is the test).
- The Predictions page charts only examples ending in `_forward` and does not show the post hoc forecast. The database path is tested on stand-in tables only.
- Run against APFS clones of main's `_targets/` and `data/` (`cp -cR`), main never written; `--offline`, no request.
- This PR adds a frozen-forecast record: a Class C merge.

## 2026-11-23 (restore R/forecast*.R to the protected-files guard test)

### Completed
- `tests/testthat/test-quiz-pages.R` test 18: `R/forecast*.R` is back in the protected-paths diff against `origin/main` (removed temporarily by #36 so the amended-freeze fix could land); the two explanatory comment lines are gone. Follow-up to #36.
- Seen red first: appending a comment line to `R/forecast.R` makes test 18 fail with `actual: "R/forecast.R"` (`[ FAIL 1 | PASS 83 ]`); after `git checkout -- R/forecast.R` the file gives `[ FAIL 0 | WARN 0 | SKIP 0 | PASS 84 ]`.

## 2026-11-23 (Sector 110 forecast of signal A: alias alignment, shift checks, freeze guard and an amended freeze; GitHub #30 and #31)

### Completed
- #30 finding 1 (scatter scaled twice) and finding 2 (no per-hypothesis inputs): already resolved before this change. `timing_fit_ephemeris()` returns `hypotheses` with raw `var_t0`, `var_p`, `cov` (`R/transit_timing.R`), and `forecast_components()` applies `s^2 = max(floor, chi2_red)` once. No code change.
- #31 finding 1 = #30 finding 3 (fixed): `forecast_components()` (`R/forecast.R`) now gives each alias the cycle of its own line nearest the time the best alias predicts, `n_i = round((t_best(n) - t0_i) / P_i)`, recorded as `n_hyp_cycle`; the output columns are unchanged. Callers (`forecast_cycles`, `forecast_window_cycles`, `forecast_forward`, `forecast_backtest`, `signal_b`) use the function unchanged. In the Sector 98 backtest the component means of one cycle spanned 23.6 d at cycle 798 (3990.1 to 4013.7; period 3.18 d); now every cycle's components are within one period (`plans/forecast_backtest_components.csv`).
- #31 finding 2 and #30 finding 4 (fixed): a backtest PASS is withdrawn to INDETERMINATE, naming the check, when a shift check is FAIL or INDETERMINATE (`forecast_backtest_gate()`; the target `forecast_bt_gated` feeds the tables and the database). I kept the pre-registered half-period shift (`shift_by_half_period`, plan 0026) and added `shift_by_predictive_sd`: the shift is `forecast_shift_sd_multiple` (4) predictive sd of the backtest's own epoch forecast (`config.R`); a shift of half a period or more cannot be judged and is INDETERMINATE. Result for Sector 98: half-period FAIL (cannot be contradicted), predictive-sd INDETERMINATE (4 sd is 8.7 d, over half the 3.16 d period); the outcome stays INDETERMINATE (too wide, as before), now with the dependency tested.
- #30 finding 5 (fixed): `forecast_freeze()` writes a first file only when `s110_cached` is FALSE; TRUE (Sector 110 data cached) and NA (the default, cannot be decided) refuse and write nothing. `forecast_s110_cached()` decides from file and folder names under `data/` (QLP tag `s0110`) and the fetch stage's sector; on this project's data it is FALSE. The argument is lazy, so verifying an existing file never runs the probe.
- Amended freeze (owner decision 2026-11-23): `plans/forecast_s110_amended.{csv,sha256}` written once by the pipeline (sha256 `bdb7b2b4...`); `plans/forecast_s110.{csv,sha256}` is untouched (`f49544e0...`) and still verified. `plans/forecast_drift.csv` (generated) is the original's drift from the corrected code; `plans/forecast_checks.csv` has rows `freeze`, `freeze_amended`, `shift_by_half_period`, `shift_by_predictive_sd`. The database carries both files' rows, each with its own hash, and a new column `record_status` ("of record" for the amended one, "superseded" for the original, whose rows have the example `s110_superseded`, so the Predictions page still plots the forecast of record only). Dated note in `plans/0026-s110-forecast.md`.
- Forecast movement, frozen to amended, per cycle 903 to 911 (`plans/forecast_drift.csv`): median earlier by 21.7 to 22.0 s, 95% lower bound earlier by 66.1 to 67.1 s, 95% upper bound earlier by 69.8 to 70.8 s; one alias component (alias 6) moves by a whole period (3.19 d, weight 0.001 to 0.002).
- Tests (`tests/testthat/test-forecast.R`, plus first-write calls in `test-exofop.R` and `test-signal-b.R` given `s110_cached = FALSE`): seen red first on the old `ni` expression (`failed=7`), and the sd-shift tests seen red with `forecast_shift_sd_multiple = 0` (`failed=6`), then green.

### Failed Approaches
- None needing a note beyond: the pipeline was run with `scripts/run_pipeline.R --names=...` for the forecast targets only; the full outdated set (183 targets, including `b110_*` and `confirm_fresh_*` fetches) was left alone because the store is older than the config. `--offline` refuses the run because the exofop and prereg file targets are outdated; both read a cache that exists (`data/exofop/`, `data/prereg/`), and `plans/run_log.csv` has no new `fetch:` row.

### Known Limitations
- Choosing the nearest transit per alias makes the mixture agree on which transit it forecasts; it does not say which alias's period is right, and an alias that predicts a transit more than half a period away is folded into the nearest one (noted in plan 0026).
- `forecast_s110_cached()` reads names, not file contents: a parquet written by a fetch of Sector 110 under another name is not opened (the fetch sector setting covers the pipeline's own fetch).
- `R/signal_b.R` is held byte-identical to `origin/main` by `test-b110.R`, so `signal_b_freeze()` was not given the `s110_cached` argument: the default (undecidable) means signal B's first freeze would now be refused until a PR that may touch `R/signal_b.R` passes the evidence. No B forecast exists today (status "none"), so nothing is affected now; it fails loud, not silent.
- `tests/testthat/test-quiz-pages.R` test 18 listed `R/forecast*.R` among files that must equal `origin/main` (a guard for the quiz PR); it no longer does, because this fix changes `R/forecast.R` by owner decision. `plans/forecast_s110.sha256` stays protected there.
- `tests/testthat/_snaps/config-deps.md` accepted: the only difference is the five new `forecast_*` settings.
- The `freeze_amended` row reads "verified" (the status target runs after the file target wrote it), as the `freeze` row did for the original.
- This PR changes a frozen-forecast record: a Class C merge.

## 2026-11-16 (test-suite hardening: nine high findings of the test review, plan 0034, no GitHub issue yet)

### Completed
- Finding 1 and 2 and the type, quality and flux rules of 3: `R/cadence_check.R` (new; `check_cadences()` reports PASS, FAIL or INDETERMINATE per rule: `flux_err` above 0, `flux` above 0, `quality` 0, time strictly increasing within each star, column types) and the leaf target `cadences_check` in `_targets.R`. Nothing that a built target calls was edited (`reduce_cadences()` and `normalise_lc()` still accept 0 and tied times; detecting them at the data boundary, not refusing them, is the point). On the held 9.9 M-row `data/cadences.parquet` every rule is PASS.
- Finding 5: `expect_tracked()` replaces `skip_if_not(file.exists(...))` at 27 sites on files git tracks (a missing committed file now fails); a guard test fails if such a skip returns.
- Finding 7: depth, duration and epoch of the top BLS signal are checked, for `bls_search()` and `search_one()`. Finding 8: `search_one()`'s `too_few_points` branch and its boundary. Finding 9: `download_with_retry()` (status handling, retries, the 1, 2, 3 s waits) with curl and `Sys.sleep` replaced in the tests only.
- Finding 6: `plan_csv_problems()` runs over every tracked `plans/**/*.csv` (four universal invariants and three measured families).
- Finding 4: `scripts/run_tests.R` exits 0 only when every skip is on `tests/expected_skips.csv` for the environment (`ASTRO_TEST_ENV`, `GITHUB_ACTIONS`); an unlisted skip or an unusable list is 3; a failure is 1. New `--expected-skips` and `--skips-report`.
- Every new test was seen red for a named planted fault (a scratch copy), then green; the faults and their failing lines are in the dated notes of `plans/0034-test-hardening.md`.
- No file of `R/` other than the new `R/cadence_check.R` differs from origin/main; `plans/forecast_s110.sha256` still matches. `tar_outdated()` on clones of origin/main and of this branch, each with a clone of main's store and data: the outdated set differs by exactly `cadences_check`; the commands and dependencies of the 300 other targets are identical.

### Failed Approaches
- A first version of the plant for the `expect_tracked()` helper gave the same failure count as the real helper; the test now has two lines after the early return so the counts differ. A first version of the unterminated-quote test accepted an alternative message and did not go red when the parse-warning check was removed; it now demands "parse warning".
- Review F6 asked for the BLS duration to equal the grid value 0.08; measured, astropy's fast method returns 0.081, so the test asserts within 0.005 of 0.08.

### Known Limitations
- `cadences_check` stops the run with a named error and stores no result, but does not stop `cadences_file` being written in the same `tar_make()` (gating it would outdate the 128 MB parquet and the Hugging Face staging: owner decision). The time-window rule is dropped until plan 0033's orbit table exists. Refusing `flux_err <= 0` and tied times inside `reduce_cadences()` / `normalise_lc()` (Option B) is deferred: it would outdate every download. The 16 medium and low findings are a follow-up plan. `check_cadences()` does not cover `control_cadences` or Sectors 6 and 32.
- The skip allow-list is as good as the two full runs and the static inventory it came from; a skip that fires only in real CI shows up there first, as INDETERMINATE.

## 2026-11-16 (pre-registered test of signal B in Sector 110, step 1: code and tests on synthetic data, plan 0032, GitHub #21 and #11 item 2)

### Completed
- `R/b110.R` (new; `R/confirm.R`, `R/confirm_fresh.R` and `R/signal_b.R` are byte-identical to `origin/main`), config stage `b110` (15 settings, values as in the plan), pipeline section 10j, tests `tests/testthat/test-b110.R` (plan tests 1-11). The stratum split (capped / not capped spread), per-stratum cutoff tables through the unchanged `confirm_cutoffs`/`confirm_check` pieces, A's catalogue mask for B and the matched 2/7 comb for null stars (both on raw cadences, before preparation), the kept-transit and leak rules, the outcome rule over the unchanged `confirm_gate()` (the rate of record is read from B's stratum row), and the committed `b110_step3` switch (FALSE) that every step-3 target refuses behind.
- Everything on synthetic data. **Nothing was fetched**: no Sector 110 file or target list, no light curve of TIC 4206066, no network access; `tar_make()` was not run on any new target. Step 2 (the null and the cutoff table) waits for QLP's Sector 110 target list.
- Each test seen red twice over: first with the code absent (`failed=9 error=22 passed=5`), then on a named planted fault per test, restored and `cmp`-checked each time (recorded in plan 0032's dated note).
- `tar_outdated()`: 131 targets outdated on a scratch copy of `origin/main`'s store, 163 here; the difference is exactly the 32 new targets, no existing target became outdated. `git diff origin/main -- R/confirm.R R/confirm_fresh.R R/signal_b.R` is empty. Config-deps snapshot reviewed: only the 15 new keys, the stage `b110` and the target `cfg_b110`. `README.md` re-rendered (project-structure counts: R 79, plans 301, tests 146).
- Full suite: 15,246 passed, 0 failed, 2 skipped (`TOTALS failed=0 error=0 skipped=2 passed=15246`) (dashboard-timing excluded because it needs Chrome).

### Failed Approaches
- The first green attempt had three faults of my own in tests and code (a `modifyList()` that kept the old hash attribute, five undefined stars where two were needed, a wrapper list returned by `b110_observe()`); fixed, see the dated note.

### Known Limitations
- Where the code differs from the plan (the leak distance is a function, not a setting; the draws are over candidate stars before the mask; the comb's phase scheme; the extra removal of TIC 4206066 from the fetch list; the leak rule's window; step-3 path guards): listed in plan 0032's dated note, each the smallest option consistent with the plan.
- No result exists: step 2 and step 3 are later PRs, in the plan's order. The step-3 targets are defined and cannot run until `b110_step3` is set TRUE after the step-2 commit is pushed.

## 2026-11-15 (confirmation cutoff with a capped spread, on fresh Sectors 6 and 32, plan 0031, GitHub #21)

### Completed
- `R/confirm_fresh.R` (new; `R/confirm.R` is byte-identical to `origin/main`), config stage `confirm_fresh`, pipeline section 10i-b, tests `tests/testthat/test-confirm-fresh.R`. One change from plan 0030: z's denominator is `max(mad, 0.05 * median)` of the star's other windows (the spread is floored instead of the star being dropped); undefined only with fewer than 15 finite off windows or a non-positive median. Each test seen red on a named planted fault (recorded in plan 0031's dated note).
- Part B (the evidence): fresh random samples of 1,000 stars from the QLP target lists of Sectors 6 and 32 (never a claimed star or a Sector 98 sample star), fetched by the pipeline's own code (0 failures, 0 without TESSMAG, 276 MB, 537 s), prepared with the segment minimum scaled to the cadence, same cutoff rule and held-out check as plan 0030. **Sector 6 (QLP 1800 s): cutoff z 5.811, check 21 of 499 exceedances (0.042; interval 0.028 to 0.060), PASS, gate false-alarm rate of record 0.022. Sector 32 (QLP 600 s): cutoff z 3.392, 24 of 499 (0.048; 0.033 to 0.067), PASS, rate of record 0.026.** Predictions (70% and 55% PASS) both came out PASS. Camera, period-bin, capped / not capped, power and fetch tables committed (`plans/confirm_fresh_*.csv`).
- Part A (post hoc, labelled so): Sector 98 with the cap, from the committed statistics: cutoff z 6.582, PASS, `usable` FALSE ("post hoc: rule chosen after seeing these stars"); the unchanged `confirm_gate()` returns INDETERMINATE for it (`plans/confirm_posthoc_{cutoffs,power}.csv`).
- Plan 0030 untouched: its 13 targets' commands equal origin/main's, all 3,491 targets of the store are unchanged after the run, no `signal_b_*` or `forecast_*` target built, `plans/forecast_s110.sha256` still matches. Plan 0030's test 7 now accepts a `confirm_` key in either stage; config-deps snapshot reviewed (only the new keys, stage and `cfg_confirm_fresh`). Full suite: 14,843 passed, 0 failed, 2 skipped (`TOTALS failed=0 error=0 skipped=2 passed=14843`).

### Failed Approaches
- The first run recorded three stars that fetched ok but kept no cadence with the reason "fetch ok: no message" (no branch for them); a test was written, seen red, the text fixed, Part B rerun from the cached fetches (statistics and cutoff rows unchanged).

### Known Limitations
- Applying the gate to signal B is still a separate owner decision and pre-registration; no gate was run. A future test needs one cutoff table holding every pre-registered sector, and only Sectors 6 and 32 have usable cutoffs here.
- Among check stars the exceedance rate is higher where the cap binds (Sector 6 capped 11 of 150 against 10 of 349; Sector 32 10 of 90, interval 0.062 to 0.181, against 14 of 409), unjudged by the plan; no variable-star exclusion in Sectors 6 and 32; Sector 6 power is optimistic (the box is not smeared over the 30-minute exposure).
- Plan 0030's computed targets show as outdated in a clone of main's store both before and after (plan 0030 ran in a worktree store), so "none outdated" is shown by unchanged definitions and store entries instead.

## 2026-11-14 (forecast history; score renamed `cdf_at_obs`; Predictions artifact rebuilt) (plan 0029, GitHub #20 and #15)

### Completed
- Part 1: the score `pit` is now `cdf_at_obs` everywhere (function `forecast_cdf_at_obs()`, scores columns, settings `forecast_cdf_at_obs_lo/_hi` with the same values, dashboard schema, catalogue and chart). "PIT" now means only point in time. A scan (`old_score_name_uses()`) fails on the old name in tracked source; seen red (68 uses) before the rename. Frozen forecast files were not touched and their hash checks pass.
- Part 2: `plans/forecast_history.csv` and `plans/forecast_history_sources.csv`, written only by `forecast_history_append()` from the target `forecast_history_file`. One run group (the recomputed forward forecast, 99 rows) per run that changed the code, settings, inputs, environment or forecast; each row carries sha256 stamps and its own `row_hash`; an edited past row stops the run, and an append that rewrites earlier bytes is undone. `forecast_db` writes the tables `forecast_history` and `forecast_history_sources`, with `changed` derived. First group recorded from a clean commit (78f842b9d49d); a rerun left both files byte-identical.
- Part 3: History tab on the Predictions page (our median minus the frozen median in hours per transit, and each hypothesis's weight, against run date); helpers `dashboard/lib/history.js` with node tests; glossary term `forecast-history`.
- Part 4: pipeline run with `--offline` (57 built, 0 errored); artifact rebuilt (`artifact_problems()` clean, 49 files); browser check 118 of 118 PASS (1280 and 400 px, light and dark, every page and tab including History, no console error, no failed request); History tab opened in Chrome: 4 SVG figures, no error. Staged at `/private/tmp/claude-501/fh_stage` (not published).
- Files read in Part 4 step 4: all 48 files of the files map were opened and parsed (JSON files parsed, no file contains the old score name); `data/scores.json` has `cdf_at_obs` and no `pit`; `data/forecast_history.json` has n = 99, the CSV's 99 rows.
- Five cache-first network targets were built once from their caches before the work (all "cached", no request; `exofop_toi_file` NULL).

### Failed Approaches
- Two functions calling each other (hash and bytes) were a call cycle that `tar_make()` refused; the bytes function now calls itself only.
- Naming the inputs function like its target would have made the target depend on itself; renamed `forecast_history_collect_inputs()`.

### Known Limitations
- Test 11 (committed files are a byte prefix at the merge base with `origin/main`) is INDETERMINATE in CI: the checkout is shallow, so `origin/main` does not resolve.
- The history has one run, so the tab shows single points and no lines yet.
- Causes outside the four stamps show as `changed = none`. Not published: the Artifact publish and `--record` are the orchestrator's.

## 2026-11-14 (confirmation cutoff for one named period, plan 0030, GitHub #21)

### Completed
- `R/confirm.R`, config stage `confirm`, pipeline section 10i, tests `tests/testthat/test-confirm.R` (142 expectations; each seen red on a named planted fault, recorded in plan 0030's dated note). The statistic z is how unusual a named period's best SNR is among the same star's other windows (best box masked); the cutoff comes from half the stars and its false-alarm rate is checked on the other half, overall and per brightness class. `confirm_gate()` and `confirm_prereg_read()` are defined and tested (write-once pre-registration, refuses the survey cutoff, a bare number, a changed hash, a period or brightness outside the calibrated range); no target calls them. Nothing touches TIC 4206066 or `R/signal_b.R`.
- Run (offline, 135 s wall, 1,890 statistics on 756 Sector 98 stars: 378 derivation, 378 check): **no cutoff**. z is undefined for 70 of 378 derivation stars (18.5%; the plan counts them as exceedances), which exceeds the 5.89% per-sector budget (0.01 for 2 of 3 sectors), so the verdict is INDETERMINATE, usable FALSE. Gate false-alarm rate of record: none. Power table: empty. Camera and period-bin tables hold counts only. Evidence: `plans/confirm_{stats,cutoffs,by_camera,power}.csv`.
- Frozen evidence untouched: `plans/forecast_s110.csv` hash OK; `tar_outdated()` shows the same 82 targets as before (forecast, signal B, exofop and timing families, older than main's code), none built, none new.
- Snapshot `config-deps.md` updated for the new stage. Full suite: 14,325 passed, 0 failed, 2 skipped.

### Failed Approaches
- The plan's undefined-z floor (`confirm_mad_floor` 0.05) sits near the 20th percentile of the off windows' spread / median (quartiles 0.052, 0.064, 0.078), so it removes ordinary stars as well as the 20 with zero spread. Not changed (the plan fixed it before data); a revised floor needs an owner decision and a new pre-registered plan.

### Known Limitations
- Criterion 1 of #21 is NOT met: no usable cutoff exists for Sector 98 QLP, periods 10 to 12.5 d. Sectors 6 and 32 cutoffs need population light curves not held offline.
- The 70% PASS prediction did not hold.

## 2026-11-14 (charter amendment; issues moved to GitHub)

### Completed
- Merged PR #4 (charts.js split into per-page modules).
- Owner decisions: the single-star forecast work (local #27-#37) is a bounded side study that ends once the Sector 110 forecasts are scored (amendment on ISSUES.md #1); `.claude/CLAUDE.md` now says private GitHub repo since 2026-11-05, issues on GitHub.
- `scripts/migrate_issues_to_github.R` (parser and formatting in `R/issues_migration.R`, tested) created GitHub issues #5-#21 for the 17 open local issues (1-5, 7, 27-37); #6 (personal notes, outside the repo) stays in the archive only. A second dry run skips all 17. Map: `plans/issues_md_github_map.csv` and the table at the top of ISSUES.md, which is now a frozen archive; code comments keep citing its local numbers.
- README points to GitHub Issues. Suite: 14,063 passed, 0 failed, 5 skipped.

### Known Limitations
- The failed-creation path (exit 1) of the migration script was not exercised against GitHub.

## 2026-11-13 (project review: README, build portability, dashboard shell, two-builds cost)

### Completed
- Three read-only reviews (plan and layout; code design and reproducibility; dashboard), then fixes on `feat/cc-20261112-185623`. Suite on the merged branch: 13,908 passed, 0 failed, 5 skipped; dashboard JavaScript tests 64 of 64; `_targets.R` parses.
- README: one status paragraph, one run block with the test command CI (the automated tests on GitHub) uses, a "Where things are" list; the structure block is now tested against `git ls-files` (seen red on a planted wrong count).
- `dashboard/_quarto.yml` no longer names a script by an absolute path on one laptop: `scripts/post_render_contrast.sh` runs the external contrast checker when present and prints "contrast check SKIPPED" when absent, so the site renders on any machine. A test fails if a tracked build file contains `/Users/`.
- Dashboard: the six chart pages share one page shell (`dashboard/_page-*.qmd`, filled from front matter); the artifact build expands the includes the same way. Dark `--ink-3` raised to `#cdd3e5` (lightness 0.851, floor 0.85) with a check that fails below the floor; a check fails when the two dark colour blocks differ; chart figures are named by their titles for screen readers; one unused export removed.
- Two builds (Quarto site and single-file artifact) kept, by owner decision; `scripts/two_builds_cost.R` writes `plans/two_builds_cost.csv` from git history and the run log. First reading: artifact-only files are 22.8% of dashboard line changes over 42 commits.
- R: `stop()` replaced by `cli::cli_abort()` at seven sites; `ft_parameter_table` (no reference anywhere) removed.

### Failed Approaches
- "Dead" CSS selectors `.l-accent` and `.used-on` are in use (built by string concatenation and by `R/glossary_build.R`); kept.
- Defining each dark colour once with CSS `light-dark()` would break the text parser in `css_token_problems()`; kept both blocks and added an agreement check instead.
- One shared preamble for the scripts: the preambles differ in exit behaviour; not done.
- Shared Signal and Positive control renderers: already shared (`foldedFigure`, `eventsFigure`, `snrStrip`); nothing to do.

### Known Limitations
- `dashboard/lib/charts.js` is not split: about ten R helpers and five test files read it by name. The enabling change is to make those helpers follow its `import` lines.
- The rendered-site and browser checks (118 of 118 last time) were not re-run after the page-shell change; the artifact was compared byte-for-byte by the agent that made the change, the site only up to source-line numbers. The published artifact is not rebuilt.
- Owner decisions open: amend the charter (issue #1) for the single-star forecast work; pin fetched inputs with hashes; private-tracker references before the repo goes public.

## 2026-11-12 (session end: s110-scoring-chart merged; disk minimum and wording on disk-min-wording)

### Completed
- Merged `s110-scoring-chart` into main (8651b60, pushed): scoring-rules note on plan 0026 (2026-11-11), too-wide rule (backtest outcome INDETERMINATE, post hoc), peak chart, ISSUES #37. Branch suite before merge: 13,600 passed, 0 failed; browser check 118 of 118.
- Branch `disk-min-wording` (pushed, not merged): start minimum `disk_min_free_gib` 40 -> owner's 25 GiB (hard floor stays 15); the "too wide" reason now names both the limit and the period ("wider than the 1.58 d limit (0.5 x the 3.17 d period)"); its new test assertions failed with the old wording. Suite at be6b2ba: 13,544 passed, 0 failed, 5 skipped. A follow-up agent is adding the 25 GiB value, a fix for a hand-typed "40 GiB" in `scripts/archive/extrapolate_ccd.R`, and `scripts/audit_config_literals.R` (config values typed outside `config.R`).
- Disk: free space 17 -> 30 GiB after the owner thinned five local Time Machine snapshots. `df` does not count macOS "purgeable" space (163 GB reported by Finder), so the pipeline's check sees only real free space.

### Failed Approaches
- Planned to free space by deleting rebuildable project outputs: everything rebuildable in the project came to about 13 GB, short of the 23 GiB the old 40 GiB minimum needed, and local snapshots hold deleted blocks anyway. Lowering the minimum and thinning snapshots worked instead.

### Known Limitations
- Dashboard republish still pending: rebuild forecast tables through `scripts/run_pipeline.R` after `disk-min-wording` merges, then read the 12 changed files and publish. `plans/forecast_backtest_scores.csv` still holds the old "too wide" wording until then.
- Time Machine backup disk was not connected (`tmutil latestbackup`: "Failed to mount destination").
- roborev: 4 open above threshold (15554, 15557 high; 15620, 15633 low).

## 2026-11-10 (branch s110-signal-b: signal B search, gate, outcome "no B forecast")

### Completed
- ISSUES.md #34: plan 0026's "Signal B" section run as written. A's transits masked at every alias with weight of at least 0.001; BLS over 10-12.5 d on Sectors 6, 32 and 98; gate SNR at or above the `threshold` target's `flipped_q99` (52), period within 0.05 d of 11.13 d, in 2 of 3 sectors. Outcome: no B forecast (0 of 3; SNR about 11, 4, 9). `plans/signal_b_search.csv` and `plans/signal_b_outcome.csv` hold the values; dated note on plan 0026. `plans/forecast_s110.csv` unchanged (sha256 f49544e0...; its hash check passed in the run).
- New: `R/signal_b.R` (mask, search, gate, forecast, own freeze), `R/prereg_b.R` (B entry of the pre-registered record), config group `signal_b_*`, targets `signal_b_*`, B rows in `forecast_tables()` under the example `s110_forward_b` (the page reads `..._forward` as A's, so B is in the export but not drawn). Tests: `tests/testthat/test-signal-b.R`.
- Their B times are INDETERMINATE: the record's ZIP is not kept, so no request-free read was possible.
- Local store: the worktree's `_targets/` (970 MB) and `data/` (6 GB) are APFS clones of main's (copy on write, no extra disk); both gitignored.

## 2026-11-08 (branch text-size: bigger default text, A+ that visibly works)

### Completed
- Default text size 25 px -> 40 px (five 1.1 steps, `--fs-base` in `dashboard/css/dashboard.css`, still the one home; the glossary pages inline that sheet). `dashboard/lib/textsize.js`: each click is x1.1 (rounded, at least 1 px); range is derived from the default (5 steps down = 25 px, 4 up = 59 px), no literal limits; `DEFAULT_VERSION` 3. Cause of "A+ does nothing", measured in headless Chrome: a 1 px step (4% at 25 px) was barely visible, and a viewer who had reached the 32 px maximum had A+ disabled, so it did nothing. Large sizes at 400 px: wrapping rules for toggles, chips, long words and example check lines. Browser check now asserts A+/A- change the computed body text, every click, both ends (red when STEPS_UP set to 0, green after).

## 2026-11-08 (main: offline pipeline run after the merges)

### Completed
- Run `20261108T201334Z-23ea48de95c1` (`scripts/run_pipeline.R --offline`, main `23ea48d`): 58 built, 0 errored, no network target.
- Issue 0005: the 1b files have the same sha256 as before the run; the new `plans/quality_flag_*_1c.csv` give `nonfinite_q0` `rows_flagged_minus_quality_bits` 0 at 1,000 stars (was 5,481,797). Awaiting owner close.
- roborev 15458: plan 0011's run-log table now holds only the control run's rows, and plans 0011 and 0013 agree on the control's signals (rank 3 at 5.304 d, SNR 6.96). The control stays RECOVERED; its reported numbers moved slightly with the current code (period 3.1822 d, depth 389 ppm, radius 1.40 Earth radii, CONSISTENT).
- Plan 0025's CSVs, now from the pipeline: values differ from the read-only computation only in the 10th digit or beyond; no outcome changed.

### Failed Approaches
- The "missing totals line" in earlier suite logs was never testthat's: some of the orchestrator's own commands appended a `cat()` of the totals and some did not. Branch `test-runner` adds `scripts/run_tests.R`, which always prints `TOTALS`.

## 2026-11-08 (branch test-runner: one test runner with a TOTALS line, read guard for pre-fix quality_cadences)

### Completed
- `scripts/run_tests.R` is the single home of the suite command (NOT_CRAN, summary reporter, dashboard-timing exclusion; `--all`, `--dir`, optional filter regex). Last line `TOTALS failed= error= skipped= passed=`; exit 0 / 1 (failure or error) / 3 (no results or nothing passed) / 2 (usage). The old `FAILED 0 ERR 0 SKIP n PASS n` line was never printed by testthat or the project: it came from an ad hoc `cat()` in whatever wrapper the caller used. `.github/workflows/tests.yml` runs `scripts/run_tests.R --all`. Tests: `test-run-tests.R`.
- `check_quality_cadences_format()` (R/tables.R), called where `rec_quality_flag_tables()` reads `quality_cadences.parquet`: stops with `cli_abort` on a logical `finite` above 8e6 rows (the corrupted pre-fix format, issues/0005; rebuild with the pipeline). Old files are not touched.

## 2026-11-08 (branch finite-at-write: roborev 15458, plan 0011 run-log stage and control CSVs as targets)

### Completed
- Plan 0011's run-log table used `CONFIG$stage` (`1c-int`, the main run) and so showed the wrong rows. New setting `control_log_stage = "1c-control"` (config.R, in the `plan_run_log` stage list) is what `plan_0011` passes; `record_control.R` records its run-log rows and archive under it too. New test in `test-plan-render.R` (a run log holding both stages renders only the `control:*` rows); made red once on purpose by passing `CONFIG$stage` (3 failures), then green. `stage` moved to `CONFIG_NOT_IN_TARGETS` (no target reads it now).
- `plans/control_result.csv`, `control_signals.csv`, `control_events.csv` are now the targets `out_control_result`, `out_control_signals`, `out_control_events` (from `control_tables`; same names, columns, `NA` coding), so plans 0011 and 0013 agree. `control_isolation.csv` stays in `scripts/record_control.R`: it compares `data/` with an archived run directory given at record time, not a deterministic pipeline input. Note appended to plan 0011.

## 2026-11-08 (branch timing-sector6: plan 0025, a sector epoch, a settled cycle count, a scored negative control)

### Completed
- Plan `plans/0025-sector-epoch.md`, pre-registered alone in commit d1eb035 before any code: diagnosis of plan 0024's gap (Sector 6: 2 of 6 windows uncovered, 3 of 4 covered under the single-transit bar; the negative control never reached scoring), three new rules, six predictions.
- Stage (`R/transit_timing.R`, targets `timing_epoch_result`, `timing_epoch_negative_status`, `out_timing_epoch_result_*`, `plan_0025`): a stacked sector epoch for a sector with too few timed transits, a settled cycle count (scaled by chi2_red), and a placebo hold-out for each negative variant that is always scored, with a check that stops the pipeline if it is not. Settings `epoch_*` (stages `timing_epoch`, `timing_epoch_prediction`); outputs `plans/transit_epoch_*.csv` (none of plan 0024's files is written).
- Result for TIC 4206066 (read-only on main's inputs; final at the next pipeline run): predictions 1, 3, 4, 5 held; 2 (no negative stack passes its gate) and 6 (at least one real hold-out PASSes) did not; all three real hold-outs and all six placebo hold-outs INDETERMINATE; the 2020 to 2026 cycle count stays unsettled. A diagnostic added after the first computation (not a rule): the real Sector 6 flux clears the stack gate at most random phases with no box injected, so its stacked epoch is not distinguishable from its own structure.
- Tests: new cases in `test-transit-timing.R` and `test-plan-render.R`; each made red once on purpose (negative check forced to PASS, settled rule without scaling, stack gate removed, the masked `span_d`), then green. `config-deps` snapshot accepted for the new keys only.

### Failed Approaches
- The first computation had an empty alias spacing: a `tibble()` column named `fit_sectors` masked the function argument of the same name inside the same call. Found from the warnings of the run.

## 2026-11-08 (branch qflag-stage: issue 0005, the quality-flag target no longer overwrites the 1b evidence)

### Completed
- The target writes `plans/quality_flag_{findings,by_camera}_<stage>.csv`; the stage is `quality_flag_stage` in `config.R` (now `1c`). The two 1b files are untouched. `FROZEN_EVIDENCE` (config.R) lists them; `test-frozen-evidence.R` fails if a `rec_path()` target writes to one (made red once on purpose, then green).
- Diagnosis of the `nonfinite_q0` check (5,481,797 at 1,000 stars) appended to `issues/0005`: the stored `finite` column of the 24-million-row `quality_cadences.parquet` is corrupted by the nanoparquet 0.4.3 round trip (fine at 1e6 rows). Not fixed; the owner decides (the note lists options).
- Fix for it: `quality_cadences$finite` is a 0/1 integer (`fetch.R`, `other_years.R`; `evidence_records.R` reads it back with `as.logical()`), and `write_parquet_file()` now reads every logical column back and stops (deleting the file) on any mismatch (`check_logical_round_trip()`, `R/tables.R`). New `test-parquet-logical.R` (16e6-row round trips, about 2 s). Old `data/runs/*/quality_cadences.parquet` files keep a corrupted `finite` column; rerun the pipeline to regenerate the 1c quality-flag numbers.
- Correction: the 0/1 conversion moved out of `fetch_reduce_star()` and `fetch_reduce_sector()` (their changed hashes made the 1000-star `fetched` target and about 129 dependants outdated, and a refetch is not allowed). Those two files are back to their earlier content; `quality_cadences_for_file()` (`R/tables.R`) converts `finite` only at the write of `quality_cadences.parquet`. With the main store read-only, `tar_outdated()` lists no fetch or search target.

### Known Limitations
- The `_1c.csv` evidence files are not written until the pipeline is run again, and the findings tables should not be trusted before the `finite` column is fixed.

## 2026-11-08 (branch timing-render: plan 0024 renderer into the pipeline)

### Completed
- `scripts/render_plan_0024.R` is the target `plan_0024` (`plan_0024_text()` in `R/plan_render.R`); rendering the committed CSVs gives the plan byte for byte, and plan 0024 is in the "no byte outside markers changes" test.
- The prediction thresholds have one home in `config.R` (`timing_pred_*`, stage `timing_prediction`, so editing one does not outdate the timing targets); a test checks each appears in the plan's section "Predictions".
- `scripts/run_transit_timing.R` moved to `scripts/archive/` (the pipeline writes the CSVs). The two "Known Limitations" about these scripts in the entry below are resolved by this branch.

## 2026-11-08 (six merges: evidence scripts into targets, archive, offline runs, transit timing)

### Completed
- Merged on the owner's "merge": `fix/roborev-high-findings-20261104` and `fix/roborev-14850-evidence-tables` (both rebased first; issues 0001-0003 now await the owner's close), `targets-evidence`, `upkeep-20261108`, `targets-evidence-2`, `transit-timing`.
- Into the pipelines: `posthoc_flipped_tail_tracks`, `record_claims_check`, `record_followup`, `record_variable_flag`, `record_eb_vetting`, `flag_findings`, `record_min_events`, and the renderers of plans 0011, 0013, 0015, 0016, 0022, 0023 (they rewrite only the text between BEGIN/END markers; a test fails on any other byte). Their typed constants moved to `config.R`.
- 32 retired scripts moved to `scripts/archive/` with a README (plan served, reason); nothing live runs them.
- `scripts/run_pipeline.R --names=a,b --offline`: subset runs; `--offline` refuses a run that would reach a target in `PIPELINE_NETWORK_TARGETS` (config.R).
- roborev 15391 fixed (allow-list row kept when index.html is missing; braces in JS strings and comments ignored).
- Plan 0024 (#26 B + C), pre-registered before any time was measured: per-transit times, linear ephemeris, hold-out. Verdict INDETERMINATE: Sector 6 gave 1 timed transit. Sector 32 + 98 period about 3.177 d, uncertain at the alias spacing (about 0.005 d) because the cycle count is not settled. Plan figures are now shown to the precision their uncertainty supports.
- Issues regrouped in `ISSUES.md` (2026-11-08 groups).

### Failed Approaches
- An agent rewrote script names inside pre-registered plan text (plan 0015 status line) and an earlier note (plan 0023, with a wrong target name). Reverted; dated notes appended instead. Dispatches now state the plan-file rule explicitly.
- A byte-for-byte test of a floating-point CSV passed on macOS and failed on Linux CI (15th significant digit). Now compared to 1e-10, header exact.
- Running two full suites at once made `test-hf-verify.R:362` fail once (4 ranged reads, 2 expected); it passed alone. Run suites one at a time.

### Accuracy / Metrics
- Main suite after all merges: FAILED 0, SKIP 0, PASS 12201 (`NOT_CRAN=true`). Of these, 6,272 are per-line checks in `test-archive.R`.

### Known Limitations
- Committed CSVs older than the data (eb_vetting_checks, variable_flag, quality_flag, min_events) and four plan tables (0011, 0013, 0015, 0023) change at the next pipeline run. Offline refresh: `run_pipeline.R --offline --names=...` (command in the upkeep report); the other-years and claims targets need 2 MAST downloads and a request plan.
- The 0024 stage's outputs come from `scripts/run_transit_timing.R` (same functions, stored inputs) until a pipeline run; `scripts/render_plan_0024.R` is still a script and re-types the plan's prediction thresholds (MANUAL).
- The 0024 negative control reached no scoring step, so it could not have failed.

## 2026-11-07 (evening: nine roborev reviews fixed and closed; skips explained; scripts inventory)

### Completed
- Merged `rr-flipped` (3bdb1f3; roborev 15316–15319, 15343, 15317) and `rr-eb-dash` (2eb8d94; roborev 15315, 15321, 15322, 15341) on the owner's "merge"; main pushed at 2eb8d94.
  - Flipped tail: the A4 probe refuses to rerun over a completed run; P3 liveness compares with P2 (on the saved bodies P3 did show the filter's effect, so ACCEPTED-NO-EFFECT stands); fetch-record flags stored as TRUE/FALSE (record regenerated offline, 2 lines); the conclusion target now depends on `in_thr_ccd`; note cut and bad-filter test restored.
  - EB vetting and dashboard: reasons name every condition; `INSPECT` is built in `config.R` (no CONFIG read in R/); the 400 px browser check applies the largest size; a missing label allow list is a problem row; label windows bounded by braces; ordinal percentile suffix.
  - Plan-text findings on already-run pre-registrations became dated post-hoc notes in plans/0022 and plans/0023; no pre-registered text edited.
- Closed the nine reviews with the merge SHA. Removed the merged worktrees `rr-flipped`, `rr-eb-dash` and two empty agent worktrees.
- Inventory of `scripts/` (88 files): 18 to move into targets (2 partial), 32 retire candidates, 36 keep outside, 2 wrappers. Moving waits on the owner's "go".

### Failed Approaches
- The 107 skips in the earlier full run were all `skip_on_cran()`: `testthat::test_dir()` does not set `NOT_CRAN=true` the way `devtools::test()` does. Always run the suite with `NOT_CRAN=true`.

### Accuracy / Metrics
- Full suite on main after both merges, with the dashboard folder rebuilt and `NOT_CRAN=true`: FAILED 0 ERR 0 SKIP 0 PASS 5402 (dashboard-timing excluded). Before the merges: PASS 5357, SKIP 0.

### Known Limitations
- `plans/eb_vetting_checks.csv` keeps the old reason text until the pipeline and `scripts/record_eb_vetting.R` are rerun.
- roborev 15391 (low, verdict Pass): allow-list row lost when index.html is also missing; brace matching can be fooled by braces in JS strings or comments.
- `fix/roborev-14850-evidence-tables` and `fix/roborev-high-findings-20261104` (issues/0001–0003) are still unmerged and now conflict with main; both bugs remain on main.
- `scripts/run_pipeline.R` header lists only 4 of 8 projects.

## 2026-11-07 (afternoon: merges of `flipped-close` and `dashboard-type`)

### Completed
- Merged `flipped-close` (#24 close-out: every parameter in `CONFIG_FLIPPED_TAIL`, `_targets_flipped_tail.R`, the four amendment scripts replaced by targets) and `dashboard-type` (one larger type scale, glossary popups on every label, signal sentence derived from the data) into main at 8ae33d6, on the owner's "merge". The GitHub Actions `tests` run 42375411248 on 8ae33d6 passed.
- Resolved one merge conflict in the append-only `plans/run_log.csv` by keeping both sides' rows; the file reads back as 1030 rows with no conflict markers.

### Failed Approaches
- The first full suite on merged main failed one test (`test-dashboard-artifact.R:213`, 101 problems). Cause: the main checkout's gitignored `dashboard/_artifact/` build dated from 5 Nov, before the type-scale change, and the check now applies the new font floor. On the branch the test had skipped because no build existed. Fix: rebuild with `scripts/build_dashboard_artifact.R`; that test file then gave FAILED 0, PASS 75.

### Accuracy / Metrics
- Full suite on merged main before the rebuild: FAILED 1 ERR 0 SKIP 107 PASS 5228 (dashboard-timing excluded). After the rebuild, only `test-dashboard-artifact.R` was rerun.

### Known Limitations
- The full suite was not rerun after the rebuild, and the 107 skips (5 on the branch) have not been explained.
- Nine roborev reviews remain open above the medium threshold (15315 to 15322, 15341, 15343; 15317 is high), all on this session's now-merged branches; 0 crashes, 0 quota.
- On the owner's "delete", the merged worktrees `eb-vetting`, `flipped-a3`, `flipped-a4`, `flipped-close` and `dashboard-type` and their local branches were removed (`git branch -d` confirmed each fully merged). Before removal, the fetched SkyBoT responses under `data/ephemeris/a4`, `a4_dry`, `a4_probe` and `a4_probe_dry` were copied into main's gitignored `data/` (no overwrite; every file then compared equal). Not kept: targets stores, `eb_*` parquet, built dashboard folders (all rebuildable), agent scratch logs, and each worktree's own `run_log.parquet` / `metrics.duckdb`.

## 2026-11-07 (session end, covering 2026-11-06 and 2026-11-07)

### Completed
- #25: httpfs is pinned in the Nix shell by checksum (`default.R` is its one
  home, and it generates `nix/duckdb-extensions.nix`). No test downloads it.
  Linux CI is green: run 42232924059. Merged `7f2bdd1`, and #25 was closed by
  the owner.
- #24, Amendment 3 (merged `32404e9`): H8a fainter asteroids, H8b shared
  brightening and H8c single-cadence or edge artefacts were all REFUTED.
  Share explained stays 51/99, so no mask.
- #24, Amendment 4 (merged `8955ed3`): poorly determined orbits, with SkyBoT
  `-filter=300`, are INDETERMINATE (service). 100 of 100 requests were used,
  and only 37 of 79 windows got usable answers.
- #26 opened: gaps against the published vetting of TIC 4206066, with their
  tests grouped A to K against ours. Row D was corrected the same day, because
  the eclipsing-binary checks already existed in `R/inspect.R`.
- #26 item 2 (merged `7e83d50`, plan 0023): the eclipsing-binary checks are now
  a targets stage (`eb_*`), with 23 thresholds in `config.R`.
  - The control passes all 13 checks.
  - Of the 9 sample stars above the cutoff: 5 FLAG, 2 INDETERMINATE, 2 PASS.
  - The plan 0014 flags were reproduced: 84 of 84 values.
- Sector 110 reminder added to #26: check MAST from early December.

### Not yet merged (branches waiting on the owner's "merge")
- `dashboard-type`: one type scale with a 25 px base and nothing under 16 px
  on any page or the glossary. Every label has a glossary popup, and a test
  fails when one is missing. Signal cards say in words what the signal is,
  and the rank shows as "N of M". Published as artifact version 3
  (`1794050022-452c`) and recorded on the branch.
- `flipped-close`: the Amendment 4 probe found the 300 filter is accepted but
  has no effect (5 requests, bodies saved). The #24 conclusion is rendered
  from CSVs. Every #24 parameter is in `config.R` (`CONFIG_FLIPPED_TAIL`).
  `_targets_flipped_tail.R` reproduces the A2 to A4 CSVs byte for byte. A
  single-source test was added. Main is merged into it without conflicts.
  Full suite on the merged branch: 0 failed, 0 errors, 5 skipped (need
  `tar_make()`), 5235 passed; `dashboard-timing` was excluded because it
  needs Chrome.

### Failed Approaches
- A looser SkyBoT position-error filter cannot show poorly determined
  asteroids: the service accepts `-filter=300` but returns no object with an
  error above 120 arcsec. Do not spend more requests on it.
- My resume message to the Amendment 4 agent wrongly said nothing had been
  committed. Its pre-registration was already in `a0f8885`, and the agent
  noticed. Check `git log` before briefing a resumed agent.
- The first version of #26 said we had no odd/even or secondary-eclipse checks;
  they were in `R/inspect.R`. Grep the code before claiming a gap.

### Accuracy / Metrics
- Full suite: 5073 (after A4), 5198 (after eb-vetting) passing, 0 failing,
  as reported by the agents. My own reruns of the targeted files had no failures.

### Known Limitations
- #24 stays open: 48 of the 99 answered top windows are unexplained.
- roborev: 9 open reviews above threshold, all on this session's branches. The
  high (15317) and medium findings on `flipped-close` are fixed at its tip.
  Low ones are left: `sb_parse_response` no longer truncates notes, and a deleted test
  for `sb_request_url` filter validation.
- The merged worktree `eb-vetting` holds 1.4 GB of copied store and data; it
  waits on the owner's OK to delete.
- Proposed, not started: move the remaining evidence scripts into targets
  (inventory first), after `flipped-close` merges.

## 2026-11-05 (session end)

### Completed
- Dashboard published as one artifact. Version 2 is at
  https://claude.ai/artifact/JuvD1D6XtviczaW8a5ScVQ: light-curve chunks are
  base64 JSON, plus a staging script with a last-publish record.
- #9 closed: `n_tests` DROPPED, and the 2018 false-alarm result was recorded
  correctly.
- #24 Amendment 2 run and recorded: INDETERMINATE, no fix built.
- LICENSE, VERSION 0.1.0, README.qmd and a tests workflow merged.
- Author emails rewritten to noreply, with a backup bundle. Pushed to a
  private GitHub repo.
- Raised in llm: #1654, #1657, #1660.

### Failed Approaches
- Publishing `.bin` light-curve chunks: the artifact host serves no `.bin`
  under any contentType. Workaround: base64 JSON chunks.
- Briefing an agent to compute the 2018 false-alarm rate: it already existed
  as `null_fap`, and a search for `false_alarm` missed it. Before any dispatch,
  search for the concept under several names.
- `node --test <directory>` does not run the files in a directory; pass the
  `*.test.mjs` files.
- `testthat::test_file(load_package = "source")` fails here: the repo is not a
  package. Use `test_dir()`.

### Accuracy / Metrics
- Full R suite on main: 4,940 pass, 0 failures, 0 skips (`NOT_CRAN=true`).
  JS tests 48 of 48. `tar_outdated()` 0.
- Publish audit: 298 private-term findings (own name and branch names only),
  0 of every other kind.

### Known Limitations
- The publish gate cannot pass until llm#1660 is fixed.
- CI on Linux was unproven at session end (first runs in progress).
- The dashboard artifact snapshot predates #9's DROPPED label; the Hugging
  Face controls table also needs a re-upload, with the owner's go-ahead.
- 10 roborev reviews above threshold are open in this repo.

## 2026-11-05 (evening: #24 Amendment 2; preparing to go public)

- Merged `asteroid-mask` (#24). Amendment 2 used a brightness limit derived from
  physics and a confirmatory test on unseen windows: top 51 of 99, controls 3
  of 188, shifted 0 of 99. The top bar of 0.60 was not met, so the verdict is
  INDETERMINATE and no fix was built.
- Merged `public-prep`: MIT `LICENSE`, `VERSION` 0.1.0 (its only home; the
  dashboard snapshot reads it), `README.qmd` rendered to `README.md` with Nix
  setup and a generated project structure, and `.github/workflows/tests.yml`
  (R and JS tests in the Nix shell, actions pinned to commits that were
  checked on GitHub).
- On main after both merges: the full R suite passes (4,940, no failures, no
  skips), and `tar_outdated()` is 0.
- Closed #9 on the owner's instruction.
- Full-history publish audit (llm `repo_publish_audit.sh`): 298 findings, all
  private-term matches of the project's own name and two of its branch names.
  No personal data, credential, document or large file was found in any
  commit. Raised as [llm#1660](https://github.com/JohnGavin/llm/issues/1660).
- History rewrite on the owner's instruction: every author and committer email
  is now the GitHub noreply address (`git filter-repo --mailmap`). 460 email
  fields were rewritten and no file content changed: each branch's tree hash is
  identical before and after.
- Backup of all refs before the rewrite:
  `~/docs_gh/backups/astrostatistics-pre-email-rewrite-20261105.bundle`
  (verified complete). The noreply address is set as `user.email` for this
  repo.
- Pushed `main` to a new private GitHub repo,
  https://github.com/JohnGavin/astrostatistics. The pre-push privacy scan
  covered 227 of 227 commits with 0 findings. Two unreviewed
  `fix/roborev-*` branches stay local.

## 2026-11-05 (merges: `control-2018-fap`, `artifact-text-chunks`; ISSUES.md #9)

- Merged `control-2018-fap` (#9). The `n_tests` claim is DROPPED with the reason
  "no machine-readable source; not transcribed from the article", shown in
  `plans/claims_check.csv` and on the dashboard's Positive control page. Before
  that, ExoFOP (HTTP 200, "No TOIs") and Zenodo 23175179 and 22999133 were
  searched again, read-only; neither has the value as data.
- Correction: the 2018 noise-only false-alarm rate was already run on
  2026-11-03 (`R/null_fap.R`, INDETERMINATE). ISSUES.md had said it was not.
- Merged `artifact-text-chunks`: light-curve chunks are base64 JSON (the host
  serves no `.bin`), plus the staging script below. The dashboard was published
  from this build as version 2 of https://claude.ai/artifact/JuvD1D6XtviczaW8a5ScVQ,
  and the star page draws its light curve in the browser.
- On main after both merges:
  - `scripts/run_pipeline.R` built 12 targets with 0 errors, and
    `tar_outdated()` is 0.
  - The claims tests and the dashboard and artifact tests have no failures
    (509 pass), and the JS tests pass 48 of 48.
- The 2026-11-04 entry's "in progress" line is out of date:
  `dashboard-artifact` was merged that evening.
- Raised in llm: [#1654](https://github.com/JohnGavin/llm/issues/1654) (the stop
  hook does not count browser checks or `git log`) and
  [#1657](https://github.com/JohnGavin/llm/issues/1657) (a shared script to
  stage Artifact publishes, with this project's as the reference).

## 2026-11-05 (artifact staging script)

- `scripts/stage_artifact_publish.R --dest DIR [--build]` checks the built
  artifact folder (the existing checks plus chunk keys, base64, decoded length
  against `bytes` and `lc_index.json`, the host's size and file-count limits),
  lists CHANGED/NEW, UNCHANGED and REMOVED files against the last publish,
  copies the folder outside the repo and writes `files_map.json` (null for
  removed paths). `--record VERSION_ID` appends the current hashes to
  `plans/artifact_published.csv`; version `1793834120-90f4` is recorded. Exit
  codes 0 ready, 1 check failed, 2 usage, 3 could not decide. Code in
  `R/artifact_publish.R`, tests in `tests/testthat/test-artifact-publish.R`.

## 2026-11-04 (evening: one light-curve reader; ISSUES.md #9)

- Merged `single-reader`: `read_qlp_fits()` reads `DET_FLUX` or `KSPSAP_FLUX`
  and records which column it used; `read_qlp_fits_any()` is removed.
- Main rebuilt through `scripts/run_pipeline.R` (3030 targets built, 0 errored,
  724 s); `tar_outdated()` is 0; full test suite has no failures.
- Results did not move: the positive control is RECOVERED at rank 2, the
  flipped 99th percentile is 52.04, injection recovery is 39/84/91 of 100 by
  depth with 10 at an alias. Run log and metrics committed.
- #9 stays open only for the 2018 false-alarm rate and `n_tests`.
- Merged `flipped-tail` (#24, plan 0022): known asteroids match 83 of the 100
  highest flipped events and none when shifted by 2 days, but controls match
  at 0.1508 against a 0.15 limit, so H7 is INDETERMINATE by the rule; no fix
  built. On main after the merge: tests have no failures, `tar_outdated()` 0.
- In progress, not merged: `dashboard-artifact` (whole dashboard as one
  shareable page).

## 2026-11-04 (afternoon: the whole CCD searched)

- Merged `ccd-search` (plan 0021 PASS): the unchanged search and flipped
  search on all 35,039 usable stars of camera 1 CCD 3, read from the hosted
  shards, 1.01 h on 8 workers, median 0.84 s per star. Results hosted at
  `ccd/s0098-cam1-ccd3-full-search/`. New targets project `ccd_search`.
- Measured: search plus flipped search on main is about 1.9 s per star, so a
  compiled kernel (#4) is not needed for one sector (#3).
- Opened #24: at CCD scale the flipped tail is heavy (`flipped_q99` 95.4, max
  9,770; main 52.0, 112.7), the top flipped stars share periods near 9.3 d and
  the longest trial duration, and only 248 real stars (0.71%) clear the cutoff.
- Worktree `ccd-search` removed; its store, staging and metrics moved to main
  (`_targets_ccd_search/`, `data/ccd_search/`, `data/metrics_ccd_search.duckdb`).
- Issues regrouped: #24, then #9, then the sector run (#7, #3, #4).

## 2026-11-04 (full CCD shard-streamed; two-pass grid on main)

- Merged `shard-stream` (#7, plan 0020 ACCEPTED: 63,412 stars of camera 1
  CCD 3 in 254 shards, 4.31 h, worker memory max 1.25 GB, disk growth 0.32 GiB,
  5.40 GB hosted under `ccd/s0098-cam1-ccd3-full/`) and `two-pass-grid` (#3:
  `bls_period_grid = "twopass"` is the default; injection reports gain
  `recovered_alias`).
- The shard README heading in `R/shard_stream.R` is now "Data origin and
  citation": a word of the old heading matches a private-term entry (false
  positive; the same old heading in `R/hf_stage.R` predates the scan).
- Failed approach: `twopass_periods()` calling back into `search_periods()`.
  It runs, but targets sees a cycle and `tar_make()` refuses to start. Fixed
  with two grid helpers (`52d321d`) and a test (`function_call_cycles()`).
- Main rebuilt (2,354 built, 0 errored, 320 s), glossary rebuilt, hosted root
  tables re-uploaded (Hub commit `1960c41`, `verify_hf.R` PASS). Worktrees
  `shard-stream`, `two-pass-grid` and two agent worktrees removed; the full
  run's store and state moved to main (`_targets_ccd_full/`, `data/ccd_full/`,
  `data/metrics_ccd_full.duckdb`).

## 2026-11-03 (evening: metrics, disk guard, one-CCD slice, follow-ups)

- Merged `followups` (#3 grid-loss diagnosis, #9 Sector 6 noise-only test),
  `pipeline-metrics` (per-target and per-run metrics in `data/metrics.duckdb`,
  `plans/pipeline_metrics.csv`; disk guard in `scripts/run_pipeline.R`) and
  `ccd-slice` (#7: 5,000 stars of camera 1 CCD 3, hosted under
  `ccd/s0098-cam1-ccd3-5k/`). `default.R`/`default.nix` gain `autometric`,
  `callr`, `DBI`.
- Main rebuilt through the wrapper: 302 built, `tar_outdated()` empty.
- Owner decision: an injection found at 2x or 0.5x its period is reported as
  `recovered_alias` and not counted as recovered.
- Machine-wide disk mitigation proposed in JohnGavin/llm#1616.
- Failed approach (ccd-slice): one in-memory `stacked` table for all stars
  (5.1 GB at 5,000 stars) cannot scale to a CCD; replaced by shards.

## 2026-11-03 (regrouped issues; three branches ready, none merged)

- ISSUES: opened #22 (typed solar/Earth radius ratio) and #23 (read-speed
  evidence overwritten); regrouped the open issues (group 1: #22, #23, #21, #9;
  group 2: #3, #4).
- `glossary-share` (#21): main merged in; the glossary entry that named plan
  0015 by its file path is reworded, which is what the private-data scan
  flagged (the old wording still fails the scan, the regenerated pages pass).
  2 test failures are from that worktree's out-of-date targets store (old
  Jupiter-radius values); the files they check are identical to main.
- `typed-constants`: #22 (`SOLAR_TO_EARTH_RADII` from cited `R_SUN_M /
  R_EARTH_M`, value unchanged), #23 (`append_read_speed()`), #9 Sector 6 fold
  (outcome H3: a 2020-sized dip is present but outranked).
- `period-grid` (#3): Ofir grid about 16 times faster, but 206 against 215 of
  300 injections recovered; not adopted by the pre-written rule.
- Failed approach: two shorter rewordings of that glossary entry each failed a
  check (one the builder's typed-number check, one the private-data scan);
  the entry now refers to "the plan for it (in the plans folder)".

## 2026-11-02 (shareable glossary page is a build output; ISSUES.md #21)

Branch `glossary-share`. Not merged.

- `scripts/build_glossary.R` now also writes `glossary/glossary_share.html`: the
  standalone page from the same renderer (`glossary_standalone_text(share = TRUE)`)
  without the document wrapper tags, the `details.html` footer link or the
  `<link rel=icon>`, plus a side gutter (`max(16px, env(safe-area-inset-*))`) on
  `.wrap` and `.topnav-inner` in both pages. The page name is `title:` in
  `glossary/terms.yml` (one home): window title, header brand and share title.
  `--check` covers the share page (stale or missing), a wrapper tag or dashboard-only
  link in it, and a typed copy of the name in any source.
- Chart captions in `dashboard/lib/charts.js` link glossary terms through
  `gl(id, text)` (new in `lib/dash.js`; same popup mechanism as the page text).
  `check_dashboard()` now fails the dashboard build on a glossary link (prose
  `glossary.html#term-<id>` or `gl("<id>")`) to an id not in `glossary.json`.
- `scripts/check_glossary_links.R` (`R/glossary_links.R`): requests each of the
  71 reference addresses (HEAD, then a ranged GET), classes each reachable, broken
  or could not tell with the reason, writes `plans/glossary_links_<date>.csv`;
  exit 0 / 1 (any broken) / 3 (none broken, some could not tell). First run
  2026-11-02: 65 reachable, 0 broken, 6 could not tell (SIMBAD, VizieR and the CDS
  home page time out; three tess.mit.edu addresses fail certificate verification
  under the Nix curl while the system curl gets HTTP 200). No link was replaced.
- `tests/testthat/test-glossary-share.R`; `test-dashboard-checks.R` copies
  `glossary.json` into its scratch dashboard.

## 2026-11-03 (session end)

### Completed
- Merged `glossary` (#19), then `sources` (#20, #9) and `read-speed` (#14);
  #19, #20 and #14 closed, #9 open on the 2018 result and `n_tests`.
- ISSUES opened #20 and #21 and grouped the open issues by similarity, in
  priority order.
- Retired worktree folders `_retired_merge3` and `_retired_search` deleted (by
  the owner); merged worktrees and branches removed.

### Failed Approaches
- Merging `glossary-share` (#21): the pre-commit private-data scan now flags
  the file name of plan 0015 in the generated
  `glossary/glossary_share.html`. The same file passed the scan when the branch
  was committed, so the term list changed in between. Merge aborted, not
  bypassed. Waiting on the owner: adjust the term entry, or reword the page.
- `scripts/measure_read_speed.R` overwrites its `plans/hf_read_*.csv` files, so
  a second-star run replaced the first star's evidence; restored from git and
  only the run-log rows kept.

### Accuracy / Metrics
- On main: 3,168 R tests pass, 0 skips; `tar_outdated()` 0; dashboard 8 pages,
  0 contrast violations; glossary outputs up to date.
- One-star read 3.0 s -> 0.40 s (index cached) / 0.77 s (index read) on a
  second star.

### Known Limitations
- `glossary-share` not merged; the shared glossary page
  (https://claude.ai/artifact/JuvD1D6XtviczaW8a5ScVQ) still shows the old
  numbers and name until it is.
- `SOLAR_TO_EARTH_RADII` in `R/control.R` is a typed constant (same class as
  #20; no issue yet).
- Sector 6 not folded at 3.18 d; `read_qlp_fits()` not yet switched to
  `read_qlp_fits_any()`.
- `measure_read_speed.R` should append rather than overwrite its evidence files.
- Five roborev reviews in this repo are open above the autoclose threshold.

## 2026-11-02 (sources for typed values; ISSUES.md #20 and #9)

Branch `sources`. Run-log stage `sources` (and `2-search`, run `sources-a`).

- #20: `R_JUP_M` (IAU 2015 nominal equatorial Jupiter radius) beside `R_SUN_M`
  in `R/followup.R`; `RJUP_IN_RSUN` is derived from the two, no longer typed in
  `R/inspect.R`. Test `tests/testthat/test-constants.R`: equals astropy's
  `R_jup / R_sun` to 1e-6, and no hand-written source types the ratio. Rebuilt:
  `followup` (largest planet-sized star 1.272 -> 1.302 solar radii, Teff bound
  12220 -> 12082 K), `glossary_examples`, the glossary pages, plans 0014 and
  0016 tables, `plans/inspect_six_checks.csv`; no E4 flag or verdict changed.
  Glossary: new term `equatorial-radius`; the constants note no longer
  describes a discrepancy.
- #9: `fetch_prereg_radius()` (`R/prereg.R`) reads the article's radius from the
  Zenodo supporting-data record (size checked first, md5 checked, one JSON
  member read as data): 1.3854 +/- 0.0801 against the claimed 1.4, AGREES.
  `claims_check` gains the radius and the other-years rows.
- #9: `R/other_years.R`, targets `other_sectors`, `other_plan`, `other_fetched`,
  `other_searched`, `other_years_tbl` (and the post hoc `*_scaled` ones): a MAST
  query finds the QLP sectors of the claimed years (6 and 32), the pipeline's
  own fetch and search run on them, `control_verdict()` judges them. Older QLP
  files name the flux `KSPSAP_FLUX`: `read_qlp_fits_any()`, with
  `read_qlp_fits()` left as it was. Sector 32 RECOVERED; Sector 6 not searched
  by the rule (`seg_min_points` counts cadences), NOT RECOVERED in the post hoc
  variant. Plan 0011's amendment has the rule and prediction (committed first).
  `scripts/record_other_years.R`, `plans/control_other_years.csv`,
  `plans/other_years_sectors.csv`.

## 2026-11-03 (merges of `sources` and `read-speed`)

Both merged to main and rebuilt there: `tar_make()` (27 targets rerun),
3,168 R tests pass with 0 skips, `tar_outdated()` 0, `build_glossary.R
--check` up to date, dashboard 8 pages with 0 contrast violations. The
`config-deps` snapshot gains `read_one_star_target_s` and `read_speed_reps`.
#14 and #20 closed; #9 stays open (2018 result, `n_tests`). `glossary-share`
is not merged: the private-data scanner now flags a plan file name in the
generated share page (its term list changed after the branch was committed).

## 2026-11-02 (one-star read from Hugging Face in R: 3.0 s to 0.4 to 0.8 s; ISSUES.md #14, #7 note)

Branch `read-speed`. Run-log stages `1c-hf-verify` (run `read-speed-premise`) and
`1c-hf-read` (run `read-speed-1`). Plan: `plans/0017-read-speed.md`. Nothing uploaded.

- Premise re-measured with the existing `verify_hf.R`: one star 3.1 s (full) and 3.1 s (10-min).
- `scripts/measure_read_speed.R` (committed, tested helpers in `R/read_speed.R`): 7 rounds,
  every variant once per round in seeded random order, baseline re-measured every round; each
  variant must return the baseline's rows. Eleven variants: projection, pinned-revision URL,
  metadata cache, prefetch, `httplib` and `curl` clients, curl plus projection, and the R reader
  of the per-star file. Medians: baseline 3.02 s; projection 2.68 s; curl client 2.44 s; curl plus
  projection 2.10 s; others no effect; per-star file 0.76 s with the index read, 0.42 s without.
- `read_hf_star()` / `read_hf_star_index()`: one star by one Range request into
  `cadences_by_star.bin` (the dashboard's method), 10-minute bins made in R with `bin_cadences()`.
  `verify_hf.R` times it next to the old query steps (`hf_read:one_star_blob`,
  `hf_read:one_star_10min_blob`).
- Config: `read_one_star_target_s` (2) and `read_speed_reps` (7); a test keeps the browser
  page's `ONE_STAR_LIMIT_MS` equal to the target.
- Tests: `test-read-speed.R` (fixtures, no network); `test-hf-verify.R` extended. Falsified: the
  206 status check disabled turned `test-read-speed.R` red; restored.
- Projection for one CCD (~39,000 stars) in `plans/0017-read-speed.md`; added to ISSUES.md #7.

## 2026-11-02 (glossary with hover popups and worked formulas; ISSUES.md #19)

Branch `glossary`. Run-log stage `glossary`.

- `glossary/terms.yml`: one home for every term (id, short line, body, links,
  see_also, formula); values the pipeline owns are `{{placeholders}}`.
- Targets `glossary_examples` / `glossary_examples_file` (`R/glossary.R`):
  each formula applied to `followup`, `controls`, `threshold` and the search
  summary, constants from astropy; stops if a recomputed value differs from the
  stored one. Committed copy `glossary/examples.json`.
- `scripts/build_glossary.R` (`R/glossary_build.R`): builds the popup data, the
  page body and `glossary/glossary_standalone.html` (one file, dark mode, phone
  width); `scripts/build_dashboard.R` runs it. New Glossary page, nav pill,
  `lib/glossary-popups.js` (hover and focus popups on every page),
  `lib/glossary-page.js` (tabs, filter), first uses linked on the six pages.
- `tests/testthat/test-glossary.R`: schema, links, typed numbers, examples,
  stale outputs, standalone content; each check made to fail once.
- Finding: `RJUP_IN_RSUN` is about 2% below astropy's value (see ISSUES.md #19).

## 2026-11-01 (PNG device inside the Nix shell; ISSUES.md #18)

Branch `png-device`. Run-log stage `2-search`, run `png-device-1`.

- `default.R`: added `ragg` to `r_pkgs` (nothing else changed); `default.nix`
  regenerated, the only change is `ragg` (and the date in rix's header).
- `R/inspect_plots.R`: figures are written straight to PNG with `ragg::agg_png`
  (100 dpi, same inches as before, so 1400 px wide); the PDF-to-PNG converter
  (`pdftoppm` or `sips`, outside Nix) is removed. `scripts/inspect_stars.R`
  writes the PNGs directly. The converter test is replaced by a PNG signature
  and size test.
- The six stars' figures regenerated in the new shell: same content as before,
  `plans/inspect_six_*.csv` unchanged.

## 2026-11-01 (variable-star flag; ISSUES.md #16)

Branch `variable-flag`. Run-log stage `2-search`, runs `variable-flag-1` to `-3`.

- Plan `plans/0015-variable-flag.md`: one rule (real and flipped rank-1 BLS
  peaks at the same period, ratio 1, 0.5 or 2, within 1%), ten predictions and a
  three-line decision rule, committed before any code or run.
- `R/variable_flag.R`, `R/variable_flag_report.R`, `config.R` (vet stage:
  `variable_flag`, default FALSE; `variable_flag_tol` 0.01), `_targets.R`
  (`variable_flags`, `variable_vetting`, `variable_summary`, the control's
  flipped search, parquet files). Stored tables only, except one flipped search
  on the positive control. No existing table changed.
- Result (`plans/variable_flag_*.csv`, rendered by `scripts/render_plan_0015.R`,
  recorded by `scripts/record_variable_flag.R`): 66 of 821 stars flagged, the
  cutoff falls from 52.04 to 30.88, but TIC 713222452 (the real-looking dip) is
  flagged too. Decision by the pre-written rule: do not adopt; `variable_flag`
  stays FALSE. Follow-up proposed: add a flipped-SNR condition.
- Tests: `test-variable-flag.R`, `test-variable-flag-report.R` (snapshots for the
  new tables); 21 mutations of the new code each made a test fail.

## 2026-11-01 (stellar radius and verdict for TIC 713222452; ISSUES.md #17)

Branch `gaia-radius`. EXPLORATORY, one star. Run-log stage `2-search`, runs
`gaia-radius-1` (first run: Gaia answered 503 for two variability queries after
8 tries, so the verdict was `indeterminate` with that reason) and
`gaia-radius-2` (the variability fetch rerun after `tar_invalidate`).

- Plan `plans/0016-tic-713222452.md`: verdict criteria and a prediction
  committed before any query ran by committed code. An amendment, marked as
  made after the radius came back empty, adds bounds that need no radius.
- `R/followup.R`, targets `followup_*` (`_targets.R`), settings and the only
  copy of the query text in `config.R` (stage `followup`): TIC row (now also
  the Gaia DR2 id, kept as text), Gaia DR3 id, parameters (radius, Teff, log g,
  mass, RUWE, parallax) and four variability tables, ExoFOP TOI and CTOI. Each
  request keeps its HTTP status; a failed request is a status with its reason,
  never "no radius" or "not listed". Retries on HTTP 5xx and 429 (the Gaia queue
  answered 503 often).
- `R/control.R`: the radius formula is now one shared function,
  `radius_from_depth()`; `implied_radius()` calls it. A test proves the
  numbers are identical to the earlier function on a grid, and the rebuilt
  `data/controls.parquet` is byte-identical to the one before (md5 equal).
- Result: `indeterminate`. No stellar radius in the TIC (version 20190415) or
  Gaia DR3 (row present, FLAME and GSP-Phot empty). Not an eclipsing binary in
  Gaia, not in the TOI or CTOI tables; RUWE 1.63. `scripts/record_followup.R`
  writes `plans/tic_713222452_{result,verdict,queries}.csv`;
  `scripts/render_plan_0016.R` fills the plan from them.
- Tests `tests/testthat/test-followup.R` (mocked HTTP; snapshot of the result
  table; a failed fetch gives INDETERMINATE). Snapshot of the config updated for
  the new stage.
## 2026-11-02 (roborev 14850: plan 0013 evidence tables)

Branch `fix/roborev-14850-evidence-tables`.

- `plans/min_events_above.csv` used the switched-off cutoff (52.04) rather than
  the N = 2 one (38.57): 9 rows, no 'enters'. Now built by
  `vetting_above_table()` (R/vetting_report.R) from the rule-on summary: 15 rows
  (7 stays, 2 leaves, 6 enters).
- `plans/min_events_named.csv`: control ranks with no rows in `control_events`
  (ranks 1 and 3 of TIC 4206066) are NA, not 0 / FALSE
  (`control_named_signals()`).
- Tests: new cases for both functions and the P5 failing path. Falsified once:
  7 failures with the fixes reverted. Suite: FAIL 0, SKIP 1, PASS 1637
  (`NOT_CRAN=true Rscript --vanilla tests/testthat.R` in the nix shell).
- Dated "Correction (roborev 14850)" note appended to plan 0013; its prose and
  predictions are untouched.

## 2026-11-01 (by-eye check of the six stars that `min_events = 2` would add; ISSUES.md #15)

Branch `inspect-six`. EXPLORATORY. Run-log stage `2-search`, run `inspect-six-1`.

- Plan `plans/0014-inspect-six.md`: checklist, numeric checks and verdict
  criteria committed before any plot (two clarifications, also committed before
  any check was computed).
- `R/inspect.R`, `R/inspect_plots.R`, `scripts/inspect_stars.R`: recompute the
  list of stars from the stored tables, compute the checks (edge and gap
  excess, other stars sharing the signal, flipped-curve match, odd/even,
  secondary, shape, implied size, duration, depth agreement), and draw five
  figure panels per star plus one zoom per event into the gitignored
  `data/inspect/`. The Nix R has no png or cairo device and no ggplot2, so the
  figures are base graphics in PDF, converted with `pdftoppm` (outside Nix; no
  package added).
- Results: `plans/inspect_six_checks.csv`, `plans/inspect_six_verdicts.csv`
  (verdict equals the rule's, enforced by a test), summary tables rendered into
  the plan by `scripts/render_plan_0014.R`. The recomputed list is the six stars
  of the dispatch. Five are smooth periodic variables (flipped curve peaks at
  the same period; secondary as deep as the primary), none shows edge or gap
  excess; TIC 713222452 looks like a real dip and is `inconclusive` (no stellar
  radius in the catalogue; the depth-agreement test is unusable on a bright,
  correlated-noise star). Recommendation by the pre-written rule: keep
  `min_events = 1`; `config.R` untouched.
- Tests: `tests/testthat/test-inspect.R` (unit tests per check, a snapshot of the
  checks table for a synthetic star); 13 mutations of `R/inspect.R` were each
  caught by at least one test.

## 2026-11-01 (search correctness: signed edge distance, minimum events per signal, claims cross-check; ISSUES.md #13, #15, #9)

Branch `search-correctness`. Pipeline stage label in `plans/run_log.csv`: `2-search`
(runs `min-events-1`, `min-events-2`, `prereg-1`).

- #13: the distance from an event centre to its kept-segment edge is signed by
  design (negative when the centre lies in a gap, for example inside the trimmed
  edge, while the BLS box (box least squares, the search for box-shaped dips) still
  overlaps kept data). The columns are now `signed_edge_dist_d` and
  `min_signed_edge_dist_d`, with a logical `centre_in_gap` and a count
  `n_events_centre_in_gap`; `event_edge_distance()` became
  `event_signed_edge_distance()`. `n_events_within_0_25d` and `cover_d` were
  checked and are still right for such events. Evidence for TIC 140899863 and
  201370911: `scripts/edge_gap_check.R` writes `plans/edge_gap_events.csv` and
  `plans/edge_gap_summary.csv`. Plan CSVs and plan 0010 regenerated; only the
  renamed and added columns changed.
- #15: plan 0013 (`plans/0013-min-events.md`) with the prediction and decision rule,
  committed before any code. New vetting step (`R/vetting.R`): a signal counts
  only if at least `min_events` of its events have in-transit data, applied to
  the real signals and to the flipped (null, light curve turned upside down)
  signals before the 99th percentile is taken. The real search is not rerun; the
  flipped search is repeated for its events (top 3 peaks), and the target aborts
  unless its rank-1 SNR equals the stored one (it did for all searched stars).
  `min_events` is its own stage (`vet`). Result (`plans/min_events_*.csv`): with
  N = 2 the two single-event stars leave the list, the three-event star and the
  positive control stay (RECOVERED, rank 2), and the switched-off check
  reproduces the old cutoff; but the vetted cutoff falls and more stars enter the
  list than leave, which was not predicted. The decision is ambiguous, so
  `min_events` is left at 1 (no rule). No other N was tried.
- #9: found a machine-readable source for part of the claims: the Zenodo
  pre-registration record's `ephemeris_final.json`. `R/prereg.R` reads it (md5
  checked, failures INDETERMINATE with a reason); the `claims_check` target and
  `plans/claims_check.csv` show the period and the prediction window agree. The
  radius, number of tests and other years are not covered; the issue stays open
  with the sources searched listed.
- Tests: `test-vetting.R`, `test-vetting-report.R`, `test-prereg.R` and new cases
  in `test-edge-trim.R`; `config-deps` snapshots updated for the new settings
  and targets. `scripts/record_run.R` takes an optional stage label.
- Hugging Face: no hosted table changed, so no upload is needed after merge.

## 2026-10-31 (tooling fixes: config dependencies, stage/verify log, code check; ISSUES.md #10-#12)

- #10: each `cfg_*` target now mentions one per-stage global (`CFG_FETCH`,
  `CFG_SEARCH`, ...), built from `CONFIG` and `CONFIG_STAGES` by
  `stage_cfg_globals()` (R/config_stage.R) and assigned in `_targets.R`. targets
  hashes each global separately, so a `config.R` edit outdates only the stage
  that uses the setting. Evidence in a scratch copy: before, changing
  `bls_max_period` listed 54 outdated targets including `fetched`; after, 27, with
  `fetched` and every download-side target current. Real run (stage `1c-int`,
  run `tooling-10`): only the nine `cfg_*` targets reran (4 s, values unchanged);
  `tar_outdated()` is then 0. Tests: no `cfg_*` command mentions `CONFIG`, and a
  scratch pipeline shows a search-only edit leaves `fetched` current.
- #11: `scripts/stage_hf.R` and `scripts/verify_hf.R` log under `1c-hf-stage` and
  `1c-hf-verify` (`HF_STAGE_LOG_STAGE`, `HF_VERIFY_LOG_STAGE` in R/runlog.R), so
  one run label serves both. A run-log write failure after a decided result in
  `verify_hf.R` now prints the result and exits 3 (INDETERMINATE), never 1 (FAIL).
  Older rows under `1c-hf` are unchanged.
- #12: `r_code_check.sh R/` reported its one error at `R/hf_verify.R:119`
  (`suppressWarnings(as.numeric())` on the content-length header), not at
  `star_blob_types()` (that SQL is a warning). `hf_object_size()` now checks the
  header explicitly. `star_blob_types()` reads types with
  `nanoparquet::read_parquet_schema()` through the new `parquet_schema_types()`,
  which gives DuckDB's labels and aborts on a type it does not know. Errors 1 to
  0; warnings 24 to 23 (the other raw-SQL warnings remain). Snapshots unchanged.

## 2026-10-31 (store whole-number columns as integers, not DOUBLE; ISSUES.md #8, plans/0012)

- What: `tic_id`, `camera`, `ccd`, `bytes`, `cad_bytes` and `cad_rows` are now
  32-bit integers (INTEGER) and `cad_offset` a 64-bit integer (BIGINT) in the
  pipeline's parquet and in every hosted table. The largest `tic_id` in the
  Sector 98 target list is 806,269,899, below the 32-bit limit 2,147,483,647, so
  INTEGER is enough; a larger id stops the write with a message to switch the
  column to BIGINT. A byte position in the whole-sector per-star file passes the
  32-bit limit, hence BIGINT for `cad_offset`.
- Where DOUBLE came from: `as.numeric()` in the target-list read (`tic_id`), the
  FITS header read (`camera`, `ccd`), a file size (`bytes`) and the per-star
  index builder (`cad_*`).
- How: one type table, `WHOLE_NUMBER_TYPES` (R/schema_types.R). The types are set
  where tables are written (`write_parquet_file()`, `write_parquet_ordered(types =)`),
  not at the source: changing the type of the ids that feed the download branches
  would rename every branch and re-download all 1,000 stars. bit64 is not in the
  project shell, so a 64-bit value is only ever cast by DuckDB at staging.
- Dashboard: duckdb-wasm gives BIGINT back as a JavaScript BigInt, which throws
  in arithmetic and is never `===` a Number. `resultRows()` moved to
  `dashboard/lib/astro.js` with a new `plainNumber()` (BigInt to Number, and an
  error instead of rounding past 2^53); node tests added. INTEGER columns arrive
  as Numbers already.
- Run (stage `1c-int`, `plans/run_log.csv`): only the 13 parquet-writing targets
  re-ran, 9.3 s; restaged in 40.5 s. Every value in every table is equal to the
  old one (`scripts/compare_int_ids.R`, `plans/int_ids_compare.csv`), including the
  noise cutoff, signals and the positive-control verdict; join row counts are
  equal; the per-star file is byte for byte the same. Staged size fell by 6,227
  bytes of about 222 MB; `stars.parquet` grew by 814 bytes (a prediction missed:
  I expected it to shrink; plans/0012 has the table).
- Checked: new tests failed on the old code before the change; local
  `verify_hf.R` PASS; upload script dry run passes; rebuilt dashboard opened in
  headless Chrome against the staged data (sector, star, control pages).
- Not done: the upload to Hugging Face and the check against the hosted copy.
  ISSUES.md #8 stays open until then.

## 2026-10-30 (positive control: does the pipeline find the article's candidate signal? plans/0011)

- What: a positive control (a case where the answer is believed known) for the
  star the 9 October article reports, TIC 4206066 (TESS Input Catalog number),
  in Sector 98. The article's values (period, planet size, other years, tests,
  prediction window, source, date read) are typed by hand into one file,
  `controls/article_claims.csv`, marked `# MANUAL: no source (see #9)`
  (ISSUES.md #9); everything else reads them from there.
- How: the star goes through the same download, quality mask, per-segment
  normalisation, edge trim and BLS (box least squares, a search for repeating
  box-shaped dips) as the random sample, in separate targets and tables
  (`controls`, `control_signals`, `control_events`, `control_cadences`). It never
  enters the sample, the noise cutoff or the calibration; a test checks the
  target graph, and after the run the six sample tables were byte-identical to
  stage `1c-trim` (`plans/control_isolation.csv`). The stellar radius comes from
  the TIC through the public MAST (Mikulski Archive for Space Telescopes)
  catalogue API, in the pipeline.
- Rule and prediction committed before the run (`plans/0011-positive-control.md`):
  RECOVERED when a top signal is within the injection-recovery tolerance of the
  claimed period or of its half or double; NOT RECOVERED; or INDETERMINATE with
  the reason.
- Result (stage `1c-control`, run `n1000`; only the 12 control targets built, 13 s):
  RECOVERED at the claimed period, but as the second-strongest peak, not the
  first (the one missed prediction). Its SNR (signal-to-noise ratio) is far below
  the sample's noise cutoff, so a blind run would not have flagged the star; the
  radius implied by the dip depth agrees with the article's. Numbers are in the
  plan's tables, generated from `plans/control_*.csv`.
- Dashboard: new "Positive control" page (`dashboard/control.qmd`, in the nav):
  claim against result, the verdict, the folded light curve, single transits
  with edge distance, the SNR against the noise cutoff, and what the check does
  not cover. The control tables are added to the Hugging Face staging and the
  dataset card (nothing uploaded). Checked with real data by serving the rendered
  site and a staged copy locally (`scripts/serve_browser.py --static-dir`, and
  `?data=local`, which only a 127.0.0.1/localhost page honours) and opening every
  tab in headless Chrome (`scripts/check_page_chrome.mjs`). A new build check
  fails when a page is missing from the nav or from the rendered site.
- Tests written first; falsified once by ignoring the alias factors (5
  expectations red). Snapshot changes: config keys, staged file list, catalogue
  tabs and exports only.

## 2026-10-30 (trim a margin from each light-curve segment's edges; plans/0010)

- Change: after per-segment normalisation (each stretch of data between long
  gaps divided by its own median), cadences (individual 200-second
  measurements) closer than `CONFIG$seg_edge_trim_days` (0.35 d) to their
  segment's first or last cadence are dropped (`trim_edges()`, `prepare_lc()`
  in R/bin.R). The real search, the flipped search (the light curve turned
  upside down, a noise measurement) and injection-recovery (planting fake
  transits to see how many are found) all use it; the setting is in
  `SEARCH_KEYS`. Order: short segments dropped and medians taken on the whole
  segment, then the trim. Nothing else changed.
- Margin chosen before the run from the stage 1c-seg outputs: the smallest
  0.05-d step that removes every single-event edge dip above the flipped 95th
  percentile; it drops 6.5% of cadences (`plans/edge_trim_*.csv`,
  `scripts/edge_trim_evidence.R`).
- Re-run (stage `1c-trim`, run `n1000`, `plans/run_log.csv`): downloads and
  reduction skipped, search and injection rebuilt, 16 min 4 s wall.
- Result (`scripts/compare_edge_trim.R`, rendered into the plan by
  `scripts/render_plan_0010.R`): the prediction held for 8 of 10 stars. Six
  of the seven single-event edge signals fell below the cutoff (the 99th
  percentile of the flipped-light-curve signal-to-noise ratio, SNR); TIC
  32829837 and TIC 180977390 stayed above. TIC 139670098 stayed just above (its
  dip is longer than the box the margin was sized on) and TIC 358108279 stayed
  above at a new period. The cutoff fell from 95.67 to 52.04, because edge
  bumps had been inflating the noise tail; 9 stars are above it, most of them
  repeating signals. Injection-recovery rose at every depth. Nothing uploaded
  or restaged.
- Tests written first (`tests/testthat/test-edge-trim.R`); falsified once by
  ignoring the end edge (10 expectations red). Snapshot changes: config-deps
  (new setting) and new edge-trim snapshots only.

## 2026-10-30 (timing harness: cleanup cannot lose a timing; a missing run no longer decides a verdict)

- `scripts/time_dashboard.mjs`: removing the throw-away Chrome profile is now
  housekeeping that cannot throw (`scripts/dashboard_timing_chrome.mjs`). Chrome
  runs in its own process group; it is sent SIGTERM, then SIGKILL after 3 s, we
  wait for the exit, and the profile is removed with up to 25 tries 200 ms apart.
  A profile that still cannot be removed prints a warning naming the directory
  and the run keeps its timing. The two launch-failure paths used an unguarded
  `rmSync`, so an `ENOTEMPTY` there replaced the real reason (Chrome did not open
  its port) and showed up as the run's "no time" reason. Only a failed
  measurement is "no time" now.
- `scripts/dashboard_timing_judge.mjs`: with runs 3490, none, 1751 against 2000 ms the
  judge took the median of the two valid runs and said FAIL. The page time is the
  median of all N runs, so a missing run is now bounded (took 0 / took forever):
  PASS or FAIL only if both bounds land on the same side of the limit, otherwise
  INDETERMINATE (exit 3) naming the run and its reason; `median_ms` is null then.
  The aim line follows the same rule (`meets_aim` null when undecided).
- Each run's log line now ends with `[wall: launch, load, stop]` so a slow job can be
  attributed. Measured here, 3 pages x 3 runs: 21.0 s before, 23.2 s after (launch
  about 0.4 s, load 1.8 to 2.6 s, stop 0.05 to 0.1 s per run). The reported
  10-minute job did not reproduce; nothing in the harness waits for network idle
  or sleeps a fixed time, so the extra time was outside the harness.
- Tests: `dashboard/tests/timing_missing_run.test.mjs`, `dashboard/tests/chrome_cleanup.test.mjs`.

## 2026-10-30 (normalise each light-curve segment by its own median; plans/0009)

- Change: `normalise_lc()` (R/bin.R) splits a star's cadences at gaps longer than
  `CONFIG$seg_gap_days` (0.5 d), divides flux and flux_err by each segment's own
  median and drops segments shorter than `CONFIG$seg_min_points` (720 cadences).
  Used by the real and flipped search and by injection-recovery (injection still
  after normalisation). Nothing else changed.
- Evidence for both settings (gap classes, segments per star, dropped segments)
  is in `plans/segment_*.csv`, rendered into `plans/0009-segment-normalisation.md`
  by `scripts/compare_segments.R` and `scripts/render_plan_0009.R`
  (`R/segment_compare.R`, tested).
- Re-run (stage `1c-seg`, run `n1000`, `plans/run_log.csv`): downloads and
  reduction skipped, search and injection rebuilt, 16 min 34 s wall.
- Result: the prediction did NOT hold. All six flagged stars stay above the
  cutoff (which moved from 101.67 to 95.67) and ten stars are now above it. The
  level-step signatures are gone, but most signals are now a single deep dip at
  a segment edge. Next experiment: trim segment edges. Nothing uploaded or
  restaged.
- Tests written first; falsified once (single-segment bug and `>=` at the gap
  threshold turned 12 expectations red).

## 2026-10-29 (dashboard loading speed: whole-file reads, progressive render, timing harness)

- Problem (owner, real Chrome, cold, against Hugging Face, build 80759ad): Sector
  stars table 8.2 s, Star light curve 5.7 s, Signal 5.7 s. Cause: every small
  table was read through `registerFileURL` + `read_parquet`, all on one duckdb-wasm
  connection, so each paid a probe, the footer and the data, one after another
  (about 0.4 to 0.5 s per request on HF).
- `dashboard/lib/dash.js`: stars, signals, events, threshold, calibration and
  manifest are one whole-file `fetch()` each, started when the page mounts and in
  parallel with the duckdb-wasm start-up, then `registerFileBuffer` and a local
  query. `prefetch(names)` starts only what a page's first view needs. The light
  curve keeps its single byte-range read, which now leaves before the database is
  ready. The engine's 6 MB WebAssembly file and worker script are fetched at once
  (a guess that the browser picks the "eh" bundle) so the worker finds them in the
  HTTP cache. `cadences_10min.parquet` is registered and read only by
  `sectorTimeRange()`.
- `dashboard/lib/charts.js`: chips, the first chart and the "days of data" chip
  appear when their own data arrives. The days chip (footer read of the
  10-minute cadences, several round trips) is added after the page's first chart is
  up, off the critical path; if it fails the chip says n/a and the error is logged.
  Star and Signal start the light-curve read and the Plot library at mount.
  The next restage should add the sector's time span to a small table
  (plans/0008-dashboard.md, "Loading speed"); the hosted data was not changed.
- Instrumentation: each page sets `data-ready="1"` and `data-ready-ms` on `<body>`
  (ms since navigation start when its first chart or table is on screen;
  `data-ready="error"` if that failed), and writes performance marks (`db:start`,
  `db:module`, `db:ready`, `table:<name>`, `star:fetch`, `star:decoded`).
- `scripts/time_dashboard.mjs` (node, raw Chrome DevTools Protocol, no packages):
  serves `dashboard/_site`, loads each page in a fresh headless Chrome N times,
  records the request waterfall and marks, judges against the limits in
  `scripts/dashboard_timing_judge.mjs` (Sector 5000 ms with a 2500 ms aim, Star
  2000 ms, Signal 2000 ms; the median of the runs decides). Exit 0 PASS, 1 FAIL,
  2 usage, 3 INDETERMINATE (no Chrome, no site, a page never ready or showing an
  error). `scripts/record_dashboard_timing.R` appends stage `dashboard`, step
  `page:<name>`, one run label per cold load, to `plans/run_log.csv`
  (`R/dashboard_timing.R`).
- New build check `find_url_registered_tables()`: a small table read through
  `registerFileURL` fails the build (the original loop planted back is named).
- Tests: `test-dashboard-timing.R` (judge in node, run-log rows, file refusal, the
  harness against a fixture site in real Chrome: PASS 0, impossible limit 1, page
  never ready 3, bad usage 2, no site 3), `dashboard/tests/timing.test.mjs`, a
  block in `test-dashboard-checks.R`. Falsified: the judge forced to pass (4 of 8
  node tests failed) and the new build check forced empty (3 expectations failed);
  both restored.
- Result (3 cold runs per page, Chrome, real HF; medians): Sector 2.0 s (was 8.2),
  Star 2.4 s (was 5.7), Signal 2.4 s (was 5.7). Sector meets the 2.5 s aim; Star
  and Signal are over their 2.0 s limit. Waterfall and analysis:
  plans/0008-dashboard.md, "Loading speed".

## 2026-10-29 (dashboard v1: Quarto site with OJS, Observable Plot and duckdb-wasm)

- `dashboard/`: a Quarto website (Quarto from the Nix env, `default.R` gains
  `quarto`, `default.nix` regenerated with rix) that reads the hosted Hugging
  Face tables in the browser. Pages: Sector (hero chips from the tables, a
  sortable and filterable stars table, noise-cutoff dot plot), Star (light curve
  by one byte-range request, range slider over days, one fold tab per signal,
  signals table), Signal (folded curve with a window slider, odd vs even,
  versus noise, events), Calibration (internals: recovery by depth, noise
  floor), Details (sources, versions). Design: tokens on `:root` with dark mode,
  Oswald / Public Sans / IBM Plex Mono from Google Fonts, pill navigation with
  an internals toggle and a text-size toggle, every chart with a question title,
  a caption and "Show as a table instead". No bar charts, pie charts or value
  boxes. Status of every template component: `plans/0008-dashboard.md`.
- `dashboard/catalogue.csv` is the one list of charts; it drives the tabs.
  `R/dashboard_catalogue.R` checks it against the renderers in `lib/charts.js`
  and the pages; `R/dashboard_checks.R` fails the build on stacked cards, a
  number typed into prose or a sentence in JavaScript, an unpinned CDN version,
  a disallowed host, a colour outside the tokens. `scripts/build_dashboard.R`
  renders, checks, and appends stage `dashboard` rows (render seconds, site
  bytes, check seconds) to `plans/run_log.csv`.
- The first run of the typed-number check found a real one (the HTTP status
  206 in an error message); it is now a named constant.
- Tests: `test-dashboard-catalogue.R`, `test-dashboard-checks.R`,
  `test-dashboard-astro.R` (runs `dashboard/tests/astro.test.mjs` in node).
- Post-render contrast check wired in `dashboard/_quarto.yml`: passes on all five
  pages. Read in headless Chrome against the hosted data (dark mode for every
  page and tab; the Sector page also in light mode at phone width). Nothing is
  published.

## 2026-10-29 (one-star read measured on Hugging Face; judging, verify and dataset card)

- Measured on HF (Chrome, three runs `browser-20261029T143057`, `...143121`,
  `...143141` in `plans/run_log.csv`): one star by one Range request into
  `cadences_by_star.bin` (`blob_cold`) 0.605, 0.515, 0.494 s, a second star
  (`blob_next`) 0.392, 0.518, 0.391 s; the parquet range reads of the same star
  (`full_cold`) 3.763, 3.322, 3.493 s; stars table (`stars_cold`) 2.602, 1.883,
  1.876 s. Table: `plans/0007-precompute-and-host.md`, "One-star read layout".
- Judging: the page and the R recorder (`R/browser_timing.R`) judge one-star
  loading on `blob_cold` (2,000 ms) and the stars table on `stars_cold` (5,000 ms).
  `full_cold` and `min10_cold` are reported, labelled "parquet range reads,
  superseded", not judged. `record_browser_timing.R` re-scores from the steps and
  says when the saved verdict differs; new `--dry-run` prints without appending
  rows. The three recorded runs re-score FAIL (as saved) to PASS, PASS, PASS.
  Falsified: `blob_cold` at 2,500 ms gives FAIL.
- `verify_hf.R` also checks `cadences_by_star.bin`: HEAD size equals the manifest,
  and the first, a middle and the last star by `cad_offset` each read with one
  Range request equal that star's rows in the hosted `cadences.parquet`. Network
  errors and HTTP error statuses are INDETERMINATE (exit 3). Live: PASS.
  Falsified: a shifted offset, another star's range, a wrong `cad_rows`, a
  truncated file and a flipped byte are each FAIL.
- Dataset card: new "Schema" section generated at staging (types read from the
  files, meanings from `HF_COLUMN_MEANINGS`, the `.bin` layout); a column with no
  meaning stops the staging. Test fixture now has the real column sets. Re-staged
  as run `byte-range-3`: data files byte-identical to the uploaded ones; only
  `README.md` and `MANIFEST.csv` changed. Not uploaded.

## 2026-10-29 (one-star read layout: one request per star)

- Problem: one star cold in the browser is 8 sequential range requests (about
  0.41 s each through HF), 3.0 to 3.7 s. New layout `cadences_by_star.bin`: each
  star's `time, flux, flux_err` as its own small parquet file (zstd level 19),
  end to end; `stars.parquet` gains `cad_offset`, `cad_bytes`, `cad_rows`. A reader
  sends ONE `Range` request and queries the bytes with `registerFileBuffer`.
  Measured locally in Chrome (duckdb-wasm 1.29.0): 1 request, 105,939 B, against 8
  requests, 1,453,827 B today. Estimated HF cold time 0.4 to 0.5 s (estimate:
  requests x median measured request). Other layouts: footer prefetch 4 requests
  (about 1.6 s), one file per star 5 requests (about 2.0 s). Details:
  `plans/0007-precompute-and-host.md`, "One-star read layout".
- `R/star_blob.R` (build, read back, `verify_star_blob`, `add_star_index`,
  `write_star_files`); `stage_hf()` builds and verifies it and lists it in the
  manifest and dataset card; `scripts/verify_star_blob.R` (exit 0/1/2/3);
  `CONFIG$hf_star_columns`. Staged under `data/hf_stage/` (run-log runs
  `byte-range-1` uncompressed 159.2 MB, `byte-range-2` 81.0 MB). Nothing uploaded.
- `scripts/serve_browser.py` serves `/data/<file>` with byte ranges, HEAD, 404 for
  anything outside its data dir, and an optional request log.
- `browser/read_timing.html`: `?data=local` reads from that server and judges
  nothing; new "candidate" steps (A footer prefetch, B range read, C file per star)
  are reported but do not change the overall verdict. Local run recorded as
  `browser-local-20261029T102349` in `plans/run_log.csv` and
  `plans/browser_read_timing.csv`.
- Tests: `test-star-blob.R`, `test-serve-data.R`, additions to `test-hf-stage.R`,
  `test-browser-timing.R`. Falsified: a stray byte per offset in the builder (8
  failures) and a server that ignores `Range` (3 failures); both restored.

## 2026-10-27 (browser timing: sanitised capture and recording)

- `browser/read_timing.html` now runs in Chrome (duckdb-wasm imported from
  jsDelivr's `/+esm` build). It keeps only scheme, host and path of any URL in
  the table, JSON, console line and saved file, and labels requests with a host
  class (`resolve`, `cdn`, `jsdelivr`, `local`) instead of a host. The redirect
  target's signature and expiry never leave the page.
- Capture without a download: `scripts/serve_browser.sh` now runs
  `scripts/serve_browser.py` (stdlib, `127.0.0.1` only); with `?save=1` the page
  POSTs its results to `/results` and shows `saved: <file>` (in gitignored
  `browser/results/`). The server also refuses any body with a signature marker,
  a URL query string or more than 1 MB.
- Recording: `R/browser_timing.R` and `scripts/record_browser_timing.R` parse the
  saved JSON (schema 1) into `plans/run_log.csv` rows (stage `1c-hf`, run
  `browser-<started_utc>`) and per-request rows in `plans/browser_read_timing.csv`,
  and print PASS / FAIL / INDETERMINATE. No browser timings are recorded yet.
- Tests: `test-browser-timing.R`, `test-serve-browser.R`; the fixture
  (`tests/testthat/fixtures/read_timing_results.json`) is generated by running
  the page's own result-shaping code in node (`scripts/read_timing_fixture.mjs`).
  Falsified: with the URL sanitiser disabled the leak test fails (4 failures);
  with the server's refusal checks disabled the server test fails (10 failures);
  both restored.

## 2026-10-27 (read-time diagnosis, browser timing page)

- Measured why one star takes about 3.5 s from `hf://` in R/DuckDB
  (`scripts/diagnose_hf_read.R`, `R/hf_diagnose.R`, DuckDB's own HTTP log).
  A cold one-star query is 7 sequential requests (HEAD, footer, 5 data reads,
  ~1.1 MB), each 0.3 to 0.7 s whatever its size. Time follows request count
  times per-request latency, not bytes. Every request is first redirected
  (HTTP 302); reading through the final CDN URL takes 1.96 s (full) and 2.03 s
  (10-min) instead of 3.6 s, still no margin under 2 s. Details, other URL
  forms and cache settings: `plans/0007-precompute-and-host.md`,
  "Read-time diagnosis". Rows in `plans/run_log.csv` (stage `1c-hf`, run
  `diagnose-20261027T211853`); tables `plans/hf_read_diagnosis.csv`,
  `plans/hf_read_hops.csv`.
- New: `browser/read_timing.html` (duckdb-wasm 1.29.0 pinned, from jsDelivr)
  times the stars read and one star on both cadence files, cold and warm, and
  marks PASS / FAIL / INDETERMINATE against 5 s and 2 s;
  `scripts/serve_browser.sh [port]` serves it on localhost. NOT yet run in a
  browser: the browser criteria stay INDETERMINATE. CORS and 206 range
  responses were checked with curl on the resolve URL and the CDN URL.
- Tests: `test-hf-diagnose.R` (11 blocks, 6 snapshots; parsing and summary
  logic against fixtures, page constants, the page's request recorder run in
  node against fake `XMLHttpRequest`). Falsified: `rng_end + 1 == size` changed
  to `rng_end == size` (5 failures), and the recorder's `Range` capture broken
  (1 failure); both restored. Full suite: 470 pass (416 before), 0 fail,
  1 skipped (the integrity test that needs `tar_make()` outputs).

## 2026-10-27 (Hugging Face upload live, read-back PASS)

- Uploaded: https://huggingface.co/datasets/JohnGavin/tess-qlp-s0098-prototype
  (commit `ff3b19281c72ca7ad18bf0dc7adcded3111f3d8a`). `scripts/verify_hf.R`
  read it back twice: STATUS PASS for all 11 files.
- R/duckdb read timings (not a browser; browser criteria still INDETERMINATE):
  `stars` 2.387 s then 1.452 s (under the 5 s target); one star at full
  resolution 3.391 s then 3.577 s; one star at 10 min 3.562 s then 3.457 s (both
  above the 2 s target in R; cause not yet measured). Rows in
  `plans/run_log.csv`, stage `1c-hf`.
- Tests: snapshot tests added to all 17 test files (the owner's snapshot rule;
  every file starts with `testthat::local_edition(3)`, snapshots in
  `tests/testthat/_snaps/`). 355 pass before; 416 pass, 0 fail, 1 skipped
  after (the integrity test that needs `tar_make()` outputs). Falsified: a
  reworded `cli_abort()` message in `R/urls.R` turned `test-urls.R` red.
- Fix: scripts no longer assume the working directory is the project root;
  `verify_hf.R` with no `MANIFEST.csv` exits 3 (INDETERMINATE) with a message,
  not 1 (which means a mismatch).

## 2026-10-25 (Hugging Face staging, upload script, read-back check)

- New: `scripts/stage_hf.R` / `R/hf_stage.R` build the gitignored
  `data/hf_stage/` (7 small tables, `cadences` and `cadences_10min` sorted by
  star with 98,304-row groups, generated dataset card, `MANIFEST.csv` with
  sha256 and per-column sums). Columns holding local paths are dropped (none
  were); a decoded scan of every staged parquet aborts on a path, user name or
  email. Sizes and staging time: `plans/run_log.csv`, stage `1c-hf`.
- New: `scripts/upload_hf.sh`: dry run unless `APPLY=1`; always runs
  `hf auth whoami`; refuses a manifest mismatch or a forbidden string; exit 3
  (INDETERMINATE) when it cannot publish. `scripts/verify_hf.R` reads the hosted
  copy back and compares it with the manifest (exit 0 / 1 / 3).
- Status: staged and dry-run only; the upload token is invalid, so nothing is
  on Hugging Face and the `hf://` read-back is untested (INDETERMINATE).
  `config.R` gains `hf_repo`, `hf_stage_dir`, `hf_row_group`.
- Tests: 355 pass, 0 fail, 1 skipped (the integrity test that needs
  `tar_make()` outputs, absent in this worktree); 154 are new. Each guard was
  seen to fail on purpose (see plans/0007, "Hugging Face upload").

## 2026-10-24 (stage 1c: 1,000 stars, storage measurements)

- Stage 1c of plans/0007: `n_stars` 1,000, 100 injection stars, flipped
  quantile 0.999. One `tar_make()` call, 21 min 9 s, 1,000 of 1,000 downloads
  ok, 821 searched, 0 crew crashes. Results in plans/0007 "Stage 1c result";
  timings and sizes in `plans/run_log.csv` (run `n1000`). No detection claim.
- Finding: the flipped-noise tail is much longer at n = 821 than at n = 84
  (q99 102, max 236); 2 real stars exceed the flipped maximum, untested.
- Finding: the pipeline's own `cadences.parquet` is one row group, so no
  pruning; a copy sorted by star with 98,304-row groups lets a one-star query
  read 1 of 101 row groups (local proxy: 7 requests, 1.1 MB); a shuffled copy
  reads all 101 (567 requests, 132 MB).
- New: `threshold_by_camera`, `camera_summary`, `bin_cadences`,
  `write_parquet_ordered`, `row_groups_touched`, a stdlib Range server for the
  local proxy, `plans/storage_1c.csv`. Fix: the 0.999 quantile no longer
  collides with 1.0 in metric names. Browser (HF, duckdb-wasm) timing is
  INDETERMINATE: not measured.

## 2026-10-24 (owner decisions A and B on the stage 1b fixes)

- Removed `R/crew_handles.R`, its call in `_targets.R` and its test: it was a
  copy of `crew` 1.3.0's internal `launch_worker()` (third-party code).
- Injection targets no longer receive the 1M-row `cadences` table: new target
  `inj_lcs` holds one star's light curve per design row and `inj_results` maps
  over it. With no patch, `inj_results` ran 3 of 3 single-call runs with 0
  crashes (8 launches each); the old payload crashed in the control run (33
  launches). `deployment = "main"` was not needed. New tests (seen to fail).
- `bls_durations` back to the 1b grid (max 0.2 d): the 0.3/0.4 d grid raised the
  flipped 99th percentile (51 to 60) without better injection recovery.
  `plans/duration_comparison.csv` kept as the record. Run `fixes_nopatch`
  (settings of `fixes_control`) reproduces signals, stars, events, threshold,
  cadences, quality_bits and calibration (minus `seconds`) exactly; run-log rows
  added.

## 2026-10-24 (later: stage 1b fixes, plans/0007 "Stage 1b fixes")

- Each target now depends only on the settings it uses: functions take their
  settings as arguments, `_targets.R` builds one settings target per stage
  (`CONFIG_STAGES` in `config.R`). A search-only change leaves the downloads up
  to date; a control run reproduces 1b run 2 exactly.
- Found the cause of the `crew` worker crashes: a worker's process handle was
  garbage collected and `processx` killed the worker (3-arm experiment: 28
  crashed tasks against 0). `keep_crew_worker_handles()` fixes it; worker logs
  were not the fix (earlier note withdrawn).
- New `quality_cadences` target and `camera`/`ccd` columns: bits 2^29, 2^30 and
  2^11 and the non-finite rows measured across stars, cadences, runs, orbits and
  cameras (`plans/quality_flag_findings.csv`). Measurements only; the
  `QUALITY == 0` mask and every bit meaning are untouched.
- Duration grid extended to 0.4 d (0.6 d is refused by astropy with the 0.5 d
  minimum period): the top-duration pile-up moved to the new edge (41 at 0.2 d
  became 38 at 0.4 d). `plans/duration_comparison.csv`. No detection claim.
- Run log rows for `fixes_control`, `fixes_quality` and `duration_grid`.

## 2026-10-24

- Stage 1b of plans/0007: 100 stars (superset of 1a, asserted), 8 `crew`
  workers. Added quality-flag accounting per star, orbit and bit (the
  `QUALITY == 0` mask is unchanged), a noise threshold from the flipped light
  curves, injection-recovery on 10 random stars x 3 depths, and a `run_log`
  (committed `plans/run_log.csv`) of timings and file sizes per stage, run and
  step.
- Two runs differing only in the BLS period ceiling (20 d, 28 d); results in
  plans/0007 "Stage 1b result". No detection claim.
- Finding: of 2.42 million rows, 47.7% have `QUALITY != 0` and a further 9.8%
  pass it but have non-finite values; bit 29 is set on 89% of flagged rows. Bit meanings are not in the FITS header and are not guessed.
- Finding: injection workers crashed under `crew` unless worker logging was
  on (cause INDETERMINATE); `_targets.R` now logs to `data/crewlogs`.

## 2026-10-22

- Stage 1a of plans/0007: a `targets` pipeline (R, `crew` with 2 local
  workers) runs 10 randomly sampled Sector 98 stars end to end, locally, with
  no upload: target list, seeded sample, FITS fetch and reduce, 10-minute
  binning, astropy BLS through `reticulate`, flipped-light-curve noise search,
  injection-recovery controls, parquet tables in gitignored `data/`.
- Nix environment from `default.R` (rix, date 2026-02-02, R 4.5.2, Python 3.13
  with astropy and numpy). All settings live in `config.R`.
- 64 testthat checks; each was seen to fail on purpose (see plans/0007).
- Finding: 2 of the 10 stars have QUALITY != 0 on every row, and 58% of all
  rows are dropped by the QUALITY == 0 rule. Recorded in plans/0007.

## 2026-10-21

- Created local git repo (no remote yet; will become public).
- Moved the TESS transit-search idea here from llm#1505 as local `ISSUES.md`
  #1–#5: charter, Sector 98 data-product survey, search benchmark, stack,
  output hierarchy.
- Added `bench/bls_bench.py`: astropy BLS took 10.35 s per synthetic
  light curve on one core (203,369 trial periods) and recovered the
  injected period.
- Gitignored the personal-notes symlink `astrostatistics.md`.
