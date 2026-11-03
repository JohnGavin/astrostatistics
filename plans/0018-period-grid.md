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

(filled in after the run)
