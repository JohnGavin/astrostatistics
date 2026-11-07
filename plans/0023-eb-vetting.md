# 0023: the eclipsing-binary checks as a vetting stage of the pipeline

Written and committed before the stage was built or run (this file, first
commit). Issue: ISSUES.md #26, item 2 (the checks exist in `R/inspect.R` but
are not a pipeline stage). It builds on plans/0014-inspect-six.md, whose
definitions it reuses and does not change. No threshold changes; no check is
added or removed.

## Question

Can the checks E1 to E4 (odd/even depth, secondary eclipse, V shape, implied
radius), with the systematic indicators S1 to S4 and the planet requirements
P1 to P5 of plan 0014, run as a targets stage on every star above the vetted
cutoff and on the positive control, with the thresholds in `config.R` as their
only home, and give for the six stars of plan 0014 exactly the outcomes it
recorded?

## Premise check

Grep of `main` (687ec0a) for `inspect_star_checks`, `INSPECT` and `eb_vet`:
the checks are used only by `scripts/inspect_stars.R` and tests; no target
calls them; the thresholds are the `INSPECT` list in `R/inspect.R`. The stage
does not exist.

## Which stars

1. Every searched star whose best passing signal has SNR above the vetted
   cutoff (`vetting_summary`, metric `cutoff_vetted`, at the configured
   `min_events`). The signal checked is the star's passing signal as in plan
   0014 (`inspect_passing_signal()`: among ranks 1 to 3 with at least
   `min_events` events with data, the largest SNR, ties to the lowest rank).
   At `min_events = 1` the vetted cutoff is the baseline cutoff, so this is the
   nine stars above 52.04 (`vetting_summary`, `n_above_vetted`).
2. The positive control TIC 4206066, on the signal the search reported for it
   (`controls$reported_rank`), through the same preparation as the sample. Other
   stars for S3 and the flipped peaks for S4 are the sample's and the control's
   own flipped signals. Its stellar radius is the catalogue header radius
   (`manifest$radius`), the same source as the sample's `stars$radius`.
3. The six stars of plan 0014 are NOT in the stage at the configured setting:
   they enter only at `min_events = 2`, which plan 0014 examined and
   `config.R` does not use. They are covered by a reproduction run of the same
   functions at `min_events = 2`, recorded in `plans/eb_vetting_reproduction.csv`.

## Per-check outcome

One row per star and check, outcome one of PASS, FLAG or INDETERMINATE, with a
reason in plain words. The checks, their conditions and thresholds are plan
0014's; only their names for the outcome are new.

| Group | Checks | TRUE (plan 0014) | FALSE | NA (cannot be computed) |
|---|---|---|---|---|
| S, systematic | S1 edge, S2 gap, S3 other stars, S4 flipped | FLAG | PASS | INDETERMINATE |
| E, eclipsing binary | E1 odd/even, E2 secondary, E3 V shape, E4 too large | FLAG | PASS | INDETERMINATE |
| P, planet requirement | P1 repeats, P2 depths agree, P3 not V, P4 duration, P5 size | PASS | FLAG (the requirement is not met) | INDETERMINATE |

Reasons for INDETERMINATE (each is a condition of the existing code, none is
new): E1, the search gave no odd/even value and one parity has no event with
data; E2, fewer than `secondary_min_bins` bins at phase 0.5, or no scatter
there, or a primary depth that is not positive; E3, the box is narrower than
`shape_min_duration_d`, or the inner or outer half has no bin; E4, no stellar
radius or no positive depth; S1 and S2, no event with data or no expected share;
P2, fewer than two usable events; P3 and P5 follow E3 and E4; P4, no stellar
radius. A star whose rebuilt light curve does not reproduce its stored events
gets INDETERMINATE for every check with that reason (the preparation differs
from the search's, so the checks would not describe it); it is not a PASS and
it does not stop the pipeline.

A FLAG carries its value and threshold, for example `|odd/even| 5.54 >= 3`.

## Stage outcome

- `rule_verdict`: plan 0014's rule, verbatim and in its order (`systematic` if
  any of S1 to S4 is TRUE; else `eclipsing-binary-like` if any of E1 to E4 is
  TRUE; else `planet-like` if P1 to P5 are all TRUE; else `inconclusive`; NA never
  counts as TRUE). Kept so that the reproduction is exact.
- `eb_outcome`, new and about E1 to E4 only: FLAG if any of the four is FLAG;
  else INDETERMINATE if any is INDETERMINATE; else PASS. An unknown is not a
  pass.

## Config

The 23 thresholds of `INSPECT` become `inspect_*` keys of `CONFIG` with the same
values and types, in their own stage group `inspect` (`CONFIG_STAGES$inspect`,
target `cfg_inspect`). The stage reads `cfg_inspect`, `cfg_search` (the
preparation: bins, segments, trim) and `cfg_vet` (`min_events`). Editing an
`inspect_*` value outdates `cfg_inspect` and the stage targets only; the
fetch, reduce and search targets do not read it. `R/followup.R` and
`R/glossary.R` read `INSPECT$rjup_max` and `INSPECT$duration_factor`: `INSPECT`
stays as a two-value list derived from `CONFIG` (not a second home) so they are
untouched except through the value.

## Predictions

1. Reproduction: the six stars of plan 0014 give, for the 13 flag columns
   S1 to P5 and `rule_verdict`, exactly the values of `plans/inspect_six_flags.csv`:
   6 of 6 rows, 14 of 14 columns, 0 differences.
2. Control: TIC 4206066 PASSES E1, E2, E3 and E4 and `eb_outcome` is PASS. If
   it does not, that is a finding about the checks or the control and is
   reported; no threshold is changed to make it pass.
3. The nine stars above the cutoff: no prediction of exact counts. Plan 0014
   saw E2 and E4 fire on 4 of 6 stars each (smooth variables); I expect E2 and
   E4 to be the most frequent FLAGs again and no star to be `planet-like`.
4. Graph: before building, only the new targets are outdated and none of
   `fetched`, `stacked`, `cadences`, `searched`, `search_tables`; after the
   build `tar_outdated()` is empty (checked on a copy of the store).

## Falsification

The stage must be seen to go red: (a) a synthetic equal-depth eclipsing binary
(secondary at phase 0.5, alternating depths, V shape) FLAGs E1, E2 and E3 and a
synthetic box transit PASSes all four; (b) flipping one threshold in a scratch
copy of `config.R` changes a stage outcome and outdates only the stage.

## Limits

The checks are plan 0014's: a smooth variable can trip E1 and E2 without being
an eclipsing binary (plan 0014, "Criteria that proved unusable"). FLAG means
the check fired, not that the star is an eclipsing binary. This plan adds no
shape fit and no sector-dropping test (ISSUES.md #26, row D, rest). The CCD
search project (`_targets_ccd_search.R`) keeps no cadences or events in its
store, only one row per star, so it cannot run the stage without re-reading the
hosted shards; it is left out and the reason is recorded here, not hidden.
