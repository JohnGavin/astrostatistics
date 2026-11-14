# Open issues

**Frozen archive (2026-11-14).** Issues now live on GitHub Issues
(<https://github.com/JohnGavin/astrostatistics/issues>). Nothing new is added
here. The `#N` numbers in this file and in code comments ("ISSUES.md #9") are
the old local IDs, not GitHub numbers; the mapping table below gives the
GitHub issue for each one that was still open. The repo will become public,
so nothing personal, private or confidential goes in here.

The table is the reading order; the issues stay in numeric order underneath it.

## Mapping to GitHub issues (2026-11-14)

Local ID in this archive, and the GitHub issue that carries it forward.

| Local | GitHub | Title |
|------:|--------|-------|
| #1 | [#5](https://github.com/JohnGavin/astrostatistics/issues/5) | [local #1] Charter: a reusable transit-search pipeline |
| #2 | [#6](https://github.com/JohnGavin/astrostatistics/issues/6) | [local #2] TESS data products: categories, sizes, starting layer |
| #3 | [#7](https://github.com/JohnGavin/astrostatistics/issues/7) | [local #3] Why the search is slow, and the levers |
| #4 | [#8](https://github.com/JohnGavin/astrostatistics/issues/8) | [local #4] Stack: T over Nix, R first, compiled kernel for the search |
| #5 | [#9](https://github.com/JohnGavin/astrostatistics/issues/9) | [local #5] Output hierarchy and dashboard |
| #7 | [#10](https://github.com/JohnGavin/astrostatistics/issues/10) | [local #7] Storage prototype: does parquet + duckdb on Hugging Face scale? |
| #27 | [#11](https://github.com/JohnGavin/astrostatistics/issues/11) | [local #27] Sector 110 out-of-sample test and the 11.13 d signal (carried over from #26) |
| #28 | [#12](https://github.com/JohnGavin/astrostatistics/issues/12) | [local #28] The backtest PASS cannot fail: its forecast is wider than the period |
| #29 | [#13](https://github.com/JohnGavin/astrostatistics/issues/13) | [local #29] The naive forecast uses scaled errors; plan 0026 says unscaled |
| #30 | [#14](https://github.com/JohnGavin/astrostatistics/issues/14) | [local #30] The uncertainty of the pre-registered times is unknown |
| #31 | [#15](https://github.com/JohnGavin/astrostatistics/issues/15) | [local #31] The Predictions page is not browser-checked and the artifact is stale |
| #32 | [#16](https://github.com/JohnGavin/astrostatistics/issues/16) | [local #32] Dated note on plan 0026: too-wide forecasts are INDETERMINATE; naive deviation |
| #33 | [#17](https://github.com/JohnGavin/astrostatistics/issues/17) | [local #33] Draw the forecast as weighted peaks, not one dot with bars |
| #34 | [#18](https://github.com/JohnGavin/astrostatistics/issues/18) | [local #34] Signal B (11.13 d) search and frozen forecast |
| #35 | [#19](https://github.com/JohnGavin/astrostatistics/issues/19) | [local #35] ExoFOP requests under plan 0027 |
| #36 | [#20](https://github.com/JohnGavin/astrostatistics/issues/20) | [local #36] Point-in-time record of every forecast, to measure drift |
| #37 | [#21](https://github.com/JohnGavin/astrostatistics/issues/21) | [local #37] The signal B gate used a survey-wide cutoff, too strict for checking one known signal |

## Priority order (2026-10-21)

| Rank | Issue | Theme | Blocked by | Effort |
|------|-------|-------|------------|--------|
| 1 | #1 — charter: a reusable transit-search pipeline (this study is only the prototype) | Scope | — | Small |
| 2 | #2 — TESS data products: what exists, sizes, which layer to start from | Data | — | Done (survey); open for HF layout |
| 3 | #4 — stack: T over Nix, R first, compiled kernel for the search | Stack | #1 | Medium |
| 4 | #3 — why the search is slow, and the levers | Compute | #4 | Small (benchmark done) |
| 5 | #5 — output hierarchy and dashboard (reuse an existing dashboard) | Output | #2, #4 | Medium |
| 2a | #7 — storage prototype: does parquet + duckdb on Hugging Face scale? | Data | #2 | Medium |
| — | #6 — tidy the personal notes file (outside the repo) | Housekeeping | — | Small |
| — | #8 — store whole-number IDs as integers, not DOUBLE — CLOSED 2026-10-31 | Data | — | Small |
| — | #9 — positive-control claims are typed by hand (no machine-readable source) — CLOSED 2026-11-05 | Data | — | Small |
| — | #10 — any `config.R` edit marks fetch and reduce outdated — CLOSED 2026-11-01 | Tooling | — | Small |
| — | #11 — staging and verify log under one stage name; verify exits FAIL after a PASS — CLOSED 2026-11-01 | Tooling | — | Small |
| — | #12 — code check reports an error at `R/hf_stage.R` (`star_blob_types`) — CLOSED 2026-11-01 | Tooling | — | Small |
| — | #13 — negative distance to a segment edge for two stars — CLOSED 2026-11-01 | Search | — | Small |
| — | #14 — one-star read from Hugging Face takes about 3.6 s, over the 2 s target — CLOSED 2026-11-03 | Output | — | Medium |
| — | #15 — single-event and edge signals above the cutoff (TIC 139670098, 358108279) — CLOSED 2026-11-01 | Search | — | Medium |
| — | #16 — the noise cutoff may be set by smoothly varying stars on the flipped side — CLOSED 2026-11-02 | Search | — | Medium |
| — | #17 — TIC 713222452: a real-looking 2.5% dip below the cutoff, star radius unknown — CLOSED 2026-11-02 | Search | — | Small |
| — | #18 — plots need a PNG device inside the Nix shell — CLOSED 2026-11-02 | Tooling | — | Small |
| — | #19 — glossary of technical terms with hover popups and worked formulas — CLOSED 2026-11-02 | Output | — | Medium |
| — | #20 — the Jupiter radius constant `RJUP_IN_RSUN` has no source — CLOSED 2026-11-03 | Data | — | Small |
| — | #21 — the shared glossary page is a hand-edited copy, not a build output — CLOSED 2026-11-03 | Output | — | Small |
| — | #22 — the solar-to-Earth radius ratio `SOLAR_TO_EARTH_RADII` is typed, not derived from cited constants — CLOSED 2026-11-03 | Data | — | Small |
| — | #23 — `measure_read_speed.R` overwrites its evidence files — CLOSED 2026-11-03 | Tooling | — | Small |
| — | #25 — CI on Linux: the HF-verify HTTP-path test fails — CLOSED 2026-11-07 | Tooling | — | Small |
| — | #24 — the noise cutoff at CCD scale is set by a heavy tail of flipped signals — CLOSED 2026-11-09 | Search | — | Medium |
| — | #26 — gaps against the published vetting of TIC 4206066 — CLOSED 2026-11-09 (pending items moved to #27) | Search | — | Medium |
| — | #27 — Sector 110 out-of-sample test and the 11.13 d signal | Search | Sector 110 release (check MAST from early December) | Medium |
| — | #28 — the backtest PASS cannot fail: its forecast is wider than the period | Forecast | — | Small |
| — | #29 — the naive forecast uses scaled errors; plan 0026 says unscaled | Forecast | — | Small |
| — | #30 — the uncertainty of the pre-registered times is unknown | Forecast | A request plan for one re-download | Small |
| — | #31 — the Predictions page is not browser-checked and the artifact is stale | Output | #33 | Small |
| — | #32 — dated note on plan 0026: too-wide forecasts are INDETERMINATE; naive deviation | Forecast | — | Small |
| — | #33 — draw the forecast as weighted peaks, not one dot with bars | Output | — | Small |
| — | #34 — signal B (11.13 d) search and frozen forecast: DONE 2026-11-10, outcome "no B forecast" (awaiting owner close) | Forecast | — | Medium |
| — | #35 — ExoFOP requests under plan 0027 (owner "go" 2026-11-10) | Forecast | — | Small |
| — | #36 — point-in-time record of every forecast, to measure drift | Forecast | — | Medium |
| — | #37 — the signal B gate used a survey-wide cutoff, too strict for checking one known signal | Forecast | — | Small |

## Groups by similarity, in priority order (2026-11-10)

Open issues: #1-#7, #27-#36.

| Group | Theme | Issues | Next step | Why this rank |
|---|---|---|---|---|
| 1 | Forecasts frozen before the Sector 110 release | #34 (done, no B forecast), #35 | #35 running (owner "go" 2026-11-10) | Hard deadline: worthless once the data is public |
| 2 | Forecast scoring rules | #32 (fixes #28, #29), #30 | Write #32's note before any Sector 110 fetch | A rule written after the data is post hoc |
| 3 | Forecast history | #36 | Design the vintage table | Needed before the forecast changes again |
| 4 | Predictions page | #33, then #31 | Peak chart, rebuild, browser check, publish | Publishing waits on #33 |
| 5 | Out-of-sample test | #27 | Check MAST weekly from early December | Blocked by the data release |
| 6 | Scale, hosting, reference | #7, #3, #4, #5, #1, #2, #6 | As in the 2026-11-09 table | Blocked by owner decisions |

## Groups by similarity, in priority order (2026-11-09, superseded)

Open issues: #1, #2, #3, #4, #5, #6, #7, #27. Local issues 0001-0005 are
closed (`issues/INDEX.md`).

| Group | Theme | Issues | Next step | Why this rank |
|---|---|---|---|---|
| 1 | Out-of-sample test | #27 (Sector 110, then the 11.13 d signal) | Check MAST weekly from early December | Blocked by the data release |
| 2 | Scale to a whole sector | #7, #3, #4 | Owner decision on Hub storage before the sector run | Blocked by an owner decision |
| 3 | Dashboard hosting | #5 | Waits on the repo going public and the 0.1.0 bump | Blocked by an owner decision |
| 4 | Scope and reference | #1, #2, #6 | Reference; #6 is the owner's private notes | No code |

## Groups by similarity, in priority order (2026-11-08, superseded)

Open issues: #1, #2, #3, #4, #5, #6, #7, #24, #26 and local issues 0001-0003
(`issues/INDEX.md`).

| Group | Theme | Issues | Next step | Why this rank |
|---|---|---|---|---|
| 1 | Evidence on main matches the code | issues/0001-0003 (merged 2026-11-08), roborev 15391, CSVs older than the data (plans/eb_vetting_checks.csv, plans/variable_flag_*.csv, plans/quality_flag_*.csv) | Offline subset run on main (branch upkeep-20261108); network targets wait on a request plan | Reproducibility: committed evidence must be what the code gives |
| 2 | Positive-control timing | #26 items 3 (B + C: per-transit times, hold-out prediction) | Pre-registered stage (branch transit-timing) | Next of #26's list not blocked by a release; unblocks item 4 (11.13 d) |
| 3 | Out-of-sample test | #26 item 1 (Sector 110) | Check MAST weekly from early December | Blocked by the data release |
| 4 | Noise cutoff at CCD scale | #24 | Concluded (plan 0022, owner decision 2026-11-07: stop); awaiting owner close | No work left |
| 5 | Scale to a whole sector | #7, #3, #4 | Owner decision on Hub storage before the sector run | Blocked by an owner decision |
| 6 | Dashboard hosting | #5 | Waits on the repo going public and the 0.1.0 bump | Blocked by an owner decision |
| 7 | Scope and reference | #1, #2, #6 | Reference; #6 is the owner's private notes | No code |

## Groups by similarity, in priority order (2026-11-04, after `ccd-search`, superseded)

Open issues only: #1, #2, #3, #4, #5, #6, #7, #9, #24.

| Group | Theme | Issues | Next step | Why this rank |
|---|---|---|---|---|
| 1 | Is the noise cutoff valid at scale? | #24 | Pre-registered diagnosis of the flipped tail: are the high flipped events shared in time across stars; does masking shared cadences or cross-star detrending bring the tail down without losing injections | Reproducibility and correctness: at CCD scale the cutoff passes fewer real stars than noise alone would, so every larger run's result depends on this |
| 2 | Positive-control evidence | #9 | Done 2026-11-04: one reader, main rebuilt, control and cutoff unchanged. Left: a noise-only false-alarm rate at the 2018 period; `n_tests` has no source | Only science questions remain, none blocking |
| 3 | Scale to a whole sector | #7, #3, #4 | Sector plan: per-detector folders, a sector index, the Hub storage limit, compaction for cross-star reads. Run it only after group 1 (a sector search with an unexplained cutoff would repeat the problem 16 times) | Search (about 18 h) and fetch (about 43 h) are measured; the run itself is a large download and upload, so it waits on the owner and on group 1 |
| 4 | Dashboard hosting | #5 | Waits on the repo going public and the 0.1.0 bump | Blocked by an owner decision |
| 5 | Scope and reference | #1, #2, #6 | Reference; #6 is the owner's private notes | No code |

## Groups by similarity, in priority order (2026-11-04, morning, superseded)

Open issues only: #1, #2, #3, #4, #5, #6, #7, #9. Ranked by the project
priorities (reproducibility, safety, privacy, simplicity), then by whether the
next step is concrete and unblocked.

| Group | Theme | Issues | Next step | Why this rank |
|---|---|---|---|---|
| 1 | Scale to a whole sector | #7, #3, #4 | Plan the sector run before building it: one folder per detector, a sector index, the Hub storage limit (~53 GB), compaction for cross-star reads (#7). Measure the BLS search time per star at sector scale with the two-pass grid, then decide whether the remaining levers (binning, a cheap first pass) or a compiled kernel (#4) are needed | One CCD is done and accepted (plan 0020). The sector is the project's goal, and the fetch (~43 h) and the search are now its two costs. #3 and #4 are the same question: is the search fast enough for 628,730 stars? |
| 2 | Positive-control evidence | #9 | Make `read_qlp_fits()` call `read_qlp_fits_any()` at the next sample rebuild; record the 2018 result as final (INDETERMINATE by the rule, outranked in the fold) or test it with a noise-only rate at that period | The values the control rests on are checked where a source exists. What is left is one small code change and one open science question (`n_tests` has no machine-readable source) |
| 3 | Dashboard hosting | #5 | Waits on the repo going public and the 0.1.0 bump | Blocked by a decision that is the owner's |
| 4 | Scope and reference | #1, #2, #6 | #1 and #2 are reference (update #2's layout section with the shard layout); #6 is the owner's private notes, outside the repo | No code; #6 is not this repo's work |

## Groups by similarity, in priority order (2026-11-03, superseded)

Open issues only. Same order of priorities as before (reproducibility, safety,
privacy, simplicity), then size.

| Group | Theme | Issues | Why this rank |
|---|---|---|---|
| 1 | Evidence and values that can drift or vanish | #22, #23, #21, #9 | A typed constant, a script that overwrites its own evidence, a published page the privacy scanner blocks, and an open control result: each weakens what the stored results rest on |
| 2 | Search compute | #3, #4 | The period grid is the first lever not yet measured; the stack question (#4) waits on it |
| 3 | Storage scale | #7 | The one-CCD slice needs a ~57 GB download and an upload to Hugging Face before it can be measured |
| 4 | Dashboard hosting | #5 | Waits on the repo going public and the 0.1.0 bump |
| 5 | Scope and reference | #1, #2, #6 | Charter and survey are reference; #6 is the owner's private notes, outside the repo |

## Groups by similarity, in priority order (2026-11-02, superseded)

Open issues only. Order follows the owner's priorities (reproducibility,
safety, privacy, simplicity), then size.

