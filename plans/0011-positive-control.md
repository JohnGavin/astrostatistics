# 0011: positive control, the article's candidate star

Status: rule and prediction written and committed before the run (stage
`1c-control`, run `n1000`). Tables between `BEGIN`/`END` markers are filled
by `scripts/render_plan_0011.R` from the claims file, `config.R` and the
CSVs that `scripts/record_control.R` writes after the run; none is typed.

## Question

Does our unchanged pipeline recover the signal that the article in ISSUES.md
#1 reports for its candidate star in Sector 98? A positive control is a
case where the answer is believed known: if the pipeline misses a published
signal on a bright star, its sensitivity is worse than we think. It does
not confirm a planet, and it is not a replication of that study (#1).

## What the article claims

Typed by hand from the article; their single home is
`controls/article_claims.csv` (ISSUES.md #9). This table is read from it.

<!-- BEGIN table:claims -->

| tic_id | sector | claimed_period_days | claimed_radius_earth | other_years | n_tests | prediction_start | prediction_end | source_url | date_read |
|---|---|---|---|---|---|---|---|---|---|
| 4206066 | 98 | 3.18 | 1.4 | 2018;2020 | 74 | 2026-10-31 | 2026-11-26 | https://gizmodo.com/did-claude-help-an-amateur-astronomer-discover-a-new-planet-2000824393 | 2026-10-21 |

<!-- END table:claims -->

## Method (one change: a second, separate list of stars)

- The control star goes through the same functions with the same settings
  as the random sample: `fetch_reduce_star()` with `cfg_fetch`, then
  `search_one()` with `cfg_search` (quality mask, per-segment
  normalisation, segment-edge trim, 10-minute bins, BLS (box least squares,
  a search for repeating box-shaped dips) with the same period and duration
  grid, top peaks with harmonic masking, and the flipped search on the
  inverted light curve).
- Separate targets and tables (`controls`, `control_signals`,
  `control_events`, `control_cadences`). The star is not added to the
  random sample, the noise cutoff (threshold), the injection-recovery
  calibration or the sample tables. `test-control.R` checks the target
  graph: no sample, calibration or threshold target has a control target
  upstream. After the run, the sample outputs are compared with the archived
  stage `1c-trim` outputs (isolation table below).
- Stellar radius: from the TIC (TESS Input Catalog) through the public MAST
  catalogue API, by code in the pipeline (`fetch_tic_stellar()`), so it is
  reproducible. If the request fails or the row has no radius, the radius
  comparison is INDETERMINATE and says why.

## Rule (stated before the run)

<!-- BEGIN table:rule -->

| setting | value | meaning |
|---|---|---|
| inj_tolerance | 0.01 | a period matches when its relative error is below this (strict) |
| control_alias_factors | 1.0, 0.5, 2.0 | multiples of the claimed period tried: the claim, its half and its double |
| bls_top_n | 3 | top signals per star that may match |
| control_cutoff_metric | flipped_q99 | noise cutoff the control's SNR is compared with |
| cutoff value (sample threshold table) | 52.04 | its value in the stage 1c-trim sample, not changed by the control |
| control_radius_nsigma | 2 | implied and claimed radius agree within this many errors |

<!-- END table:rule -->

- **RECOVERED**: a top signal of the control star (the `bls_top_n` peaks)
  has a period within `inj_tolerance` (relative, strict `<`, the same rule
  injection-recovery uses) of the claimed period times one of the alias
  factors: the claim itself, half of it, or double it. The lowest-rank
  matching signal is reported; at that rank the factor with the smallest
  error.
- **NOT RECOVERED**: the star was searched and no top signal matches.
- **INDETERMINATE**: the claim is missing or names another sector, the file
  did not download or parse, the star had too few usable points to search,
  or the search returned no signal. The reason is recorded.
- Also reported for the reported signal (the matched one, else rank 1):
  its SNR (signal-to-noise ratio) against the cutoff (the sample's noise
  cutoff metric named in the rule table, read from the stage `1c-trim`
  threshold table), its depth, the number of predicted transits and how
  many have data, and edge proximity: each event's distance in days to the
  first or last cadence of the light-curve segment it falls in, the smallest
  of these, and the number of events closer to an edge than the signal's
  own duration.
- **Radius**: implied planet radius = stellar radius times the square root
  of the box depth (no dilution or limb-darkening correction), with an
  error from the depth error and the TIC radius error. CONSISTENT when the
  claimed radius is within `control_radius_nsigma` errors of it,
  INCONSISTENT otherwise, INDETERMINATE when the signal is not recovered or
  there is no stellar radius.

## Prediction (committed before the run)

- Verdict RECOVERED, at the claimed period itself (factor 1, not an alias),
  as the rank-1 signal: the star is bright and the claimed dips repeat many
  times in one sector.
- Its SNR stays **below** the noise cutoff: the claimed planet is small, so
  the dip is shallow, and the cutoff is set by the strongest noise peaks of
  the whole searched sample. So the pipeline would find it when pointed at the star, but
  would not have flagged it in a blind run at the current cutoff.
- Most predicted transits have data; at most a few sit closer to a segment
  edge than one transit duration.
- Radius CONSISTENT with the claim, given a TIC stellar radius. (The TIC
  reply for this star was seen once while the API request was being
  written, before this plan; the period and SNR outcome was not.)

## Results

<!-- BEGIN table:verdict -->

TIC 4206066: **RECOVERED** (top signal 2 is at the claimed period). Reported signal (rank 2): period 3.1818 d against the claimed 3.18 d. SNR 8.0, below the cutoff 52.0 (flipped_q99). Depth 382 ppm; 10 of 16 predicted transits have data, 1 closer to a segment edge than the transit duration (smallest distance 0.04 d). Radius: implied 1.38 +/- 0.16 Earth radii against the claimed 1.4: CONSISTENT (claim is 0.11 errors from the implied radius (limit 2)).

<!-- END table:verdict -->

### Did the prediction hold

<!-- BEGIN table:prediction -->

| item | predicted | observed | held |
|---|---|---|---|
| verdict | RECOVERED | RECOVERED | TRUE |
| period factor | 1 (the claim, not an alias) | 1 | TRUE |
| rank of the matching signal | 1 | 2 | FALSE |
| SNR against the cutoff | below | below | TRUE |
| predicted transits with data | most (more than half) | 10 of 16 | TRUE |
| events nearer an edge than one duration | at most a few (no bound stated) | 1 |  |
| radius | CONSISTENT | CONSISTENT | TRUE |

<!-- END table:prediction -->

### The control star

<!-- BEGIN table:result -->

| tic_id | quantity | value |
|---|---|---|
| 4206066 | fetch_status | ok |
| 4206066 | search_status | ok |
| 4206066 | in_random_sample | FALSE |
| 4206066 | verdict | RECOVERED |
| 4206066 | verdict_reason | top signal 2 is at the claimed period |
| 4206066 | claimed_period_days | 3.18 |
| 4206066 | period | 3.18183 |
| 4206066 | match_factor | 1 |
| 4206066 | period_rel_error | 0.000575981 |
| 4206066 | reported_rank | 2 |
| 4206066 | snr | 7.99313 |
| 4206066 | cutoff_metric | flipped_q99 |
| 4206066 | cutoff_snr | 52.0384 |
| 4206066 | above_cutoff | FALSE |
| 4206066 | best_snr | 8.66029 |
| 4206066 | flipped_best_snr | 4.89338 |
| 4206066 | noise_ppm | 369.748 |
| 4206066 | depth_ppm | 382.246 |
| 4206066 | depth_err_ppm | 47.8218 |
| 4206066 | duration_hours | 1.944 |
| 4206066 | odd_even_sigma | -0.663945 |
| 4206066 | n_events_predicted | 16 |
| 4206066 | n_events_with_data | 10 |
| 4206066 | min_edge_distance_days | 0.0428149 |
| 4206066 | n_events_near_edge | 1 |
| 4206066 | tic_status | ok |
| 4206066 | tic_rad | 0.648133 |
| 4206066 | tic_e_rad | 0.0645854 |
| 4206066 | tic_teff | 4010 |
| 4206066 | header_radius | 0.648133 |
| 4206066 | claimed_radius_earth | 1.4 |
| 4206066 | implied_radius_earth | 1.38219 |
| 4206066 | implied_radius_err | 0.162621 |
| 4206066 | radius_verdict | CONSISTENT |
| 4206066 | radius_reason | claim is 0.11 errors from the implied radius (limit 2) |

<!-- END table:result -->

### Its top signals

<!-- BEGIN table:signals -->

| tic_id | rank | period | t0 | duration | depth | depth_err | snr | power | depth_odd | depth_even | odd_even_sigma |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 4206066 | 1 | 11.13 | 4001 | 0.051 | 0.0009304 | 0.0001074 | 8.66 | 8.66 | 0.001096 | 0.0008027 | 1.356 |
| 4206066 | 2 | 3.182 | 3996 | 0.081 | 0.0003822 | 0.00004782 | 7.993 | 7.993 | 0.0003473 | 0.000411 | -0.6639 |
| 4206066 | 3 | 9.968 | 4002 | 0.051 | 0.0008412 | 0.0001197 | 7.03 | 7.03 | 0.001095 | 0.0005427 | 2.301 |

<!-- END table:signals -->

### Its single transits (reported signal)

<!-- BEGIN table:events -->

| tic_id | rank | time | depth | n_in | snr | edge_distance_days | near_edge |
|---|---|---|---|---|---|---|---|
| 4206066 | 2 | 3996 | 0.0004999 | 11 | 4.524 | 0.04281 | TRUE |
| 4206066 | 2 | 3999 | 0.0003664 | 11 | 3.315 | 3.225 | FALSE |
| 4206066 | 2 | 4002 | 0.0003182 | 11 | 2.88 | 0.86 | FALSE |
| 4206066 | 2 | 4005 |  | 0 |  |  | FALSE |
| 4206066 | 2 | 4008 |  | 0 |  |  | FALSE |
| 4206066 | 2 | 4011 | 0.0003251 | 12 | 3.073 | 1.72 | FALSE |
| 4206066 | 2 | 4015 | 0.0004886 | 11 | 4.421 | 2.221 | FALSE |
| 4206066 | 2 | 4018 |  | 0 |  |  | FALSE |
| 4206066 | 2 | 4021 |  | 0 |  |  | FALSE |
| 4206066 | 2 | 4024 | -0.0002824 | 5 | -1.723 | 0.3455 | FALSE |
| 4206066 | 2 | 4027 | 0.0003503 | 12 | 3.311 | 3.527 | FALSE |
| 4206066 | 2 | 4031 | 0.00035 | 11 | 3.167 | 0.9366 | FALSE |
| 4206066 | 2 | 4034 |  | 0 |  |  | FALSE |
| 4206066 | 2 | 4037 |  | 0 |  |  | FALSE |
| 4206066 | 2 | 4040 | 0.0004333 | 12 | 4.096 | 1.602 | FALSE |
| 4206066 | 2 | 4043 | 0.0004645 | 12 | 4.391 | 2.211 | FALSE |

<!-- END table:events -->

### Isolation: the sample outputs against stage 1c-trim

<!-- BEGIN table:isolation -->

| table | rows_now | rows_ref | same_sha256 | same_data | state | reference |
|---|---|---|---|---|---|---|
| signals | 2463 | 2463 | TRUE | TRUE | SAME | 1c-trim_n1000 |
| stars | 1000 | 1000 | TRUE | TRUE | SAME | 1c-trim_n1000 |
| events | 58080 | 58080 | TRUE | TRUE | SAME | 1c-trim_n1000 |
| threshold | 14 | 14 | TRUE | TRUE | SAME | 1c-trim_n1000 |
| calibration | 1123 | 1123 | TRUE | TRUE | SAME | 1c-trim_n1000 |
| manifest | 1000 | 1000 | TRUE | TRUE | SAME | 1c-trim_n1000 |

<!-- END table:isolation -->

### Time and size

<!-- BEGIN table:runlog -->

| run | step | n_stars | seconds_sum | bytes_in | bytes_out |
|---|---|---|---|---|---|
| n1000 | download | 1000 | 876.7 | 1460160000 |  |
| n1000 | reduce | 1000 | 866.8 | 1460160000 |  |
| n1000 | bin | 821 | 18.95 |  |  |
| n1000 | bls_real | 821 | 3142 |  |  |
| n1000 | bls_flipped | 821 | 3083 |  |  |
| n1000 | injection | 300 | 1201 |  |  |
| n1000 | write_parquet | 9 | 4.414 |  | 420823884 |
| n1000 | parquet:cadences.parquet | 1 | 1.315 |  | 128312898 |
| n1000 | parquet:stars.parquet | 1 | 0.01 |  | 64981 |
| n1000 | parquet:signals.parquet | 1 | 0.02 |  | 182440 |
| n1000 | parquet:events.parquet | 1 | 0.02 |  | 1063331 |
| n1000 | parquet:manifest.parquet | 1 | 0.04 |  | 43489 |
| n1000 | parquet:calibration.parquet | 1 | 0.004 |  | 32633 |
| n1000 | parquet:quality_bits.parquet | 1 | 0.027 |  | 102352 |
| n1000 | parquet:quality_cadences.parquet | 1 | 2.975 |  | 291020977 |
| n1000 | parquet:threshold.parquet | 1 | 0.003 |  | 783 |
| n1000 | targets_seconds_sum | 1000 | 9304 |  |  |
| n1000 | total_wall | 1000 | 9.3 |  |  |
| tooling-10 | download | 1000 | 876.7 | 1460160000 |  |
| tooling-10 | reduce | 1000 | 866.8 | 1460160000 |  |
| tooling-10 | bin | 821 | 18.95 |  |  |
| tooling-10 | bls_real | 821 | 3142 |  |  |
| tooling-10 | bls_flipped | 821 | 3083 |  |  |
| tooling-10 | injection | 300 | 1201 |  |  |
| tooling-10 | write_parquet | 9 | 4.414 |  | 420823884 |
| tooling-10 | parquet:cadences.parquet | 1 | 1.315 |  | 128312898 |
| tooling-10 | parquet:stars.parquet | 1 | 0.01 |  | 64981 |
| tooling-10 | parquet:signals.parquet | 1 | 0.02 |  | 182440 |
| tooling-10 | parquet:events.parquet | 1 | 0.02 |  | 1063331 |
| tooling-10 | parquet:manifest.parquet | 1 | 0.04 |  | 43489 |
| tooling-10 | parquet:calibration.parquet | 1 | 0.004 |  | 32633 |
| tooling-10 | parquet:quality_bits.parquet | 1 | 0.027 |  | 102352 |
| tooling-10 | parquet:quality_cadences.parquet | 1 | 2.975 |  | 291020977 |
| tooling-10 | parquet:threshold.parquet | 1 | 0.003 |  | 783 |
| tooling-10 | targets_seconds_sum | 1000 | 9304 |  |  |
| tooling-10 | total_wall | 1000 | 4 |  |  |
| 20261105T145537Z-89964718b16e | pm:total_wall | 12 | 7.418 |  |  |
| 20261105T145537Z-89964718b16e | pm:targets_built | 12 | 1.782 |  |  |
| 20261105T145537Z-89964718b16e | pm:store_bytes |  |  |  | 1005394360 |
| 20261105T145537Z-89964718b16e | pm:free_min_bytes |  |  |  | 144703787008 |
| 20261105T151415Z-2ac1c3875ffc | pm:total_wall | 12 | 8.064 |  |  |
| 20261105T151415Z-2ac1c3875ffc | pm:targets_built | 12 | 1.677 |  |  |
| 20261105T151415Z-2ac1c3875ffc | pm:store_bytes |  |  |  | 1005394360 |
| 20261105T151415Z-2ac1c3875ffc | pm:free_min_bytes |  |  |  | 154778562560 |

<!-- END table:runlog -->

## What the results say (written after the run)

- The pipeline, unchanged, finds the claimed period: a top signal matches
  the claim itself, not an alias, with a relative error far inside the
  tolerance (result table). Its implied radius, from the box depth and the
  TIC stellar radius, agrees with the claimed size.
- It is **not** the strongest peak for this star. The rank-1 peak is a
  longer period with a shorter box and a similar SNR (signals table);
  its odd and even depths differ more than those of the claimed signal.
  The prediction missed on this item only.
- Its SNR is far below the noise cutoff. So in a blind run of the whole
  sector at the current settings this star would not be flagged: the
  cutoff is set by the strongest noise peaks of the sample, and a small
  planet on one star sits well inside them. This is the main lesson for
  the pipeline: the cutoff (one number for every star, from each star's
  strongest peak only) is tuned to keep false alarms down, and it costs
  shallow real signals. The injection-recovery table (Calibration page)
  says the same thing for planted dips of similar depth.
- The claimed signal's SNR is above the star's own flipped-light-curve
  peak (result table: `snr` against `flipped_best_snr`), a per-star check
  that a sector-wide cutoff throws away.
- Several predicted transits fall in gaps; one event with data sits closer
  to a segment edge than one transit duration (events table). The match
  does not rest on edge events.

Next steps (not done here): a per-star noise comparison, or a cutoff on
lower-ranked peaks, would let shallow repeating signals through; test any
such change against this control and against injection-recovery together.

## What this check does not cover

- Other sectors: the article says the same dips appear in earlier years
  (claims table). Sector 98 is the control; the earlier sectors are searched
  in the amendment at the end of this plan (QLP product only).
- The article's own tests, mostly attempts to disprove the signal.
- Astrophysical vetting: an eclipsing binary, or light from a neighbouring
  star, can make the same dip. Matching a period says nothing about that.
- The posted prediction, which new TESS observations test in the window in
  the claims table.

## Amendment (2026-11-02): the claim "other years" (ISSUES.md #9)

Written and committed BEFORE any earlier sector was fetched or searched, so
that the commit order shows the prediction came first.

The article says the same dips appear in the star's 2018 and 2020 TESS data.
The claims file keeps those years as text (`other_years`); the check below
turns each year into the sectors that observed the star in it, found by a MAST
query in committed code (observation start dates from MAST, not typed), and
runs the pipeline's own functions on the product it already reads, the QLP
light curve: `fetch_reduce_star()` with the fetch settings (only the sector
changed), then `search_one()` with the search settings, then
`control_verdict()` with the claimed period, the tolerance and the alias
factors of the Sector 98 control. No setting is tuned for the older sectors.
If a sector has no QLP light curve, the claim for its year is INDETERMINATE
with that reason (SPOC would need a reader and is not added unless QLP is
missing for every sector of a year).

### Rule (fixed before the run)

- A sector is **RECOVERED** by the same rule as the Sector 98 control: a
  top-3 signal within `inj_tolerance` of the claimed period times 1, 0.5 or 2.
- The claim `other_years` **AGREES** when every claimed year has at least one
  searched sector and at least one of them is RECOVERED.
- It **DISAGREES** when a claimed year has a searched sector and none of that
  year's searched sectors is RECOVERED. This is a statement about our
  pipeline on the QLP product, not proof that the article is wrong: the older
  QLP light curves have a longer cadence, which lowers the signal-to-noise
  ratio of a shallow dip.
- It is **INDETERMINATE** (with the reason) when the MAST query or a fetch
  fails, or a claimed year has no sector with a QLP light curve; and
  **NOT CHECKED** if the claim text has no years.
- Also reported per sector: period, SNR against the Sector 98 noise cutoff
  (flipped_q99; a different cadence, so only indicative, not part of the
  rule), depth, and the number of predicted events with data.

### Prediction

- Sector 32 (2020, QLP at 10 minutes): RECOVERED at the claimed period itself
  (factor 1), within the top 3 and probably not rank 1, as in Sector 98. Its
  SNR is below the noise cutoff, as for Sector 98 (the dip is shallow).
- Sector 6 (2018, QLP at 30 minutes): I expect the weaker result of the two.
  With a longer cadence the transit has about four points, and the noise per
  point is not known to me. My expectation is RECOVERED with a lower SNR than
  Sector 32; the outcome that would make this part of the claim DISAGREES is a
  top-3 list with no period near the claimed one, which I judge about as
  likely as not (no better than 50/50 either way).
- Overall: `other_years` AGREES if Sector 6 is recovered, DISAGREES if not.
  I expect Sector 32 to hold either way. Depth in both within a factor of two
  of the Sector 98 depth.

### What happened on the first runs (written after them, before the variant)

- The first fetch of sectors 6 and 32 failed to parse: the older QLP files
  name the detrended flux `KSPSAP_FLUX` (error `KSPSAP_FLUX_ERR`), the
  Sector 98 files `DET_FLUX`. `read_qlp_fits()` was not edited (every fetch
  target depends on it); `read_qlp_fits_any()` in `R/other_years.R` is the
  same reader with the flux pair picked from the file, tested against the
  original on a file of the old layout. Assumption, not checked against QLP's
  documentation from here: the two are the same product's detrended flux (both
  are normalised to a median of 1 and are far less noisy than `SAP_FLUX`).
- Sector 32 (2020) was then searched by the unchanged rule: result in the
  table below. Sector 6 (2018) was NOT searched: `seg_min_points = 720` counts
  cadences ("1 day at 200 s" in `config.R`), which is 15 days at 30 minutes, so
  every orbit segment of Sector 6 is dropped and the search stops with
  `too_few_points`. By the rule above the claim for 2018 is therefore
  INDETERMINATE, and the claim as a whole INDETERMINATE with that reason.
  This is the result of the rule, and it stays the entry of `claims_check`
  named "other years".

### Variant, post hoc: the segment minimum in days, not cadences

Added after seeing the above, so it is NOT part of the rule and cannot turn
the entry above into AGREES or DISAGREES. It is a second row in `claims_check`,
named as a variant. The only change: `seg_min_points` is scaled by the ratio
of the Sector 98 cadence to the sector's own cadence (both read from the MAST
reply, not typed), so that it still means one day: 720 becomes 80 for 1800 s
and 240 for 600 s. Nothing else changes. The rule for RECOVERED, AGREES,
DISAGREES and INDETERMINATE is the one above.

