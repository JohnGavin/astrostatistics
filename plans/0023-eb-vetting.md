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

## Results

Tables between `BEGIN` and `END` markers are filled by
`scripts/render_plan_0023.R` from `plans/eb_vetting_*.csv`, which
`scripts/record_eb_vetting.R` writes from the pipeline's tables
(`eb_stars`, `eb_checks`, `eb_summary`, read from `data/`). Targets added to
`_targets.R`: `cfg_inspect`, `eb_list`, `eb_sample`, `eb_control`, `eb_stars`,
`eb_checks`, `eb_summary` and the file targets `eb_stars_file`, `eb_checks_file`,
`eb_summary_file`.

### Stars covered

<!-- BEGIN table:coverage_sentence -->

The stage ran on 9 stars above the vetted cutoff and 1 positive control; 10 of the 10 have prep_status ok.

<!-- END table:coverage_sentence -->

<!-- BEGIN table:stars -->

| kind | tic_id | rank | period_d | duration_d | snr | radius_rsun | n_events_data | prep_status | eb_outcome | rule_verdict |
|---|---|---|---|---|---|---|---|---|---|---|
| sample | 32829837 | 1 | 1.469 | 0.12 | 218.8 | 2.32 | 19 | ok | FLAG | eclipsing-binary-like |
| sample | 180977390 | 1 | 0.8501 | 0.051 | 97.51 | 1.044 | 34 | ok | INDETERMINATE | inconclusive |
| sample | 358108279 | 1 | 7.2 | 0.12 | 71.78 | 1.665 | 3 | ok | FLAG | systematic |
| sample | 199754469 | 1 | 12.36 | 0.12 | 65.44 | 1.717 | 1 | ok | FLAG | eclipsing-binary-like |
| sample | 140899863 | 1 | 0.5628 | 0.201 | 62.34 | 0.2466 | 49 | ok | PASS | systematic |
| sample | 201370911 | 1 | 0.6373 | 0.201 | 59.96 | 0.8072 | 48 | ok | PASS | systematic |
| sample | 766107955 | 1 | 0.6585 | 0.081 | 54.48 |  | 44 | ok | FLAG | systematic |
| sample | 38707720 | 1 | 3.348 | 0.081 | 53.72 |  | 8 | ok | INDETERMINATE | inconclusive |
| sample | 139670098 | 1 | 14.2 | 0.081 | 52.17 | 54.9 | 1 | ok | FLAG | eclipsing-binary-like |
| control | 4206066 | 2 | 3.182 | 0.081 | 7.999 | 0.6481 | 10 | ok | PASS | planet-like |

<!-- END table:stars -->

<!-- BEGIN table:outcome_sentence -->

Stage outcome of E1 to E4 over the 9 sample stars: 5 FLAG, 2 INDETERMINATE, 2 PASS.

<!-- END table:outcome_sentence -->

### Outcomes per check, sample stars

<!-- BEGIN table:summary_sample -->

| check | group | n_stars | n_pass | n_flag | n_indeterminate |
|---|---|---|---|---|---|
| S1_edge | S | 9 | 9 | 0 | 0 |
| S2_gap | S | 9 | 7 | 1 | 1 |
| S3_other_stars | S | 9 | 8 | 1 | 0 |
| S4_flipped | S | 9 | 6 | 3 | 0 |
| E1_odd_even | E | 9 | 5 | 2 | 2 |
| E2_secondary | E | 9 | 8 | 1 | 0 |
| E3_v_shape | E | 9 | 8 | 0 | 1 |
| E4_too_large | E | 9 | 3 | 4 | 2 |
| P1_repeats | P | 9 | 7 | 2 | 0 |
| P2_depths_agree | P | 9 | 2 | 5 | 2 |
| P3_not_v | P | 9 | 8 | 0 | 1 |
| P4_duration | P | 9 | 5 | 2 | 2 |
| P5_size | P | 9 | 3 | 4 | 2 |

<!-- END table:summary_sample -->

Every check that could not be computed, with its reason:

<!-- BEGIN table:indeterminate -->

| tic_id | check | reason |
|---|---|---|
| 180977390 | E3_v_shape | the box (0.051 d) is narrower than 0.08 d: too few bins across it to judge its shape |
| 180977390 | P3_not_v | follows E3: the box (0.051 d) is narrower than 0.08 d: too few bins across it to judge its shape |
| 199754469 | S2_gap | no event is near the feature, and the binomial p is not computed for zero events (R/inspect.R binom_tail) |
| 199754469 | E1_odd_even | the search gave no odd/even value, and the events table has no event with data in both odd and even events |
| 199754469 | P2_depths_agree | fewer than two events with data and a usable SNR |
| 766107955 | E4_too_large | no stellar radius (the catalogue row has none), so the implied companion radius cannot be computed |
| 766107955 | P4_duration | no stellar radius (the catalogue row has none), so there is no expected duration |
| 766107955 | P5_size | follows E4: no stellar radius (the catalogue row has none), so the implied companion radius cannot be computed |
| 38707720 | E4_too_large | no stellar radius (the catalogue row has none), so the implied companion radius cannot be computed |
| 38707720 | P4_duration | no stellar radius (the catalogue row has none), so there is no expected duration |
| 38707720 | P5_size | follows E4: no stellar radius (the catalogue row has none), so the implied companion radius cannot be computed |
| 139670098 | E1_odd_even | the search gave no odd/even value, and the events table has no event with data in both odd and even events |
| 139670098 | P2_depths_agree | fewer than two events with data and a usable SNR |

