# 0014: by-eye check of the six stars that `min_events = 2` would add

EXPLORATORY. This is a look at six light curves, not a test of a
pre-registered hypothesis about the sample, and six stars is too few for any
rate. Nothing here changes `config.R`, the pipeline or any hosted table.

Status: checklist and verdict criteria written and committed before any plot
was made (this file, first commit). Issue: ISSUES.md #15; follows
plans/0013-min-events.md ("By eye: look at the stars that enter the list").

## Question

Plan 0013 found that with `min_events = 2` (a signal counts only if at least 2
of its events have in-transit data, applied to real and flipped signals) the
noise cutoff falls and more stars rise above it than leave. It did not say
whether the entering stars are real signals the old cutoff hid, or systematics
the old cutoff happened to hide. This plan looks at them one by one.

## The six stars (recomputed, not typed)

`scripts/inspect_stars.R` recomputes the list from the stored tables:

1. the vetted and baseline cutoffs come from `vetting_summary_table()` applied
   to `stars`, `vet_signals` and `flipped_signals` at `min_events = 2`
   (the same call as `scripts/record_min_events.R`);
2. per star, the passing signal is the signal among ranks 1 to 3 with
   `n_events_data >= 2` and the largest SNR (ties: lowest rank);
3. the star is inspected when that SNR is in (vetted cutoff, baseline cutoff].

If the recomputed list differs from the six TIC ids in the dispatch, the
recomputed list is used and the difference is reported.

## Method

For each star, from stored data only (`stars`, `signals`, `vet_signals`,
`events`, `flipped_signals`, `cadences`, `quality_cadences`): no download, no
new BLS (box least squares, the periodic box-shaped-dip search) run on the real
curve. The light curve is prepared exactly as the search did
(`prepare_binned()`: segments split at gaps longer than `seg_gap_days`, short
segments dropped, per-segment median, 0.35 d edge trim, 10-minute bins).

Plots (PNG, in the gitignored `data/inspect/`), each with a title that states
the question it answers and the legend below the axes:

- A. full light curve: kept segments, trimmed edges, quality-flagged cadences
  (rug), predicted event times of the passing signal;
- B. phase-folded light curve at the passing period with the BLS box;
- C. odd and even events folded separately;
- D. one zoom per event with data (and per predicted event without data, as an
  empty panel, so gaps are visible);
- E. the flipped (turned upside down) light curve folded at the same period and
  epoch, for comparison.

Tooling note: the Nix R in `default.nix` has no `png` or `cairo` device and no
ggplot2, so the figures are drawn with base graphics into PDF and converted to
PNG with `pdftoppm` (poppler, outside Nix; `sips` is the fallback). No package
is added.

## Checks (numbers behind each criterion)

All are computed per star on the passing signal (period `P`, epoch `t0`, box
duration `D`, SNR) and written to `plans/inspect_six_checks.csv`.

Systematic indicators (S):

- S1 edge. For each event with data, the distance from its centre to the
  nearest edge of its segment BEFORE the trim. Near an edge: at most 1.0 d (the
  0.35 d trim plus 0.65 d for ramps the trim did not reach). Expected share of
  near-edge events at random phase: the share of the star's segment time that
  lies within 1.0 d of a segment edge. S1 is TRUE when at least 2 events with
  data are near an edge and the one-sided binomial probability of that many or
  more at the expected share is below 0.05.
- S2 gap. The same test with the distance to the nearest boundary of a gap in
  the kept cadences longer than 0.1 d (this includes the 0.2 to 0.5 d gaps the
  project attributes to momentum dumps and every run of quality-flagged
  cadences, because kept cadences are those with `QUALITY == 0`), window 0.25 d.
  The expected share at random phase is the share of the star's kept cadences
  within 0.25 d of such a boundary. The pipeline does not decode what each
  quality bit means (`R/quality.R`), so no bit is called a momentum dump.
- S3 other stars. Another searched star shares the signal when it has a signal
  (rank 1 to 3) with period within 1% of `P` and, for at least half of this
  star's events with data (and at least 2), an event centre within
  `max(D, 0.1)` d. Null: the same count with this star's event times shifted by
  `P / 2`. S3 is TRUE when at least 2 other stars on the SAME CAMERA share the
  signal and the count exceeds the null count on that camera by at least 2.
  Counts on the same CCD and on all cameras are also reported.
