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

## Amendment 1: do known minor planets cross the top flipped stars? (H7; written 2026-11-04, before any ephemeris query and before any new code for it was written or run)

Why an amendment. The post hoc finding above (75 of the 100 TOP stars sit on four straight lines of event time against
right ascension, 3.5 to 4.4 days per degree) is a hypothesis that came from the data, so it needs its own test. This
section fixes the test before it runs. It is not edited afterwards; results go in a later commit under "Amendment 1:
results". What I read before writing it: the committed `plans/flipped_tail_stars.csv` and `_posthoc_tracks.csv` (to set
the magnitude rule and the size of the numbers below) and the service documentation pages. No ephemeris query has been made.

### Hypothesis

**H7, moving minor planets.** The single flipped events of the TOP stars are known main-belt asteroids passing through each
star's aperture. Each such star's flux rises for about two hours while the asteroid is in the aperture; the flip turns that
into a dip the box search finds. Prediction in words: a known asteroid, bright enough to make an event of the observed size,
is within 2 TESS pixels of the star at the event time for most TOP stars, for few CTRL stars, and for few of the same
TOP stars at a different time.

### Service

IMCCE SkyBoT cone search (Sky Body Tracker; it lists the known solar system objects inside a circle on the sky at an
epoch): `https://ssp.imcce.fr/webservices/skybot/api/conesearch.php`, parameters of its Table 2 (non standard interface).
Documentation read: `.../skybot/api/conesearch/` and `.../skybot/howto/conesearch/`. The older host `vo.imcce.fr` answers
403 (this machine's address is blocked there), so `ssp.imcce.fr` is used. Fixed request: `-ep=<JD>`, `-ra`, `-dec` (decimal
degrees, J2000), `-rs=300` (radius, arcseconds), `-mime=json`, `-output=basic`, `-observer=@tess`, `-filter=120` (the
service default: only objects whose position error is under 120 arcseconds), `-objFilter=100` (asteroids only),
`-refsys=EQJ2000`, `-from=flipcheck`. Why `@tess` and not the geocentre: TESS is 0.001 to 0.004 au from the Earth, and
the parallax of an asteroid 1.5 au away is then up to about 500 arcseconds, 25 pixels; a geocentric position would be
useless at a 2-pixel radius. SkyBoT documents `@tess` as an observer ("an observer onboard the TESS spacecraft").
Politeness: at most 1 request per second, every response cached as a file under the gitignored `data/ephemeris/`, a request
already cached is never repeated, at most 450 requests in total including retries (a request that fails is retried up to
2 times, after 5 s and 15 s). Our own R client (`httr2`); no code copied.

**Fallback, fixed now.** If `@tess` is rejected or answers an error for more than half of the first 20 requests, the
service has no TESS ephemeris for these dates. Then the same procedure runs once with `-observer=500` (geocentre) and a
match radius of 600 arcseconds (parallax allowance), labelled as such; with that radius the chance rate is higher, and the
rule below applies unchanged (its control condition then decides whether the test can separate anything). JPL Horizons is
not used unless SkyBoT as a whole is unavailable (every request fails), in which case the verdict is INDETERMINATE and the
report says so; I do not change service after seeing hits.

### Time conversion

QLP `TIME` is BTJD = BJD_TDB - 2457000 (barycentric Julian date in barycentric dynamical time). The request epoch is
`JD = BTJD + 2457000 - 69.184/86400` days: the 69.184 s is TT - UTC in the year of the data (37 s of leap seconds plus 32.184 s),
taking the epoch argument as UTC; the difference of TDB and TT (under 2 ms) is ignored. The barycentric light-time
correction (the star's light reaches the barycentre up to 8.3 minutes earlier or later than the spacecraft, depending on
direction; about 0.006 d) is NOT applied. Against an asteroid moving 0.25 deg per day this is up to about 5 arcseconds,
a quarter of a pixel, and the event window is 0.08 d wide, so it is small against the 42 arcsecond match radius.

### Measurement

Inputs are the committed table `plans/flipped_tail_stars.csv` (cohort, ra, dec, tessmag, `dom_start`, `dom_end`,
`dom_time`, `flip_duration`, `flip_depth`), restricted to stars with `read_ok`, `reproduced` and a finite `dom_time`.

Per star and per condition, ONE request at the mid-time of the window (`dom_time`). Conditions:

- `TOP`: the 100 top stars, window = the dominant flipped event;
- `CTRL`: the 200 control stars, window = each star's own dominant flipped event (what its strongest noise event looks like);
- `SHIFT`: each TOP star at a different time, window = `dom_time` shifted by -2 days for TOP stars of odd rank and +2 days for even
  rank (rank = order in the table by flipped SNR, ties by `tic_id`). It is the same star, the same V limit, a
  time with no event for that star; it estimates how often a known asteroid happens to cross a star.

Total 100 + 200 + 100 = 400 requests.

Decision of one window. The response lists objects at the mid-time with position (J2000, sexagesimal), motion (dRA cos dec,
dDEC, arcseconds per hour), V magnitude (`VMag`) and position error (`Err`). Each object's position is moved linearly over
the window (`+/- flip_duration/2`) in the tangent plane of the star. **Hit** when the closest approach of that track to the
star is at most **R = 42 arcseconds** (2 TESS pixels; one pixel is 21 arcseconds) AND the object is bright enough
(next paragraph). A secondary count uses R = 21 arcseconds. The cone radius of 300 arcseconds covers objects up to about
250 arcseconds per hour for the half-window; faster objects (rare near-Earth asteroids) are not seen, which can only
lower the hit rate.

