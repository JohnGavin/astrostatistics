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

### 2026-11-10: request 0 made; the page documents no machine-readable URL; outcome INDETERMINATE (no documented URL), stopped

Branch `s110-exofop`, after the owner's "go" (#35). The parser, the tests and the
fetch code were committed first (R/exofop.R, tests/testthat/test-exofop.R; commit
before this note).

- **Request 0** was one GET, by `exofop_fetch_cached()`, of
  `https://exofop.ipac.caltech.edu/tess/`. This plan names "ExoFOP's own download
  help page" but gives no address, and the repository held none, so the address is
  the one ExoFOP page that is certain to exist: its front page (`exofop_help_url`
  in config.R). HTTP 200, 15,784 bytes, sha256
  `49626c7c808fe84059ba75705a57d550c937fdc0c972498c2628ba5ee8aebbe2`, fetched
  2026-11-10T11:50:17Z, cached in gitignored `data/exofop/help.html`, logged in
  `plans/run_log.csv` (stage `exofop`). Generic User-Agent, no email, no account,
  no cookies, no key.
- **What the page says** (read as untrusted data). It is the ExoFOP-TESS front page:
  menus and links to HTML table views (`view_toi.php`, `view_ctoi.php`,
  `search_tois.php`), a bulk download of the TESS Candidate Target List
  (`CTL_v8_ExoFOP-TESS.csv.gz`, not a TOI table), and one link whose text is
  "ExoFOP Download Functions" (`Introduction_to_ExoFOP_php_functions.php`). It states
  no URL for a target record or for the TOI table in any machine-readable form.
- **Therefore** requests 1 and 2 have no documented URL. This plan says no URL is
  guessed, so neither was made: `exofop_target_url` and `exofop_toi_table_url` stay
  NA in config.R, and the fetch refuses. Outcome: **INDETERMINATE (no documented
  URL)**, recorded in `plans/exofop_outcome.csv`, `plans/exofop_requests.csv` and
  the empty `plans/exofop_rows.csv`, written by the pipeline. No exofop forecast
  exists and nothing was frozen: `plans/forecast_s110_exofop.*` do not exist.
