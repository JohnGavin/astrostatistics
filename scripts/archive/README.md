# Archived scripts

Scripts that did their job and are no longer part of the pipeline. They are kept so the plans that cite them still
point at real code (a plan cites `scripts/<name>.R`; the file is now `scripts/archive/<name>.R`, and the plans are not
edited). Each still starts from any working directory (it finds the project root from its own path), but none is
maintained: the inputs of most are frozen archives or finished network fetches, so a rerun may not reproduce the result.
The reasons are: frozen inputs, concluded (including post hoc checks), network fetch finished, superseded.

One line per script: name, the plan it served, why it is archived.

- `amendment2_windows.R`: plan 0022 (Amendment 2, the windows); network fetch finished (hosted reads of the cohort stars are cached; the evidence is rebuilt by `_targets_flipped_tail.R`).
- `amendment4_probe.R`: plan 0022 (Amendment 4 probe); network fetch finished (the five requests were made once and a real run refuses to repeat).
- `check_flipped_asteroids.R`: plan 0022 (Amendment 1, H7, SkyBoT); network fetch finished (answers cached).
- `check_flipped_asteroids_jpl.R`: plan 0022 (Amendment 1b, JPL Horizons); network fetch finished (answers cached).
- `check_single_reader.R`: ISSUES.md #9, one FITS reader; concluded (compares the old reader at an old commit with the new one).
- `compare_ceiling.R`: plan 0007 (period ceiling); frozen inputs (two archived runs).
- `compare_durations.R`: plan 0007 (duration grid); frozen inputs (two archived runs).
- `compare_edge_trim.R`: plan 0010 (edge trim); frozen inputs (archived stage 1c-seg tables).
- `compare_int_ids.R`: plan 0012 (integer ids); concluded (old and new data directories compared once).
- `compare_segments.R`: plan 0009 (segment normalisation); frozen inputs (archived stage 1c tables).
- `diagnose_flipped_tail.R`: plan 0022 (first diagnosis); concluded (hosted reads cached, decision recorded).
- `diagnose_gap_events.R`: plan 0018 (Amendment 1b); concluded post hoc.
- `diagnose_grid_loss.R`: plan 0018 (Amendment 1); concluded (decision recorded from a finished store).
- `diagnose_harmonic_tie.R`: plan 0018 (Amendment 1b); concluded post hoc.
- `diagnose_hf_read.R`: plan 0007 (read-time diagnosis); network fetch finished (the diagnosis is recorded).
- `edge_gap_check.R`: ISSUES.md #13, plan 0010; frozen inputs (untrimmed stage 1c-seg tables).
- `edge_trim_evidence.R`: plan 0010 (edge trim); frozen inputs (stage 1c-seg archive, before the trim).
- `extrapolate_ccd.R`: plan 0019 (one-detector slice); concluded (refuses to overwrite its result).
- `inspect_stars.R`: plan 0014 (by-eye check of six stars); superseded by the eclipsing-binary stage of plan 0023 in the main pipeline.
- `make_flipped_fetch_record.R`: plan 0022; superseded (run once; the record it made is committed).
- `measure_period_grid.R`: plan 0018 (Ofir grid against autoperiod); concluded (reads a finished pipeline store).
- `null_fap_masked.R`: plan 0011 (second amendment, post hoc check); concluded post hoc.
- `record_ccd_run.R`: plan 0019; concluded (refuses to overwrite its result).
- `render_plan_0009.R`: plan 0009; frozen inputs (fills the plan from `compare_segments.R` CSVs).
- `render_plan_0010.R`: plan 0010; frozen inputs (fills the plan from the `edge_trim_*.csv` files).
- `render_plan_0014.R`: plan 0014; concluded (fills the plan from the by-eye check, which is finished).
- `render_plan_0018.R`: plan 0018; frozen inputs (fills the plan from the `period_grid_*.csv` files).
- `report_1c.R`: plan 0007 (stage 1c); frozen inputs (a finished stage 1c store).
- `report_run.R`: plan 0007; frozen inputs (archived runs).
- `run_transit_timing.R`: plan 0024; one-off branch run of plan 0024 before the stage had run in the pipeline (the targets `out_timing_result_*` now write the CSVs).
- `select_ccd.R`: plan 0019; concluded (the detector was chosen and recorded).
- `storage_1c.R`: plan 0007 (step 7, storage measurements); concluded.
- `storage_proxy_1c.R`: plan 0007 (step 7d, local range-request proxy); concluded.
