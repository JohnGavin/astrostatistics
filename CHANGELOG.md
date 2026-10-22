# Changelog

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
