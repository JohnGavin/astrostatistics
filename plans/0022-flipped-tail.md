# Plan 0022: why is the flipped tail heavy at CCD scale? (ISSUES #24)

Written 2026-11-04, BEFORE any analysis code for it was written or run. Plan 0021 searched the 35,039 usable stars of
camera 1 CCD 3. The flipped search (the same box least squares search, BLS, run on the light curve turned upside down,
so any "transit" it finds is noise) gave `flipped_q99` (the 99th percentile of the flipped best signal-to-noise ratio,
SNR) of 95.4 and a maximum of 9,770. Main's 821 random stars gave 52.0 and 112.7. The hypotheses, measurements,
predictions and decision rules below are not edited afterwards. Results go in a separate commit, under "Results". Any
variant tried after seeing a result is labelled "post hoc" in its own section. A fix, if one is indicated, is
pre-registered as an AMENDMENT in its own commit before it is run.

## Question

What makes the flipped tail heavy on this detector (102 stars above SNR 500; the 15 highest all use the longest trial
box, 0.201 d, with flipped periods of 9.1 to 9.5 d; several consecutive TIC numbers), and does removing that cause bring
the cutoff back toward main's scale without losing injected transits?

## Hypotheses

- **H1, shared brightening.** A brightening that many stars of the detector share in time (scattered light, a pointing
  event, a thermal or momentum-dump effect). The flip turns it into a deep dip in every affected star. Cause is
  detector-wide.
- **H2, individually variable stars.** Each tail star varies by itself (rotation, pulsation, eclipses, flares). Their
  flipped events fall at unrelated times; the real and flipped best periods agree (a repeating variation), with many
  events each.
- **H3, our reduction at segment edges.** The box lands next to the edge of a segment (orbit start or end, a gap), where
  the per-segment median normalisation or the trim of plan 0010 leaves a ramp. Flipped events sit close to segment edges
  far more often than chance.
- **H5, a local cluster.** A few neighbouring stars share a contaminating variable star (crowding). Their events overlap
  in time with each other but not with random stars elsewhere on the detector, and they are close on the sky.
- **H6, a different population.** The tail is a property of where the stars are or how bright they are (dense,
  crowded sky; faint magnitudes), not of one time window. Tail stars differ from random stars in TESS magnitude or in
  local star density, and are not shared in time.

Each is a "cause" of the tail. They can hold together; the rule below scores each on its own.

## Design (measurement)

**Cohorts, fixed here.** `TOP`: the 100 stars with the highest `flipped_best_snr` in the hosted
`ccd/s0098-cam1-ccd3-full-search/results.parquet` (ties broken by the lower `tic_id`). `CTRL`: 200 stars drawn at random
(seed 24098, `withr::with_seed`, Mersenne-Twister, Rejection sampling) from the other stars with status `ok`. The hosted
table is checked against main's `_targets_ccd_search` store when it is readable (same rows, same flipped column).

**Light curves.** Each cohort star's cadences are read from its hosted per-star file (`read_shard_star()`: one range
request). They go through `prepare_binned()` with the search settings of `CONFIG_CCD_SEARCH`, exactly as `search_one()`
does.

**Per-star measurements** (`R/flipped_tail.R`):

1. *Reproduction.* The flipped search is re-run (`bls_search()` on `2 - flux`, `top_n = 1`). Its SNR and period must equal the stored
   `flipped_best_snr` and `flipped_best_period` (relative difference at most 1e-6). Otherwise nothing downstream means
   anything (see the rule).
2. *The flipped event.* From the re-run: period, t0, duration, depth. `transit_events()` gives each event of the box;
   the *dominant event* is the one with the largest per-event SNR among events with data. Its window is
   `[time - duration/2, time + duration/2]` in BTJD (BJD minus 2457000, days). Also: number of events with data, and the
   dominant event's share of the positive per-event SNR.
3. *Edge distance.* Distance in days from the dominant event's centre to the nearest edge of its segment (segments as
   `normalise_lc()` makes them, before the trim), compared with the distance of a random centre in the same star's
   binned time span (1,000 draws per star).
4. *Real versus flipped period.* Ratio of the real best period (from the results table) to the flipped period; "harmonic"
   when the ratio is 1, 0.5 or 2 within 0.01 (the rule of plan 0015).
