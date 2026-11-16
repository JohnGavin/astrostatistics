# 0035: quizzes on the FAQ facts, modelled on the micromort quizzes, every number and every distractor generated from the pipeline (GitHub issue: [#32](https://github.com/JohnGavin/astrostatistics/issues/32))

Written and committed before any code for it exists (first commit of branch `faq-quiz`, 2026-11-16, from the owner's
request in issue #32). This is a plan only: no code, no run, no build. The only reads were of this repository's files and
of the micromort project's files (read only, a different repository, nothing copied). Needs a review by a stronger model
before anything is built (issue #32).

**Charter limit (ISSUES.md #1, amendment 2026-11-14), unchanged.** The quiz tests a reader on what the FAQ page states
about the data. It computes nothing on TIC 4206066, runs no gate and freezes no forecast. The repository is to become
public: no personal data enters any file or request (the quiz makes no network request at all, see test 15).

## Dependency

The quiz reads the FAQ page's machinery (`faq/faq.yml`, `faq/values.json`, `DASHBOARD_STATIC_PAGES`, the `data-static`
branch of `mountRoute()`), all of which exist only in [PR #28](https://github.com/JohnGavin/astrostatistics/pull/28)
(branch `faq-page`, head bf10c4e). **The build waits for #28 to merge.** This branch was created from `origin/faq-page` so
that the plan can cite real lines; after #28 merges it takes `origin/main` (`git rebase --onto origin/main bf10c4e
faq-quiz`, which drops #28's commits whether #28 is merged or squashed; the commit list is checked before pushing). Plan
numbers: 0034 is on branch `test-hardening`; 0035 is this plan.

## Owner requirement and the rules that bind it

Issue #32: one or more quizzes testing the facts of the FAQ page, using micromort's quizzes as the model; every number from
the pipeline through the same single source as the FAQ; both dashboard builds; generated and tested by committed code;
plain-English explanations after each answer linking to the FAQ entry and the glossary. Project rules, each with the test
that holds it:

| Rule | How the plan holds it | Test |
|---|---|---|
| One home per value | every number in a stem, option, distractor or explanation is looked up in `faq/values.json`; none typed | 2, 9, 10 |
| Distractor rule has a config home | rule keys in `cfg_quiz` (`config.R`); none typed in R, yml, JS | 3, 11 |
| Reproducible, seeded only | committed tested code in new leaf targets; seed in config; no clock, no global RNG | 8 |
| Both builds, in step | one generated include read by both builds, as the FAQ and glossary are | 14, 16 |
| New code in new files, new leaf targets | see "Existing code touched" and test 17 | 17 |
| Link every technical term to the glossary | first use per stem and explanation is a glossary link | 12 |
| Three-outcome checks, exit 0/1/2/3 | `scripts/build_quiz.R --check` and `quiz_check` target | 13 |
| Red first | each test below names the input that turns it red | all |
| Dark mode | colours from the project's CSS variables, not hard-coded; the global post-render contrast check | 16 |
| Phone layout | out of scope (low priority per the owner, 2026-11-12) | none |

## What the micromort project has: the component audit (read only, 2026-11-16)

"A file named as the model is a component library: audit every component, give each a verdict, report what was skipped."
Files read in full or in the parts named: `R/quiz.R` (lines 1 to 1494 of 2267: pair generators, Shiny UI, summary and
detail pages, CSS, the start of `leaderboard_js`), `R/ranking_quiz.R`, `R/combined_quiz.R`, `data-raw/generate_quiz_csv.R`,
the head and function list of `vignettes/micromort-quiz.qmd` and `risk-ranking-quiz.qmd`, the head of `quiz_analytics.qmd`,
the test names of `test-quiz.R`, `test-ranking-quiz.R`, `test-combined-quiz.R`, and the sizes of the generated artefacts.
**Not read in detail** (skimmed by file size or heading only): `R/quiz.R` lines 1495 to 2267 (the rest of the leaderboard
and streak JavaScript and the chronic and ranking UI, same pattern as the part read), `chronic_quiz_shinylive.qmd`,
`ranking_quiz_shinylive.qmd`, `microlife-quiz.qmd`, `test-chronic-quiz.R` and the body of `quiz_shinylive.qmd` (1141
lines; its head and the `shinylive-r` chunk were checked). The format list below is complete for what was read; a format
that exists only in the unread part would be named in review.

### Formats that exist there

1. **Pairwise "which is riskier"** (`quiz_pairs`, `chronic_quiz_pairs`, `geography_quiz_pairs`): two items, pick the larger.
   Pairs come from `combn` of all items, filtered by a ratio window (1.1 to 2.0; 1.5 to 10 when a difficulty is asked),
   tercile difficulty (`assign_difficulty`: low ratio is hard), cross-category pairs first, each item at most 3 times,
   mirrored pairs removed, at most 50 pairs, seeded shuffle. Answer is `a` or `b` by comparison. Scored one point,
   feedback is correct/wrong/neutral colouring plus an explanation card (both values, the ratio, a description and a
   "Learn more" link of each item).
2. **Ranking** (`ranking_quiz_questions`, `kendall_tau_score`): 2 to 4 items to put in order; items drawn from tagged pools,
   at least a 1.1 ratio between neighbours (rejects near-ties), up to 50 draws per question with an early stop at a spread
   of 5, difficulty by terciles of the spread. Scoring is the number of concordant pairs out of k(k-1)/2 (partial credit).
3. **Combined** (`combined_quiz_pairs`): two quantities in different units compared after conversion to a common unit by a
   typed constant (`MICROMORT_TO_MICROLIFE = 0.7`) over a time window; ratio window 1.1 to 10; each item at most twice;
   the explanation sentence is assembled with `paste0` and `round()` of the numbers.
4. **How they are generated and delivered:** an R function produces a table; `data-raw/generate_quiz_csv.R` writes it with
   seed 42 to `inst/extdata/vignettes/*.csv` ("Paste into vignettes/quiz_shinylive.qmd between textConnection() quotes" is a
   manual step in that script); the plain-JS vignette reads a `<script id="quiz-data">` JSON block that a pipeline target
   writes (`vig_quiz_json_script`; the JSON file is 94 kB for 50 pairs); the Shinylive vignettes carry a copy of the R code
   (the vignette is 1141 lines).
5. **Rendering:** two paths. Plain JavaScript (`micromort-quiz.qmd`, `risk-ranking-quiz.qmd`: state object, `loadData`,
   `render` per phase, drag-and-drop ranking with SortableJS loaded from a CDN, a QR code from a CDN) and Shinylive
   (WebAssembly R: `quiz_shinylive.qmd`, `ranking_quiz_shinylive.qmd`). Measured here, read only: `quiz_shinylive_files` is
   60 MB and `ranking_quiz_shinylive_files` 59 MB, against 132 kB for the plain-JS `quiz.html`.
6. **Tests:** schema and columns, ratio bounds, answer in `{a, b}`, positive values, per-item cap, seed reproducibility,
   no mirrored pair, difficulty bins roughly equal, Kendall tau on fixtures (perfect, reversed, one swap, k = 2, 3, 4),
   ranking structure (sequential ranks, no duplicates within or across questions, ties rejected), CSV schema and types,
   regression cases for conversion rules, and a "shinylive code is in sync with R/quiz.R" test that greps for strings.

### Verdict per component

| Component (micromort) | Verdict | Reason and what this plan does |
|---|---|---|
| `quiz_pairs` pairwise generator, ratio window, per-item cap, mirrored-pair removal | **adapt** | becomes format `pair_larger`, one generic generator over any (table, column) of `values.json` instead of three near-copies (`quiz_pairs`, `chronic_quiz_pairs`, `geography_quiz_pairs`) |
| `assign_difficulty` (terciles; collapses to "mixed" when breaks tie) | **adapt** | same terciles; the collapse is reported as `unrated`, not a silent "mixed" (tested) |
| `chronic_quiz_pairs`, `geography_quiz_pairs`, `format_activity_name` | **not applicable** | same algorithm on other data / a micromort display helper |
| `kendall_tau_score` and `ranking_quiz_questions` (adjacent-ratio rule, spread, partial credit) | **adapt** | format `rank`, over sectors by length, orbits or cadence; scorer re-implemented in R and in JS and cross-tested (test 7) |
| `ranking_tag_mapping` (tags) | **adapt** | tags become the FAQ entry ids, so a round can be filtered by topic |
| `combined_quiz_pairs` (cross-unit conversion) | **deferred** (own idea, v2) | the analogue here is BTJD to calendar date through the offset (owner question 4); its typed constant and `paste0` explanation text are not reused |
| `generate_quiz_csv.R`, `export_combined_quiz_csv`, committed CSV with a hash | **adapt** | the generation is a target and the committed copy `quiz/quiz.json` is written by it; the "paste by hand" step is exactly what the owner's ingestion rule forbids |
| `launch_quiz`, `quiz_ui`, `quiz_server` (Shiny state machine: instructions, question, summary, detail) | **adapt the phases, not Shiny** | the four phases are kept as a small JS state machine (`quiz-core.js`) |
| `question_ui` reveal and feedback (correct/wrong/neutral, explanation card, tooltips, "Learn more") | **adapt** | feedback states kept; explanation links go to the FAQ entry and the glossary, not external pages |
| `results_summary_ui` score and "random guessing" baseline | **adapt** | baseline is derived per question from its option count (one over the number of options), not typed |
| `quiz_result_phrase` (score bands, Wikipedia links about cognitive bias) | **not applicable** | about a different subject; a neutral band text lives in `quiz.yml`, band edges in `cfg_quiz` |
| `results_detail_ui` per-question table | **adapt** | kept as a review table; its "Typical %" column (`~75% answer correctly`, invented by a ratio rule) is dropped: it is a typed number with no source |
| `quiz_encouragement_lines` | **not applicable** | tone |
| `leaderboard_js`, `submitScore`, `getPercentile`, Google Form and Sheet URLs | **not applicable** | posts to and reads from third-party services; the project is to be public and takes no such data; the quiz makes no network request |
| `streak_js`, `localStorage` history, `quiz_analytics.qmd`, calibration scatter and confidence ratings | **deferred** | local-only parts could follow; the analytics page reads the leaderboard (not applicable). Owner question 9 |
| `quiz_css` (hard-coded hex colours, dark button backgrounds) | **not applicable** | would fail the dark-mode contrast check in one theme; styling uses the project's CSS variables (`dashboard/css/dashboard.css`) |
| `micromort-quiz.qmd` plain-JS design: JSON in a `<script id="quiz-data">`, `S` state object, `render` per phase, `escHtml`, `safeHref` | **use (the design), re-written** | this is the closest template; the data-in-a-script-block pattern is exactly what the artifact reads (below) |
| `risk-ranking-quiz.qmd` SortableJS drag-and-drop from a CDN; QR code from a CDN | **not applicable as written** | third-party code fetched at run time (external-code rule; offline use); ranking is done with move-up and move-down buttons in our own JS (owner question 5) |
| `quiz_shinylive.qmd`, `ranking_quiz_shinylive.qmd`, `chronic_quiz_shinylive.qmd` | **not applicable** | see "Plain JavaScript or Shinylive" |
| Share button (clipboard text with a URL) | **not applicable** | typed URL and text; no sharing feature requested |
| Open Graph and Twitter card front matter | **not applicable** | not requested |
| Tests: structure, bounds, cap, seed, no mirrors, difficulty bins, tau fixtures, CSV schema | **adapt** | tests 3 to 8, each with its red input |
| Test "shinylive code is in sync" (greps for strings in two copies) | **not applicable, replaced** | a grep for a string cannot see drift; there is no second copy of the generator here, and the one thing that exists twice (the tau scorer, R and JS) is cross-tested on shared fixtures (test 7) |

## Plain JavaScript or Shinylive: recommendation

**Recommend a small static JavaScript quiz that reads generated JSON.** Reasons, in order of weight:

1. **The artifact cannot see it.** The artifact build copies only the raw-HTML blocks of a page (plan 0033: `qmd_html_blocks(qmd_expand(<page>.qmd))`).
   A `{shinylive-r}` chunk is not a raw-HTML block, so the second build would carry nothing, or need a second path. A
   `<script type="application/json">` block inside the include is a raw-HTML block, so both builds carry it by construction.
2. **One home.** Shinylive runs R in the browser, which means the question generator would run client side on data it must
   load: a second route from data to numbers, to be kept equal to the pipeline's. Static JSON generated by the targets has
   one route.
3. **Weight.** Measured on the micromort repository (read only): 60 MB per Shinylive quiz against 132 kB for the plain-JS
   quiz page. The artifact is 42.0 MB today (0033 dated note, nearly all data), so one Shinylive quiz would more than double
   it, and a service worker (`shinylive-sw.js`) and WebAssembly need a hosting origin that supports them, which the single-page
   artifact folder has not been shown to do.
4. **Nothing needs R at run time.** Questions, options, correct answers and explanations are all computable before the page
   is built; the browser only shows, scores and keeps a count.

What Shinylive would buy (the same R code in the browser) is not needed, because the R code runs in the pipeline.

## Design

```
faq/values.json ─┐
glossary/terms.yml ├─► quiz_* targets (R/faq_quiz.R, cfg_quiz) ─► quiz/quiz.json (committed, the target's copy)
faq/faq.yml ─────┤                    ▲                                   │
quiz/quiz.yml ───┘      seed, rule keys: cfg_quiz (config.R)              ▼
 (templates: words, no digits)                                   scripts/build_quiz.R ─► dashboard/_quiz.md
                                                                    (one ```{=html} block: JSON in a script tag + mount div)
dashboard/quiz.qmd = front matter + {{< include _quiz.md >}}  ──► site: quarto render   artifact: qmd_expand
dashboard/lib/quiz-core.js (pure: scoring, rounds, state)  dashboard/lib/quiz.js (DOM)  loaded as glossary-page.js is
```

### Inputs and why they are files, not upstream targets (open question 2)

The `quiz_*` targets read three **committed files** through `format = "file"` targets (`quiz_values_in` on `faq/values.json`,
`quiz_glossary_in` on `glossary/terms.yml`, `quiz_words_in` on `quiz/quiz.yml` and `faq/faq.yml`), not the `faq_values`
target. Reason: `faq_values` has upstream targets that touch data and the network (`faq_held` reads `cadences`,
`faq_star_sectors` reads `other_sectors`, `faq_orbit_attempt` has an always cue). A quiz target downstream of them would
make `tar_outdated()` and `tar_make()` reach those, which is the risk plan 0033 spent a gate on. Reading the committed file
gives the same single source (the page and the quiz cannot disagree: both read the same bytes), needs no store to build,
and cannot download anything. The chain stays automatic: new data, `tar_make()`, `faq/values.json` rewrites, the file
target sees a new hash, `quiz/quiz.json` rewrites, `build_quiz.R`, both builds. A stale `values.json` is the FAQ's own
concern (`build_faq.R --check --store`); the quiz records the hash of the `values.json` it was built from in `quiz/quiz.json`
and `build_quiz.R --check` reports exit 1 when that hash differs from the file now.

### `quiz/quiz.yml`: the only hand-written text

Templates, not questions. Each template is one question family: `id`, `format`, `faq_entry` (an id that exists in
`faq/faq.yml`), `glossary_terms` (ids that exist in `terms.yml`), a `source` (a table and column of `values.json`, or a
scalar), a `stem` with `{{column}}` placeholders filled from the row, an `explanation` with placeholders and the
required links, and `distractor_rule` (a key into `cfg_quiz`, never a number). Typed in the words: no digit, no spelled
quantity, no sector number (a stem says "sector {{sector}}", filled per row). A new sector adds rows to `values.json` and
so new questions, with no yml edit.

### Question families (v1), by FAQ entry

| Format | Family | Source in `values.json` | Correct answer | Distractors (rule key) |
|---|---|---|---|---|
| `pair_larger` | which of two sectors is longer; has more orbits; has the longer orbit | `tables.sectors` columns `length_d`, `n_orbits`, `orbit_len_d` | comparison of the two cells | none (binary); ties and ratios outside the window are excluded |
| `mc_number` | how long was sector S; how many orbits; how long is its orbit | `tables.sectors` | the cell | `neighbours` (real values of other rows), `scales` (the true value times each factor of `quiz_scale_factors`), both from config; for integers `int_offsets` |
| `mc_number` | how many sectors are completed, in progress, scheduled, listed | `scalars.sectors_*` | the scalar | `int_offsets` around the value (no neighbour rows exist) |
| `mc_number` | the cadence of sector S; the typical points per light curve; the longest gap | `tables.cadence`, `held_points`, `gaps` | the cell | `scales` (a one-row table has no neighbours; the rule reports that and uses scales only) |
| `mc_number` | the Julian date of BTJD zero, as a calendar date | `scalars.btjd_offset_date` | the scalar | `date_offsets_d`, whole-day offsets from config |
| `tf_membership` | was the example star observed in sector S | `lists.star_sectors` against `tables.sectors` | in the list or not | the false cases are sectors in the table and not in the list |
| `rank` | put 3 sectors in order of length, of orbits, of cadence | `tables.sectors`, `tables.cadence` | order by the cell, descending | none; tie and near-tie rule `quiz_min_item_ratio` |
| `mc_term` | which describes the term T (a term the FAQ links) | `glossary/terms.yml` `short` of the term, restricted to the ids the FAQ links | the term's own `short` | `short` texts of other FAQ-linked terms |

Not asked, with reasons: nothing from `tables.checks` (those are findings, one currently FAIL on a real fact about the
mission table, and a quiz must not turn a finding into a "correct answer"); no question whose answer is a value the FAQ
itself says is "not available" or "not determined" (such a cell is skipped and the skip counted and shown in the
`--check` output).

### Questions, options and feedback (the JSON)

`quiz/quiz.json` holds `rounds` (seeded, pre-built: `quiz_rounds` rounds of `quiz_questions_per_round` questions, a mix of
formats and difficulty tiers), `questions` and the provenance stamp (hash of `values.json`, hash of `quiz.yml`, seed). A
question has: `id` (content-derived, `<template>-<row key>`), `format`, `difficulty` (`easy`/`medium`/`hard`/`unrated`),
`stem_html`, `options` (each with `id`, `shown`, `correct`, and for a number `provenance`: the table, row key and column it
was read from, or the rule that made a distractor and the real value it started from), `explanation_html` (placeholders
filled; the FAQ link and the glossary links as anchors), `faq_entry`, `glossary_terms`, `n_options`. Option order is fixed by
the seed at generation. The explanation states the correct value, each distractor's origin when it is a real value of
another row ("that is sector T's length"), and never a rounded restatement typed by hand.

### Scoring and feedback (JS, `quiz-core.js`, pure functions)

`pair_larger` and `mc_*`, `tf_membership`: one point if the chosen option is the correct one, none otherwise; skipped is
none (micromort's rule, kept). `rank`: the number of concordant pairs out of k(k-1)/2 (Kendall tau as a pair count), the
partial credit micromort gives. Round score is the sum over the maximum, with a baseline of the sum of one over `n_options`
for single-answer questions (the chance of guessing), labelled. Feedback colours come from CSS variables with a symbol and
a word as well (not colour alone). After an answer the explanation appears with: the FAQ link (text is the FAQ entry's
question), the glossary links, and the real value of every option. A round ends on a summary and a review table (question,
your answer, correct answer, points); "next round" moves to the next pre-built round (the index is held in the page's
memory and wraps), so there is no client-side randomness. No score leaves the page.

### Seeded randomness and the seed's home

`cfg_quiz$quiz_seed`. Generation draws from a local stream (`withr::with_seed`, in the nix environment's package list in
`default.R`, line 62), so it neither reads nor changes the caller's `.Random.seed` (micromort's `set.seed()` at the top of each
generator does both; test 8 has the red case). Every shuffle (options, round membership, mix of tiers) is inside one seeded
call per template, so adding rows to one family does not reorder another family's questions.

### Rules held in `cfg_quiz` (the home of every distractor and round rule)

`quiz_seed`, `quiz_n_options`, `quiz_scale_factors`, `quiz_int_offsets`, `quiz_date_offsets_d`, `quiz_min_distractor_gap`
(the minimum relative gap between any two options after the display rounding), `quiz_pair_ratio_min`, `quiz_pair_ratio_max`,
`quiz_min_item_ratio`, `quiz_max_uses_per_item`, `quiz_items_per_rank`, `quiz_questions_per_round`, `quiz_rounds`,
`quiz_difficulty_probs` (the tercile edges), `quiz_band_edges` (result band edges). Added in `config.R` as a `quiz` stage in
`CONFIG_STAGES` (`test-config-deps.R` enforces the stage names, as 0033 did for `faq`), with `cfg_quiz` a leaf target.
Numbers whose meaning is a setting are in `config.R`; **none is typed in `R/faq_quiz.R`, `quiz.yml` or the JavaScript**
(tests 9, 11). Display formatting of numbers reuses the FAQ's `shown` strings from `values.json`; a distractor is formatted
by the same renderer so a distractor can never look more or less precise than the truth.

### Both builds (the same include, as the glossary and FAQ)

- `scripts/build_quiz.R` writes `dashboard/_quiz.md` (generated, "Do not edit" header) from `quiz/quiz.json`: a heading, one
  paragraph of plain-English instructions (no number), a mount `<div id="quiz-app">`, a `<script type="application/json"
  id="quiz-data">` block and the two script tags. `scripts/build_dashboard.R` and `scripts/build_dashboard_artifact.R` run
  it first, as they run `build_faq.R`.
- `dashboard/quiz.qmd`: front matter and the include only. A pill `Quiz` is added to `dashboard/_nav.html` after FAQ.
- Artifact: `quiz` joins `DASHBOARD_STATIC_PAGES` (the constant 0033 introduced, `R/dashboard_artifact.R:64`), so the section
  is written with `data-static` and `mountRoute()` (`dashboard/lib/artifact.js:76`) returns early for it. The quiz needs
  JavaScript, so `quiz.js` is loaded once for the page like `glossary-page.js` (`R/dashboard_artifact.R:505`) and mounts itself on
  `#quiz-app`; it holds no route logic. The `artifact_problems()` typed-number scan exempts `quiz` **by name with a reason**
  (generated values; its sources are scanned instead, tests 9 and 10), exactly as for `faq`; a chart page still fails.
  `artifact_term_usage()` reads `quiz.qmd` expanded, so the quiz's glossary links count as uses and the popup data includes them.
- The id `quiz-data` and every id in the block must survive the artifact's id rewriting (test 14 compares the blocks after
  rewriting; if the rewrite renames it, the mount reads it by a `data-` attribute instead, decided at implementation).
- Dark mode: `dashboard/css/quiz.css` (new) uses the project's CSS variables; the site's post-render contrast check runs on
  it, and the artifact's browser check (which already has a contrast probe) gets the quiz row.

## Existing code touched (the smallest set), and how the plan proves it

Allowed edits, none of which a built target calls: `R/dashboard_artifact.R` (the static-page constant gains `quiz`, the
exemption list gains `quiz` with its reason, `artifact_term_usage()` reads `quiz.qmd`), `R/dashboard_checks.R` (the page
constant), `dashboard/_nav.html`, `dashboard/tests/artifact.test.mjs`, `scripts/check_artifact_browser.mjs`,
`plans/artifact_browser_check.csv`, `scripts/build_dashboard.R`, `scripts/build_dashboard_artifact.R`,
`glossary/terms.yml` only if the term scan finds a term the quiz uses and the glossary lacks (rebuilds the glossary outputs
only, stated in the dated note), and the tests. `config.R`: additions only (the `quiz` stage and `CFG_QUIZ`); targets read
`config.R`, so test 17 is the gate. `_targets.R`: the new `cfg_quiz` and `quiz_*` targets only.

**Protected files are not edited:** `R/fetch.R`, `R/bin.R`, `R/confirm.R`, `R/confirm_fresh.R`, `R/signal_b.R`,
`R/forecast*.R`, `plans/forecast_s110.sha256`. Verified at the end by `git diff origin/main --stat -- <that list>` being
empty and `shasum -c plans/forecast_s110.sha256` passing. New code lives in new files only: `R/faq_quiz.R`, `quiz/`,
`scripts/build_quiz.R`, `dashboard/quiz.qmd`, `dashboard/_quiz.md` (generated), `dashboard/lib/quiz-core.js`,
`dashboard/lib/quiz.js`, `dashboard/css/quiz.css`, tests.

**Proof that only new targets become outdated (test 17).** On a copy-on-write clone of the main checkout's store made with
`cp -cRp` (never a symlink; the same safe-deletion size and age checks and `git check-ignore` as 0033's step 2; main is
only read; no other store is cloned): (1) with the post-#28 code and before any quiz addition, record
`targets::tar_outdated()` as the baseline (`quiz/outdated_baseline.txt`); (2) after the quiz targets and `cfg_quiz` exist,
record it again; (3) the set difference after minus baseline must be only `cfg_quiz`, `quiz_*` and cheap `cfg_*` targets
(one that reads only `CONFIG`); anything else stops INDETERMINATE with the names and asks the owner; (4) only then
`tar_make(names = tidyselect::starts_with("quiz"))`. Because the inputs are file targets, nothing upstream of a quiz target
is a data target, so the gate has nothing to say about `cadences`, `manifest` or `other_sectors`. Always-cue targets that
show as outdated by design are excluded **by name** (`forecast_history_code`, `forecast_db`, `faq_orbit_attempt`,
`faq_orbit_file`), never by pattern.

## Tests (written first; each seen red, the red run recorded in the dated note)

0033's deviation 1 (code and tests written together, red runs planted afterwards) is not repeated: each test file is
committed and run red against a stub before the code it tests exists. Fixtures are small committed `values.json`-shaped
files (a sectors table with a tie, a one-row held table, a table with `not available` cells) and one planted-fault copy
each. Three outcomes everywhere a check can fail to decide.

1. **Inputs.** `quiz_read_inputs()` reads the three files. Red: a `values.json` with its tables emptied returns INDETERMINATE
   with the reason, not a bank of zero questions that "passes"; unreadable `terms.yml`, a `quiz.yml` template naming a
   `faq_entry` or glossary id that does not exist, each abort naming the id.
2. **Every number is looked up.** For every option and every number in a stem or explanation, the bank's `provenance` is
   recomputed by an independent lookup in `values.json` (a second, simple implementation) and the shown string compared. Red:
   a bank in which one correct option's shown value was typed over (`109` replaced by `110`) fails; a distractor with no
   recorded origin fails.
3. **Distractors.** For each rule key: the option count equals `quiz_n_options`; every shown string is distinct after
   display rounding and the gap between any two exceeds `quiz_min_distractor_gap`; none equals the truth; integers stay
   integers, non-negative quantities stay non-negative; a family with too few real neighbours falls back to scales and the
   fallback is reported; if even that cannot produce enough distinct options the question is skipped with the reason
   (INDETERMINATE for that family), never short. Red: a scale factor of 1 (distractor equals truth) fails; a factor of
   1.0001 that rounds to the same shown string fails; a one-row table with a neighbour-only rule is skipped, not padded.
4. **Exactly one correct answer, and it is right.** An independent recomputation (compare, sort, membership) agrees with the
   marked option; a `pair_larger` question with equal cells never exists. Red: a fixture with two sectors of the same
   length, and a stub generator that does not drop ties, fails; a `tf_membership` whose false sector is in the list fails.
5. **Pair, MC and difficulty generation (micromort's tests, adapted).** Ratio bounds from config; per-item cap
   (`quiz_max_uses_per_item`); no mirrored pair; tercile bins roughly equal; a tied set of ratios gives `unrated`, not
   `mixed`; a different seed gives a different order, the same seed the same. Red: a pair of ratio 1.0; a mirrored pair; a
   cap of 4 uses; a stub that returns the legacy label "mixed" on tied breaks.
6. **Ranking.** Correct rank is descending by the cell; no adjacent ratio below `quiz_min_item_ratio`; no item twice in or
   across questions; `quiz_items_per_rank` respected. Red: the tie fixture.
7. **The tau scorer exists twice, so it is cross-tested.** R `quiz_tau()` writes a fixture (perfect, reversed, one swap, k of
   2, 3 and 4, a mis-sized input) to `tests/fixtures/quiz_tau.json`; the Node test reads it and checks `quiz-core.js`; the R
   test regenerates the fixture and fails when the committed copy differs (staleness). Invalid input aborts in both. Red: a
   JS scorer that counts k(k-1)/2 - 1 pairs; an R scorer that accepts a non-permutation.
8. **Determinism and RNG hygiene.** Two builds from the same inputs give byte-identical `quiz/quiz.json`; the caller's
   `.Random.seed` is identical before and after generation; setting a global seed before the call does not change the
   output. Red: a generator using `sample()` unseeded (two builds differ); one calling `set.seed()` globally (the seed state
   test fails); a `Sys.time()` stamp in the JSON.
9. **No hand-typed numbers in the words or the front end.** `quiz/quiz.yml`, `dashboard/quiz.qmd`,
   `dashboard/lib/quiz-core.js`, `dashboard/lib/quiz.js`, `dashboard/css/quiz.css` and `R/faq_quiz.R` are scanned for digits
   and spelled quantities outside an allow-list whose every entry has a reason (an entry with none fails the build). Reuses
   `find_typed_numbers_qmd()` and `find_typed_numbers_js()` (`R/dashboard_checks.R`) and the YAML sibling from 0033. Red:
   "ten questions" and `10` typed in `quiz.yml`; a sentence with a digit in `quiz.js`.
10. **A home value never appears as a literal elsewhere** (owner rule: the build must fail). Every scalar `shown` string
    and every table-cell string of `values.json` of at least a stated length is searched as a whole token in the hand-written
    files above and in `R/faq_quiz.R`, outside a reasoned allow-list. The scan **refuses to certify** when it collected fewer
    values than a stated minimum (an empty `values.json` cannot pass). Red: `2,457,000` planted in `quiz.yml`; the sector
    count planted in the JS; an empty values file gives exit 3, not 0. Falsification recorded with the result (the
    verification rule: emptying the value list makes the scan fail).
11. **Settings are in config.** No setting literal (option count, scale factor, window, cap, seed) in `R/faq_quiz.R`
    (the 0030 settings test applied to the new file); `cfg_quiz` keys equal `CONFIG_STAGES$quiz`. Red: `n_options <- 4`
    typed in the file.
12. **Links.** Every explanation holds a link to its FAQ entry (the question text exists in `faq.yml`) and at least one
    glossary link to an id in `terms.yml`; the first occurrence of each glossary term (the per-term match strings of 0033
    test 8, reusing its scan function if its signature allows, else a sibling) in a stem and in an explanation is a link;
    every linked id exists; the term list is read with a minimum count. Red: an explanation with no FAQ link; a link to a
    missing id; "cadence" unlinked on first use.
13. **`scripts/build_quiz.R --check` has three outcomes and exit codes 0/1/2/3.** 0: `_quiz.md` and `quiz/quiz.json` are
    byte-identical to the build and the recorded source hashes equal the files now; 1: stale (one word of `quiz.yml`, or
    `values.json` changed since the bank was built), naming the newer file; 2: usage; 3: INDETERMINATE (a missing or
    unreadable input), never 0. Red: one word edited without a rebuild exits 1; a deleted `values.json` exits 3; an unknown
    argument exits 2.
14. **Both builds carry the same quiz (0033's test 12, kept to its plan).** The raw-HTML block of the artifact's `quiz`
    section, after id rewriting, equals the block of `_quiz.md` byte for byte; the rendered `quiz.html` carries the same
    JSON text; the nav pill is in both; `artifact_problems()` passes the quiz section and still fails a digit in a chart page
    and an exemption entry with no reason; `artifact_link_problems` passes the links to `faq` and `glossary`. A Node test
    drives `mountRoute()` for `quiz` and asserts it calls neither `mountPage` nor `renderDetails`. Red: an artifact built from
    a stale `_quiz.md`; the pill removed; the old `mountRoute()` (the "star list could not be read" error).
15. **Behaviour in a rendering engine, both builds.** `check_artifact_browser.mjs` (plus a row in
    `plans/artifact_browser_check.csv`, and the same probe on the site page) answers one question of each format by real
    clicks, checks that the correct and wrong states are shown by symbol and word, that the explanation carries the FAQ and
    glossary links, that the round summary appears, that there is no horizontal scroll, no console error, and **no network
    request other than to the page's own origin**. Contrast is measured on the **feedback states** by forcing each state in
    a scratch copy of the page (not the shipped file), in light and dark. Red: an `fetch()` to an external URL added to a
    scratch copy fails the network probe; a scratch CSS with a low-contrast wrong state fails the contrast probe (a screenshot
    of the resting state would not have seen it).
16. **JS logic (pure module).** `node --test dashboard/tests/quiz.test.mjs`: scoring of each format, skipped is zero, the
    round summary and baseline from `n_options`, round index wraps, no `Math.random`. Red: credit for a skipped question;
    a baseline typed as one half; a `Math.random()` call (grep test on `quiz-core.js` and `quiz.js`).
17. **Nothing else outdated, and protected files untouched.** The store-clone set difference above, with the exclusions
    named; `git diff origin/main --stat` over the protected list empty; the forecast hash verifies. Red: in a scratch copy
    of the project (never in the worktree) a one-character edit to `R/fetch.R` makes `fetched` appear in the difference,
    proving the check can see it (0033 tested this only on fixtures; here it is run live); an always-cue target missing from
    the exclusion list shows in the difference.
18. **Growth and thin data.** A fixture with one more sector gives more questions and **no edit to `quiz.yml`**; a fixture
    with only two sectors gives no `rank` question and says so (INDETERMINATE for that family) instead of failing or padding.

The existing glossary, FAQ, dashboard-checks, artifact and two-builds-cost tests stay green; where one lists pages or terms
(the page list, seed terms) the change is one line and stated in the note.

## Order of work (after #28 merges and this branch takes `origin/main`)

1. Tests 1 to 8 and 11 red against stubs; then `R/faq_quiz.R`, `cfg_quiz` and `CONFIG_STAGES$quiz`; record the red runs.
2. Targets (`cfg_quiz`, the three file targets, `quiz_bank`, `quiz_check`, `quiz_bank_file`); the store clone, baseline and
   gate (test 17); only if the gate passes, `tar_make(names = starts_with("quiz"))`; write `quiz/quiz.json`.
3. `quiz/quiz.yml`; run tests 9, 10, 12; add any missing glossary term the scan lists.
4. `scripts/build_quiz.R` (`--check`), `quiz.qmd`, `quiz-core.js`, `quiz.js`, `quiz.css`, the nav pill, the artifact edits;
   tests 13, 14, 16.
5. Build both dashboards; run the browser check on both (test 15) and the post-render contrast check; confirm the same
   questions appear in both.
6. Cost: record seconds and bytes of the `quiz`, `dashboard` and `dashboard-artifact` stages in `plans/run_log.csv`; update
   the two-builds cost report (`DASHBOARD_COST` file patterns gain `^R/faq_quiz\.R$`, `^scripts/build_quiz\.R$`, `^quiz/`,
   `^tests/testthat/test-quiz`, `^dashboard/lib/quiz`, `^dashboard/css/quiz`, `^dashboard/tests/quiz`).

One branch, one pull request (separate commits), opened after #28 merges; the agent opens none and merges none.

## Cost of the second build (an estimate now, measured at step 6)

Nothing here is measured yet; the figures are estimates from the micromort measurements and from 0033's dated note.

- **Generation (once, shared):** the `quiz_*` targets read three small files; an estimated second or two of R time, run only
  when an input changes. No data read, no network.
- **Site:** one more `.qmd` in a ten-page render (5.6 s and 2,018,381 bytes at 0033's note): an estimated half second and
  the page's weight, which is the JSON plus the two scripts and one stylesheet. The micromort plain-JS page is 132 kB for 94
  kB of JSON (50 pairs); this bank is estimated at the same order, under about 150 kB for the page.
- **Artifact:** the same bytes once more inside the single page (the JSON appears in each build, so the second build's
  bytes cost is the quiz's own size, not a multiple), an estimated second of build time, and, the real cost, more browser
  check rows: the artifact's checks took 181.9 s in 0033's note and are the long part; each added probe is estimated at
  seconds, so an estimated 10 to 30 s more. A Shinylive alternative would add about 60 MB to each build (measured on
  micromort) and is not recommended.
- The owner asked for the second build's cost to be tracked: step 6 puts measured values in `plans/run_log.csv` and the
  two-builds cost report, and the dated note quotes them next to the estimates above.

## What updates automatically when new data arrives

New data in a registered held table, `tar_make()`, `faq/values.json` rewrites, the `quiz_values_in` file target sees a new
hash, `quiz/quiz.json` rewrites, `build_quiz.R`, both builds. By family: a new sector adds `mc_number`, `pair_larger` and
`rank` questions with no yml edit; the sector counts and the example star's list change their questions' answers and
distractors when MIT's table or `other_sectors` change; held-data questions follow the held table. Not automatic, by design:
the question templates, the explanation words, the glossary terms and the allow-lists. A scheduled `tar_make()` is not part of
this plan.

## Out of scope

- Any analysis of signal B, any gate, any new cutoff; Sector 110's field coverage.
- The BTJD-to-date conversion question, local history, streaks, confidence ratings and an analytics page (deferred, owner
  questions 4 and 9); any leaderboard or score upload (not applicable).
- Phone-width layout.
- A scheduled refresh.
- Editing any protected file, the FAQ's own code beyond the artifact constants named above, or the frozen forecast.

## Limits

- The held-data questions are about one held sector today (Sector 98's table), so those families have few neighbours and
  rely on scale distractors; the plan says so rather than inventing sectors.
- A quiz question is only as right as `values.json`; the quiz inherits the FAQ's checks and adds its own (tests 2 and 4:
  a second implementation of each answer), not an independent source of facts.
- The mission's orbit-number check currently FAILs on a real fact (0033's note); no quiz question uses it.
- Gap and spread statistics describe a sample of the sector, and a stem that asks about them says "among the held stars".

## Open questions for the owner

1. **Plain JavaScript or Shinylive?** Recommended: plain JavaScript reading generated JSON (reasons above: the artifact cannot
   see a Shinylive chunk, one route from data to numbers, about 60 MB per Shinylive quiz against about 130 kB).
2. **Quiz inputs: the committed `faq/values.json` (file targets) or the `faq_values` target?** Recommended: the committed
   file, so no quiz target can reach a data or network target and the page and quiz read the same bytes.
3. **Order of questions: pre-built seeded rounds in the JSON, or a client-side shuffle on each play?** Recommended: pre-built
   seeded rounds (the owner's rule allows seeded randomness only; a browser shuffle would be unseeded).
4. **Which formats in v1?** Recommended: `pair_larger`, `mc_number`, `tf_membership`, `rank`, `mc_term`; defer the BTJD-to-date
   conversion question (micromort's combined format) to a follow-up.
5. **Ranking input: move-up and move-down buttons, or drag and drop?** Recommended: buttons (keyboard accessible, no CDN code).
6. **One Quiz page with a selector for the format, or one page per format?** Recommended: one page, one nav pill, a round
   mixes formats, with a topic filter by FAQ entry.
7. **Link target in an explanation: the FAQ page with the entry's question as the link text, or a deep link to the entry?**
   Recommended: the page with the question as text in v1 (0033 dropped per-entry anchors because the artifact reads a
   fragment as a page name); deep links as a follow-up.
8. **May the quiz ask about the "checks" table?** Recommended: no (they are findings, one is a FAIL about the mission table).
9. **Local history and streaks (browser storage only, no upload) in v1?** Recommended: not in v1; revisit after the quiz is
   used.
10. **One pull request after #28 merges, with the plan and the build as separate commits?** Recommended: yes.

## Review

Not yet reviewed. Issue #32 asks for a review by a stronger model before building.

## Dated notes

Nothing above this heading is edited except by a dated revision section. Each note is dated and only appended.
