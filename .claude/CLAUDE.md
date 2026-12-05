# Project: tess-transit-search

| Key | Value |
|-----|-------|
| Environment | research |
| Visibility | public GitHub repo `JohnGavin/tess-transit-search` (renamed from `astrostatistics` on 2026-12-05; public since 2026-11-29) — no personal, private or confidential data |
| Location | `astrostatistics/tess-transit-search/`: one subproject of the astrostatistics umbrella folder (not a repo); shares nothing directly with sibling subprojects (#34) |
| Issue tracker | GitHub Issues (owner decision 2026-11-14). `ISSUES.md` is a frozen archive: its `#N` numbers are the old local IDs that code comments cite, NOT GitHub numbers; its mapping table gives each open issue's GitHub number |
| Targets pipeline | `_targets.R` (R, crew with 2 local workers): QLP target list, seeded sample, fetch and reduce, astropy BLS via reticulate, calibration, parquet in gitignored `data/`. Settings in `config.R`; Nix env from `default.R` |
| Data storage | none in git; derived parquet on Hugging Face behind duckdb |

`astrostatistics.md` is a symlink to personal notes outside the repo. It is
gitignored. Never commit it or copy its contents here.