- S4 flipped. A signal among the flipped search's three peaks for this star
  with period within 1% of `P` (or of `P / 2` or `2 P`) and SNR at least half
  of the passing signal's SNR. TRUE means the null light curve has a feature at
  the same period, so the real one is not special.

Eclipsing-binary indicators (E):

- E1 odd/even. `odd_even_sigma` of the signal (difference of the mean odd and
  even event depths in units of their combined error, from BLS stats). TRUE when
  its absolute value is at least 3. When it is missing the event-table
  version is used (weights 1 / error^2, error = depth / event SNR).
- E2 secondary. Depth of the folded binned curve in a window of width `D`
  centred on phase 0.5, relative to the median out of all windows. TRUE when
  it is at least 3 times its error (robust scatter / sqrt(bins)) AND at least a
  quarter of the primary depth; needs at least 5 bins, else NA.
- E3 V shape. Mean depth in the inner half of the box (phase within `D / 4`)
  over the mean depth in the outer half (`D / 4` to `D / 2`) of the folded
  curve. TRUE when the ratio is at least 2; U-shaped when at most 1.5. Needs
  `D >= 0.08` d (at least about 5 bins across the box), else NA.
- E4 depth too large. Implied radius `R* sqrt(depth)`, `R*` from the TIC
  radius in `stars`. TRUE when it exceeds 2 Jupiter radii (0.2 solar radii,
  about 20 Earth radii), NA when `R*` is missing.

Planet-consistency requirements (P):

- P1 repeats: at least 3 events with data (two cannot show spacing and depth
  agreement).
- P2 depths agree: among events with data and a finite, non-zero event SNR (an
  event that shows no dip counts, with its negative depth), the chi-squared
  p-value of the depths against their weighted mean is above 0.01, and no
  single event carries more than half of the summed squared event SNR.
- P3 not V shaped (E3 not TRUE).
- P4 duration plausible: `D <= 1.5 T`, with the central-transit duration
  `T = 13 h (P / 365.25 d)^(1/3) R* M^(-1/3)` and the crude mass
  `M = R*^0.8` (solar units). This is a rough guide: it is unreliable for giants
  and for evolved stars, and the BLS duration is a five-value grid
  (0.03, 0.05, 0.08, 0.12, 0.2 d), so a factor of 1.5 is the least tolerance
  that does not reject by grid step alone.
- P5 size: E4 not TRUE.

Amendments made while writing the code, committed before any plot was made or
any check was computed on these stars: P2 originally said "a positive SNR",
which would have dropped events that show no dip from the agreement test; and
the S2 expected share was left implicit. Both are stated above now.

## Verdict classes and rule

Applied in this order, by `inspect_rule_verdict()` in `R/inspect.R`, so the
rule is code and not a judgement made after the fact:

1. `systematic`: any of S1, S2, S3, S4 is TRUE.
2. `eclipsing-binary-like`: not systematic, and any of E1, E2, E3, E4 is TRUE.
3. `planet-like`: neither of the above and P1 to P5 are all TRUE. A missing
   P4 or P5 (no stellar radius) stops a star from being planet-like.
4. `inconclusive`: everything else.

A TRUE or FALSE for a check that cannot be computed is NA and is reported as
such; NA never counts as TRUE. The checks table also carries the rule
verdict. The by-eye pass looks at every PNG to (a) confirm or contradict the
numeric shape (E3, P3), (b) catch a computation that is plainly wrong for that
star, and (c) record observations in the reasons. The verdict class is the
rule's. If the eye shows a criterion is unusable for a star the verdict is
kept, the reason is written down, and the criterion is NOT changed afterwards.

## Prediction (written before any plot)

By construction 1% of null stars exceed a q99 cutoff, so about 8 of the 821
searched stars are expected above the vetted cutoff from noise alone, against
the 13 observed in plan 0013. At most about 5 of those 13 are therefore an
excess, and the six that enter are the weakest of the thirteen. I expect most
of the six to be `systematic` or `inconclusive`, and at most one
`planet-like`. I do not expect any star to reach `planet-like` with fewer than
3 events.

## Recommendation rule on `min_events` (written before any plot)

Let `a` be the number of the six that are `planet-like` or
`eclipsing-binary-like` (astrophysical periodic signals) and `s` the number
that are `systematic`.

- `a >= 4`: `min_events = 2` finds real periodic signals the old cutoff hid;
  recommend 2.
- `s >= 4`: the entering stars are mostly systematics the old cutoff happened
  to hide; stay at 1.
- otherwise: six stars do not settle it; stay at 1 (an unexplained effect is
  not evidence for the rule, plan 0013) and say what would.

