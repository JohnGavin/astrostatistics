# 0028: request plan for one re-download of the pre-registered record's file (Zenodo 23175179)

Written and committed before the request (2026-11-11, branch `s110-exofop`). The project rule is that no network request is
made without a committed request plan. Owner "go" 2026-11-11 (ISSUES.md #34 and #30). No request has been made for this
plan yet.

## Why

The pre-registration record (Zenodo 23175179, "A Pre-registered TESS Sector 110 Test of Two Transit-like Signals in TIC
4206066") holds `tic4206066_S110_prereg_final.zip`, whose `ephemeris_final.json` was read once for signal A. The code
(`fetch_prereg_ephemeris()`, R/prereg.R) downloaded the ZIP to a temporary file and deleted it after reading A, so two
things were never read:

1. **Their signal B transit times** (#34). `R/prereg_b.R` can parse them, but it needs the file.
2. **Whether the file states an uncertainty** for the period, the reference time or the epochs (#30). Until it is known,
   their times are scored as point forecasts (absolute error, no PIT).

## The request: one GET

- **One download of one file**: `https://zenodo.org/api/records/23175179/files/tic4206066_S110_prereg_final.zip/content`
  (the record's own address for its file, in the form plan 0011's amendment of 2026-11-05 recorded for the record's README
  and `SHA256SUMS.txt`, which answered HTTP 200). The address is built by `prereg_zip_url()` from `prereg_record_url` and
  `prereg_file_key` in config.R. **No metadata request** is made (the older code made one, to find the file's address); the
  file's size and md5 are checked afterwards against values recorded earlier (below).
- By committed code (R/prereg_zip.R, the target `prereg_zip_file`), tested before the request
  (tests/testthat/test-prereg-zip.R): one attempt, no retries; refused above `prereg_zip_max_bytes` (30 MB; the record
  listed the file at 13,824,518 bytes); a failure writes a `.failed` marker and is not repeated.
- **Kept, never deleted:** the file is saved as `data/prereg/tic4206066_S110_prereg_final.zip` (gitignored data tree) and
  every later run reads that copy. The code never deletes it. Its sha256, md5, size and fetch time are written to
  `plans/run_log.csv` (stage `prereg`, step `fetch:prereg_zip http:<code> sha256:<hash> md5:<hash>`).
- No account, no key, no cookies. Made once.

## What is compared (recorded before the request)

- Size the record listed on 2026-11-05: **13,824,518 bytes** (plan 0011, amendment of that date). Home: `prereg_zip_expected_bytes`.
- md5 recorded on 2026-11-10 by the older fetch, after it had checked the md5 against the record's own: **`bf056d035ec93bd0cb9aeb185c85cac0`**
  (the stored value of the target `prereg_ephemeris`). Home: `prereg_zip_earlier_md5`.
- No sha256 of this ZIP was recorded earlier (the older code kept only the md5), so there is no earlier sha256 to compare.
  This download records the first one.
- Result: `plans/prereg_zip_check.csv`, one row per check, verdict SAME, DIFFERENT (the record may have changed; reported, not
  hidden) or INDETERMINATE. A DIFFERENT result does not change any frozen file.
- The signal A period and epochs read from the kept copy are also compared with the values the older target stored
  (`prereg_ephemeris`), to say whether the record's signal A changed.

## What is read, and how

- Only `tic4206066_S110_prereg_final/ephemeris_final.json` (`prereg_member`) is read, as text, extracted into a fresh temporary
  directory and parsed by `jsonlite`; nothing in the ZIP is executed or followed. The ZIP is untrusted data.
- **Field table:** `prereg_json_fields()` lists every key path of the JSON per signal (`plans/prereg_zip_fields.csv`). The
  question "does the file state an uncertainty" is answered from that table, not by eye on the file: a dated note below
  names the fields found. Outcome: **FOUND** (a field that gives an error on P, T0 or an epoch, kept by the parser and
  scored like our forecast) or **NONE_STATED** (their times stay point forecasts).
- **Signal B's times:** `parse_prereg_ephemeris_b()` (R/prereg_b.R) on the kept copy, in the target `prereg_ephemeris_b`
  (which no longer makes a request). The count and the first time inside the Sector 110 window are taken from its table.

## Where the results go

- `forecasts` in the project database gets signal B's pre-registered times as rows with `source = prereg`, `signal = B`,
  example `s110_forward_b`, no bounds (a point forecast), and a `note` on the row saying so and that no B forecast of ours
  exists (the gate of plan 0026 failed, ISSUES.md #34). The signal A rows and every frozen file are unchanged
  (`plans/forecast_s110.csv` sha256 `f49544e0c980152fa443f1e6d52002b68e7efe4afcc1b4a0ae4c41a2958a4bca`;
  `plans/forecast_s110_exofop.csv` as frozen).
- The targets are run afterwards with `--offline` apart from `prereg_zip_file`.

## Not in this plan

- Any other file of the record or any other record; the metadata JSON; the supporting-data record 22999133.
- Re-running or changing the frozen forecast, or the older target `prereg_ephemeris` (it still downloads and deletes its
  temporary copy if it is ever rebuilt; it is outdated only if its code or settings change, and it feeds the frozen forecast).

## Dated notes

Nothing above this heading is edited. Each note is dated and only appended.

### 2026-11-11: the one download made; the record is unchanged; signal B's times read; the file states its uncertainty (FOUND)

- **The request** was one GET, by `prereg_zip_fetch()` through the target `prereg_zip_file`, of
  `https://zenodo.org/api/records/23175179/files/tic4206066_S110_prereg_final.zip/content`: HTTP 200, 13,824,518 bytes,
  sha256 `d1ef51d55b8fce25b41d5deb94a60c26c2af6c4eeb5bc5a4567a1a7717cd6f21`, md5 `bf056d035ec93bd0cb9aeb185c85cac0`, fetched
  2026-11-11T16:24:26Z, kept as `data/prereg/tic4206066_S110_prereg_final.zip`, logged in `plans/run_log.csv` (stage `prereg`).
  No metadata request, no retry. The dry run with `--offline` before it named `prereg_zip_file` as the only network target.
  Every later run reads the kept copy (the run log has no second fetch row).
- **Against the earlier record** (`plans/prereg_zip_check.csv`): bytes **SAME** (13,824,518 listed on 2026-11-05 and now);
  md5 **SAME** (`bf056d03...` recorded on 2026-11-10 and now). The file has not changed. There is no earlier sha256 to compare;
  this is the first one recorded. The signal A period, T0 and all 9 epoch times read from the kept copy equal the values the
  older target `prereg_ephemeris` stored (difference 0 for the period, T0 and the largest epoch time).
- **Signal B's times** (target `prereg_ephemeris_b`, now reading the kept copy; `R/prereg_b.R`): present, period 11.13274538 d,
  3 epochs in the record: epochs 31, 32, 33 at BTJD 4345.98098, 4357.11373 and 4368.24647 (the record's calendar labels:
  2026-11-01 11:31:27.554, 2026-11-12 14:42:36.754, 2026-11-23 17:53:45.955). All 3 are inside the Sector 110 window; the first
  is 2026-11-01 11:31 (BTJD 4345.98098). They are in the database `forecasts` table as 3 rows (`example = s110_forward_b`,
  `signal = B`, `source = prereg`, no bounds), each with a `note` that says they are point forecasts and that **no forecast of
  ours exists for signal B** (plan 0026: the gate failed). The new `note` column is NA on every other row.
- **Uncertainty (#30): FOUND.** The field table (`plans/prereg_zip_fields.csv`, from `prereg_json_fields()`) shows two stated
  uncertainties: for both signals each epoch's `sigma_pred_min` (the 1-sigma uncertainty of the predicted time, in minutes), and
  for signal A the 2x2 covariance `cov_T0_P` of (T0, P). The file's own text says A's per-epoch sigma follows from that
  covariance ("per-epoch sigma from the full (T0, P) covariance, no extra factor (errors are injection-calibrated)"), and B's is
  "1.5 x the joint-fit MCMC per-epoch sigma ... (B timing errors are not injection-calibrated)". The parser
  (`parse_prereg_uncertainty()`, R/prereg_zip.R) keeps them in `plans/prereg_uncertainty_epochs.csv` (minutes and days),
  `_cov.csv` and `_outcome.csv` (A: FOUND, 9 of 9 epochs; B: FOUND, 3 of 3). Check (`plans/prereg_uncertainty_check.csv`): the
  sigma recomputed from the covariance, sqrt(V00 + 2 n V01 + n^2 V11) for epoch number n, equals the stated one at all 9 A
  epochs (verdict CONSISTENT, difference below the tolerance `prereg_sigma_check_tol_min`). A's stated sigma is about 4.10 to
  4.15 min; B's is 4.07 to 4.11 min, i.e. about 0.0028 d.
- **What changed for scoring.** Their times can be scored like ours (a Normal predictive with the stated sigma, PIT) instead of by
  absolute error only. That scoring rule is not written yet and nothing was changed for it: the frozen A file
  `plans/forecast_s110.csv` (sha256 `f49544e0c980152fa443f1e6d52002b68e7efe4afcc1b4a0ae4c41a2958a4bca`, byte-identical) still holds
  their A times as point forecasts, and the database rows stay point forecasts as the task set. Open: a dated note on plan 0026
  that adopts the stated sigma for scoring, before any Sector 110 data is public.
- **Not done:** the older target `prereg_ephemeris` was not changed (it feeds the frozen forecast); it still downloads and deletes
  its temporary copy if it is rebuilt.

### 2026-11-14: naming

"PIT" in this plan's "What changed for scoring" is the CDF at the observed time, now `cdf_at_obs` (plan 0029, and the note
of the same date on plan 0026).
