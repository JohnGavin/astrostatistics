# 0034: test-suite hardening: nine high findings of the 2026-11-16 test review, fixed without touching a built target

Written and committed before any code or test for it exists and before any run (first commit of branch `test-hardening`,
2026-11-16, from origin/main 06c3837). Plans 0026 and 0030-0032 and their dated notes are not edited.

**Charter limit (ISSUES.md #1, amendment 2026-11-14), unchanged.** This plan changes tests, one test runner and one new
validation function. It computes nothing on TIC 4206066, runs no gate on real data, writes no pre-registration and
freezes no forecast. The repository is to become public: no personal data enters any file this plan adds (the tests use
synthetic light curves and committed plan tables only).

## Question

A critic review of the test suite (origin/main 06c3837 plus the branch `b-s110-test`; 0 critical, 9 high, 11 medium, 5 low)
found nine high findings: a few real inputs the code accepts and no test rejects, tests that pass because they skipped,
and checks that look at a quantity (period) but not the others a result needs (depth, duration, epoch). Can each be fixed
so that **no target that has been built goes outdated, no download is repeated, and no frozen pre-registered result
(`plans/forecast_s110.sha256`, plans 0026 and 0030-0032) is touched**, and so that every new test has been seen to fail
for a stated reason before it is trusted?

## Confirmation of the findings against the code (done 2026-11-16, in this worktree at 06c3837)

| # | Finding | Verdict | Evidence |
|---|---------|---------|----------|
| 1 | `reduce_cadences()` keeps any finite `flux_err`, including 0 and negative | **Confirmed** | R/fetch.R:79-82: `keep <- data$quality == 0L & rows_finite(data$time, data$flux, data$flux_err)`; `rows_finite` (R/fetch.R:36) tests finiteness only. tests/testthat/test-fetch.R:29-35 plants NA and Inf, never 0 or a negative. |
| 2 | `normalise_lc()` accepts tied times | **Confirmed** | R/bin.R:19 `is.unsorted(time)` is FALSE for ties (it is a strict-order test only with `strictly = TRUE`). The only sortedness test is tests/testthat/test-segments.R:94 (unsorted, not tied). `cadences` is ordered by `order(tic_id, time)` (_targets.R:137-140), so a doubled star sorts into ties and passes. |
| 3 | Data checks read gitignored `data/*.parquet` and skip when absent (always in CI); they check keys and order only | **Confirmed** | tests/testthat/test-integrity.R:45-56 (`skip_if_not(file.exists(data/stars.parquet))`; keys, row count, `order()`), tests/testthat/test-integer-ids.R:122-131 (`skip_if(length(have) == 0, ...)`; checks only no DOUBLE id). `.gitignore` lists `data/` and `*.parquet`; the CI workflow has no data. Nothing checks time window, `flux_err`, `quality` or time order of the cadences. |
| 4 | Skips never gate | **Confirmed** | scripts/run_tests.R:109 `status <- if (failed + errors > 0) 1L else if (passed < 1) 3L else 0L`: any run with one pass and any number of skips exits 0. 146 skip call sites in tests/testthat (45 `skip_if_not`, 42 `skip_if`, 44 `skip_if_not_installed`, 9 `skip`, 4 `skip_on_cran`, 2 `skip_without_browser`; the review said about 135). CI step: .github/workflows/tests.yml:130. |
| 5 | `skip_if_not(file.exists(<committed file>))` hides a missing committed file | **Confirmed** (13 sites named, all on git-tracked files; 30 file-existence skip sites in all) | Every file below is in `git ls-files`: `_targets.R`; `plans/confirm_stats.csv`, `inspect_six_verdicts.csv`, `claims_check.csv`, `exofop_urls.csv`, `hf_read_speed.csv`, `flipped_tail_a2_windows.csv`. Sites: test-confirm-fresh.R:105,241; test-confirm.R:111; test-control.R:215; test-followup.R:423,443; test-evidence-records.R:13,27,344; test-flipped-evidence.R:89-90,104; test-plan-render.R:29,118,127,143,239,246,258,300,307,321,352 (11 here, the review said 12; recount in step 3); test-exofop.R:361; test-read-speed.R:233; test-ccd-slice.R:80. The `b-s110-test` sites (test-b110.R:172,481,675) are not on main: **left out, they belong to PR #27**. |
| 6 | Most committed plan CSVs are named by no test | **Confirmed** | 272 tracked `plans/**/*.csv` (266 at top level, 6 in `ccd_full_reads/` and `ccd_slice_reads/`); 247 of them are not named literally by any test file (`grep -F <name>.csv tests/testthat/*.R`). |
| 7 | BLS and search tests check period and SNR only | **Confirmed** | tests/testthat/test-bls.R:3-16 (period within 0.01, `snr > 10`, `names(res)`), test-search.R:20-37 (period within `inj_tolerance`, row counts, `names()`). `depth`, `duration`, `t0` (R/bls.R:46-49) are returned and never asserted. |
| 8 | `search_one()`'s `too_few_points` branch is never executed | **Confirmed** | R/search.R:43-45. `grep too_few_points tests R`: the string appears in tests only as a hand-written status value in tables (test-ccd-search.R:270,293,378; test-vetting.R:91), never as the output of `search_one()`. |
| 9 | `download_with_retry()` is always replaced by a test | **Confirmed** | R/fetch.R:84-100. Every use in tests/testthat is `local_override("download_with_retry", ...)` (test-fetch.R:40,53; test-other-years.R:385,399,405,410). Its status handling (200 ok; other code retry; error retry; message text) has no test. |

Nothing is already fixed and no finding is wrong. Two small corrections to the review: 146 skip sites, not about 135; 11
(not 12) `skip_if_not(file.exists(...))` sites in test-plan-render.R by this count.

## Constraint that shapes findings 1-3: what a code change would outdate

A change to a function a built target calls changes that target's hash, so `targets` marks it and everything downstream
outdated. Verified in this checkout:

- `reduce_cadences()` and `rows_finite()` are called by `fetch_reduce_star()` (R/fetch.R:161,163), which the targets
  `fetched` (_targets.R:131) and `control_fetched` (_targets.R:360) call, and by `other_years.R:240,242`. Editing either
  re-downloads or at least re-hashes every light curve and everything built from them.
- `normalise_lc()` / `prepare_lc()` / `prepare_binned()` feed `searched`, `flipped_searched`, `calibration`, the control,
  inspect, timing and confirm targets (R/search.R:25, vetting.R:40, calibrate.R:73,103, control.R:281, confirm.R:296,
  transit_timing.R:372, inspect.R:492, segment_compare.R:257,306, flipped_tail.R:35, confirm_fresh.R:129).
- R/forecast_history.R:11-16 names `fetch_reduce_star` as a root whose call graph is hashed into the committed forecast
  history's `code_hash`; so an edit to `reduce_cadences` would also move that hash (step 0 confirms whether
  tests/testthat/test-forecast-history.R compares it with a committed value).

So **findings 1 and 2 are not fixed by editing `reduce_cadences()` or `normalise_lc()`**.

## Design for findings 1-3: detect at the data boundary in a new function nothing existing calls

One new pure function, `check_cadences(cadences, cfg)`, in a **new file R/cadence_check.R** (no existing R file is edited),
one new target, one new settings stage. Existing code, existing targets and their hashes stay byte-identical.

**What it checks** (one outcome per rule: PASS, FAIL, or INDETERMINATE; the result is a table `rule, status, n_bad,
n_stars_bad, detail`; the function never returns a bare TRUE):

