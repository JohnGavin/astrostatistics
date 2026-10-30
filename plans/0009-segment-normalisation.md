# 0009: normalise each light-curve segment by its own median

Every table below is generated from the CSVs in `plans/segment_*.csv` by
`scripts/compare_segments.R` and `scripts/render_plan_0009.R`. Nothing between
a `BEGIN` and an `END` marker is typed by hand.

## Problem

`normalise_lc()` divided each star's whole light curve by one global median.
Sector 98 data arrive in about four stretches (segments) separated by gaps,
and whole segments sit at different flux levels. Of the six stars above the
flipped-light-curve 99th percentile (the "cutoff", the noise threshold from
BLS, box least squares, run on flipped light curves), five had a rank-1 signal
(BLS period with the highest SNR, signal to noise ratio) that folds on those level
jumps: the listed depth equals a segment's offset while the local depth
is near zero, and/or the dips sit within 0.25 d of a segment edge. Only
TIC 32829837 (period near 1.468 d) looked like a real repeating dip
(finding of 2026-10-29).

## Change (one change in this experiment)

Split each star's cadences at gaps longer than `seg_gap_days`, divide flux and
flux_err in each segment by that segment's own median, drop segments with fewer
than `seg_min_points` cadences. Nothing else changes: no running-median or
spline detrending, no edge trimming, no BLS parameter changes. The same
function prepares the light curve for the real search, the flipped (noise)
search and injection-recovery. Injections are still put in AFTER
normalisation, as before, so an injected box is not rescaled.

<!-- BEGIN table:settings -->
<!-- END table:settings -->

## Evidence for the two settings

Gaps between consecutive cadences of the same star, by size (days), over the
searched stars (`per_star` is gaps per star):

<!-- BEGIN table:gap_classes -->
<!-- END table:gap_classes -->

How the number of segments and the dropped segments change with the gap
threshold (the dropped counts use the min-points setting above):

<!-- BEGIN table:gap_sensitivity -->
<!-- END table:gap_sensitivity -->

Segments per star at the chosen threshold:

<!-- BEGIN table:counts -->
<!-- END table:counts -->

Short-segment rule at the chosen settings:

<!-- BEGIN table:drops -->
<!-- END table:drops -->

## Prediction (written before the re-run)

- TIC 32829837 stays above the cutoff with the same period (about 1.468 d).
- The other five (TIC 294094253, 317190875, 358108279, 436639526, 448894790)
  drop below the cutoff.
- The cutoff itself may move, because flipped light curves also lose the
  jumps. Old and new values are reported either way.

## Results

Headline numbers:

<!-- BEGIN table:headline -->
<!-- END table:headline -->

Noise threshold table, old (stage 1c) vs new:

<!-- BEGIN table:threshold -->
<!-- END table:threshold -->

Injection-recovery rate by injected depth, old vs new:

<!-- BEGIN table:recovery -->
<!-- END table:recovery -->

The six named stars, old vs new (rank-1 signal; `above` means best SNR above
that run's own cutoff):

<!-- BEGIN table:six_tics -->
<!-- END table:six_tics -->

### Did the prediction hold

<!-- BEGIN table:prediction -->
<!-- END table:prediction -->

<!-- BEGIN table:verdict -->
<!-- END table:verdict -->

### Stars above the cutoff

Old (stage 1c):

<!-- BEGIN table:above_old -->
<!-- END table:above_old -->

New:

<!-- BEGIN table:above_new -->
<!-- END table:above_new -->

### Artefact flags for every star above the cutoff

`local_over_listed` is the median depth measured against the same segment's
baseline within 1 d of the event, divided by the listed event depth (near 1
for a real dip, near 0 for a level step). `share_near_edge` is the share of
events within 0.25 d of a segment edge. `max_segment_offset_ppm` is the
largest segment-median offset from the star's global median.

Old signals:

<!-- BEGIN table:flags_old -->
<!-- END table:flags_old -->

New signals:

<!-- BEGIN table:flags_new -->
<!-- END table:flags_new -->
