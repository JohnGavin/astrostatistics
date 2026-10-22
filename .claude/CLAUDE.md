# Project: astrostatistics

| Key | Value |
|-----|-------|
| Environment | research |
| Visibility | local git only for now; will become a PUBLIC repo — no personal, private or confidential data |
| Issue tracker | local `ISSUES.md` (append-only IDs) |
| Targets pipeline | `_targets.R` (R, crew with 2 local workers): QLP target list, seeded sample, fetch and reduce, astropy BLS via reticulate, calibration, parquet in gitignored `data/`. Settings in `config.R`; Nix env from `default.R` |
| Data storage | none in git; derived parquet on Hugging Face behind duckdb |

`astrostatistics.md` is a symlink to personal notes outside the repo. It is
gitignored. Never commit it or copy its contents here.