## Results

Tables between `BEGIN` and `END` markers are filled by
`scripts/render_plan_0014.R` from `plans/inspect_six_*.csv`: the checks from
`scripts/inspect_stars.R` (stored data only), the verdicts from the by-eye pass
(`plans/inspect_six_verdicts.csv`, whose verdict column must equal the rule's;
the script aborts otherwise). Figures: `data/inspect/<tic>_overview.png` and
`<tic>_events.png` (gitignored; regenerate with `scripts/inspect_stars.R`).

### The list, recomputed

The list below is recomputed from the stored tables; it is the same six stars
as in the dispatch. Cutoffs, from plan 0013's committed results:

<!-- BEGIN table:cutoffs -->

| quantity | value |
|---|---|
| baseline cutoff (flipped q99) | 52.04 |
| vetted cutoff (flipped q99, rule on both sides) | 38.57 |
| stars above the baseline cutoff | 9.00 |
| stars above the vetted cutoff | 13.00 |

<!-- END table:cutoffs -->

<!-- BEGIN table:list -->

| tic_id | rank | period_d | duration_d | snr | camera | ccd | tessmag | radius_rsun | n_events | n_events_data |
|---|---|---|---|---|---|---|---|---|---|---|
| 317480955 | 1 | 0.5350 | 0.081 | 49.62 | 2 | 3 | 13.050 | 3.797 | 93 | 55 |
| 192853284 | 1 | 0.9278 | 0.120 | 46.99 | 3 | 1 | 12.650 | 1.958 | 54 | 33 |
| 713222452 | 1 | 2.5260 | 0.081 | 46.79 | 1 | 2 | 8.181 |  | 20 | 11 |
| 382266319 | 1 | 0.5164 | 0.051 | 46.26 | 4 | 2 | 11.420 | 1.224 | 97 | 55 |
| 271642504 | 1 | 0.8524 | 0.201 | 39.68 | 4 | 4 | 12.690 | 1.903 | 59 | 34 |
| 248614881 | 1 | 0.7087 | 0.120 | 39.32 | 1 | 1 | 8.775 | 2.779 | 71 | 40 |

<!-- END table:list -->

### Checks per star

True means the indicator fired (S: systematic, E: eclipsing-binary-like) or the
requirement holds (P: planet-consistent); an empty cell is a check that could not
be computed.

<!-- BEGIN table:flags -->

| tic_id | S1_edge | S2_gap | S3_other_stars | S4_flipped | E1_odd_even | E2_secondary | E3_v_shape | E4_too_large | P1_repeats | P2_depths_agree | P3_not_v | P4_duration | P5_size | rule_verdict |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 317480955 | FALSE | FALSE | FALSE | TRUE | TRUE | TRUE | FALSE | TRUE | TRUE | FALSE | TRUE | TRUE | FALSE | systematic |
| 192853284 | FALSE | FALSE | FALSE | TRUE | FALSE | TRUE | FALSE | TRUE | TRUE | FALSE | TRUE | TRUE | FALSE | systematic |
| 713222452 | FALSE | FALSE | FALSE | FALSE | FALSE | FALSE | FALSE |  | TRUE | FALSE | TRUE |  |  | inconclusive |
| 382266319 | FALSE | FALSE | TRUE | TRUE | TRUE | FALSE |  | TRUE | TRUE | TRUE |  | TRUE | FALSE | systematic |
| 271642504 | FALSE | FALSE | TRUE | TRUE | FALSE | TRUE | FALSE | FALSE | TRUE | TRUE | TRUE | FALSE | TRUE | systematic |
| 248614881 | FALSE | FALSE | FALSE | TRUE | FALSE | TRUE | FALSE | TRUE | TRUE | TRUE | TRUE | TRUE | FALSE | systematic |

<!-- END table:flags -->

The numbers behind them:

<!-- BEGIN table:numbers -->