Prediction for the variant (written before it is run). Before writing it I had
looked at the scatter of the two older light curves (median absolute deviation
of the flux: about 220 ppm per 30-minute point in Sector 6): the transit
(about 1.9 h, about 380 ppm deep in Sector 98) then has about four points of
about 220 ppm each, so each transit has SNR near 3.4 and 7 or 8 transits with
data give about 9; Sector 32 gave 6.6 with 7 events.

- Sector 6 with the scaled minimum: RECOVERED at the claimed period itself
  (factor 1), in the top 3, SNR between 4 and 12, below the Sector 98 noise
  cutoff. I give it about 65% (a 30-minute cadence smears a 1.9 h transit,
  and the BLS duration grid starts at 0.03 d).
- Sector 32 with the scaled minimum: the same as without (RECOVERED, factor 1).
- If both hold, the variant row is AGREES; if Sector 6 is not recovered, the
  variant row is DISAGREES, with the caveat given in the rule.

<!-- BEGIN table:other_years -->

| variant | year | sector | exptime_s | fetch_status | search_status | verdict | reported_rank | period | snr | cutoff_snr | depth_ppm | n_events_with_data | n_events_predicted | verdict_reason |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| rule (settings unchanged) | 2018 | 6 | 1800 | ok | too_few_points | INDETERMINATE |  |  |  | 52.04 |  | 0 | 0 | the star was not searched (search status too_few_points) |
| rule (settings unchanged) | 2020 | 32 | 600 | ok | ok | RECOVERED | 1 | 3.183 | 6.567 | 52.04 | 369.3 | 7 | 8 | top signal 1 is at the claimed period |
| post hoc variant (segment minimum scaled to cadence) | 2018 | 6 | 1800 | ok | ok | NOT RECOVERED | 1 | 11.12 | 10.53 | 52.04 | 1100 | 2 | 2 | no top signal (of 3) is within the tolerance of the claimed period or its aliases |
| post hoc variant (segment minimum scaled to cadence) | 2020 | 32 | 600 | ok | ok | RECOVERED | 1 | 3.183 | 6.567 | 52.04 | 369.3 | 7 | 8 | top signal 1 is at the claimed period |