5. *Position and population.* From the hosted `stars.parquet`: `ra`, `dec`, `tessmag`, `teff`, `radius`; local density =
   number of detector stars within 0.05 degrees.

**Cross-star measurements:**

6. *Overlap among TOP.* On a grid of 0.25-day cells, `n_overlap(cell)` = number of TOP stars whose dominant window
   covers the cell. Statistic `S_top` = the maximum of `n_overlap`. Null: each star's window moved to a random position
   within its own binned time span (same width), 2,000 draws; `p = (1 + #null >= S_top) / (1 + 2000)`.
7. *Do random stars see it?* For each TOP window, `c_w` = median over the CTRL stars (those with data in the window) of the
   standardised in-window deviation, `(mean binned flux in the window - own median) / own robust standard deviation`
   (positive = brighter). Null for `c_w`: the same statistic for 1,000 random windows (random star of TOP, random position,
   same width). `frac_c` = share of TOP windows with `c_w` above the 99th percentile of that null.
8. *Where in the sky and in which shard.* (a) Median nearest-neighbour distance on the sky among the TOP stars, against 1,000
   random sets of 100 stars of the detector. (b) Of all 35,039 stars, the number of shards holding at least one star with
   flipped SNR above 200, against 1,000 random relabellings of the flipped column over stars (a concentrated tail has few
   shards).
9. *Population.* Wilcoxon rank-sum test (TOP versus CTRL) on `tessmag` and on local density, and the ratio of the share of
   stars with flipped SNR above 200 in the densest to the sparsest decile of local density (all 35,039 stars).

Every number is written by code to `plans/flipped_tail_*.csv`. No number in the Results is typed by hand.

## Predictions

| Quantity | H1 | H2 | H3 | H5 | H6 |
|---|---|---|---|---|---|
| reproduction (1) | passes | passes | passes | passes | passes |
| overlap `S_top` (6) | high, `p` < 0.01, at least 20 of 100 | `p` >= 0.05 | `p` >= 0.05 unless edges coincide (all stars share orbit edges: then `p` < 0.05 also) | `p` < 0.01, at least 5 | `p` >= 0.05 |
| `frac_c` (7) | at least 0.30 | at most 0.05 | at most 0.05 | at most 0.10 | at most 0.05 |
| edge share, dominant event within 1 d of an edge (3) | any | under 0.30 | at least 0.50 (random about 0.15) | any | under 0.30 |
| harmonic real/flipped (4) | low | at least 0.60 | any | low | any |
| sky and shard concentration (8) | spread over many shards | spread | spread | concentrated: TOP nearest-neighbour distance under the 5th percentile of the null | concentrated in dense sky |
| population (9) | no difference | no difference | no difference | no difference | difference, `p` < 0.01, density ratio at least 3 |

Predictions are written before seeing any dominant window. My expectation (stated for scoring, not for the rule): H2 or H3
or both; the observed 9.1 to 9.5 d periods with 0.2 d boxes, all at one duration, look like a structure of our grid and
data layout (segment gaps) more than like independent variables, so I expect H3 to explain part of the tail. H1 is the
hypothesis the issue names; I give it under 40 percent.

## Decision rule (fixed before running)

**Reproduction gate.** If fewer than 95 of the 100 TOP stars and fewer than 190 of the 200 CTRL stars could be read and
reproduce their stored flipped SNR and period, the whole diagnosis is **INDETERMINATE** (nothing is concluded), and the
count and cause are reported.

**Per hypothesis**, given the gate passed:

- **H1 SUPPORTED** iff `S_top` >= 10 with `p` < 0.01 AND `frac_c` >= 0.30. **REFUTED** iff `p` >= 0.05 or `frac_c` <= 0.05.
  Otherwise **INDETERMINATE**.
- **H2 SUPPORTED** iff the share of TOP stars with a harmonic real/flipped period and at least 3 events with data is at
  least 0.70 AND `p` >= 0.05 AND the edge share is under 0.30. **REFUTED** iff that share is under 0.30.
  Otherwise INDETERMINATE.
- **H3 SUPPORTED** iff the edge share is at least 0.50 and a one-sided binomial test against the star-wise random edge
  probability gives `p` < 0.01. **REFUTED** iff the edge share is at most the random expectation plus 0.10. Otherwise
  INDETERMINATE.
