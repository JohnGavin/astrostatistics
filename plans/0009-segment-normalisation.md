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

| setting | value | meaning |
|---|---|---|
| seg_gap_days | 0.5 | a gap between cadences longer than this (days) starts a new segment |
| seg_min_points | 720.0 | a segment with fewer cadences than this is dropped |

<!-- END table:settings -->

## Evidence for the two settings

Gaps between consecutive cadences of the same star, by size (days), over the
searched stars (`per_star` is gaps per star):

<!-- BEGIN table:gap_classes -->

| gap_days | n_gaps | per_star |
|---|---|---|
| [0,0.1] | 9900000 | 12060.000000 |
| (0.1,0.2] | 4 | 0.004872 |
| (0.2,0.3] | 4348 | 5.296000 |
| (0.3,0.4] | 143 | 0.174200 |
| (0.4,0.5] | 768 | 0.935400 |
| (0.5,1] | 34 | 0.041410 |
| (1,4] | 14 | 0.017050 |
| (4,Inf] | 2388 | 2.909000 |

<!-- END table:gap_classes -->

How the number of segments and the dropped segments change with the gap
threshold (the dropped counts use the min-points setting above):

<!-- BEGIN table:gap_sensitivity -->

| gap_days | n_segments | stars_with_4 | short_segments | short_cadences |
|---|---|---|---|---|
| 0.25 | 7210 | 0 | 4050 | 594400 |
| 0.50 | 3257 | 757 | 103 | 6664 |
| 1.00 | 3223 | 787 | 70 | 2866 |
| 2.00 | 3221 | 788 | 68 | 2494 |

<!-- END table:gap_sensitivity -->

Segments per star at the chosen threshold:

<!-- BEGIN table:counts -->

| n_segments | n_stars |
|---|---|
| 1 | 6 |
| 2 | 18 |
| 3 | 9 |
| 4 | 757 |
| 5 | 28 |
| 6 | 2 |
| 8 | 1 |

<!-- END table:counts -->

Short-segment rule at the chosen settings:

<!-- BEGIN table:drops -->

| quantity | value |
|---|---|
| segments | 3257 |
| segments dropped | 103 |
| cadences | 9908000 |
| cadences dropped | 6664 |
| stars | 821 |
| stars with a dropped segment | 87 |
| longest dropped segment (cadences) | 599 |
| shortest kept segment (cadences) | 952 |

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

| quantity | value |
|---|---|
| stars checked | 6.00 |
| predictions held | 1.00 |
| old cutoff (flipped q99) | 101.70 |
| new cutoff (flipped q99) | 95.67 |
| stars above cutoff, old | 6.00 |
| stars above cutoff, new | 10.00 |

<!-- END table:headline -->

Noise threshold table, old (stage 1c) vs new:

<!-- BEGIN table:threshold -->

| metric | old | new | change |
|---|---|---|---|
| n_flipped | 821.000 | 821.000 | 0.0000 |
| flipped_q50 | 5.668 | 4.873 | -0.7951 |
| flipped_q90 | 24.310 | 16.450 | -7.8570 |
| flipped_q95 | 38.950 | 36.180 | -2.7610 |
| flipped_q99 | 101.700 | 95.670 | -5.9970 |
| flipped_q99_9 | 228.200 | 236.700 | 8.5360 |
| flipped_max | 235.600 | 262.600 | 26.9900 |
| n_real | 821.000 | 821.000 | 0.0000 |
| real_median | 5.558 | 4.772 | -0.7861 |
| real_max | 275.000 | 251.000 | -23.9800 |
| n_real_above_flipped_q99 | 6.000 | 10.000 | 4.0000 |
| n_real_above_flipped_q99_9 | 2.000 | 2.000 | 0.0000 |
| n_real_above_flipped_max | 2.000 | 0.000 | -2.0000 |
| n_real_above_own_flipped | 383.000 | 379.000 | -4.0000 |

<!-- END table:threshold -->

Injection-recovery rate by injected depth, old vs new:

<!-- BEGIN table:recovery -->

| inj_depth | n | old_recovered | new_recovered | old_rate | new_rate | change |
|---|---|---|---|---|---|---|
| 0.001 | 100 | 24 | 33 | 0.24 | 0.33 | 0.09 |
| 0.003 | 100 | 70 | 79 | 0.70 | 0.79 | 0.09 |
| 0.010 | 100 | 85 | 89 | 0.85 | 0.89 | 0.04 |

<!-- END table:recovery -->