<!-- END table:other_years -->

### Result (written after the runs)

- MAST lists the control star in three sectors with a QLP light curve
  (`plans/other_years_sectors.csv`): Sector 6 (2018, 1800 s), Sector 32 (2020,
  600 s) and Sector 98 (200 s). Sector 32 also has a SPOC 2-minute light
  curve; QLP was kept, as the pipeline reads it.
- **Rule** (settings unchanged): 2020 (Sector 32) RECOVERED at the claimed
  period, as the rank-1 signal, period within 0.11% of the claim, depth about
  the same as in Sector 98. 2018 (Sector 6) not searched (`too_few_points`).
  The claim `other years` is therefore INDETERMINATE, with that reason, in
  `claims_check`.
- **Post hoc variant** (segment minimum in days): Sector 32 unchanged;
  Sector 6 searched and NOT RECOVERED: its top three periods are 11.12 d
  (SNR 10.5, two events), 9.09 d and 5.69 d, none near the claimed period or
  its half or double. The variant row is DISAGREES for 2018. (The 11.12 d
  period is close to the 11.13 d of the article's second signal, which this
  check does not examine.)
- The SNR of every signal is far below the Sector 98 noise cutoff (52.04), as
  expected; that cutoff belongs to a different cadence and is shown only for
  orientation.

