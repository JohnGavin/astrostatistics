# Plan 0018: a period grid sized by the baseline (ISSUES #3, first lever)

Written 2026-11-03, BEFORE any run of the new grid. The prediction and the decision rule
below are committed first; the results section is filled in afterwards from
`plans/period_grid_*.csv` and the commit that adds it says so.

## Question

ISSUES #3 lists levers for the search time and measured none. The first: the period grid.
The pipeline uses astropy's `autoperiod(frequency_factor = 1)`: equal steps in frequency
of `min(duration) / baseline^2` (here 0.03 d / T^2), 204,000 or so periods for the 56-day
bench curve. Does a grid whose spacing follows the shape of the transit search (Ofir 2014,
A&A 561, A138) cut the search time without losing signals?

## Design

### The grid (R/period_grid.R, written from the paper's argument, no code taken)

A transit of fractional duration q = duration / P is found only if the trial period puts
the last transit inside the box seen from the first one. Over a baseline T the last of
T/P transits moves by (T/P) dP = T P df. Requiring that shift to be at most q P / os
(`os` = oversampling: grid points per duration-shift) gives `df = q / (T os)`.

A transit around a star of mean density rho crosses the disc in
`q = (1/pi) (3 pi / (G rho))^(1/3) P^(-2/3)` (Kepler's third law, central transit, circular
orbit), so `q = q1 f^(2/3)` with `q1` the fractional duration at P = 1 d. Then
`df/dn = q1 f^(2/3) / (T os)`, i.e. the grid is EQUAL STEPS IN f^(1/3):

    f_n^(1/3) = f_min^(1/3) + n * A / 3 ,   A = q1 / (T os)
    N = ceiling(3 (f_max^(1/3) - f_min^(1/3)) / A) + 1     (n = 0 .. N - 1, last point = f_max)

`q1` for a Sun-like star (rho = 1 solar mean density, from the IAU 2015 nominal GM and
radius that `R/followup.R` already holds) is 0.0757 d^(2/3). Settings: `bls_period_grid`
("autoperiod" = today, or "ofir"), `bls_grid_oversample` (`os`), `bls_grid_density` (rho in
solar units). Defaults keep today's behaviour: `bls_period_grid = "autoperiod"`.
Headline values, fixed here before any result: `os = 3`, `rho = 1`.
Known limit: a denser star (an M dwarf, rho of 3 to 10) has a shorter transit than the grid
assumes, by rho^(1/3) (1.4 to 2.2). With `os = 3` that still leaves a shift under one
duration; this is part of what the injection test below does and does not cover (it injects
0.08 d boxes, the same for every star).

### What is measured (nothing in the pipeline default changes)

All with the pipeline's own functions (`prepare_binned`, `bls_search`, `inject_and_search`
logic, `control_verdict`); only `cfg$bls_period_grid` differs between arms.

1. Grid size and BLS time, `autoperiod` against `ofir` (os = 3):
   (a) the synthetic curve of `tests/testthat/helper-load.R` `synthetic_lc()` (8,280 points
   of 10 minutes, 57.4 d, 3.18 d box of 0.2 %), the 10-minute shape of `bench/bls_bench.py`'s
   curve (the bench itself is 200 s and 20 d max; its 203,369 periods are quoted, not re-run);
   (b) six real stars from the main checkout's store, fixed now: the first five distinct
   `tic_id` of `inj_design` in its stored order, and the positive control TIC 4206066.
   `bls_search(top_n = 3)` timed with `proc.time()` per call, 3 repetitions, serial on an
   otherwise idle machine, median per star; the headline ratio is the median over the six
   stars of (autoperiod median seconds / ofir median seconds). Grid sizes counted from the
   periods the search used.
2. Injection-recovery: ALL 300 rows of the stored `inj_design` (100 stars x 3 depths), the
   full set (about 20 CPU-minutes for `autoperiod`, spread over 8 worker processes), both
   grids, in this session. `autoperiod` is RERUN, not read from `calibration.parquet`, and
   compared with the stored flags: this checks the harness.
3. Positive control: TIC 4206066 through `prepare_binned` and `bls_search(top_n = 3)` for
   each grid, judged by `control_verdict()` (tolerance and alias factors from CONFIG). The
   stored result is RECOVERED at matched rank 2 (period 3.1818 d, SNR 7.99; rank 1 is an
   11.13 d signal at SNR 8.66).
