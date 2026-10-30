# Plan 0008: dashboard

Status: v1 built (2026-10-29), local only, not published. The one-star browser
read passed (plan 0007), so the build started. Built: Sector, Star, Signal,
Calibration (internals) and Details pages, the chart catalogue
(`dashboard/catalogue.csv`), the build checks and their tests. Deferred: the
Transit, Cadence, Schema and Exceptions pages, the quality-bit badge, Tippy
tooltips, the Mermaid diagrams, the nomenclature check. The owner runs the final
browser test (commands below); the build was read in headless Chrome.

### Run it

    nix-shell default.nix --run "Rscript --vanilla scripts/build_dashboard.R"
    python3 -m http.server 8765 --bind 127.0.0.1 --directory dashboard/_site

then open `http://127.0.0.1:8765/index.html`, for example
`star.html?tic=436639526` and `signal.html?tic=436639526&rank=1`.

### Status of every template component

| Component | Status | Where |
|---|---|---|
| Single wrap container, fluid padding | built | `.wrap`, `clamp()` padding in `css/dashboard.css` |
| Hero chips | built | Sector, Star and Signal chips from the tables (`charts.js`: `sectorChips`, `starChips`, `signalChips`) |
| Sticky top nav, pill links | built | `_nav.html`, hand-written pills (not Quarto's navbar, which needs Bootstrap) |
| Hierarchy as navigation | built, partly | Sector, Star, Signal, Calibration, Details; Transit and Cadence deferred |
| Hash routing with fade | not applicable | separate pages |
| Section head: h2 + question | built | h1 with the question under it on every page; each chart title is a question |
| Tabset, one chart per tab | built | `tabset()` in `lib/dash.js`, driven by the catalogue |
| Cards are tabsets | built | one `.card` per page; `find_stacked_cards()` fails the build otherwise |
| Drill-down by changing page | built | TIC links to `star.html?tic=`, signal links to `signal.html?tic=&rank=`, dots on the dot plot link too |
| Smart anchors | built | `#<chart_name>` opens that tab and scrolls to it |
| Internals toggle | built | hides Calibration and Details pills; advanced tabs hide on pages that also have public tabs |
| Text-size toggle | built | one `--fs-base` token, three sizes |
| Pre-rendered light/dark SVG pairs | not applicable | live Plot themed by CSS tokens |
| Chart caption (method, caveats, n) | built | under every chart |
| "Show as a table instead" | built | every chart except the tables themselves |
| Data tables (mono tabular numbers, uppercase header) | built | `table.data` |
| History table with sparklines | built, adapted | stars table, top-signal SNR dots per row |
| Sortable, filterable tables | built | sort by header; filter box takes words and `column>number` |
| Disclosure (`details`) | built | "About this page", table fallback |
| Callout | built | caveat on the Sector page; "no star chosen" notice |
| Key-value list | built | Details page |
| Tooltips on `[title]` | built, partly | native browser tooltips; Quarto's Tippy deferred |
| Unit hint | built | period in days with hours on hover; depth in ppm with the fraction on hover |
| Mermaid diagrams | deferred | Details shows a key-value list for now |
| Chart catalogue + tests | built | `dashboard/catalogue.csv`, `test-dashboard-catalogue.R` |
| Nomenclature check | deferred | the typed-number check is built; the one-term-per-concept check is not |
| Badges for flagged rows | built, partly | "above cutoff" and "not searched"; quality-bit flags deferred |
| Footnotes and sources on Details only | built | `details.qmd` |
| Inline data array | not applicable | queries against Hugging Face |
| Vendored Tippy and mermaid workarounds | not applicable | |
| Range slider | built | light-curve days (default whole sector), fold window on the Signal page |
| Download buttons, dropdown filters, theme toggle | not used | kept absent |

## Approach

A Quarto dashboard whose charts run in the browser (OJS cells, Observable
Plot) and query the Hugging Face parquet through duckdb-wasm. A served
site, not `file://`.

The design template is the tennis project's "Tennis Trends" artifact:
its layout, style, formatting and simplicity. Its code and data stay in
that project. Everything here is re-implemented.

## Pages: one per hierarchy level

The template's navigation is the data hierarchy, one page per level, and
analysis type is a chart attribute rather than a page. Same here:

| Page | Level | Template equivalent | Answers |
|---|---|---|---|
| Sector | all stars in a sector | Overview | which stars have credible signals; how sensitive is the search |
| Star | star × sector, one light curve | Session | what does this star's light curve look like; what signals were found |
| Signal | events sharing a period | Drill | is the signal real: folded curve, odd/even depths, SNR against the noise cutoff |
| Transit | one dip | Rally | depth, duration, shape of each dip |
| Cadence | one flux measurement | Stroke | raw flux and quality flags around a point |
| Calibration | sector-level | (advanced) | detection rate from planted transits; false-alarm cutoff from flipped curves |
| Schema, Exceptions, Details | pipeline | Schema, Exceptions, Details | tables and keys; stars dropped and why; sources, versions, licence |

Exceptions lists stars not searched and why (download failed, no good
rows, camera 1 losses), with counts from the manifest.

## Template components: verdicts

Every component of the template, with a verdict.

| Component | Verdict | How here |
|---|---|---|
| Single wrap container, fluid padding | use | same max width and `clamp()` padding |
| Hero chips (pill, dot, bold number) | use | sector, stars searched, signals above cutoff, hours of data; built from the `stars` and `manifest` tables, never typed |
| Sticky top nav, pill links | use | Quarto navbar styled to match, one link per page |
| Hierarchy as navigation | use | the page table above |
| Hash routing with fade | not applicable | Quarto handles pages |
| Section head: h2 + the question it answers | use | every page and chart opens with its question |
| Tabset, one chart per tab, first tab default | use | Quarto `.panel-tabset` |
| "Cards are tabsets" (never stacked cards) | use | a build check fails on two stacked cards |
| Drill-down by changing page | use, extended | the template only moves between pages; here a click on a star or signal row opens the next page for that star or signal (`?tic=`, `?signal=`), because the data is too large to pre-render per star |
| Smart anchors (reveal tab then scroll) | use | links to a chart open its tab |
| Internals toggle (hide pipeline pages and advanced tabs) | use | Calibration, Schema, Exceptions, Details and advanced tabs hidden by default |
| Text-size toggle (one token drives all sizes) | use | same single `--fs-base` token |
| Pre-rendered light/dark SVG chart pairs | not applicable | live Observable Plot themed by CSS tokens, because stars are chosen at run time |
| Chart caption (method, caveats, n; bold n warning when small) | use | under every chart |
| "Show as a table instead" | use | every chart, from the same query result |
| Data tables (mono tabular numbers, uppercase header) | use | same styling |
| History table with sparklines | use, adapted | Sector page, one row per star. A light-curve sparkline for every star would mean 1,000 one-star reads, so the sparkline shows the SNR of the star's top signals instead |
| Sortable, filterable tables | use | the stars and signals tables |
| Disclosure (`details` with caret) | use | "About this page", caveats |
| Callout | use | sparingly, for the noise cutoff and data caveats |
| Key–value list | use | Details page: versions, data DOI |
| Tooltips on `[title]` | use | Quarto's bundled Tippy; definitions of terms (BLS, SNR, cadence) on hover |
| Unit hint (secondary unit on hover) | use | period in days shown, hours on hover; depth in ppm shown, fraction on hover |
| Mermaid diagrams with clickable nodes | use | pipeline and data hierarchy on Details |
| Chart catalogue (name, page, level, viz type, variables, title, tab label) + tests | use | a catalogue table drives the tabs; tests check names match, tab labels are short and unique, the level equals the unit of observation |
| Nomenclature check | use | one term per concept (signal, event, cadence) checked in prose |
| Badges for flagged rows | use | flagged quality bits, stars below the cutoff |
| Footnotes and sources on Details only | use | MAST and QLP DOI, licence, pipeline commit |
| Inline data array | not applicable | queries against Hugging Face, with loading states |
| Vendored Tippy and mermaid tooltip workarounds | not applicable | artifact-host constraints that Quarto does not have |
| Range slider | add (not in template) | light curves: a range slider over the sector's days, default the whole sector |
| Download buttons, dropdown filters, theme toggle button | not used | absent from the template; keep it that way |

## Style

From the template, as tokens on `:root` with the same dark-mode strategy
(`prefers-color-scheme`, overridable by `data-theme`; all ink tokens
near-white in dark mode):

- Surfaces, ink (three levels), lines (two), three semantic hues each with
  `-soft` and `-ink`. Here: primary series (flux), secondary series
  (model or folded fit), accent (active state, signals above cutoff).
- Fonts: a condensed display face for headings, a sans for body, a mono
  for navigation, tabs and every number; tabular numbers throughout.
- Radius 14 / 9, two-layer soft shadow, spacing scale 4 / 8 / 12 / 18 / 32.
- Text width capped at about 62 characters.

## Charts

- Observable Plot, themed from the same CSS tokens.
- No bar charts and no pie charts: dot plots, lines, points, histograms.
- Units in every axis title. Major gridlines only. Legend on top, no title.
- Titles phrased as questions; method and n in the caption.
- Dark-mode contrast check after every render.

## Open

- Which stars appear on the Sector page by default (all 1,000, or those
  with a signal above the cutoff).
- Whether the per-star sparkline needs its own small hosted table.

## Loading speed (2026-10-29)

Owner targets, cold in real Chrome against Hugging Face (HF): Sector stars
table under 5 s (aim 2.5 s); one star (Star page light curve, Signal page folded
curve) under 2 s. Measured on build 80759ad by the owner: Sector 8.2 s, Star
5.7 s, Signal 5.7 s.

### What was wrong

Every small table was read with `registerFileURL` + `read_parquet`. All queries
share one duckdb-wasm connection, so they ran one after another, each costing a
probe, the footer and the data (about 0.4 to 0.5 s per request on HF). The Sector
page also read the footer of `cadences_10min.parquet` for the "days of data" chip
before it could show its chips.

### What changed

1. stars, signals, events, threshold, calibration, manifest: one whole-file
   `fetch()` each (63 KB, 157 KB, 1 KB, 28 KB), started when the page mounts, in
   parallel with the database start-up; then `registerFileBuffer` and a local
   query. Only the tables a page's first view needs are fetched at once.
2. Progressive render: chips and the table appear when their own data arrives.
3. The "days of data" chip reads the cadences footer after the first chart is up.
   No small table holds the sector's time span (min/max of events or signals is
   not the sector's span), so this read stays, off the critical path. **Next
   restage: add the sector's first and last observation time to a small table
   (for example `manifest` or `threshold`), then the chip needs no footer read.**
   The hosted data was not changed.
4. The engine's WebAssembly file (6 MB over the wire) and worker script are
   fetched when the page mounts, so they download in parallel with the module
   import chain. Plot is imported at mount on Star, Signal and Calibration.
5. `data-ready` / `data-ready-ms` on `<body>` and performance marks on every page;
   `scripts/time_dashboard.mjs` measures, `scripts/record_dashboard_timing.R`
   records to `plans/run_log.csv` (stage `dashboard`, step `page:<name>`).

### Measured (cold: fresh Chrome profile per run, 3 runs, real HF and jsDelivr)

Median of three, milliseconds to the first chart or table. Limits: Sector 5000
(aim 2500), Star 2000, Signal 2000.

| Page | Before (owner) | Whole-file reads, cache off | Same, cache on | + wasm early fetch, Plot at mount | Final run (recorded) | Limit | Verdict |
|---|---|---|---|---|---|---|---|
| Sector | 8200 | 2101 (2101, 2017, 2276) | 2409 (2409, 2587, 2297) | 2200 (2324, 2200, 1936) | 2000 (1943, 2170, 2000) | 5000, aim 2500 | PASS, aim met |
| Star | 5700 | 2415 (2585, 2277, 2415) | 2636 (2681, 2601, 2636) | 2522 (2778, 2336, 2522) | 2395 (2289, 2459, 2395) | 2000 | FAIL |
| Signal | 5700 | 2846 (2337, 2846, 2927) | 2658 (2421, 2886, 2658) | 2139 (2204, 2139, 2075) | 2350 (2350, 2499, 2308) | 2000 | FAIL |

Run-to-run spread is 200 to 500 ms (the HF CDN answers a 65 KB file in 0.6 to
0.8 s on some runs and 0.4 s on others), so differences under about 300 ms between
columns are not established. The early WebAssembly fetch moved the database-ready
time from a median of 1.6 s (five Sector runs without it) to 1.3 s (seven with it) (the
only effect measured on its own).

### Where the time goes (Star page, final run 1, ms since navigation start)

| Start | End | Request |
|---|---|---|
| 167 | 249 | duckdb-wasm module (+esm) |
| 167 | 280 | engine worker script |
| 167 | 965 | engine WebAssembly file, 6.2 MB |
| 167 | 249 | Observable Plot (+esm) |
| 167 | 410 | stars.parquet and signals.parquet: HF answers 302 (redirect), in parallel |
| 410 | 1030 | stars.parquet (65 KB) and signals.parquet (161 KB) from the HF CDN, in parallel |
| 1286 | | database ready (WebAssembly compiled and started) |
| 1286 | 1826 | first parquet query on the database (one-off about 0.5 s; a plain `SELECT 1` costs 20 ms) |
| 1828 | 1962 | range request to `cadences_by_star.bin`: 302 redirect |
| 1962 | 2239 | range request: 94,926 bytes, status 206 |
| 2248 | | light curve decoded; chart drawn, `data-ready-ms` 2289 |

All data requests run in parallel and finish by about 1.0 s. The page then waits
for the database: ready at about 1.3 to 1.5 s, the first parquet query a further
0.5 s, then the light curve's own range request (0.4 s, because it cannot leave
before the stars row is known, and the stars row needs the database). Sector is
the same chain without the range request, which is why it meets 2.5 s and Star and
Signal do not meet 2 s.

### What would get one star under 2 s (not done; needs an owner decision)

duckdb-wasm is on the critical path of the light curve: about 1.4 s to be ready
(6 MB download plus compile), 0.5 s for the first parquet query, 0.4 s for the
range read. Any layout that still needs duckdb-wasm for the light curve ends near
2.2 to 2.4 s cold on this network. Options:

- Read the stars row and the light curve without duckdb-wasm (a small pure
  JavaScript Parquet reader with zstd; a new pinned library). The range read could
  then leave at about 1.0 s, and the page would be ready near 1.5 s. The engine
  would load afterwards, only for the tabs that need SQL.
- Host the one-star light curve in a format a browser decodes natively
  (for example float32 arrays in a binary file next to `cadences_by_star.bin`),
  plus the offsets in a JSON file. Changes the hosted data.
- Accept about 2.4 s cold. A repeat visit is faster: the engine and libraries are
  cached (not measured here; the harness always starts from an empty profile).
