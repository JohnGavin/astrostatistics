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

## Amendment 1 (2026-11-03): why do 7 to 11 recoverable injections drop? (pre-registered)

Written and committed BEFORE the lost rows were listed or any power was compared. What
was already known when this was written: the committed `plans/period_grid_injection.csv`
(only totals and the plan's own table were read, not row lists), the code of
`R/period_grid.R`, `R/bls.R` and `R/calibrate.R`, and `config.R`: `inj_period_range = c(1, 10)`,
`bls_min_period = 0.5`, `bls_max_period = 28`, `inj_duration = 0.08`, durations searched
0.03 to 0.2 d, `inj_tolerance = 0.01`, `bls_top_n = 1` in the injection test (so a row is
recovered only if the single highest peak is within 1 % of the injected period).

### Question

For the rows that autoperiod recovers and the Ofir grid (os = 3, the headline) does not,
what happens? Is the injected signal's BLS peak missing from the Ofir grid, or present
but outranked, or picked at another period?

### Candidate causes, and what each would look like (exclusive categories, tested in this order)

| id | cause | how it shows in a lost row |
|---|---|---|
| C1 | grid range cuts off the injected period | `inj_period` outside the Ofir grid's range, or lost rows pile up at 1 d or 10 d. Predicted NOT: 1 to 10 d lies inside 0.5 to 28 d for both grids. Tested for completeness. |
| C2 | grid too coarse for the injected box (spacing, or the density assumption: the grid assumes a 0.0757 d^(2/3) P^(1/3) transit, 0.16 d at P = 10 d, the injected box is 0.08 d) | the best BLS SNR within 1 % of the injected period on the Ofir grid is more than 10 % below autoperiod's, AND the loss shrinks at os = 10 (the lost rows at os 10 are far fewer than at os 3). The totals already say os 10 does not fix it, so C2 is predicted NOT to be the main cause. |
| C3 | harmonic or alias picked | the Ofir best period is within 1 % of k times the injected period, k in {1/3, 1/2, 2, 3} (the peak-masking harmonics of `pick_peaks`). |
| C4 | borderline signal outranked by a noise peak ("competition") | the Ofir SNR within 1 % of the injected period is within 10 % of autoperiod's (the peak is there), but another peak at an unrelated period is higher on the Ofir grid. The signal had little margin: autoperiod's best SNR is itself within 10 % of its own runner-up peak. |
| C5 | gap or edge effects | lost rows have a shorter baseline or lower point count than the recovered rows (median baseline of the lost rows below the 10th percentile of the recovered rows). Predicted NOT: the grid depends on the baseline only through its step, and the injection is the same for both grids. |
| C6 | something else | none of C1 to C5 holds for the row. |

Also tabulated for context: rows the Ofir grid recovers and autoperiod does not (gained).
"7 to 11 lost" is a NET figure (206 against 215 at os 3); the gross loss is counted here
and may be larger. And the overlap of lost rows across os 1, 3 and 10: rows lost at all
three are a property of the row, not of the spacing.

### Measurement

For each lost row (at os 3), rebuild the injected binned light curve exactly as
`inject_and_search()` does, run `bls$power` on both grids (autoperiod and Ofir os 3,
same durations and objective), and record: the maximum SNR within 1 % of the injected
period on each grid; the top 5 peaks (after `pick_peaks` masking) with period and SNR on
each grid; the grid spacing around the injected period (relative step); the baseline.
All code in `R/grid_loss.R` (tested), driven by `scripts/diagnose_grid_loss.R`; results to
`plans/grid_loss_*.csv`.

### Decision rule (before any result)

- Leading cause = the one category (C1 to C6, in the order above) that holds for at
  least two thirds of the lost rows at os 3. If no category reaches two thirds the
  verdict is INDETERMINATE (mixed causes), and the largest category is named only as the
  largest.
- The harness must reproduce: re-running both grids on the lost rows must give the same
  recovered flag as `plans/period_grid_injection.csv` for every row run (else
  INDETERMINATE: the diagnosis would not be about the same runs).
- Whether a fix within the Ofir grid would satisfy the ORIGINAL rule R1 (at most 3 of 300 fewer in
  total and at most 2 of 100 at each depth): a fix is any POST HOC variant (no config
  default changes) that is tested on all 300 rows and gives at least 212 of 300 and
  at least 90, 82 and 37 at depths 0.01, 0.003 and 0.001. Candidate post hoc variants,
  chosen from the verdict only: if C4, a two-pass search (Ofir grid, then the autoperiod grid in
  +-5 % of each of the top 3 Ofir peaks); if C2, a density of 3 (rho) or os 10 with the
  durations of the injection; if C3, nothing in the grid helps and it is stated so.
  A variant that is tried and fails is reported with its counts. R2 and R3 are not
  re-judged for a variant (R3 only if the variant is cheap: its BLS time on the six
  stars is reported when it is run).
- Falsification (before recording a verdict): the classifier is run on two rows built
  by hand to be C3 (a best period at 2 times the injection) and C4 (same peak, higher
  noise peak elsewhere) and must name them; it must also say C6 for a row of which
  nothing holds.

### Amendment 1 result (pre-registered part; `scripts/diagnose_grid_loss.R`, run `grid-loss-1`)

Tables: `plans/grid_loss_*.csv` (rows, causes, context, harness, counts, overlap, peaks).
Harness: the rerun on both grids reproduces the stored flag and the best period (1e-9)
of every one of the 19 rows run (14 lost, 5 gained).

- Gross against net at os 3: 14 rows lost, 5 gained, net 9. At os 1: 19 lost, 8 gained
  (net 11). At os 10: 15 lost, 8 gained (net 7). So "7 to 11 lost" is net of 5 to 8 gained rows.
- The lost rows are mostly NOT the same rows from one oversampling to the next: 14 lost at
  os 3, of which 6 are also lost at os 1, 5 at os 10 and 1 at all three; 10 rows lost at
  os 10 were not lost at os 3. Rows that flip in and out as the grid is refined point at
  near-ties between peaks, not at a fixed blind spot.
- Cause by the rule (two thirds of the lost rows): **C3, harmonic picked**: 12 of 14
  (86 %) have the Ofir best period at 2.00 times the injected period (1 % tolerance);
  the other two are one C2 (row 139, SNR at the injected period 16.5 % lower, a 4-sigma
  signal) and one C4 (row 227). C1 0, C5 0, C6 0. C1 was predicted not to hold, C5 not to
  hold, C2 not to be the main cause: all three as predicted.
- In the 12 C3 rows the Ofir grid does contain the injected-period peak (median SNR 0.953 of
  autoperiod's; at most 5 % lower for most), but the 2P peak ranks above it. All 12 injected
  periods lie between 7.2 and 9.8 d on a baseline of 50 d, i.e. 5 to 7 transits, with the
  2P peak at 14.5 to 17 d.
- Not a range cut-off (C1: 1 of 14 rows within 10 % of an edge of 1 to 10 d, 0.20 expected
  by chance), not short baselines (C5: lost rows' median baseline 50.0 d; the 10th
  percentile of the rows recovered by both 49.7 d).

## Amendment 1b (2026-11-03): POST HOC, why does the 2P harmonic win on the Ofir grid? Written before any of this was run

This part is NOT pre-registered in the sense of Amendment 1: it was designed after the
verdict C3 and the lost-row list were seen. What was known when this was written: the
Amendment 1 result above (12 of 14 lost rows have the Ofir best period at 2 times the
injection; SNR at the injected period 0.953 of autoperiod's in the median over the 14 lost
rows; the lost set changes with `os`). It states its question, prediction and rule before
the run; it changes no default.

### Hypothesis H-tie

On autoperiod the injected-period peak (P) and its 2P harmonic are close in SNR for these
rows, so a few percent lost at P on a coarser grid flips the rank-1 pick to 2P. Then the
Ofir grid is not blind to the signal: the pipeline's rank-1 rule cannot tell P from 2P
within a few percent, and the grid only decides the coin flip.

Measure, on ALL 300 injection rows and both grids (autoperiod, Ofir os 3): `s1` = best SNR
within 1 % of the injected period, `s2` = best SNR within 1 % of twice the injected period,
`r = s2 / s1`.

- T1: at least two thirds of the C3 lost rows have `r_auto >= 0.9`.
- T2: among the rows autoperiod recovers with `r_auto < 0.8`, NONE is lost on the Ofir grid
  (this can fail: a lost row with a low `r_auto` falsifies the near-tie reading).
- T3 (reported, not in the verdict): median `s1_ofir / s1_auto` against median
  `s2_ofir / s2_auto` on the lost rows.
- H-tie is SUPPORTED if T1 and T2 hold; NOT SUPPORTED if either fails.

### Post hoc variant V1 (the fix test; no config default changes)

"Two-pass, harmonic-aware": pass 1 is the Ofir grid (os 3); take its best period p; pass 2
adds every autoperiod-grid trial period within +-5 % of p, p/2 and 2p to the Ofir grid and
runs BLS on the union; the best peak of the union is the answer. V1a is the same with the
window around p only (the control: if V1a recovers as much as V1, the harmonic windows are
not what matters). Both on all 300 rows.

- V1 "satisfies the original R1" if it recovers at least 212 of 300 AND at least 90, 82 and
  37 at depths 0.01, 0.003 and 0.001 (the rule's thresholds: 215 - 3, 92 - 2, 84 - 2, 39 - 2).
- Cost: the BLS time of V1 against the Ofir grid alone on the six stars of the plan, one
  serial run each (a count of trial periods is also given); R3 would need at least 5 times
  less than autoperiod's time (the stored autoperiod medians of `period_grid_speed.csv`).
  A V1 that satisfies R1 but not R3 is reported as such.
- Prediction: T1 and T2 hold (probability 60 %); V1 recovers 213 to 217 of 300, V1a 207 to
  211 (V1a may not help). If V1 does not satisfy R1, the near-tie reading is incomplete.
- Falsification: V1 and V1a run on a hand-made light curve whose best Ofir peak is at 2P
  with the P peak on the autoperiod grid only (test), and the near-tie ratio function is
  tested with hand numbers; V1a must fail where V1 succeeds.

### Amendment 1b result (post hoc; `scripts/diagnose_harmonic_tie.R` run `harmonic-tie-1`, `scripts/diagnose_gap_events.R`)

Tables: `plans/harmonic_tie_*.csv`. Harness: the rerun of both grids reproduces the stored
recovered flag and best period of all 300 rows.

Correction to the wording above: the "median SNR 0.953 of autoperiod's" is over all 14 lost
rows. In the 12 harmonic rows the SNR at the injected period on the Ofir grid is 0.94 to 0.99 of
autoperiod's, and the ratio of the 2P peak to the injected-period peak is the point (next).

**H-tie by the rule as written: NOT SUPPORTED.** T1 holds, T2 fails by one row.

- T1: in all 12 C3 lost rows the 2P peak is a near-tie of the injected peak on autoperiod:
  `r_auto` = 0.989 to 1.000 (share with `r_auto >= 0.9` = 12 of 12, needed 2/3). HELD.
- T2: of the 134 autoperiod-recovered rows with `r_auto < 0.8`, ONE is lost on the Ofir
  grid: row 227 (cause C4, `r_auto` 0.715, injected 4.53 d, SNR 39.9 on autoperiod against 38.0
  on Ofir, a rival peak at 38.56). Rule: none may be lost, so T2 FAILS and H-tie is NOT
  SUPPORTED. The failure is one row that is not a harmonic case (it is the C4 row of
  Amendment 1); it is not explained by the harmonic tie and the near-tie reading does not
  cover it.
- T3: median `s1_ofir / s1_auto` 0.953, `s2_ofir / s2_auto` 0.995 on the lost rows: the
  injected-period peak is the one that shrinks (about 5 %), the 2P peak hardly does.
- Loss by `r_auto` band among the 215 autoperiod-recovered rows (`plans/harmonic_tie_bands.csv`):
  0.5 to 0.8: 1 of 134 lost; 0.8 to 0.9: 1 of 43; 0.9 to 1.0: 11 of 35; 1.0 and over: 1 of 3. The
  loss is concentrated where P and 2P tie: 12 of 38 rows with `r_auto >= 0.9`, against 2 of 177
  below it.

Prediction: T1 and T2 both hold (60 %): MISSED (T2). V1 recovers 213 to 217: HELD (214).
V1a 207 to 211: MISSED (206, the same as the plain Ofir grid; "may not help" HELD).

**Exploratory finding after the pre-registered tests (scratch check, then
`scripts/diagnose_gap_events.R`, not a pre-registered test): why P and 2P tie exactly.**
In row 255 (P = 8.147 d, 7 predicted transits in 50 d) the points inside the predicted
transits are 12, 0, 11, 0, 12, 0, 12: every even-numbered transit falls in a data gap. A
fold at 2P then contains exactly the same four transits as the fold at P, and BLS gives
the identical SNR (144.075) at both. P and 2P are not two signals of different strength: they are
the same data. All 12 harmonic lost rows (12 of 12) have one parity of transits empty; of
the other 201 autoperiod-recovered rows 19 do too. So of 31 rows where the data cannot tell P
from 2P, autoperiod's single top peak is at P in all 31 (that is how they were counted as
recovered), and the Ofir grid's is at P in 19 and at 2P in 12 (39 %): the 12 "lost"
injections are a tie broken the other way, not a signal the grid cannot see. With a
recovery criterion that also accepts a best period within 1 % of 2P when one parity of
the events is empty (post hoc, applied to both grids): autoperiod 223 (41, 88, 94 by depth)
and Ofir 223 (41, 88, 94), identical at every depth, so **R1 would hold at 0 fewer**
(strict criterion, the plan's: 215 against 206, R1 FAIL, unchanged). `plans/harmonic_tie_alias_criterion.csv`.

**Cause found: harmonic (C3) in 12 of the 14 lost injections, by the pre-registered rule
(86 %, threshold 67 %); the mechanism is a data-gap tie between P and 2P, an exploratory
finding verified in 12 of 12 harmonic rows (one row hand-checked by `compute_stats`).** The other 2 lost rows
are one C2 (a 16.5 % lower peak at 9.76 d, SNR 4.4) and one C4 (the near-miss row 227).

**Would a fix within the Ofir grid satisfy the original R1? Not by grid spacing: os 1, 3, 10
give 204, 206, 208 of 300 against the 212 needed.** A post hoc two-pass search does:

| variant | recovered (0.001 / 0.003 / 0.01) | total | R1 (212 and 90 / 82 / 37) |
|---|---|---|---|
| autoperiod | 39 / 84 / 92 | 215 | (reference) |
| Ofir os 3 | 37 / 80 / 89 | 206 | FAIL |
| V1: Ofir, then autoperiod periods within 5 % of p, p/2, 2p | 39 / 84 / 91 | 214 | PASS |
| V1a: same, window around p only | 37 / 80 / 89 | 206 | FAIL (no help) |

V1 loses 3 and gains 2 relative to autoperiod. V1a is identical to the plain Ofir grid, so
the harmonic windows are what matters: pass 2 has to refine around p/2 and 2p too, as the
tie between P and 2P is only broken when both peaks are on the fine grid. Cost (median of 3, serial, six
stars, same session): V1 0.60 to 1.03 s against 0.16 to 0.52 s for the Ofir grid alone and 1.8 to
4.8 s for autoperiod: median autoperiod / V1 = 5.8 (R3 needs 5; per star 3.0 to 6.7: the
star with a 36-day baseline gives 3.0, and star_279360420 gives 4.5 with the longest V1 time, 1.03 s). Median trial periods 10,908 (V1) against about
5,500 (Ofir alone) and 165,000 (autoperiod). The R3 margin is thin and V1 is a post hoc
variant on one injection set; it is not adopted and no default changed.

### What is left

- Row 227 (C4, one of 14) and row 139 (C2) are not explained by the tie.
- Decide whether the injection test's recovery criterion should accept 2P when the data
  cannot tell P from 2P (it changes what R1 measures; that is the owner's decision).
- V1 has not been run through the vetting or the full pipeline; the false-alarm side of a
  lower null (Amendment text above, "What this shows") is still unmeasured.