Did the predictions hold

| item | predicted | observed | held |
|---|---|---|---|
| Sector 32 recovered, factor 1, in the top 3 | yes | yes, rank 1 | TRUE |
| Sector 32 rank | probably not 1 | 1 | FALSE |
| Sector 32 SNR against the cutoff | below | 6.6 against 52 | TRUE |
| Sector 32 depth against Sector 98 | within a factor of two | about 369 ppm against about 382 ppm | TRUE |
| Sector 6, rule | RECOVERED (the rule was written assuming it could be searched) | not searched | not testable |
| Sector 6, variant | RECOVERED, about 65% | NOT RECOVERED | FALSE |

What it says: our pipeline recovers the 3.18 d signal in 2020 and does not
recover it in 2018, where it first could not search the sector at all and then,
with a segment minimum scaled to the cadence, found other periods. That is a
statement about this pipeline on the QLP product, not a verdict on the
article: the article's Sector 6 analysis uses a PDCSAP light curve (its
README), not the QLP detrended flux, and one 30-minute sector has few transits
with data. Why the 3.18 d signal is absent from the QLP top three was not
investigated (the next step would be folding the Sector 6 light curve at the
claimed period); the variant was not tuned further, to keep to the rule.


## Amendment (2026-11-03): fold Sector 6 at the claimed period (ISSUES.md #9 follow-up)

