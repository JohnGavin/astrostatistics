# Changelog

## 2026-10-29 (dashboard v1: Quarto site with OJS, Observable Plot and duckdb-wasm)

- `dashboard/`: a Quarto website (Quarto from the Nix env, `default.R` gains
  `quarto`, `default.nix` regenerated with rix) that reads the hosted Hugging
  Face tables in the browser. Pages: Sector (hero chips from the tables, a
  sortable and filterable stars table, noise-cutoff dot plot), Star (light curve
  by one byte-range request, range slider over days, one fold tab per signal,
  signals table), Signal (folded curve with a window slider, odd vs even,
  versus noise, events), Calibration (internals: recovery by depth, noise
  floor), Details (sources, versions). Design: tokens on `:root` with dark mode,
  Oswald / Public Sans / IBM Plex Mono from Google Fonts, pill navigation with
  an internals toggle and a text-size toggle, every chart with a question title,
  a caption and "Show as a table instead". No bar charts, pie charts or value
  boxes. Status of every template component: `plans/0008-dashboard.md`.
- `dashboard/catalogue.csv` is the one list of charts; it drives the tabs.
  `R/dashboard_catalogue.R` checks it against the renderers in `lib/charts.js`
  and the pages; `R/dashboard_checks.R` fails the build on stacked cards, a
  number typed into prose or a sentence in JavaScript, an unpinned CDN version,
  a disallowed host, a colour outside the tokens. `scripts/build_dashboard.R`
  renders, checks, and appends stage `dashboard` rows (render seconds, site
  bytes, check seconds) to `plans/run_log.csv`.
- The first run of the typed-number check found a real one (the HTTP status
  206 in an error message); it is now a named constant.
- Tests: `test-dashboard-catalogue.R`, `test-dashboard-checks.R`,
  `test-dashboard-astro.R` (runs `dashboard/tests/astro.test.mjs` in node).
- Post-render contrast check wired in `dashboard/_quarto.yml`: passes on all five
  pages. Read in headless Chrome against the hosted data (dark mode for every
  page and tab; the Sector page also in light mode at phone width). Nothing is
  published.

## 2026-10-29 (one-star read layout: one request per star)

- Problem: one star cold in the browser is 8 sequential range requests (about
  0.41 s each through HF), 3.0 to 3.7 s. New layout `cadences_by_star.bin`: each
  star's `time, flux, flux_err` as its own small parquet file (zstd level 19),
  end to end; `stars.parquet` gains `cad_offset`, `cad_bytes`, `cad_rows`. A reader
  sends ONE `Range` request and queries the bytes with `registerFileBuffer`.
  Measured locally in Chrome (duckdb-wasm 1.29.0): 1 request, 105,939 B, against 8
  requests, 1,453,827 B today. Estimated HF cold time 0.4 to 0.5 s (estimate:
  requests x median measured request). Other layouts: footer prefetch 4 requests
  (about 1.6 s), one file per star 5 requests (about 2.0 s). Details:
  `plans/0007-precompute-and-host.md`, "One-star read layout".
- `R/star_blob.R` (build, read back, `verify_star_blob`, `add_star_index`,
  `write_star_files`); `stage_hf()` builds and verifies it and lists it in the
  manifest and dataset card; `scripts/verify_star_blob.R` (exit 0/1/2/3);
  `CONFIG$hf_star_columns`. Staged under `data/hf_stage/` (run-log runs
  `read-speed-1` uncompressed 159.2 MB, `read-speed-2` 81.0 MB). Nothing uploaded.
- `scripts/serve_browser.py` serves `/data/<file>` with byte ranges, HEAD, 404 for
  anything outside its data dir, and an optional request log.
- `browser/read_timing.html`: `?data=local` reads from that server and judges
  nothing; new "candidate" steps (A footer prefetch, B range read, C file per star)
  are reported but do not change the overall verdict. Local run recorded as
  `browser-local-20261029T102349` in `plans/run_log.csv` and
  `plans/browser_read_timing.csv`.