<!-- END table:indeterminate -->

### The positive control

<!-- BEGIN table:control -->

| tic_id | check | outcome | value | threshold | reason |
|---|---|---|---|---|---|
| 4206066 | S1_edge | PASS | 0.7447 | 0.05 | binomial p of the events near a segment edge = 0.7447; FLAG when below 0.05; 2 of 10 events with data near a segment edge; also needs at least 2 near |
| 4206066 | S2_gap | PASS | 0.3359 | 0.05 | binomial p of the events near a gap = 0.3359; FLAG when below 0.05; 2 of 10 events with data near a gap; also needs at least 2 near |
| 4206066 | S3_other_stars | PASS | 0 | 2 | other stars on the same camera sharing the signal = 0; FLAG when at least 2; also needs an excess over the shifted-epoch null of at least 2 (here 0) |
| 4206066 | S4_flipped | PASS |  | 3.999 | no flipped peak at this period, or at half or double it; FLAG when one has SNR at least 3.999 |
| 4206066 | E1_odd_even | PASS | 0.5331 | 3 | odd/even depth difference (sigma) = 0.5331; FLAG when at least 3 |
| 4206066 | E2_secondary | PASS | 0.3058 | 3 | secondary depth in units of its error (sigma) = 0.3058; FLAG when at least 3; also needs a secondary at least 0.25 of the primary depth (here 0.0298) |
| 4206066 | E3_v_shape | PASS | 1.324 | 2 | inner over outer half depth of the box = 1.324; FLAG when at least 2 |
| 4206066 | E4_too_large | PASS | 0.1245 | 2 | implied companion radius (Jupiter radii) = 0.1245; FLAG when above 2 |
| 4206066 | P1_repeats | PASS | 10 | 3 | events with data = 10; PASS when at least 3 |
| 4206066 | P2_depths_agree | PASS | 0.3047 | 0.01 | chi-squared p of the event depths = 0.3047; PASS when above 0.01; also needs the largest event's share of the SNR at most 0.5 (here 0.1737) |
| 4206066 | P3_not_v | PASS | 1.324 | 2 | inner over outer half depth of the box = 1.324; PASS when below 2 |
| 4206066 | P4_duration | PASS | 0.9988 | 1.5 | box duration over the central-transit duration = 0.9988; PASS when at most 1.5 |
| 4206066 | P5_size | PASS | 0.1245 | 2 | implied companion radius (Jupiter radii) = 0.1245; PASS when at most 2 |

<!-- END table:control -->

### Reproduction of plan 0014 (prediction 1)

<!-- BEGIN table:reproduction_sentence -->

84 of 84 values (14 columns for each of 6 stars) are the same as in plans/inspect_six_flags.csv.

<!-- END table:reproduction_sentence -->

<!-- BEGIN table:reproduction -->

| tic_id | values | same |
|---|---|---|
| 192853284 | 14 | 14 |
| 248614881 | 14 | 14 |
| 271642504 | 14 | 14 |
| 317480955 | 14 | 14 |
| 382266319 | 14 | 14 |
| 713222452 | 14 | 14 |

<!-- END table:reproduction -->

### Against the predictions

1. Reproduction: held (see the table above; no difference). The stored tables
   have been rebuilt since plan 0014, and today's band at `min_events = 2` also
   holds TIC 139670098, which plan 0014 did not list; it is reported by
   `scripts/record_eb_vetting.R`, not compared.
2. Control: held. TIC 4206066 PASSES E1 to E4 (and every other check).
3. Sample: partly held. No sample star is `planet-like` by the rule. E4 is the
   most frequent FLAG among E1 to E4, but E2 is not second: E1 fires on more
   stars than E2 (table above).
4. Graph: the first half did NOT hold as written. Before the build, besides the
   new targets, `followup`, `followup_file`, `followup_queries`,
   `followup_queries_file`, `followup_tables`, `glossary_examples` and
   `glossary_examples_file` were outdated: `R/followup.R` and `R/glossary.R`
   read `INSPECT$rjup_max` and `INSPECT$duration_factor`, and `INSPECT` shrank
   from 23 values to those two (derived from `CONFIG`). They rebuilt locally from
   stored upstream targets, with no request; `glossary/examples.json` did not
   change. Fetch, reduce, search, `stacked`, `cadences` and `searched` were never
   outdated. After the build `tar_outdated()` is empty. From now on editing any
   other `inspect_*` value outdates `cfg_inspect` and the `eb_*` targets only
   (`tests/testthat/test-config-deps.R` and `test-eb-vetting.R`).