| tic_id | snr | flipped_rank1_snr | flipped_match_snr | near_edge_share | near_edge_expected | near_gap_share | near_gap_expected | shared_same_camera | shared_null_same_camera | odd_even_sigma | secondary_over_primary | shape_ratio | implied_radius_rjup | events_chisq_p | duration_over_expected |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 317480955 | 49.62 | 52.52 | 52.52 | 0.1455 | 0.2393 | 0.07273 | 0.11650 | 0 | 0 | -5.5430 | 0.91540 | 1.727 | 9.469 | <0.0001 | 0.4950 |
| 192853284 | 46.99 | 43.19 | 43.19 | 0.2121 | 0.2478 | 0.18180 | 0.10820 | 1 | 1 | -0.2047 | 0.96170 | 1.648 | 3.986 | 0.0069 | 0.9920 |
| 713222452 | 46.79 | 13.98 | 13.98 | 0.1818 | 0.2425 | 0.09091 | 0.10410 | 0 | 0 | 0.6595 | -0.01088 | 1.451 |  | <0.0001 |  |
| 382266319 | 46.26 | 38.45 | 38.45 | 0.1455 | 0.2485 | 0.09091 | 0.10710 | 3 | 1 | 4.1120 | -0.38910 |  | 5.948 | >0.9999 | 0.7232 |
| 271642504 | 39.68 | 38.42 | 38.42 | 0.2059 | 0.2601 | 0.11760 | 0.09043 | 3 | 0 | 0.4414 | 0.96530 | 1.599 | 1.651 | 0.3196 | 1.7450 |
| 248614881 | 39.32 | 37.49 | 37.49 | 0.1500 | 0.2562 | 0.10000 | 0.10380 | 1 | 0 | -0.1865 | 0.94440 | 1.306 | 5.170 | >0.9999 | 0.8394 |

<!-- END table:numbers -->

### Verdicts

<!-- BEGIN table:summary -->

Of 6 stars: 5 systematic, 0 eclipsing-binary-like, 0 planet-like, 1 inconclusive.

<!-- END table:summary -->

The reasons (the verdict class is the rule's; the sentences record what the
panels showed):

<!-- BEGIN table:reasons -->

| tic_id | verdict | reasons |
|---|---|---|
| 317480955 | systematic | S4_flipped TRUE: the flipped light curve has its own top peak at this period and it is stronger than the real one (flipped_match_snr against snr), so the signal is not special. Panels B, C and E: a smooth wave with a similar shape folded and flipped, no flat-bottomed dip; panel D: the odd/even difference (E1_odd_even TRUE) is the wave's, not an eclipse's. Panel A and the events figure: scatter grows towards the end of each segment on a faint star. S1_edge and S2_gap FALSE: no edge or gap effect. E2_secondary and E4_too_large are also TRUE (secondary as deep as the primary; implied radius far above 2 Jupiter radii). |
| 192853284 | systematic | S4_flipped TRUE: the flipped light curve peaks at this period with a similar SNR. Panels B, C and E: a smooth wave with two almost equal minima per folded period (E2_secondary TRUE, secondary_over_primary near 1), so the folded period is a multiple of the variation; no flat-bottomed dip, the box sits on one minimum. The events figure: every event is the bottom of the same wave. S1_edge, S2_gap and S3_other_stars FALSE; P2_depths_agree FALSE. Periodic stellar variability or a blend, not a transit. |
| 713222452 | inconclusive | No systematic or binary indicator: S1_edge, S2_gap, S3_other_stars, S4_flipped, E1_odd_even, E2_secondary and E3_v_shape are all FALSE (panel E: the flipped curve has only a weak peak at this period; panel D: odd and even dips agree; panel B: nothing at phase 0.5). The rule cannot call it planet-like: the catalogue has no stellar radius (P4_duration and P5_size NA), and P2_depths_agree is FALSE because event errors assume white noise (events_chisq_p) while the events figure shows dips of similar depth and shape in every event with data on a bright star with correlated noise, so P2 is unusable here. Panel C: a flat-bottomed dip with sloped sides, not a V. By eye this is the only one of the six that looks like a real eclipse or transit; without a radius an eclipsing binary (or a blended one) cannot be ruled out. |
| 382266319 | systematic | S3_other_stars TRUE (other stars on the same camera share this period and its event times, against the shifted-epoch null) and S4_flipped TRUE (flipped peak at this period). Panels A, B, C and E: a large-amplitude periodic variable with several equal minima per folded period, so the box picks one of several equal troughs; the events figure shows every event is one minimum of that wave. E1_odd_even and E4_too_large TRUE (depth far above any planet). shape_ratio NA because the box is narrower than the minimum for judging shape. S1_edge and S2_gap FALSE. |
| 271642504 | systematic | S3_other_stars TRUE (other stars on the same camera share period and events) and S4_flipped TRUE (flipped peak at this period). E2_secondary TRUE: the secondary is as deep as the primary. Panels B, C and E: a low-amplitude smooth wave; the box is the widest on the grid and sits in a trough, no flat bottom, no sharp ingress; the events figure shows the same wave in every event. P4_duration FALSE (box much longer than a planet transit of this star). S1_edge and S2_gap FALSE. |
| 248614881 | systematic | S4_flipped TRUE (flipped peak at this period) and E2_secondary TRUE (secondary as deep as the primary), E4_too_large TRUE. Panels B, C and E: a regular wave of a few per cent with two almost equal minima per folded period, no flat-bottomed dip; panel D: odd and even identical; the events figure shows the same wave in every event, including those next to flagged cadences, so no gap or flag effect (S1_edge, S2_gap FALSE). Periodic stellar variability, not a transit. |