4. Secondary, no part of the decision: (i) the flipped (null) best SNR on the 100 injection
   stars' un-injected light curves, median and 90th percentile, both grids: fewer trial
   periods should lower the noise peaks; (ii) best SNR of the injected signal where both
   grids recover it, median ratio ofir / autoperiod; (iii) `os` in {1, 10} and a deliberately
   coarse `os = 0.02` for the injection set. The coarse grid is the check that the rule can
   fail: it must come out DO NOT ADOPT.

## Prediction (committed before any run)

| # | Quantity | Predicted |
|---|---|---|
| P1 | grid size, synthetic curve (T = 55.9 to 57.4 d), autoperiod | about 205,000 to 215,000 (the formula `(f_max - f_min) T^2 / 0.03`, f_min = 1/28, f_max = 2) |
| P2 | grid size, same curve, ofir os = 3 | about 6,200 to 6,500 |
| P3 | ratio of grid sizes | about `0.59 T`: 33 at T = 56 d, 16 at T = 27 d; real stars (T from 25 to 57 d) between 15 and 35 |
| P4 | BLS time ratio autoperiod / ofir | between 0.4 and 1.0 times the grid-size ratio (the per-period cost grows with P and the ofir grid has relatively more long periods); median over the six stars between 8 and 30 |
| P5 | injection recovery, ofir os = 3 | within 3 of the autoperiod count (215 of 300: 39, 84 and 92 at depths 0.001, 0.003, 0.01); period resolution is 0.1 % of P at P = 10 d, ten times finer than the 1 % tolerance |
| P6 | median SNR ratio ofir / autoperiod on commonly recovered signals | 0.90 to 1.00 |
| P7 | positive control, ofir | RECOVERED at matched rank 2 (the same two signals; rank 1 may swap) |
| P8 | flipped best SNR (100 stars), ofir against autoperiod | median lower by 0 to 10 % |
| P9 | harness: autoperiod rerun against the stored flags | 300 of 300 identical, control rank 2 |
| P10 | coarse `os = 0.02` | recovery clearly below autoperiod (more than 10 fewer of 300) |

## Decision rule (committed before any run)

Outcome ADOPT (recommend making `"ofir"`, `os = 3`, `rho = 1` the default; the default is
not changed by this plan either way) only if ALL hold:

- R0 harness: the autoperiod rerun reproduces the stored `recovered` flag of 300 of 300
  injection rows AND the stored control matched rank (2). If not: INDETERMINATE, no decision.
- R1 injection: `recovered(ofir) >= recovered(autoperiod) - 3` over the 300 rows, AND at
  each of the three depths `recovered(ofir) >= recovered(autoperiod) - 2` (of 100).
- R2 control: verdict RECOVERED and matched rank <= the autoperiod rerun's rank.
- R3 speed: median over the six stars of the time ratio is at least 5.
- R4 the rule can fail: the coarse `os = 0.02` arm violates R1. If it does not, the
  injection test cannot tell a bad grid from a good one: INDETERMINATE.

Otherwise DO NOT ADOPT (a failed R1, R2 or R3 is stated with the number that failed).
The secondary items (P6, P8, `os` 1 and 10) are reported; they do not enter the rule.
The decision is judged at the headline `os = 3`, `rho = 1` only; `os` 1 and 10 are
sensitivity and cannot rescue or sink it.

## Reproduce

    scripts/measure_period_grid.R [run label]      # about 10 to 15 minutes, 8 workers

Results: `plans/period_grid_*.csv` (written by that script), run-log stage `period-grid`.

## Results

Run `grid-1` (run-log stage `period-grid`), 2026-11-03, one machine, 8 worker processes,
400 s wall in all. Code commit `17c3219` (the plan was committed at `258d0b3`, the rule and
script before the run). Tables are generated from `plans/period_grid_*.csv` by
`scripts/render_plan_0018.R`.

### Decision by the pre-written rule: **DO NOT ADOPT**

R1 fails: 206 recovered against 215 (9 fewer; the rule allowed 3), and at depth 0.01 it is
89 against 92 (3 fewer; allowed 2). R0 (harness), R2 (control), R3 (speed) and R4 (the rule
can fail) pass. The default stays `"autoperiod"`.

<!-- BEGIN table:decision -->

| rule | state |
|---|---|
| R0 harness | PASS |
| R1 injection | FAIL |
| R2 control | PASS |
| R3 speed | PASS |
| R4 rule can fail | PASS |
| OUTCOME | DO NOT ADOPT |

<!-- END table:decision -->

### Harness (R0): the autoperiod rerun reproduces the stored run exactly

<!-- BEGIN table:harness -->

| check | state |
|---|---|
| design rows align with the stored calibration rows | TRUE |
| recovered flags identical (300 rows) | TRUE |
| best periods equal (1e-9) | TRUE |
| best SNRs equal (1e-9) | TRUE |
| control matched rank equals the stored one | TRUE |

