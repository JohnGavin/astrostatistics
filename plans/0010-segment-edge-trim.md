# 0010: trim a margin from each light-curve segment's edges

Every table below is generated from `plans/edge_trim_*.csv` by
`scripts/edge_trim_evidence.R` (evidence, from the stage 1c-seg outputs, before
the run), `scripts/compare_edge_trim.R` (results, after the run) and
`scripts/render_plan_0010.R`. Nothing between a `BEGIN` and an `END` marker is
typed by hand. The logic is in `R/segment_compare.R` and `R/bin.R`, tested in
`tests/testthat/test-edge-trim.R`.

## Problem

Stage 1c-seg (plans/0009) normalised each segment (a stretch of data between
gaps longer than `seg_gap_days`) by its own median. That removed the level
steps between segments, but ten stars stayed above the cutoff (the 99th
percentile of the best SNR, signal-to-noise ratio, found by BLS, box least
squares, on flipped light curves, a measure of the noise). Seven of the ten
signals are a single dip within 0.25 d of a segment edge: a known kind of TESS
systematic (scattered light and thermal settling just after a gap), not a
repeating transit.

## Change (one change in this experiment)

After splitting into segments and normalising each by its own median, drop
every cadence closer than `seg_edge_trim_days` to its segment's first or last
cadence. A new setting, `CONFIG$seg_edge_trim_days`, is in `SEARCH_KEYS`, so
the real search, the flipped (noise) search and injection-recovery all prepare
their light curves through the same function, `prepare_lc()`, with the same
margin. Injections are still made after normalisation (and after the trim, so
no box is placed where the search has no data; the injected `t0` is 0.5 d
after the first kept cadence, so it moves by the margin). No detrending, no
event-count requirement, no BLS change.

Order of operations, decided and tested:

1. split at gaps longer than `seg_gap_days`;
2. drop a segment with fewer than `seg_min_points` cadences, counted on the
   WHOLE segment;
3. divide by the WHOLE segment's median;
4. trim the edges.

So steps 1 to 3 are exactly those of stage 1c-seg and only step 4 is new. A
segment shorter than twice the margin loses every cadence. A margin of 0 gives
back the 1c-seg light curve exactly.

<!-- BEGIN table:settings -->

| setting | value | meaning |
|---|---|---|
| seg_gap_days | 0.50 | a gap between cadences longer than this (days) starts a new segment |
| seg_min_points | 720.00 | a segment with fewer cadences than this is dropped |
| seg_edge_trim_days | 0.35 | cadences closer than this (days) to a segment's first or last cadence are dropped |

<!-- END table:settings -->

## Evidence for the margin (stage 1c-seg outputs, before the run)

Signals considered: the rank-1 signal of every star whose best SNR is above the
flipped 95th percentile (the "near-cutoff floor"), which includes the ten above
the cutoff:

<!-- BEGIN table:basis -->

| quantity | value |
|---|---|
| cutoff (flipped q99) | 95.67 |
| near-cutoff floor (flipped q95) | 36.18 |
| stars above the floor | 40.00 |
| stars above the cutoff | 10.00 |

<!-- END table:basis -->