<!-- END table:reasons -->

### What the pictures show

Every star except TIC 713222452 folds to a smooth wave, not a dip: the same
shape at the real period and, flipped, at the flipped search's own top peak, a
secondary minimum about as deep as the primary, and every individual event in
the events figures is the bottom of the same wave. They are periodic variable
stars, or the neighbours of one (for some, other stars on the same camera share
their period and event times: `shared_same_camera` against
`shared_null_same_camera`). None of the stars has edge or gap excess
(`S1_edge`, `S2_gap` are false throughout): the segment-edge trim and the gap
handling are not what lets them through.

One star is different, TIC 713222452: a flat-bottomed dip with sloped sides, about the
same depth in every event that has data, no secondary, no odd/even
difference, and a flipped curve whose own peak at that period is weak. It
looks like a real eclipse or transit on a bright star. The rule leaves it
`inconclusive` because the catalogue has no stellar radius for it and the
depth-agreement test is the wrong tool for a bright star with correlated noise
(below). Its SNR is below the baseline cutoff, so the current pipeline does not
list it.

### Criteria that proved unusable or misleading

Written down, not changed after the fact:

- S4 (flipped match) cannot tell instrumental systematics from intrinsic
  periodic variability: a smooth variable gives a BLS peak both as a dip and,
  flipped, as a peak, at the same period. The class name `systematic` therefore
  covers stellar variables here; the edge and gap indicators (S1, S2), which are
  the instrumental ones, fired for none.
- P2 (depths agree) uses white-noise event errors. On a bright star with
  correlated noise the chi-squared is far too small a probability for events
  that agree to the eye. It is unusable for TIC 713222452.
- P4 and P5 need the TIC stellar radius, which is missing for TIC 713222452; E3
  needs a box of at least 0.08 d, so it was not computed for TIC 382266319.
- E1 (odd/even) fired for variables with large-amplitude waves; a wave with
  several minima per folded period gives unequal odd and even means without any
  eclipse. It supports "not a planet" there but not "eclipsing binary".

### Recommendation on `min_events`

By the rule written before any plot:

<!-- BEGIN table:recommendation -->

| n_stars | n_astrophysical | n_systematic | n_other | recommended_min_events | reason |
|---|---|---|---|---|---|
| 6 | 0 | 5 | 1 | 1 | at least 4 systematic: the entering stars are systematics the old cutoff hid |

<!-- END table:recommendation -->

<!-- BEGIN table:recommendation_reason -->

at least 4 systematic: the entering stars are systematics the old cutoff hid

<!-- END table:recommendation_reason -->

What it implies: `min_events` stays 1 and `config.R` is unchanged. The rule's
sentence above says "systematics"; the pictures say stellar variability (see the
unusable-criteria list), which leads to the same recommendation. Staying at 1
keeps TIC 713222452 off the list, a probable real dip that the 99th percentile of
the flipped (null) search hides. Setting 2 would list it together with the
variables, which is a poor trade for a list a person must read: most of what
enters is not a transit. The event count is not the lever. A likely reason, NOT
measured here, is that the flipped peaks that set the cutoff come from the same
kind of smooth variable: for the variables above the flipped peak at their own
period is nearly as strong as the real one (`flipped_rank1_snr` against `snr`),
so a cutoff built from flipped light curves mixes noise with variability. Six
stars cannot say how much of the cutoff that is. What would is a separate,
pre-registered experiment that applies the S4 test to the null side too (drop a
star's peaks when its real and flipped top peaks share a period) and re-takes the
99th percentile; that is not done here. The stars that stay above the vetted
cutoff in plan 0013 were not inspected.

## Limits

Six stars, one sector, one camera set. No new data. TIC radius as stored; the
mass relation is crude. The by-eye part is a judgement by one reader (the
agent), not an independent review.