| Rule | Passes when |
|------|-------------|
| `columns` | `tic_id`, `time`, `flux`, `flux_err`, `quality` all present (else INDETERMINATE for the data rules: "absent columns are not skipped silently") |
| `types` | `time`, `flux`, `flux_err` numeric; `tic_id` and `quality` whole numbers (integer or whole doubles: the in-memory target holds doubles, the parquet integers) |
| `time_in_window` | every `time` is within `[cadence_check_btjd_lo, cadence_check_btjd_hi]` (catches a JD instead of a BTJD, seconds instead of days) |
| `flux_err_positive` | every `flux_err` is finite and strictly greater than 0 (finding 1) |
| `flux_positive` | every `flux` finite and greater than 0 (relative flux is divided by a positive median; `normalise_lc()` already aborts per segment on a bad median, so this is a cheap early statement) |
| `quality_zero` | every kept `quality` is 0 (the reduction's own contract) |
| `time_strictly_increasing` | within each star, `diff(time) > 0` for the table as ordered by the `cadences` target (finding 2: no ties, no repeats) |

INDETERMINATE (never PASS) when: the table has zero rows, a required column is absent, or a window setting is NA.
`check_cadences()` itself never aborts on bad data; the target aborts (`cli::cli_abort`) when any rule is not PASS, so a
failing or undecided check stops `tar_make()` visibly and is not stored as a result.

**The new target** (section "validation" of _targets.R, nothing depends on it):

```r
tar_target(cadences_check, assert_cadences(check_cadences(cadences, cfg_cadence_check)))
```

`cadences_check` is a **leaf**: no existing target takes it as an input. It is deliberately NOT an input of
`cadences_file` (that edit would change `cadences_file`'s command, outdate it, rewrite `data/cadences.parquet`
(128 MB) and outdate everything downstream, including the Hugging Face staging that reads it, _targets.R:538). Consequence,
stated plainly: **the check does not stop the parquet being written or uploaded in the same `tar_make()`**; it stops the
run (non-zero exit, a named error) and leaves no stored result. Gating the writer is Option B below and is an owner
decision, not part of this plan.

**New settings** (config.R, new stage `cadence_check`; `CONFIG_STAGES$fetch` and every other stage unchanged, as plan 0031
did with `confirm_fresh`): `cadence_check_btjd_lo`, `cadence_check_btjd_hi`, plus the shared key `sector` (so the stage
names the sector the window is for). `CFG_CADENCE_CHECK` and the target `cfg_cadence_check` follow the existing pattern.
The window values are hand entry, written as `# MANUAL: no source` with an issue, because the repository holds no
machine-readable sector window (the FITS `TSTART`/`TSTOP` are not stored, and reading them would mean editing
`read_qlp_fits`, which is the outdating change this plan avoids). Proposed values: the span of the held Sector 98 data
(3993.36 to 4045.864) widened by 1 day each side, so 3992 and 4047. Said honestly: because the bounds come from the held
data this rule cannot flag a small shift; it catches unit and time-system mistakes (a JD near 2459000, seconds) and
nothing finer. Owner question 1.

**What happens to data already held (measured read-only on 2026-11-16, main checkout's `data/cadences.parquet`, 9,908,365
rows, 821 stars, no file written; script in the session scratchpad):**

| Quantity | Measured | Trips a new guard? |
|----------|----------|--------------------|
| `flux_err` minimum | 0.000284 (the 0.0003 of the brief); 0 values <= 0; 0 non-finite | No |
| `flux` minimum | 0.357; 0 values <= 0 | No |
| `quality` | all 0 (0 non-zero) | No |
| time order | 0 stars with a non-increasing step; 0 duplicated `(tic_id, time)` pairs | No |
| `time` range | 3993.360 to 4045.864 | No (window set from it) |
| column types | `tic_id` integer, `time`/`flux`/`flux_err` double, `quality` integer | No |
| `control_cadences.parquet` | 11,228 rows, `flux_err` min 0.000795, 0 duplicated pairs; has `segment`, no `quality` | Not covered: different columns; out of scope (follow-up) |

So every guard passes on every held cadence, and the first `tar_make()` after the PR merges simply builds
`cadences_check` (a few seconds on the in-store `cadences` table). Fresh Sector 6 and 32 light curves (plan 0031) are not
in `cadences` and were **not measured here**; this plan does not apply the check to them.

**Finding 1 and 2 as stated in the review ask for the reduction and the normalisation to refuse the input.** That is
Option B (not taken now): add `flux_err > 0` to `reduce_cadences()` and `strictly = TRUE` to `normalise_lc()`. Cost: every
`fetched` and `control_fetched` branch re-runs (one download per sampled star and per control star, at about 0.6 s each
per plan 0031's timing, plus the reductions, and the 128 MB cadences table), `searched` and everything downstream is outdated, the forecast history's `code_hash` moves,
and the frozen results would have to be re-proven unchanged by hand. Benefit now: none for held data (it passes every
guard). Recommendation: take Option B only when a re-baseline is wanted for another reason; until then the detection
target carries the guarantee. Owner question 2.

## Finding 4: skips gate, with three outcomes and a committed allow-list

**Exit rule** of scripts/run_tests.R (the TOTALS line and exit 2 for usage stay exactly as they are):

| Exit | Meaning |
|------|---------|
| 0 PASS | no failure, no error, at least one pass, and **every skip is on the allow-list for this environment** |
| 1 FAIL | at least one failure or error (this wins over 3: a red test is decided) |
| 3 INDETERMINATE | no failure, but nothing passed, the run stopped, **or at least one skip that is not on the allow-list**, or the allow-list could not be read |

An unlisted skip is INDETERMINATE, not FAIL: the test could not decide, and that is the honest word
(`checks-must-distinguish-unknown`). A new line `SKIPS listed=<n> unlisted=<m>` is printed before the unchanged final
`TOTALS ...` line, followed by one line per unlisted skip (`UNLISTED SKIP <file>: <test>: <reason>`), so a CI log says
which skip decided it. The existing runner tests assert the TOTALS string exactly, so it is not edited.

**Allow-list**: `tests/expected_skips.csv`, committed, columns `file, reason_pattern, environment, why`:

- `file`: the test file name (`test-integrity.R`).
- `reason_pattern`: a regex matched against the skip message (testthat keeps it on the `expectation_skip` condition; the
  runner reads it from the un-flattened `test_dir()` result, because `as.data.frame()` drops it; step 0 is a probe that
  confirms this on the installed testthat, with a one-test directory).
- `environment`: `ci`, `local` or `any`. `ci` means the skip is expected only when `GITHUB_ACTIONS=true` (or
  `ASTRO_TEST_ENV=ci`); `local` only when not; `any` in both.
- `why`: one sentence, required.

**How CI and local runs differ**, concretely:

- CI has no `data/`, no `_targets/` store, no Chrome: skips that name those are `ci` entries (the two data tests of
  finding 3, the browser tests of test-dashboard-timing.R, and any test needing the store). Locally the same tests must
  run, so a local skip of a `ci`-only entry is unlisted: **a local run that skips the data tests is INDETERMINATE**,
  which is the point (the owner's checkout has the data; a skip means it vanished).
- A skip that fires only locally (for example a test needing a network service) is a `local` entry, and must not be
  quietly allowed in CI.
- A contributor without `data/` (the repo will be public) sets `ASTRO_TEST_ENV=ci` to be judged as CI; one line in
  README.qmd/README.md says so (step 7).
- The tests that never should skip (`skip_if_not_installed(...)` for packages the Nix shell holds, tracked-file checks) have
  no entry anywhere, so a skip there is INDETERMINATE in both.

**Building the initial list from evidence, not guesses** (step 6): run the suite with a new `--skips-report <csv>`
option that writes every skip (file, test, reason, environment) and changes no exit rule. Run it twice: here in this
worktree (it has no `data/` and no store: the same as CI, so it is the CI emulation) with `ASTRO_TEST_ENV=ci`, and in a
read-only run in the main checkout (which has the data) as the local reference. The allow-list is the union, each row
labelled by which run saw it. Because findings 5 and 3 first convert the tracked-file and data skips, the list shrinks
before it is written. The real CI is the last check: the first green CI run on the PR is the proof that the list is
complete, and its log is quoted in the dated note.

**Stale entries**: an entry that names a file that does not exist, an unknown environment or an empty `why` fails a unit
test (test 11). An entry that never fires is not an error (an environment-dependent skip may legitimately not fire), but
`--skips-report` prints entries that did not fire, informationally.

## Finding 5: a missing committed file is a FAIL, not a skip

For each site in the table of the confirmation (excluding test-b110.R, PR #27): replace
`skip_if_not(file.exists(p), ...)` by `expect_true(file.exists(p), info = "<path> is tracked by git and must be present")`
and continue only if it is (`req <- file.exists(p); expect_true(req); if (!req) return()`), so the missing file is
a failure and later lines do not error confusingly. Sites whose condition is not a tracked file stay skips (and will need
an allow-list row if they ever fire): test-integrity.R:45 and test-integer-ids.R:125 (data), test-read-speed.R:234
(`skip_if("run" %in% names(...), "already labelled")`, a state skip; today the committed file has no `run` column, so the
test runs). With finding 4 any remaining skip that fires is INDETERMINATE anyway; this finding is the stronger statement
that for a tracked file the answer is knowable, so the result is FAIL.

## Finding 6: one loop test over the committed plan tables

`plan_csv_problems(path)` is a small pure helper in `tests/testthat/helper-plan-csv.R` (a test helper, not package code:
nothing in `R/` changes). The loop test runs it over every tracked `plans/**/*.csv` (listed with `list.files(recursive =
TRUE)`: the directory holds only tracked files today; the test fails if it finds fewer than a committed floor of 272
files, so it can never silently loop over nothing).

**Universal invariants (checked on all 272; every one passes on the files held today, measured 2026-11-16):**

1. Parses with `read.csv`, with no warning (all 272 do).
2. At least one column and no duplicated column name (all pass).
3. No data row equal to the header (a doubled header from a bad append; 0 today).
4. At least one data row, except the three empty tables on a committed list inside the helper, each with its reason:
   `confirm_power.csv`, `forecast_drift.csv`, `transit_matches.csv` (0 data rows today; each is a legitimately empty result,
   named in its plan).

**Deliberately not universal** (these would be too loud): "no all-NA column" (22 of the 272 files have an all-NA column for a
legitimate reason: `note`, `reason`, `message`, `detail`, `usable_reason`, an undefined cutoff), and "verdict in
PASS/FAIL/INDETERMINATE" (the 27 files with a column named `verdict` use more than 12 different value sets, for example
RECOVERED / NOT RECOVERED, REFUTED, SUPPORTED, `inconclusive` / `systematic`).

**Per-family invariants, only where the family is clear (three families):**

| Family (file pattern) | Invariant |
|-----------------------|-----------|
| `ccd_search*_status.csv` (2 files: `status, n, share`) | `share == n / sum(n)` to 1e-9 and sums to 1 |
| `confirm*_cutoffs.csv` (3 files, same column set) | `verdict` is PASS, FAIL or INDETERMINATE; INDETERMINATE has a non-empty `reason`; a PASS or FAIL has a finite `cutoff_z` on an `overall` or class row that was decided |
| `confirm*_by_camera.csv`, `confirm*_power.csv` | `k <= n` and `n_pass <= n`; where `ci_lo`, `share`, `ci_hi` are all present, `ci_lo <= share <= ci_hi` |

A fourth family needs an owner decision on what it should satisfy; none is invented (the review's "share sums to 1" is
the first row; it applies to the status tables, not to the `share` columns of other files, which are shares of different
things, so they are not generalised).

## Findings 7, 8, 9

**7. More than the period.** Extend the injected-transit tests (a new `test_that` in test-bls.R and one in test-search.R;
the existing ones stay unchanged): with `synthetic_lc(depth = 2e-3)` (period 3.18, t0 3989.0, duration 0.08) the top
signal has `depth` within 20 % of 2e-3 (relative tolerance 0.2), `duration` within 50 % of 0.08 (the grid holds 0.08
exactly, tolerance 0.5 covers a neighbouring grid value of 0.05 or 0.12), and `t0` such that the distance of `t0` from
the nearest transit time `3989.0 + k * 3.18` is under one duration (a `t0` modulo period, so a BLS that reports any
transit of the series passes). Same three assertions on `search_one()`'s `signals`. The tolerances are stated in the test,
not derived from the output.

**8. `too_few_points`.** `search_one()` on a synthetic star of 30 cadences returns `search_status` `"too_few_points"`
and `signals` NULL, with `n_binned` NA (the branch at R/search.R:43-45). Plus the boundary: with settings
`seg_min_points = 1`, `seg_edge_trim_days = 0` and `min_binned_points` set to the exact number of binned points of a
known star, status is `ok`; one more, `too_few_points` (this pins `<` against `<=`).

**9. `download_with_retry()`.** Reuse the `mock_curl_sequence()` helper of test-ccd-search.R:4-19 (moved to a
`helper-` file so both tests use one copy; a test-only move). `list(503L, 200L)` returns `ok` TRUE, `bytes` equal to the
file size, `message` NA (one second of real wait at `Sys.sleep(i)`); `list(404L)` with `tries = 1` returns `ok` FALSE,
`message` "HTTP 404"; an error string (`"Could not resolve host"`) returns `ok` FALSE with that message; `tries = 3` with
three 503 returns FALSE after exactly three calls (the mock counts). Waits are the real ones (about 1 to 3 seconds in
all); no `base::Sys.sleep` mock, to keep the machinery small.

## Tests: each written first and seen red for a named planted fault

Method for every test (`verification-before-completion`): write the test, run it against the unchanged code (or the
unwritten function: it errors, recorded), then write the code, run green, then plant the named fault in a **scratch copy**
(never in the shipped file; restored and `cmp`'d), see the named failure, restore, see green, and record all of it in the
dated note. The plant for a code-changing item edits only the new file.

| # | Finding | Test | Planted fault (must go red) |
|---|---------|------|-----------------------------|
| 1 | 1 | `check_cadences()`: `flux_err = c(1, 0, -1)` gives `flux_err_positive` FAIL with `n_bad` 2; 1, 2, 3 passes | rule written `>= 0`; and rule written `is.finite()` only (today's behaviour) |
| 2 | 2 | `rbind(cad, cad)` ordered by `(tic_id, time)` gives `time_strictly_increasing` FAIL with `n_bad` = rows of `cad`; two different stars with interleaved clocks pass | `diff(time) < 0` instead of `<= 0`; the per-star grouping removed (the second star's first time is below the first star's last) |
| 3 | 3 | types: character `flux`, a fractional `tic_id`, a logical `quality` each give `types` FAIL | the type rule removed |
| 4 | 3 | window: `time + 2457000` (a JD) gives `time_in_window` FAIL; a value exactly on a bound passes | only the lower bound tested |
| 5 | 3 | `quality_zero`: one row with 32 FAILs; NA quality FAILs | rule removed |
| 6 | 3 | INDETERMINATE not PASS: zero rows, a missing column, an NA window setting each give INDETERMINATE (never PASS) | zero-row input returns PASS |
| 7 | 3 | on the held `data/cadences.parquet` (data-gated, a `ci` allow-list skip, runs locally): all rules PASS; the same table with one planted `flux_err` of 0 in a tempfile copy FAILs | a plant that changes no row (the copy not edited) must keep it PASS, proving the FAIL comes from the plant |
| 8 | 1-3 | wiring: `cadences_check` exists; its only upstream targets are `cadences` and `cfg_cadence_check`; no target lists it upstream (`tar_network`); the settings target contains exactly the stage's keys | `cadences_check` added as an input of `cadences_file` |
| 9 | 4 | runner: a listed skip with a pass exits 0; an unlisted skip exits 3 and prints `UNLISTED SKIP`; a failure plus an unlisted skip exits 1; an unreadable allow-list exits 3; a `ci` entry is ignored when `ASTRO_TEST_ENV=local` and used when `ci` | runner ignores the allow-list (exit 0 on the unlisted skip); runner treats every skip as listed; failure and indeterminate precedence swapped |
| 10 | 4 | the existing runner tests stay green (TOTALS string and exits 0/1/2/3 as today); only skip-with-pass cases change meaning and are updated in the same commit, each saying so | none (regression suite) |
| 11 | 4 | allow-list hygiene: every row names an existing test file, a valid environment and a non-empty `why`; no duplicate `(file, reason_pattern, environment)` | a row naming `test-nope.R`; an empty `why` |
| 12 | 5 | per site group: with the tracked file absent from a scratch copy of the tree, the converted test FAILs (not skips); present, it runs | rename `plans/claims_check.csv` in the scratch copy; rename `_targets.R` in the scratch copy; rename `plans/confirm_stats.csv` |
| 13 | 6 | `plan_csv_problems()` on synthetic files: a repeated header row, a duplicated column name, a header-only file not on the empty list, an unterminated quote (parse warning); the three families each with a planted violation (`share` not `n/sum(n)`; `verdict` "MAYBE"; `k > n`; `ci_lo > share`) | per case: the corresponding invariant removed from the helper |
| 14 | 6 | the loop itself: it visits at least 272 files and returns no problems on the committed tables | the floor of 272 raised to 273 (red); an invariant helper that returns no problems for anything (caught by the synthetic cases of test 13) |
| 15 | 7 | depth, duration and t0 as above, for `bls_search()` and `search_one()` | `depth` multiplied by 0.5 in the output tibble (R/bls.R:48, scratch copy); `t0` shifted by half a period; `duration` taken from the wrong grid index |
| 16 | 8 | `too_few_points` and its boundary | the early return at R/search.R:43-45 removed (BLS on an empty table errors); `<` changed to `<=` |
| 17 | 9 | `download_with_retry()` outcomes above | `== 200L` changed to `>= 200L` (404 counted ok); the retry loop reduced to one try (503 then 200 fails); the message text "HTTP" dropped |

## Verifying that no existing target went outdated (read only)

The main checkout is read only for this plan. Its `_targets/` store is used **without being opened for writing**:

1. In a scratch directory outside both checkouts, export origin/main (`git archive 06c3837`) and this branch's HEAD
   (`git archive HEAD`) into two separate trees.
2. In each tree: copy `_targets/meta/` from the main checkout (size checked with `du -sh` first; it holds the metadata
   only) and symlink `_targets/objects` and `data/` to the main checkout's (the stored objects and the file targets'
   `data/*.parquet`, read-only use). `data/` must be present because file targets are judged outdated when their file is
   absent, which would give a false answer from a bare clone.
3. In each tree run `targets::tar_outdated()` (it does not run any target and writes nothing to the store; the before
   and after checksums of `_targets/meta/meta` of the **main** checkout are recorded to show it was not touched).
4. **Pass criterion:** `outdated(branch)` equals `outdated(origin/main)` plus exactly `cadences_check` and
   `cfg_cadence_check`. Literal "none outdated" cannot be shown: plan 0031's note recorded that main's store never held
   plan 0030's 12 targets and 25 `signal_b_*` / `forecast_*` targets, which are outdated before and after; the set
   equality is the claim that can be made and tested. Also required: none of `fetched`, `control_fetched`, `cadences`,
   `cadences_file`, `searched`, `stacked` appears in the branch's outdated set unless it appears in origin/main's.
5. Plus plan 0031's stronger check: the commands and dependency lists of all targets of origin/main (via
   `targets::tar_manifest()` on each tree) are identical to the branch's, for every target except the two new ones; the
   `git diff --no-ext-diff origin/main --stat -- R/ config.R _targets.R` is recorded (the only changes: the new
   R/cadence_check.R, additions to config.R, additions to _targets.R); and `plans/forecast_s110.sha256` still matches
   `plans/forecast_s110.csv`.

(The code-diff against origin/main is **not** made a permanent test: the review found exactly that pattern vacuous after
a merge, item 19. The permanent guards are test 8, the forecast history's own code hash, and this one-time run recorded
in the dated note.)

## Sequence (one branch, one PR, separate commits; nothing is merged by the agent)

0. Probes: confirm testthat exposes the skip message on the un-flattened `test_dir()` result; read whether
   test-forecast-history.R compares the committed `code_hash` with a recomputed one (decides the wording only).
1. Tests 1-6, 8 red, then R/cadence_check.R, config stage, target; green; planted faults; commit.
2. Test 7 and the held-data check in the dated note; commit.
3. Finding 5 conversions with test 12; commit.
4. Findings 7, 8, 9 (tests 15-17); commit.
5. Finding 6 (tests 13-14); commit.
6. Finding 4 (tests 9-11): runner, `--skips-report`, the allow-list from the two reports; commit.
7. README line for `ASTRO_TEST_ENV`; the dated note (red runs, `tar_outdated()` result, first CI log); CHANGELOG entry;
   commit. Findings 5 and 3 before 4 so the allow-list is written from the shrunken set of real skips.

## Cost

No download, no `tar_make()` of any existing target. New work: a few seconds to build `cadences_check` on the 9.9 M-row
table; the test suite grows by the BLS and search tests (a few seconds each, they call astropy through reticulate like the
existing ones) and about 3 seconds of waiting in the download tests. The plan CSV loop reads 272 small files (the largest,
`plans/confirm_fresh_stats.csv`, about 5,000 rows).

## Out of scope: the 16 medium and low findings (follow-up plan)

10 `R/tables.R:83-85` stars/sampled mismatch abort untested, `setequal` ignores duplicates; 11 `R/sample.R:4-28`
`read_target_list` / `download_target_list` untested; 12 `R/transit_timing.R:157,368,375,417,426` aborts untested; 13
`R/confirm.R:170,476,493,505,516,564` error-message patterns too short; 14 `b110` aborts (branch `b-s110-test`, PR #27);
15 untested messages in `R/calibrate.R:64`, `signal_b.R:49`, `eb_vetting.R:132`, `control.R:55,67`, `flipped_params.R:14`,
`star_blob.R:137`; 16 all-NA BLS power; 17 `transit_events` with `n_in == 0`; 18 unseeded port and skip-if-server-fails in
test-duckdb-remote.R:104-116 and test-hf-verify.R:342-354; 19 test-confirm-fresh.R:529-535 diffs against origin/main
(vacuous after a merge: use a committed hash); 20 test-glossary.R:160-175 reads a local `_targets` store; 21 `tryCatch`
returning NA silently (artifact_publish.R:282, exofop.R:75, prereg_zip.R:65, flipped_probe.R:78); 22 `reduce_cadences`
with NA, negative or fractional `quality`; 23 bare `set.seed` instead of `withr::local_seed`; 24 tests restating config
literals; 25 schema snapshots record `names()` only, not `typeof`. Also left for later: `check_cadences()` for
`control_cadences` (different columns) and for Sectors 6 and 32 (not measured), and the `b110` skip sites of finding 5.

## Done when

- Tests 1-17 seen red for the named fault and green; the existing suite green under the new runner on both a CI-like
  tree (this worktree, `ASTRO_TEST_ENV=ci`) and the main checkout (read only run).
- `tar_outdated()` set equality and the manifest comparison recorded; frozen hash unchanged.
- The first CI run on the PR is green under the new exit rule (the allow-list is complete), its log quoted.
- No file in R/ other than the new R/cadence_check.R is changed; `R/fetch.R`, `R/bin.R`, `R/search.R`, `R/bls.R`
  untouched (the bls and search plants are in scratch copies).

## Limits

- `check_cadences()` detects; it does not repair or drop rows, and does not stop the parquet being written (Option B).
- The time window comes from the held data and catches gross errors only.
- The skip allow-list is as good as the two reports it is built from; a skip that fires in neither run today is invisible
  until it fires, then is INDETERMINATE (that is the intended direction of the error).
- The loop test checks structure and three families, not meaning; 247 tables stay un-named by any test beyond the four
  universal invariants.
- No claim about signal B; nothing here changes a result.

## Questions for the owner

1. The Sector 98 time window: accept hand-typed bounds 3992 and 4047 (the held span widened by a day; `# MANUAL: no
   source`, issue to be opened), or prefer reading `TSTART`/`TSTOP` from the FITS header (needs editing the reader, which
   outdates the downloads)? The held span is 52.5 days, long for one TESS sector; stated as measured, not interpreted.
2. Option B (refusing `flux_err <= 0` and tied times inside `reduce_cadences()` / `normalise_lc()`): defer until a
   re-baseline is wanted (recommended), or schedule the re-baseline now and accept that every download and every built
   result is outdated and the forecast history's code hash moves?
3. Should `cadences_file` (the parquet writer and the upload that follows) be gated on `cadences_check`? It is a one-line
   change that outdates the parquet and the Hugging Face staging; not done here.
4. Local runs without `data/`: judged as CI with `ASTRO_TEST_ENV=ci` (proposed), or a separate `--no-data` flag?
5. Number for the GitHub issue to cite in the title and CHANGELOG (none exists for this review yet).

## Review

Not yet reviewed. To be reviewed by a stronger model before the first code commit.

## Dated notes

Nothing above this heading is edited. Each note is dated and only appended.

### 2026-11-16: Revision after review round 1 (review at 0eef186; F1-F9 and the five owner questions answered)

Written before any code or test. Where this table and the plan above differ, **this table governs**; the sections above are
not edited. The review found the plan ready to build after these changes.

| Ref | Change | Effect on the plan above |
|-----|--------|--------------------------|
| F1 | The time window is dropped. Its source is the MIT orbit table of plan 0033 (Sector 98 is about BTJD 3988.50 to 4045.91), which does not exist in the repository yet; the typed bounds 3992 and 4047 would fail real cadences and the synthetic light curve of helper-load.R:14 (starts 3988.5), and shipping the rule as INDETERMINATE would abort the target. | Rule `time_in_window`, settings `cadence_check_btjd_lo` and `cadence_check_btjd_hi`, the stage `cadence_check`, the target `cfg_cadence_check` and test 4 are **not built**. `check_cadences(cadences)` takes one argument. The target is `tar_target(cadences_check, assert_cadences(check_cadences(cadences)))`: its only upstream target is `cadences`. config.R and `CONFIG_STAGES` are not touched. The rule is a recorded follow-up: add it once plan 0033's `faq_orbit_times` exists, keyed by `cfg_fetch$sector`. |
| F2 | Every family invariant of finding 6 is measured on the committed files before it is written. | The measured results and the invariants that follow are appended as a dated note before the helper is written. Known already: `plans/confirm_cutoffs.csv` rows of class_1 and class_2 have verdict NA (a verdict is required on `overall` rows only); the three `confirm*_cutoffs.csv` headers have 31, 44 and 36 columns (not one column set); `confirm_by_camera.csv` has k NA (so `k <= n` only where k is present). The "three families" table above is superseded by what the note records. |
| F3 | Step 1 must update `tests/testthat/_snaps/config-deps.md` for a new stage. | Moot: with F1 no config key and no stage is added, so no snapshot changes. If `tests/testthat/_snaps/config-deps.md` shows a diff after the build, that is a defect to explain. |
| F4 | The scratch trees must not symlink main's `_targets/objects` or `data/` (`data/` holds write paths, `crewlogs/` and `metrics/`). | Clones with `cp -cRp` (APFS copy-on-write) into `.scratch/` of this worktree. Count, size and newest mtime of main's `_targets/objects` and `data/` are recorded before and after. Pass criterion changed (also by F1): `outdated(branch)` equals `outdated(origin/main)` plus exactly `cadences_check`. The verdict is INDETERMINATE if any protected target (`fetched`, `control_fetched`, `cadences`, `cadences_file`, `searched`, `stacked`) is already outdated in the origin/main baseline. |
| F5 | Runner hardening. | `--expected-skips <path>` (default `tests/expected_skips.csv`; the option with no path is exit 2). An unknown `ASTRO_TEST_ENV` value is exit 2. A `reason_pattern` that matches everything (`.*`, `.`, empty, or any pattern that matches the probe strings "" and "x") is rejected by the hygiene test (test 11) and by the runner (exit 3, allow-list unusable). The resolved environment is printed on the SKIPS line: `SKIPS listed=<n> unlisted=<m> env=<ci|local>`. Probe done 2026-11-16: testthat 3.3.2 keeps the skip text on `test_dir()` results as `expectation_skip` conditions whose message is `Reason: <text>`; the pattern is matched against that message, unanchored. |
| F6 | Test 15 asserts the duration grid value exactly. | The duration of the top signal equals 0.08 (`CONFIG$bls_durations[3]`) to 1e-9; planted faults: index 1 (0.03) and index 5 (0.2). The 50 % tolerance is dropped. |
| F7 | `Sys.sleep(i)` runs after every failed try including the last (R/fetch.R:97). | The cost line is corrected: three 503 replies sleep 1 + 2 + 3 = 6 s, 503 then 200 sleeps 1 s; about 9 s over the download tests if real. **R/fetch.R is not edited**: the tests shadow `Sys.sleep` in the global environment (`local_override`, restored on exit), record the waits, and assert them (1, 2, 3), so the real sleep is never paid and the sleep rule is pinned. |
| F8 | The skip allow-list is also seeded from a static list of skip sites and reasons, not only from two reports. | Step 6 starts from a `grep` inventory of every skip call and its reason text; it includes the "no origin/main in this checkout" skip (test-confirm-fresh.R:533) and the server-start skips (test-duckdb-remote.R:116, test-hf-verify.R:354). The two reports then confirm, and any report-only row is labelled so. |
| F9 | The CSV loop must not depend on a typed count. | List with `git ls-files plans` where git is present (else `list.files`); assert at least one file and that named sentinel files are in the list (`plans/forecast_s110.csv`, `plans/claims_check.csv`, `plans/confirm_stats.csv`); no typed 272. Test 14's planted fault becomes: a sentinel name that does not exist. |
| Note | test-plan-render.R skip count | Recounted with a grep that does not stop at the first closing bracket: 11 `skip_if_not(...file.exists...)` lines (29, 118, 127, 143, 239, 246, 258, 300, 307, 321, 352); the reviewer's single-line pattern `skip_if_not(file.exists(` finds 5 because six use `all(file.exists(...))`. 11 confirmed; all are converted. |

Adopted answers to the owner questions: Q1 ship without the window rule and reuse plan 0033's parser later; Q2 Option B
deferred (a re-baseline is wanted for another reason first); Q3 `cadences_file` is not gated now (a failing
`cadences_check` stops the run and leaves no stored result, but does not stop the parquet being written in the same
`tar_make()`; recorded in the PR body); Q4 `ASTRO_TEST_ENV=ci` is the one mechanism, validated; Q5 no issue exists: the PR
body says "Refs: none" and lists the deferred items (window rule after plan 0033, Option B, gating `cadences_file`, the 16
medium and low findings).

Tests renumbered: test 4 is dropped; test 6 loses the NA-window case; test 7 no longer states a time range; test 8's
"settings target exactly the stage's keys" is replaced by "no `cfg_cadence_check` target exists and `config.R` is
byte-identical to origin/main". The scratch directory `.scratch/` is not added to `.git/info/exclude`: the shared git
directory belongs to the main checkout, which this dispatch may not write; files are staged by explicit path instead.

### 2026-11-16: step 1, findings 1 and 2 (and the type, quality and INDETERMINATE rules of 3): `check_cadences()` and the leaf target

Probe (step 0): testthat 3.3.2 keeps skip text on `test_dir()` results as `expectation_skip` conditions
(`conditionMessage` = `Reason: <text>`); `as.data.frame()` drops it, so the runner will read the un-flattened result.

Built: `R/cadence_check.R` (new; `check_cadences(cadences)`, `assert_cadences(result)`), the leaf target `cadences_check` in
`_targets.R` (after `cadences_file`), `tests/testthat/test-cadence-check.R`. No config key, no stage, no existing R file touched.

Red run before the code (command `Rscript --vanilla scripts/run_tests.R cadence-check`, in the project's nix shell):
`TOTALS failed=2 error=9 skipped=1 passed=5`, EXIT=1; nine `Error in check_cadences(...): could not find function
"check_cadences"` (test-cadence-check.R:20, 33, 51, 61, 80, 88, 107, 117, 137) and the wiring test
(test-cadence-check.R:166, `"cadences_check" %in% net$vertices$name` FALSE). Green after the code: `TOTALS failed=0 error=0
skipped=1 passed=46`, EXIT=0 (the one skip is the data-gated test 7, which needs `data/cadences.parquet`; see step 2).
One test of mine was wrong at first (n_stars_bad of rows 2 and 3, both star 1, is 1, not 2) and was corrected, not the code.

Planted faults, each in a scratch copy of the tree under `.scratch/` (removed afterwards; the shipped files untouched), each seen red:

| Plant (scratch copy) | Result |
|----------------------|--------|
| `d$flux_err > 0` written `>= 0` | failed=2: test-cadence-check.R:35 (`n_bad` expected 2L) and :137 (`assert_cadences` did not abort) |
| `flux_err` rule written `!is.finite()` only (today's behaviour) | failed=4: :34 (status "FAIL" expected), :35, :36, :137 |
| time rule `step <= 0` written `step < 0` | failed=4: :62, :63, :64 (tied times pass), :82 |
| per-star grouping removed (`same <- rep(TRUE, n - 1L)`) | failed=4 error=1: :25, :26, :27, :66 (interleaved clocks of two stars now fail), :80 |
| type rule removed (`if (TRUE)`) | failed=3: :88 (character flux), :91 (fractional tic_id), :94 (logical quality) |
| quality rule removed | failed=3: :108, :109, :112 |
| zero-row input allowed to PASS (`n == 0L` test removed) | failed=2: :118, :120 |
| `cadences_check` added as an input of `cadences_file` (`{cadences_check; cadences}`) | failed=1: :168 (`edges$to[edges$from == "cadences_check"]` not empty) |

The data-gated test 7 is run in step 2. `r_code_check.sh R/`: the new file raised one jarl hint (`!(x > y)`), fixed
(`step <= 0`, NA steps counted bad by an explicit `is.na` line); the remaining findings (1 ast-grep error in R/prereg_zip.R:172, 20 warnings,
all in files this plan does not touch) were there before. `parse("_targets.R")` succeeds.

### 2026-11-16: step 2, test 7 on the held data

`data/` was cloned from the main checkout with `cp -cRp` (APFS copy-on-write; the main checkout is not written) into this
worktree's gitignored `data/`, so this worktree is a "local" environment with data. `Rscript --vanilla scripts/run_tests.R
cadence-check`: `TOTALS failed=0 error=0 skipped=0 passed=50`, EXIT=0: every rule is PASS on the held
`data/cadences.parquet` (9,908,365 rows), and one planted `flux_err` of 0 in an in-memory copy gives `flux_err_positive` FAIL
with `n_bad` 1. Planted faults (scratch copy with `data/` cloned in, files removed afterwards): rule written `>= 0` gives
failed=4 including test-cadence-check.R:153 and :154 (the planted 0 is no longer caught); the plant line removed from the test copy
(an unedited copy) gives failed=2, :153 and :154 (the FAIL expectations go red), so the FAIL in the real test comes from the plant.

### 2026-11-16: step 3, finding 5: a missing committed file fails

New `tests/testthat/helper-tracked-files.R` (`expect_tracked(paths)`: one failed expectation naming the missing files; returns
TRUE when all are present, so a test continues only if its input exists) and `tests/testthat/test-tracked-files.R` (the helper's
own behaviour on a throwaway test file, and a guard that no test skips on the existence of a tracked file; the allowed skips name
things git does not track: the Chrome binary, the `_targets` store, `data/`, a built artifact or `_site`; test-b110.R is exempt
because it belongs to PR #27). Converted: 27 skip lines: the 15 lines of the plan's 13 sites (confirm-fresh 2, confirm 1, control 1, followup 2, evidence-records 3,
flipped-evidence 3, exofop 1, read-speed 1, ccd-slice 1), the 11 of test-plan-render.R, and test-archive.R:8 (`scripts/archive/` is a tracked
directory; found by the guard, not in the plan's table). Not converted, because git does not track what they test: test-dashboard-timing.R:82 (Chrome), test-glossary.R:162
(the `_targets` store), test-integrity.R:45 (`data/stars.parquet`), test-dashboard-artifact.R:244 (a built artifact),
test-dashboard-checks.R:157 (`_site`), the data test of test-cadence-check.R, test-integer-ids.R:125 (data): these stay skips
and go on the allow-list in step 6.

Red runs, before the conversion (a tracked file moved away in a scratch copy of the tree; the unconverted tests SKIP and the
run exits 0, which is the defect): claims_check.csv gone: `TOTALS failed=0 error=0 skipped=2 passed=85`, exit 0 (test-evidence-records.R:13, :27);
confirm_stats.csv gone: skipped=1, exit 0 (test-confirm-fresh.R:105); transit_times.csv gone: skipped=1, exit 0
(test-plan-render.R:245); exofop_urls.csv gone: skipped=1, exit 0 (test-exofop.R:361); hf_read_speed.csv gone: skipped=1, exit 0
(test-read-speed.R:233); flipped_tail_a2_windows.csv gone: skipped=1, exit 0 (test-flipped-evidence.R:90);
inspect_six_verdicts.csv gone: skipped=1, exit 0 (test-followup.R:423); ccd_slice_training_labels.csv gone: skipped=1 (test-ccd-slice.R:80),
the rest failures of other tests. (`_targets.R` gone was not captured before the conversion: the first attempt's filter was
not shell-quoted; it is captured after.)

After the conversion, same plants, all FAIL and exit 1, none skip: claims_check.csv: `failed=2 skipped=0` (test-evidence-records.R:13, :27);
`_targets.R`: `failed=3 skipped=0` (test-confirm.R:111, test-control.R:215, test-followup.R:443); confirm_stats.csv: failed=1
(test-confirm-fresh.R:105); transit_times.csv: failed=1 error=1 (test-plan-render.R:245, then the CSV read at :249: the helper
continues, so the error follows the failure); exofop_urls.csv: failed=1 (test-exofop.R:362); hf_read_speed.csv: failed=1
(test-read-speed.R:233); ccd_slice_training_labels.csv: failed=2 error=2 (test-ccd-slice.R:80 and other tests of the file);
flipped_tail_a2_windows.csv: failed=1 (test-flipped-evidence.R:89); inspect_six_verdicts.csv: failed=1 (test-followup.R:423);
`scripts/archive/` moved away: failed=93 error=1, first test-archive.R:13 (`all(ok)` not TRUE). Faults for the new tests:
a skip on a tracked file put back in test-control.R gives guard failure test-tracked-files.R:48; a skip put back in test-archive.R,
the same; the helper made blind (`ok <- rep(TRUE, ...)`) gives test-tracked-files.R:20 (`sum(missing$failed)` is 2, expected 1: the
lines meant not to run ran). A first version of that plant gave the SAME count as the real helper (one failing line after the
return, so the plant's extra failure equalled the real one); the test now has two such lines, so the plant is distinguished. The
guard's first run also failed on the unplanned tree (it found test-archive.R:8, test-dashboard-checks.R:157 and my own data test),
which is how the archive site was found.
Green after: `Rscript --vanilla scripts/run_tests.R 'tracked-files|^confirm|control|followup|evidence-records|flipped-evidence|exofop|read-speed|ccd-slice|plan-render|archive'`:
`TOTALS failed=0 error=0 skipped=0 passed=9538`, EXIT=0 (this tree has `data/`).

### 2026-11-16: step 4, findings 7, 8 and 9

Built: `tests/testthat/helper-bls-checks.R` (`expect_injected_signal()`), a new test in test-bls.R and two in test-search.R (the
existing tests are unchanged), `tests/testthat/test-download-retry.R`, and `mock_curl_sequence()` moved verbatim from
test-ccd-search.R to `tests/testthat/helper-curl-mock.R` (a test-only move; test-ccd-search.R and the new test share one copy). No file
of R/ is edited. Green: `Rscript --vanilla scripts/run_tests.R '^bls|^search|download-retry|ccd-search|^fetch'`:
`TOTALS failed=0 error=0 skipped=0 passed=267`, EXIT=0.

**Deviation from review F6 (stated, measured).** F6 asked for the duration to equal the grid value 0.08 exactly. Measured on the
synthetic star, both in `bls_search()` and in `search_one()`: the top signal's duration is **0.081**, not 0.08: astropy's fast
method rounds a grid duration to its own bin width. The assertion is therefore `abs(duration - 0.08) < 0.005` (the grid
neighbours 0.05 and 0.12 are 0.03 and 0.04 away, so a wrong grid index is still caught; the two plants below are index 1 and index 5).
Other measured values behind the tolerances: depth 0.00207 and 0.00206 against 0.002; t0 0.0005 and 0.0003 d from a transit time;
the synthetic star bins to 7269 points with the default segmentation and 6440 with `seg_min_points = 1`, `seg_edge_trim_days = 0`
(the boundary test computes its own count with `prepare_binned()`, the function `search_one()` calls).

Planted faults, each in a scratch copy (files of R/ in the scratch copy only), each seen red:

| Plant | Result |
|-------|--------|
| `depth` multiplied by 0.5 (R/bls.R) | failed=2: test-bls.R:54 and test-search.R:49, `abs(sig$depth - depth)/depth < 0.2` |
| `t0` shifted by half a period | failed=2: same lines, `min(off, period - off) < duration` |
| duration from grid index 1 (0.03) | failed=2: same lines, `abs(sig$duration - duration) < 0.005` |
| duration from grid index 5 (0.2) | failed=2: same |
| the early return of `too_few_points` removed (`if (FALSE)`) | failed=2 error=1: test-search.R:60 errors in BLS (`baseline must be one finite number > 0`), :85 and :86 (30 cadences were searched; above-boundary not `too_few_points`) |
| `<` written `<=` at the boundary | failed=2: test-search.R:81, :82 (a star of exactly `min_binned_points` is refused) |
| `== 200L` written `>= 200L` | failed=12: test-download-retry.R:26 ff. (a 404 counted ok; a 503 counted ok) |
| retry loop reduced to one try | failed=11: :25 ff. (503 then 200 fails; `calls$n` 1 not 2) |
| message text "HTTP" dropped | failed=2: test-download-retry.R:47, :72 |
| wait made constant (`Sys.sleep(1)`) | failed=2: :60 (`c(1, 2)`), :75 (`c(1, 2, 3)`) |

Cost line corrected (review F7): the real waits would be 12 s over the five download tests (1 + 0 + 1 + (1 + 2 + 1) + 6); the tests shadow
`Sys.sleep` in the global environment (restored on exit) and pay none of it.

### 2026-11-16: step 5, finding 6: one loop test over the committed plan tables (F2 and F9 applied)

Measured first, on the committed files (this worktree at the step-4 commit; `git ls-files plans`: 301 files, 272 CSVs), before the
helper was written: `ccd_search_status.csv` and `ccd_search_smoke_status.csv` have 1 row each, share = n / sum(n) with error 0 and
shares summing to 1. The three `confirm*_cutoffs.csv` have 31, 44 and 36 columns; every non-NA verdict is PASS or INDETERMINATE; the only
INDETERMINATE row (confirm_cutoffs.csv, scope overall) has a reason; every PASS row has a finite `cutoff_z`; the class_1..3 rows of
confirm_cutoffs.csv have verdict NA (so a verdict is required on `overall` rows only, as the review said). `confirm_by_camera.csv` has k
NA in all 7 rows (so `k <= n` applies only where k is present); the other by_camera and power tables have 0 violations of `k <= n`,
`n_pass <= n` and `ci_lo <= share <= ci_hi` (and `ci_*` is NA in all of confirm_by_camera.csv). Three tables have 0 data rows:
confirm_power.csv, forecast_drift.csv, transit_matches.csv (the list in the helper). The family table of the plan above is replaced by the
one in the header comment of `tests/testthat/helper-plan-csv.R`.

Built: `tests/testthat/helper-plan-csv.R` (`plan_csv_problems()`), `tests/testthat/test-plan-csvs.R` (synthetic cases for each invariant
and each family, and the loop over every tracked table: listed with `git ls-files plans` where git works, else `list.files`; the
floor is "at least one table" plus named sentinels, not a typed 272, per review F9). Green: `TOTALS failed=0 error=0 skipped=0 passed=26`, EXIT=0
(the loop saw all 272 tables and found no problem).

Planted faults (scratch copies), each red: header-repeat check removed: test-plan-csvs.R:19; duplicate-name check removed: :24; empty-table
check removed: :28; parse-warning check removed: :35 (a first version of that test accepted "no data rows" as an alternative message and so did
not go red; the regex now demands "parse warning"); share rule removed: :42, :44; verdict-word rule removed: :55; `k <= n` removed: :73; CI
order removed: :77; helper made to return no problems at all: failed=12 across :19, :24, :42, :44, :55, :57, :59, :61, :63, :73 and more;
a sentinel that does not exist: :93; a doubled header appended to the committed confirm_power.csv in a scratch copy: :96 (the loop);
the header cell `share` of the committed ccd_search_status.csv renamed in a scratch copy: :96.
(The test-file line numbers above for plants from the share rule onward, :42 to :93, are those of the file before the one-line fix of the
unterminated-quote test; in the committed file they are one lower. The three real-table plants :96 are of the committed file.)

### 2026-11-16: step 6, finding 4: skips gate (F5 and F8 applied)

Runner `scripts/run_tests.R`: options `--expected-skips <csv>` (default `tests/expected_skips.csv`; with no path: exit 2) and `--skips-report <csv>`
(file, test, reason, environment, listed; prints `UNUSED ALLOW-LIST ENTRY` lines; changes no exit status); environment from `ASTRO_TEST_ENV`
(`ci` or `local`; any other value exit 2), else `GITHUB_ACTIONS=true` is `ci`, else `local`; the line `SKIPS listed=<n> unlisted=<m> env=<e>` and one
`UNLISTED SKIP <file>: <test>: <reason>` per unlisted skip are printed before the unchanged final `TOTALS` line. Exit: 1 on a failure or error
(wins), else 3 when nothing passed, a skip is unlisted, or the allow-list is unusable (missing, wrong columns, a bad environment, an empty
why, an invalid regex, or a catch-all `reason_pattern`: one that matches the empty string or both "x" and an unrelated probe text), else 0.
The skip text is read from the un-flattened `test_dir()` result (step 0 probe). New tests: 9 `test_that` blocks in test-run-tests.R
(tests 9 and 10; the eight existing ones are unchanged and pass: no existing runner test contained a skip together with a pass, so none changed
meaning) and `tests/testthat/test-expected-skips.R` (test 11).

Red run before the runner change (the new runner tests against the old runner, which treats `--expected-skips` as an unknown option):
`Rscript --vanilla scripts/run_tests.R '^run-tests$'`: `TOTALS failed=32 error=1 skipped=0 passed=36`, EXIT=1 (first failure test-run-tests.R:139, the
listed-skip case, `r$status` 2 where 0 was expected). Green after: `failed=0 error=0 skipped=0 passed=76`, EXIT=0.

Planted faults in a scratch copy of the runner, each red: the exit rule ignoring unlisted skips (`passed < 1` only): failed=12 (test-run-tests.R:147, :164, :167,
:175, :180, :189, :199, :210 ...); every skip counted as listed: failed=8 (:147, :148, :149, :158, :175, :180, :189, :199); failure and indeterminate
precedence swapped: failed=2 (:87 and :157); an unusable allow-list ignored: failed=7 (:164, :167, :210 x3, :214, :216); the environment ignored: failed=3
(:175, :180, :199); catch-all patterns accepted: failed=6 (:210, :211 x3); an unknown ASTRO_TEST_ENV accepted: failed=2 (:201, :202); a pattern not bound to its
file: failed=1 (:189); GITHUB_ACTIONS ignored: failed=2 (:196, :197); an empty why accepted: failed=1 (:216). Allow-list hygiene (test 11), planted in a
scratch copy of the CSV: a row naming `test-nope.R`, an empty why, a catch-all `.*`, an environment `everywhere`: each failed=1 at test-expected-skips.R:44; the
hygiene function blinded to missing files: failed=1 at :51.

The allow-list `tests/expected_skips.csv` (11 rows) was built from evidence, not guesses. Static inventory (grep of every skip call in tests/testthat,
excluding the 44 `skip_if_not_installed()` of packages the Nix shell holds, which have no row): the data and store skips, the browser skips, the
origin/main skips, the built-output skips, the two server-start skips (F8) and the tool-availability skips (`node`, `python3`, `zip`, `git`, `bash`, `curl`,
astropy), which have NO row: the Nix shell has the tools, and a missing tool is a defect to see. Then two real runs of the whole suite with
`--skips-report`: (1) a "local" run in this worktree, with `data/` and `_targets/` cloned (`cp -cRp`) from the main checkout (deviation: the plan said a
read-only run in the main checkout; cloning gives the same data and store and writes nothing there): `TOTALS failed=2 error=0 skipped=2 passed=15397`
with 2 unlisted skips (the unbuilt dashboard artifact and `_site`; the 2 failures were the empty allow-list and the README block, both then fixed);
(2) a CI-like run in a `git clone` of this worktree under `.scratch/` (no `data/`, no store, no `origin/main` ref, files synced from the worktree),
`ASTRO_TEST_ENV=ci --all`: 8 skips, all unlisted at that moment (`TOTALS failed=2 error=0 skipped=8 passed=15360`): test-cadence-check data, the
confirm-fresh origin/main check, the unbuilt dashboard artifact and `_site`, forecast-history test 11, the glossary store, and the two `tar_make()` data
tests. The 11 rows are the union of those, the Chrome row (static: dashboard-timing's browser tests; this machine has Chrome so the run did not skip them),
and the two server-start rows. README.qmd and README.md say how a contributor without `data/` runs (`ASTRO_TEST_ENV=ci`); the README structure block
counts were updated.

### 2026-11-16: step 7, the `tar_outdated()` comparison (F4 applied), and the unchanged-code checks

Two trees under `.scratch/` of this worktree: `tree_main` is `git archive 06c3837` (origin/main) and `tree_branch` is `git archive HEAD` (the commit
that finished step 6). Into each, main's `_targets/` and `data/` were CLONED with `cp -cRp` (APFS copy-on-write; no symlinks), so nothing can write
back to the main checkout. Main's `_targets/objects` and `data/` before and after the whole comparison:

| | files | bytes | newest mtime |
|---|---|---|---|
| `_targets/objects`, before | 3408 | 1006082831 | 2026-11-08 20:15:13 |
| `_targets/objects`, after | 3408 | 1006082831 | 2026-11-08 20:15:13 |
| `data/`, before | 2928 | 6544561118 | 2026-11-15 18:20:46 |
| `data/`, after | 2928 | 6544561118 | 2026-11-15 18:20:46 |

`shasum` of `_targets/meta/meta` of the main checkout before and after: `41e9d73379e7aa5a1989a837125842c56a9bb97e` both; `git status --short` in the main
checkout is empty. In each tree, `targets::tar_manifest()`, `tar_network(outdated = FALSE)` and `tar_outdated()` (they run no target) gave: origin/main 300 targets,
131 outdated; branch 301 targets, 132 outdated. **Set difference: `outdated(branch)` minus `outdated(origin/main)` is exactly `cadences_check`; the reverse
difference is empty.** None of `fetched`, `control_fetched`, `cadences`, `cadences_file`, `searched`, `stacked` is outdated in either tree, so the criterion is
decided (not INDETERMINATE: no protected target was outdated in the baseline). The manifests (name and command) differ by one line, the new target
`cadences_check`, command `assert_cadences(check_cadences(cadences))`; the dependency edges differ by one, `cadences -> cadences_check`. (Which 131 targets are outdated in the
baseline was not examined here: the comparison needs only that the two sets agree.)
`git diff --no-ext-diff --name-status origin/main -- R` is one line, `A R/cadence_check.R`; `config.R` is unchanged; `_targets.R` has 5 added lines;
`plans/forecast_s110.csv` still hashes to the value in `plans/forecast_s110.sha256` (`f49544e0...a4bca`).

### 2026-11-16: final verification of the branch

Foreground, in the project's nix shell, in this worktree (a "local" environment: `data/` and `_targets/` cloned from main with `cp -cRp`; no `ASTRO_TEST_ENV`),
`Rscript --vanilla scripts/run_tests.R` at commit 0c20d9d (the command of the dispatch, with `$?` escaped so that EXIT is the runner's own status):
`SKIPS listed=2 unlisted=0 env=local`, `TOTALS failed=0 error=0 skipped=2 passed=15399`, `EXIT=0` (the two skips are the unbuilt dashboard artifact and `_site`, listed as `any`).
CI-like run, in a fresh `git clone` of the same commit under `.scratch/` (no `data/`, no store, no `origin/main` ref), `ASTRO_TEST_ENV=ci Rscript --vanilla
scripts/run_tests.R --all`: `SKIPS listed=8 unlisted=0 env=ci`, `TOTALS failed=0 error=0 skipped=8 passed=15362`, `EXIT=0`; the allow-list rows that did not fire there were printed as
unused (dashboard-timing's Chrome row: this machine has Chrome; the two server-start rows). Local run without the data would have been exit 3 by design; the first
earlier local run (before the allow-list was filled) was `failed=2 skipped=2`, exit 1 (empty allow-list, README block), then fixed.
The first real CI run on the pull request is the last check that the allow-list is complete for GitHub's runner; its result is in the pull request.
Not done: the `.scratch/` clones could not be removed by the agent (the permission system denied `rm -rf` of the four directories); they are untracked and
were never staged. The clones of main's data and store at this worktree's `data/` and `_targets/` are gitignored and left in place.
