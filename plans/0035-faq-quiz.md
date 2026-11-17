# 0035: quizzes on the FAQ facts, modelled on the micromort quizzes, every number and every distractor generated from the pipeline (GitHub issue: [#32](https://github.com/JohnGavin/astrostatistics/issues/32))

Written and committed before any code for it exists (first commit of branch `faq-quiz`, 2026-11-16, from the owner's
request in issue #32). This is a plan only: no code, no run, no build. The only reads were of this repository's files and
of the micromort project's files (read only, a different repository, nothing copied). Needs a review by a stronger model
before anything is built (issue #32).

**Charter limit (ISSUES.md #1, amendment 2026-11-14), unchanged.** The quiz tests a reader on what the FAQ page states
about the data. It computes nothing on TIC 4206066, runs no gate and freezes no forecast. The repository is to become
public: no personal data enters any file or request (the quiz makes no network request at all, see test 16).

## Dependency

The quiz reads the FAQ page's machinery (`faq/faq.yml`, `faq/values.json`, `DASHBOARD_STATIC_PAGES`, the `data-static`
branch of `mountRoute()`), all of which exist only in [PR #28](https://github.com/JohnGavin/astrostatistics/pull/28)
(branch `faq-page`, head bf10c4e). **PR #28 merged to `origin/main` as 4617db3 (squash) on 2026-11-16, so the wait is over.**
This branch was created from `origin/faq-page` so that the plan could cite real lines; it has now taken `git merge
origin/main` (merge commit 4e7e378; a merge, not a rebase: a rebase rewrites the pushed branch and needs a force-push, which
is not allowed). Conflicts in `README.md`, `faq/outdated_baseline.txt` and `tests/testthat/_snaps/config-deps.md` (the
pre-squash FAQ commits against the squash) were resolved to `origin/main`'s version; `git diff --no-ext-diff --stat
origin/main HEAD` then listed only `plans/0035-faq-quiz.md`, which is the check required before the first build commit. The
main checkout's store is behind `origin/main` (a moving number, not typed here); that matters for the store clone below.
Plan numbers: 0034 is on branch `test-hardening`; 0035 is this plan. Revised 2026-11-16 after review rounds 1 and 2 (see
"Review round 1: dispositions" and "Review round 2: dispositions"): v1 is smaller (see "Question families (v1)" and
"Deferred").

## Owner requirement and the rules that bind it

Issue #32: one or more quizzes testing the facts of the FAQ page, using micromort's quizzes as the model; every number from
the pipeline through the same single source as the FAQ; both dashboard builds; generated and tested by committed code;
plain-English explanations after each answer linking to the FAQ entry and the glossary. Project rules, each with the test
that holds it:

| Rule | How the plan holds it | Test |
|---|---|---|
| One home per value | every number in a stem, option, distractor or explanation is looked up in `faq/values.json` and formatted by the FAQ's own formatter; none typed | 2, 6, 8, 9 |
| Distractor rule has a config home | rule keys in `cfg_quiz` (`config.R`); none typed in R, yml, JS | 3, 10 |
| Reproducible, seeded only | committed tested code in new targets; seed in config; no clock, no global RNG; one `tar_make()` updates page and quiz | 7, 14 |
| Both builds, in step | one generated include read by both builds, as the FAQ and glossary are; the CSS and scripts reach the artifact by named routes | 15, 16 |
| New code in new files, new targets | see "Existing code touched" and test 18 | 18 |
| Link every technical term to the glossary | first use per stem and explanation is a glossary link | 11 |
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
lines; its head, the `shinylive-r` chunk and lines 134 and 242 were checked in round 1). The format list below is complete for what was read; a format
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
| `quiz_pairs` pairwise generator, ratio window, per-item cap, mirrored-pair removal | **adapt (v1, outliers only)** | becomes format `pair_larger`, one generic generator over any (table, column) of `values.json` instead of three near-copies (`quiz_pairs`, `chronic_quiz_pairs`, `geography_quiz_pairs`); in v1 only pairs that pass the ratio window exist, which here means the few outlier sectors (review F9) |
| `assign_difficulty` (terciles; collapses to "mixed" when breaks tie) | **deferred** | with ~5 outliers a tercile split is three or two questions; v1 has no difficulty tiers; `quiz_difficulty_probs` is not added |
| `chronic_quiz_pairs`, `geography_quiz_pairs`, `format_activity_name` | **not applicable** | same algorithm on other data / a micromort display helper |
| `kendall_tau_score` and `ranking_quiz_questions` (adjacent-ratio rule, spread, partial credit) | **deferred** | 107 of 112 sectors have two orbits and about 90% of sector lengths lie in 24.45 to 28.76 days (review F9), so a rank pool is about 5 outliers; with it goes the second (JS) tau scorer and its cross-test |
| `ranking_tag_mapping` (tags) | **deferred** | a topic filter is not in v1 (one page, one seeded round) |
| `combined_quiz_pairs` (cross-unit conversion) | **deferred** (own idea, v2) | the analogue here is BTJD to calendar date through the offset; its typed constant and `paste0` explanation text are not reused |
| `generate_quiz_csv.R`, `export_combined_quiz_csv`, committed CSV with a hash | **adapt** | the generation is a target and the committed copy `quiz/quiz.json` is written by it; the "paste by hand" step is exactly what the owner's ingestion rule forbids |
| `launch_quiz`, `quiz_ui`, `quiz_server` (Shiny state machine: instructions, question, summary, detail) | **adapt the phases, not Shiny** | the four phases are kept as a small JS state machine (`quiz-core.js`) |
| `question_ui` reveal and feedback (correct/wrong/neutral, explanation card, tooltips, "Learn more") | **adapt** | feedback states kept; explanation links go to the FAQ entry and the glossary, not external pages |
| `results_summary_ui` score and "random guessing" baseline | **adapt** | baseline is derived per question from its option count (one over the number of options), not typed |
| `quiz_result_phrase` (score bands, Wikipedia links about cognitive bias) | **deferred / not applicable** | the bands are deferred (`quiz_band_edges` is not added in v1; the summary shows score and baseline only); the Wikipedia links are about a different subject |
| Timer (`quiz_start_time`, #58; `quiz_shinylive.qmd:134`) | **not applicable** | a time score has no source and feeds only the leaderboard |
| Third `STATS_URL` fetch in `getPercentile` (`quiz_shinylive.qmd:242`) and `FORM_URL`/`SHEET_URL` | **not applicable** | network requests to third parties; this quiz makes none (test 16) |
| Difficulty selector and question-count selector (`R/quiz.R:765-772`) | **deferred** | v1 is one seeded round with no tiers (format selector, difficulty and count are v2) |
| "Go back" and review of earlier answers (`R/quiz.R:750`) | **adapt** | kept: previous and next in a round, answers held in the page's memory |
| Difficulty badge (`R/quiz.R:982`) | **deferred** | follows the tiers |
| `profile` filter (`R/quiz.R:48`, conditional risks by country) | **not applicable** | a personal-profile filter on micromort data; nothing here depends on the reader |
| Chronic quiz: direction and absolute-value comparison, with its data-regression tests (`chronic_quiz_pairs`, `test-chronic-quiz.R`; not read in detail, see above) | **not applicable** | micromort-specific data (signed chronic effects); the analogue for regression tests here is test 2's changed-cell test and test 4's tie fixture |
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
| Tests: structure, bounds, cap, seed, no mirrors, CSV schema | **adapt** | tests 3 to 7, each with its red input (difficulty bins and tau fixtures deferred with their features) |
| Test "shinylive code is in sync" (greps for strings in two copies) | **not applicable, replaced** | a grep for a string cannot see drift; there is no second copy of the generator or the scorer here (scoring is JS only in v1: one point or none) |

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
                                                                    (one ```{=html} block: JSON in a script tag + mount div;
                                                                     no script-loading tag in it)
dashboard/quiz.qmd = front matter + {{< include _quiz.md >}}  ──► site: quarto render   artifact: qmd_expand
dashboard/lib/quiz-core.js (pure: scoring, rounds, state)  dashboard/lib/quiz.js (DOM)  loaded once per build (see below)
```

### Inputs: committed files, with a real edge to `faq_values_file` (open question 2, decided; revised in round 2, F14)

The `quiz_*` targets read **committed files**: `quiz_glossary_in` (a `format = "file"` target on `glossary/terms.yml`) and
`quiz_words_in` (on `quiz/quiz.yml` and `faq/faq.yml`), and `faq/values.json` through the FAQ's own target
`faq_values_file` (`_targets.R:1075`: `format = "file"`, so its value is the path `faq/values.json`). There is no separate
`quiz_values_in` target and no `shortcut` (review F14: see below). `quiz_bank` takes `faq_values_file` as an argument and
reads the file at that path, for example `tar_target(quiz_bank, quiz_build_bank(faq_values_file, quiz_glossary_in,
quiz_words_in, cfg_quiz))`. That argument is **the real edge** (review F5): the symbol is in the command, so in one
`tar_make()` `faq_values_file` rewrites `faq/values.json` before the bank reads it, and targets skips `quiz_bank` when the
file's bytes are unchanged. Reading the committed bytes gives the same single source as the page (the page and the quiz
cannot disagree: both read the same file); the `faq_values` object is never read.

**Why not `shortcut = TRUE` (review F14).** The earlier draft built the quiz alone with `tar_make(names =
starts_with("quiz"), shortcut = TRUE)` in a clone of the main checkout's store, the only store the plan allows cloning. That
store holds no `faq_*` targets (its meta has 0 `faq_` rows against 26 `cfg_` and `forecast_` rows), so a shortcut build would
find nothing to read, and `faq_values_file` is not skipped by a shortcut, it simply does not exist there. So the build is
`tar_make(names = c(faq_values_file, starts_with("quiz")))`, **no shortcut**, run only after the gate (test 18) has
confirmed that the faq chain's own inputs are current in the clone: `targets::tar_outdated(names = faq_values_file)` must
list only `faq_*` and `cfg_*` targets (the `faq_*` ones are outdated because they were never built there; `cadences` and
`other_sectors`, which the chain reads, are present in the main store and must not appear). Anything else outdated stops
INDETERMINATE with the names and asks the owner. Consequences, stated: (1) the run builds the whole `faq_*` chain for the
first time in that clone, including `faq_orbit_attempt` (always cue; it fetches, cached by `cfg_faq`'s age rule), so this
run makes the FAQ's own network request, which the earlier plan did not; (2) it **rewrites `faq/values.json`**
(`scalars.commit_at_rebuild` changes with the commit, `scalars.orbit_fetched` with the fetch, and any cell whose data moved
since the last build); (3) that file **is committed afterwards, as its own commit** ("faq/values.json rebuilt by the
pipeline"), because it is the committed home both builds read and `quiz/quiz.json` records the hash of the part of it the
quiz read; a changed fact (anything beyond those two scalars) is shown in that commit's diff and reported to the owner
before the PR. A stale `values.json` otherwise stays the FAQ's own concern (`build_faq.R --check --store`). The chain is
automatic: new data, one `tar_make()`, `faq/values.json` rewrites, `quiz_bank` rebuilds in the same run, `quiz/quiz.json`
rewrites, `build_quiz.R`, both builds. **Only the keys the quiz reads are hashed** (review F8): `faq/values.json` also holds
`scalars.orbit_fetched` and `scalars.commit_at_rebuild` (`faq/values.json:109-129`), which change on every rebuild without a
fact changing, so `quiz_bank` reruns on such a rebuild but writes the same bytes; `quiz/quiz.json` records the hash of the
sub-document of `values.json` the generator read (the scalars and the table cells it uses, canonicalised), and
`build_quiz.R --check` reports exit 1 only when that hash differs from the same sub-document of the file now. A rebuild
that changes only `orbit_fetched` leaves the quiz current (test 13).

### `quiz/quiz.yml`: the only hand-written text

Templates, not questions. Each template is one question family: `id`, `format`, `faq_entry` (an id that exists in
`faq/faq.yml`), `glossary_terms` (ids that exist in `terms.yml`), a `source` (a table and column of `values.json`, or a
scalar), a `stem` with `{{column}}` placeholders filled from the row, an `explanation` with placeholders and the
required links, and `distractor_rule` (a key into `cfg_quiz`, never a number). Typed in the words: no digit, no spelled
quantity, no sector number (a stem says "sector {{sector}}", filled per row). A new sector adds rows to `values.json` and
so new questions, with no yml edit. A template that names a column or scalar key which is not in `values.json` aborts
naming it (test 1), so a renamed column cannot silently shrink the bank. **Links are not typed in `quiz.yml`**: a template
gives ids (`faq_entry`, `glossary_terms`) and the generator produces the link markup, so no URL fragment or anchor is
hand-written (review F1).

### Question families (v1), by FAQ entry

Review F9 and the owner's answers to questions 4 and 6 shrink v1 to what the data supports. In `tables.sectors`, 107 of
112 sectors have two orbits, about 90% of the lengths lie between 24.45 and 28.76 days, and a per-sector number question
("how long was sector 77?") is trivia no reader can answer from understanding. v1 asks only: scalar facts and cadence,
terms, and larger-of-two on outliers.

| Format | Family | Source in `values.json` | Correct answer | Distractors (rule key) |
|---|---|---|---|---|
| `mc_number` | how many sectors are completed, in progress, scheduled, listed (each stem carries the table's as-of date, see below) | `scalars.sectors_*` | the scalar | `int_offsets` around the value (no neighbour rows exist) |
| `mc_number` | the cadence of the held sector; the typical points per light curve; the longest gap | `tables.cadence`, `held_points`, `gaps` | the cell | `scales` (a one-row table has no neighbours; the rule reports that and uses scales only) |
| `mc_number` | the Julian date of BTJD zero, as a calendar date | `scalars.btjd_offset_date` | the scalar | `date_offsets_d`, whole-day offsets from config |
| `mc_term` | which describes the term T (a term the FAQ links) | `glossary/terms.yml` `short` of the term, restricted to the ids the FAQ links | the term's own `short` | `short` texts of other FAQ-linked terms |
| `pair_larger` | which of two **completed** sectors is longer, or has the longer orbit | `tables.sectors` columns `length_d`, `orbit_len_d` | comparison of the two cells | none (binary); a pair exists only when its ratio is inside the window from config, which in practice selects the outliers (about 5, so the pool is small; `--check` prints the pool size) |

`n_orbits` is not used as a pair column (107 of 112 are equal, so almost every pair is a tie and excluded). When a family's
pool is too small to give a question it gives none and says so (INDETERMINATE for that family, test 19); it is never
padded. Deferred: `rank`, `tf_membership`, difficulty tiers, bands, topic filter, format selector (section "Deferred").

**Completed sectors only, and the as-of date (review F3).** `tables.sectors` holds sector 110 in progress and 111 and 112
scheduled, and 112 is truncated (`faq/values.json:1657-1663`: 2026-12-22 to 2027-01-03, 12.4 days, one orbit); the table
carries `as_of` 2026-11-16 (`faq/values.json:1670`). Every question on `tables.sectors` reads only rows whose `state` is
`completed`, so a partial or future sector is never an answer or a distractor. A count question ("how many sectors are
completed") is true only as of that date, so its stem carries the date read from the table's own `as_of` and the scalar's
`as_of` (`faq/values.json:37-65`), formatted by the FAQ's date formatter, never typed (test 6). A count whose `as_of` is
null is not asked.

**Formatting (review F2).** Table cells have no `shown` strings (for example `length_d` is the raw `27.8055555555556`,
`faq/values.json:1569`; the decimals live on `tables.columns`). Every number shown, correct or distractor, goes through
`faq_cell_text(x, decimals)` (`R/faq.R:669`) with the column's decimals, which calls `faq_fmt()` (`R/faq.R:489`); scalars use
their `shown`. A distractor made by a rule is formatted by the same function, so it can never look more or less precise than
the truth, and test 2 recomputes each shown string through the same two functions.

**Not asked, with reasons:** nothing from `tables.checks` (those are findings, one currently FAIL on a real fact about the
mission table, and a quiz must not turn a finding into a "correct answer"); no question whose answer is a value the FAQ
itself says is "not available" or "not determined" (such a cell is skipped and the skip counted and shown in the
`--check` output). `lists.star_sectors` is not asked (review F4, moot with `tf_membership` deferred): its items are prose
strings (`faq/values.json:2216`, "Sector 6 (2018, 1,800-second cadence)"), so "not observed in sector S" would overclaim
(the list names 3 sectors against 109 other sectors in the table, so "no" is the answer for nearly every sector), and a question built on it would be built
on parsing prose.

### Questions, options and feedback (the JSON)

`quiz/quiz.json` holds `rounds` (v1: one seeded, pre-built round of `quiz_questions_per_round` questions, a mix of formats),
`questions` and the provenance stamp (hash of the sub-document of `values.json` that was read, hash of `quiz.yml`, seed). A
question has: `id` (content-derived, `<template>-<row key>`), `format`, `stem` and `explanation` as **structured data, not
HTML with links**: text segments plus `{faq: <entry id>}` and `{term: <glossary id>}` reference objects, `options` (each
with `id`, `shown`, `correct`, and for a number `provenance`: the table, row key and column it was read from, or the rule
that made a distractor and the real value it started from), `faq_entry`, `glossary_terms`, `n_options`. Option order is
fixed by the seed at generation. The explanation states the correct value, each distractor's origin when it is a real value
of another row ("that is sector T's length"), and never a rounded restatement typed by hand.

**Links: ids in the data, anchors built by `quiz.js` per build (review F1).** The artifact rewrites `href="faq.html"` to a
fragment with a fixed-string substitution (`R/dashboard_artifact.R:406-409`), which misses a link inside JSON, where the quotes
are escaped (`href=\"faq.html\"`); and `artifact_link_problems()` removes every `<script>` element before it checks links
(`R/dashboard_artifact.R:618`), so a link inside the quiz JSON would be neither rewritten nor checked. So the JSON carries no
URLs. `quiz.js` builds each anchor when it renders, from the id and from the build it is in: the site gets
`faq.html` and `glossary.html#term-<id>`; the artifact gets `#faq` and `#term-<id>` (the form 0033 established; the mount
reads the build from a `data-build` attribute on the per-build `quiz.js` script tag, `site` in `_quiz_scripts.html` and
`artifact` in the artifact shell's tag next to `glossary-page.js` (`R/dashboard_artifact.R:505`), found with
`document.querySelector('script[data-build]')` because a deferred script has no `currentScript`; a missing attribute is an
error shown on the page, not a guess). It is **not** a `data-` attribute on the mount div (review F15): the mount div is in
the shared block, which test 15 requires to be byte-identical in both builds, and `artifact_rewrite_page`
(`R/dashboard_artifact.R:405-417`) has no hook to change a block per build. Test 16 clicks a link in the rendered quiz in both builds and checks where it lands (the check the
earlier draft's test 14 could not make go red).

**Escaping.** The JSON sits in a `<script type="application/json">` block, so `<`, `>`, `&` and U+2028/9 are escaped as
`<` etc. when it is written; a glossary `short` text containing `<` or `</script>` must not end the block or inject
markup (test 12).

### Scoring and feedback (JS, `quiz-core.js`, pure functions)

All v1 formats (`pair_larger`, `mc_number`, `mc_term`) are single-answer: one point if the chosen option is the correct one,
none otherwise; skipped is none (micromort's rule, kept). There is therefore **one scorer, in JS only** (no R copy, no
cross-test; the Kendall tau scorer arrives with `rank`, deferred). Round score is the sum over the maximum, with a baseline
of the sum of one over `n_options` (the chance of guessing), labelled; the summary shows the score and the baseline, with no
bands. Feedback colours come from CSS variables with a symbol and a word as well (not colour alone). After an answer the
explanation appears with: the FAQ link (text is the FAQ entry's question), the glossary links, and the real value of every
option. Previous and next move within the round; the round ends on a summary and a review table (question, your answer,
correct answer, points). One seeded round per build, so there is no client-side randomness and no "next round". No score
leaves the page.

### Seeded randomness and the seed's home

`cfg_quiz$quiz_seed`. Generation draws from a local stream (`withr::with_seed`, in the nix environment's package list in
`default.R`, line 62), so it neither reads nor changes the caller's `.Random.seed` (micromort's `set.seed()` at the top of each
generator does both; test 8 has the red case). Every shuffle (options, round membership, mix of tiers) is inside one seeded
call per template, so adding rows to one family does not reorder another family's questions.

### Rules held in `cfg_quiz` (the home of every distractor and round rule)

v1 keys: `quiz_seed`, `quiz_n_options`, `quiz_scale_factors`, `quiz_int_offsets`, `quiz_date_offsets_d`,
`quiz_min_distractor_gap` (the minimum relative gap between any two options after the display rounding),
`quiz_pair_ratio_min`, `quiz_pair_ratio_max`, `quiz_max_uses_per_item`, `quiz_questions_per_round`. Not added in v1 (they
belong to deferred features): `quiz_min_item_ratio`, `quiz_items_per_rank`, `quiz_rounds`, `quiz_difficulty_probs`,
`quiz_band_edges`. Added in `config.R` as a `quiz` stage in
`CONFIG_STAGES` (`test-config-deps.R` enforces the stage names, as 0033 did for `faq`), with `cfg_quiz` a leaf target.
Numbers whose meaning is a setting are in `config.R`; **none is typed in `R/faq_quiz.R`, `quiz.yml` or the JavaScript**
(tests 8, 10). Display formatting is the FAQ's own (`faq_cell_text()` and `faq_fmt()`, see "Formatting"), not a copy.

### Both builds (the same include, as the glossary and FAQ)

- `scripts/build_quiz.R` writes `dashboard/_quiz.md` (generated, "Do not edit" header) from `quiz/quiz.json`: a heading, one
  paragraph of plain-English instructions (no number), a mount `<div id="quiz-app">` and a `<script
  type="application/json" id="quiz-data">` block. **It holds no script-loading tag.** `scripts/build_dashboard.R` and
  `scripts/build_dashboard_artifact.R` run it first, as they run `build_faq.R`.
- `dashboard/quiz.qmd`: front matter and the include only. A pill `Quiz` is added to `dashboard/_nav.html` after FAQ.
- **One script-loading path per build (review F6).** The scripts (`lib/quiz-core.js`, then `lib/quiz.js`) are loaded by the
  build's page shell and never from inside the shared block: on the site by the `quiz.qmd` front matter
  (`include-after-body`, a small `dashboard/_quiz_scripts.html`), in the artifact by two more `<script ... defer>` tags next to
  `glossary-page.js` in the shell list (`R/dashboard_artifact.R:505`). The earlier draft specified loading twice (in
  `_quiz.md` and like `glossary-page.js`); the glossary's own tag sits inside its block (`dashboard/_glossary.md:1106`) and
  the artifact builds the glossary separately, which is why it is not a model for a page whose block is copied verbatim.
  Test 15 counts the loads of each script per build: exactly one, none inside the quiz block.
- **The CSS route into the artifact (review F6).** The artifact inlines only two stylesheets, `css/dashboard.css` and
  `css/artifact.css` (`R/dashboard_artifact.R:493`); a `quiz.css` would never reach it. The plan edits that line to add
  `rd("css", "quiz.css")` (in the allowed edits below). Test 15 checks that a rule from `quiz.css` is present in the built
  artifact's styles, and that removing the added argument makes it fail. The site links `quiz.css` from the `quiz.qmd`
  front matter.
- **Artifact static mode keyed on `ARTIFACT_NUMBER_EXEMPT_PAGES` (review F6).** `data-static` is written when
  `page %in% ARTIFACT_NUMBER_EXEMPT_PAGES` (`R/dashboard_artifact.R:420`; the constant is `c("glossary", "faq")` at line 68),
  not by `DASHBOARD_STATIC_PAGES` (line 64, `c(faq = "faq.qmd", details = "details.qmd")`, which only says where a page's
  qmd is read from). So `quiz` is added to **both**: `DASHBOARD_STATIC_PAGES` (so its qmd is read) and
  `ARTIFACT_NUMBER_EXEMPT_PAGES` (so the section is written with `data-static`, `mountRoute()`
  (`dashboard/lib/artifact.js:76`) returns early for it, and the typed-number scan exempts it **by name with a reason**:
  generated values, its sources are scanned instead, tests 8 and 9). A chart page still fails the scan. Test 15 has the red
  case: `quiz` in the first constant only leaves the section without `data-static`.
- `artifact_term_usage()` (`R/dashboard_artifact.R:446-451`) reads each page's raw qmd, and `quiz.qmd` is include-only
  (front matter and `{{< include _quiz.md >}}`), so it would find no glossary link (review F7). The edit: read
  `qmd_expand(rd(file), dir)` for the pages in `DASHBOARD_STATIC_PAGES`. Effect on the FAQ's usage output: `faq.qmd` is also
  include-only, so the FAQ's recorded uses change from none to the terms its generated block links, and the popup data for
  the artifact therefore gains those uses. This is a behaviour change in the existing FAQ output, not only a quiz change; the
  plan states it, test 15 compares the FAQ's usage before and after and lists the difference, and it is named in the dated
  note. Quiz links are built by `quiz.js` at run time (not in the markup), so the quiz's term uses are added to the usage
  list from `quiz/quiz.yml` (`glossary_terms` ids) rather than from the markup.
- The id `quiz-data` and every id in the block must survive the artifact's id rewriting (test 15 compares the blocks after
  rewriting; if the rewrite renames it, the mount reads it by a `data-` attribute on the data block itself, which is in the shared block and so the same in both
  builds; decided at implementation).
- Dark mode: `dashboard/css/quiz.css` (new) uses the project's CSS variables; the site's post-render contrast check runs on
  it, and the artifact's browser check (which already has a contrast probe) gets the quiz row.

## Existing code touched (the smallest set), and how the plan proves it

Allowed edits, none of which a built target calls: `R/dashboard_artifact.R` (`DASHBOARD_STATIC_PAGES` gains `quiz`,
`ARTIFACT_NUMBER_EXEMPT_PAGES` gains `quiz` with its reason, the inlined CSS list gains `quiz.css`, the shell script list
gains the two quiz scripts, `artifact_term_usage()` expands the include-only pages), `dashboard/_nav.html`, `dashboard/tests/artifact.test.mjs`, `scripts/check_artifact_browser.mjs`,
`plans/artifact_browser_check.csv`, `scripts/build_dashboard.R`, `scripts/build_dashboard_artifact.R`,
`glossary/terms.yml` only if the term scan finds a term the quiz uses and the glossary lacks (rebuilds the glossary outputs
only, stated in the dated note), and the tests. `config.R`: the `quiz` stage and `CFG_QUIZ` (additions), and
`DASHBOARD_COST` (`config.R:692`), whose `shared` file set gains the quiz patterns (listed in "Order of work", step 6);
`scripts/two_builds_cost.R` is the only reader of `DASHBOARD_COST` (`grep` over `R/`, `_targets.R`, `scripts/` and
`config.R`), so no target reads it and the edit makes no target outdated; targets read `config.R`, so test 18 is the gate
and shows it. `plans/run_log.csv` (appended at step 6): the file target `in_run_log` reads it (`_targets.R:1094`) and
`plan_0011` reads `in_run_log` (`_targets.R:1096`), so the append **outdates `in_run_log` and `plan_0011`**, which are not
quiz targets; that is expected, it is done only after the gate and the quiz build, and the dated note names the two so
they are not mistaken for a quiz effect. `_targets.R`: the new `cfg_quiz` and `quiz_*` targets only. **There is no edit of
`R/dashboard_checks.R`** (review F16): it has no page constant (its page lists come from `DASHBOARD_PAGES`,
`R/dashboard_catalogue.R:16`, read at `R/dashboard_checks.R:643`, `:695`, `:699`). The FAQ is not in `DASHBOARD_PAGES`
(`grep faq R/dashboard_catalogue.R` finds only glossary-term text), because that list is the chart pages; the FAQ page is in
`DASHBOARD_STATIC_PAGES` (`R/dashboard_artifact.R:64`). The quiz follows the FAQ: it joins `DASHBOARD_STATIC_PAGES` and
`ARTIFACT_NUMBER_EXEMPT_PAGES`, **not** `DASHBOARD_PAGES`.

**Protected files are not edited:** `R/fetch.R`, `R/bin.R`, `R/confirm.R`, `R/confirm_fresh.R`, `R/signal_b.R`,
`R/forecast*.R`, `plans/forecast_s110.sha256`. Verified at the end by `git diff origin/main --stat -- <that list>` being
empty and `shasum -c plans/forecast_s110.sha256` passing. New code lives in new files only: `R/faq_quiz.R`, `quiz/`,
`scripts/build_quiz.R`, `dashboard/quiz.qmd`, `dashboard/_quiz.md` (generated), `dashboard/lib/quiz-core.js`,
`dashboard/lib/quiz.js`, `dashboard/_quiz_scripts.html`, `dashboard/css/quiz.css`, tests.

**Proof that only new targets become outdated (test 18; review F10).** On a copy-on-write clone of the main checkout's store
made with `cp -cRp` (never a symlink; the same safe-deletion size and age checks and `git check-ignore` as 0033's step 2; main
is only read; no other store is cloned). Two facts about that store are stated, not assumed: the main checkout is behind
`origin/main` (a moving number, not typed here), its store has no `faq_*` targets (review F14), and PR #27's `b110_*` targets are unbuilt there, so a baseline taken
there already lists outdated targets that have nothing to do with the quiz. So: (1) with the post-#28 code merged in and
before any quiz addition, record `targets::tar_outdated()` as the baseline and write its **count and names** to
`quiz/outdated_baseline.txt` (that file is committed with the build; a baseline of unknown size is not accepted), together
with `targets::tar_sitrep()` for the targets that are built, so "already outdated" is told apart from "never built"; (2) after
the quiz targets and `cfg_quiz` exist, record both again; (3) the **set difference** (after minus baseline) must be only
`cfg_quiz`, `quiz_*` and cheap `cfg_*` targets (one that reads only `CONFIG`), and no target that `tar_sitrep` showed built
in the baseline may be newly outdated unless it is a `quiz` one; anything else stops INDETERMINATE with the names and asks the
owner; (4) the faq-chain check of "Inputs" (`tar_outdated(names = faq_values_file)` lists only `faq_*` and `cfg_*`);
(5) only then `tar_make(names = c(faq_values_file, tidyselect::starts_with("quiz")))`, no shortcut (the edge to
`faq_values_file` makes the faq chain build first, including the always-cue `faq_orbit_attempt`, and rewrites
`faq/values.json`; see "Inputs"). No by-name list of always-cue targets is
kept: an always-cue target is outdated in the baseline and in the after-set alike, so a set difference already ignores it,
and a by-name exclusion could only hide a real change in one of them (the earlier draft's list is dropped, review F10).

## Tests (written first; each seen red, the red run recorded in the dated note)

0033's deviation 1 (code and tests written together, red runs planted afterwards) is not repeated: each test file is
committed and run red against a stub before the code it tests exists. Fixtures are small committed `values.json`-shaped
files (a sectors table with a tie, a one-row held table, a table with `not available` cells) and one planted-fault copy
each. Three outcomes everywhere a check can fail to decide.

1. **Inputs.** `quiz_read_inputs()` reads the three files. Red: a `values.json` with its tables emptied returns INDETERMINATE
   with the reason, not a bank of zero questions that "passes"; unreadable `terms.yml`, a `quiz.yml` template naming a
   `faq_entry` or glossary id that does not exist, each abort naming the id; **a template naming a column or scalar key that
   is not in `values.json` (a vanished or renamed column) aborts naming the key** (review F12), not a smaller bank.
2. **Every number is looked up and formatted by the FAQ's formatter.** For every option and every number in a stem or
   explanation, the bank's `provenance` is recomputed by an independent lookup in `values.json` (a second, simple
   implementation) and the shown string compared with `faq_cell_text(x, decimals)` (`R/faq.R:669`) on the column's
   decimals, or the scalar's `shown` (review F2). **A changed fixture cell changes exactly that answer:** the fixture is
   rebuilt with one cell changed (for example one `length_d`), the bank is regenerated, and the only differences are the
   questions that read that cell (review F12). Red: a bank in which one correct option's shown value was typed over (`109`
   replaced by `110`) fails; a distractor with no recorded origin fails; a bank that shows the raw `27.8055555555556` fails;
   a generator that ignores the changed cell (answers from a cached copy) fails the changed-cell comparison.
3. **Distractors.** For each rule key: the option count equals `quiz_n_options`; every shown string is distinct after
   display rounding and the gap between any two exceeds `quiz_min_distractor_gap`; none equals the truth; integers stay
   integers, non-negative quantities stay non-negative; a family with too few real neighbours falls back to scales and the
   fallback is reported; if even that cannot produce enough distinct options the question is skipped with the reason
   (INDETERMINATE for that family), never short. Red: a scale factor of 1 (distractor equals truth) fails; a factor of
   1.0001 that rounds to the same shown string fails; a one-row table with a neighbour-only rule is skipped, not padded.
4. **Exactly one correct answer, and it is right.** An independent recomputation (compare, membership of the term's own
   `short`) agrees with the marked option; a `pair_larger` question with equal cells never exists. Red: a fixture with two
   sectors of the same length and a stub generator that does not drop ties fails; a `mc_term` bank in which a distractor's
   `short` equals the correct one fails.
5. **Pair and MC generation (micromort's tests, adapted to v1).** Ratio bounds from config (the pool is the outliers; the
   pool size is reported); per-item cap (`quiz_max_uses_per_item`); no mirrored pair; a different seed gives a different
   order, the same seed the same. Red: a pair of ratio 1.0; a mirrored pair; a cap of 4 uses.
6. **Completed sectors only; the as-of date.** On a fixture with sectors completed, in progress and scheduled and one
   truncated sector (shaped like `faq/values.json:1657-1663`), no stem, option or distractor reads an in-progress or scheduled
   row; every count-question stem carries the table's `as_of` date through the FAQ's date formatter; a count whose `as_of`
   is null yields no question. Red: a stub that reads every row puts the truncated 12.4-day sector in a `pair_larger`
   question and fails; a stem without the date fails; the date typed in the template instead of looked up fails test 8 and
   this one.
7. **Determinism and RNG hygiene.** Two builds from the same inputs give byte-identical `quiz/quiz.json`; the caller's
   `.Random.seed` is identical before and after generation; setting a global seed before the call does not change the
   output. Red: a generator using `sample()` unseeded (two builds differ); one calling `set.seed()` globally (the seed state
   test fails); a `Sys.time()` stamp in the JSON.
8. **No hand-typed numbers in the words or the front end.** `quiz/quiz.yml`, `dashboard/quiz.qmd`,
   `dashboard/lib/quiz-core.js`, `dashboard/lib/quiz.js`, `dashboard/css/quiz.css` and `R/faq_quiz.R` are scanned for digits
   and spelled quantities outside an allow-list whose every entry has a reason (an entry with none fails the build). **The
   scan of the JS and CSS reads prose strings only** (string literals that are displayed text), not the code: a digit in
   `[0]`, a `1` in an index or a CSS length is not a typed fact and would make the scan cry wolf (review F12). Reuses
   `find_typed_numbers_qmd()` and `find_typed_numbers_js()` (`R/dashboard_checks.R`) and the YAML sibling from 0033. Red:
   "ten questions" and `10` typed in `quiz.yml`; a sentence with a digit in a displayed string in `quiz.js`; and, to show the
   scope is right, a digit in an array index in `quiz.js` stays green.
9. **A home value never appears as a literal elsewhere** (owner rule: the build must fail). Every scalar `shown` string
   and every table-cell string of `values.json` of at least a stated length is searched as a whole token in the hand-written
   files above and in `R/faq_quiz.R`, outside a reasoned allow-list. The scan **refuses to certify** when it collected fewer
   values than a stated minimum (an empty `values.json` cannot pass). Red: `2,457,000` planted in `quiz.yml`; the sector
   count planted in the JS; an empty values file gives exit 3, not 0. Falsification recorded with the result (the
   verification rule: emptying the value list makes the scan fail).
10. **Settings are in config.** No setting literal (option count, scale factor, window, cap, seed) in `R/faq_quiz.R`
    (the 0030 settings test applied to the new file); `cfg_quiz` keys equal `CONFIG_STAGES$quiz`. Red: `n_options <- 4`
    typed in the file.
11. **Links.** Every explanation carries a `faq` reference to an entry whose question text exists in `faq.yml` and at least
    one `term` reference to an id in `terms.yml`; the first occurrence of each glossary term (the per-term match strings of
    0033 test 8, reusing its scan function if its signature allows, else a sibling) in a stem and in an explanation is a
    `term` reference; every referenced id exists; no URL or `href` string appears anywhere in `quiz/quiz.json` (links are
    ids); the term list is read with a minimum count. Red: an explanation with no FAQ reference; a reference to a missing id;
    "cadence" plain on first use; an `href` string in a stem.
12. **JSON escaping.** A glossary `short` text containing `<` and `</script>` (planted in a fixture `terms.yml`) comes out of
    the writer as `<` and `</script>`; `_quiz.md` contains exactly one `</script>` for the data block; parsing
    the block back as JSON returns the original text. Red: a writer that does not escape ends the block at the planted
    `</script>` and fails the one-close-tag count (review F12).
13. **`scripts/build_quiz.R --check` has three outcomes and exit codes 0/1/2/3.** 0: `_quiz.md` and `quiz/quiz.json` are
    byte-identical to the build and the recorded hash of the **read sub-document** of `values.json` equals that of the file
    now; 1: stale (one word of `quiz.yml`, or a cell the quiz reads changed since the bank was built), naming the newer file;
    2: usage; 3: INDETERMINATE (a missing or unreadable input), never 0. **Only keys read are hashed** (review F8): changing
    `scalars.orbit_fetched` or `scalars.commit_at_rebuild` in `values.json` (`faq/values.json:109-129`) leaves exit 0.
    Red: one word edited without a rebuild exits 1; a changed `length_d` cell exits 1; a deleted `values.json` exits 3; an
    unknown argument exits 2; a whole-file hash (stub) turns the `orbit_fetched` case to exit 1 and fails.
14. **The quiz bank depends on `faq_values_file` (review F5, reduced in round 2: F14, F17).** Static only: for the real
    `_targets.R`, the symbol `faq_values_file` is among the dependencies of the `quiz_bank` command
    (`targets::tar_deps_raw` on the parsed command, or the manifest's command text); no store is read or run. The
    behaviour (one `tar_make()` rewrites the file and rebuilds the bank in the same run) is shown by the store-clone build
    of "Order of work" step 2, not by a test. Red: the text of `_targets.R` with `faq_values_file` removed from the
    `quiz_bank` command (a fixture copy, not the shipped file) fails.
15. **Both builds carry the same quiz, through named routes.** The raw-HTML block of the artifact's `quiz` section, after id
    rewriting, equals the block of `_quiz.md` byte for byte; the rendered `quiz.html` carries the same JSON text; the nav
    pill is in both; the artifact section has `data-static` (`quiz` is in `ARTIFACT_NUMBER_EXEMPT_PAGES`,
    `R/dashboard_artifact.R:68`, which is what line 420 reads); a rule from `quiz.css` is present in the built artifact
    (the CSS list at `R/dashboard_artifact.R:493`); each of `quiz-core.js` and `quiz.js` is loaded exactly once per build and
    never from inside the quiz block, and the `quiz.js` tag of each build carries `data-build` (`site` in
    `_quiz_scripts.html`, `artifact` in the shell's tag) while the shared block carries none (so the byte-identical
    comparison above holds); `artifact_problems()` passes the quiz section and still fails a digit in a chart page
    and an exemption entry with no reason; the FAQ's `artifact_term_usage()` result before and after the `qmd_expand` edit is compared and the difference
    listed (review F7). A Node test drives `mountRoute()` for `quiz` and asserts it calls neither `mountPage` nor
    `renderDetails`. Red: an artifact built from a stale `_quiz.md`; the pill removed; the old `mountRoute()` (the "star list
    could not be read" error); `quiz` in `DASHBOARD_STATIC_PAGES` only (no `data-static`); the CSS argument removed from
    line 493 (rule absent); a second script tag inside the block; a `data-build` attribute written into the mount div (the
    blocks differ and the byte comparison fails). Links are covered by test 16's clicks (the quiz's anchors are built by
    JS, so `artifact_link_problems` would see none).
16. **Behaviour in a rendering engine, both builds.** `check_artifact_browser.mjs` (plus a row in
    `plans/artifact_browser_check.csv`, and the same probe on the site page) answers one question of each v1 format by real
    clicks, checks that the correct and wrong states are shown by symbol and word, that the explanation carries the FAQ and
    glossary links, that the round summary appears, that there is no horizontal scroll, no console error, and **no network
    request other than to the page's own origin**. **It clicks a FAQ link and a glossary link in the rendered quiz in each
    build and asserts where it lands** (the artifact: the `faq` section becomes visible, the glossary term's tab opens; the
    site: `faq.html` and `glossary.html#term-<id>` load), which is the only check that can see a link the JSON-in-script
    path would have broken (review F1: the artifact's rewrite and link check both skip script content). Contrast is
    measured on the **feedback states** by forcing each state in a scratch copy of the page (not the shipped file), in light
    and dark. Red: an `fetch()` to an external URL added to a scratch copy fails the network probe; a scratch `quiz.js`
    that writes `href="faq.html"` into the artifact fails the click test (the click lands on a missing page); a scratch CSS
    with a low-contrast wrong state fails the contrast probe (a screenshot of the resting state would not have seen it).
17. **JS logic (pure module).** `node --test dashboard/tests/quiz.test.mjs`: scoring of each v1 format, skipped is zero,
    the round summary and baseline from `n_options`, previous/next bounds, anchor building from an id per build (site form,
    artifact form, missing build attribute is an error), no `Math.random`. Red: credit for a skipped question; a baseline
    typed as one half; a `Math.random()` call (grep test on `quiz-core.js` and `quiz.js`).
18. **Nothing else outdated, and protected files untouched.** The store-clone baseline and set difference above (count and
    names recorded; `tar_sitrep` for built targets); `git diff origin/main --stat` over the protected list empty; the
    forecast hash verifies. Red: in a scratch copy of the project (never in the worktree) a one-character edit to
    `R/fetch.R` makes `fetched` appear in the difference, proving the check can see it (0033 tested this only on fixtures;
    here it is run live); a baseline that is an empty file is refused (INDETERMINATE), since an empty baseline makes every
    outdated target look new.
19. **Growth and thin data.** A fixture with one more completed sector gives more `pair_larger` or `mc_number` questions
    where its values qualify and **no edit to `quiz.yml`**; a fixture with no pair inside the ratio window gives no
    `pair_larger` question and says so (INDETERMINATE for that family) instead of failing or padding.

The existing glossary, FAQ, dashboard-checks, artifact and two-builds-cost tests stay green; where one lists pages or terms
(the page list, seed terms) the change is one line and stated in the note.

## Order of work (#28 is merged; step 0 is done)

0. Done: `git merge origin/main` on `faq-quiz` (merge commit 4e7e378, no rebase, no force-push); the diff against
   `origin/main` holds only this plan; before each later build commit it holds only this plan and quiz files.
1. Tests 1 to 7 and 10 red against stubs (test 14 also, it needs no `R/faq_quiz.R`); then `R/faq_quiz.R`,
   `cfg_quiz` and `CONFIG_STAGES$quiz`; record the red runs.
2. Targets (`cfg_quiz`, the two file targets `quiz_glossary_in` and `quiz_words_in`, `quiz_bank` taking `faq_values_file`
   as an argument, `quiz_check`, `quiz_bank_file`); the store clone, baseline and gate (test 18, including the faq-chain
   check); only if the gate passes, `tar_make(names = c(faq_values_file, starts_with("quiz")))` with no shortcut; write
   `quiz/quiz.json`; commit the rewritten `faq/values.json` as its own commit (see "Inputs").
3. `quiz/quiz.yml`; run tests 8, 9, 11, 12; add any missing glossary term the scan lists.
4. `scripts/build_quiz.R` (`--check`), `quiz.qmd`, `_quiz_scripts.html`, `quiz-core.js`, `quiz.js`, `quiz.css`, the nav pill,
   the artifact edits; tests 13, 15, 17.
5. Build both dashboards; run the browser check on both (test 16) and the post-render contrast check; confirm the same
   questions appear in both.
6. Cost, after the gate and the quiz build (the append outdates `in_run_log` and `plan_0011`, not quiz targets; the dated
   note names them): record seconds and bytes of the `quiz`, `dashboard` and `dashboard-artifact` stages in
   `plans/run_log.csv`; update the two-builds cost report (`DASHBOARD_COST`, `config.R:692`, `shared` file set, gains `^R/faq_quiz\.R$`, `^scripts/build_quiz\.R$`, `^quiz/`,
   `^tests/testthat/test-quiz`, `^dashboard/lib/quiz`, `^dashboard/css/quiz`, `^dashboard/tests/quiz`).

One branch, one pull request (separate commits); the agent opens none and merges none.

## Cost of the second build (an estimate now, measured at step 6)

Nothing here is measured yet; the figures are estimates from the micromort measurements and from 0033's dated note.

- **Generation (once, shared):** the `quiz_*` targets read three small files; an estimated second or two of R time, run only
  when an input changes. No data read, no network of their own (the upstream `faq_orbit_attempt` is the FAQ's, see
  "Inputs").
- **Site:** one more `.qmd` in a ten-page render (5.6 s and 2,018,381 bytes at 0033's note): an estimated half second and
  the page's weight, which is the JSON plus the two scripts and one stylesheet. The micromort plain-JS page is 132 kB for 94
  kB of JSON (50 pairs); v1 is one round of a few questions, so it is estimated well below that, under about 150 kB for the
  page.
- **Artifact:** the same bytes once more inside the single page (the JSON appears in each build, so the second build's
  bytes cost is the quiz's own size, not a multiple), an estimated second of build time, and, the real cost, more browser
  check rows: the artifact's checks took 181.9 s in 0033's note and are the long part; each added probe (now including the
  link clicks of test 16) is estimated at seconds, so an estimated 10 to 30 s more. A Shinylive alternative would add about
  60 MB to each build (measured on micromort) and is not recommended.
- The owner asked for the second build's cost to be tracked: step 6 puts measured values in `plans/run_log.csv` and the
  two-builds cost report, and the dated note quotes them next to the estimates above.

## What updates automatically when new data arrives

New data in a registered held table, one `tar_make()`: `faq/values.json` rewrites, `quiz_bank` (which takes
`faq_values_file` as an argument) rebuilds in the same run, `quiz/quiz.json` rewrites, `build_quiz.R`, both builds. By family:
a new completed sector adds `pair_larger` questions only if its values fall in the ratio window; the sector counts and their
as-of date change their questions' answers and distractors when MIT's table changes; held-data questions follow the held
table. Not automatic, by design: the question templates, the explanation words, the glossary terms and the allow-lists. A
scheduled `tar_make()` is not part of this plan.

## Deferred (not in v1; recorded so they are not lost)

- `rank` (put sectors in order) and with it the Kendall tau scorer in R and JS and its cross-test: the pool is about 5
  outlier sectors (review F9).
- `tf_membership` (was the example star observed in sector S): `lists.star_sectors` is prose, the answer is "no" for 109 of
  112 (review F4).
- Difficulty tiers and the difficulty badge and selector; result bands (`quiz_band_edges`); a topic filter by FAQ entry
  (tags); a format selector; the question-count selector; several rounds and "next round".
- Per-sector number questions (how long was sector S): trivia, not understanding (review F9).
- BTJD-to-calendar-date conversion (micromort's combined format), local history, streaks, confidence ratings, an analytics
  page, deep links to FAQ entries, drag and drop ranking.

## Out of scope

- Any analysis of signal B, any gate, any new cutoff; Sector 110's field coverage.
- Local history, streaks, confidence ratings and an analytics page; any leaderboard or score upload (not applicable).
- Phone-width layout.
- A scheduled refresh.
- Editing any protected file, the FAQ's own code beyond the artifact constants and the term-usage expansion named above, or
  the frozen forecast.

## Limits

- The held-data questions are about one held sector today (Sector 98's table), so those families have few neighbours and
  rely on scale distractors; the plan says so rather than inventing sectors.
- The `pair_larger` pool is the outlier sectors (about 5 today); it can be empty, and then there is no such question.
- A quiz question is only as right as `values.json`; the quiz inherits the FAQ's checks and adds its own (tests 2 and 4:
  a second implementation of each answer), not an independent source of facts. A count is right only as of the table's
  `as_of` date, which the stem states.
- The mission's orbit-number check currently FAILs on a real fact (0033's note); no quiz question uses it.
- Gap and spread statistics describe a sample of the sector, and a stem that asks about them says "among the held stars".

## Decisions on the owner questions (adopted from the review, round 1)

The ten questions of the first draft are decided; the plan adopts the review's answers. Nothing remains open for the owner
except what is listed under "Still open".

1. Plain JavaScript reading generated JSON, not Shinylive (reasons above).
2. Quiz inputs: the committed `faq/values.json` through file targets, **with a real edge to `faq_values_file`** so one
   `tar_make()` suffices (changed from the first draft's "no upstream edge"; see "Inputs", test 14).
3. Pre-built seeded round(s) in the JSON, no client-side shuffle.
4. v1 formats: `mc_number` (scalar facts and cadence), `mc_term`, `pair_larger` on outliers only; `rank`, `tf_membership`
   and the rest deferred (changed from the first draft's five formats).
5. Ranking input: not applicable in v1 (no `rank`); buttons when `rank` comes.
6. One Quiz page, one nav pill, one seeded round; no format selector, no topic filter (changed from the first draft).
7. Explanation links: the FAQ page with the entry's question as link text, built by `quiz.js` from ids; deep links later.
8. The "checks" table is not asked.
9. No local history or streaks in v1.
10. One pull request after #28 merges, plan and build as separate commits.

### Still open

None.

## Review

Round 1 (Fable): findings F1 to F13, dispositions below. Issue #32 asks for the plan to be reviewed by a stronger model
before building; round 2 would check the dispositions and the revised test list.

### Review round 1: dispositions

Cited lines were checked against this branch (the FAQ files from #28 are present in it) before being relied on.

| # | Sev | Finding | Disposition (plan lines are of this revision, by section) |
|---|---|---|---|
| F1 | major | quiz links not rewritten for the artifact; link check strips `<script>` | **Applied.** Ids in the data, anchors built by `quiz.js` per build ("Questions, options and feedback": Links; test 11 forbids any URL in the JSON; test 16 clicks a link in each build and has a red case; test 17 tests the anchor builder). Lines verified: `R/dashboard_artifact.R:406-409` (fixed-string rewrite), `:618` (script strip) |
| F2 | major | table cells have no `shown`; use the FAQ formatter | **Applied.** "Question families": Formatting (`faq_cell_text()` `R/faq.R:669`, `faq_fmt()` `:489`; raw cell `faq/values.json:1569` verified); test 2 recomputes through them, with the raw-value red case |
| F3 | major | table includes in-progress and scheduled sectors; counts need an as-of date | **Applied.** "Question families": Completed sectors only and the as-of date (`faq/values.json:1657-1663`, `:1670` verified); new test 6 |
| F4 | major | `star_sectors` items are prose; "not observed" overclaims | **Moot by design.** `tf_membership` is deferred (F9 decision); `lists.star_sectors` is stated as not asked, with the reason (`faq/values.json:2216` verified) |
| F5 | major | no edge to `faq_values_file` | **Applied by design, no store run.** `quiz_values_in` names `faq_values_file` in its command ("Inputs"; `_targets.R:1002` verified); new test 14: static check of the real command plus a scratch-project test that one `tar_make()` suffices, red = edge dropped; consequences stated (shortcut build, gate) |
| F6 | major | quiz.css never reaches the artifact; script loading specified twice; `data-static` keyed on the wrong constant | **Applied.** "Both builds": the CSS route (edit the list at `R/dashboard_artifact.R:493`), one script-loading path per build (`:505`), `quiz` added to `ARTIFACT_NUMBER_EXEMPT_PAGES` as well as `DASHBOARD_STATIC_PAGES` (`:420`, `:64`, `:68` verified); test 15 with red cases for each |
| F7 | minor | `artifact_term_usage` reads raw qmd; quiz.qmd is include-only | **Applied.** "Both builds": the `qmd_expand` edit (`R/dashboard_artifact.R:446-451`; `dashboard/faq.qmd` verified include-only) and its effect on the FAQ's usage output stated; test 15 lists the before/after difference |
| F8 | minor | `values.json` holds per-rebuild keys; whole-file hash churns | **Applied.** "Inputs": hash only the keys read (`faq/values.json:109-129` verified); test 13 has the `orbit_fetched` case and a whole-file stub as its red input |
| F9 | minor | data does not support per-sector or rank questions | **Applied (orchestrator decision).** v1 shrunk: `mc_number` on scalar facts and cadence, `mc_term`, `pair_larger` on outliers only; one page, one seeded round; deferrals listed in "Deferred"; config keys, verdict rows, tests and order of work trimmed to match |
| F10 | minor | test 17 baseline blind to already-outdated targets; redundant by-name exclusions | **Applied.** "Proof that only new targets become outdated": record baseline count and names, diff `tar_sitrep` for built targets, by-name list dropped (a set difference already ignores always-cue targets), main checkout behind `origin/main` and PR #27's unbuilt `b110_*` targets noted; now test 18, with the empty-baseline red case |
| F11 | minor | rebase needs force-push | **Applied.** "Dependency" and "Order of work" step 0: `git merge origin/main` after #28 merges, before any build commit |
| F12 | minor | missing tests | **Applied.** Vanished column/scalar key: test 1. Changed fixture cell changes exactly that answer: test 2. `<` and `</script>` escaped in the JSON: new test 12. Test 8 (formerly 9) scans prose strings only |
| F13 | minor | verdict rows missing | **Applied.** "Verdict per component": timer #58, third `STATS_URL` fetch (`quiz_shinylive.qmd:134`, `:242` verified), difficulty and count selectors (`R/quiz.R:765-772`), go back (`:750`), difficulty badge (`:982`), profile filter (`:48`), chronic quiz direction and absolute-value comparison with its data-regression tests (that file's body is not read in detail; the verdict rests on the chronic data being micromort-specific, and is flagged as such in the row) |

Renumbering: the first draft's tests 1-8 are 1-5 and 7 here (its test 6 `rank` and test 7 tau cross-test are deferred with
their features); old 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 are now 8, 9, 10, 11, 13, 15, 16, 17, 18, 19, with new tests 6, 12 and 14
inserted.

### Review round 2: dispositions

Round 2 (Fable): findings F14 to F18. Cited lines were checked on this branch after the merge of `origin/main` (Part A). The
round 1 table above is left as written; where its cite `_targets.R:1002` (`faq_values_file`) now reads `_targets.R:1075`
(the merge moved it; `faq_orbit_attempt` is `:1054` and its file target `:1055`, not `:981-982`), the lines of this section
are the current ones. Plan sections changed are named in each row.

| # | Sev | Finding | Disposition |
|---|---|---|---|
| F14 | major | `tar_make(names = starts_with("quiz"), shortcut = TRUE)` cannot run: the main store has no `faq_*` targets | **Applied.** "Inputs" rewritten: `quiz_values_in` and `shortcut` dropped; `quiz_bank` takes `faq_values_file` (`_targets.R:1075`, `format = "file"`, value is the path) as an argument, which is the edge and the hash-unchanged skip; build is `tar_make(names = c(faq_values_file, starts_with("quiz")))` with no shortcut, after the gate confirms the faq chain's inputs (`cadences`, `other_sectors`, present in the main store) are current; stated that the run rewrites `faq/values.json` (`commit_at_rebuild`, `orbit_fetched`) and that the file is committed afterwards as its own commit; also stated that it makes the FAQ's own cached network fetch. `faq_values` is not read. Store claim not re-measured by this edit (taken from the finding: meta has 0 `faq_` rows against 26 `cfg_` and `forecast_`). "Proof that only new targets become outdated" step (4) and (5), "Order of work" step 2, "What updates automatically", test 14 |
| F15 | minor | `data-build` on the mount div breaks test 15's byte-identical block; `artifact_rewrite_page` has no hook | **Applied.** Verified: `R/dashboard_artifact.R:405-417` rewrites links, `tabs`/`chips` ids and the star picker only. The build marker is `data-build` on the per-build `quiz.js` script tag (`_quiz_scripts.html`: `site`; the artifact shell's tag at `:505`: `artifact`); missing marker still an error. "Questions, options and feedback: Links"; test 15 checks the attribute and has a red case for it on the mount div; test 17 unchanged (missing build attribute is an error) |
| F16 | minor | `R/dashboard_checks.R` has no page constant; `DASHBOARD_PAGES` is `R/dashboard_catalogue.R:16` | **Applied.** Verified: `DASHBOARD_PAGES` at `R/dashboard_catalogue.R:16`; `R/dashboard_checks.R` only reads it (`:643`, `:695`, `:699`). The `R/dashboard_checks.R` edit is dropped. The FAQ is not in `DASHBOARD_PAGES` (no `faq` entry in `R/dashboard_catalogue.R`); it is in `DASHBOARD_STATIC_PAGES` (`R/dashboard_artifact.R:64`). The quiz follows it: `DASHBOARD_STATIC_PAGES` and `ARTIFACT_NUMBER_EXEMPT_PAGES`, not `DASHBOARD_PAGES`. "Existing code touched" |
| F17 | minor | test 15's `artifact_link_problems` clause cannot go red; test 14(b) is vacuous | **Applied.** The clause is deleted from test 15 (test 16's clicks cover links; a note in test 15 says why); test 14(b) deleted, test 14 is the static check only, with a named red input (the `quiz_bank` command without the symbol, in a fixture copy) |
| F18 | minor | `DASHBOARD_COST` and `plans/run_log.csv` missing from the edit list; Dependency section stale | **Applied.** "Existing code touched": `DASHBOARD_COST` (`config.R:692`, read only by `scripts/two_builds_cost.R`, no target reads it, so no target outdated) and `plans/run_log.csv` (read by `in_run_log`, `_targets.R:1094`, read by `plan_0011`, `:1096`: the append outdates those two, after the gate; step 6 says so). "Dependency": #28 merged as 4617db3 on 2026-11-16, this branch merged `origin/main` (Part A); the main checkout's lag is "behind `origin/main`", no number |

Tests are not renumbered (test 14 is reduced in place, test 15 loses one clause and gains one); each keeps a named red input.
Decision 2 below ("Quiz inputs") is amended by F14: `quiz_bank` reads `faq/values.json` through `faq_values_file`, not
through a `quiz_values_in` file target.

## Dated notes

Nothing above this heading is edited except by a dated revision section. Each note is dated and only appended.

### 2026-11-16: revision after review round 1

Plan only, no code, no run, no store read or built. `plans/0035-faq-quiz.md` revised in place before any build (nothing had
been built, so the body is the plan of record); dispositions F1 to F13 are in "Review round 1: dispositions". Behaviour
change worth the owner's eye: the plan now edits `artifact_term_usage()` so include-only pages are expanded, which changes
the FAQ's recorded glossary uses in the artifact (test 15 lists the difference). Open owner questions: none.

### 2026-11-16: revision after review round 2

Plan only, no code, no run, no store read or built. Part A: `origin/main` (4617db3, the squash of #28) merged into this branch
(commit 4e7e378). Part B: findings F14 to F18 applied, dispositions in "Review round 2: dispositions". Behaviour changes worth
the owner's eye: the build of the quiz targets now runs the FAQ's own chain, including its network fetch, and rewrites and
commits `faq/values.json`; and appending to `plans/run_log.csv` outdates `in_run_log` and `plan_0011`, which are not quiz
targets. Open owner questions: none.

### 2026-11-16: review round 3, PASS with polish (review stops: what remains needs building)

Fable round 3 at 6b87f66: F14 to F18 fixed; no test found that cannot go red; a builder can execute the plan. Two minor
findings, to be applied while building (not a further review round):

- **F19.** Rewriting `faq/values.json` makes the tracked `dashboard/_faq.md` stale, because the page prints
  `commit_at_rebuild` (`faq/faq.yml:15`). At step 2, run `scripts/build_faq.R` and commit `dashboard/_faq.md` together with
  `faq/values.json`. Step 0's allowed diff against `origin/main` also includes `faq/values.json`, `dashboard/_faq.md` and,
  only when a fetch found a changed table, `faq/orbit_times.csv`.
- **F20.** Consequence (1) is corrected: under `faq_orbit_max_age_d` the cached branch makes no request and only
  `commit_at_rebuild` changes. After the age limit, the run makes one small request. If the table changed, it rewrites the
  committed `faq/orbit_times.csv` (report it to the owner as a changed fact) and writes the gitignored sidecar
  `data/faq/orbit_last_checked`.

Gate expectation from the review: `tar_outdated(names = faq_values_file)` in the store clone should list only `faq_*`,
`cfg_faq` and `cfg_forecast`; anything else upstream (`fetched`, `stacked`, `cadences`, `control_claims`, `other_sectors`)
stops the build as INDETERMINATE.

### 2026-11-17: build notes

- The round deals the first template of each format before any format's second, so a short round holds every format (test 20). Before this, alphabetical dealing cut `term-describe` from a 10-question round.
- `quiz_pair_ratio_min` is 1.3 in `config.R` (the first draft's 1.1 gave a pool of over a thousand near-ties).
- Cost of the second build (`plans/run_log.csv`, stages `dashboard` and `dashboard-artifact`): artifact build 3.0 s to 3.9 s, artifact checks 181.9 s to 190.8 s, artifact folder 42,004,298 to 42,119,368 bytes, site render 7.2 s, site checks 2.7 s.
- Appending to `plans/run_log.csv` makes `in_run_log` and `plan_0011` outdated; that is the append, not a change to the quiz.
- The browser check for the quiz is `scripts/check_quiz_browser.mjs` (output `plans/quiz_browser_check.csv`), run in both builds.
