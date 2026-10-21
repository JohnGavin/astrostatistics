import sys, time
import numpy as np
from astropy.timeseries import BoxLeastSquares

# Synthetic light curve shaped like one QLP Sector 98 file:
# 24,165 points, 200 s cadence, ~57.4 d baseline.
rng = np.random.default_rng(1)
n = 24165
t = 3988.5 + np.arange(n) * (200 / 86400)
y = 1 + rng.normal(0, 1e-3, n)
period, t0, dur, depth = 3.18, 3989.0, 0.06, 2e-3
y[np.abs(((t - t0 + period / 2) % period) - period / 2) < dur / 2] -= depth

bls = BoxLeastSquares(t, y, dy=np.full(n, 1e-3))
durations = np.array([0.03, 0.05, 0.08, 0.12, 0.2])
periods = bls.autoperiod(durations, minimum_period=0.5, maximum_period=20, frequency_factor=1.0)

for method in ("fast", "slow"):
    if method == "slow" and "--slow" not in sys.argv:
        continue
    t1 = time.perf_counter()
    res = bls.power(periods, durations, objective="snr", method=method)
    el = time.perf_counter() - t1
    best = periods[np.argmax(res.power)]
    print(f"method={method} n_points={n} n_periods={len(periods)} n_durations={len(durations)} "
          f"seconds={el:.2f} best_period={best:.4f}")