Written before any Sector 6 light curve was folded. Question: the 3.18 d signal
was RECOVERED in Sector 32 (2020, rank 1) and NOT RECOVERED in Sector 6 (2018,
post hoc variant: top three periods 11.12, 9.09 and 5.69 d). Why is the claimed
period not in the Sector 6 top three? The check below does not repeat the
search; it measures the Sector 6 light curve AT the claimed period.

### Method (fixed now)

- Light curve: the Sector 6 and Sector 32 light curves of the control star as
  the pipeline fetched them (targets `other_fetched`, read-only from the main
  store), prepared and binned as the variant did (segment minimum scaled to the
  sector's cadence, `scale_search_cfg()`), with the search settings otherwise
  unchanged.
- Periods: the claimed period from `controls/article_claims.csv`, and the
  period of the rank-1 signal of Sector 32 (`other_searched_scaled`). Neither
  is typed in code.
- Epoch: not carried over from another year (the period is known to about
  0.003 d, which is 0.7 d over the 230 cycles between 2018 and 2020, many times
  the 0.08 d transit). It is the box-least-squares best epoch and duration AT
  that one period, so a free epoch is searched for in every fold (Sector 32
  included, so the two are treated alike).
- Measures per fold: depth and its error, SNR (the BLS depth over its error),
  the number of transit events with data, and the BLS power at the claimed
  period over the whole search grid of the pipeline (maximum within 1% of the
  period) against the three peaks of that spectrum chosen by `pick_peaks()`:
  the power ratio to the third peak, and the percentile of the claimed-period
  power among all grid powers.
- Sanity check of the method: the Sector 32 fold must give a depth near the
  369 ppm of the search (within 20%), or the fold method is wrong and the
  Sector 6 numbers are not read.

### Prediction (before any fold)

My belief: the signal is probably present in Sector 6 but too weak to rank,
because the Sector 6 light curve is noisier per hour and has fewer transits
with data than Sector 32 (7 of 8 events there).

| outcome | probability | observed pattern | what it would mean |
|---|---|---|---|
| H1 weak but present | 50% | fold depth 185 to 740 ppm (within a factor of two of the 369 ppm of 2020), SNR between 2 and 5, claimed-period power below the third peak, above the 90th percentile of the grid | the same dip is there; the search missed it because of noise, not because it is absent. The 2018 DISAGREES is about the rank rule, not the star |
| H2 absent | 30% | fold depth under 185 ppm, or SNR under 2, or the claimed-period power below the 90th percentile | no dip at the claimed period in this product: the QLP Sector 6 light curve does not show it (a product difference, the article used PDCSAP) or it is not there |
| H3 stronger than thought | 10% | SNR over 5, yet the power is below the third peak | the top three are high-power few-event signals (the 11.12 d signal has two events and 1,100 ppm) that out-rank a real 3.18 d dip; the rank rule is the cause |
| H4 other | 10% | depth over 740 ppm or a duration far from the 2020 one | a different feature at the same period; read case by case |

A fold SNR above 3 counts as "a dip is visible", below 2 as "not distinguishable
from noise". Because the epoch is free, a pure-noise light curve also gives a
small positive depth; the percentile of the claimed-period power among the grid
powers is the guard against reading that as a signal. Nothing is tuned after
the fold: if the result matches no row, it is reported as such.

### Result (written after the fold; `scripts/fold_sector6.R`, run `fold-sector6-1`)

Numbers are in `plans/fold_sector6.csv`, the figure in `data/inspect/fold_sector6.png` (gitignored, like the other inspect figures; `scripts/fold_sector6.R` regenerates it).
Both stored spectra reproduce the stored top three periods exactly, and the
Sector 32 fold gives 369.3 ppm against the 369.3 ppm of the search, so the
sanity check passed.

| | Sector 6 (2018) | Sector 32 (2020) |
|---|---|---|
| period of the best trial within 1% of the claim (d) | 3.162 | 3.183 |
| BLS box duration (h) | 0.72 | 1.22 |
| depth (ppm) | 547 +/- 94 | 369 +/- 56 |
| SNR (BLS; the fold's own robust estimate) | 5.9 (5.9) | 6.6 (6.6) |
| events with data / predicted | 4 / 6 | 7 / 8 |
| BLS power at the period | 5.86 | 6.57 |
| power of the third peak | 7.97 | 5.72 |
| power at the period over the third peak | 0.73 | 1.15 |
| share of the grid with lower power | 0.912 | 1.000 |
| top three periods (d) | 11.12, 9.09, 5.69 | 3.183, 13.29, 19.52 |

By the fixed rules the Sector 6 outcome is **H3** (SNR over 5, power below the
third peak); my stated probability for it was 10%, for H1 (the row I thought
most likely) 50%. The depth (547 ppm, 1.5 times the 2020 depth) is inside the
factor-two band, and the SNR is 5.9, above the 5 that separated H1 from H3.

What it says, and what it does not:

- At the claimed period a dip of the right size is there: in-transit depth
  547 +/- 94 ppm, about the 2020 depth (369 ppm) within 2 sigma of the 2020
  error, in 4 of the 6 events that fall inside the sector. It is not in the top
  three because its power (5.86) is under the third peak (7.97, at 5.69 d) and
  well under the first (about 10.5, at 11.12 d, two events): the search ranks
  by power, and a short, high-power, few-event signal out-ranks a weaker
  signal that repeats. This is what H3 predicted: the rank rule, not an absent
  dip.
- It is not strong evidence of the signal. The power at the claimed period is
  above 91.2% of the grid, only just over the 90% bar; BLS power in this grid
  rises with period (see the figure), so the percentile against the whole grid
  understates it at 3 d, but a free epoch also gives a positive depth in pure
  noise, and an SNR of 5.9 is lower than the top three peaks' 8 to 10.5. The
  box is also narrower than in 2020 (0.72 h, the shortest on the grid, against
  1.22 h), which a 30-minute cadence cannot resolve, and the best period is
  3.162 d, 0.6% below the claim and 0.7% below the 2020 period: the epoch and
  period are fitted in 2018 (they are not carried over), so a 1% window finds
  the best of several trial periods, and the second planned fold (at the
  period recovered in 2020) falls in the same window and gives the same row.
- Not tested: whether a 3.18 d dip of a fixed epoch carried from 2020 lines up
  (the period is too uncertain to carry it), whether the PDCSAP light curve of
  the article shows it more clearly, and how often a noise-only 30-minute
  light curve reaches a power percentile of 0.91 at a chosen period (a
  false-alarm rate by injection into this sector was not run).

The 2018 claims_check row (INDETERMINATE by the rule, DISAGREES by the variant)
is unchanged: this check does not alter a verdict decided before it.

## Amendment (2026-11-03, second): noise-only false-alarm rate of the Sector 6 dip (ISSUES.md #9 follow-up)

Written and committed before any null light curve was searched. The open item of the fold
amendment: the Sector 6 (2018) dip at the claimed period has BLS power 5.855 (from
`plans/fold_sector6.csv`), above 91.2 % of the period grid but below the third peak, and
nobody has measured how often a light curve with NO transit at that period reaches that
power within 1 % of the claimed period.

### Question

For the Sector 6 light curve of the control star, prepared and binned as the fold did
(`scale_search_cfg()`, the stored search settings): what fraction of noise-only versions
reach a BLS power at least as high as the observed one at some trial period within 1 %
of the claimed period (the `inj_tolerance` window of `spectrum_at()`, the same statistic
as the fold's `power`)? The claimed period is the article's and fixed in advance
(`controls/article_claims.csv`), so there is no look-elsewhere correction here: one
period, one window. (A false-alarm rate for ANY period in the grid would be a different,
larger number; it is not measured.)

### Nulls (the pipeline's flipped light curve, made repeatable by block shuffling)

The pipeline's null is the flipped light curve (`2 - flux`, `search_one()`'s
`flipped_best_snr`): a dip becomes a bump, so a real transit cannot contribute to the
dip search. A flipped light curve is ONE deterministic realisation per star, so on its
own it gives one draw, not a rate. Each null below therefore permutes the flux in blocks
and keeps the time stamps and errors, which destroys any periodic structure while
keeping the noise within a block (red noise on time scales under the block length,
step changes, the cadence and gap pattern):

- **N1 (primary), flipped and block-shuffled.** `2 - flux`, then the flux values moved
  in blocks of 1 day (full blocks permuted among the full-block positions; the partial
  block at the end stays), by a seeded random permutation, one per draw. The pipeline's
  own null (flip) plus the shuffle. Why primary: the planted dip cannot enter the dip
  search at all.
- **N2 (sensitivity), block-shuffled, not flipped.** The same permutation of the
  un-flipped flux. Real asymmetric noise (flares go up, systematics dip down) is kept in
  its true direction. The few real dips (4 events with data) are scattered at random
  times instead of removed, so N2 can only raise the false-alarm rate slightly; it is
  an upper-ish check on N1 and is not the primary.
- **Positive control of the method, Sector 32 (2020), N1 only.** The same procedure on
  the Sector 32 light curve, where the dip is strong (power 6.567, above 99.997 % of
  the grid): its false-alarm rate must come out below the decision level. If it does
  not, the null is too severe to tell a real signal from noise: INDETERMINATE.

### Settings (fixed now; in `R/null_fap.R` as one constant)

Block length 1 day (in points, from the median time step of the binned curve);
draws 1,000 per null for Sector 6 (N1 and N2) and 300 for the Sector 32 control; seed
2098 (the project's `inj_seed`, a different stream per draw from `seed + draw`);
workers 6; compute bound: each spectrum is about 1 to 2 s, so under 15 minutes in all.
Statistic per draw: the maximum BLS power over trial periods within `inj_tolerance` of
the claimed period, on the pipeline's grid (autoperiod, the default), durations and
objective, as `bls_spectrum()`/`spectrum_at()`.

### Prediction (committed before the draws)

The power at the claimed period sits at the 91st percentile of the whole grid, and BLS
power on this grid rises with period, so a window at 3.2 d is in the lower half of the
grid. My expectation: N1 false-alarm probability about 0.10 (plausible range 0.03 to
0.25), i.e. the dip is NOT distinguishable from noise at 5 %; N2 within a factor of two
of N1; the Sector 32 control at or below 0.01.

### Estimate and decision rule (fixed now)

- False-alarm probability `p = k / n`, `k` = draws with statistic >= the observed power,
  `n` = draws, with a two-sided 95 % Clopper-Pearson interval, and `(k + 1) / (n + 1)`
  (the add-one estimate, never reported as exactly 0) beside it.
- Verdict per null at level 0.05: **DISTINGUISHABLE from noise** if the upper bound of
  the interval is below 0.05; **NOT DISTINGUISHABLE** if the lower bound is at or above
  0.05; **INDETERMINATE** if the interval contains 0.05.
- Overall verdict = the N1 verdict, valid only if (i) the Sector 32 control (N1) is
  DISTINGUISHABLE, (ii) the stored Sector 6 spectrum reproduces the fold's observed
  power (5.855) to 1e-9 on the run's own spectrum, and (iii) N2 gives the same verdict
  as N1. Otherwise the overall verdict is INDETERMINATE and the reason is stated.
- This does not change the claims_check verdict decided earlier (INDETERMINATE by the
  rule, DISAGREES by the variant): it says how strongly the 2018 dip stands out of
  noise, nothing more.
- Falsification before the numbers are read: the decision function is run on made-up
  counts that must give each of its three verdicts (k = 0 of 1,000; k = 100 of 1,000;
  k = 50 of 1,000), and the shuffle is checked to keep the multiset of flux values and
  the time stamps and to break the order (a test with an impossible ordering must fail).

### Result of the second amendment (`scripts/null_fap_sector6.R`, run `null-fap-1`, 280 s on 6 workers)

Numbers in `plans/null_fap_*.csv` (draws, estimates, verdict). The stored spectra
reproduce the fold's observed powers exactly (Sector 6 5.8549, Sector 32 6.5671), so
the reproduction condition holds. Blocks: 48 points of 0.0208 d (Sector 6, 30-minute
cadence), 144 points of 0.0069 d (Sector 32, 10-minute cadence), both 1 day.

| null | draws | exceed the observed power (5.855) | false-alarm probability (95 % interval) | add-one | verdict at 0.05 | null median / 95th / max |
|---|---|---|---|---|---|---|
| Sector 6, N1 flipped + block-shuffled (primary) | 1,000 | 5 | 0.005 (0.0016 to 0.0116) | 0.0060 | DISTINGUISHABLE | 4.40 / 5.27 / 6.40 |
| Sector 6, N2 block-shuffled, not flipped | 1,000 | 400 | 0.400 (0.369 to 0.431) | 0.4006 | NOT DISTINGUISHABLE | 5.68 / 7.15 / 9.03 |
| Sector 32, N1 (control, observed 6.567) | 300 | 0 | 0.000 (0 to 0.0122) | 0.0033 | DISTINGUISHABLE | 4.08 / 4.73 / 5.58 |

**Overall verdict by the rule: INDETERMINATE.** The control passes and the spectrum
reproduces, but N1 (DISTINGUISHABLE) and N2 (NOT DISTINGUISHABLE) disagree, which the
rule says makes the overall verdict INDETERMINATE. The false-alarm probability of the
Sector 6 dip at the claimed period is therefore somewhere between 0.5 % (the flipped
null, 5 of 1,000) and 40 % (the un-flipped null, 400 of 1,000); this check does not say
which is the right null.

Prediction against observation: N1 about 0.10 (0.03 to 0.25): observed 0.005, MISSED
(20 times lower than guessed). N2 within a factor of two of N1: observed 80 times N1,
MISSED. Sector 32 control at or below 0.01: observed 0.000 (upper bound 0.012; add-one
0.0033), HELD. The prediction did not anticipate that the nulls would differ.

What the disagreement means, and what it does not (stated before looking further):

- The two nulls differ by one thing, the flip. The flipped light curve has no real dips
  left (they become bumps); the un-flipped one keeps every real dip of the star: the
  11.12 d signal's two events (about 1,100 ppm, BLS power 10.5), systematics, and the
  few real 3.18 d events, only moved to random places. N2's null power is higher by
  about 1.3 in the median (5.68 against 4.40) and its tail is far longer (maximum 9.03
  against 6.40).
- So N1 asks "how often does noise of the kind that can go up and down by the same
  amount look like this", and N2 "how often does THIS star's own dips, rearranged,
  look like this". If Sector 6 noise is skewed toward dips, N1 understates the
  false-alarm rate; if N2's dips are mostly real structure shuffled into a periodic
  pattern by chance, N2 overstates it. The rule cannot decide, and nothing in this
  run does. Not tested here: a null with the strong real dips masked first (planned
  as a post hoc check below), a null from a different star's Sector 6 curve, a
  false-alarm rate at ANY period.

### Post hoc check (NOT pre-registered; designed after N1 and N2 were seen, written before it is run)

Question: is the N1 / N2 gap the real dips? **N3** = N2 with the transits of the search's
three reported peaks masked first: every binned point within one BLS box duration of a
predicted transit time of each of the three stored Sector 6 peaks (11.12, 9.09 and
5.69 d, with the epoch and duration of the peak) gets the median flux, then the same
1-day block shuffle as N2 (same seeds, 1,000 draws). Also the dip against bump asymmetry
of the Sector 6 binned flux before any shuffle: the number of points below and above
the median by more than three robust standard deviations (`robust_sd()`).

Prediction: N3 falls between N1 and N2; I put 50 % on N3 being NOT DISTINGUISHABLE at the
same rule (lower bound at or above 0.05). The asymmetry count shows more points far
below than far above the median. Reading: if N3 is NOT DISTINGUISHABLE, the dip is
unremarkable once the star's strong real dips are not allowed to build periodic
patterns, and N1's low rate comes from the flip; if N3 is DISTINGUISHABLE, N2's rate is
about those three real signals. None of this changes the verdict by the rule above
(INDETERMINATE); it only says which null the disagreement comes from.

### Post hoc result (`scripts/null_fap_masked.R`, runs `null-fap-masked-1` to `-3`; 761 binned points in Sector 6)

Numbers: `plans/null_fap_masked.csv`, `plans/null_fap_masked_draws.csv`, `plans/null_fap_tails.csv`. (The
script was run three times with the same seeds, so the draws are identical; the first two
runs lacked the like-with-like row below, and their run-log rows stay, so the run log has
three `null-fap-masked-*` entries for one measurement.)

- The three peaks' transits cover 12 of 761 points. Masking them changes the observed power at the
  claimed period from **5.855 to 4.832**: those same points were helping the 2018 dip at the
  claim, which the comparison below has to take into account.
- N3 against the UNMASKED observed power (5.855): 0 of 1,000 reach it (interval 0 to
  0.0037; null median 4.12, 95th percentile 4.82, maximum 5.55). Prediction (between N1
  and N2): MISSED, it is lower than N1. But this compares a masked null with an
  unmasked observation and is NOT the like-with-like estimate.
- Like with like (observed power taken on the same masked data, 4.832, against the 1,000
  N3 draws): **48 of 1,000 reach it, false-alarm probability 0.048 (95 % interval 0.036 to
  0.063), add-one 0.049: INDETERMINATE at 0.05** (the interval holds 0.05). Prediction "I put 50 %
  on NOT DISTINGUISHABLE": it is not, it straddles. So the 2018 dip at the claim is at about the 95th percentile of its own noise once the
  three strong real dips are not allowed to line up by chance (48 of 1,000), a rate the 5 %
  bar cannot separate from (the interval 0.036 to 0.063 holds 0.05).
- Tails of the binned flux, three robust standard deviations from the median: 6 points below,
  4 above (masked: 2 and 4). Hardly asymmetric; the "more far below than far above" prediction
  holds only in the weak sense 6 against 4 and is not evidence of skew.

What the numbers allow us to say about the Sector 6 dip at the claimed period (all
Sector 6 QLP, one star, 1-day block shuffles, power within 1 % of 3.18 d on the pipeline's grid):

| null | false-alarm probability | verdict at 0.05 |
|---|---|---|
| N1 flipped, block-shuffled (primary, pre-registered) | 0.005 (0.0016 to 0.0116) | DISTINGUISHABLE |
| N2 un-flipped, block-shuffled (pre-registered) | 0.400 (0.369 to 0.431) | NOT DISTINGUISHABLE |
| N3 N2 with the 3 peaks' transits masked, observed on the same masked data (post hoc) | 0.048 (0.036 to 0.063) | INDETERMINATE |
| Sector 32 control, N1 | 0.000 (0 to 0.0122) | DISTINGUISHABLE |

**Verdict by the pre-registered rule: INDETERMINATE** (N1 and N2 disagree). The post hoc nulls
say where the gap comes from: N2's high rate is the 12 points of the three strong real
dips, shuffled into random places; with them held fixed, the false-alarm probability is
about 0.05, not 0.005 and not 0.4. The most careful reading is: the 2018 dip is at the
edge of what noise gives, about 1 time in 20 (0.036 to 0.063), consistent with the earlier
reading "present, not strong evidence" and not with "a clear detection" or "nothing". The 0.005 of the
primary null depends on the flip (which also removes the dips) and should not be quoted alone.

Not done: a null built from other stars' Sector 6 light curves; a rate at ANY period in the
grid (look-elsewhere); any change to the claims_check verdict (decided before this).

## Amendment (2026-11-05): the claim `n_tests` is DROPPED (ISSUES.md #9)

Question: does any machine-readable source state the number of tests the article says it ran
(`n_tests`, 74 in `controls/article_claims.csv`)? One more read-only search, GET requests only,
before any code. The value is never to be transcribed from the article's PDF.

### Sources read (2026-11-05)

| address | HTTP status | what it held |
|---|---|---|
| `https://exofop.ipac.caltech.edu/tess/target.php?id=4206066` (ExoFOP, the Exoplanet Follow-up Observing Program's page for the star) | 200 (502 on 2026-11-01), 87,631 bytes | page titled "ExoFOP TIC 4206066" with the text "No TOIs" (a TOI is a TESS Object of Interest, the mission's list of candidates); no field or text that gives a number of tests |
| `https://zenodo.org/api/records/23175179` (the pre-registration record) | 200, 7,548 bytes | metadata and five files: `PREREG_S110_FINAL.pdf` (259,631 bytes), `PREREG_S110_SHORT.pdf` (161,761), `SHA256SUMS.txt` (14,496), `README.md` (8,364), `tic4206066_S110_prereg_final.zip` (13,824,518); no metadata field gives a number of tests |
| `https://zenodo.org/api/records/23175179/files/README.md/content` | 200, 8,364 bytes (as the record says) | no JSON or CSV field and no sentence that names a number of tests; the only "trials" are the false-alarm trials (hours of CPU) of a reproduction step |
| `https://zenodo.org/api/records/23175179/files/SHA256SUMS.txt/content` | 200, 14,496 bytes, 120 lines | the list of every file inside the ZIP; no file name that points to a count of tests (the one name with "test" is `protocol_source/m4_test.tex`, LaTeX source) |
| `https://zenodo.org/api/records/22999133` (the supporting-data record) | 200, 5,501 bytes | metadata and four files: `README.md` (37,734 bytes), `part1_A_transits_archival_fpp.zip` (6,960,497), `part2_companion_pixels_B.zip` (7,686,189), `part3_figure_star_facts_pipelines.zip` (3,852,424) |
| `https://zenodo.org/api/records/22999133/files/README.md/content` | 200, 37,734 bytes (as the record says) | maps every number printed in the Research Note to a file and key (`12_facts/NOTE_NUMBER_MAP.csv`); no row maps a number of tests, and the only "74" is the row number of that table; the only counts of trials are 20,000 fake-period trials and 126,246 stars searched, neither of which is the article's number of tests |

The README of 22999133 states which ZIP holds what (the folder table). None of the three
ZIPs is said to hold a number of tests, so none was downloaded: the rule was "a ZIP not yet
read whose README says it holds such a value", and no README says it. The ZIP that was read
under #9 (`part1_A_transits_archival_fpp.zip`, for the radius) was read once, as before. All
three ZIPs are under the 300 MB limit in `config.R`, so size was not the reason.

Result of the search: no machine-readable source for `n_tests`. Not found is not the same
as not there, so the wording is "none found", but the claim cannot be checked.

### Decision

The `claims_check` row for `number of tests` is **DROPPED** with the reason "no
machine-readable source; not transcribed from the article" (`N_TESTS_VERDICT` and
`N_TESTS_REASON` in `R/control.R`, the one home of both). It is not NOT CHECKED: that word
says a source might still be read; DROPPED says the claim is out of the control.

- `controls/article_claims.csv` keeps the `n_tests` column and its value. Four things read
  it: `read_control_claims()`, the controls table (`control_one()`), the hosted table's
  column descriptions (`R/hf_stage.R`) and the test fixtures; removing the column would
  change the hosted schema for a claim that is already out of every verdict. The file's own
  comment now says the claim is dropped.
- The controls table gains two columns, `n_tests_verdict` and `n_tests_reason`, so the
  dashboard reads the status from data. The dashboard's Positive control page no longer
  prints the number: it shows a row "Number of tests the article reports", article column
  "not shown", our column DROPPED with the reason. A hosted controls table that lacks the
  new columns shows INDETERMINATE with that reason, never a silent DROPPED.
- `scripts/record_claims_check.R` does not count a DROPPED row as checked.

### What was run

`scripts/run_pipeline.R`: 12 built, 3,408 skipped, 0 errored, in 7.4 s (the targets that
read the claims or the controls table: `control_claims`, `controls`, `control_tables`,
`claims_check` and their files, and the glossary examples). Nothing else moved:

- `tar_outdated()` is 0 afterwards;
- the control is still RECOVERED at rank 2 (matched rank 2);
- `flipped_q99` is still 52.04 (52.03843302).

`plans/claims_check.csv` now reads: period AGREES, window AGREES, radius AGREES,
number of tests DROPPED, other years INDETERMINATE (post hoc variant DISAGREES). Timing and
size rows are in `plans/run_log.csv` (run `20261105T145537Z-89964718b16e`).

### Does #9's "Done when" hold?

"Done when: the claims come from a machine-readable source ... or the control is dropped."
The claims file stays hand-typed, but every claim of the control now has an outcome: the
period, the window and the radius AGREE with a source, the other years were searched by
the pipeline itself (INDETERMINATE by the rule, settled as far as the data allows, see the
second amendment of 2026-11-03), and `n_tests` is DROPPED. No claim is left NOT CHECKED
for want of a search. This meets the condition "the control's remaining claims are all
checked or dropped"; closing #9 is the owner's call, as the other-years verdict is
INDETERMINATE, not AGREES.

## Note (2026-11-07): `scripts/record_claims_check.R` moved into the pipeline

Added after the sections above; nothing above was edited. The claims-check CSV
is now written by the target `claims_check_csv` (`rec_claims_check_csv()`,
`R/evidence_records.R`), and the status by `claims_check_status_value`
(`claims_check_status()`). It still does not count a DROPPED row, or the
variant row, as checked. One behaviour change: the script exited non-zero when
a claim disagreed; the target records the verdict in the CSV and does not stop
the pipeline.

## Note (2026-11-08): `scripts/render_plan_0011.R` moved into the pipeline

Added after the sections above; nothing above was edited. The generated tables of this plan are now written by the file target `plan_0011` (`render_plan_tables()` with `plan_0011_text()`, `R/plan_render.R`). It replaces only the lines between the BEGIN/END table markers, from the control claims, the settings in `config.R`, the sample threshold table, the stage rows of `plans/run_log.csv` and `plans/control_*.csv`; those CSVs are still written by `scripts/record_control.R` and `scripts/record_other_years.R`, so the target tracks them as input files. A test checks that every byte outside the markers is written back unchanged.

## Note (2026-11-08): the control tables and the run-log table are pipeline outputs

Added after the sections above; nothing above was edited. The three control tables `plans/control_result.csv`, `plans/control_signals.csv` and `plans/control_events.csv` are now written by the file targets `out_control_result`, `out_control_signals` and `out_control_events` from the stored `control_tables` target, with the same file names and columns as `scripts/record_control.R` wrote. That script now records only the run-time parts: `plans/control_isolation.csv` (it compares files in `data/` with an archived run directory chosen at record time), the rows in `plans/run_log.csv` and the archived copy of the control parquet files. The run-log table of this plan shows the rows of the stage `control_log_stage` in `config.R` (`1c-control`), the control run's own stage, and not the main pipeline's stage. Values may change at the next run: the tables now follow the current stored search (for example the rank 2 and rank 3 signals), so they can differ from the values recorded when the control was first run, and then agree with plan 0013, which was already built from the stored tables.
