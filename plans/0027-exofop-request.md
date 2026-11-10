# 0027: request plan for ExoFOP-TESS: is TIC 4206066 a TOI, and what ephemeris is published

Written and committed before any request to ExoFOP (2026-11-09, branch
`s110-forecast`). The project rule is that no network request is made without a
committed request plan. This is that plan. No request has been made.

## Why

Plan 0026 compares our Sector 110 forecast with other people's. The
pre-registered times (Zenodo 23175179) are one. ExoFOP-TESS, the TESS
follow-up community site at the IPAC/Caltech exoplanet archive, publishes the
period and epoch of every TOI (TESS Object of Interest) and community TOI
(CTOI), with their errors. If TIC 4206066 is one, that ephemeris is a third
forecast.

## Requests (at most three, each made once, by code, never by hand)

0. **Read ExoFOP's own download help page** (one GET of an HTML page). Purpose:
   to find the documented machine-readable URLs. Requests 1 and 2 use URLs
   copied from that page into a dated note appended below before they are made.
   No URL is guessed.
1. **The target record for TIC 4206066,** in the machine-readable form the help
   page documents (CSV or JSON). One GET.
2. **The TOI table** (CSV), only if request 1 has no ephemeris and does not
   say "not a TOI". One GET, refused if the documented size or the
   `Content-Length` is over 20 MB.

## Rules

- No account, no key, no cookies. A generic User-Agent naming the project, with
  no personal details.
- One request at a time, at least 5 s apart, made once. Responses are cached
  under gitignored `data/exofop/`, with sha256 and fetch time written to
  `plans/run_log.csv`. Re-runs read the cache.
- Ingestion is by a committed, tested parser (`R/exofop.R`, new) inside the
  targets pipeline, never by reading the file by eye. Tests use a small
  synthetic fixture.
- Kept per TOI or CTOI row for this star: id, period and error, epoch (BJD or
  BTJD, converted and labelled) and error, duration, depth, disposition,
  source, date.
- **Outcomes:**
  - FOUND (an ephemeris with errors): becomes `source = exofop` in plan 0026's
    `forecasts`.
  - NOT_A_TOI: recorded, and no forecast is added.
  - INDETERMINATE (a failed request, an unexpected format, or a refusal), with
    its reason.
  An error and a "not a TOI" never share an outcome.
- The exofop forecast is computed from the published ephemeris with plan 0026's
  formula (one component, weight 1, unscaled). It is frozen with the others if
  fetched before the Sector 110 data is public. Otherwise it is labelled as
  fetched after the data.

## Not in this plan

- Other archives (the NASA Exoplanet Archive TOI table is the fallback if
  ExoFOP fails; it needs its own amendment first).
- Any other star.

## Dated notes

(none yet; the URLs for requests 1 and 2 are appended here after request 0)
