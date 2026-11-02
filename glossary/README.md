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
   shell). It writes `dashboard/glossary.json`, `dashboard/_glossary.md` and
   `glossary/glossary_standalone.html`, and stops with the list of problems if
   the glossary is invalid. `scripts/build_dashboard.R` runs it too.
4. Commit `terms.yml` and the three outputs together.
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