<!-- END table:harness -->

### Grid size and BLS time (serial, median of 3, autoperiod / ofir interleaved)

<!-- BEGIN table:speed -->

| curve | autoperiod_s | ofir_s | time_ratio | baseline_days | n_periods_autoperiod | n_periods_ofir | size_ratio | time_over_size |
|---|---|---|---|---|---|---|---|---|
| synthetic | 6.429 | 0.321 | 20.03 | 57.49 | 216400 | 6368 | 33.99 | 0.5893 |
| star_279360420 | 3.939 | 0.233 | 16.91 | 50.12 | 164500 | 5551 | 29.63 | 0.5706 |
| star_21746842 | 3.960 | 0.243 | 16.30 | 50.15 | 164700 | 5555 | 29.65 | 0.5497 |
| star_143093220 | 3.875 | 0.238 | 16.28 | 50.17 | 164800 | 5557 | 29.66 | 0.5489 |
| star_247632664 | 1.767 | 0.155 | 11.40 | 36.38 | 86640 | 4029 | 21.50 | 0.5302 |
| star_279248380 | 3.944 | 0.243 | 16.23 | 50.07 | 164200 | 5546 | 29.60 | 0.5484 |
| control | 3.531 | 0.230 | 15.35 | 49.98 | 163500 | 5536 | 29.54 | 0.5197 |

<!-- END table:speed -->

### Injection recovery, all 300 rows (recovered, of)

<!-- BEGIN table:recovery -->

| arm | depth | recovered | of |
|---|---|---|---|
| autoperiod | 0.001 | 39 | 100 |
| autoperiod | 0.003 | 84 | 100 |
| autoperiod | 0.010 | 92 | 100 |
| autoperiod |  | 215 | 300 |
| ofir | 0.001 | 37 | 100 |
| ofir | 0.003 | 80 | 100 |
| ofir | 0.010 | 89 | 100 |
| ofir |  | 206 | 300 |
| ofir_os1 | 0.001 | 37 | 100 |
| ofir_os1 | 0.003 | 85 | 100 |
| ofir_os1 | 0.010 | 82 | 100 |
| ofir_os1 |  | 204 | 300 |
| ofir_os10 | 0.001 | 38 | 100 |
| ofir_os10 | 0.003 | 81 | 100 |
| ofir_os10 | 0.010 | 89 | 100 |
| ofir_os10 |  | 208 | 300 |
| ofir_coarse | 0.001 | 1 | 100 |
| ofir_coarse | 0.003 | 8 | 100 |
| ofir_coarse | 0.010 | 8 | 100 |
| ofir_coarse |  | 17 | 300 |

<!-- END table:recovery -->

### Positive control TIC 4206066, top 3 signals per grid

<!-- BEGIN table:control -->

| arm | verdict | matched_rank | match_factor | rank | period | snr |
|---|---|---|---|---|---|---|
| autoperiod | RECOVERED | 2 | 1 | 1 | 11.130 | 8.660 |
| autoperiod | RECOVERED | 2 | 1 | 2 | 3.182 | 7.993 |
| autoperiod | RECOVERED | 2 | 1 | 3 | 9.968 | 7.030 |
| ofir | RECOVERED | 2 | 1 | 1 | 11.130 | 8.482 |
| ofir | RECOVERED | 2 | 1 | 2 | 3.182 | 7.999 |
| ofir | RECOVERED | 2 | 1 | 3 | 8.215 | 6.784 |
| ofir_os1 | RECOVERED | 2 | 1 | 1 | 11.130 | 8.482 |
| ofir_os1 | RECOVERED | 2 | 1 | 2 | 3.182 | 7.999 |
| ofir_os1 | RECOVERED | 2 | 1 | 3 | 19.550 | 6.727 |
| ofir_os10 | RECOVERED | 2 | 1 | 1 | 11.140 | 8.499 |
| ofir_os10 | RECOVERED | 2 | 1 | 2 | 3.181 | 7.899 |
| ofir_os10 | RECOVERED | 2 | 1 | 3 | 18.540 | 6.975 |
| ofir_coarse | NOT RECOVERED |  |  | 1 | 22.450 | 6.727 |
| ofir_coarse | NOT RECOVERED |  |  | 2 | 10.610 | 5.328 |
| ofir_coarse | NOT RECOVERED |  |  | 3 | 18.280 | 5.105 |

<!-- END table:control -->

### Secondary (not in the rule)

SNR of the 201 injections recovered by both grids:

<!-- BEGIN table:snr -->

