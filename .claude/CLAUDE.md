# Project: astrostatistics

| Key | Value |
|-----|-------|
| Environment | research |
| Visibility | private GitHub repo `JohnGavin/astrostatistics` since 2026-11-05; will become PUBLIC — no personal, private or confidential data |
| Issue tracker | GitHub Issues (owner decision 2026-11-14). `ISSUES.md` is a frozen archive: its `#N` numbers are the old local IDs that code comments cite, NOT GitHub numbers; its mapping table gives each open issue's GitHub number |
| Targets pipeline | `_targets.R` (R, crew with 2 local workers): QLP target list, seeded sample, fetch and reduce, astropy BLS via reticulate, calibration, parquet in gitignored `data/`. Settings in `config.R`; Nix env from `default.R` |
| Data storage | none in git; derived parquet on Hugging Face behind duckdb |

`astrostatistics.md` is a symlink to personal notes outside the repo. It is
gitignored. Never commit it or copy its contents here.