- **H5 SUPPORTED** iff `S_top` >= 5 with `p` < 0.01 AND `frac_c` <= 0.10 AND the TOP sky nearest-neighbour distance is
  under the 5th percentile of its null. **REFUTED** iff `p` >= 0.05. Otherwise INDETERMINATE.
- **H6 SUPPORTED** iff the Wilcoxon `p` < 0.01 for `tessmag` or density AND the density-decile ratio is at least 3.
  **REFUTED** iff both `p` >= 0.05. Otherwise INDETERMINATE.

**Per-star accounting.** A TOP star is "explained" by H1 when its window lies in a cell with `n_overlap` >= 10 and its own
`c_w` is above the null's 99th percentile; by H2 when harmonic with at least 3 events; by H3 when within 1 d of an edge.
The share explained by at least one supported hypothesis is reported.

**Overall diagnosis.**
- **PASS** (cause found) if at least one hypothesis is SUPPORTED and the supported ones together explain at least 70 percent
  of the 100 TOP stars.
- **FAIL** (no hypothesis explains the tail) if the gate passed and every hypothesis is REFUTED or the supported ones
  explain under 70 percent. The report then names which stars are unexplained.
- **INDETERMINATE** on the gate, or when no hypothesis is SUPPORTED but some are INDETERMINATE.

A fix is written only if H1, H3 or another cause that a setting can remove is SUPPORTED (an amendment, with its own
prediction and rule, committed before the fix is run). With H2 or H6 only, no fix is proposed here; the cutoff's meaning
at CCD scale is documented instead.

## Checks made to fail once on purpose (recorded in the Results)

- reproduction check: a stored SNR changed by 1 percent must be reported as not reproduced;
- overlap statistic: windows identical in 30 synthetic stars must give a small `p`, independent windows a large one;
- common brightening statistic: a brightening added to synthetic stars at the window must give `c_w` far above the null,
  none must give `c_w` near 0;
- edge distance: a hand-made segment with a known event position returns the known distance;
- cohorts: TOP are the highest values, CTRL never holds a TOP star, the same seed gives the same CTRL;
- the shard-concentration null, run on a synthetic tail confined to 3 shards, must flag concentration.

## Reproduce

    Rscript --vanilla scripts/diagnose_flipped_tail.R <store of ccd_search>   # needs the hosted files; writes plans/flipped_tail_*.csv
    Rscript --vanilla scripts/posthoc_flipped_tail_tracks.R                   # post hoc, below

## Results (run of 2026-11-04, 5.5 minutes for 300 stars)

The plan above is unchanged. Evidence: `plans/flipped_tail_gate.csv`, `_store_check.csv`, `_stars.csv` (one row per cohort
star), `_summary.csv`, `_verdicts.csv`, `_overlap.csv`, `_overlap_null.csv`, `_cross.csv`, `_commonmode.csv`. The numbers
below are read from them.

**Gate: passed.** The hosted results table equals main's store (PASS). 100 of 100 TOP and 200 of 200 CTRL stars were read
and reproduced their stored flipped SNR and period (largest relative difference 0).

| Measurement | Predicted by the hypothesis it would support | Measured |
|---|---|---|
| overlap `S_top` (most TOP stars on one 0.25-d cell) | H1 at least 20, `p` < 0.01 | 6; null median 5, null max 9; `p` = 0.31 |
| `frac_c` (TOP windows that random stars also see as a brightening) | H1 at least 0.30 | 0.010 (null 99th percentile of `c_w` 0.43, TOP median -0.007) |
| edge share (event within 1 d of a segment edge) | H3 at least 0.50 | 0.16 (random expectation 0.13, binomial `p` = 0.26); CTRL 0.37 |
| repeating and harmonic share (real/flipped period 1, 0.5, 2 and at least 3 events) | H2 at least 0.70 | 0.01 (CTRL 0.085) |
| sky nearest-neighbour distance of TOP | H5 below the null's 5th percentile | 0.056 deg against null 5th percentile 0.41 deg, `p` = 0.001 |
| shards holding a star above SNR 200 | H5 concentrated | 106 against null median 130 (5th percentile 123), `p` = 0.001 |
| TESS magnitude, TOP versus CTRL | H6 `p` < 0.01 | `p` = 0.13 (medians 11.9 and 12.1) |
| local density, TOP versus CTRL | H6 `p` < 0.01 | `p` = 0.63; tail share densest decile 0.0070 against sparsest 0.0086, ratio 0.82 |