### Findings

- S1 and S2 are INDETERMINATE when no event with data is near the feature
  (`binom_tail()` returns NA for zero successes), though that case is answerable:
  no excess near the feature. This is plan 0014's code and was not changed (the
  plan fixes the checks); the owner can decide whether zero near events should
  be PASS.
- A FLAG on P is "the requirement is not met", not an eclipsing-binary sign:
  read E1 to E4 (`eb_outcome`) and the rule's class separately.
- FLAG on E1 and E2 for a smooth variable does not make it an eclipsing binary
  (plan 0014, "Criteria that proved unusable").

### Post-hoc note (2026-11-07, roborev 15315, 15322, 15321)

Added after the pre-registered sections; nothing above this heading was edited.

- Prediction 4 (roborev 15315 #1): as the review says, "only the new targets"
  could not hold, because `followup` and `glossary_examples` read `INSPECT`
  (see "Against the predictions", item 4, which already reports the seven
  outdated targets). The choice made: `INSPECT` stays a two-value list, now
  built in `config.R` (it was first built in `R/inspect.R`, which made every
  file of `R/` need `CONFIG` at source time, roborev 15321 #2). Their values did
  not change (`glossary/examples.json` is identical), so the seven targets
  rebuilt to the same output. The outdated set relative to the state before
  this plan is: `followup_tables`, `followup`, `followup_queries`,
  `followup_file`, `followup_queries_file`, `glossary_examples`,
  `glossary_examples_file`.
- Falsification (a), as the review (15315 #2) says, is self-contradictory as
  pre-registered ("equal-depth" with "alternating depths"). What was run is
  `tests/testthat/test-eb-vetting.R`, "a synthetic eclipsing binary FLAGs E1,
  E2 and E3; a box transit PASSES E1 to E4": one star at the fixed period 3.18 d
  (the period passed to the checks, not searched), V-shaped eclipses of 0.12 d
  that alternate in depth (2% and 1%) and an equal 1% V at phase 0.5. It FLAGs
  E1, E2 and E3 with `eb_outcome` FLAG; the 2000 ppm box transit of 0.08 d at the
  same period PASSes E1 to E4. So the two designs the review asks for were not
  run separately (half period for E1, true period for E2); one star at one
  period tripped all three, which is a weaker test than the review's and is
  stated as such. No threshold was changed to make it pass.
- Falsification (b): `tests/testthat/test-eb-vetting.R`, "editing an inspect
  threshold outdates the stage and nothing before it", flips `inspect_v_ratio`
  from 2 to 3 in a scratch copy of `config.R` after a `tar_make()`: `tar_outdated()`
  is then exactly `cfg_inspect` and the stage target, and empty before the
  edit. (`tests/testthat/test-config-deps.R` holds the sibling test for a search
  setting and the check that no function in `R/` reads `CONFIG`.)
- Reasons of multi-condition checks (roborev 15321 #1): the reason strings of S1,
  S2, S3, E2 and P2 named only the first condition, so
  `plans/eb_vetting_checks.csv` carried lines such as "secondary depth ... =
  16.33; FLAG when at least 3" next to a PASS (the second condition, the
  secondary against `secondary_frac` times the primary, had decided it). The
  reasons now name every condition. The outcomes did not change. The committed
  CSV is a pipeline output (target `eb_checks`, written by
  `scripts/record_eb_vetting.R`) and is regenerated by `tar_make()` and that
  script, not by hand; until then it still holds the old reason text.
- Glossary source string (roborev 15315 #3): the worked example now cites
  `inspect_rjup_max in config.R`, and the header comment of `R/inspect.R` says
  where the two values live.

### Note (2026-11-07): `scripts/record_eb_vetting.R` moved into the pipeline

Added after the sections above; nothing above was edited. The
`plans/eb_vetting_*.csv` files are now written by the target
`eb_vetting_tables` (`rec_eb_vetting_tables()`, `R/evidence_records.R`) and the
file targets `eb_out_checks`, `eb_out_stars`, `eb_out_summary` and
`eb_out_reproduction`; `eb_reproduction_ok` stops the run when the
reproduction of plan 0014 differs, after the table is written. Where the
previous note says the checks CSV is regenerated by `tar_make()` and that
script, it is now `tar_make()` alone.

## Note (2026-11-08): `scripts/render_plan_0023.R` moved into the pipeline

Added after the sections above; nothing above was edited. The tables and the three sentences of the results section are now written by the file target `plan_0023` (`render_plan_eb_vetting()`, `R/plan_render.R`) from the `eb_out_*` file targets. It replaces only the lines between the BEGIN/END table markers; a test checks that every other byte of the plan is written back unchanged.
