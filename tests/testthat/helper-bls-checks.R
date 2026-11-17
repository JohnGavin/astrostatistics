# What a BLS result must say about an injected box transit, beyond its period (plan 0034, finding 7).
# synthetic_lc() injects depth 2e-3, period 3.18, t0 3989.0, duration 0.08 (helper-load.R). `sig` is ONE row of
# bls_search() output (the top signal).
#
# Tolerances, stated here and not derived from the output:
#  - depth within 20 % (relative): measured 0.00207 and 0.00206 against 0.002 (3 %).
#  - duration within 0.005 d of 0.08: astropy's fast method rounds a grid duration to its own bin width, so the
#    0.08 of CONFIG$bls_durations[3] comes back as 0.081 (measured, both searches). The neighbours of the grid,
#    0.05 and 0.12, are 0.03 and 0.04 away, so a wrong grid index is caught.
#  - t0 within one injected duration of an actual transit time (3989.0 + k * 3.18): t0 is reported modulo the period,
#    so any transit of the series counts; measured 0.0005 and 0.0003 d.
expect_injected_signal <- function(sig, depth = 2e-3, period = 3.18, t0 = 3989.0, duration = 0.08) {
  expect_equal(nrow(sig), 1L)
  expect_true(recovered(sig$period, period, tol = 0.01))
  expect_lt(abs(sig$depth - depth) / depth, 0.2)
  expect_lt(abs(sig$duration - duration), 0.005)
  off <- (sig$t0 - t0) %% period
  expect_lt(min(off, period - off), duration)
}