**Verdicts by the pre-registered rule:** H1 REFUTED, H2 REFUTED, H3 REFUTED, H5 REFUTED (its time-overlap condition failed),
H6 REFUTED. Stars explained by a supported hypothesis: 0 of 100. **Overall: FAIL** (no pre-registered hypothesis explains
the tail).

What the measurements do show, none of it predicted: in the TOP stars the flipped signal is ONE event (median events with
data 1, the dominant event's share of the positive per-event SNR median 1.0, median 12 binned points inside it). The best
flipped duration is 0.081 d for most (78 of 100), not the 0.2 d the 15 highest of the issue had; the periods (median
15 d) are longer than most stars' data, as a single event allows. The flux errors are not too small (median error to
scatter ratio 1.26 in TOP, 1.29 in CTRL). The TOP stars are packed on the sky (0.056 deg nearest-neighbour distance against
0.41 deg for random sets) while their event times are not shared. The nearest-neighbour packing and the shard
concentration are significant but my rule made H5 depend on a shared time, which is absent.

### Post hoc (written after seeing the table of TOP stars; not part of the rule)

The sorted TOP table showed stripes of nearly constant declination whose event times fall steadily with right ascension,
for example four stars at declination 14.2 with events at BTJD 4023.7, 4016.1, 4014.3 and 4012.5 for right ascension
81.98, 83.76, 84.19 and 84.58 degrees. A single event per star, at the time a straight line through the sky reaches the
star, is what an object moving across the field would give (a minor planet, an asteroid, passing through each star's
aperture; camera 1 looks near the ecliptic). `scripts/posthoc_flipped_tail_tracks.R` groups the TOP stars by declination
(groups split at a 0.15 deg gap) and fits event time against right ascension, with a permutation p-value; the same grouping
on 100 CTRL stars is the scale (`plans/flipped_tail_posthoc_tracks.csv`):

- TOP: four groups with 22, 35, 13 and 5 stars have R squared 0.9993, 0.9997, 0.99997 and 0.9999, slopes of -3.5, -4.3,
  -3.9 and -4.4 days per degree (about 0.23 to 0.28 deg per day, the speed of a main-belt minor planet in a TESS field),
  permutation `p` of 0.0005, 0.0005, 0.0005 and 0.006. Two groups (11 and 8 stars) show no line.
- CTRL: five groups, R squared 0.005 to 0.17, `p` 0.38 to 0.80.

So 75 of the 100 TOP stars lie in groups where event time is a straight line in right ascension. That is a post hoc
hypothesis (call it H7, moving objects). It was suggested by the data I was looking at, so it is NOT a result of the
plan; it needs its own pre-registered test (an ephemeris query for known minor planets over these tracks, and the
prediction that stars not on a track have none of the tail).

### Fix

No fix was written or run. The plan allows one only when a pre-registered cause that a setting can remove is SUPPORTED, and
none was. A cross-star mask (H1) would do nothing for single events at different times. The post hoc H7 points to a
different kind of fix (a rule that rejects a flipped signal that is a single event, `min_events` of plan 0013 already
exists but was measured as ambiguous at main's scale; or removal of cadences along a detected track), which needs its own
pre-registration and an injection-recovery test before and after. Injection recovery before and after: not done, for that
reason. Decision for ISSUES #24: the cause is partly identified (single events, probably moving objects), not yet fixed;
the cutoff of 95.4 at CCD scale should be read as set by moving objects until H7 is tested.

### Checks made to fail once on purpose

Recorded as assertions in `tests/testthat/test-flipped-tail.R` (each both ways): a stored SNR changed by 1 percent is not
reproduced; windows identical in 30 synthetic stars give `p` below 0.01 and independent windows above 0.05; a brightening
added to 60 synthetic stars gives `c_w` above 3 and none gives about 0; a hand-made segment gives the known edge distances;
a tail confined to 3 shards is flagged (`p` < 0.01) and a spread one is not; a tight cluster on the sky is flagged and a
random set is not; a straight-line time track is flagged and shuffled times are not; with fewer than 95 TOP or 190 CTRL
stars read every verdict is INDETERMINATE; the CTRL set never holds a TOP star.
