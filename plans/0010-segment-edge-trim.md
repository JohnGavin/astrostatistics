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

Per signal, from its events that have data. `min_dist_to_edge_d` is the
nearest event centre's distance to its segment's edge (negative: the centre is
in a gap). `cover_d` = that distance + half the BLS duration, the smallest
margin that removes every in-transit cadence of the event (the BLS box; a
ramp wider than the box would need more). `max_cover_d` is the margin that
removes ALL of a signal's events. `single_event_edge`: one event with data,
within 0.25 d of an edge. Per-event rows: `plans/edge_trim_events.csv`.

<!-- BEGIN table:signals -->

| tic_id | best_snr | above_cutoff | period_d | n_events | n_events_within_0_25d | min_dist_to_edge_d | min_cover_d | max_cover_d | single_event_edge |
|---|---|---|---|---|---|---|---|---|---|
| 32829837 | 251.00 | TRUE | 1.4680 | 23 | 2 | 0.1271000 | 0.187100 | 4.21200 | FALSE |
| 436639526 | 237.80 | TRUE | 14.6600 | 1 | 1 | 0.0274400 | 0.087440 | 0.08744 | TRUE |
| 358108279 | 149.30 | TRUE | 21.7600 | 3 | 2 | 0.0634700 | 0.123500 | 4.24800 | FALSE |
| 294094253 | 148.40 | TRUE | 14.4700 | 1 | 1 | 0.0996400 | 0.200100 | 0.20010 | TRUE |
| 317190875 | 135.10 | TRUE | 17.8600 | 1 | 1 | 0.0426700 | 0.083170 | 0.08317 | TRUE |
| 448894790 | 133.50 | TRUE | 13.9900 | 1 | 1 | 0.2034000 | 0.303900 | 0.30390 | TRUE |
| 158940576 | 124.90 | TRUE | 14.4400 | 1 | 1 | 0.0727500 | 0.173300 | 0.17330 | TRUE |
| 391893375 | 110.80 | TRUE | 14.5100 | 1 | 1 | 0.0568200 | 0.157300 | 0.15730 | TRUE |
| 180977390 | 97.62 | TRUE | 0.8502 | 34 | 0 | 0.3981000 | 0.423600 | 4.03200 | FALSE |
| 139670098 | 96.21 | TRUE | 14.6000 | 1 | 1 | 0.2188000 | 0.319300 | 0.31930 | TRUE |
| 161574090 | 71.39 | FALSE | 14.3500 | 3 | 3 | 0.0865500 | 0.187100 | 0.20660 | FALSE |
| 199754469 | 65.45 | FALSE | 12.4200 | 1 | 0 | 0.9649000 | 1.025000 | 1.02500 | FALSE |
| 140899863 | 62.77 | FALSE | 0.5628 | 55 | 5 | 0.0010120 | 0.101500 | 3.87400 | FALSE |
| 255642378 | 59.24 | FALSE | 14.2800 | 3 | 3 | 0.0499500 | 0.150500 | 0.31100 | FALSE |
| 201370911 | 58.97 | FALSE | 0.6375 | 52 | 4 | -0.0297700 | 0.070730 | 4.41800 | FALSE |
| 38707720 | 58.72 | FALSE | 3.3490 | 10 | 1 | 0.1441000 | 0.184600 | 3.64300 | FALSE |
| 766107955 | 56.46 | FALSE | 0.6585 | 49 | 3 | 0.0391600 | 0.079660 | 4.11100 | FALSE |
| 29780703 | 55.68 | FALSE | 14.3300 | 2 | 1 | 0.0164900 | 0.117000 | 0.43750 | FALSE |
| 149933986 | 55.39 | FALSE | 14.5200 | 1 | 1 | 0.0502400 | 0.110200 | 0.11020 | TRUE |
| 307715543 | 51.47 | FALSE | 14.4100 | 2 | 2 | -0.0151100 | 0.025390 | 0.07222 | FALSE |
| 24521521 | 50.38 | FALSE | 22.2800 | 1 | 0 | 0.4160000 | 0.456500 | 0.45650 | FALSE |
| 317480955 | 48.79 | FALSE | 0.5351 | 58 | 3 | 0.0975400 | 0.138000 | 4.55200 | FALSE |
| 149345625 | 48.29 | FALSE | 16.7500 | 1 | 1 | 0.0606300 | 0.120600 | 0.12060 | TRUE |
| 283865477 | 47.89 | FALSE | 14.0400 | 1 | 1 | 0.0479600 | 0.108000 | 0.10800 | TRUE |
| 382266319 | 47.60 | FALSE | 0.5165 | 59 | 4 | 0.1413000 | 0.166800 | 4.22700 | FALSE |
| 192853284 | 47.51 | FALSE | 0.9277 | 35 | 2 | 0.0318700 | 0.091870 | 4.18300 | FALSE |
| 713222452 | 46.87 | FALSE | 2.5260 | 12 | 0 | 0.3020000 | 0.342500 | 3.96300 | FALSE |
| 37255726 | 46.53 | FALSE | 17.0600 | 1 | 1 | 0.1083000 | 0.208800 | 0.20880 | TRUE |
| 279615454 | 45.80 | FALSE | 14.2400 | 1 | 1 | 0.0414100 | 0.066910 | 0.06691 | TRUE |
| 279574765 | 44.80 | FALSE | 14.3400 | 2 | 2 | -0.0126900 | 0.027810 | 0.05844 | FALSE |
| 37500995 | 44.57 | FALSE | 14.6900 | 1 | 1 | 0.1013000 | 0.201800 | 0.20180 | TRUE |
| 121504484 | 39.93 | FALSE | 16.1700 | 1 | 1 | 0.2445000 | 0.345000 | 0.34500 | TRUE |
| 140860099 | 39.74 | FALSE | 14.7900 | 1 | 0 | 0.2684000 | 0.368900 | 0.36890 | FALSE |
| 271642504 | 39.62 | FALSE | 0.8525 | 34 | 0 | 0.2829000 | 0.383400 | 3.96900 | FALSE |
| 248614881 | 39.33 | FALSE | 0.7088 | 42 | 2 | -0.0505600 | 0.009441 | 4.00000 | FALSE |
| 9341324 | 38.60 | FALSE | 15.0100 | 1 | 1 | 0.1001000 | 0.200600 | 0.20060 | TRUE |
| 408157540 | 38.37 | FALSE | 0.5499 | 61 | 6 | 0.0006928 | 0.041190 | 4.44100 | FALSE |
| 156284738 | 38.36 | FALSE | 14.6000 | 1 | 1 | 0.0589000 | 0.118900 | 0.11890 | TRUE |
| 124773254 | 38.31 | FALSE | 7.2000 | 7 | 3 | 0.0306600 | 0.131200 | 1.72400 | FALSE |
| 301999313 | 37.63 | FALSE | 14.5100 | 1 | 1 | 0.0465000 | 0.106500 | 0.10650 | TRUE |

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