| quantity | value |
|---|---|
| rows recovered by both | 201.0000 |
| median SNR ratio ofir / autoperiod | 0.9785 |
| 10th percentile of the ratio | 0.9515 |
| 90th percentile of the ratio | 0.9994 |

<!-- END table:snr -->

Flipped (null) best SNR on the 100 injection stars:

<!-- BEGIN table:flipped_summary -->

| quantity | value |
|---|---|
| stars | 100.0000 |
| median flipped SNR, autoperiod | 4.4200 |
| median flipped SNR, ofir | 4.2180 |
| ratio of medians (ofir / autoperiod) | 0.9544 |
| 90th percentile, autoperiod | 7.2400 |
| 90th percentile, ofir | 7.0880 |
| ratio of 90th percentiles | 0.9790 |

<!-- END table:flipped_summary -->

### Prediction against observation

<!-- BEGIN table:prediction -->

| item | predicted | observed | held |
|---|---|---|---|
| P1 synthetic autoperiod grid size | 205,000 to 215,000 | 216,429 | FALSE |
| P2 synthetic ofir grid size | 6,200 to 6,500 | 6,368 | TRUE |
| P3 size ratio, real stars | 15 to 35 for each real star | 21.5 to 29.7 | TRUE |
| P4 time ratio vs size ratio; median over six | 0.4 to 1.0 times the size ratio for each star; median 8 to 30 | per-star 0.52 to 0.57; median 16.3 | TRUE |
| P5 injection total within 3 of autoperiod | within 3 of the autoperiod count | 206 against 215 | FALSE |
| P6 median SNR ratio | 0.90 to 1.00 | 0.978 | TRUE |
| P7 control | RECOVERED at matched rank 2 | RECOVERED at matched rank 2 | TRUE |
| P8 flipped median ratio | 0.90 to 1.00 | 0.954 | TRUE |
| P9 harness | 300 of 300 identical, rank 2 | 300 of 300 flags identical; rank 2 | TRUE |
| P10 coarse grid | more than 10 fewer than autoperiod | 17 against 215 | TRUE |

<!-- END table:prediction -->

P1 missed only because the plan's range was loose: the formula it states gives 216,429 for
the 57.49-day synthetic curve (the range was worked out for 55.9 to 57.4 d). P5 missed:
the Ofir grid lost 9 recoveries, not at most 3.

### What this shows, and what it does not

- The speed lever is real: 16 to 20 times less BLS time (median 16.3 over the six stars),
  at 21 to 34 times fewer periods; time per period is 0.52 to 0.59 of autoperiod's, as
  predicted. Serial BLS for 7 curves fell from 84.1 s to 5.4 s; the 300 injections from
  1,394 s to 77 s (under 8-way parallel load, so only the ratio is meaningful).
- The signal loss does not look like grid spacing alone: `os = 10` (a grid 3.3 times
  finer than the headline) recovers 208, `os = 1` recovers 204, `os = 3` 206; all three
  are 7 to 11 below autoperiod, so the loss does not shrink as the grid is refined to the
  rule's spacing. The control and the SNR of commonly recovered signals (median 0.978)
  are almost unchanged. Why these 7 to 11 injections drop was NOT investigated (which
  rows, whether a rank-1 peak moved or the signal fell below another peak). Candidate
  explanations are untested; the next step is to list the rows that autoperiod recovers
  and ofir does not.
- The ofir grid also lowers the null SNR (median -4.6 %, 90th percentile -2.1 %): fewer
  trial periods, fewer chances for a noise peak. A cutoff from the Ofir grid would be
  lower, so the loss in recovery at a fixed SNR is not the same as a loss in power at a
  fixed false-alarm rate. This was not measured here (it needs the flipped search on all
  821 stars and a rerun of the vetting).
- Limits: one machine; one injection set (300 rows, one period and depth each, box of 0.08
  d); stellar density fixed at the Sun's for every star; timings of 3 repetitions;
  `~/.claude/scripts/r_code_check.sh` ran for about 3 minutes on the same machine during
  the serial timing phase (the autoperiod medians of the five 50-day curves, 3.88 to 3.96 s,
  agree with the 3.83 s per star of earlier runs, so no sign it mattered).
- Cost of a later adoption: adding the three settings to the search stage changes the
  search settings' hash, so the next `tar_make()` reruns the search, injection and control
  targets once even though the default values give identical results. Fetch is unaffected.

### Recommendation

Do not adopt. Next: find the rows lost (script over `plans/period_grid_injection.csv`)
before deciding whether a different `os`, a per-star density, or a two-pass search
(coarse Ofir grid, then autoperiod around the top peaks) keeps the recovery at the speed
gain.