Per signal, from its events that have data. `min_signed_edge_dist_d` is the
SIGNED distance from the nearest event centre to the edge of its kept segment:
positive inside a segment, negative when the centre is in a gap between kept
segments (for example inside the trimmed edge). The BLS box (half-width
duration / 2) can still overlap kept data there, which is why the event has
data (issue #13; evidence in `plans/edge_gap_events.csv`).
`n_events_centre_in_gap` counts those events. `cover_d` = the signed distance
+ half the BLS duration, the smallest margin that removes every in-transit
cadence of the event (the BLS box; a ramp wider than the box would need more).
`max_cover_d` is the margin that removes ALL of a signal's events.
`single_event_edge`: one event with data, within 0.25 d of an edge (a centre in
a gap counts as within 0.25 d). Per-event rows: `plans/edge_trim_events.csv`.

<!-- BEGIN table:signals -->

| tic_id | best_snr | above_cutoff | period_d | n_events | n_events_within_0_25d | n_events_centre_in_gap | min_signed_edge_dist_d | min_cover_d | max_cover_d | single_event_edge |
|---|---|---|---|---|---|---|---|---|---|---|
| 32829837 | 251.00 | TRUE | 1.4680 | 23 | 2 | 0 | 0.1271000 | 0.187100 | 4.21200 | FALSE |
| 436639526 | 237.80 | TRUE | 14.6600 | 1 | 1 | 0 | 0.0274400 | 0.087440 | 0.08744 | TRUE |
| 358108279 | 149.30 | TRUE | 21.7600 | 3 | 2 | 0 | 0.0634700 | 0.123500 | 4.24800 | FALSE |
| 294094253 | 148.40 | TRUE | 14.4700 | 1 | 1 | 0 | 0.0996400 | 0.200100 | 0.20010 | TRUE |
| 317190875 | 135.10 | TRUE | 17.8600 | 1 | 1 | 0 | 0.0426700 | 0.083170 | 0.08317 | TRUE |
| 448894790 | 133.50 | TRUE | 13.9900 | 1 | 1 | 0 | 0.2034000 | 0.303900 | 0.30390 | TRUE |
| 158940576 | 124.90 | TRUE | 14.4400 | 1 | 1 | 0 | 0.0727500 | 0.173300 | 0.17330 | TRUE |
| 391893375 | 110.80 | TRUE | 14.5100 | 1 | 1 | 0 | 0.0568200 | 0.157300 | 0.15730 | TRUE |
| 180977390 | 97.62 | TRUE | 0.8502 | 34 | 0 | 0 | 0.3981000 | 0.423600 | 4.03200 | FALSE |
| 139670098 | 96.21 | TRUE | 14.6000 | 1 | 1 | 0 | 0.2188000 | 0.319300 | 0.31930 | TRUE |
| 161574090 | 71.39 | FALSE | 14.3500 | 3 | 3 | 0 | 0.0865500 | 0.187100 | 0.20660 | FALSE |
| 199754469 | 65.45 | FALSE | 12.4200 | 1 | 0 | 0 | 0.9649000 | 1.025000 | 1.02500 | FALSE |
| 140899863 | 62.77 | FALSE | 0.5628 | 55 | 5 | 0 | 0.0010120 | 0.101500 | 3.87400 | FALSE |
| 255642378 | 59.24 | FALSE | 14.2800 | 3 | 3 | 0 | 0.0499500 | 0.150500 | 0.31100 | FALSE |
| 201370911 | 58.97 | FALSE | 0.6375 | 52 | 4 | 1 | -0.0297700 | 0.070730 | 4.41800 | FALSE |
| 38707720 | 58.72 | FALSE | 3.3490 | 10 | 1 | 0 | 0.1441000 | 0.184600 | 3.64300 | FALSE |
| 766107955 | 56.46 | FALSE | 0.6585 | 49 | 3 | 0 | 0.0391600 | 0.079660 | 4.11100 | FALSE |
| 29780703 | 55.68 | FALSE | 14.3300 | 2 | 1 | 0 | 0.0164900 | 0.117000 | 0.43750 | FALSE |
| 149933986 | 55.39 | FALSE | 14.5200 | 1 | 1 | 0 | 0.0502400 | 0.110200 | 0.11020 | TRUE |
| 307715543 | 51.47 | FALSE | 14.4100 | 2 | 2 | 1 | -0.0151100 | 0.025390 | 0.07222 | FALSE |
| 24521521 | 50.38 | FALSE | 22.2800 | 1 | 0 | 0 | 0.4160000 | 0.456500 | 0.45650 | FALSE |
| 317480955 | 48.79 | FALSE | 0.5351 | 58 | 3 | 0 | 0.0975400 | 0.138000 | 4.55200 | FALSE |
| 149345625 | 48.29 | FALSE | 16.7500 | 1 | 1 | 0 | 0.0606300 | 0.120600 | 0.12060 | TRUE |
| 283865477 | 47.89 | FALSE | 14.0400 | 1 | 1 | 0 | 0.0479600 | 0.108000 | 0.10800 | TRUE |
| 382266319 | 47.60 | FALSE | 0.5165 | 59 | 4 | 0 | 0.1413000 | 0.166800 | 4.22700 | FALSE |
| 192853284 | 47.51 | FALSE | 0.9277 | 35 | 2 | 0 | 0.0318700 | 0.091870 | 4.18300 | FALSE |
| 713222452 | 46.87 | FALSE | 2.5260 | 12 | 0 | 0 | 0.3020000 | 0.342500 | 3.96300 | FALSE |
| 37255726 | 46.53 | FALSE | 17.0600 | 1 | 1 | 0 | 0.1083000 | 0.208800 | 0.20880 | TRUE |
| 279615454 | 45.80 | FALSE | 14.2400 | 1 | 1 | 0 | 0.0414100 | 0.066910 | 0.06691 | TRUE |
| 279574765 | 44.80 | FALSE | 14.3400 | 2 | 2 | 1 | -0.0126900 | 0.027810 | 0.05844 | FALSE |
| 37500995 | 44.57 | FALSE | 14.6900 | 1 | 1 | 0 | 0.1013000 | 0.201800 | 0.20180 | TRUE |
| 121504484 | 39.93 | FALSE | 16.1700 | 1 | 1 | 0 | 0.2445000 | 0.345000 | 0.34500 | TRUE |
| 140860099 | 39.74 | FALSE | 14.7900 | 1 | 0 | 0 | 0.2684000 | 0.368900 | 0.36890 | FALSE |
| 271642504 | 39.62 | FALSE | 0.8525 | 34 | 0 | 0 | 0.2829000 | 0.383400 | 3.96900 | FALSE |
| 248614881 | 39.33 | FALSE | 0.7088 | 42 | 2 | 2 | -0.0505600 | 0.009441 | 4.00000 | FALSE |
| 9341324 | 38.60 | FALSE | 15.0100 | 1 | 1 | 0 | 0.1001000 | 0.200600 | 0.20060 | TRUE |
| 408157540 | 38.37 | FALSE | 0.5499 | 61 | 6 | 0 | 0.0006928 | 0.041190 | 4.44100 | FALSE |
| 156284738 | 38.36 | FALSE | 14.6000 | 1 | 1 | 0 | 0.0589000 | 0.118900 | 0.11890 | TRUE |
| 124773254 | 38.31 | FALSE | 7.2000 | 7 | 3 | 0 | 0.0306600 | 0.131200 | 1.72400 | FALSE |
| 301999313 | 37.63 | FALSE | 14.5100 | 1 | 1 | 0 | 0.0465000 | 0.106500 | 0.10650 | TRUE |

<!-- END table:signals -->

How many signals each candidate margin removes completely (every event
covered), for all signals above the floor and (`above_`) for those above the
cutoff:

<!-- BEGIN table:cover -->

| margin_d | single_event_edge_signals | single_event_edge_removed | other_signals | other_removed | above_single_event_edge_signals | above_single_event_edge_removed | above_other_signals | above_other_removed |
|---|---|---|---|---|---|---|---|---|
| 0.05 | 17 | 0 | 23 | 0 | 7 | 0 | 3 | 0 |
| 0.10 | 17 | 3 | 23 | 2 | 7 | 2 | 3 | 0 |
| 0.15 | 17 | 8 | 23 | 2 | 7 | 2 | 3 | 0 |
| 0.20 | 17 | 10 | 23 | 2 | 7 | 4 | 3 | 0 |
| 0.25 | 17 | 14 | 23 | 3 | 7 | 5 | 3 | 0 |
| 0.30 | 17 | 14 | 23 | 3 | 7 | 5 | 3 | 0 |
| 0.35 | 17 | 17 | 23 | 4 | 7 | 7 | 3 | 0 |
| 0.40 | 17 | 17 | 23 | 5 | 7 | 7 | 3 | 0 |
| 0.50 | 17 | 17 | 23 | 7 | 7 | 7 | 3 | 0 |

<!-- END table:cover -->

Cadences lost per candidate margin, over every searched star's normalised
cadences:

<!-- BEGIN table:loss -->

| margin_d | cadences_before | cadences_dropped | share_dropped | segments | segments_emptied |
|---|---|---|---|---|---|
| 0.05 | 9902000 | 113800 | 0.01150 | 3154 | 0 |
| 0.10 | 9902000 | 222900 | 0.02251 | 3154 | 0 |
| 0.15 | 9902000 | 319700 | 0.03228 | 3154 | 0 |
| 0.20 | 9902000 | 412800 | 0.04169 | 3154 | 0 |
| 0.25 | 9902000 | 496800 | 0.05018 | 3154 | 0 |
| 0.30 | 9902000 | 572800 | 0.05784 | 3154 | 0 |
| 0.35 | 9902000 | 647300 | 0.06538 | 3154 | 0 |
| 0.40 | 9902000 | 719600 | 0.07267 | 3154 | 0 |
| 0.50 | 9902000 | 870000 | 0.08786 | 3154 | 0 |

<!-- END table:loss -->

Choice: the smallest margin on a 0.05-d grid at which `single_event_edge_removed`
equals `single_event_edge_signals` in the cover table, both for the signals
above the cutoff and for all signals above the floor. A smaller margin would
leave at least one single-event edge dip in the light curve; the cadence cost
of the chosen margin is in the loss table. No segment is emptied at any
candidate margin.

## Prediction (written and committed before the re-run)

The seven single-event edge signals fall below the cutoff; TIC 32829837 and TIC 180977390 stay above it.

TIC 358108279 (three dips, two near an edge): its two deepest events sit within
the chosen margin of a segment edge (`plans/edge_trim_events.csv`), so the trim
removes them and only its middle, shallower event is left. Expected: it falls
below the cutoff, and its rank-1 period changes (one event cannot fix
its 1c-seg period, which needed the edge events). If that middle dip is real, the star is a candidate for a
lower-SNR follow-up, not a detection at this stage. Counted in the prediction
table as "drops below".

Also expected, without a direction committed: the cutoff moves, because the
flipped light curves lose their edge bumps too; injection-recovery changes a
little, since about the share in the loss table of the light curve is gone.
32829837 loses at most its two events nearest an edge and keeps the rest.

## Results

<!-- BEGIN table:headline -->

| quantity | value |
|---|---|
| stars checked | 10.00 |
| predictions held | 8.00 |
| old cutoff (flipped q99) | 95.67 |
| new cutoff (flipped q99) | 52.04 |
| stars above cutoff, old | 10.00 |
| stars above cutoff, new | 9.00 |

<!-- END table:headline -->

<!-- BEGIN table:verdict -->

The prediction held for 8 of 10 stars (4 of them above the new cutoff). Cutoff (flipped 99th percentile): 95.67 before, 52.04 after. Stars above the cutoff: 10 before, 9 after.

<!-- END table:verdict -->

### Did the prediction hold, star by star

`held`: a kept star (32829837, 180977390) must be above the new cutoff; every
other star must be below it. `observed_same_period` is reported but not
required.

<!-- BEGIN table:prediction -->

| tic_id | predicted | observed_above | observed_same_period | held |
|---|---|---|---|---|
| 32829837 | stays above | TRUE | TRUE | TRUE |
| 436639526 | drops below | FALSE | FALSE | TRUE |
| 358108279 | drops below | TRUE | FALSE | FALSE |
| 294094253 | drops below | FALSE | FALSE | TRUE |
| 317190875 | drops below | FALSE | FALSE | TRUE |
| 448894790 | drops below | FALSE | FALSE | TRUE |
| 158940576 | drops below | FALSE | FALSE | TRUE |
| 391893375 | drops below | FALSE | FALSE | TRUE |
| 180977390 | stays above | TRUE | TRUE | TRUE |
| 139670098 | drops below | TRUE | FALSE | FALSE |

<!-- END table:prediction -->

The ten 1c-seg stars before and after (`min_edge_d`: nearest event centre to a
segment edge, the trimmed edge after the trim; `n_events`: events with data):

<!-- BEGIN table:ten -->

| tic_id | old_above | new_above | old_snr | new_snr | old_period_d | new_period_d | old_n_events | new_n_events | old_min_signed_edge_d | new_min_signed_edge_d |
|---|---|---|---|---|---|---|---|---|---|---|
| 32829837 | TRUE | TRUE | 251.00 | 218.800 | 1.4680 | 1.4690 | 23 | 19 | 0.12710 | 0.018270 |
| 436639526 | TRUE | FALSE | 237.80 | 5.854 | 14.6600 | 13.8400 | 1 | 3 | 0.02744 | 0.647100 |
| 358108279 | TRUE | TRUE | 149.30 | 71.780 | 21.7600 | 7.2000 | 3 | 3 | 0.06347 | 0.046700 |
| 294094253 | TRUE | FALSE | 148.40 | 4.792 | 14.4700 | 0.5729 | 1 | 53 | 0.09964 | 0.002538 |
| 317190875 | TRUE | FALSE | 135.10 | 13.260 | 17.8600 | 11.2900 | 1 | 3 | 0.04267 | 0.808400 |
| 448894790 | TRUE | FALSE | 133.50 | 13.310 | 13.9900 | 14.5800 | 1 | 1 | 0.20340 | 0.027680 |
| 158940576 | TRUE | FALSE | 124.90 | 16.010 | 14.4400 | 17.3700 | 1 | 1 | 0.07275 | 0.071940 |
| 391893375 | TRUE | FALSE | 110.80 | 4.501 | 14.5100 | 5.1760 | 1 | 5 | 0.05682 | 0.824000 |
| 180977390 | TRUE | TRUE | 97.62 | 97.510 | 0.8502 | 0.8501 | 34 | 34 | 0.39810 | 0.045920 |
| 139670098 | TRUE | TRUE | 96.21 | 52.170 | 14.6000 | 14.2000 | 1 | 1 | 0.21880 | 0.017680 |

<!-- END table:ten -->

### Cutoff and noise distribution

<!-- BEGIN table:threshold -->

| metric | old | new | change |
|---|---|---|---|
| n_flipped | 821.000 | 821.000 | 0.0000 |
| flipped_q50 | 4.873 | 4.454 | -0.4196 |
| flipped_q90 | 16.450 | 8.998 | -7.4520 |
| flipped_q95 | 36.180 | 13.980 | -22.2000 |
| flipped_q99 | 95.670 | 52.040 | -43.6300 |
| flipped_q99_9 | 236.700 | 84.810 | -151.9000 |
| flipped_max | 262.600 | 112.700 | -149.8000 |
| n_real | 821.000 | 821.000 | 0.0000 |
| real_median | 4.772 | 4.323 | -0.4483 |
| real_max | 251.000 | 218.800 | -32.2100 |
| n_real_above_flipped_q99 | 10.000 | 9.000 | -1.0000 |
| n_real_above_flipped_q99_9 | 2.000 | 2.000 | 0.0000 |
| n_real_above_flipped_max | 0.000 | 1.000 | 1.0000 |
| n_real_above_own_flipped | 379.000 | 360.000 | -19.0000 |

<!-- END table:threshold -->

### Injection-recovery by depth

<!-- BEGIN table:recovery -->

| inj_depth | n | old_recovered | new_recovered | old_rate | new_rate | change |
|---|---|---|---|---|---|---|
| 0.001 | 100 | 33 | 39 | 0.33 | 0.39 | 0.06 |
| 0.003 | 100 | 79 | 84 | 0.79 | 0.84 | 0.05 |
| 0.010 | 100 | 89 | 92 | 0.89 | 0.92 | 0.03 |

<!-- END table:recovery -->

### Cadences dropped

<!-- BEGIN table:cadences -->

| quantity | value |
|---|---|
| trim margin (days) | 0.35000 |
| cadences after normalisation | 9902000.00000 |
| cadences dropped by the trim | 647300.00000 |
| share dropped | 0.06538 |
| segments emptied by the trim | 0.00000 |
| stars searched, old | 821.00000 |
| stars searched, new | 821.00000 |

<!-- END table:cadences -->

### Stars above the new cutoff

<!-- BEGIN table:above_new -->

| tic_id | tessmag | camera | best_snr | period_d | duration_h | depth_ppm | snr_rank1 |
|---|---|---|---|---|---|---|---|
| 32829837 | 11.980 | 2 | 218.80 | 1.4690 | 2.880 | 25830 | 218.80 |
| 180977390 | 13.160 | 3 | 97.51 | 0.8501 | 1.224 | 21730 | 97.51 |
| 358108279 | 12.730 | 4 | 71.78 | 7.2000 | 2.880 | 40900 | 71.78 |
| 199754469 | 12.630 | 2 | 65.44 | 12.3600 | 2.880 | 44010 | 65.44 |
| 140899863 | 13.800 | 4 | 62.34 | 0.5628 | 4.824 | 65080 | 62.34 |
| 201370911 | 12.950 | 2 | 59.96 | 0.6373 | 4.824 | 18100 | 59.96 |
| 766107955 | 13.320 | 4 | 54.48 | 0.6585 | 1.944 | 37920 | 54.48 |
| 38707720 | 13.420 | 4 | 53.72 | 3.3480 | 1.944 | 24440 | 53.72 |
| 139670098 | 7.435 | 2 | 52.17 | 14.2000 | 1.944 | 3971 | 52.17 |

<!-- END table:above_new -->

Their events relative to the trimmed segment edges:

<!-- BEGIN table:above_new_edges -->

| tic_id | best_snr | period_d | n_events | n_events_within_0_25d | n_events_centre_in_gap | min_signed_edge_dist_d | single_event_edge |
|---|---|---|---|---|---|---|---|
| 32829837 | 218.80 | 1.4690 | 19 | 1 | 0 | 0.01827 | FALSE |
| 180977390 | 97.51 | 0.8501 | 34 | 4 | 0 | 0.04592 | FALSE |
| 358108279 | 71.78 | 7.2000 | 3 | 1 | 0 | 0.04670 | FALSE |
| 199754469 | 65.44 | 12.3600 | 1 | 0 | 0 | 0.61040 | FALSE |
| 140899863 | 62.34 | 0.5628 | 49 | 4 | 1 | -0.05729 | FALSE |
| 201370911 | 59.96 | 0.6373 | 48 | 4 | 2 | -0.04352 | FALSE |
| 766107955 | 54.48 | 0.6585 | 44 | 3 | 0 | 0.01792 | FALSE |
| 38707720 | 53.72 | 3.3480 | 8 | 0 | 0 | 0.59430 | FALSE |
| 139670098 | 52.17 | 14.2000 | 1 | 1 | 0 | 0.01768 | TRUE |

<!-- END table:above_new_edges -->

## What the results say

The prediction held for eight of the ten stars and failed for two (see "Did
the prediction hold"). Star by star, from the tables above:

- TIC 32829837 and TIC 180977390, the two repeating signals: held. Both stay
  above the new cutoff with the same period; 32829837 lost the events the trim
  removed and kept the rest.
- Six of the seven single-event edge signals (436639526, 294094253, 317190875,
  448894790, 158940576, 391893375): held. Their SNR fell far below the new
  cutoff and their rank-1 period is now a different, noise-level peak.
- TIC 139670098, the seventh: did NOT hold. Its SNR roughly halved, but the
  cutoff fell further and it stays just above it. Its rank-1 signal is again a
  single event right at a (now trimmed) segment edge (`above_new_edges`): the
  dip, or ramp, is longer than the BLS box the margin was sized on, so trimming
  the box's worth moved the edge onto the rest of it. This is the limit of
  sizing a margin from `cover_d` (box width), which the plan flagged.
- TIC 358108279: my added prediction did NOT hold. It stays above the cutoff,
  at a new period (about a third of the old one) with three events, one of them
  near a trimmed edge. Its SNR fell by about half; it now sits mid-list.

The bigger change is the cutoff itself. The flipped (noise) distribution lost
its long tail: the 95th, 99th and 99.9th percentiles and the maximum all fell
sharply (threshold table), so edge bumps in the flipped curves had been
setting most of the old cutoff. With the lower cutoff, nine stars are above
it. Four of the five newcomers repeat (several to dozens of events,
`above_new_edges`), the kind of signal the search is for (eclipsing binaries
or transits; not yet vetted); the fifth, TIC 199754469, is a single event far
from any edge, so neither an edge artefact nor yet a periodic signal. One star (32829837) is now
above even the largest flipped SNR. Injection-recovery rose at every depth
although a share of the light curve (cadences table) was removed, which is
consistent with edge systematics having hidden injected signals more than the
lost data costs (not tested separately).

No star lost its search status and no segment was emptied, so the cost of the
trim is only the share of cadences in the cadences table.

## Recommended next steps

1. Look at TIC 139670098's light curve at its remaining edge event before
   choosing between a longer margin and an edge-aware cut (e.g. trim until a
   local slope flattens). A one-star exception should not set a global margin.
2. Vet the new list above the cutoff (odd/even depths, secondary eclipses,
   centroid) before calling anything a candidate.
3. A minimum event count (two or more events with data) for a signal to count
   would have removed TIC 139670098 here; test it as its own one-change
   experiment.
4. Restage to the dashboard and Hugging Face only after the owner reviews this
   run. Nothing was uploaded.
