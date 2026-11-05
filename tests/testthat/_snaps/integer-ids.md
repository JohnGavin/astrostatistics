# the type table is the single home of the integer columns

    Code
      print(WHOLE_NUMBER_TYPES)
    Output
          tic_id     camera        ccd      bytes   cad_rows  cad_bytes cad_offset 
       "INTEGER"  "INTEGER"  "INTEGER"  "INTEGER"  "INTEGER"  "INTEGER"   "BIGINT" 

# as_whole_integer refuses what an integer cannot hold

    Code
      as_whole_integer(c(1, 2^31), "tic_id")
    Condition
      Error in `as_whole_integer()`:
      x Column tic_id holds 1 value past the 32-bit limit 2147483647 (first: 2147483648).
      i Change its type to BIGINT in WHOLE_NUMBER_TYPES (R/schema_types.R).

---

    Code
      as_whole_integer(c(1, 2.5), "camera")
    Condition
      Error in `as_whole_integer()`:
      x Column camera holds 1 value that is not whole (first: 2.5).
      i It is listed as a whole-number column in WHOLE_NUMBER_TYPES (R/schema_types.R).

# schema of the staged tables does not drift

    Code
      print(schema_of(st$out), row.names = FALSE)
    Output
                           file                 column    type
               cadences.parquet                 tic_id INTEGER
               cadences.parquet                   time  DOUBLE
               cadences.parquet                   flux  DOUBLE
               cadences.parquet               flux_err  DOUBLE
               cadences.parquet                quality INTEGER
         cadences_10min.parquet                 tic_id INTEGER
         cadences_10min.parquet                   time  DOUBLE
         cadences_10min.parquet                   flux  DOUBLE
         cadences_10min.parquet               flux_err  DOUBLE
         cadences_10min.parquet               n_points INTEGER
            calibration.parquet                   kind VARCHAR
            calibration.parquet                 tic_id INTEGER
            calibration.parquet             inj_period  DOUBLE
            calibration.parquet              inj_depth  DOUBLE
            calibration.parquet            best_period  DOUBLE
            calibration.parquet               best_snr  DOUBLE
            calibration.parquet              recovered BOOLEAN
            calibration.parquet        recovered_alias BOOLEAN
            calibration.parquet                seconds  DOUBLE
       control_cadences.parquet                 tic_id INTEGER
       control_cadences.parquet                   time  DOUBLE
       control_cadences.parquet                   flux  DOUBLE
       control_cadences.parquet               flux_err  DOUBLE
       control_cadences.parquet                segment INTEGER
         control_events.parquet                 tic_id INTEGER
         control_events.parquet                   rank INTEGER
         control_events.parquet                   time  DOUBLE
         control_events.parquet                  depth  DOUBLE
         control_events.parquet                   n_in INTEGER
         control_events.parquet                    snr  DOUBLE
         control_events.parquet     edge_distance_days  DOUBLE
         control_events.parquet              near_edge BOOLEAN
        control_signals.parquet                 tic_id INTEGER
        control_signals.parquet                   rank INTEGER
        control_signals.parquet                 period  DOUBLE
        control_signals.parquet                     t0  DOUBLE
        control_signals.parquet               duration  DOUBLE
        control_signals.parquet                  depth  DOUBLE
        control_signals.parquet              depth_err  DOUBLE
        control_signals.parquet                    snr  DOUBLE
        control_signals.parquet                  power  DOUBLE
        control_signals.parquet              depth_odd  DOUBLE
        control_signals.parquet             depth_even  DOUBLE
        control_signals.parquet         odd_even_sigma  DOUBLE
               controls.parquet                 tic_id INTEGER
               controls.parquet                 sector  DOUBLE
               controls.parquet       in_random_sample BOOLEAN
               controls.parquet           fetch_status VARCHAR
               controls.parquet          search_status VARCHAR
               controls.parquet    claimed_period_days  DOUBLE
               controls.parquet   claimed_radius_earth  DOUBLE
               controls.parquet            other_years VARCHAR
               controls.parquet                n_tests  DOUBLE
               controls.parquet        n_tests_verdict VARCHAR
               controls.parquet         n_tests_reason VARCHAR
               controls.parquet       prediction_start VARCHAR
               controls.parquet         prediction_end VARCHAR
               controls.parquet             source_url VARCHAR
               controls.parquet              date_read VARCHAR
               controls.parquet                verdict VARCHAR
               controls.parquet         verdict_reason VARCHAR
               controls.parquet       period_tolerance  DOUBLE
               controls.parquet          alias_factors VARCHAR
               controls.parquet           matched_rank  DOUBLE
               controls.parquet           match_factor  DOUBLE
               controls.parquet       period_rel_error  DOUBLE
               controls.parquet          reported_rank  DOUBLE
               controls.parquet                 period  DOUBLE
               controls.parquet                     t0  DOUBLE
               controls.parquet               duration  DOUBLE
               controls.parquet                  depth  DOUBLE
               controls.parquet              depth_err  DOUBLE
               controls.parquet                    snr  DOUBLE
               controls.parquet         odd_even_sigma  DOUBLE
               controls.parquet               best_snr  DOUBLE
               controls.parquet       flipped_best_snr  DOUBLE
               controls.parquet              noise_ppm  DOUBLE
               controls.parquet          cutoff_metric VARCHAR
               controls.parquet             cutoff_snr  DOUBLE
               controls.parquet           above_cutoff BOOLEAN
               controls.parquet     n_events_predicted  DOUBLE
               controls.parquet     n_events_with_data  DOUBLE
               controls.parquet min_edge_distance_days  DOUBLE
               controls.parquet     n_events_near_edge  DOUBLE
               controls.parquet             tic_status VARCHAR
               controls.parquet            tic_version VARCHAR
               controls.parquet                tic_rad  DOUBLE
               controls.parquet              tic_e_rad  DOUBLE
               controls.parquet               tic_teff  DOUBLE
               controls.parquet          tic_contratio  DOUBLE
               controls.parquet          header_radius  DOUBLE
               controls.parquet   implied_radius_earth  DOUBLE
               controls.parquet     implied_radius_err  DOUBLE
               controls.parquet          radius_nsigma  DOUBLE
               controls.parquet         radius_verdict VARCHAR
               controls.parquet          radius_reason VARCHAR
                 events.parquet                 tic_id INTEGER
                 events.parquet                   rank INTEGER
                 events.parquet                   time  DOUBLE
                 events.parquet                  depth  DOUBLE
                 events.parquet                   n_in INTEGER
                 events.parquet                    snr  DOUBLE
               manifest.parquet                 tic_id INTEGER
               manifest.parquet                 status VARCHAR
               manifest.parquet                  bytes INTEGER
               manifest.parquet             rows_total INTEGER
               manifest.parquet              rows_kept INTEGER
               manifest.parquet                seconds  DOUBLE
               manifest.parquet       download_seconds  DOUBLE
               manifest.parquet         reduce_seconds  DOUBLE
               manifest.parquet                tessmag  DOUBLE
               manifest.parquet                 radius  DOUBLE
               manifest.parquet                   teff  DOUBLE
               manifest.parquet                 camera INTEGER
               manifest.parquet                    ccd INTEGER
               manifest.parquet                message VARCHAR
           quality_bits.parquet                 tic_id INTEGER
           quality_bits.parquet               orbit_id INTEGER
           quality_bits.parquet           orbit_source VARCHAR
           quality_bits.parquet                   kind VARCHAR
           quality_bits.parquet                    bit INTEGER
           quality_bits.parquet            n_rows_with INTEGER
           quality_bits.parquet            n_rows_only INTEGER
           quality_bits.parquet            bit_meaning VARCHAR
           quality_bits.parquet         meaning_source VARCHAR
                signals.parquet                 tic_id INTEGER
                signals.parquet                   rank INTEGER
                signals.parquet                 period  DOUBLE
                signals.parquet                     t0  DOUBLE
                signals.parquet               duration  DOUBLE
                signals.parquet                  depth  DOUBLE
                signals.parquet              depth_err  DOUBLE
                signals.parquet                    snr  DOUBLE
                signals.parquet                  power  DOUBLE
                signals.parquet              depth_odd  DOUBLE
                signals.parquet             depth_even  DOUBLE
                signals.parquet         odd_even_sigma  DOUBLE
                  stars.parquet                 tic_id INTEGER
                  stars.parquet                 status VARCHAR
                  stars.parquet                tessmag  DOUBLE
                  stars.parquet                 radius  DOUBLE
                  stars.parquet                   teff  DOUBLE
                  stars.parquet                 camera INTEGER
                  stars.parquet                    ccd INTEGER
                  stars.parquet                     ra  DOUBLE
                  stars.parquet                    dec  DOUBLE
                  stars.parquet          search_status VARCHAR
                  stars.parquet               n_binned INTEGER
                  stars.parquet              noise_ppm  DOUBLE
                  stars.parquet       flipped_best_snr  DOUBLE
                  stars.parquet               best_snr  DOUBLE
                  stars.parquet              n_signals INTEGER
                  stars.parquet             cad_offset  BIGINT
                  stars.parquet              cad_bytes INTEGER
                  stars.parquet               cad_rows INTEGER
              threshold.parquet                 metric VARCHAR
              threshold.parquet                  value  DOUBLE

