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

## Limits

Six stars, one sector, one camera set. No new data. TIC radius as stored; the
mass relation is crude. The by-eye part is a judgement by one reader (the
agent), not an independent review.