The six named stars, old vs new (rank-1 signal; `above` means best SNR above
that run's own cutoff):

<!-- BEGIN table:six_tics -->

| tic_id | old_period_d | new_period_d | old_snr | new_snr | old_depth_ppm | new_depth_ppm | old_above | new_above |
|---|---|---|---|---|---|---|---|---|
| 32829837 | 1.468 | 1.468 | 252.4 | 251.0 | 27680 | 27440 | TRUE | TRUE |
| 294094253 | 10.670 | 14.470 | 118.7 | 148.4 | 3638 | 8675 | TRUE | TRUE |
| 317190875 | 7.225 | 17.860 | 131.0 | 135.1 | 3210 | 9972 | TRUE | TRUE |
| 358108279 | 21.770 | 21.760 | 151.0 | 149.3 | 101400 | 85200 | TRUE | TRUE |
| 436639526 | 10.700 | 14.660 | 275.0 | 237.8 | 8462 | 14250 | TRUE | TRUE |
| 448894790 | 12.390 | 13.990 | 141.8 | 133.5 | 4836 | 5905 | TRUE | TRUE |

<!-- END table:six_tics -->

### Did the prediction hold

<!-- BEGIN table:prediction -->

| tic_id | predicted | observed_above | observed_same_period | held |
|---|---|---|---|---|
| 32829837 | stays above, same period | TRUE | TRUE | TRUE |
| 294094253 | drops below | TRUE | FALSE | FALSE |
| 317190875 | drops below | TRUE | FALSE | FALSE |
| 358108279 | drops below | TRUE | TRUE | FALSE |
| 436639526 | drops below | TRUE | FALSE | FALSE |
| 448894790 | drops below | TRUE | FALSE | FALSE |

<!-- END table:prediction -->

<!-- BEGIN table:verdict -->

The prediction held for 1 of 6 stars (6 of them above the new cutoff). Cutoff (flipped 99th percentile): 101.67 before, 95.67 after. Stars above the cutoff: 6 before, 10 after.

<!-- END table:verdict -->

### Stars above the cutoff

Old (stage 1c):

<!-- BEGIN table:above_old -->

| tic_id | tessmag | camera | best_snr | period_d | duration_h | depth_ppm | snr_rank1 |
|---|---|---|---|---|---|---|---|
| 436639526 | 7.789 | 1 | 275.0 | 10.700 | 4.824 | 8462 | 275.0 |
| 32829837 | 11.980 | 2 | 252.4 | 1.468 | 2.880 | 27680 | 252.4 |
| 358108279 | 12.730 | 4 | 151.0 | 21.770 | 1.944 | 101400 | 151.0 |
| 448894790 | 5.315 | 1 | 141.8 | 12.390 | 4.824 | 4836 | 141.8 |
| 317190875 | 6.471 | 2 | 131.0 | 7.225 | 4.824 | 3210 | 131.0 |
| 294094253 | 8.236 | 4 | 118.7 | 10.670 | 4.824 | 3638 | 118.7 |

<!-- END table:above_old -->

New:

<!-- BEGIN table:above_new -->

| tic_id | tessmag | camera | best_snr | period_d | duration_h | depth_ppm | snr_rank1 |
|---|---|---|---|---|---|---|---|
| 32829837 | 11.980 | 2 | 251.00 | 1.4680 | 2.880 | 27440 | 251.00 |
| 436639526 | 7.789 | 1 | 237.80 | 14.6600 | 2.880 | 14250 | 237.80 |
| 358108279 | 12.730 | 4 | 149.30 | 21.7600 | 2.880 | 85200 | 149.30 |
| 294094253 | 8.236 | 4 | 148.40 | 14.4700 | 4.824 | 8675 | 148.40 |
| 317190875 | 6.471 | 2 | 135.10 | 17.8600 | 1.944 | 9972 | 135.10 |
| 448894790 | 5.315 | 1 | 133.50 | 13.9900 | 4.824 | 5905 | 133.50 |
| 158940576 | 7.769 | 1 | 124.90 | 14.4400 | 4.824 | 8027 | 124.90 |
| 391893375 | 9.687 | 4 | 110.80 | 14.5100 | 4.824 | 10060 | 110.80 |
| 180977390 | 13.160 | 3 | 97.62 | 0.8502 | 1.224 | 21690 | 97.62 |
| 139670098 | 7.435 | 2 | 96.21 | 14.6000 | 4.824 | 4010 | 96.21 |

<!-- END table:above_new -->

### Artefact flags for every star above the cutoff

`local_over_listed` is the median depth measured against the same segment's
baseline within 1 d of the event, divided by the listed event depth (near 1
for a real dip, near 0 for a level step). `share_near_edge` is the share of
events within 0.25 d of a segment edge. `max_segment_offset_ppm` is the
largest segment-median offset from the star's global median.

Old signals:

<!-- BEGIN table:flags_old -->

| tic_id | period_d | snr | n_segments | max_segment_offset_ppm | n_events | listed_depth_ppm | local_depth_ppm | local_over_listed | n_events_near_edge | share_near_edge |
|---|---|---|---|---|---|---|---|---|---|---|
| 436639526 | 10.700 | 275.0 | 4 | 13270 | 4 | 7103.0 | -70.38 | -0.009908 | 2 | 0.50000 |
| 32829837 | 1.468 | 252.4 | 4 | 3667 | 23 | 28190.0 | 29420.00 | 1.044000 | 2 | 0.08696 |
| 358108279 | 21.770 | 151.0 | 4 | 15970 | 3 | 86070.0 | 92370.00 | 1.073000 | 2 | 0.66670 |
| 448894790 | 12.390 | 141.8 | 5 | 5430 | 2 | 5630.0 | 2841.00 | 0.504600 | 1 | 0.50000 |
| 317190875 | 7.225 | 131.0 | 4 | 9341 | 6 | 410.2 | -48.82 | -0.119000 | 3 | 0.50000 |
| 294094253 | 10.670 | 118.7 | 4 | 5282 | 3 | 5161.0 | 137.90 | 0.026720 | 1 | 0.33330 |

<!-- END table:flags_old -->

New signals:

<!-- BEGIN table:flags_new -->

| tic_id | period_d | snr | n_segments | max_segment_offset_ppm | n_events | listed_depth_ppm | local_depth_ppm | local_over_listed | n_events_near_edge | share_near_edge |
|---|---|---|---|---|---|---|---|---|---|---|
| 32829837 | 1.4680 | 251.00 | 4 | 3667 | 23 | 27750 | 29410 | 1.0600 | 2 | 0.08696 |
| 436639526 | 14.6600 | 237.80 | 4 | 13270 | 1 | 14140 | 14180 | 1.0020 | 1 | 1.00000 |
| 358108279 | 21.7600 | 149.30 | 4 | 15970 | 3 | 82380 | 84080 | 1.0210 | 2 | 0.66670 |
| 294094253 | 14.4700 | 148.40 | 4 | 5282 | 1 | 8672 | 8704 | 1.0040 | 1 | 1.00000 |
| 317190875 | 17.8600 | 135.10 | 4 | 9341 | 1 | 9985 | 10030 | 1.0040 | 1 | 1.00000 |
| 448894790 | 13.9900 | 133.50 | 5 | 5430 | 1 | 5900 | 5721 | 0.9698 | 1 | 1.00000 |
| 158940576 | 14.4400 | 124.90 | 4 | 6730 | 1 | 8005 | 8026 | 1.0030 | 1 | 1.00000 |
| 391893375 | 14.5100 | 110.80 | 4 | 10960 | 1 | 10030 | 9870 | 0.9842 | 1 | 1.00000 |
| 180977390 | 0.8502 | 97.62 | 4 | 2186 | 34 | 21630 | 21530 | 0.9954 | 0 | 0.00000 |
| 139670098 | 14.6000 | 96.21 | 4 | 3959 | 1 | 3974 | 3718 | 0.9356 | 1 | 1.00000 |

<!-- END table:flags_new -->

## What the results say

The prediction did not hold (see "Did the prediction hold"): all six stars are
still above the cutoff, and more stars are above it than before. But the
reason they are above has changed, and the tables show how.

- The level-jump signature is gone. In the old flags, three of the six had a
  `local_over_listed` near zero (the listed depth was a segment offset, not a
  dip). In the new flags every rank-1 signal has `local_over_listed` close to 1.
- What replaced it is a single deep dip at a segment edge. Most new signals
  have `n_events` = 1 and `share_near_edge` = 1: one transit-like dip at the
  start or end of a segment, and BLS picks a period (longer than the segment)
  that fits that one event. These are not repeating signals.
- Two signals repeat and sit away from edges (`n_events` of several and
  `share_near_edge` near 0): TIC 32829837 (unchanged period) and TIC 180977390
  (newly above the cutoff).
- The cutoff fell a little and the injection-recovery rate rose at every
  depth (see the tables), so the search is slightly more sensitive and its
  noise floor slightly lower, as expected once level jumps no longer inflate
  the scatter.

Reading: per-segment normalisation removed one class of artefact (level steps
between segments) and exposed another that the global median had been hiding
(consistent with flux ramps at segment edges, a known kind of TESS
scattered-light and thermal systematic; not yet checked against the pixel or
background data). This experiment changed one thing, so the edge dips are a
finding for the next experiment, not a defect of this one.

## Recommended next steps

1. Trim a fixed margin from each segment edge (one change), choose the margin
   from where the ramp ends in the edge-dip stars, and re-run the same
   comparison. Prediction to state first: the single-event, edge-sited signals
   disappear and the two repeating signals remain.
2. Separately, add a running-median detrend (one change) and compare.
3. Require at least two or three events for a signal to count as above the
   cutoff; the flags already count events.
4. Restage to the dashboard and Hugging Face only after step 1, since the
   current top list is dominated by edge dips. At that restage, do ISSUES #8
   (integer IDs).
5. Do not publish this run's tables until then: nothing was uploaded.
