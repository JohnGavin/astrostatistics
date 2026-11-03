# Glossary

Every technical term on the dashboard is written once, in `terms.yml`. Links on
the pages and the hover popups are built from it.

## Add or change a term

1. Edit `glossary/terms.yml`. Fields: `id` (kebab-case, never changed once
   used), `term`, `aka` (optional), `category` (one of `categories`), `short`
   (one plain sentence, shown in the popup), `body` (Markdown; link another term
   as `[text](#term-<id>)`), `links` (one to three https addresses with
   labels), `see_also` (ids), `formula` (optional: the id of a formula entry).
2. Never type a value the pipeline owns (a cutoff, a version, a worked-example
   number). Write `{{name}}`; the value comes from `examples.json` (`values`).
   A number left in the text needs a reasoned entry in `number_allow`.
3. Build: `Rscript --vanilla scripts/build_glossary.R` (inside the project's Nix
   shell). It writes `dashboard/glossary.json`, `dashboard/_glossary.md`,
   `glossary/glossary_standalone.html` and `glossary/glossary_share.html`, and
   stops with the list of problems if the glossary is invalid.
   `scripts/build_dashboard.R` runs it too.
4. Commit `terms.yml` and the four outputs together.
5. To link a term in a dashboard page, write
   `<a class="gl" href="glossary.html#term-<id>">text</a>`; the popup script
   (`dashboard/lib/glossary-popups.js`, loaded on every page) does the rest.

`tests/testthat/test-glossary.R` fails if a link or `see_also` names an id that
does not exist, a field is missing, a link is not https, a number is typed, a
placeholder has no value, or an output is stale against `terms.yml`.

## Worked examples

`examples.json` is written by the `glossary_examples` target
(`R/glossary.R`): each formula applied to the pipeline's own tables, with
constants read from astropy, and it stops if a recomputed value differs from
the stored one. After a pipeline change, run `targets::tar_make()` and rebuild.

## Share one page

`glossary/glossary_standalone.html` is a single file (inline CSS, scripts and
data). Publish it and link `<address>#term-<id>` to point at one term.

`glossary/glossary_share.html` is the same page for a host that adds its own
document skeleton (a claude.ai Artifact): no `<!doctype>`, `<html>`, `<head>`,
`<body>` or `<meta>` tags, no link to the dashboard-only `details.html`, a side
gutter that follows the device safe area. It is built by the same renderer
(`glossary_standalone_text(share = TRUE)`), so never edit a copy by hand: rebuild
and publish the file as it is. The page name (window title, header) is `title:` at
the top of `terms.yml` and nowhere else.
`Rscript --vanilla scripts/build_glossary.R --check` exits 1 when the share page
is stale or missing, holds a wrapper tag or the `details.html` link, or when
another source types the page name.

## Chart captions

Captions in `dashboard/lib/charts.js` link the first use of a term with
`gl("<id>", "text")` (from `lib/dash.js`). The dashboard build fails on an id that
is not in `glossary.json`.

## Check the reference links

`Rscript --vanilla scripts/check_glossary_links.R` (network; not a target) asks
for each external address (HEAD, then a ranged GET) and writes
`plans/glossary_links_<date>.csv`. Verdicts: reachable (2xx or 3xx), broken (404,
410, or a host name that does not exist), could not tell (403, 429, 5xx, timeout,
certificate or network error; the reason is in the CSV). Exit 0 all reachable, 1
any broken, 3 none broken but some could not tell. Replace a link only after the
new address is confirmed reachable and is the same authoritative resource.
