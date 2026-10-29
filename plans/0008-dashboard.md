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
