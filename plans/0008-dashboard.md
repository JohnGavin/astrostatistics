# Plan 0008: dashboard

Status: design. Build starts after the one-star browser read passes (< 2 s,
plan 0007).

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
