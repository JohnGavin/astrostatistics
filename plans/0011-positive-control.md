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

Not yet run.

<!-- END table:verdict -->

### The control star

<!-- BEGIN table:result -->

Not yet run.

<!-- END table:result -->

### Its top signals

<!-- BEGIN table:signals -->

Not yet run.

<!-- END table:signals -->

### Its single transits (reported signal)

<!-- BEGIN table:events -->

Not yet run.

<!-- END table:events -->

### Isolation: the sample outputs against stage 1c-trim

<!-- BEGIN table:isolation -->

Not yet run.

<!-- END table:isolation -->

### Time and size

<!-- BEGIN table:runlog -->

Not yet run.

<!-- END table:runlog -->

## What this check does not cover

- Other sectors: the article says the same dips appear in earlier years
  (claims table); only Sector 98 is searched here.
- The article's own tests, mostly attempts to disprove the signal.
- Astrophysical vetting: an eclipsing binary, or light from a neighbouring
  star, can make the same dip. Matching a period says nothing about that.
- The posted prediction, which new TESS observations test in the window in
  the claims table.