- **Requests made: 1 of at most 3.** Requests 1 and 2 remain in the budget.
- **Needs the owner:** the page most likely to document the downloads (not read, so
  unverified) is `Introduction_to_ExoFOP_php_functions.php`, linked from request 0's reply. Fetching
  it would be an extra request: with it, requests 1 and 2 could not both stay inside this plan's "at most three", so it was not
  made. A later dated note can authorise it (it would replace request 0's role) and
  then requests 1 and 2 follow as written. The NASA Exoplanet Archive fallback needs
  its own amendment (see "Not in this plan").

### 2026-11-11: the owner raised the cap from 3 to 4 requests; request 0b is one GET of the "ExoFOP Download Functions" page

Owner "go" 2026-11-11 (ISSUES.md #35). This note is committed before the request.

- **The cap is now 4 requests.** The extra one, **request 0b**, is one GET of the page that request 0's reply links as
  "ExoFOP Download Functions". Requests 1 and 2 stay as written above (the target record, and the TOI table only if
  request 1 settles nothing), each made only if request 0b documents a machine-readable address for it. Requests made
  so far: 1 (request 0, 2026-11-10). With 0b that is 2 of at most 4.
- **The address is not typed here.** It is read from the cached reply of request 0 (`data/exofop/help.html`) by
  `exofop_link_url()` (R/exofop.R): the one anchor whose text is `exofop_functions_link_text` in config.R, its href
  resolved against `exofop_help_url`, and accepted only when it is an https address on the same host as the front page.
  The page it gives, by that code on the cached reply, is
  `https://exofop.ipac.caltech.edu/tess/Introduction_to_ExoFOP_php_functions.php` (the href as written in the reply is
  `Introduction_to_ExoFOP_php_functions.php`, relative). That is the address the target `exofop_functions_link` computes; a
  different address would be a different request and needs its own note.
- **Rules as for request 0:** by the target `exofop_functions_file` (committed code), no account, no key, no cookies, the
  generic User-Agent, at least 5 s after the previous request, cached in gitignored `data/exofop/functions.html`, sha256
  and fetch time in `plans/run_log.csv`, refused above 20 MB (`exofop_max_bytes`), never repeated.
- **The reply is untrusted data.** It is read only by the committed function `exofop_documented_urls()`, which lists every
  address the page writes (hrefs and text) that is on the same site, with the text around it, into
  `plans/exofop_urls.csv`. Nothing on the page is executed or followed by the pipeline.
- **What happens next:** if that table documents an address that returns one target's record by TIC and/or the TOI table
  in a machine-readable form, a further dated note quotes the address(es) from `plans/exofop_urls.csv`, is committed, and
  only then are requests 1 and (if needed) 2 made. If it documents none, the outcome stays INDETERMINATE (no documented
  URL), with that reason, and nothing more is requested.
- The older follow-up stage (plan 0016) holds two ExoFOP download addresses in config.R (`exofop_toi_url`,
  `exofop_ctoi_url`). They came from an earlier plan, are not documented by anything read for this one, and are not used by
  this plan.

### 2026-11-11 (b): request 0b made; the page documents both addresses; requests 1 and 2 authorised as written

Committed before request 1.

- **Request 0b** was one GET, by `exofop_fetch_cached()` through the target `exofop_functions_file`, of
  `https://exofop.ipac.caltech.edu/tess/Introduction_to_ExoFOP_php_functions.php`: HTTP 200, 308,973 bytes, sha256
  `2ed1856d09e8c49eb0401ab2634a27794f79fb0e65ce30f3c73004339ebd0856`, fetched 2026-11-11T16:07:22Z, cached in
  gitignored `data/exofop/functions.html`, logged in `plans/run_log.csv` (stage `exofop`, step `functions-20261111T160722`).
  Generic User-Agent, no email, no account, no cookies, no key. Requests made so far: 2 of at most 4.
- **What the page documents** (read as untrusted data, only through `exofop_documented_urls()`; every row is in
  `plans/exofop_urls.csv`, 145 listed addresses on the same site, with the text around each):
  - **A target record by TIC id, machine-readable:** `target.php?id=[nnnnnnnnn]&json`, "Downloads contents of ExoFOP
    Overview page in a JSON format", sample call
    `https://exofop.ipac.caltech.edu/tess/target.php?id=278683844&json`. For request 1 the id is ours, so the address is
    `https://exofop.ipac.caltech.edu/tess/target.php?id=4206066&json` (`exofop_target_url` in config.R holds the template
    with `{id}`; `exofop_target_ext` is `json`).
  - **The TOI table, machine-readable:** the page documents `download_toi.php` with `output=[text|csv|pipe]`, and says the
    full table "can also be accessed much quicker by downloading pre-built files in multiple formats", one of them
    `https://exofop.ipac.caltech.edu/tess/json/tois.csv` ("comma-delimited"). Request 2, if it is needed, is that file
    (`exofop_toi_table_url`), refused if over 20 MB.
- The test `the addresses of requests 1 and 2 are ones the Download Functions page documents` checks that config.R's two
  addresses are listed in `plans/exofop_urls.csv` (the template by its documented form, the TOI table exactly).
- **Next:** request 1 (the target record), by the target `exofop_target_file`. Request 2 only when request 1 got a reply
  and settled nothing (`exofop_need_toi_table()`), as written above. The extra budget of 0b is used; requests 1 and 2
  make 4 in all.
- **A bookkeeping effect of the committed tables:** `plans/exofop_requests.csv` and `plans/exofop_outcome.csv` describe the
  latest build, so request 0 now shows status `cached` and no fetch time there; its fetch facts (HTTP 200, 15,784 bytes,
  sha256 `49626c7c...`, 2026-11-10T11:50:17Z) stay in `plans/run_log.csv`, which is the record of every request.

### 2026-11-11 (c): request 1 made; outcome FOUND; the exofop forecast frozen; request 2 not needed

- **Request 1** was one GET, by the target `exofop_target_file`, of
  `https://exofop.ipac.caltech.edu/tess/target.php?id=4206066&json` (the documented form, note (b)): HTTP 200, 15,194 bytes,
  sha256 `00600311555c22ae97e5c64273ff1cbba37fc819edbded81fff620d935cbf0fe`, fetched 2026-11-11T16:11:39Z, cached in
  gitignored `data/exofop/target.json`, logged in `plans/run_log.csv`. Request 2 (the TOI table) was **not made**: request 1
  settled the question (`exofop_need_toi_table()` is false after FOUND). **Requests made in all: 3 of at most 4** (the
  run log holds all three; `plans/exofop_outcome.csv` now reports `requests_made` from it).
- **Outcome: FOUND** (`plans/exofop_outcome.csv`; every value below is from the parser's tables `plans/exofop_rows.csv`
  and `plans/exofop_outcome.csv`). TIC 4206066 is a TOI, TOI-7930, with two rows in the record's planet parameters:

| id | period (d) | period error (d) | epoch (BJD) | epoch (BTJD) | epoch error (d) | duration (h) | depth (ppm) |
|---|---|---|---|---|---|---|---|
| TOI 7930.02 | 3.18278784 | 3.9835e-06 | 2461040.113969 | 4040.113969 | 0.00182488 | 1.7752 | 461.53 |
| TOI 7930.01 | 11.13272674 | 1.2582e-05 | 2461034.264547 | 4034.264547 | 0.00181286 | 1.5207 | 910.28 |

  The row nearest the claimed period of signal A (3.18 d, within `inj_tolerance`) is TOI 7930.02, so that is the ephemeris
  of record for this plan. The other row, 11.13 d, is the period of signal B; it is kept in `plans/exofop_rows.csv` and no
  forecast is made from it (plan 0026 has no B forecast). Both rows carry the record's date, 2026-11-07 12:03:49.
- **Parser against the real reply.** The first run on the real record chose the right row but also listed a provenance row
  of empty fields at the head of `planet_parameters` (no period, no epoch) as a TOI row, and left duration, depth and date
  empty because the header names differ from the candidates written before any reply was seen. Fixed in committed code,
  with tests on a synthetic record of the same shape: rows with neither a period nor an epoch are dropped, and the
  candidates `dur`, `depp` (depth in ppm), `disp`, `pdate` were added to `exofop_columns` in config.R, from the real header
  as the parser listed it. The disposition of each TOI is in the record's separate `tois` list (`disp_tess`, `disp_tfop`),
  not in the parameter rows, so the `disposition` column stays empty; it is not used by any outcome.
- **The exofop forecast** of Sector 110 was computed with plan 0026's formula (one component, weight 1, unscaled: mean
  t0 + n P, sd sqrt(t0_err^2 + n^2 P_err^2)) for the 9 transits in the window, and **frozen** in its own write-once file
  `plans/forecast_s110_exofop.csv`, sha256 `1bdb58923dc9f9bc39462a4bd6e797ec43c631ea8e25155a931ce13af9979e87`
  (`plans/forecast_s110_exofop.sha256`), on 2026-11-11, before the freeze deadline (2026-12-01) and before any Sector 110
  data is public, so it counts as frozen with the others. `plans/forecast_s110.csv` was not touched (sha256 beginning
  `f49544e0`, unchanged). The database table `forecasts` now carries 9 rows with `source = exofop`, each with that file's hash.
- **Caveat on independence.** The ExoFOP record is dated 2026-11-07 (a date, not a statement of how it was made), and its TOI notes say "potential multi; variable host" with source `qlp-s98-ffi`. Whether
  it was derived independently of the pre-registered ephemeris cannot be told from the reply. The forecast is labelled
  with its source and fetch date and is scored as plan 0026 says.
- **Request 0b's address by code.** For the record: the address of request 0b was produced by `exofop_link_url()` from the
  cached reply of request 0, as stated in the note of the same date.
