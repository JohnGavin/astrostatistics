# astrostatistics

A reusable pipeline for finding periodic transit-like dips in large sets of
public stellar light curves, with statistical vetting and a drill-down
dashboard.

Status: planning. There is no code yet. See [ISSUES.md](ISSUES.md).

## Public by design

This repo will become public. It must hold no personal, private or
confidential information: no personal notes, contacts, credentials, health
or financial data. Any such file stays outside the repo or is listed in
`.gitignore`.

## Data policy

No datasets in git. Raw files stay at their archive (e.g. MAST). Derived
tables are parquet files on Hugging Face, queried through duckdb, following
the pattern of an existing data project.