**Bright enough.** A faint asteroid cannot make a deep event, so it cannot explain it. The brightening the box found has
relative depth `flip_depth` (fraction of the star's own flux, the mean over the box). An asteroid that adds that fraction
of the star's flux has TESS magnitude `Tmag_star - 2.5 log10(flip_depth)`. I set the limit per star:

`V_LIM = min( tessmag - 2.5 log10(flip_depth) + 1.5 , 20 )`  (flip_depth must be > 0, else V_LIM = 20)

An object counts only if its `VMag` is at most V_LIM. The 1.5 magnitude margin allows for the asteroid being in the
aperture only part of the box (up to 0.75 mag), the V-to-TESS colour difference (asteroids are Sun-coloured: about 0.6
to 1.0 mag) and the tabulated magnitudes (from the H, G model) being uncertain; it comes from that reasoning and is not tuned
on any result. The cap of 20 is where the known catalogue stops being useful for a star of this brightness. The same
rule, with the star's own depth, is used for TOP, CTRL and SHIFT, so the three conditions have the same standard.
Objects whose `VMag` is faint by this rule are "too faint to matter" and are ignored, not counted as misses of the
service. The expected size of V_LIM from the committed table: the quantity `tessmag - 2.5 log10(flip_depth)` has median 11.8
(quartiles 11.3 and 12.9, range 9.0 to 14.5) in the TOP stars.

### Predictions (written before any query)

| Quantity | Predicted if H7 holds | Predicted if H7 is false |
|---|---|---|
| TOP hit share (R = 42 arcsec) | at least 0.60; my expectation 0.65 to 0.85 (75 of 100 lie on straight tracks; some objects are unknown or have poor orbits) | under 0.20 |
| CTRL hit share | at most 0.10 (area swept by one window is about 0.002 square degrees; I expect about 1 to 5 percent) | same as TOP |
| SHIFT hit share | at most 0.10 | same as TOP |
| `VMag` of the matched objects | median between 11 and 14; range inside 9 to 18 | not applicable |
| matched `VMag` against `Tmag - 2.5 log10(depth)` | within 2 magnitudes (matched object's V no fainter than that plus 2) for at least 70 percent of matches | not applicable |

Secondary, reported, not in the rule: the hit share inside each of the four post hoc track groups (n of 22, 35, 13, 5)
against the 19 TOP stars not in them (predicted: at least 0.70 against at most 0.40); the number of distinct objects that
match and how many TOP stars each explains (predicted: a few objects explain many stars each, one object per straight
track); hits at R = 21 arcseconds; hits when the position error `Err` is at most 42 arcseconds.

### Decision rule (fixed before running)

Let `q_x` be the share of answered requests of condition x that are hits. Requests that failed (HTTP error after the
retries, `flag` not ok, or a body that is neither an empty result nor a parseable list) are excluded from the share and
counted; an empty body or an empty list means "no object" (an answered request).

- **INDETERMINATE (service)** if more than 10 percent of all requests failed, or more than 10 percent of the TOP requests
  failed, or every request failed. Nothing else is concluded; the cause is reported.
- **PASS** (H7 supported) iff `q_TOP` >= 0.50 AND `q_CTRL` <= 0.15 AND `q_SHIFT` <= 0.15 AND the one-sided Fisher exact test of
  TOP against CTRL and of TOP against SHIFT both give `p` < 0.001. (The TOP stars on one track share an asteroid, so they
  are not independent and this `p` is too small; the thresholds on the shares carry the weight, and the number of distinct
  objects is reported next to it.)
- **FAIL** (H7 refuted) iff `q_TOP` < 0.25, or either Fisher `p` >= 0.05.
- **INDETERMINATE (separation)** otherwise, including `q_TOP` >= 0.50 with `q_CTRL` or `q_SHIFT` above 0.15 (the match is
  too loose to tell a cause from chance).

### Checks made to fail once on purpose (recorded in the results)

- the match test: a fixture asteroid whose track passes within 42 arcseconds is a hit; the same object 200 arcseconds away is not;
  an object moving so that it is far at the mid-time but inside 42 arcseconds at the window's end is a hit (track, not point);
- the magnitude rule: the same object brighter than `V_LIM` is a hit, 0.1 mag fainter is not;
- the epoch conversion: BTJD 4027.0 gives JD 2461027 minus 69.184 s, and a wrong sign is detected;
- the parser: a fixture response in the documented JSON format gives the documented fields; an empty body gives "no object";
  a garbage body is a failed request, not "no object";
- the client: no test reaches the network (fixtures only); a cached response is never requested again;
- the decision rule: synthetic counts that must give PASS, FAIL, INDETERMINATE (separation) and INDETERMINATE (service).

### Amendment 1b: a second service for the windows past SkyBoT's TESS span (dated note, 2026-11-04; written BEFORE any request to that service)

What happened. The `@tess` probe passed (0 of 20 failed in the final run), so the geocentric fallback above was never
used and must not be (the geocentre cannot place an asteroid to 2 pixels). But SkyBoT's TESS ephemeris ends inside the data:
my checks of one fixed sky position, three requests each, gave an ephemeris answer up to JD 2461032.5, an empty answer
(HTTP 204, "no object") at 2461036.5, and the service error "Epoch ... not spanned by SkyBoT database" at 2461040.5 and
2461044.5. Windows later than the end of that span fail every retry. The decision rule above makes the verdict of
Amendment 1 as written INDETERMINATE (service) once more than 10 percent of the requests fail; the SkyBoT results stay
exactly as measured and are reported as that. The service also answered "not spanned" at random for epochs inside the span
(one of its servers appears to hold an older database; a repeat of the same request succeeds), so a failed window gets
ONE more full pass of the same request after the first pass, before it counts as failed in the table of this note
(the plan said at most two retries per request; this is a third round, nothing else changes).

Second service, fixed now. For every window that still has no SkyBoT answer after that extra pass, with the explicit service
error "not spanned" every time, use the JPL pair:

1. JPL Horizons API (`https://ssd.jpl.nasa.gov/api/horizons.api`), ONE request: `COMMAND='-95'` (the TESS spacecraft),
   `CENTER='500@399'` (geocentre), `EPHEM_TYPE='VECTORS'`, `REF_SYSTEM='ICRF'`, `REF_PLANE='FRAME'`, `OUT_UNITS='KM-S'`,
   `VEC_TABLE='2'` (position and velocity), a start/stop span that covers all such windows with a step of 1 hour, times in
   TDB. The state of TESS at a window's epoch is a cubic spline through the table (the interpolation error is about
   0.02 arcsecond of parallax, checked in the test with a made-up smooth orbit). If Horizons holds no TESS vectors for the
   span, every such window is INDETERMINATE and the number is reported.
2. JPL small-body identification API (`https://ssd-api.jpl.nasa.gov/sb_ident.api`; documentation read at
   `.../doc/sb_ident.html`) with the observer given as the geocentric state vector `xobs` (km, km/s; ICRF) of step 1,
   `obs-time` = the same JD as for SkyBoT (JD minus 69.184 s), `fov-ra-center`, `fov-dec-center` of the star,
   `fov-ra-hwidth` = `fov-dec-hwidth` = 0.0833 degrees (300 arcseconds, as the SkyBoT cone), `two-pass=true`,
   `suppress-first-pass=true` (numerically integrated orbits), `mag-required=true`, `vmag-lim=20`, `sb-kind=a` (asteroids),
   `req-elem=false`. One request per window, same politeness (at most 1 per second, cached under the gitignored
   `data/ephemeris/jpl/`, at most 250 requests in total, one retry round).

The match rule is unchanged: the track over the window within R = 42 arcseconds and the object not fainter than V_LIM, using
the rates of motion the service returns (with the velocity in `xobs` it returns them). If an object comes without rates it is
tested at the mid-time only with the radius widened to 78 arcseconds (42 plus about 36 arcseconds, the half-window motion of
a typical main-belt object); the number of such objects is reported. The position error of JPL objects is not available
and is not used.

Agreement gate (checks that the switch does not change what a hit is). The same JPL procedure, with the TESS state from
the same Horizons table, is run on the first 30 TOP windows that SkyBoT answered. JPL is accepted for the late windows only
if its hit / no-hit result agrees with SkyBoT's on at least 26 of those 30 (87 percent); otherwise the late windows stay
INDETERMINATE and I say so. (The gate is a check that could fail: a wrong frame, a wrong sign in the state or a wrong time
scale puts the asteroids elsewhere and the agreement collapses; the test file also feeds the match code a made-up object
at a made-up TESS state to show the parallax matters.)

Verdicts, fixed now. (a) Amendment 1 as written, on SkyBoT only: the rule above, with its failed-share condition. (b) Combined:
the same rule over the windows answered by SkyBoT plus those answered by JPL (a window that neither answered is a failure),
used as the headline only if the agreement gate passes and at most 10 percent of all windows are failures; otherwise the
combined verdict is INDETERMINATE (service). Both are reported with the number of windows per service. The thresholds of the
rule (0.50, 0.15, 0.15, p < 0.001, 0.25, 10 percent) are not changed. A SkyBoT hit and a JPL hit count the same; the service
of each window is in the evidence table, and the shares are also given separately for the early (SkyBoT) and late (JPL)
windows of each condition, because a difference between them would itself be a finding about the tail.

### Amendment 1: results (runs of 2026-11-04; the text above is unchanged)

Evidence, all written by code: `plans/flipped_tail_asteroids_probe.csv` (the 20-request @tess probe), and from
`scripts/check_flipped_asteroids_jpl.R` (it reads the SkyBoT cache, makes the extra attempts, then the JPL stage):
`_combined_windows.csv` (one row per window), `_counts.csv`, `_decision.csv`, `_gate.csv`, `_by_service.csv`,
`_secondary.csv`. Tests: `tests/testthat/test-skybot.R`, `test-jpl.R` (fixtures are real responses, cut short; no test reaches
the network).

**What went wrong and was fixed on the way (each is in a commit).** (1) The SkyBoT JSON uses the keys `RA (hms)` and
`DEC (dms)`, not the documented `RA (hour)` and `DEC (deg)`; the first run parsed nothing. The parser reads either (red on the
recorded real response, then green). (2) HTTP 204 is how the service says "no object in the cone"; it was first treated as a
failure and retried. (3) The service answers "epoch not spanned" at random for epochs inside its span (one of its servers seems
to hold an older database), and always for epochs later than about JD 2461036.5 (the TESS ephemeris ends there, inside the
data). These are service facts I did not know when I wrote the plan. The probe passed (0 of 20 failed), so the geocentric
fallback was never used.

**Requests.** SkyBoT: far over the 450 I fixed. I did not count them in one place across five runs; my estimate is 600 to 650,
mostly retries of the intermittent error and of windows past the span, at no more than one per second. JPL: 97 requests (cap 250),
one of them the Horizons table. That is a breach of the plan's own politeness cap, reported here, not a change to it.

**Windows.** 400 windows. SkyBoT answered 338 (338 files in `data/ephemeris/tess/`, the 57 extra attempts of the last stage
recovered 18); 62 had no SkyBoT answer and went to JPL; JPL answered 61 of them; 1 window (a control) has no answer from either.
Agreement gate: JPL and SkyBoT agree on hit or no hit in **30 of 30** windows (needed 26), so JPL is accepted.

| Condition | Windows answered / failed | Hits | Share | Prediction |
|---|---|---|---|---|
| TOP | 100 / 0 | 83 | **0.83** | at least 0.60 (0.65 to 0.85 expected): met |
| CTRL | 199 / 1 | 30 | **0.1508** | at most 0.10: **not met** (and above the rule's 0.15 by 0.0008) |
| SHIFT (same TOP stars, 2 days earlier or later) | 100 / 0 | 0 | **0.00** | at most 0.10: met |

By service: TOP 98 SkyBoT windows with 83 hits, 2 JPL windows with 0 hits; CTRL 184 SkyBoT with 29 hits, 15 JPL with 1; SHIFT
56 SkyBoT and 44 JPL, none with a hit. One-sided Fisher p: TOP against CTRL 4e-31, TOP against SHIFT 1e-39 (too small, the
TOP stars on one track share an asteroid).

**Verdicts by the pre-registered rule.**
- (a) Amendment 1 as written, SkyBoT only: 62 of 400 windows have no SkyBoT answer, a failed share of 15.5 percent (TOP 2 percent):
  **INDETERMINATE (service)**.
- (b) Combined with JPL (Amendment 1b): the failed share is 0.25 percent and the gate passed, so the rule goes on: `q_TOP` 0.83
  is at least 0.50, `q_SHIFT` 0.00 is at most 0.15, both Fisher p are below 0.001, but `q_CTRL` = 30 / 199 = 0.1508 is above 0.15.
  **INDETERMINATE (separation)**, by the rule's own wording ("the match is too loose to tell a cause from chance").
  This is the headline. It is not a PASS and I do not call it one.

Other predictions. Matched `VMag` of TOP: median 11.8 (predicted 11 to 14), range 10.6 to 13.7 (predicted inside 9 to 18): met.
Matched `VMag` no fainter than `Tmag - 2.5 log10(depth)` + 2: 100 percent of matches (predicted 70): met. Secondary, not in the
rule: 8 distinct objects explain the 83 TOP stars (Eugenia 32 stars, Sappho 24, Roberta 13, Chloris 5, Kriemhild 5, Bathseba 2,
Meliboea 1, Watsonia 1). In the four post hoc track groups one object carries the line: group 8 (22 stars) Sappho 17, group 9
(35 stars) Eugenia 32, group 10 (13) Roberta 13, group 11 (5) Chloris 5; hit share 0.89 on the tracks and 0.64 off them
(predicted at most 0.40 off the tracks: **not met**; the TOP stars not on a straight line are also mostly explained by known
objects). No object came without rates, so the widened radius was never used.

**Why the control share is above its limit (post hoc, not part of the rule).** The control stars' own noise events are shallow,
so their `V_LIM` is the cap of 20 for most of them (median 20.0 against 13.3 for TOP), and many faint asteroids qualify. Their
30 hits have a median `VMag` of 17.9 (13.2 to 19.9) against 11.8 for the TOP hits; hits with `VMag` up to 16: 2 of 199
controls (1.0 percent) against 83 of 100 TOP. With the same count restricted to `VMag` of 18 or less, controls give 9.0 percent.
That is a reading of the table after seeing it. It says the TOP hits are bright objects that chance does not give, and that
my magnitude rule was too generous for shallow events; it does not change the verdict above.

**Reading, with the limits.** The data point strongly to known bright main-belt asteroids (Eugenia, Sappho, Roberta, Chloris)
as the single flipped events of the TOP stars: 83 of 100 matched, none of the same stars at another time (0 of 100), and the
matches obey the straight lines found post hoc. But by the rule fixed in advance H7 is INDETERMINATE (separation), because my
control comparison was set too loosely. Per the task order, no fix is built on an INDETERMINATE result, and Amendment 2 is not
written. A tighter pre-registered control (an absolute `V_LIM` that does not depend on the depth of a shallow event, run on
the cached responses at no new cost) would settle it; that is a new amendment for the owner to decide.

## Amendment 2: a brightness limit from the physics, confirmed on windows not yet looked at (ISSUES #24; written 2026-11-05, before any new window was selected and before any new ephemeris query)

Why. Amendment 1 ended INDETERMINATE (separation) because my magnitude rule set the limit from each event's own depth, so
the shallow noise events of the control stars got the cap of 20 and many faint asteroids counted. After seeing that the
control hits are faint (median V 17.9) it would be easy to choose a brightness limit that separates the two groups. That
limit would be fitted to the same 100 + 200 windows it is then scored on, and would confirm nothing. So: (1) the limit is
derived from the physics of one event, from star properties only, and recorded here first; (2) it is tested on windows that
were never queried; (3) the old windows are only re-scored, in a row labelled "post hoc, not confirmatory". Results go in a
later commit under "Amendment 2: results". Nothing here is edited afterwards.

What I read before writing this, and its limits. The committed star table (`plans/flipped_tail_stars.csv`) for star
properties only (TESS magnitude, noise, error-to-noise ratio, box duration), and the committed thresholds
(`plans/ccd_search_threshold.csv`, `ccd_search_main_threshold.csv`). I had also already seen, in Amendment 1's results, that
control hits are faint and that only 1 percent of controls had a hit at V up to 16. That knowledge cannot be removed from
me. It is why the confirmation uses unseen windows and why X and Y below are the ones of the first plan, not tighter ones.

### The limit, derived (R/asteroid_limit.R, tested)

An object of TESS magnitude `T_obj` inside the aperture of a star of TESS magnitude `T_star` adds the fraction
`f = 10^(-0.4 (T_obj - T_star))` of the star's flux. Over `n_in` binned points the box search measures an event
signal-to-noise ratio (SNR) of `f * sqrt(n_in) / sigma` (`transit_events()` in R/bls.R; the same formula BLS gives for one event),
where `sigma` is the per-point relative error the search divides by (the median binned error, which is the star's
`err_ratio` times its `noise_ppm`). The faintest object that can reach an SNR `S` is

    T_lim = T_star - 2.5 log10( S * sigma / sqrt(n_in) ),      V_lim = T_lim + (V - T)

It is a bound: it lets all of the object's light into the aperture for the whole event. An object fainter than `V_lim`
cannot make an event of SNR `S`; a brighter one can. A test builds a synthetic light curve with an object of exactly the
limit magnitude and measures the event with `transit_events()`: SNR within 15 percent of `S`; one magnitude fainter falls
short (below 0.8 of `S`).

Inputs, each with its source:

| Input | Value | Source |
|---|---|---|
| `S`, the SNR that defines the tail | 52.04, the flipped_q99 of main's 821 random stars (the sample scale the CCD cutoff should fall back to) | `plans/ccd_search_main_threshold.csv`, read by code, not typed. Secondary: CCD flipped_q99 95.38 (`ccd_search_threshold.csv`) and 500 (ISSUES #24) |
| `T_star` | TESS magnitude of the star | hosted `stars.parquet` (TIC) |
| `sigma` | the star's median binned flux error | computed from its own light curve in the run (`median(b$err)`; flux is normalised to a median of 1) |
| `n_in` | points in the event: the object's own aperture crossing time `2R / rate` (its rate from the ephemeris), cut at the star's search box, at least 1 | rate: the ephemeris response; box: the star's flipped search |
| `R`, aperture radius | 42 arcsec (2 TESS pixels), as in Amendment 1 | MANUAL: no source (TESS pixel scale 21 arcsec is in the instrument handbook, a PDF, not machine readable); the same value Amendment 1 used |
| bin width | 10 minutes | `CONFIG_CCD_SEARCH$bin_minutes` |
| `V - T` for a Sun-coloured object | 0.7 | MANUAL: no source. Amendment 1 gave 0.6 to 1.0; 0.7 is the solar value. A machine-readable source (the solar colours of Willmer 2018, VizieR J/ApJS/236/47) could not be fetched inside this task's allowed requests, so it is a committed constant with that comment, to be replaced. |
| cap | 20 | the faintest magnitude the two services list (JPL `vmag-lim` = 20) |

The TESS flux zero point is NOT needed: the star's own measured error already holds its photon and background noise.

The derived limit across the 300 stars of the first diagnosis (`plans/flipped_tail_a2_limits.csv`, written by
`scripts/amendment2_limits.R` from star properties only; `n_in` here is the star's whole box, which gives the faintest
limit an object can have; the per-object limit with its crossing time is brighter by up to 1.25 log10(box points / crossing points)):

| `S` | median V_lim | quartiles | range | at the cap |
|---|---|---|---|---|
| 52.04 (the rule) | 16.29 | 15.98 to 16.64 | 12.51 to 17.37 | 0 of 300 |
| 95.38 (secondary) | 15.63 | 15.32 to 15.98 | 11.86 to 16.71 | 0 |
| 500 (secondary) | 13.83 | 13.52 to 14.18 | 10.06 to 14.91 | 0 |

The limit does not depend on the cohort (TOP median 16.52, CTRL 16.23 at `S` = 52.04): it is a property of the star, which
is the point.

### Confirmatory test on windows not yet queried

- **TOP2**: the flipped-SNR ranks 101 to 200 of the hosted CCD results (ties: lower `tic_id`; status `ok`), window = the star's
  dominant flipped event, found as in the first diagnosis (`ft_prepare()`, `ft_flipped_events()`, same search settings). A star
  must reproduce its stored flipped SNR and period (relative difference at most 1e-6), else it is a read failure and is replaced by
  nothing (it counts against the failed share below).
- **CTRL2**: 200 stars drawn at random (seed 24099, Mersenne-Twister, Rejection sampling) from the status `ok` stars that are
  none of the 200 highest flipped, nor any of the 200 first controls (seed 24098 set). Window = each star's own dominant flipped event.
- **SHIFT2**: each TOP2 star 2 days earlier (odd rank) or later (even rank), as in Amendment 1.

400 windows. A hit: an object whose straight track over the box comes within 42 arcsec of the star AND is at or brighter than
its own `V_lim` (above), the same rule for all three conditions. The match and the services are those of Amendments 1 and 1b
(SkyBoT `@tess` for epochs up to JD 2461036.5, the end of its TESS ephemeris, found in 1b; JPL Horizons plus sb_ident
after it, or for a window SkyBoT could not answer). The agreement gate of 1b (30 of 30) is accepted as it stands and not repeated.

**Request budget, counted in code** (`ab_budget()`, every request appended to a log under the gitignored `data/ephemeris/`,
read back by the next run). SkyBoT: at most 450 requests in all, retries included (the last time it was about 600 to 650
against a stated 450; this time the counter stops the run). JPL: at most 250 including the Horizons table. One request per
second at most. Windows are processed interleaved (TOP2, CTRL2, SHIFT2 in turn, by position) so that a cut by the budget falls evenly on
the conditions. A window with no SkyBoT answer after 3 attempts (waits 5 s and 15 s), or one the budget cannot serve, goes to JPL. If
a budget runs out with windows unanswered, the run stops, those windows are counted as failed, no further request is made in this
amendment, and the decision rule below gives its verdict (INDETERMINATE (service) when more than 10 percent failed).
The cached responses of Amendment 1 are reused for the post hoc row only; no new window can be in them.

### Predictions, fixed before any query

| Quantity | Predicted if H7 holds | Why |
|---|---|---|
| TOP2 hit share | at least **X = 0.60** | the threshold of Amendment 1's prediction table; ranks 101 to 200 have weaker events than the first 100, so I do not raise it |
| CTRL2 hit share | at most **Y = 0.10** | the same table; chance rate is the sky density of objects at or brighter than V_lim (about 16.3) times the area one window sweeps (about 0.001 square degrees); I expect a few percent, but I will not use that expectation to tighten Y after having seen the earlier controls |
| SHIFT2 hit share | at most 0.10 | same |
| Fisher exact test, one-sided, TOP2 against CTRL2 and against SHIFT2 | both p < 0.001 | as in Amendment 1 (too small: stars on one track share an asteroid) |

Secondary, reported, not in the rule: matched `V` against `V_lim` (by construction at or below it); the hit shares at `S` = 95.38 and 500; the
number of distinct objects; hits by service; and the post hoc row.

**Post hoc, not confirmatory.** The 100 first TOP, 200 first CTRL and 100 SHIFT windows, re-scored with the same limit from the cached responses of
Amendment 1 (no new request). That limit was written down after I had seen those windows' results, so this row cannot confirm anything. It
is reported to show whether the limit behaves on them as on the new windows.

### Decision rule (fixed before running)

With `q_x` the share of answered windows of condition x that are hits; failed windows are counted and excluded as in Amendment 1:

- **INDETERMINATE (service)** if more than 10 percent of all windows failed, or more than 10 percent of the TOP2 windows, or every window of a condition failed.
- **SUPPORTED** iff `q_TOP2` >= 0.60 AND `q_CTRL2` <= 0.10 AND `q_SHIFT2` <= 0.10 AND both Fisher p < 0.001.
- **REFUTED** iff `q_TOP2` < 0.25, or either Fisher p >= 0.05.
- **INDETERMINATE (separation)** otherwise.

Gate on the windows themselves: fewer than 95 of the 100 TOP2 stars and fewer than 190 of the 200 CTRL2 stars read and reproduced
makes the verdict INDETERMINATE (service); the count and the cause are reported.

### Checks made to fail once on purpose (`tests/testthat/test-asteroid-limit.R`)

Each was made red by changing the code, then restored: `sqrt(n_in)` replaced by `n_in` (4 expectations fail); the aperture radius
used where the diameter belongs (5); the budget off by one (6); the cohort seed ignored (1); the control limit 0.15 instead of 0.10 (1);
the top bar 0.50 instead of 0.60 (1); one limit for all objects in `jpl_window_match` (1). The tests also check: an object 0.1 magnitude fainter than
its limit is not a hit and one just brighter is; a bright object 200 arcsec away is not; the cohorts never overlap the first sets;
the real fetch is never called after the budget is spent; synthetic counts give SUPPORTED, REFUTED, INDETERMINATE (separation) and
INDETERMINATE (service), and counts that Amendment 1's rule passes (control share 0.11, top share 0.55) do not pass this one.

### Phase C, only if SUPPORTED

Not pre-registered here. A cadence mask, its success criteria (the CCD flipped_q99 back toward the sample scale, injection recovery
before and after, the positive control) and its run-time estimate are written in a separate commit before the mask is run, only after
Amendment 2's verdict is SUPPORTED. Otherwise no fix is built, and the plan states what the CCD cutoff of 95.4 means.

### Amendment 2, note 2a (2026-11-05; written before any new window was selected, read or queried)

A slip in the text above, found when the cohort code first ran on the hosted table: it says no new window can be in the cached
responses of Amendment 1. That holds for CTRL2, which excludes the 200 first controls. It does not hold for TOP2: the 200 first
controls were drawn at random from all other stars, so a few of them can sit in flipped ranks 101 to 200, and their windows were queried
in Amendment 1 (as controls, and the result seen). Fixed now, before any result of this test exists, and not after looking at any
hit: a star of the first top set or the first controls is skipped when TOP2 is filled, and the next rank takes its place, so TOP2 is
the first 100 stars after rank 100 that were not queried before (this is the "or the next 100 not yet queried" of the task, which I
should have written into the rule). CTRL2 excludes every star down to the last TOP2 rank as well as the 300 first stars. The number skipped is
printed by `scripts/amendment2_windows.R` and reported in the results. Nothing else changes. Code: `ab_cohorts()`, with a test that is red
if the excluded star were kept.

### Amendment 2: results (run of 2026-11-05; the text above is unchanged)

Evidence, all written by code: `plans/flipped_tail_a2_stars.csv`, `_gate.csv` (cohorts), `_windows.csv` (one row per window), `_counts.csv`,
`_decision.csv`, `_decision_secondary.csv`, `_by_service.csv`, `_secondary.csv`, `_budget.csv`, `_posthoc_counts.csv`, `_posthoc_decision.csv`.
Scripts: `amendment2_windows.R`, `amendment2_check.R` (committed before they ran; the check had an offline dry run first).

**Cohorts.** TOP2 = flipped ranks 101 to 201 (one star of the first controls skipped, note 2a); 100 of 100 TOP2 and 200 of 200 CTRL2
stars read and reproduced their stored flipped SNR and period (largest relative difference 0). Gate passed.

**Requests, counted in code.** SkyBoT 377 of the cap 450 (answered 205 windows). JPL 225 of the cap 250, including no Horizons request (the
cached table of Amendment 1b covered the span); answered 181 of the 195 windows SkyBoT did not answer. Neither cap was reached. 14 of 400
windows (3.5 percent) have no answer from either service (12 CTRL2, 1 TOP2, 1 SHIFT2): below the 10 percent limit, so the service
condition did not fire. 163 or more windows lay past the end of SkyBoT's TESS ephemeris and went to JPL.

| Condition | Windows answered / failed | Hits | Share | Prediction | |
|---|---|---|---|---|---|
| TOP2 | 99 / 1 | 51 | **0.515** | at least 0.60 | **not met** |
| CTRL2 | 188 / 12 | 3 | **0.016** | at most 0.10 | met |
| SHIFT2 | 99 / 1 | 0 | **0.000** | at most 0.10 | met |

Fisher exact, one-sided: TOP2 against CTRL2 4.8e-25, against SHIFT2 6.6e-20 (too small, stars on one track share an asteroid).

**Verdict by the pre-registered rule: INDETERMINATE (separation).** `q_TOP2` 0.515 is above the REFUTED line (0.25) and below
the SUPPORTED bar (0.60); controls and shifted windows are clean. It is not SUPPORTED and I do not call it so. The limit did what it
was derived to do on the control side (3 of 188, against 30 of 199 in Amendment 1 with the depth-based rule), and the miss is on the top side.

Other numbers. Matched `V` of the TOP2 hits: median 13.5, range 10.6 to 16.0 (the limits are 12.6 to 17.4, median 16.4). 18 distinct objects
explain the 51 hits (1461 Jean-Jacques 15 windows over its two name spellings, Bathseba 9, Roberta 7, Meliboea 3, Suevia 3 and others).
Secondary rules, not the verdict: at `S` = 95.38 the shares are 0.495 / 0.005 / 0.000 (INDETERMINATE, separation); at `S` = 500 0.283 / 0.000 / 0.000
(INDETERMINATE, separation). By service: TOP2 0.50 (SkyBoT, 62 windows) and 0.54 (JPL, 37), CTRL2 0.024 (83) and 0.010 (105): no
service effect.

**Post hoc, not confirmatory.** The first 100 + 200 + 100 windows re-scored with the same limit from the Amendment 1 cache (no request): TOP 84 of
100, CTRL 4 of 199 (0.020), SHIFT 1 of 100; the Amendment 2 rule would call that SUPPORTED. It cannot count: the limit was written after those
results were seen. What it does show is that the new limit behaves the same on old controls as on new ones, and that the top share on the
unseen ranks (0.515) is lower than on the first 100 (0.84), as I expected ("weaker events") but by more than my threshold allowed.

**Reading, with the limits.** For the next 100 flipped windows, about half have a known asteroid at or brighter than the physical limit inside the aperture;
for random stars and for the same stars two days away, about 1 to 2 percent and none do. So known asteroids are a real and specific cause of
a large share of the flipped tail, and a brightness limit from the physics keeps the chance rate low. But the pre-registered confirmation bar (0.60) was
not met on unseen windows, and the other half of those windows is unexplained by this test (a faster or fainter object, an
object missing from the catalogues or with a poor orbit, an event that is not an asteroid, or an asteroid that is in the aperture but whose brightness
on the star is not what the bound assumes). I did not look at those windows to find out, and did not change X.

### Fix (Phase C): not built

Per the task order a fix is built only after SUPPORTED. It is INDETERMINATE (separation), so no cadence mask was written or run, no
injection-recovery was done and no `config.R` setting was added. The CCD run and the sample are unchanged.

### Meaning of the CCD cutoff of 95.4 (the other "done when" route of ISSUES #24)

The CCD `flipped_q99` of 95.4 (main's sample: 52.0) is not a noise quantile at CCD scale. It is a mixture: the top 100 flipped stars are
mostly single events with a known bright asteroid in the aperture (83 of 100, Amendment 1; the same limit gives 84 of 100 post hoc), and about half of the next 100 are as well
(51 of 99, confirmed on unseen windows against 1 to 2 percent for random stars). Reason: the 200 highest flipped stars, all far above the cutoff, have a known bright asteroid in the aperture in 134 of 199 answered windows (83 + 51); the
other stars between rank 200 and the cutoff (about 150 more stars among the 350 above it) were not tested, so the share there is unknown. The cutoff therefore moves with how many bright asteroids crossed
the detector in that sector, at least in part, and not only with the noise of the stars. Read 95.4 as an upper bound that includes moving objects; the main-scale 52.0 is the
comparison for random stars; a CCD-scale cutoff free of moving objects needs the mask, which this amendment did not earn.
For the owner: whether to pre-register a further amendment (for example a lower top bar chosen from physics, or a test of the unexplained half) is a decision
for the owner. I did not make it.

### Checks made to fail once on purpose

See Amendment 2 above (eight changes, each red then restored). The offline dry run of `amendment2_check.R` exercised every stage with the network stubbed
out before the first real request.


## Amendment 3: what is the unexplained half of the flipped tail? (ISSUES #24; written 2026-11-06, BEFORE any number of this amendment was computed)

Why. Amendment 2 ended INDETERMINATE (separation): 51 of the 99 answered TOP2 windows (flipped ranks 101 to 201) have a known asteroid at or
brighter than the physics-derived limit inside the aperture, against 3 of 188 for random stars and 0 of 99 for the same stars two days away. The bar
was 0.60. This amendment characterises the other half with three hypotheses, each with a test that can fail, and fixes in advance when a cadence
mask would be justified. Nothing here is edited afterwards; results go in a later commit under "Amendment 3: results". Nothing new is requested
from SkyBoT or JPL: the request budget of this amendment is **0**, and the script replaces the fetch function by one that stops with an error, so a
request cannot happen unnoticed.

What I read before writing this, and its limits: the committed tables of Amendment 2 (`flipped_tail_a2_windows.csv`, `_stars.csv`) for the
counts that define the set below, the code of Amendments 1 to 2, the config, the first rows of `flipped_tail_a2_stars.csv` (star properties only, seen before I knew which windows are in U), and the magnitude spread of ALL cached ephemeris responses taken
together (a testability check, below). I have not looked at any U window, its light curve, or the objects of its cone.

### The unexplained set U

U = the rows of `plans/flipped_tail_a2_windows.csv` with `condition` = TOP, `query_ok` TRUE and `hit` FALSE: answered TOP2 windows with no object at or
brighter than `V_lim` in the aperture. Its size is read from the table by code (the counts of Amendment 2 give 99 - 51 = 48). The one TOP2
window with no answer from either service is not in U (it is in neither half; it is reported). Comparison sets, all from the same table: **E**, the
explained half (TOP, hit TRUE; 51); **C2**, the answered CTRL2 windows (188), and **S_U**, the SHIFT2 windows of the stars in U (answered ones).

### Testability from the cache (checked before writing; it concerns the whole cache, not any window class)

The SkyBoT request used `-filter=120` (drop objects whose position error exceeds 120 arcseconds) and `-objFilter=100` (asteroids only); neither
is a magnitude filter. The cached SkyBoT responses (205 files, 182 objects) span V 10.6 to 24.5, median 19.8; the cached JPL responses (181 files,
83 objects) span V 11.0 to 20.0 (the request asked for `vmag-lim` = 20). The band tested by H8a (to 1.5 mag fainter than `V_lim`, at most about
18.9) lies inside both. So H8a is testable from the cache. What the cache cannot show: objects with a position error above 120 arcseconds
(poor orbits), comets, objects fainter than V 20 at JPL, and objects that moved out of the 300-arcsecond cone during the window. Those stay
untested and are named as such.

### Hypotheses, tests, predictions (all fixed now)

Common to the three tests: the **excess** of a hypothesis is `q_U` minus the comparison rate (defined per hypothesis), where `q_x` is the share of
the windows of set x that carry the flag of the hypothesis. A hypothesis is **SUPPORTED** iff the excess is at least **0.25** AND every one-sided test
named for it gives p below **alpha / 3 = 0.05 / 3 = 0.0167**. It is **REFUTED** iff the excess is below **0.10** OR any named test gives p of
0.05 or more. Otherwise **INDETERMINATE**. Why 0.25: the mask of Phase C needs 80 of the 99 TOP2 windows explained (below), 29 more than
Amendment 2's 51, which is 60 percent of U; a hypothesis that explains less than a quarter of U beyond chance (at most 12 windows) cannot
carry a mask, and one below a tenth (about 5 windows) is at the size where the noise of 48 windows hides it. The alpha of 0.05 is split in
three, Bonferroni style, because three hypotheses are tested on one set; refuting uses the unadjusted 0.05, so the adjustment makes support
harder, not refutation. A hypothesis whose test cannot be run (too few windows, an input missing) is INDETERMINATE and the reason is reported;
nothing is read as "no effect".

**H8a, known asteroids a little fainter than the limit.** The bound `V_lim` of Amendment 2 assumes all of an object's light is in the aperture,
a Sun-coloured V minus T of 0.7 and a tabulated magnitude (H, G model) that is exact. Amendment 1 argued that these three together are good for
about 1.5 magnitudes (partial crossing up to 0.75, colour 0.6 to 1.0, tabulated error). So an object fainter than `V_lim` by up to 1.5
magnitudes can still be the cause. Flag of a window: it has no hit, and at least one object of its cached cone has a track within
**42 arcseconds** of the star over the window (the match of `sb_window_match()` / `jpl_window_match()`) and `V_lim` < V <= `V_lim` + **1.5**, with
the per-object `V_lim` of `ab_object_limits()` at `S` = 52.04. Comparison rate: the larger of `q_C2` and `q_S_U`, each over its windows that have
no hit. Named tests: one-sided Fisher exact test of U against C2 and of U against S_U. Prediction: the same bound, with the margin of Amendment
1, says an object more than a magnitude fainter than the limit cannot give the SNR (the actual SNR of these windows is well above 52, so the
needed object is brighter than `V_lim`, not fainter); I expect H8a REFUTED (excess below 0.10). The chance rate of the band is higher than that
of the bright set (the count of asteroids grows by a factor of about 3 to 6 over 1.5 magnitudes), so `q_C2` itself is expected near 0.05 to 0.10.

**H8b, a brightening shared with other stars at the same time.** Scattered light or a detector event brightens many stars together. Two flags,
both from light curves already in `data/flipped_tail/` (the 200 CTRL2 stars and the U stars; no network): (i) `c_w`, the median over the CTRL2
stars with data in the window (at least 50) of their standardised in-window deviation (`ft_cross_deviation()` of the first diagnosis: positive =
brighter); (ii) `n_c`, the number of CTRL2 stars whose own dominant flipped window overlaps the window of the U star (dominant windows from
`flipped_tail_a2_stars.csv`; an overlap is `|t_i - t_j| <= (d_i + d_j) / 2`, d the box duration). Null: **1000** windows, each the width of a random U
star's box placed at a random binned time of that star (seed **24100**, Mersenne-Twister, Rejection), that is the same star at a time with no event, as
in the first diagnosis. A U window carries the flag when `c_w` is above the 99th percentile of the null `c_w` OR `n_c` is above the 99th percentile
of the null `n_c`. Comparison rate: the share of the null windows that carry the flag under the same two cut-offs (about 0.02 by construction).
Named test: one-sided exact binomial test of the number of flagged U windows against that rate. Prediction: the first diagnosis found no shared
brightening among the first 100 TOP stars (`frac_c` 0.010, overlap p = 0.31); the events of the next 100 are mostly the same kind (single
events at unrelated times, many on straight tracks), so I expect H8b REFUTED.

**H8c, single-point or edge artefacts.** Per window (U, E and C2), from the star's binned curve (`ft_prepare()`, the search settings): `spike`: at
least 3 binned points in the window and the two largest positive excesses (flux minus the star's median flux) hold at least **0.5** of the
window's total positive excess (a real crossing of 0.08 d or more spreads over 8 or more binned points, whose largest two hold 0.25 or less
when it is flat; 0.5 means the event is effectively 4 points or fewer); `gap`: the points in the window cover less than **0.75** of the window
(binned points times 10 minutes over the box duration), OR the window centre is within **0.7 d** of a segment edge (twice the 0.35 d trim of
plan 0010: the trim removes the ramp up to 0.35 d, a ramp can reach beyond it). Flag = `spike` OR `gap`. Comparison rate: the larger of `q_E` and
`q_C2`. Named tests: one-sided Fisher exact tests of U against E and of U against C2. Prediction: U windows carry about the rate of the explained
half; the first diagnosis found the TOP events to be 12 binned points wide and not at edges (edge share 0.16 against 0.13 expected); I expect
H8c REFUTED.

My expectation overall, stated for scoring, not for the rule: all three REFUTED, with the unexplained half left to objects the cache cannot
show (poor orbits, objects missing from the catalogues, a moving object faster than the cone allows).

### Combined share and the mask (Phase C)

Write `F_a`, `F_b`, `F_c` for the flagged windows of the hypotheses that are SUPPORTED, and `r_a`, `r_b`, `r_c` for their comparison rates. The
number of newly explained windows is `max(0, |F_a u F_b u F_c| - N_U * (1 - prod(1 - r_i)))`: the union of the flagged windows minus the number
the comparison rates alone would flag (so chance flags are not counted as explanations). The **combined share** is `(51 + new) / 99`, where 51 is
Amendment 2's hit count and 99 the answered TOP2 windows. **The mask is justified iff the combined share is at least 0.80.** Why 0.80: the
mask is judged by whether the flipped tail falls back toward main's scale; with a fifth of the top windows still unexplained, the unexplained
windows keep setting the 99th percentile (the cutoff is the 1 percent quantile, about 350 of 35,039 stars at CCD scale; any unexplained
remainder above a fifth leaves more than 70 stars above main's 52.04, enough to hold the cutoff up). If no hypothesis is SUPPORTED the share is
51/99 = 0.52 and the mask is not justified.

- If the share is below 0.80: no mask, no `config.R` setting; the plan states what the cutoff of 95.4 means with the newly supported reasons (or
  none) and stops. This is a complete outcome.
- If it is 0.80 or more: the success criteria of the mask (the rate at which masked flipped best SNR of the top stars of the 400 cached windows falls
  below 52.04, the largest allowed fall in injection recovery at depths 0.001, 0.003 and 0.01, the positive control TIC 4206066 still recovered
  on main's sample) and the cost estimate of a CCD-wide rerun are written in a separate commit BEFORE the mask is built or run, and the mask is
  an opt-in setting in `config.R`. A CCD-wide rerun is recommended with its estimate, not run, in this task.

### Checks made to fail once on purpose (to be recorded in the results)

Tests in `tests/testthat/test-flipped-unexplained.R`, each made red once by changing the code, then restored: the set U (a window with a hit, or
a failed one, must not be in it); the faint-band flag (V exactly at `V_lim` + 1.5 is in, 1.6 is out, a hit is not a faint match, a far object is
not); the spike flag (a flat 12-point event is not a spike, a one-point event is); the gap flag (a half-covered window and a centre 0.3 d from an
edge are gaps, 1 d from an edge with full cover is not); the co-occurrence count (windows that overlap are counted, ones 1 d apart are not);
the decision rule (synthetic counts that give SUPPORTED, REFUTED and INDETERMINATE, and one where the Fisher p passes but the excess is only 0.15);
the combined share (chance flags are subtracted); the no-network guard (a stub fetch that errors is the only fetch in the script).

### Amendment 3: results (run of 2026-11-06; the text of Amendment 3 above is unchanged)

Evidence, all written by `scripts/amendment3_unexplained.R` (it ran once, from the caches, after the rule and the tested functions were
committed): `plans/flipped_tail_a3_windows.csv` (one row per window of U, E, C2 and S_U with every flag), `_verdicts.csv`, `_share.csv`,
`_setup.csv`, `_cones.csv`. Functions and tests: `R/flipped_unexplained.R`, `tests/testthat/test-flipped-unexplained.R`.

**The set.** U = 48 windows (99 answered TOP2 windows, 51 hits, so 48; the 1 failed window is in neither half). E = 51, C2 = 188, S_U = 48 (all
answered). Cache read for 335 of 335 windows; the hit recomputed from the cache equals Amendment 2's table in all 335 (a control: the matching
code reproduces the 51 hits and the 3 control hits). **Requests: SkyBoT 0, JPL 0** (the fetch function was replaced by one that refuses; cache
misses 0).

| Hypothesis | Prediction in the plan | Measured | Verdict |
|---|---|---|---|
| H8a, known asteroids up to 1.5 mag fainter than `V_lim` | REFUTED (excess below 0.10) | U 0 of 48 windows; comparison: C2 12 of 185 no-hit windows (0.065, inside the 0.05 to 0.10 I expected), S_U 0 of 48; excess -0.065; Fisher p 1.0 and 1.0 | **REFUTED** |
| H8b, a brightening shared with other stars | REFUTED | cut-offs from 1000 same-star null windows: `c_w` 0.292, `n_c` 9; null flag rate 0.016; U 0 of 48 flagged (largest U `c_w` 0.250, one U window has no `c_w` because fewer than 50 stars have data; largest `n_c` 8, median 1); excess -0.016; binomial p 1.0 | **REFUTED** |
| H8c, single-point or edge artefacts | REFUTED | U 10 of 48 (spike 5, gap 6); E 6 of 51 (spike 1, gap 6); C2 108 of 188 (spike 78, gap 50); comparison rate 0.574 (C2); excess -0.366; Fisher p 0.17 (against E) and 1.0 (against C2) | **REFUTED** |

All three predictions held. U against E in H8c is 0.21 against 0.12, not significant (p = 0.17), and against the noise windows of random
stars it is far lower (0.21 against 0.57): the dominant noise events of random stars often sit on one or two points or near gaps, the unexplained
top windows do not.

Cones, for the record (`_cones.csv`): of the 48 U windows 29 have at least one catalogued asteroid in their 300 arcsecond cone (39 objects),
4 have one inside 42 arcseconds, and none of those 4 lies in the 1.5 mag band; 19 U windows have no catalogued object in the cone at all. For
the 188 C2 windows 86 have one in the cone, 12 in the band near the star. So the window's cone is not empty of known objects (29 of 48), but
the ones near the star are not in the band.

**Combined share.** No hypothesis is SUPPORTED, so newly explained = 0 and the combined share is 51 / 99 = **0.515**, against the
pre-registered 0.80. **The mask is not justified. Phase C did not run:** no mask was built, no `config.R` setting added, no injection recovery
and no cost estimate of a CCD-wide rerun (the criteria for them were to be written only if the share were met). The CCD run and main's sample
are unchanged.

**What this says about the cutoff of 95.4.** Amendment 2's reading stands, and the three hypotheses that could have changed it are refuted
on the data the caches hold. Known asteroids at or brighter than the physics limit explain about half of ranks 101 to 201 (51 of 99) and 83 of the
first 100; the rest is not caused by (a) known asteroids up to 1.5 magnitudes fainter inside the aperture, (b) a brightening shared with other
stars at the same time (the first 100 had none either: H1 of the first diagnosis was refuted), or (c) single-point spikes or segment-edge/gap artefacts.
What is left cannot be tested from the cache: asteroids with a position error above 120 arcseconds (poor orbits; the SkyBoT filter removes them),
objects missing from the catalogues, objects fainter than V 20 at JPL, comets, and objects that crossed the aperture from outside the 300
arcsecond cone during the window. For 19 of the 48 U windows the cone holds no known object at all, which fits the last three but does not show
them. The cutoff 95.4 therefore remains "noise plus a moving-object contribution of at least half of the stars above it, with the other half
not attributed"; main's 52.0 remains the comparison for random stars.

**Left for the owner (decisions, not made here).** (1) Whether to look at the 19 U windows with an empty cone and the 29 with a non-empty one
by eye (their light curves and positions), which would be post hoc and need an amendment of its own. (2) Whether to spend a few SkyBoT/JPL
requests on the position-error filter (`-filter` larger than 120) for the U windows only; it would test the poor-orbit case, the likeliest remaining cause,
at a cost of 48 requests. (3) Whether to take the cutoff as a lower bound on the moving-object contribution and stop here.

### Amendment 3: checks made to fail once on purpose

Unit tests (`tests/testthat/test-flipped-unexplained.R`, 62 expectations): written first and red (functions absent), then green. Then ten
mutations of `R/flipped_unexplained.R`, each run against the test file and restored: the band 1.0 instead of 1.5 (1 expectation red), the
overlap tolerance one day (3), only the largest point counted in the spike share (1), the edge distance 0.2 d (1), the support bar 0.10 instead
of 0.25 (2), alpha not split over three hypotheses (1), chance flags not subtracted from the new explanations (2), a missing hit read as "no hit" (2),
`>=` instead of `>` against the cut-off (2), a window with a hit kept in the faint flag (1). Two mutations first survived (the spike and the missing
hit); the tests were strengthened (a three-point case 0.04, 0.04, 0.02; an answered row with a missing hit) and the same mutations then turned red.
Script level, on the real data: a brightening of 3 robust standard deviations added to all 200 control curves inside the first U window moved its
`c_w` from -0.027 to 2.898 (flag FALSE to TRUE, cut-off 0.292); twelve coincident windows added to the same window moved `n_c` from 1 to 13
(cut-off 9). So the H8b statistics can see a shared brightening; there is none. The band of H8a is not structurally empty: the same code flags 12
of 185 random-star windows.


## Amendment 4: poor-orbit asteroids, the position-error filter of the SkyBoT query (ISSUES #24; written 2026-11-06, BEFORE any request of this amendment)

Why. Amendment 3 refuted H8a, H8b and H8c: 48 of the 99 answered TOP2 windows (the set U) have no known asteroid at or brighter than the limit,
and the three causes that the caches could show are not it. The cause Amendment 3 named as the likeliest of those it could not show is the
position-error filter of the SkyBoT request: `-filter=120` drops every object whose position error is above 120 arcseconds, that is, objects with
poorly determined orbits. This amendment tests that one cause with a pre-registered rule. Nothing here is edited afterwards; results go in a later
commit under "Amendment 4: results". Premise checked first: no Amendment 4 existed in any branch of the repository when this was written.

What I read before writing this, and its limits: plan 0022 (all amendments), `R/skybot.R`, `R/asteroid_limit.R`, `R/flipped_unexplained.R`, the scripts of
Amendments 2 and 3, `plans/flipped_tail_a2_windows.csv` (service, epoch, track fields) and `plans/flipped_tail_a3_*.csv`. From those tables I read one
thing about the windows of this test: how many U windows and CTRL2 windows were answered by SkyBoT and how many by JPL (counts only, below). I have not
looked at any window's objects with the looser filter, and no request has been made.

### H9: what is tested, and which windows can be tested

**H9 (poor-orbit asteroids).** Some of the 48 U windows contain an object that passes the magnitude limit of Amendment 2 and crosses the aperture,
but the SkyBoT query of Amendment 2 never returned it because its position error is above 120 arcseconds. The test: ask SkyBoT again with a looser
filter, change nothing else, and count the objects that appear only under the looser filter.

**Which windows can be asked (a fact I found while writing this, and it changes the size of the test).** SkyBoT's TESS ephemeris ends at JD 2461036.5
(Amendment 1b), and the windows later than that were answered by JPL, whose query (`sb_ident`) has no position-error filter in our request (Amendment 1b: the
position error of JPL objects is not used). Of the 48 U windows, **31 were answered by SkyBoT and 17 by JPL**; of the 188 answered CTRL2 windows, 83 by SkyBoT
and 105 by JPL (counts read by code from `plans/flipped_tail_a2_windows.csv`; the script prints them and stops if they differ). The 17 JPL windows of U cannot
be re-asked with the changed filter: a SkyBoT `@tess` request for those epochs is always answered "epoch not spanned", and a geocentric request would change the
observer (a parallax of up to 500 arcseconds), which is a change of more than the filter. They are **not requested**. They are reported as "not
testable by this amendment" and are in neither the numerator nor the denominator below; they are not read as "no match". So H9 is tested on **the 31 SkyBoT U
windows (set U_T)**, not on all 48. This is the largest limit of this amendment and is carried to the verdict section.

**Comparison set.** C_T: 48 windows drawn at random from the 83 answered SkyBoT CTRL2 windows, from random stars with the same epoch, cone, track
rule and magnitude limit as U. Draw: the 83 `tic_id` sorted ascending, `sample.int(83, 48)` with seed **24101**, Mersenne-Twister, Inversion, Rejection
(`withr::with_seed`), as in Amendment 2's cohorts. C_T windows have a cached Amendment 2 response (same service, same filter 120), which is the baseline of
each of them, as it is for U_T.

### The looser filter: the value, and why

The documented parameter is `-filter` of the cone search (Table 2 of the service documentation, read in Amendment 1): objects with a position error above the
value are not returned; Amendment 1 sent 120, the service default. I did not re-read the page in this task, because the only network calls this task allows are
the cone searches themselves and reads of the project's own dataset. So what is known is what Amendment 1 recorded: the parameter exists, its default is 120.
I do not assume that 0 means "no filter", nor that any other value is accepted: the first requests tell (rule below).

**Value: 300 arcseconds.** First principles. The cone radius is 300 arcseconds. An object listed with a position error E larger than the cone radius is
not located by this test at all: its true position could be anywhere in a region of radius E, of which the 42 arcsecond aperture is a fraction
(42 / E)^2, at most (42 / 300)^2 = 2 percent, so a catalogued position within 42 arcseconds of the star says almost nothing about the true position. Objects
with an error between 120 and 300 arcseconds are the ones that are both excluded by the old filter and still located well enough to be asked about: their
true position is within a few cone radii, and an aperture-crossing match is a real possibility for a fraction (42 / E)^2 of 2 to 12 percent of them. So the new
band is 120 to 300 arcseconds; a larger value would add objects whose match is below 2 percent likely to be real and would raise the chance rate, which the
control set measures anyway. The track is the straight track of Amendment 2 from the listed position and rates, with no allowance for the error: a
**new match** is a match of the listed position. An object with a large error is therefore a candidate, not a proof. That is the reason for the control set.

### Definitions fixed now

- **Request.** Exactly the request of Amendment 2 (`sb_request_url()`: epoch `jd` = BTJD converted as in Amendment 1, the window's `ra`, `dec`, `-rs=300`, `@tess`,
  `-objFilter=100`, `-refsys=EQJ2000`) with `-filter=300` instead of 120. One new argument `filter` of `sb_request_url()` (default 120, so Amendments 1 and 2
  keep their URL byte for byte; a test shows it).
- **Object key.** `Num` plus `Name` of the SkyBoT row (the same text in both responses).
- **New object.** An object of the new response (filter 300) whose key is not in the cached response (filter 120) of the same window.
- **New match.** A new object that is a **hit** in the sense of Amendment 2: its straight track over the window comes within 42 arcseconds of the star
  AND its V magnitude is at or brighter than its own `V_lim` (`ab_window_match()`, `S` = 52.04, the star's `tessmag` and `sigma`, the window's `duration`, 10
  minute bins, `V - T` = 0.7, cap 20). Same rule, same constants. A window **carries a new match** if it has at least one. An object that is in both responses
  is never a new match, even when it is a hit.
- **q_U** = windows of U_T that carry a new match / answered windows of U_T. **q_C** = the same for C_T. **Excess** = q_U minus q_C.

### Request budget, counted in code

- **Planned: 79** (31 U_T + 48 C_T, one request each), **hard cap 100**, retries included. (The brief had 96 planned for 48 + 48; the 17 JPL U windows cannot be
  asked, so 79.) The cap is a budget object (`ab_budget()` / `ab_budgeted_fetch()`) with a log file `data/ephemeris/a4/skybot_requests.csv`, read back at
  the start of every run: the 101st request is refused in code (an error before the network is reached), also across runs. No JPL request is made. No other
  host is contacted. At most one request per second.
- **Passes.** Pass 1: one attempt per window, in an interleaved order (U_T window k, then C_T window k, by tic_id order), no retry inside a window. Pass 2 and
  later: the windows without an answer, in the same order, one attempt each, repeated until every window has an answer or the cap is reached. This spreads
  the spare requests (21) evenly over the two sets and never spends them on one window while another has none. A response counts as an answer when
  `sb_parse_response()` accepts it (an empty body or HTTP 204 is "no object"); "epoch not spanned" and any other error are not answers and are not cached.
  Answers are cached under `data/ephemeris/a4/tess/`, and a cached answer is never requested again.
- **Probe rule.** If the first 5 requests of pass 1 all fail, the script stops (the service may not accept the value): no further request in this amendment, and
  the verdict is INDETERMINATE (service) with the service's own message quoted. A window with no answer at the end is INDETERMINATE and is counted as failed,
  never as "no match".
- Last time the per-request success rate was about 0.7 (377 requests for 205 answered SkyBoT windows, including windows that never answered), so I expect about
  58 answers in pass 1 and about 15 more in pass 2; this is an expectation, not a rule.

### Checks on the data itself (each can fail)

- **Filter is live.** The pooled new responses must contain at least one object with `Err` above 120 arcseconds; the cached responses must contain none (the old
  filter did what it said). If the new responses contain none, the looser filter had no effect on what came back (the value was ignored, or no such object exists in
  these cones; the two cannot be told apart from here) and the verdict is INDETERMINATE (filter), not REFUTED.
- **Superset.** For each answered window every object of the cached response must be in the new response. If this fails in more than 10 percent of answered
  windows, the verdict is INDETERMINATE (service): the two responses are then not comparable (the intermittent older-database server of Amendment 1 could cause it).
- **Answers.** Fewer than 25 of 31 answered in U_T, or fewer than 39 of 48 in C_T (80 percent), is INDETERMINATE (service).

### Prediction and decision rule (fixed before any request)

Order of the rule: the three checks above first; then

- **SUPPORTED** iff `excess` >= **0.25** AND the one-sided Fisher exact test of U_T against C_T (more new matches in U_T) gives **p < 0.05**. This is one hypothesis,
  so alpha is not split.
- **REFUTED** iff `excess` < **0.10** OR **p > 0.05**.
- **INDETERMINATE** otherwise (a number is missing, or the excess is in 0.10 to 0.25 with p <= 0.05).

Why 0.25 and 0.10: the same bars as Amendment 3 (a quarter of the set beyond chance is the least that could carry a mask; under a tenth hides in the noise of
a set this size). With 31 windows a quarter is 8 windows beyond the control rate.

My expectation, stated for scoring, not for the rule: **REFUTED**, with `q_U` and `q_C` both near 0 to 0.05. Reason: objects with an error above 120 arcseconds are
a small part of all known asteroids, a cone of 300 arcseconds holds a few objects, and the chance that one of them has a track within 42 arcseconds is about
(42 / 300)^2 = 2 percent times the bright-enough part. If the answer is not that, I will report it as it is.

### The mask threshold (Phase C), fixed now

A cadence mask is justified only if **(51 + n_new_U) / 99 >= 0.80**, the bar of Amendment 3, where 51 is Amendment 2's hit count, 99 its answered TOP2 windows
and `n_new_U` the number of U_T windows that carry a new match. 0.80 of 99 is 79.2, so `n_new_U` >= **29**. Only 31 U windows can be tested here, so the
bar is reachable only if 29 of the 31 carry a new match; the 17 JPL windows can add nothing. This is stated now so that the result is not read as more or less than
it is: even a SUPPORTED verdict with a smaller `n_new_U` does not justify a mask. As a secondary number only, not in the rule, the script also reports `n_new_U`
minus `q_C` times the answered U_T windows (the chance part), as Amendment 3 did.

**If the threshold is met** (and only then), Phase C of this task writes down, without building anything, what the mask would be (cadences of the windows of
the objects that explain the flagged stars, masked before the search, as an opt-in setting in `config.R`) and the before/after criteria of Amendment 3: the
share of the 400 cached windows' top stars whose masked flipped best SNR falls below 52.04; the largest fall allowed in injection recovery at depths 0.001,
0.003 and 0.01; the positive control TIC 4206066 still recovered on main's sample; and a run-time estimate for a CCD-wide rerun. The mask itself is the next task.
If the threshold is not met: no mask, no `config.R` setting; the plan states what the cutoff 95.4 means and stops. That is a complete outcome.

### Code and checks to be made to fail once on purpose

New code: the argument `filter` in `sb_request_url()` (R/skybot.R) and the functions of `R/flipped_poor_orbit.R` (`po_*`: the object key and the new objects, the
new-match flag, the superset check, the control draw, the checks on the data, the decision and the one-sided test). Tests are written first and must be seen red.
Script: `scripts/amendment4_poor_orbit.R`, with a dry run in which the fetch function is a stub that never reaches the network. Tests in
`tests/testthat/test-flipped-poor-orbit.R` and `test-skybot.R`, each made red once by changing the code, then restored: the URL carries `-filter=300` and not 120 when
asked (and 120 by default); an object in both responses is not new; a new object that is faint, far, or numbered the same as an old one is not a new match; the
band edges of the match are those of Amendment 2; the control draw is the same for the same seed and different for another; the superset check fails when an old
object is missing; the filter-live check fails when no object has an error above 120; the decision gives SUPPORTED, REFUTED, INDETERMINATE and the three
INDETERMINATE reasons on synthetic counts, and a case with a large excess but p above 0.05 is not SUPPORTED; the budget refuses the 101st request; the combined share
is 0.80 at `n_new_U` = 29 and below it at 28. Results go into the plan with the verdict, the counts, the request count read from the counter and any failed request.

### Amendment 4: results (run of 2026-11-07; the text of Amendment 4 above is unchanged)

Evidence, all written by `scripts/amendment4_poor_orbit.R` (committed before it ran; it had offline dry runs first with a stub fetch): `plans/flipped_tail_a4_windows.csv`
(one row per window), `_counts.csv`, `_decision.csv`, `_checks.csv`, `_share.csv`, `_budget.csv`, `_setup.csv`. Tests: `tests/testthat/test-flipped-poor-orbit.R`, the `filter`
cases of the same file for `sb_request_url()`. Setup as pre-registered: U 48 windows, 31 answered by SkyBoT (U_T), 17 by JPL (not requested), 83 eligible CTRL2 windows, 48 drawn
(seed 24101); the script stops if these counts differ, and they did not.

**Requests, read from the counter.** SkyBoT **100 of the cap 100** (planned 79; the cap was reached, the 101st was never sent). 3 passes: 58 windows needed one attempt,
21 windows two. No JPL request and no other host. Of the 100 requests 37 gave a usable answer (0.37 per request; Amendment 2 had about 0.7). Every failure is
"HTTP 200 but the body was not usable"; the bodies of failed requests are not stored, so I cannot say whether each was the intermittent "epoch not spanned" answer of
Amendment 1 or something to do with the value 300. The probe did not fire (the first 5 requests contained answers).

| Set | Asked | Answered | Failed (INDETERMINATE windows) | Windows with a new object | Windows with a new match |
|---|---|---|---|---|---|
| U_T | 31 | 15 | 16 | 0 | 0 |
| C_T | 48 | 22 | 26 | 0 | 0 |

**Checks on the data.** Answered: 15 of 31 (0.48) and 22 of 48 (0.46) against the 0.80 required: **not met**. Superset: the new response held every old object in 37 of 37
answered windows (met). Filter live: **not met**: the largest error in the new responses is 22.716 arcseconds, the same as in the old ones; no object with an error above 120
came back in any of the 37 windows, so either the value 300 changed nothing that came back or these 37 cones hold no such object. From here the two cannot be told apart.

**Verdict by the pre-registered rule: INDETERMINATE (service)** (fewer than 80 percent of a set answered). The filter check would also have ended INDETERMINATE (filter). It is not
REFUTED and I do not call it so: 42 of the 79 windows, including 16 of the 31 testable U windows, have no answer, and a failure is never read as "no match". The 37 answered windows had
0 new matches in U_T (0 of 15) and in C_T (0 of 22); the excess, the p value and the one-sided test are not reported as a verdict because the rule does not reach them.

**Combined share and the mask.** `n_new_U` = 0, so (51 + 0) / 99 = **0.515**, against 0.80 (29 new U windows needed, of at most 31 testable). **The mask is not justified. Phase C
did not run**: nothing was built, no `config.R` setting, and the Phase C criteria were not written because the threshold was not met.

**Reading, with the limits.** H9 is **not tested**. This run cannot say poor orbits are not the cause: it answered under half of the windows and returned no object above the
old error filter anywhere. What it does show is that the request with `-filter=300` is not a reliable way to test it at the 100-request budget: 37 usable answers in 100 requests.
What is left for the owner (decisions, not made here): (1) a further request budget, which this amendment's cap forbids me to spend; (2) first finding out what the unusable
200 responses say (store the body of a failed response in the next run), and whether the service accepts the value 300, which one request on a window that already has an
answer can show; (3) the 17 JPL U windows remain outside any SkyBoT test. The cutoff 95.4 is unchanged from Amendment 3's reading.

### Amendment 4: checks made to fail once on purpose

Unit tests (`tests/testthat/test-flipped-poor-orbit.R`, 103 expectations after the added refute-bar cases; the full suite with NOT_CRAN=true: 5073 expectations, 0 failed, 0 errors, 5 skipped): written first and red (the functions absent: 15 errors), then green.
Then 20 mutations of `R/skybot.R` and `R/flipped_poor_orbit.R`, each run against the test files and restored: URL always 120 (2 expectations red), filter 0 allowed (1), key
ignored (2), name-only key (1), magnitude and radius dropped (3), superset reversed (3), filter-live always TRUE (4), seed ignored (1), probe off (2), the cap checked before the cache
(1), the cap ignored (4), p not used for REFUTED (1), p not used for SUPPORTED (1), refute bar 0.15 (0 at first: it survived; two cases were added, 8 of 60 against 0 of 60 and
exactly 0.10, and the same mutation then turned 2 red), support bar 0.20 (1), answered bar 0.70 (2), superset bar 0.80 (1), cap 101 (3), floor instead of ceiling (2), filter check off
(1). Script level: the dry run with a stub fetch gave SUPPORTED when a poor-orbit object was injected only into the U_T windows, REFUTED when it was injected into every third
window of both sets, and INDETERMINATE (filter) when none was injected; with a 25 percent stub failure the passes and the cap behaved as in the unit tests. The real run, on the other hand,
failed the data checks above, which is the pre-registered outcome for it.


## Amendment 4 probe: does SkyBoT accept `-filter=300`, and does it ever return an object with a position error above 120 arcseconds? (ISSUES #24; written 2026-11-07, BEFORE any request of this probe)

Why. Amendment 4 ended INDETERMINATE (service): 100 SkyBoT requests, 37 usable answers of 79 windows, and in the 37 answered windows no object had a position error above 120 arcseconds (the largest was 22.716). Two readings cannot be told apart from those tables: the value 300 was accepted but changed nothing that came back, or the service ignored it. The bodies of the failed requests were not stored, so what the 63 failures said is unknown. The owner approved a probe of at most 5 requests to answer one question and nothing else. This section fixes the design and the outcomes before the first request. Nothing here is edited afterwards; results go in a later commit under "Amendment 4 probe: results". The probe does not reopen Amendment 4: its verdict stays INDETERMINATE (service) whatever the probe returns.

What I read before writing this, and its limits: the committed `plans/flipped_tail_a4_windows.csv` and the cached Amendment 4 response files under `data/ephemeris/a4/tess/` (to choose the two windows below by a rule: object counts, position errors, positions), and the code of `R/skybot.R`. I did not re-read the service documentation, because the only network calls allowed are the requests of this probe. So I do not know the documented upper bound of `-filter`, nor what a value of 0 means; the probe does not assume either.

### The question and the requests

One question: does the service accept `-filter=300`, and does it return objects with `Err` above 120 arcseconds when asked? `Err` is the position error of the object in the response. At most **5** requests in total, counted and capped in code (a budget object with a log file read back at the start of every run, so a rerun cannot exceed 5), at most one per second, SkyBoT only, no JPL, no other host. Every response is saved raw (the body as received, and the HTTP status) under the gitignored `data/ephemeris/a4_probe/`, including every failure, and every request URL is recorded in `plans/flipped_tail_a4_probe_requests.csv` (the URL holds no secret: public query parameters and `-from=flipcheck`).

Two windows, chosen by a rule from the cached Amendment 4 answers (answered, filter 300), not by looking at any object's identity:
- **X, the dense field near the ecliptic:** the answered window with the most objects in its response; ties go to the lower `tic_id`. It is a control-star window (tic 52510008, JD 2461016.16650, RA 84.02396, Dec 16.54423; 3 objects in the cone; ecliptic latitude about -6.8 degrees). The 37 answered windows lie between -6.3 and -17.2 degrees of ecliptic latitude; X is the densest of them and one of the nearest to the ecliptic.
- **Y, a window with a position-error spread:** the answered window whose response holds at least two objects, one with `Err` above the tight filter and one at or below it; ties go to the lower `tic_id`. It is a control-star window (tic 47341253, JD 2461023.82569, RA 80.86677, Dec 13.94461; 2 objects, with errors 14.307 and under 5 arcseconds).

The five requests, in this order (everything not named is exactly the request of Amendment 4, `-observer=@tess`, `-objFilter=100`, `-mime=json`):

| # | Window | `-filter` | `-rs` (cone radius, arcsec) | What it tests |
|---|---|---|---|---|
| P1 | X | 300 | 300 | acceptance of 300 and reproducibility: the body should equal the cached one |
| P2 | Y | 300 | 300 | the same on a second window |
| P3 | Y | 5 | 300 | positive control that the filter does anything: if it is live, the object with `Err` 14.307 must be absent |
| P4 | X | 300 | 1800 | does a cone 36 times larger in area return an object with `Err` above 120? (one change from P1, the radius) |
| P5 | reserve | | | see the rule below |

Why this split and not the suggested "two repeats and one request with no filter". (a) With only two or three objects per 300 arcsecond cone, a few repeated cones are unlikely to hold any poor-orbit object, so "no object above 120" would say nothing; P4 widens the area, with one change only, so a filter error would still name the filter. (b) "No filter" is not a value I can pass blind: I do not know what 0 or an omitted value means (an omitted value is the default 120). A tight filter P3 is a falsifiable test that the parameter is live, which is the missing half of "accepted, no effect". (c) The largest documented value is not known to me; P5 tries 1000 only if everything else answered.

**Rule for P5, fixed now.** Requests P1 to P4 are made in order. Each request is made once. If all four gave a usable body (below), P5 is `X, -filter=1000, -rs=1800` (a very large value, an arbitrary one, not a documented one). Otherwise P5 repeats, once, the first of P1 to P4 that had no usable body. No request after P5. If two or more fail, only the first is repeated; the others stay unanswered and are reported as such.

### What each response is called (fixed now)

- **Usable body:** HTTP 200 (or 204, an empty answer) and `sb_parse_response()` accepts it (an empty body or an empty list is "no object").
- **Filter error:** the body is a service error whose message contains the text "filter" (case does not matter). Other service errors ("epoch not spanned", a message about the radius, an HTTP error, a timeout) are **not** filter errors and are quoted as they came.

### Outcomes, fixed now

Read over the requests with `-filter=300` (P1, P2, P4, and P5 when it is a repeat of one of them) for the first outcome, and over every usable body for the others:

- **REJECTED:** at least one request with `-filter=300` came back as a filter error.
- **ACCEPTED-AND-WORKS:** no filter error at 300, and at least one usable body holds an object with `Err` above 120 arcseconds. The result then says which requests and at which filter and radius; if it is only P5 (filter 1000) and not at 300, the result says "works at 1000, 300 not shown" and Amendment 4 stays untested at 300.
- **ACCEPTED-NO-EFFECT:** no filter error at 300, at least one usable body at `-filter=300`, and no usable body anywhere holds an object with `Err` above 120.
- **INDETERMINATE:** otherwise (for example no usable body at 300 and no filter error), with the service messages quoted.

Reported next to the outcome, not part of it: P3's liveness (the object with `Err` 14.307 absent: live; present: the tight value was ignored or the object is not subject to it; no usable body: not shown); whether P1, P2 and P4 reproduce the cached bodies (same object keys, number and name); the HTTP status and the first 200 characters of every failed body; the request count read from the counter. A usable answer is not a statement about poor orbits in the unanswered windows of Amendment 4.

### Code and checks

`R/flipped_probe.R` (the choice of the two windows, the five-request sequence with the P5 rule, the classification of a response, the outcome), `scripts/amendment4_probe.R` (the only script that makes the requests), `tests/testthat/test-flipped-probe.R`; the parameters of the probe (the cap of 5, the values 300, 5, 1000, the radii, the bar of 120) live in `config.R` with the other parameters of #24. Tests are written first and made red once on purpose: the sequence never plans a sixth request; P5 repeats the first failure and, with none, asks for 1000; the budget refuses the sixth request even across runs; a filter error is told from "epoch not spanned"; each outcome is reachable on synthetic responses; an object at exactly 120 is not above 120. The script has an offline dry run with a stub fetch before the real run.

## Amendment 4 probe: results

The probe ran once, as designed above, with the committed code (`scripts/amendment4_probe.R`) and no other change. The five requests, their URLs, HTTP statuses, the outcome, the liveness check of P3, whether P1 and P2 reproduce the cached bodies, and the request count read from the counter are in `plans/flipped_tail_a4_probe_requests.csv` and `plans/flipped_tail_a4_probe_decision.csv`; the raw bodies and statuses of every request, the failed one included, are under the gitignored `data/ephemeris/a4_probe/`. Those two files are the only home of the numbers: the conclusion table of this plan (`plans/flipped_tail_conclusion.md`, generated from them) quotes them, and this paragraph does not.

What the pre-registered rules make of it: no request with the looser filter came back as a filter error, and every request with the looser filter that was answered gave a usable body, so the outcome is not REJECTED. No usable body, at any filter or cone radius, held an object with a position error above the bar, so the outcome is not ACCEPTED-AND-WORKS. The outcome is therefore ACCEPTED-NO-EFFECT, as recorded in the decision file. Three things the outcome does not say. (1) The fifth request, the very large filter, came back as a service error that names the epoch ("not spanned by SkyBoT database"), not the filter, for the same epoch that two earlier requests had answered; by the rule fixed above it is not a filter error, it is quoted as it came, and the very large filter is untested. (2) The tight filter of P3 was live: it dropped the object that P2 returned above it, so the parameter is read by the service; a value of 300 that returns nothing above the bar is a statement about those fields, not about an ignored parameter. (3) The probe does not reopen Amendment 4, whose verdict stays INDETERMINATE (service), and a usable answer is not a statement about poor orbits in the unanswered windows.

Post-hoc note (2026-11-07, roborev 15316, 15318): the pre-registered outcome rules above are unchanged and the recorded outcome (`plans/flipped_tail_a4_probe_decision.csv`) is not changed. Two reviews pointed out that the rules do not use P3 and that P3 was compared with the cached Amendment 4 body instead of P2. Read from the saved tables and bodies only, no request: P2 (window Y, filter 300) was a usable body that reproduces the cached body (`same_objects_as_cached` TRUE) and holds two objects, the larger with a position error of 14.307 arcseconds, which is above the tight filter of P3 (5). P3 (the same window, filter 5) was a usable body with one object, error 0.302, at or below 5. So P3 did show the filter has an effect, measured against P2 as the stricter reading asks: P2 is usable, it holds an object above the tight filter, that object is absent at P3, and every object at P3 is at or below the tight filter. Under that stricter reading (ACCEPTED-NO-EFFECT only when P3 shows the effect, an IGNORED outcome when P3 still returns the object, INDETERMINATE when P3 or P2 is unusable) the outcome would still be ACCEPTED-NO-EFFECT: the value 300 is accepted and read by the service, and no object above 120 came back. The scripted P3 check now compares against P2 and is NA unless P2 is usable and holds an object above the tight filter (`fp_liveness()`, tested); the recorded `p3_filter_live` TRUE is the same under that check. The script also refuses to run again over a completed run (`fp_guard_fresh()`), so the recorded files cannot be overwritten.

Post-hoc note (2026-11-07, roborev 15319): `plans/flipped_tail_conclusion.md` now exists and is written by the file target `out_conclusion_md` of `_targets_flipped_tail.R`. It quotes three probe facts from the decision file (the outcome, the requests made and the request cap), not the per-request errors or the P3 check, which stay only in the two probe CSVs named above.

## Conclusion of #24 (owner decision 2026-11-07: stop here)

The owner closed #24 at this point. The statement is: the flipped-search cutoff is noise; known asteroids at or brighter than the physical limit explain at least half of the top windows; the rest stays unexplained. The block below is generated, not written: `scripts/render_plan_0022.R` copies `plans/flipped_tail_conclusion.md` into it, and that file is a target of the project `_targets_flipped_tail.R` (run with `Rscript --vanilla scripts/flipped_tail_evidence.R`), which reads every number from the evidence tables `plans/flipped_tail_a2_*.csv`, `a3_*.csv`, `a4_*.csv`, the probe tables and the cutoff table named in its last column. Every setting of the work lives in `config.R` (`CONFIG_FLIPPED_TAIL`); a test fails when one reappears as a literal in `R/` or `scripts/`. Nothing in the block can be edited by hand without the next render undoing it.

What the block does not settle, stated without numbers: Amendment 4 stays INDETERMINATE (service) whatever the probe returned, because the probe asked about the service and did not reopen the test; the unexplained windows are unexplained, not shown to be anything; no hypothesis tested on them is supported; and the cutoff is a property of the flipped search on this detector, not a statement about any single star.

<!-- BEGIN conclusion -->
The flipped-search cutoff of the detector search is a signal-to-noise ratio of 95.4: the flipped tail at or below it is noise.
Known minor planets at or brighter than the physical brightness limit explain 51 of the 99 answered top windows (share 0.515), which is at least the bar of 0.5.
The other 48 windows are unexplained. The three hypotheses tested on them ended H8a REFUTED, H8b REFUTED, H8c REFUTED; the poor-orbit test (Amendment 4) ended INDETERMINATE (service) (fewer than 80 percent of a set answered); the probe of the filter (5 of at most 5 requests) ended ACCEPTED-NO-EFFECT.
Amendment 3's combined share is 0.515 against the bar of 0.8; whether a cadence mask is justified: FALSE.

| Fact | Value | Read from |
|---|---|---|
| noise cutoff (flipped search SNR, detector-wide 99th percentile) | 95.4 | plans/ccd_search_threshold.csv: flipped_q99 |
| top windows answered | 99 | flipped_tail_a2_windows.csv: condition TOP, query_ok |
| top windows explained by an asteroid at or brighter than the limit | 51 | flipped_tail_a2_windows.csv: condition TOP, hit |
| share of the answered top windows explained | 0.515 | derived: the two rows above |
| bar of the share the statement tests | 0.5 | config.R: ft_conclusion$explained_bar |
| top windows left unexplained | 48 | derived: answered minus explained |
| Amendment 2 verdict | INDETERMINATE (separation) | flipped_tail_a2_decision.csv: verdict |
| Amendment 3 H8a verdict | REFUTED | flipped_tail_a3_verdicts.csv: verdict |
| Amendment 3 H8b verdict | REFUTED | flipped_tail_a3_verdicts.csv: verdict |
| Amendment 3 H8c verdict | REFUTED | flipped_tail_a3_verdicts.csv: verdict |
| Amendment 3 combined share (hits plus newly explained, over answered) | 0.515 | flipped_tail_a3_share.csv: combined share |
| Amendment 3 mask bar | 0.8 | flipped_tail_a3_share.csv: threshold |
| Amendment 3 cadence mask justified | FALSE | flipped_tail_a3_share.csv: mask justified |
| Amendment 4 verdict | INDETERMINATE (service) | flipped_tail_a4_decision.csv: verdict |
| Amendment 4 reason | fewer than 80 percent of a set answered | flipped_tail_a4_decision.csv: reason |
| probe outcome | ACCEPTED-NO-EFFECT | flipped_tail_a4_probe_decision.csv: outcome |
| probe requests made | 5 | flipped_tail_a4_probe_decision.csv: requests_made |
| probe request cap | 5 | flipped_tail_a4_probe_decision.csv: request_cap |
<!-- END conclusion -->

## Note (2026-11-07): `scripts/posthoc_flipped_tail_tracks.R` moved into the pipeline

Added after the sections above; nothing above was edited. The post hoc table
`plans/flipped_tail_posthoc_tracks.csv` is now built by `ev_posthoc_tracks()`
(`R/flipped_evidence.R`) and written by the file target `out_posthoc_tracks` in
`_targets_flipped_tail.R`; its path lives in `ft_files$posthoc_tracks`. A test
rebuilds the committed CSV byte for byte. Reproduce it with
`Rscript --vanilla scripts/run_pipeline.R --project=flipped_tail`.

## Note (2026-11-08): `scripts/render_plan_0022.R` moved into the pipeline

Added after the sections above; nothing above was edited. The conclusion block is now filled by the file target `plan_0022` in `_targets_flipped_tail.R` (`render_plan_block()`, `R/plan_render.R`) from `plans/flipped_tail_conclusion.md`; its path is `ft_files$plan`. It replaces only the lines between `<!-- BEGIN conclusion -->` and `<!-- END conclusion -->`; rendering the committed conclusion gives this file byte for byte (a test).