| Group | Theme | Issues | Why this rank |
|---|---|---|---|
| 1 | Values with no machine-readable source | #20, #9 | A number the pipeline reports rests on a typed constant or a typed claim; fixing it changes stored results, so it comes before anything built on them |
| 2 | Published pages that are not build outputs | #21 | The shared glossary page was made by hand from the build output, so it can drift from the repo; caption links and link checks belong to the same build |
| 3 | Read speed and storage scale | #14, #7 | Needed before the next stage (one CCD, ~39k stars) and for the browser; #7's one-CCD slice needs an "upload" before it can be measured on Hugging Face |
| 4 | Search compute and stack | #3, #4 | Large; the period grid and kernel choices wait on #7's scale numbers |
| 5 | Dashboard hosting | #5 | Waits on the repo going public and the 0.1.0 bump |
| 6 | Scope and reference | #1, #2, #6 | Charter and survey are reference; #6 is the owner's private notes, outside the repo |

Previous grouping (2026-10-31): 1 tooling #10 #11 #12; 2 search correctness
#13 #15 #9; 3 speed #14 #3 #7 #4; 4 dashboard #5; 5 reference #1 #2 #6.

## Groups by similarity, in priority order (2026-10-31, superseded)

| Group | Theme | Issues | Why this rank |
|---|---|---|---|
| 1 | Pipeline tooling that misreports or wastes work | #10, #11, #12 | Small, and each one makes later evidence less trustworthy: a false "outdated", a FAIL exit after a PASS, a standing code-check error |
| 2 | Search correctness and vetting | #13, #15, #9 | The results themselves: an impossible negative distance, signals carried by one edge event, and the hand-typed control claims |
| 3 | Speed and scale | #14, #3, #7, #4 | Needed before the next stage (one CCD, ~39k stars) and for the browser target |
| 4 | Dashboard and publishing | #5 | Deferred pages and hosting; waits on the repo going public |
| 5 | Scope and reference | #1, #2, #6 | Charter and survey are reference; #6 is the owner's private notes, outside the repo |