- Tests: `test-star-blob.R`, `test-serve-data.R`, additions to `test-hf-stage.R`,
  `test-browser-timing.R`. Falsified: a stray byte per offset in the builder (8
  failures) and a server that ignores `Range` (3 failures); both restored.

## 2026-10-27 (browser timing: sanitised capture and recording)

- `browser/read_timing.html` now runs in Chrome (duckdb-wasm imported from
  jsDelivr's `/+esm` build). It keeps only scheme, host and path of any URL in
  the table, JSON, console line and saved file, and labels requests with a host
  class (`resolve`, `cdn`, `jsdelivr`, `local`) instead of a host. The redirect
  target's signature and expiry never leave the page.
- Capture without a download: `scripts/serve_browser.sh` now runs
  `scripts/serve_browser.py` (stdlib, `127.0.0.1` only); with `?save=1` the page
  POSTs its results to `/results` and shows `saved: <file>` (in gitignored
  `browser/results/`). The server also refuses any body with a signature marker,
  a URL query string or more than 1 MB.
- Recording: `R/browser_timing.R` and `scripts/record_browser_timing.R` parse the
  saved JSON (schema 1) into `plans/run_log.csv` rows (stage `1c-hf`, run
  `browser-<started_utc>`) and per-request rows in `plans/browser_read_timing.csv`,
  and print PASS / FAIL / INDETERMINATE. No browser timings are recorded yet.
- Tests: `test-browser-timing.R`, `test-serve-browser.R`; the fixture
  (`tests/testthat/fixtures/read_timing_results.json`) is generated by running
  the page's own result-shaping code in node (`scripts/read_timing_fixture.mjs`).
  Falsified: with the URL sanitiser disabled the leak test fails (4 failures);
  with the server's refusal checks disabled the server test fails (10 failures);
  both restored.

## 2026-10-27 (read-time diagnosis, browser timing page)

- Measured why one star takes about 3.5 s from `hf://` in R/DuckDB
  (`scripts/diagnose_hf_read.R`, `R/hf_diagnose.R`, DuckDB's own HTTP log).
  A cold one-star query is 7 sequential requests (HEAD, footer, 5 data reads,
  ~1.1 MB), each 0.3 to 0.7 s whatever its size. Time follows request count
  times per-request latency, not bytes. Every request is first redirected
  (HTTP 302); reading through the final CDN URL takes 1.96 s (full) and 2.03 s
  (10-min) instead of 3.6 s, still no margin under 2 s. Details, other URL
  forms and cache settings: `plans/0007-precompute-and-host.md`,
  "Read-time diagnosis". Rows in `plans/run_log.csv` (stage `1c-hf`, run
  `diagnose-20261027T211853`); tables `plans/hf_read_diagnosis.csv`,
  `plans/hf_read_hops.csv`.
- New: `browser/read_timing.html` (duckdb-wasm 1.29.0 pinned, from jsDelivr)
  times the stars read and one star on both cadence files, cold and warm, and
  marks PASS / FAIL / INDETERMINATE against 5 s and 2 s;
  `scripts/serve_browser.sh [port]` serves it on localhost. NOT yet run in a
  browser: the browser criteria stay INDETERMINATE. CORS and 206 range
  responses were checked with curl on the resolve URL and the CDN URL.
- Tests: `test-hf-diagnose.R` (11 blocks, 6 snapshots; parsing and summary
  logic against fixtures, page constants, the page's request recorder run in
  node against fake `XMLHttpRequest`). Falsified: `rng_end + 1 == size` changed
  to `rng_end == size` (5 failures), and the recorder's `Range` capture broken
  (1 failure); both restored. Full suite: 470 pass (416 before), 0 fail,
  1 skipped (the integrity test that needs `tar_make()` outputs).

## 2026-10-27 (Hugging Face upload live, read-back PASS)

- Uploaded: https://huggingface.co/datasets/JohnGavin/tess-qlp-s0098-prototype
  (commit `ff3b19281c72ca7ad18bf0dc7adcded3111f3d8a`). `scripts/verify_hf.R`
  read it back twice: STATUS PASS for all 11 files.
- R/duckdb read timings (not a browser; browser criteria still INDETERMINATE):
  `stars` 2.387 s then 1.452 s (under the 5 s target); one star at full
  resolution 3.391 s then 3.577 s; one star at 10 min 3.562 s then 3.457 s (both
  above the 2 s target in R; cause not yet measured). Rows in
  `plans/run_log.csv`, stage `1c-hf`.
- Tests: snapshot tests added to all 17 test files (the owner's snapshot rule;
  every file starts with `testthat::local_edition(3)`, snapshots in
  `tests/testthat/_snaps/`). 355 pass before; 416 pass, 0 fail, 1 skipped
  after (the integrity test that needs `tar_make()` outputs). Falsified: a
  reworded `cli_abort()` message in `R/urls.R` turned `test-urls.R` red.
- Fix: scripts no longer assume the working directory is the project root;
  `verify_hf.R` with no `MANIFEST.csv` exits 3 (INDETERMINATE) with a message,
  not 1 (which means a mismatch).

## 2026-10-25 (Hugging Face staging, upload script, read-back check)

- New: `scripts/stage_hf.R` / `R/hf_stage.R` build the gitignored
  `data/hf_stage/` (7 small tables, `cadences` and `cadences_10min` sorted by
  star with 98,304-row groups, generated dataset card, `MANIFEST.csv` with
  sha256 and per-column sums). Columns holding local paths are dropped (none
  were); a decoded scan of every staged parquet aborts on a path, user name or
  email. Sizes and staging time: `plans/run_log.csv`, stage `1c-hf`.
- New: `scripts/upload_hf.sh`: dry run unless `APPLY=1`; always runs
  `hf auth whoami`; refuses a manifest mismatch or a forbidden string; exit 3
  (INDETERMINATE) when it cannot publish. `scripts/verify_hf.R` reads the hosted
  copy back and compares it with the manifest (exit 0 / 1 / 3).
- Status: staged and dry-run only; the upload token is invalid, so nothing is
  on Hugging Face and the `hf://` read-back is untested (INDETERMINATE).
  `config.R` gains `hf_repo`, `hf_stage_dir`, `hf_row_group`.
- Tests: 355 pass, 0 fail, 1 skipped (the integrity test that needs
  `tar_make()` outputs, absent in this worktree); 154 are new. Each guard was
  seen to fail on purpose (see plans/0007, "Hugging Face upload").

## 2026-10-24 (stage 1c: 1,000 stars, storage measurements)

- Stage 1c of plans/0007: `n_stars` 1,000, 100 injection stars, flipped
  quantile 0.999. One `tar_make()` call, 21 min 9 s, 1,000 of 1,000 downloads
  ok, 821 searched, 0 crew crashes. Results in plans/0007 "Stage 1c result";
  timings and sizes in `plans/run_log.csv` (run `n1000`). No detection claim.
- Finding: the flipped-noise tail is much longer at n = 821 than at n = 84
  (q99 102, max 236); 2 real stars exceed the flipped maximum, untested.
- Finding: the pipeline's own `cadences.parquet` is one row group, so no
  pruning; a copy sorted by star with 98,304-row groups lets a one-star query
  read 1 of 101 row groups (local proxy: 7 requests, 1.1 MB); a shuffled copy
  reads all 101 (567 requests, 132 MB).
- New: `threshold_by_camera`, `camera_summary`, `bin_cadences`,
  `write_parquet_ordered`, `row_groups_touched`, a stdlib Range server for the
  local proxy, `plans/storage_1c.csv`. Fix: the 0.999 quantile no longer
  collides with 1.0 in metric names. Browser (HF, duckdb-wasm) timing is
  INDETERMINATE: not measured.

## 2026-10-24 (owner decisions A and B on the stage 1b fixes)

- Removed `R/crew_handles.R`, its call in `_targets.R` and its test: it was a
  copy of `crew` 1.3.0's internal `launch_worker()` (third-party code).
- Injection targets no longer receive the 1M-row `cadences` table: new target
  `inj_lcs` holds one star's light curve per design row and `inj_results` maps
  over it. With no patch, `inj_results` ran 3 of 3 single-call runs with 0
  crashes (8 launches each); the old payload crashed in the control run (33
  launches). `deployment = "main"` was not needed. New tests (seen to fail).
- `bls_durations` back to the 1b grid (max 0.2 d): the 0.3/0.4 d grid raised the
  flipped 99th percentile (51 to 60) without better injection recovery.
  `plans/duration_comparison.csv` kept as the record. Run `fixes_nopatch`
  (settings of `fixes_control`) reproduces signals, stars, events, threshold,
  cadences, quality_bits and calibration (minus `seconds`) exactly; run-log rows
  added.

## 2026-10-24 (later: stage 1b fixes, plans/0007 "Stage 1b fixes")

- Each target now depends only on the settings it uses: functions take their
  settings as arguments, `_targets.R` builds one settings target per stage
  (`CONFIG_STAGES` in `config.R`). A search-only change leaves the downloads up
  to date; a control run reproduces 1b run 2 exactly.
- Found the cause of the `crew` worker crashes: a worker's process handle was
  garbage collected and `processx` killed the worker (3-arm experiment: 28
  crashed tasks against 0). `keep_crew_worker_handles()` fixes it; worker logs
  were not the fix (earlier note withdrawn).
- New `quality_cadences` target and `camera`/`ccd` columns: bits 2^29, 2^30 and
  2^11 and the non-finite rows measured across stars, cadences, runs, orbits and
  cameras (`plans/quality_flag_findings.csv`). Measurements only; the
  `QUALITY == 0` mask and every bit meaning are untouched.
- Duration grid extended to 0.4 d (0.6 d is refused by astropy with the 0.5 d
  minimum period): the top-duration pile-up moved to the new edge (41 at 0.2 d
  became 38 at 0.4 d). `plans/duration_comparison.csv`. No detection claim.
- Run log rows for `fixes_control`, `fixes_quality` and `duration_grid`.

## 2026-10-24

- Stage 1b of plans/0007: 100 stars (superset of 1a, asserted), 8 `crew`
  workers. Added quality-flag accounting per star, orbit and bit (the
  `QUALITY == 0` mask is unchanged), a noise threshold from the flipped light
  curves, injection-recovery on 10 random stars x 3 depths, and a `run_log`
  (committed `plans/run_log.csv`) of timings and file sizes per stage, run and
  step.
- Two runs differing only in the BLS period ceiling (20 d, 28 d); results in
  plans/0007 "Stage 1b result". No detection claim.
- Finding: of 2.42 million rows, 47.7% have `QUALITY != 0` and a further 9.8%
  pass it but have non-finite values; bit 29 is set on 89% of flagged rows. Bit meanings are not in the FITS header and are not guessed.
- Finding: injection workers crashed under `crew` unless worker logging was
  on (cause INDETERMINATE); `_targets.R` now logs to `data/crewlogs`.

## 2026-10-22

- Stage 1a of plans/0007: a `targets` pipeline (R, `crew` with 2 local
  workers) runs 10 randomly sampled Sector 98 stars end to end, locally, with
  no upload: target list, seeded sample, FITS fetch and reduce, 10-minute
  binning, astropy BLS through `reticulate`, flipped-light-curve noise search,
  injection-recovery controls, parquet tables in gitignored `data/`.
- Nix environment from `default.R` (rix, date 2026-02-02, R 4.5.2, Python 3.13
  with astropy and numpy). All settings live in `config.R`.
- 64 testthat checks; each was seen to fail on purpose (see plans/0007).
- Finding: 2 of the 10 stars have QUALITY != 0 on every row, and 58% of all
  rows are dropped by the QUALITY == 0 rule. Recorded in plans/0007.

## 2026-10-21

- Created local git repo (no remote yet; will become public).
- Moved the TESS transit-search idea here from llm#1505 as local `ISSUES.md`
  #1–#5: charter, Sector 98 data-product survey, search benchmark, stack,
  output hierarchy.
- Added `bench/bls_bench.py`: astropy BLS took 10.35 s per synthetic
  light curve on one core (203,369 trial periods) and recovered the
  injected period.
- Gitignored the personal-notes symlink `astrostatistics.md`.