Not yet run.

<!-- END table:headline -->

<!-- BEGIN table:verdict -->

Not yet run.

<!-- END table:verdict -->

### Did the prediction hold, star by star

`held`: a kept star (32829837, 180977390) must be above the new cutoff; every
other star must be below it. `observed_same_period` is reported but not
required.

<!-- BEGIN table:prediction -->

Not yet run.

<!-- END table:prediction -->

The ten 1c-seg stars before and after (`min_edge_d`: nearest event centre to a
segment edge, the trimmed edge after the trim; `n_events`: events with data):

<!-- BEGIN table:ten -->

Not yet run.

<!-- END table:ten -->

### Cutoff and noise distribution

<!-- BEGIN table:threshold -->

Not yet run.

<!-- END table:threshold -->

### Injection-recovery by depth

<!-- BEGIN table:recovery -->

Not yet run.

<!-- END table:recovery -->

### Cadences dropped

<!-- BEGIN table:cadences -->

Not yet run.

<!-- END table:cadences -->

### Stars above the new cutoff

<!-- BEGIN table:above_new -->

Not yet run.

<!-- END table:above_new -->

Their events relative to the trimmed segment edges:

<!-- BEGIN table:above_new_edges -->

Not yet run.

<!-- END table:above_new_edges -->

## What the results say

Written after the run.