Origin: moved here from [JohnGavin/llm#1505](https://github.com/JohnGavin/llm/issues/1505)
on 2026-10-21. That issue should be closed from an llm session.

---

## 1. Charter: a reusable transit-search pipeline

**Sources** (read 2026-10-21):

- Gizmodo, 2026-10-09: <https://gizmodo.com/did-claude-help-an-amateur-astronomer-discover-a-new-planet-2000824393>
- TESS Sector 98: <https://tess.mit.edu/observations/sector-98/>

**What the article describes.** An amateur with no telescope used AI coding
agents (Claude Code, Codex and one other) on public
[Transiting Exoplanet Survey Satellite (TESS)](https://tess.mit.edu/) data
from Sector 98. He reported one candidate, TIC 4206066: a dip every 3.18 days,
consistent with a planet about 1.4 Earth radii. Claude Code ran 74 tests,
mostly trying to disprove the signal. The same dips appear in the star's 2018
and 2020 data. Predicted transit times were posted on Zenodo before new TESS
2-minute observations (31 Oct to 26 Nov 2026), so the prediction can fail.
The expert caveat: ruling out false positives (eclipsing binaries, light
from a neighbouring star) is the hard part, and AI does not solve it. The
article gives no code, algorithm or compute details.

**What this project is.** We are not replicating that study. The product is
the **pipeline**: ingest a large set of light curves, search each for
periodic dips, score and vet the signals statistically, and present them
in a drill-down dashboard. Sector 98 is the prototype dataset only; the
pipeline must be dataset-agnostic so the real analysis can run on a dataset
we choose, independently of his.

**Question.** Can a reproducible, tested pipeline find and rank periodic
transit-like signals across hundreds of thousands of light curves, with
honest false-alarm rates?

**Out of scope.**

- Confirming planets (needs follow-up spectroscopy and radial velocities).
- Reproducing TIC 4206066. Use it as a positive control only if it costs
  little (one star, one public file); drop it if it distracts.
- Building our own photometry from pixel images (see #2).
- Full astrophysical false-positive vetting (centroid shifts, Gaia
  neighbours) in the prototype. Park it as a later stage.

**Done (prototype).** One sector processed end to end; injection-recovery
gives detection efficiency and false-alarm rate; dashboard shows the
hierarchy in #5.

**Audience.** Us first; public repo later.

**Amendment 2026-11-14 (owner decision): the single-star forecast is a bounded
side study.** Since this charter was written, the positive control TIC 4206066
grew into a forecasting strand (#27-#37: transit-time forecasts for Sector 110
frozen before its release, their scoring rules, the ExoFOP forecast, the
forecast history, the Predictions page). That is more than the cheap control
allowed above, so it is now in scope, with a fixed end:

- It ends once the Sector 110 forecasts are scored under the rules written
  before the data (plan 0026 and its dated notes). After that, no new forecast
  work on this star; the work goes back to the pipeline (#3, #4, #5, #7).
- Until then, new work on this star is limited to what scoring needs: freezing,
  recording and scoring the forecasts, and showing them.
- Anything beyond that (new signals, new stars to forecast, other sectors)
  needs a new owner decision and its own charter line.

---

## 2. TESS data products: categories, sizes, starting layer

Measured 2026-10-21 for Sector 98. File counts come from the MAST bulk
download scripts. Per-file sizes come from HEAD requests on 2 sampled files
(3 for QLP). **Totals are estimates (count × sampled size)**; target pixel
files vary a lot in size, so their total is a range.

Grouped by similarity, ordered from simplest to most complex to use:

| Group | Product | Files (stars) | Sampled size / file | Est. total | What it is |
|---|---|---|---|---|---|
| **A. Catalogues** | QLP target list `s0098.csv` | 628,730 rows | — | ~MB | TIC id, RA, Dec per star |
| | 2-minute target list | ~13,000 rows | — | ~MB | stars chosen for 2-min cadence |
| **B. Pipeline verdicts** | SPOC Data Validation (DV) reports (`dv`) | 5,517 files | 8–13 MB (PDF) | tens of GB | NASA's own transit search: threshold-crossing events, fits, diagnostics |
| **C. Light curves** (1-D time series) | SPOC 2-min (`lc`) | 12,992 | 4.16 MB | ~54 GB | flux every 2 min, ~41k rows |
| | SPOC 20-s (`fast-lc`) | 2,435 | 24.8 MB | ~60 GB | flux every 20 s |
| | QLP FFI light curves (200 s) | 628,730 | 1.46 MB | ~918 GB | flux every 200 s, 24,165 rows × 14 cols |
| **D. Pixel cut-outs** | 2-min target pixel files (`tp`) | 13,000 | 101–665 MB | ~1.3–8.6 TB | small image stamp per star per cadence |
| | 20-s target pixel files (`fast-tp`) | 2,438 | ~717 MB | ~1.75 TB | same at 20 s |
| **E. Full-frame images** | calibrated FFIs (`ffic`) | 386,616 | 35.5 MB | ~13.7 TB | whole CCD every 200 s, 16 CCDs |
| | raw FFIs (`ffir`) | 386,616 | 17.8 MB | ~6.9 TB | uncalibrated |

Abbreviations: Mikulski Archive for Space Telescopes
([MAST](https://archive.stsci.edu/)); Science Processing Operations Center
([SPOC](https://heasarc.gsfc.nasa.gov/docs/tess/pipeline.html)) pipeline;
Quick-Look Pipeline ([QLP](https://archive.stsci.edu/hlsp/qlp));
full-frame image (FFI); high-level science product (HLSP).

**Findings.**

- For Sector 98 only QLP has FFI light curves on MAST. Other HLSPs stop
  earlier: TESS-SPOC at s0085, TGLC at s0055, GSFC-eleanor-lite at s0026.
- QLP covers 628,730 stars, not the article's 126,000. Which subset the
  article used is **INDETERMINATE** (perhaps a magnitude cut).
- Group B matters: SPOC already runs a transit search on the 2-min stars.
  Its threshold-crossing events are a ready benchmark for our pipeline.

**Decision: start at group C (light curves).** Groups D–E mean doing our
own photometry, which is out of scope (#1).

**Storage (no local datasets).** Follow an existing data project's pattern: raw
FITS stays at MAST; a fetch step outside the pipeline writes slim parquet
(time, flux, flux_err, quality, plus star id) partitioned by sector and
camera/CCD, uploaded to Hugging Face, read through duckdb `hf://`.
Rough size for QLP S98: 628,730 × 24,165 ≈ 15.2 billion rows; at ~20 bytes
per row that is ~300 GB before parquet compression. **Unmeasured:** convert
one CCD and record the real parquet size before deciding whether to bin
(30-min bins cut rows ~9×) or keep full cadence.

---

## 3. Why the search is slow, and the levers

**A light curve is small** (24,165 rows for one QLP star). The cost is the
search: box least squares (BLS) tests every trial period × every trial
duration × every phase against all points.

**Benchmark, 2026-10-21** (astropy 8.0.0 `BoxLeastSquares`, `method="fast"`,
one core, Apple M2 Max, synthetic 24,165-point light curve with an injected
3.18-day transit):

```
n_points=24165 n_periods=203369 n_durations=5 seconds=10.35 best_period=3.1800
```

The injected period was recovered (positive control). Script:
`bench/bls_bench.py` (to be committed with the first code).

Projection on this one laptop (12 cores): 628,730 stars × 10.35 s / 12
≈ 6 days; 126,000 stars ≈ 30 hours. Projections only.

**Levers** (none measured yet):

- Period grid: `autoperiod(frequency_factor=1)` gives 203k periods. A grid
  tuned to the baseline (Ofir 2014) should be far smaller.
- Bin to 10–30 min before searching (transits last hours).
- Compiled kernel (Rust or C++) on a binned, phase-folded grid.
- Parallel: crew workers locally, or a GitHub Actions matrix per CCD.
- Cheap first pass (coarse BLS on everything), expensive pass (fine grid,
  transit model fit) only on the top few percent.

**Status 2026-11-03: period-grid lever measured on branch `period-grid`, not
merged.** Plan [plans/0018-period-grid.md](plans/0018-period-grid.md): prediction
and decision rule committed before any run, results in `plans/period_grid_*.csv`.
An Ofir (2014) grid (re-implemented from the paper, `R/period_grid.R`) uses 21 to
30 times fewer trial periods on real binned stars and cuts BLS time by a median
of about 16 (range 11 to 20). It recovers 206 of 300 injections against 215 with
`autoperiod`; the rule allowed 3 fewer, so the decision is **do not adopt**. The
positive control is recovered at rank 2 with both grids. `bls_period_grid =
"autoperiod"` stays the default; the new settings rerun the search targets once
with identical results. Not yet known: why 7 to 11 injections drop with every Ofir
setting, and whether recovery at a fixed false-alarm rate (not a fixed SNR)
differs.

---

## 4. Stack: T over Nix, R first, compiled kernel for the search

**R packages that exist** (checked against CRAN, r-universe and nixpkgs
`rPackages`, 2026-10-21):

| Need | R package | In nixpkgs | Note |
|---|---|---|---|
| Read FITS | `FITSio` | yes (2.1-6) | pure R; `Rfits` (ASGR, CFITSIO) is faster but not in nixpkgs |
| Periodograms | `RobPer` | yes (1.2.3) | fits periodic **step** functions to light curves (box-like); robust regression, slow per period |
| | `lomb`, `peacots`, `spectr` | yes / yes / — | Lomb-Scargle; `peacots` tests periodogram peaks under red noise |
| Coordinates, time | `celestial`, `astroFns`, `SPADAR` | yes | |
| Exoplanet catalogues | `exoplanets` (rOpenSci), `REXoplanets` | yes | NASA Exoplanet Archive; for known-object cross-match |
| Bayesian fit | `brms`, Stan | `brms` yes; `cmdstanr` no | transit model fit on shortlisted signals |
| Pipeline / data | `targets`, `crew`, `duckdb`, `arrow` | yes | as in other projects |
| Compiled code | `rextendr` (Rust), `Rcpp` | yes | |

**Gap:** no R package does fast BLS or the Mandel–Agol transit light-curve
model. Both are short, well-documented algorithms (Kovács et al. 2002;
Mandel & Agol 2002). Per our zero-trust rule we would re-implement them
from the papers rather than copy code. A Rust BLS kernel via `rextendr`
fits the "compiled language for speed" idea.

Python (astropy, lightkurve) stays useful as an **oracle**: run both on the
same light curves and require agreement, so our kernel is tested against an
independent implementation.

**T language as the base layer?** Plausible. An existing T project is the
precedent: `tproject.toml` declares R and Python dependencies over Nix,
fetch happens outside the sandbox (T nodes have no network), analysis
inside, outputs to parquet. That split matches this project: fetch from
MAST → parquet on HF (outside); search, vetting and dashboard data (inside).
Open questions: T's one-data-frame-per-node Arrow serializer versus large
per-star outputs (options below); whether a Rust crate can be a node dependency or must be
wrapped as an R package; T-lang closure-rebuild shellHook (llm#303).

**`rextendr`** (CRAN, in nixpkgs as 0.5.0) is to Rust what Rcpp is to C++:
it scaffolds an R package whose functions are written in Rust using the
`extendr` crates, compiles them with cargo, and generates the R wrappers
(`rextendr::use_extendr()` for a package, `rust_function()` for a quick
inline function). The result is an ordinary R package, so a T node or a
targets step calls it like any other R function. Needs `rustc` and `cargo`
in the Nix shell.

**Per-star output versus one table per T node** (user idea, 2026-10-21):
write a DSL class derived from `data.frame` that carries the extra levels
and models. Options to compare:

1. **One table per hierarchy level** (cadences, events, signals, stars)
   joined by keys. Each T node returns one plain table, so no serializer
   problem; the hierarchy in #5 is just the join path.
2. **Nested data.frame subclass** (S7 or vctrs) with list-columns for
   events/signals and fitted models. Nicer to use; must test that Arrow
   IPC round-trips the list-columns and the class attribute.
3. Option 1 as storage, option 2 as the user-facing view built from it.

Test before choosing: does an R data.frame subclass with list-columns
survive T's `^arrow` serializer with its class intact?

**Decided (2026-10-29):** no separate timing study of reticulate against
plain Python. Once the pipeline runs on T, the only use for the
reticulate path is to cross-check its results against astropy called
directly inside a T node.

---

## 5. Output hierarchy and dashboard

Reuse an existing private dashboard project (session → drill → rally →
stroke): a page per hierarchy level, a chart catalogue
driving tabsets, Shiny drill-down. The hierarchy maps cleanly:

| Template level | Light curves | Grain | Example page content |
|---|---|---|---|
| Stroke | **Cadence**: one flux measurement | one row (200 s) | raw and detrended flux, quality flags |
| Rally | **Transit event**: one dip | a few hours of cadences | depth, duration, shape (U vs V), per-event SNR |
| Drill | **Signal**: events sharing a period | a period/epoch/duration triple | folded light curve, odd/even depths, BLS power, false-alarm probability |
| Session | **Star × sector**: one light curve | ~57 days | all signals for the star, noise level, stellar parameters |
| (season / career) | **Star across sectors**, or **sector** across stars | multi-sector | signal persistence across years; sector-level detection efficiency |

Pipeline targets would mirror the levels: `cadences` (ingest/detrend) →
`events` → `signals` (search + score) → `stars` (summaries) →
`sector_summary` (injection-recovery, false-alarm calibration).

**Decided (2026-10-29):**

- Build: a Quarto dashboard whose charts run in the browser (OJS cells)
  and query the Hugging Face parquet through duckdb-wasm.
- Template for layout, style, formatting and simplicity: the tennis
  project's "Tennis Trends" artifact. Re-implement its layout here; do not
  copy its code or data.
- Hosting: later, when this repo goes public, or alongside a public API
  and R package as the tennis project is doing.
- Order: (1) one-star read under 2 s in the browser, (2) audit every
  template component (use / not applicable), (3) build.

---

## 6. Tidy the personal notes file (outside the repo)

`astrostatistics.md` is a symlink to a personal notes file outside this
repo. It is gitignored and stays private. It also holds links unrelated to
astrostatistics (the sections from line 12 onwards). Move those to their
own notes so this file holds only astrostatistics references, and so
nothing unrelated is one `git add -f` away from a public repo.

Done when: the notes file holds only astrostatistics links, and the moved
links are reachable from wherever they now live.

---

## 7. Storage prototype: does parquet + duckdb on Hugging Face scale?

Plan: [plans/0007-precompute-and-host.md](plans/0007-precompute-and-host.md).

The full QLP Sector 98 set is ~918 GB as FITS (#2). That may be too big for
the parquet-on-Hugging-Face plus duckdb pattern used elsewhere. Prove it on
a slice before committing to it.

**Prototype.** One slice, e.g. one camera/CCD (about 1/16 of the sector,
~39k stars, ~57 GB as FITS: an estimate from #2). Measure:

- parquet size at full cadence and at 10- and 30-minute bins
- upload time to Hugging Face, and any repo or file limits hit
  (check HF's current published limits; not yet checked)
- duckdb `hf://` query time for: one star; one CCD's summary; a filter
  that prunes partitions versus one that scans everything

**Design idea to test alongside.** The cadence level may not need hosting
at all: fetch each star's FITS from MAST, search it, and keep only the
derived levels (events, signals, star summaries), which are small. Then only the derived tables go to Hugging Face, plus the
cadence data for the stars with a signal worth drilling into (a small
fraction).

A browser cannot fetch from MAST directly: a cross-origin request on
2026-10-22 returned no `Access-Control-Allow-Origin` header, so a static
or Shinylive page would be blocked. Live per-star fetching works only from
a server (a Shiny server running R). One QLP star is one 1.46 MB file.

Binning means averaging consecutive 200 s points in software after
download; the exposure is unchanged. It is safe while bins stay well under
the transit duration (hours); 30-min bins start to blur ingress and egress.

**Status note 2026-11-02 (branch `read-speed`): projection for one CCD (~39,000 stars), not a
measurement.** Method: bytes per sampled star from the 1,000-star prototype times 39,000;
parquet footer scaled with the row-group count; read times from the measured ones plus the extra
bytes at 0.03 to 0.14 s per MB. Full cadence 3.97 GB, 10-minute bins 1.48 GB, 30-minute bins
0.53 GB, per-star file 3.16 GB, stars table with index 2.55 MB. One star: DuckDB query about
3.1 to 3.8 s (grows with the footer); per-star file about 0.9 to 1.1 s for the first star
including the index, 0.42 s after. Details in [plans/0017-read-speed.md](plans/0017-read-speed.md).
Hosting limits and an upload of the slice are still not checked or measured.

**Then.** When we move to our own dataset or problem, filter to a scale
the measured limits allow (magnitude cut, star type, sky region, binned
cadence) and record the filter in the charter (#1).

---

## 8. Store whole-number IDs as integers, not DOUBLE

Opened 2026-10-29. In the hosted dataset (Hugging Face commit `91a0f39`),
whole-number columns are stored as DOUBLE (64-bit floating point):

| Column | Tables |
|---|---|
| `tic_id` | every table except `threshold` |
| `camera`, `ccd` | `stars`, `manifest` |
| `cad_offset`, `cad_bytes`, `cad_rows` | `stars` |

Why it matters: a floating-point join key can mismatch after a lossy
conversion, and DOUBLE costs more bytes than a 32-bit integer for
`camera` and `ccd`. Byte offsets in a full-sector `.bin` can pass
2,147,483,647 (the 32-bit signed limit), so they need BIGINT (64-bit
integer). For `tic_id`, check the largest id in the TIC catalogue before
choosing INTEGER or BIGINT; if unsure, BIGINT.

Origin found (plans/0012-integer-ids.md): `tic_id` is `as.numeric()` in the
target-list read; `camera`, `ccd` come from the FITS header read; `bytes`
is a file size; `cad_*` are doubles in the `.bin` index builder.

Do it at the next full restage, not as a patch, because every table and
the `.bin` index change together.

Status (2026-10-31): CLOSED. Merged to main and uploaded as Hugging Face
commit `33556bc`; `verify_hf.R` against the hosted copy passes (run log
`1c-int-verify`), and the hosted `stars.parquet` reads back `tic_id`,
`camera`, `ccd`, `cad_bytes`, `cad_rows` as INTEGER and `cad_offset` as
BIGINT. Earlier status, kept for the record: done locally on branch
`integer-ids` before the merge. Types
(`WHOLE_NUMBER_TYPES`, R/schema_types.R): `tic_id` INTEGER (largest id in the
target list is below the 32-bit limit; a larger id stops the write), `camera`,
`ccd`, `bytes`, `cad_bytes`, `cad_rows` INTEGER, `cad_offset` BIGINT. Set at
the write, not at the source, because a source change would re-download all
1,000 stars. Values proven equal to the old tables, join counts equal, local
`verify_hf.R` and the upload dry run pass (plans/int_ids_compare.csv). Close
after the merge and the upload (`APPLY=1`) plus `verify_hf.R` against Hugging
Face.

Done when:

- the columns above are integers in every hosted table, with types set
  in one place in the code;
- a test fails if any of them is written as DOUBLE (checked failing once
  on purpose);
- joins between `stars`, `signals`, `events` and `cadences` return the
  same row counts as before;
- `verify_hf.R` passes against the new upload, and the size change per
  file is recorded in `plans/run_log.csv`.

---

## 9. Positive-control claims are typed by hand (no machine-readable source)

Opened 2026-10-30. Plan: [plans/0011-positive-control.md](plans/0011-positive-control.md).

The positive control (does our unchanged pipeline find the signal the
article in #1 reports for its candidate star?) compares our result with
values the article states in prose: the star, the period, the planet
size, the other years with the same dips, the number of tests and the
window of the new observations that test the posted prediction. The
article publishes no table, catalogue entry or data file, so these values
are typed by hand.

They have one home: `controls/article_claims.csv` (it carries the
`# MANUAL: no source` line; `read_control_claims()` in `R/control.R`
refuses the file without it). The pipeline, tests, plan 0011 and the
dashboard's Positive control page read them from there; none of them types
a second copy.

Done when: the claims come from a machine-readable source instead (for
example a TESS Object of Interest (TOI) or ExoFOP (Exoplanet Follow-up
Observing Program) entry for the star, or the Zenodo record of the
prediction), read by a parser with tests; or the control is dropped (#1
says to drop it if it distracts).

Status (2026-11-01): partly done and merged to main, not closed (open
until the radius, `n_tests` and `other_years` have a source or are dropped).
Sources searched, read-only GETs on 2026-11-01:
- ExoFOP TOI table, `https://exofop.ipac.caltech.edu/tess/download_toi.php?sort=toi&output=csv`:
  HTTP 200, 8,152 lines; no row for TIC 4206066.
- ExoFOP CTOI (community TOI) table, `https://exofop.ipac.caltech.edu/tess/download_ctoi.php?sort=ctoi&output=csv`:
  HTTP 200, 5,140 lines; no row for TIC 4206066.
- ExoFOP target page, `https://exofop.ipac.caltech.edu/tess/target.php?id=4206066`:
  HTTP 502 (bad gateway from the host); not read, to retry.
- Zenodo, `https://zenodo.org/api/records?q="TIC 4206066"&size=10`: 5 records, of
  which three concern this star: 23175179 (pre-registration of the Sector 110
  test, CC BY 4.0, a ZIP holding `ephemeris_final.json`), 22967456 (the preprint,
  a PDF) and 22999133 (supporting data: a README and three ZIPs).
- Read: the README of 23175179 and of 22999133, and `ephemeris_final.json` from
  inside the 23175179 ZIP. Not read: the preprint PDF and the three ZIPs of
  22999133; that README says the radius comes from
  `02_transits_A/from_T2_A_shape/out/r03_derived.json` in one of them, a
  candidate source for the radius, not yet fetched.
What a machine-readable source now covers: the period of the 3.18 d signal and
the predicted transit dates (the Sector 110 window). `R/prereg.R` reads
`ephemeris_final.json` (the ZIP is checked against the record's own md5; a
failed fetch is INDETERMINATE with its reason) and the `claims_check` target
compares it with `controls/article_claims.csv`; `plans/claims_check.csv` shows
period and window AGREES. Radius, `n_tests` and `other_years` are listed as NOT
CHECKED; the claims file stays hand-typed (its `# MANUAL: no source` line stays).

Status (2026-11-02): done on branch `sources`, not closed until merged. The
claims file stays hand-typed (the `# MANUAL: no source` line stays), but two
more claims now have a check, and one is left open on purpose.
- Radius: `fetch_prereg_radius()` (`R/prereg.R`) reads the record's file list
  and sizes first (the ZIP that holds `r03_derived.json` is 6,960,497 bytes,
  well under the 300 MB limit in `config.R`), downloads only that ZIP, checks
  its md5 against the record's, extracts the one JSON into an empty directory
  under `data/` (deleted afterwards; nothing from the ZIP is run) and reads
  the entry the README names as the headline radius. Source: 1.3854 +/- 0.0801
  Earth radii; claim 1.4. AGREES (difference 0.0146, limit 0.05, half the
  claim's last digit). A failed fetch or a ZIP over the limit is INDETERMINATE
  with its reason. Tests use a small fixture written for them.
- Other years: plan 0011's amendment, rule and prediction committed before any
  earlier sector was fetched. MAST (`R/other_years.R`) lists QLP light curves
  for Sector 6 (2018) and Sector 32 (2020); the pipeline's own fetch and search
  run on them. Older QLP files name the flux `KSPSAP_FLUX`, not `DET_FLUX`: a
  reader for both (`read_qlp_fits_any()`) was added without editing
  `read_qlp_fits()`, which would have marked the 1,000-star sample outdated.
  Result by the rule: 2020 RECOVERED (rank 1, 3.183 d, SNR 6.6, 369 ppm);
  2018 not searched (`seg_min_points` counts cadences, so a 30-minute sector
  loses every segment), so the claim is INDETERMINATE with that reason. Post
  hoc variant (segment minimum scaled to the cadence, its own row, prediction
  committed before it was run): Sector 6 NOT RECOVERED (top periods 11.12,
  9.09, 5.69 d), so the variant row is DISAGREES for 2018. Not a verdict on the
  article (different light-curve product, one short sector); see the plan.
- `n_tests` stays NOT CHECKED: no machine-readable source was found, and it is
  not transcribed from the PDF.
- To do (not done): fold the Sector 6 light curve at the claimed period to see
  why it is not in the top three; make `read_qlp_fits()` call
  `read_qlp_fits_any()` at the next rebuild of the sample.

Status (2026-11-03): merged to main; kept open. On main 3,168 R tests pass with
0 skips and `tar_outdated()` is 0. Open on the 2018 result (INDETERMINATE by
the rule, DISAGREES in the post hoc variant) and on `n_tests` (NOT CHECKED).

Status (2026-11-03, later): Sector 6 folded at the claimed period on branch
`typed-constants`, not merged. Expectation and outcome rules were committed in
plan 0011 before the fold (`R/fold_sector.R`, `scripts/fold_sector6.R`,
`plans/fold_sector6.csv`; figure regenerated into gitignored `data/inspect/`).
At the best trial within 1% of the claim (3.162 d) Sector 6 shows a 547 +/- 94
ppm dip, SNR 5.9, 4 of 6 predicted events with data, against 369 +/- 56 ppm
in Sector 32. Its BLS power (5.86) is below the third peak (7.97) but above
91.2% of the grid. Outcome by the rules: H3 (a dip of the 2020 size is there,
but short high-power peaks with few events outrank it), so the 2018 signal is
outranked, not shown to be absent. Not run: a noise-only false-alarm rate at
that period. Still to do: make `read_qlp_fits()` call `read_qlp_fits_any()` at
the next rebuild of the sample; `n_tests` stays NOT CHECKED.

Status (2026-11-04): branch `single-reader` merged. There is now one reader:
`read_qlp_fits()` reads `DET_FLUX` or `KSPSAP_FLUX` and records which, and
`read_qlp_fits_any()` is gone. Main rebuilt (run `20261104T173332Z-2473e4d5f7ce`:
3030 built, 0 errored), `tar_outdated()` is 0, and the full test suite has no
failures. Nothing the control rests on moved: the control is still RECOVERED
at rank 2, the flipped 99th percentile is still 52.04, and injection recovery
is still 39, 84 and 91 of 100 at depths 0.001, 0.003 and 0.01, with 10 at an
alias. Kept open only on the 2018 result (outranked, not absent) and on
`n_tests` (NOT CHECKED, no machine-readable source).

Correction (2026-11-05): the two status notes above saying a noise-only
false-alarm rate at the 2018 period "is not run" are wrong. It was run on
2026-11-03 under plan 0011's second amendment and is on main (`R/null_fap.R`,
`plans/null_fap_*.csv`, commits `6cacb33` and `8a9def7`). The statistic is the
maximum BLS power within 1% of the claimed period, and the observed value is
5.855. Results:
- N1 (flipped and block-shuffled): 5 of 1,000.
- N2 (block-shuffled): 400 of 1,000.
- N3, post hoc (real dips masked): 48 of 1,000.
- Sector 32 control: 0 of 300.

The verdict by the pre-registered rule is INDETERMINATE, because N1 and N2
disagree. The 2018 question is therefore answered as far as this data allows:
the dip is outranked, not absent, and noise cannot be ruled out. No further
null is planned, since adding nulls after seeing these results would be a
forking path. The issue stays open only on `n_tests`.

Status (2026-11-05, later): branch `control-2018-fap` merged. `n_tests` is
DROPPED ("no machine-readable source; not transcribed from the article") in
the claims check and on the dashboard. Every claim now has an outcome:
- star, period, window and radius AGREE with a source
- `n_tests` is DROPPED
- other years: 2020 RECOVERED, 2018 INDETERMINATE (outranked, and noise not
  ruled out)

The "Done when" is met. Left open only until the owner says whether to close
it, given that 2018 is INDETERMINATE.

Status (2026-11-05): CLOSED by the owner. The 2018 result stays INDETERMINATE
(outranked, and noise not ruled out); no further nulls are planned.

---

## 10. Any `config.R` edit marks fetch and reduce outdated

Opened 2026-10-31. Every `cfg_*` target is `stage_cfg(CONFIG, CONFIG_STAGES$x)`
(`_targets.R`, `R/config_stage.R`), so each depends on the whole `CONFIG`
list. Editing any setting reruns all nine `cfg_*` targets, and until they
have rerun `tar_outdated()` lists `fetched` (1,000 downloads) and everything
after it as outdated. In practice targets then skips them, because the
`cfg_*` values have not changed, but the report is false and has to be worked
around by building the `cfg_*` targets first.

Done when: changing a setting used by one stage marks only that stage's
`cfg_*` target (and what depends on it) outdated, shown by a test that edits
one setting in a scratch copy and lists `tar_outdated()`.

Status (2026-11-01): CLOSED. Merged to main as `1b124d9`; on main 1,386 R tests pass with 0 skips and `tar_outdated()` is 0. Branch notes: Each `cfg_*`
target reads one `CFG_<STAGE>` global from `stage_cfg_globals()`.

## 11. Staging and verify log under one stage name; verify exits FAIL after a PASS

Opened 2026-10-31. `scripts/stage_hf.R` and `scripts/verify_hf.R` both append
run-log rows with stage `1c-hf`. `append_run_log()` refuses a stage and run
label that already exist, so reusing a label for the verify step aborts it
after every check has passed, and the script exits 1, which its header defines
as FAIL ("a read succeeded and disagrees with the manifest"). Seen twice on
2026-10-31.

Done when: the two steps cannot collide on a label, and a run-log write
problem after a PASS cannot exit with the FAIL code.

Status (2026-11-01): CLOSED. Merged to main as `1b124d9`; on main 1,386 R tests pass with 0 skips and `tar_outdated()` is 0. Branch notes: Stages
`1c-hf-stage` and `1c-hf-verify`; a log failure after a decided result exits 3.

## 12. Code check reports an error at `R/hf_stage.R` (`star_blob_types`)

Opened 2026-10-31. `~/.claude/scripts/r_code_check.sh R/` reports one
error at `star_blob_types()` in `R/hf_stage.R` (an SQL string built with
`sprintf`). It predates the integer-ids work. Earlier notes put this error
at `R/hf_verify.R:119`; that location was wrong.

Done when: `r_code_check.sh R/` reports 0 errors.

Status (2026-11-01): CLOSED. Merged to main as `1b124d9`; on main 1,386 R tests pass with 0 skips and `tar_outdated()` is 0. Branch notes: Correction:
the one error is `suppressWarnings(as.numeric())` at `R/hf_verify.R:119`, so the
earlier note giving that location was right and the "wrong" correction above
was itself wrong; the `star_blob_types` SQL is a warning (now removed). 0 errors
now; 23 raw-SQL and `stop()` warnings remain elsewhere.

## 13. Negative distance to a segment edge for two stars

Opened 2026-10-31. In plan 0010's evidence table, `min_dist_to_edge_d` is
negative for TIC 140899863 and 201370911 (`R/segment_compare.R`). A
distance cannot be negative, so either an event lies outside every kept
segment or the distance is signed. Unexplained.

Done when: the cause is known, and the value is either corrected or
documented as signed, with a test.

Status (2026-11-01): CLOSED. Merged to main; on main 1,488 R tests pass with 0 skips and `tar_outdated()` is 0. Branch notes:
Cause: the distance is signed by design. `event_edge_distance()` returned minus
the distance to the nearest kept edge when the event centre lies in a gap
between kept segments, while `edge_event_table()` keeps events with data in the
BLS (box least squares) box, which is half a duration wide on each side of the
centre. Evidence (`scripts/edge_gap_check.R`, `plans/edge_gap_events.csv`,
`plans/edge_gap_summary.csv`): every centre in a gap is 0.027 to 0.057 d from
the nearest kept edge, below half the BLS duration (0.1005 d), and its box holds
7 to 11 binned points. TIC 201370911 has 1 such event untrimmed and 2 with the
0.35 d trim; TIC 140899863 has none untrimmed and 1 with the trim. Fix: the
columns are now `signed_edge_dist_d` and `min_signed_edge_dist_d`, a logical
`centre_in_gap` and a count `n_events_centre_in_gap` were added, and the
function is `event_signed_edge_distance()`. `n_events_within_0_25d` still
counts a centre in a gap (it is near an edge), and `cover_d = signed distance +
duration / 2` is still right for such an event (the box reaches duration / 2
minus the gap depth into kept data). Tests in `tests/testthat/test-edge-trim.R`.

## 14. One-star read from Hugging Face takes about 3.6 s, over the 2 s target

Opened 2026-10-31. `verify_hf.R` timings on 2026-10-31: `hf_read:one_star_full`
3.6 s and `hf_read:one_star_10min` 3.5 s against the 2 s target for one star
(#5). The stars table is 1.4 s, inside its 2.5 s aim. These are R/duckdb
reads; the browser page timings are recorded separately in `plans/run_log.csv`.

Done when: a measured one-star read is under 2 s, or the target is revised
with a reason.

**Status 2026-11-02: done on branch `read-speed`, not closed until merged.**
Plan and numbers: [plans/0017-read-speed.md](plans/0017-read-speed.md). The R read of one
star through a DuckDB query stays at 3.0 s (7 sequential requests, about 0.5 s each); the best
setting found (curl client plus 3 columns) is 2.10 s. Reading the hosted per-star file with one
Range request (`read_hf_star()`) takes a median of 0.42 s (index in memory) and 0.76 s (index
read inside the timer) over 7 cold-ish reads, 10-minute rows included (binned in R). Target kept
at 2 s. No layout change and no upload are needed.

Status (2026-11-03): CLOSED. Merged to main (3,168 R tests pass, 0 skips;
`tar_outdated()` 0; dashboard 8 pages, contrast audit 0 violations). A second
star (TIC 713222452, run `read-speed-star2` in `plans/run_log.csv`) read in a
median of 0.40 s with the index in memory and 0.77 s with it read inside the
timer. The one-CCD projection is in #7.

## 15. Single-event and edge signals above the cutoff

Opened 2026-10-31. After the edge trim (plan 0010), TIC 139670098 stays just
above the cutoff (52.17 against 52.04) on a single event near a segment edge,
and TIC 358108279 now peaks at 7.2 d with 3 events. Candidate next
experiments, one at a time: a minimum number of events with data per signal,
or a by-eye check of these two stars.

Done when: a rule (or a decision not to add one) is chosen with a prediction
written first, and the effect on the stars above the cutoff is recorded.

Status (2026-11-01): merged to main; kept open for the by-eye check of the six entering stars.
Prediction and decision rule: `plans/0013-min-events.md`, committed before the
run. Result (`plans/min_events_*.csv`): with `min_events = 2` (a signal counts
only if at least 2 of its events have in-transit data, applied to the real and
the flipped signals before the 99th percentile is taken) TIC 139670098 and
199754469 leave the list, TIC 358108279 and the positive control TIC 4206066
(RECOVERED, rank 2) stay, and the switched-off check reproduces the old cutoff
exactly. Two predictions failed: the vetted cutoff falls (52.04 to 38.57) and
more stars rise above it than leave (13 above, 2 leave, 6 enter). The pre-run
decision rule is ambiguous for that case, so the outcome is a decision not to
add the rule for now: `min_events` is left at 1 (no rule) in `config.R`.
Another N was not tried. Next: look at the six entering stars by eye.

Status (2026-11-01): CLOSED. By-eye check merged to main (1,618 R tests pass, 0 skips). Decision: no minimum-dips rule. Follow-ups: #16, #17. Branch notes:
Plan `plans/0014-inspect-six.md` (criteria committed before any plot),
checks `plans/inspect_six_checks.csv`, verdicts `plans/inspect_six_verdicts.csv`,
figures regenerated by `scripts/inspect_stars.R`. Five of the six are periodic
variables, one (TIC 713222452) looks like a real dip but is `inconclusive`
(no stellar radius). The recommendation by the pre-written rule is to keep
`min_events = 1`; `config.R` is unchanged. Follow-up not done: apply the
flipped-match test to the null side before taking the 99th percentile.

## 16. The noise cutoff may be set by smoothly varying stars on the flipped side

Opened 2026-11-01, from the by-eye check in #15 (`plans/0014-inspect-six.md`).
Five of the six stars that a minimum-dips rule would add are periodic variable
stars (smooth waves, often with two equal minima per folded period), and each
one's flipped light curve peaks at the same period. Flipping a smooth wave gives
another smooth wave, so variable stars can score as highly on the flipped
(no-real-dips) side as on the real side. If they dominate the top of the flipped
signal-to-noise distribution, they set the 99th-percentile cutoff
(`flipped_q99`) and hide genuine dips below it, as for TIC 713222452 (#17).
Not yet measured.

Done when: an experiment, with its prediction written first, flags smoothly
varying stars by one rule applied identically to the real and the flipped side,
records the cutoff and the stars above it with and without the flag, checks
the positive control is still recovered, and either adopts the flag or records
a decision not to.

Status (2026-11-01): done on branch `variable-flag`, not closed until merged.
Plan `plans/0015-variable-flag.md` (prediction and decision rule committed
before any code or run), results `plans/variable_flag_*.csv`. Rule: a star is
variable when its real and flipped rank-1 BLS peaks are at the same period
(ratio 1, 0.5 or 2, within 1%); a flagged star leaves both the real list and
the flipped distribution. Result: 66 of 821 stars flagged (about 11 expected by
chance), the cutoff falls from 52.04 to 30.88, 4 of the 9 stars above 52.04
leave and 3 enter, the positive control is unaffected (not flagged, RECOVERED).
But TIC 713222452 (#17) is flagged too: its flipped light curve has a weak peak
(SNR 14, against 47 real) at the same period, and the rule has no SNR
condition. By the pre-written rule the decision is do not adopt:
`variable_flag = FALSE` in `config.R`. Only 4 of the 10 highest flipped SNRs
belong to flagged stars, so the claim that variable stars set the top of the
flipped distribution is not supported by this rule. Follow-up proposed, not
done: the same rule with a flipped-SNR condition (at least half the real SNR),
prediction first. No hosted table changed, so no Hugging Face upload.

Status (2026-11-02): CLOSED (decision recorded: not adopted). Merged to main with
#17 and #18.

## 17. TIC 713222452: a real-looking 2.5% dip below the cutoff, star radius unknown

Opened 2026-11-01, from #15. Period 2.526 d, SNR 46.8 (below the 52.04
cutoff), 11 events with data, flat-bottomed dips of about 2.5%, odd and even
depths agree, no secondary eclipse, no matching flipped feature. The TIC
(TESS Input Catalog) row has no stellar radius, so the dip cannot be turned
into a companion size, and a planet cannot be told from an eclipsing binary.

Done when: a stellar radius (with its error and source) is read by committed
code from a machine-readable catalogue (for example Gaia DR3), the implied
companion radius is computed with its error, and the star gets a verdict, or
the record states why none could be reached.

Status (2026-11-01): done on branch `gaia-radius`, not closed until merged.
Verdict `indeterminate`: no stellar radius exists in the catalogues read. The
TIC row (version 20190415) has no radius or Teff; Gaia DR3 source
3235897703053681024 has a row but empty FLAME and GSP-Phot radii. Not in the
Gaia eclipsing-binary table or three other variability tables, not in the
ExoFOP TOI or CTOI tables; RUWE 1.63 (above 1.4). Criteria were committed
first in `plans/0016-tic-713222452.md`; code `R/followup.R`, targets
`followup_*`, results `plans/tic_713222452_*.csv`. The radius formula is now
shared with the control (`radius_from_depth()`); the control's table is
byte-identical. Bounds that need no radius: a planet-sized companion needs the
star under 1.27 solar radii, yet the star gives off at least 32.5 solar
luminosities in the G band, which needs at least 12,200 K for that size.
Open: a spectroscopic Teff or a radius from another catalogue (CDS services
did not answer from here), then rerun `followup_*`.

Status (2026-11-02): CLOSED (verdict recorded: indeterminate, with its reason).
Merged to main with #16 and #18. The open part above (a Teff or radius from
another catalogue) is a possible follow-up, not part of this issue's "Done when".

## 18. Plots need a PNG device inside the Nix shell

Opened 2026-11-01, from #15. The project's Nix R has no PNG device, so
`R/inspect_plots.R` draws PDF and converts it with `pdftoppm` or macOS `sips`,
tools from outside the Nix environment. The figures are therefore not fully
reproducible from `default.nix`.

Done when: a PNG device is available inside the project's Nix shell (via
`default.R`, regenerated into `default.nix`), the inspect plots use it with no
outside tool, and the figures regenerate identically in content.

Status (2026-11-01): done on branch `png-device`, not closed until merged.

Status (2026-11-02): CLOSED. Merged to main with #16 and #17 (2,375 R tests
pass, 0 skips; `tar_outdated()` 0). `ragg` is in `default.R`/`default.nix`; the
inspect figures are written by `ragg::agg_png` with no outside tool.

## 19. Glossary of technical terms with hover popups and worked formulas

Opened 2026-11-02, owner request. Technical terms (MAST, TIC, Gaia DR3,
ExoFOP, RUWE, BLS, noise cutoff and others) appear on the pages without an
explanation, and the numbers in the follow-up arguments (a 2.5% dip, 1.27 solar
radii, about 12,000 K) have no visible derivation.

Done when: every term has one entry in `glossary/terms.yml`; a Glossary page
shows them in category tabs; any link to a term shows a popup with its short
line and links, by hover and by keyboard; each formula entry shows a worked
example whose every number is computed by the pipeline (a target), not typed;
one self-contained HTML page can be shared by link; a test fails when a link,
field, number or output is wrong or stale.

Status (2026-11-02): done on branch `glossary`, not closed until merged.
`glossary/` (terms, examples, README, standalone page), `R/glossary.R`,
`R/glossary_build.R`, targets `glossary_examples` and `glossary_examples_file`,
`scripts/build_glossary.R`, `dashboard/glossary.qmd`, `lib/glossary-*.js`,
`tests/testthat/test-glossary.R`. Finding: the pipeline's `RJUP_IN_RSUN` differs
from astropy's equatorial Jupiter radius over solar radius by about 2%; with
astropy's, the largest planet-sized star would be 1.30 solar radii, not 1.27.
Left as is (it feeds plan 0016's stored numbers); shown in the constants entry.
Open: CDS (SIMBAD, VizieR), tess.mit.edu and Zenodo links could not be
confirmed from this machine; chart captions in `lib/charts.js` are not yet
linked to the glossary.

Status (2026-11-02): CLOSED. Merged to main (2,971 R tests pass, 0 skips;
`tar_outdated()` 0; `build_glossary.R --check` up to date; dashboard 8 pages,
contrast audit 0 violations). The open items above move to later issues.

## 20. The Jupiter radius constant `RJUP_IN_RSUN` has no source

Opened 2026-11-02, found while building the glossary (#19).
`RJUP_IN_RSUN <- 0.10045` in `R/inspect.R` carries no citation, unlike the
IAU 2015 nominal values beside it in `R/followup.R`. It matches Jupiter's
mean radius (69,911 km) over a solar radius of about 6.96e8 m; astropy and
the IAU 2015 nominal equatorial Jupiter radius over the nominal solar radius
give 0.10276. The ratio feeds the E4 size test (largest planet-sized
companion), plan 0016's largest star for TIC 713222452 (1.27 solar radii
now, 1.30 with the equatorial ratio) and the glossary's worked examples.

Done when: the ratio is computed from named, cited constants (one home), the
choice between equatorial and mean radius is written down with its reason,
every stored number that uses it is rebuilt by the pipeline, and a test
fails if the ratio is typed again elsewhere.

Status (2026-11-02): done on branch `sources`, not closed until merged.
`R_JUP_M` (7.1492e7 m, IAU 2015 B3 nominal equatorial radius) sits beside
`R_SUN_M` in `R/followup.R`, with the citation; `RJUP_IN_RSUN` is
`R_JUP_M / R_SUN_M` (0.10276), no longer typed. Equatorial, not mean: it is
the IAU nominal, astropy (`R_jup`) and exoplanet-paper convention for "Jupiter
radii", and the old typed value matched the mean radius, a different quantity.
Tests (`tests/testthat/test-constants.R`): the ratio equals astropy's
`R_jup / R_sun` to 1e-6; no hand-written source in `R/`, `config.R`,
`scripts/`, `dashboard/`, `glossary/` types the old or a new ratio. Falsified:
a planted literal in `R/` turned the scan (and the equality and astropy checks)
red; the test also plants one in a scratch copy on every run. Rebuilt with
`tar_make()` (6 targets: `followup_tables`, `followup`, `glossary_examples`,
and their files); values read from the targets store before and after:
- `followup$rstar_max_planet_rsun` 1.272478 -> 1.301774 solar radii
- `followup$teff_needed_k` 12220.2 -> 12081.9 K
- `glossary_examples`: `rstar_max` "1.27" -> "1.3"; the radius example, the
  Stefan-Boltzmann example and the constants table follow (pipeline ratio
  0.10045 -> 0.10276, difference to astropy -2.3% -> 0%)
- No other stored target changed (79 small targets compared): the controls,
  vetting, thresholds and signals do not use the ratio. TIC 713222452 stays
  `indeterminate` (no stellar radius).
- E4 size test (`scripts/inspect_stars.R`, `plans/inspect_six_checks.csv`),
  implied radius in Jupiter radii: TIC 317480955 9.69 -> 9.47, 192853284 4.08
  -> 3.99, 382266319 6.09 -> 5.95, 271642504 1.69 -> 1.65, 248614881 5.29 ->
  5.17 (713222452 has no radius). No E4 flag and no verdict changed.
Plan 0016's typed copies of the old figures were replaced by pointers to the
rebuilt result table; plans 0014 and 0016 tables re-rendered.

Status (2026-11-03): CLOSED. Merged to main; rebuilt there, `followup` reads
1.301774 solar radii and 12081.92 K; 3,168 R tests pass with 0 skips and
`tar_outdated()` is 0.

## 21. The shared glossary page is a hand-edited copy, not a build output

Opened 2026-11-02. The private shared copy of the glossary
(https://claude.ai/artifact/JuvD1D6XtviczaW8a5ScVQ) was made by deleting
lines from `glossary/glossary_standalone.html` with `sed` and adding a side
margin by hand, so it can drift from the repo. Its header still says
"Project Glossary". Chart captions in `dashboard/lib/charts.js` are not
linked to the glossary. Five reference links (the CDS sites SIMBAD and
VizieR, the CDS home page, tess.mit.edu, Zenodo) were never confirmed.

Done when: `scripts/build_glossary.R` writes the shareable page itself (no
document wrapper tags, the side margin, the project's name in the title and
header), `--check` covers it, a test fails when it is stale; first uses of
glossary terms in chart captions are linked; a committed link check reports
each reference link as reachable, broken or could not tell (with its reason).

Status 2026-11-02: done on branch `glossary-share`, not closed until merged.
`glossary/glossary_share.html` is built (title key in `terms.yml`), captions use
`gl()`, `scripts/check_glossary_links.R` ran once: 71 addresses, 65 reachable,
0 broken, 6 could not tell (SIMBAD, VizieR, CDS home: timeout; three tess.mit.edu
addresses: certificate chain not accepted by the Nix curl, HTTP 200 with the system
curl). Zenodo: reachable. Open: re-run from another network for the CDS sites.

Status 2026-11-03: done on branch `glossary-share` (main merged in), not closed
until merged. The pre-commit private-data scanner flagged the generated pages
because of a file-path form in one glossary entry; the entry now names the plan
without the path and all glossary outputs were rebuilt (`--check` up to date).
Scanner on the four generated files plus `dashboard/glossary.json`: 0 findings
(the old wording: 1 finding, so the check can fail). Tests (NOT_CRAN=true, 0 skipped):
FAIL 2, PASS 3338; both failures are in `test-glossary.R` ("the other examples
equal the follow-up table") and come from this worktree's stale, gitignored
`_targets` store (radius 1.272 stored vs 1.302 now), not from the branch.
`test-constants.R` needed the share page added to its generated-file list.

## 22. The solar-to-Earth radius ratio `SOLAR_TO_EARTH_RADII` is typed

Opened 2026-11-03, the same class as #20. `SOLAR_TO_EARTH_RADII <- 695700 / 6378.1`
in `R/control.R` types two numbers (the IAU 2015 nominal solar radius and the
nominal equatorial Earth radius, in km) with no named constant and no citation,
while `R_SUN_M` in `R/followup.R` already holds the solar radius. The ratio turns
transit depths into planet radii in Earth radii (the positive control, the
follow-up tables and the glossary examples).

Done when: the ratio is `R_SUN_M / R_EARTH_M` from named, cited constants (one
home), a test checks it against astropy's `R_sun / R_earth` and fails if the
ratio or its parts are typed again elsewhere (seen to fail once), and every
stored value that uses it is shown unchanged or rebuilt.

## 23. `measure_read_speed.R` overwrites its evidence files

Opened 2026-11-03, found while logging the second-star read for #14.
`scripts/measure_read_speed.R` writes `plans/hf_read_speed_runs.csv`,
`plans/hf_read_speed.csv` and `plans/hf_read_requests.csv` with `write.csv`, so
each run replaces the last one's rows. The second-star run replaced the first
star's evidence, which had to be restored from git.

Done when: each run appends rows keyed by its run label, a repeated label is
refused (as `append_run_log()` does), the existing rows are unchanged, and a test
fails on the old overwrite.

Status (2026-11-03): #22 and #23 done on branch `typed-constants`, not closed
until merged. #22: `R_EARTH_M` (IAU 2015 B3 nominal equatorial, 6.3781e6 m)
beside `R_SUN_M` in `R/followup.R`; `SOLAR_TO_EARTH_RADII` is `R_SUN_M /
R_EARTH_M`, bit-identical to the old typed value, so no stored value changes.
`test-constants.R` checks it against astropy and scans the sources for the typed
parts (seen red on a planted literal). #23: `append_read_speed()` in
`R/read_speed.R` appends rows with a leading `run` column and refuses a repeated
label; the committed CSVs are unchanged and their rows are labelled
`read-speed-1` (derived from `plans/run_log.csv`) at the next append; the test
goes red if the append is replaced with an overwrite.

Status (2026-11-03, after the merges): #21, #22 and #23 CLOSED. All branches
merged to main (`2f0d353`; glossary share page rebuilt in `a1dcdb1`). On main:
`tar_make()` rebuilt 2,323 targets (the new search settings), `tar_outdated()`
is empty, `flipped_q99` is still 52.0, `build_glossary.R --check` up to date,
and the full R test suite has 0 failures and 0 skips. For #21, the two
stale-store failures seen in the branch's worktree do not occur on main.

Status (2026-11-03, later; #3, #7, #9): merged to main `c0eac67` (branches
`followups`, `pipeline-metrics`, `ccd-slice`). Main rebuilt through
`scripts/run_pipeline.R` (302 built, 3,118 skipped, 211 s, disk guard ok,
first row in `data/metrics.duckdb`); `tar_outdated()` empty; `flipped_q99`
52.0.
- #3: of 14 injections lost with the Ofir grid, 12 are harmonic picks (2x the
  injected period, every second transit in a data gap). Owner decision: a
  recovery at 2x or 0.5x the period does not count; it is reported as
  `recovered_alias`. A two-pass grid passed the original rule post hoc (214 of
  300, 5.8x faster) and is being confirmed on fresh injections (branch
  `two-pass-grid`, pre-registered in plan 0018).
- #9: Sector 6 noise-only test INDETERMINATE by the pre-written rule (flipped
  and shuffled null 0.005, shuffled-only null 0.400); post hoc like-with-like
  null 0.048, about the 95th percentile. See plan 0011.
- #7: 5,000 stars of camera 1 CCD 3 fetched, staged and uploaded to
  `ccd/s0098-cam1-ccd3-5k/` on Hugging Face (commit 3967644). Format and reads
  scale (one star 0.28 to 0.60 s from the per-star file); the pipeline does not
  (full CCD of 63,412 stars needs 31 GiB disk and ~65 GB memory). Plan 0019.
  Shard-streaming build and full-CCD run in progress (branch `shard-stream`).
- New: `scripts/run_pipeline.R` records per-target seconds, bytes, status and
  sampled worker memory, per-run totals and free disk, and refuses or stops a
  run before the disk floor (40 GiB start, 15 GiB hard). Machine-wide
  mitigation filed as JohnGavin/llm#1616.

Status (2026-11-04; #3, #7): branches `shard-stream` and `two-pass-grid`
merged to main (`7746162`, `35c96c4`). The first rebuild refused to start
(`igraph::is_dag(graph) is not TRUE`: `search_periods()` and
`twopass_periods()` called each other); fixed in `52d321d`, with a new check
`function_call_cycles()` seen red on the old file. Main then rebuilt through
`scripts/run_pipeline.R` (2,354 built, 0 errored, 320 s); `tar_outdated()`
empty; full R test suite 0 failures, 0 skips; glossary rebuilt for the new
values. Hosted root tables re-uploaded (Hub commit `1960c41`), `verify_hf.R`
PASS. Both issues kept open for the items below.
- #3: two-pass grid is the default (plan 0018 amendment 2, fresh seed 6098:
  204 vs 205 recovered, R1 at its limit, median 5.57x faster). On main (seed
  2098): 39/84/91 recovered at depths 0.001/0.003/0.01, 10 period-ambiguous
  (not counted); positive control RECOVERED at rank 2; `flipped_q99` 52.0.
  Open: the other levers of section 3.
- #7: full camera 1 CCD 3 (63,412 stars, 254 shards of 250) run shard by
  shard and uploaded to `ccd/s0098-cam1-ccd3-full/` (5.40 GB). Plan 0020
  verdict ACCEPTED: 4.31 h, worker memory max 1.25 GB and flat, disk growth
  0.32 GiB, one-star read 0.65 s. A scan of all shards needs DuckDB HTTP
  retries (the Hub returns 429). Open for the whole sector (628,730 stars,
  est. 43 h and 53 GB): per-detector folders, a sector index, the Hub storage
  limit, and compaction for cross-star `tic_id` filters (17 s now).

Status (2026-11-04, #3 measurement): search time per star on main with the
two-pass grid, from `tar_meta()` after the post-merge rebuild (1,000 sampled
stars, 8 workers): `searched` median 1.53 s, mean 1.26 s, 90th percentile
1.78 s, max 2.87 s; `flipped_searched` median 0.79 s, mean 0.68 s. Search
plus flipped search is about 1.9 s per star, so about 340 CPU-hours (about
42 h on 8 workers) for the 628,730 stars of the sector, the same order as
the fetch (about 43 h). The 2026-10-21 projection was 6 days at 10.35 s per
star. For one sector a compiled kernel (#4) is not needed; it would matter
for many sectors. Next: measure the search at CCD scale from the hosted
shards (branch `ccd-search`, plan 0021).

Status (2026-11-04, #7 and #3 after `ccd-search`): merged to main
(`c11fc93`). Plan 0021 PASS: the unchanged search and flipped search ran on
all 35,039 usable stars of camera 1 CCD 3, read shard by shard from the
hosted copy (size and SHA-256 checked, local copy deleted), in 1.01 h on 8
workers, 0 errored; median 0.84 s per star (predicted 1.6). Results hosted at
`ccd/s0098-cam1-ccd3-full-search/` (4 files, HTTP 200, manifest match). At
0.84 s per star the sector's search is about 18 h on 8 workers, less than its
fetch. Main's own pipeline is untouched (`tar_outdated()` 0). The CCD-scale
noise cutoff is the open finding: see #24.

---

## 24. The noise cutoff at CCD scale is set by a heavy tail of flipped signals

Opened 2026-11-04. Found by plan 0021 (`plans/0021-ccd-search.md`,
`plans/ccd_search_threshold.csv`, `plans/ccd_search_comparison.csv`).

On the 35,039 stars of camera 1 CCD 3 the flipped search (the search run on
the light curve turned upside down, whose best SNRs set the noise cutoff)
gives `flipped_q99` 95.4 and a maximum of 9,770, against 52.0 and 112.7 on
main's 821 sampled stars. Only 248 real stars (0.71%) are above the cutoff,
fewer than the 1% a cutoff at the 99th percentile of pure noise would pass,
so at this scale no real signal stands out from the flipped side.

What the store shows (`_targets_ccd_search`, target `search_results`;
read-only query, 2026-11-04):
- 102 stars have a flipped best SNR above 500, 200 above 200.
- The 15 highest all have the longest trial duration on the grid (0.201 d),
  and their flipped best periods cluster at 9.1 to 9.5 d (others 10 to 22 d).
- Several are consecutive TIC numbers (200594773, 200594775, 200594781,
  200594787), which suggests neighbours on the sky sharing one effect.
- Their real-side best SNR is also large (240 to 730).

Not yet known (to be measured, not assumed): whether the flipped events of
these stars fall at the same times (a brightening shared across the
detector, such as scattered light, would make one), which cadences they use,
and whether masking such shared cadences or detrending across stars brings
the flipped tail back to main's scale without removing the injected
transits.

Done when: the cause is measured with a pre-registered plan, and either a
fix (with injection-recovery before and after) is adopted or the cutoff's
meaning at CCD scale is documented with its reason.

Status (2026-11-04, #7 sector plan, Hub limits): read from
https://huggingface.co/docs/hub/storage-limits (fetched 2026-11-04) and the
dataset API (`usedStorage`, `private`):
- The dataset is public and uses 6.28 GB now. Public storage on a free
  account is "Best-effort"; the page asks that anything "beyond the first few
  gigabytes" offer "genuine value to other users", and large datasets need a
  dataset card. Private storage on a free account is 100GB. So the sector
  (about 53 GB more, about 60 GB in all) is allowed but not guaranteed; a PRO
  account includes "Up to 10TB" public. Owner decision before the sector run.
- Hard and recommended structure limits: files per repo under 100k
  (recommended), entries per folder at most 10k (the page: "cannot exceed 10k
  files per folder"), file size under 200GB, under 100 files per commit
  (`hf upload` splits), commits per repo: experience "degrade[s] after a few
  thousand". The sector at 250 stars per shard is about 2,515 shards, two
  files each (cadences parquet and per-star binary), about 5,000 files: under
  the per-folder cap even in one folder, but one folder per detector (16
  folders of about 160 shards) keeps listings small and matches the sector
  index. At 8 shards per commit the upload is about 315 commits; repeated
  full re-uploads would push the commit count toward the degraded range, so
  re-runs should upload only changed shards.

Status (2026-11-04, evening): branch `flipped-tail` merged (plan
`plans/0022-flipped-tail.md`). The five original hypotheses were refuted. A
post hoc track fit pointed to moving objects, so H7 (known minor planets at
the flipped events) was pre-registered and tested with SkyBoT and, past
SkyBoT's TESS span, JPL Horizons plus `sb_ident`. Top 100 windows: 83 hit a
known asteroid (prediction at least 60, met); same stars shifted by 2 days: 0
(met); controls: 30 of 199, 0.1508 against a limit of 0.15 (not met). Verdict
by the rule: INDETERMINATE (separation). No fix built. Post hoc: control hits
are faint (median V 17.9), only 1% at V 16 or brighter against 83% of the top
windows. Request cap for SkyBoT was exceeded (about 600 to 650 against 450),
recorded in the plan. Response cache copied to main's gitignored
`data/ephemeris/`. Next (owner's call): a pre-registered Amendment 2 with an
absolute brightness limit, run on the cache with no new requests.

Status (2026-11-05): branch `asteroid-mask` merged (plan 0022, Amendment 2).

How the test was set up:
- The brightness limit was derived from physics, not from the seen hits
  (`R/asteroid_limit.R`). It is the faintest V at which an asteroid crossing
  the aperture gives a flipped event at SNR 52.04. The median limit is 16.3
  (quartiles 16.0 to 16.6).
- Two of its constants are marked MANUAL with no source: the aperture radius
  (42 arcsec) and V−T = 0.7.
- The limit was committed before any new window was chosen.
- Confirmatory test on unseen windows: flipped ranks 101 to 201 and 200 fresh
  controls.

Results:
- top: 51 of 99 (0.515), against at least 0.60, **not met**
- controls: 3 of 188 (0.016), against at most 0.10, met
- two-day shift: 0 of 99, met

Verdict by the rule: INDETERMINATE (separation). No fix built.

Requests stayed within budget: SkyBoT 377 of 450 and JPL 225 of 250. The
response cache is in main's gitignored `data/ephemeris/a2/`.

Post hoc, not confirmatory: the old windows re-scored with the limit give 84
of 100 top, 4 of 199 controls.

Reading: bright known asteroids separate the flipped tail from controls
sharply, but explain only about half of the new top windows. At CCD scale the
cutoff (95.4) is set partly by moving objects, and its meaning is written in
plan 0022.

Next (owner's call): either build the asteroid mask as a partial fix with its
own pre-registered before/after test, or pre-register a look at the other
half of the top windows.

Status (2026-11-09): CLOSED by the owner. Concluded under plan 0022 (owner
decision 2026-11-07: stop); no asteroid mask was built.

---

## 25. CI on Linux: the HF-verify HTTP-path test fails (HEAD size and range reads)

Opened 2026-11-05. First CI run on GitHub, run 42120904956
(https://github.com/JohnGavin/astrostatistics/actions/runs/42120904956):
every R test passes or skips except `test-hf-verify.R:358` (expected every
`blob_state(r)$state` to be PASS) and `:362` (expected 2 ranged reads, got 0).
The same tests pass locally on macOS. Not yet diagnosed: read how the test
serves HTTP (a local server, a mock or the network) and what differs on the
Ubuntu runner. Done when: CI is green on main without weakening the test.

Diagnosis (2026-11-06): reproduced locally by running the hf-verify tests with an empty HOME (same 2 failures, 107 pass). The duckdb R package 1.4.4 has `autoinstall_known_extensions` FALSE, so a read_parquet over http(s) fails with "Extension Autoloading Error ... httpfs ... not found". The verifier then cannot read the hosted stars table, picks no star and makes no range request. It passed on the Mac only because httpfs was installed by hand earlier, outside Nix: a reproducibility defect, not just a CI one. Fix: load httpfs explicitly through one helper wherever duckdb reads a remote URL.

Status (2026-11-06): branch `httpfs-explicit` merged (`184f615`). `R/duckdb_remote.R` installs and loads httpfs explicitly before any remote duckdb read; a failure to load it is INDETERMINATE. With an empty HOME the hf-verify and duckdb-remote tests pass (126, 0 failures). CI on GitHub is green (run 42216989490, https://github.com/JohnGavin/astrostatistics/actions/runs/42216989490). The test was not weakened. "Done when" is met; left open until the owner closes it. Owner option: pin httpfs in the Nix environment so no test downloads it.

Status (2026-11-07): CLOSED by the owner. Branch `nix-httpfs` merged (`7f2bdd1`): httpfs is pinned in the Nix shell by checksum, so no test downloads it; CI green on Linux (run 42232924059, https://github.com/JohnGavin/astrostatistics/actions/runs/42232924059).

---

## 26. Gaps against the published vetting of TIC 4206066 (our positive control)

Opened 2026-11-07. Sources, read only (nothing copied): the Gizmodo article of
2026-10-09, the author's X thread of 2026-10-07, Zenodo 22999133 (supporting
data and code: README read) and Zenodo 23175179 (Sector 110 pre-registration:
README and `ephemeris_final.json` read under #9). The article says the author
"ran a total of seventy-four tests" (Gizmodo); `n_tests` is DROPPED in
`plans/claims_check.csv` because no machine-readable source lists them.

Our project and theirs answer different questions. Theirs vets one star as a
planet candidate. Ours builds a reusable search and asks whether its cutoff is
valid at scale, with the star as a positive control (#1, #9). So the gaps that
matter are those that would make our pipeline's own candidates credible.

### Their tests, grouped, against ours

| Group | Their tests (from the Zenodo 22999133 README and the thread) | Ours | Gap |
|---|---|---|---|
| A. Detection | Search of Sector 98; search recount; LEO-Vetter re-run | BLS (box least squares) search of a 1,000-star sample and a whole CCD of Sector 98 (plans 0018-0021); control RECOVERED at rank 2 | None for detection; we do not run LEO-Vetter (an automated vetting tool) |
| B. Other years | Epoch search in Sectors 6 and 32; hold-out test (hide one year, predict its dips from the other two: 3 of 3) | 2020 (Sector 32) RECOVERED; 2018 (Sector 6) outranked, folded, noise-only false-alarm rate INDETERMINATE (plan 0011, `plans/null_fap_*.csv`) | **Hold-out timing prediction not done** |
| C. Timing | Per-transit times (22 timed), ephemeris fit, injection error calibration | None per transit | **No per-transit times or ephemeris fit** |
| D. Shape and depth | Per-transit and per-sector depths; shape fit (impact parameter, stellar density); V-shape test; secondary eclipse at phase 0.5; sector-dropping sensitivity | Depth and SNR (signal-to-noise ratio) per signal; odd/even depth in the search (`R/bls.R`); odd/even (E1), secondary eclipse (E2), V-shape (E3) and implied radius (E4) checks in `R/inspect.R`, but only in the exploratory plan 0014 script, with thresholds outside `config.R` and no target | **The eclipsing-binary checks exist but are not a pipeline stage**; no shape fit or sector-dropping test. (Corrected 2026-11-07: the first version of this row said no such checks existed.) |
| E. Where the signal comes from | Pixel-level localisation (difference images); PRF (point response function) check; aperture re-check; neighbour census | None: we read QLP light curves, not pixels | **No pixel-level check; no Gaia neighbour census** |
| F. False-positive probability | TRICERATOPS FPP/NFPP (false-positive and nearby-false-positive probability), split by companion mass; companion limits from Gaia (XP overluminosity, BP/RP excess, RV, RUWE) | None | **No FPP or companion limits** |
| G. Star | Stellar parameters (Mann relations), radius, insolation, temperature | Radius claim checked against their JSON (AGREES); planet radius from TIC star radius | Minor |
| H. Second signal | 11.13 d signal: existence, depth, chronology, archival recovery | 11.12 d appears as the top Sector 6 peak in the post hoc variant (#9); not pursued | **11.13 d not tested** |
| I. Independent rebuild | Whole analysis rebuilt from new code and fresh data, 364 numbers recomputed | Determinism checks (`plans/ccd_search_determinism.csv`), Nix + targets rebuilds, CI | Comparable, different kind |
| J. Prior discovery | 30+ sources, 550+ searches, 340k+ automatic alerts | ExoFOP TOI and CTOI tables: no row (#9) | Small |
| K. Out-of-sample test | Pre-registered Sector 110 times (9 for A, 3 for B), four outcomes, frozen code | Their period and window AGREE with our claims file | **Sector 110 not yet run through our pipeline** |

### Where ours goes further (no counterpart in their list)
- Noise cutoff from flipped light curves, at sample and CCD scale, with its
  heavy tail diagnosed (#16, #24, amendments 1-4 of plan 0022).
- Injection recovery at three depths (39, 84, 91 of 100) and alias counts.
- Asteroid contamination of the noise tail (SkyBoT and JPL, #24).
- Edge, single-event, variable-star and minimum-event rules, each
  pre-registered (plans 0009, 0010, 0013, 0015).

### Proposed, in priority order
1. **K: run Sector 110 through the unchanged pipeline when it is public**
   (data end 2026-11-26; QLP and SPOC release some weeks later). Pre-register
   first, scoring their 9 + 3 predicted times by their own four-outcome rule,
   read from `ephemeris_final.json`. This is the one truly independent test,
   and it tests our pipeline as well as their signal.
2. **D: eclipsing-binary checks** (odd/even depths, secondary eclipse at phase
   0.5, V- versus U-shape): promote the existing E1-E4 checks of `R/inspect.R`
   into a targets vetting stage for every candidate above the cutoff, with
   their thresholds in `config.R`. Light-curve-only, cheap.
3. **B + C: per-transit times and a hold-out prediction** across Sectors 6,
   32 and 98, again as a reusable stage.
4. **H: the 11.13 d signal**, pre-registered, once 1-3 exist.
5. **E, F:** pixel-level and FPP checks need target pixel files and
   TRICERATOPS (Python). Defer; record as out of scope unless #1 widens.

Done when: each row has an outcome (done, deferred with a reason, or out of
scope), and item 1 is either run or scheduled with its release date.

Status (2026-11-07):
- Item 2 done: branch `eb-vetting` merged (`7e83d50`); plan 0023; the
  eclipsing-binary checks are a targets stage with thresholds in `config.R`.
  The control passes all 13 checks; of the 9 sample stars above the cutoff,
  5 FLAG, 2 INDETERMINATE, 2 PASS.
- **Reminder for item 1 (owner, 2026-11-07): get Sector 110 when it is
  public.** Observing ends 2026-11-26. From early December, check MAST for
  Sector 110 (the TESS-SPOC 2-minute light curve of TIC 4206066 first, QLP
  later) about weekly. When it is there: pre-register the scoring against
  `ephemeris_final.json` (Zenodo 23175179), then run the unchanged pipeline.
- Item 5 (pixel and false-positive checks): owner agreed to pixel checks in R
  later and to skip TRICERATOPS for now. Checked 2026-11-07: no R port on
  r-universe; not in the project's pinned nixpkgs (2026-02-02), where
  `astroquery` is but `triceratops` and `lightkurve` are not.

Status (2026-11-08):
- Item 3 (rows B + C) built: branch `transit-timing` merged; plan
  `plans/0024-transit-timing.md`, pre-registered (commit 1ac19b9) before any
  transit time was measured. The stage times each predicted transit with a
  fixed box fit, calibrates the error by injection, fits a linear ephemeris
  with the cycle count between sectors searched, and holds out each sector in
  turn.
- Result for TIC 4206066 (branch run on main's stored inputs; the CSVs become
  final at the next pipeline run): Sector 98 gave 7 timed transits, Sector 32
  gave 5, Sector 6 gave 1. All three hold-outs are INDETERMINATE: no
  ephemeris could use a sector with one timed transit. The Sector 32 + 98 fit
  gives a period of about 3.177 d; the cycle count linking 2020 and 2026 is
  not settled (the times scatter about 6 times more than their calibrated
  errors), so its uncertainty is the alias spacing, about 0.005 d (plan 0024,
  ephemeris table). The negative control could not be scored this run.
- Rows B and C stay open. A rule that lets Sector 6 contribute is a new rule
  and needs a new plan (0025).

Status (2026-11-09): CLOSED by the owner. Outcomes by row: A none needed; B
and C built (plan 0024) and tried with Sector 6 included (plan 0025): every
hold-out INDETERMINATE, the cycle count between 2020 and 2026 not settled,
period 3.177 ± 0.004 d; D done (plan 0023); E pixel checks deferred to later
work in R, F (TRICERATOPS) skipped for now (owner, 2026-11-07); G minor; I
and J need nothing more. Two items are still pending and move to #27: K
(Sector 110, item 1) and H (the 11.13 d signal, item 4).

---

## 27. Sector 110 out-of-sample test and the 11.13 d signal (carried over from #26)

Opened 2026-11-09 when #26 was closed, so its two pending items keep a home.

1. **Sector 110 (#26 row K, item 1).** Observing ends 2026-11-26. From early
   December, check MAST about weekly for Sector 110 (the TESS-SPOC 2-minute
   light curve of TIC 4206066 first, QLP later). When it is public: write a
   request plan, pre-register the scoring of the 9 + 3 predicted times against
   `ephemeris_final.json` (Zenodo 23175179) by their four-outcome rule, then
   run the unchanged pipeline.
2. **The 11.13 d signal (#26 row H, item 4).** Pre-register a test of it once
   item 1 has run.

Done when: item 1 is run and scored, and item 2 has an outcome (done, or
deferred with a reason).

## 28. The backtest PASS cannot fail: its forecast is wider than the period

Opened 2026-11-10. Plan 0026 example 2 fits Sectors 6 and 32 only and forecasts
Sector 98. That forecast's 95% interval is about ±9 d, nearly three periods of
3.18 d, so the mixture is close to flat over any one orbit and the PIT
(probability integral transform: the forecast's cumulative probability at the
observed time) lands near 0.5 wherever the transit falls. The plan's must-go-red
test (shift the observed times by half a period) gives PIT 0.42 on the real
fit, still a PASS. A check that cannot go red is not a check.

Done when: #32's rule is in place and the backtest reports INDETERMINATE (too
wide to test) with its log score, and a test shows the rule going red on a
sharp synthetic forecast.

## 29. The naive forecast uses scaled errors; plan 0026 says unscaled

Opened 2026-11-10. Plan 0026 method step 5 defines the naive forecast as the
best alias "with unscaled errors". `forecast_naive_components()` in
`R/forecast.R` takes `t0_err` and `period_err`, which plan 0025's fit already
scales by sqrt(chi-squared / degrees of freedom) when that is above 1. The
naive forecast is a labelled contrast and never the score of record, so no
score changes.

Done when: #32 records the deviation, and either the code computes unscaled
errors or the label says "scaled, best alias only".

## 30. The uncertainty of the pre-registered times is unknown

Opened 2026-11-10. The parser for `ephemeris_final.json` (Zenodo 23175179)
keeps only the period, the reference time and the epochs. Whether the record
states errors is unknown, so its times are scored as point forecasts (absolute
error, no PIT). Finding out needs the raw file; the original request plan
covered one download only.

Done when: a request plan for one re-download is committed, the parser keeps
any error fields, and the outcome is FOUND (errors, scored like ours) or
NONE_STATED (point forecast stays).

Result 2026-11-11 (branch `s110-exofop`, plan 0028): outcome FOUND. One download
of the record's ZIP (size and md5 unchanged since the earlier read, so the
record has not changed); `ephemeris_final.json` states each epoch's
`sigma_pred_min` (both signals) and A's covariance `cov_T0_P`, consistent with
each other. The parser keeps them (`plans/prereg_uncertainty_*.csv`). Open: a
dated note on plan 0026 that adopts the stated sigma for scoring, before any
Sector 110 data is public. The frozen A file still holds their A times as
point forecasts.

## 31. The Predictions page is not browser-checked and the artifact is stale

Opened 2026-11-10. The dashboard artifact on disk predates the last manifest
change on branch `s110-forecast`. The Predictions page has not been opened in a
browser at phone or desktop width, in light or dark mode.

Done when: after #33, the artifact is rebuilt, checked in a browser (both
widths, both themes, no console errors), each published file is read, and it
is republished to the same URL.

## 32. Dated note on plan 0026: too-wide forecasts are INDETERMINATE; naive deviation

Opened 2026-11-10. Append (never edit) a dated note to
`plans/0026-s110-forecast.md`:

1. A forecast whose 95% interval is wider than half the period is too wide to
   test: its outcome is INDETERMINATE (reason: too wide), not PASS or FAIL.
   Such forecasts are still scored by the log score, which rewards sharpness.
2. For Sector 110 the rule is set before the data exists. For the Sector 98
   backtest it is set after the result was seen, and the note says so.
3. The naive forecast uses already-scaled errors (#29).

Must be committed before any Sector 110 fetch. Fixes #28 and #29.

## 33. Draw the forecast as weighted peaks, not one dot with bars

Opened 2026-11-10. Our Sector 110 forecast is four sharp peaks about 13 h
apart (one per cycle count), each about ±45 min wide, with weights from the
frozen file. The Predictions page draws one dot at the mixture median with 68%
and 95% bars. The median falls between peaks, where the forecast puts almost
no probability, and the bars hide the shape.

Done when: each transit's chart shows every component with weight at or above
the cut as a mark sized or shaded by weight, the pre-registered and ExoFOP
times and the observed time beside them, all values read from the tables
(`data-fact`), and a test fails if the chart draws a single interval for a
multi-peak forecast.

## 34. Signal B (11.13 d) search and frozen forecast

Opened 2026-11-10; owner "go" 2026-11-10. Run plan 0026's "Signal B" section
as written: mask A at every alias, BLS (box least squares) search over 10-12.5
d on Sectors 6, 32 and 98, the fixed detection gate, then timing and the alias
mixture. A B forecast counts only if frozen before the Sector 110 data is
public. The A file `plans/forecast_s110.csv` is already frozen and is not
rewritten; B goes in its own frozen file, recorded in a dated note on plan
0026.

Done when: the outcome is a frozen B forecast, or "no B forecast" with the gate
values that decided it.

Update 2026-11-11 (plan 0028): the open item is closed. The record's B times
(3, all inside the Sector 110 window; first BTJD 4345.98098, 2026-11-01 11:31)
are read from the kept ZIP and are in the database as point forecasts labelled
as theirs, with a note that no B forecast of ours exists.

Result 2026-11-10 (branch `s110-signal-b`): no B forecast. No sector passes the
gate: the peaks nearest 11.13 d have SNR about 11 (Sector 6), 4 (Sector 32) and
9 (Sector 98), against a cutoff of 52 (`flipped_q99` of the `threshold` target).
Values: `plans/signal_b_search.csv`, `plans/signal_b_outcome.csv`; dated note on
plan 0026. The search is not blind to B (the 11.12 d Sector 6 peak was seen
post hoc, #9). Open item: the pre-registered record's B times are INDETERMINATE,
because its ZIP is not kept; one request through the target `prereg_ephemeris_b`
reads them (R/prereg_b.R), and would belong in the request plan of #30.

## 35. ExoFOP requests under plan 0027

Opened 2026-11-10; owner "go" 2026-11-10. Make plan 0027's at most three
requests, with the URLs for requests 1 and 2 copied from ExoFOP's help page
into a dated note first. Outcome FOUND, NOT_A_TOI or INDETERMINATE.

Done when: the outcome is recorded; if FOUND before the Sector 110 release,
the ExoFOP forecast is frozen in its own file.

Result 2026-11-11 (owner raised the cap to 4; 3 requests made): FOUND. The
"ExoFOP Download Functions" page documented `target.php?id=<TIC>&json`; the
record for TIC 4206066 is TOI-7930, with TOI 7930.02 (P 3.18278784 d, the
signal A row) and TOI 7930.01 (P 11.13272674 d, the signal B row). The exofop
forecast is frozen in `plans/forecast_s110_exofop.csv` (own hash). On
2026-11-05 ExoFOP's page for the star said "No TOIs"; the TOI rows are dated
2026-11-07. Notes on plan 0027.

## 36. Point-in-time record of every forecast, to measure drift

Opened 2026-11-10 (owner). "PIT" here means point in time: every pipeline run
that computes a forecast records it, stamped with the run time, the git commit,
the code and settings hash, and the data each input came from. The forecast can
then be followed over time as the model, its parameters and the data change,
and each change can be traced to one of those causes. The frozen file stays the
forecast of record; the history sits beside it.

The scoring code uses "PIT" for the probability integral transform. That
clash needs resolving: the score is renamed (for example `cdf_at_obs`), so
"PIT" means only point in time.

Done when: a `forecast_history` table (append-only, one row per run, forecast
and component) is written by the single database writer and kept under a
committed home that survives rebuilds (the database itself is derived); the
dashboard shows each transit's median and peak weights against run date; a
test fails if a run with a changed setting adds no new row or a rerun with
nothing changed adds a duplicate.

## 37. The signal B gate used a survey-wide cutoff, too strict for checking one known signal

Opened 2026-11-11 (owner "go"). Plan 0026's B gate required SNR at or above the
project's `threshold` target in 2 of 3 sectors. That cutoff (the `flipped_q99`
row) is set so that false alarms stay rare across a search of thousands of
stars and a wide period range. Checking whether one star shows a dip at one
period already named is a much smaller question: far fewer trials, so a much
lower SNR is significant. B's peaks were within 0.02 d of 11.13 d in Sectors 6
and 98 (`plans/signal_b_search.csv`), and ExoFOP now lists the same period as
TOI 7930.01 (`plans/exofop_rows.csv`). The pre-registered outcome ("no B
forecast", `plans/signal_b_outcome.csv`) stands; this issue is about the rule
for next time.

Done when: a confirmation-test cutoff is defined in config.R from a null
distribution for a single named period (for example, the SNR distribution at
that period on stars with no known signal, or on time-shuffled light curves),
with its false-alarm rate stated; a test fails if the confirmation gate reuses
the survey cutoff; and any new B test is pre-registered before it is run.
Whether a B forecast can still be frozen before the Sector 110 release is a
separate owner decision, and any such forecast is labelled post hoc for the
gate.
