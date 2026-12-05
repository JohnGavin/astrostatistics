# every CONFIG key belongs to a stage or is declared unused by targets

    Code
      names(CONFIG)
    Output
        [1] "stage"                              "sector"                            
        [3] "target_list_url"                    "n_stars"                           
        [5] "seed"                               "prev_stage_n"                      
        [7] "n_workers"                          "mast_base"                         
        [9] "download_tries"                     "download_timeout_s"                
       [11] "min_binned_points"                  "bin_minutes"                       
       [13] "seg_gap_days"                       "seg_min_points"                    
       [15] "seg_edge_trim_days"                 "bls_durations"                     
       [17] "bls_min_period"                     "bls_max_period"                    
       [19] "bls_frequency_factor"               "bls_period_grid"                   
       [21] "bls_grid_oversample"                "bls_grid_density"                  
       [23] "bls_objective"                      "bls_top_n"                         
       [25] "peak_mask_frac"                     "orbit_gap_days"                    
       [27] "quality_flag_bits"                  "quality_flag_share_probs"          
       [29] "quality_flag_share_thresholds"      "quality_flag_group_thresholds"     
       [31] "quality_flag_run_prob"              "quality_flag_consensus_share"      
       [33] "quality_flag_star_frac"             "quality_flag_stage"                
       [35] "inj_period"                         "inj_duration"                      
       [37] "inj_depth_sigma"                    "inj_tolerance"                     
       [39] "inj_alias_factors"                  "inj_seed"                          
       [41] "inj_n_stars"                        "inj_depths"                        
       [43] "inj_period_range"                   "threshold_probs"                   
       [45] "min_events"                         "min_events_proposed"               
       [47] "min_events_single"                  "min_events_stays"                  
       [49] "variable_flag"                      "variable_flag_tol"                 
       [51] "variable_flag_leave"                "variable_flag_stay"                
       [53] "variable_flag_n_shuffles"           "variable_flag_shuffle_seed"        
       [55] "variable_flag_shuffle_prob"         "variable_flag_top_n"               
       [57] "inspect_six_list"                   "inspect_six_n"                     
       [59] "inspect_edge_window_d"              "inspect_gap_window_d"              
       [61] "inspect_gap_min_d"                  "inspect_binom_alpha"               
       [63] "inspect_min_near"                   "inspect_period_tol"                
       [65] "inspect_share_min"                  "inspect_share_min_events"          
       [67] "inspect_same_camera_min"            "inspect_null_excess_min"           
       [69] "inspect_flipped_snr_frac"           "inspect_odd_even_sigma"            
       [71] "inspect_secondary_sigma"            "inspect_secondary_frac"            
       [73] "inspect_secondary_min_bins"         "inspect_shape_min_duration_d"      
       [75] "inspect_v_ratio"                    "inspect_u_ratio"                   
       [77] "inspect_rjup_max"                   "inspect_chisq_alpha"               
       [79] "inspect_top_share_max"              "inspect_duration_factor"           
       [81] "inspect_min_events_planet"          "eb_repro_min_events"               
       [83] "inspect_six_flags"                  "timing_window_d"                   
       [85] "timing_step_d"                      "timing_min_window_cover"           
       [87] "timing_min_box_cover"               "timing_min_dchi2"                  
       [89] "timing_n_inject"                    "timing_min_inject_accept"          
       [91] "timing_inject_seed"                 "timing_sigma_min_d"                
       [93] "timing_sigma_max_d"                 "timing_min_sector_times"           
       [95] "timing_min_holdout_times"           "timing_alias_dchi2"                
       [97] "timing_match_k"                     "timing_pass_frac"                  
       [99] "timing_min_matched"                 "timing_chance_alpha"               
      [101] "timing_neg_shift_phase"             "timing_pred_min_timed_s98"         
      [103] "timing_pred_min_timed_s32"          "timing_pred_min_timed_s6"          
      [105] "timing_pred_min_holdout_pass"       "timing_pred_max_holdout_fail"      
      [107] "timing_pred_max_negative_pass"      "timing_pred_n_alias"               
      [109] "epoch_min_windows"                  "epoch_min_dchi2"                   
      [111] "epoch_settle_dchi2"                 "epoch_stack_times"                 
      [113] "epoch_inject_seed"                  "epoch_pred_max_negative_stack"     
      [115] "epoch_pred_max_negative_pass"       "epoch_pred_max_holdout_fail"       
      [117] "epoch_pred_min_holdout_pass"        "forecast_signal"                   
      [119] "forecast_s110_sector"               "forecast_s110_start_utc"           
      [121] "forecast_s110_end_utc"              "forecast_backtest_fit_sectors"     
      [123] "forecast_backtest_held_sector"      "forecast_scale_floor"              
      [125] "forecast_weight_cut"                "forecast_inner"                    
      [127] "forecast_outer"                     "forecast_cdf_at_obs_lo"            
      [129] "forecast_cdf_at_obs_hi"             "forecast_wide_period_share"        
      [131] "forecast_naive_label"               "forecast_shift_period_fraction"    
      [133] "forecast_shift_sd_multiple"         "forecast_quantile_tol_d"           
      [135] "forecast_prereg_match_tol_d"        "forecast_b_none_label"             
      [137] "forecast_drift_tol_d"               "forecast_frozen_stem"              
      [139] "forecast_freeze_deadline"           "forecast_amended_stem"             
      [141] "forecast_record_status"             "forecast_superseded_status"        
      [143] "forecast_superseded_example"        "forecast_btjd_offset"              
      [145] "forecast_unix_epoch_jd"             "forecast_tdb_minus_utc_s"          
      [147] "forecast_db_file"                   "history_stem"                      
      [149] "history_sources_stem"               "exofop_help_url"                   
      [151] "exofop_functions_link_text"         "exofop_target_url"                 
      [153] "exofop_target_ext"                  "exofop_toi_table_url"              
      [155] "exofop_user_agent"                  "exofop_min_gap_s"                  
      [157] "exofop_max_bytes"                   "exofop_timeout_s"                  
      [159] "exofop_cache_dir"                   "exofop_log_stage"                  
      [161] "exofop_bjd_min"                     "exofop_frozen_stem"                
      [163] "exofop_columns"                     "signal_b_signal"                   
      [165] "signal_b_example"                   "signal_b_period_d"                 
      [167] "signal_b_period_min_d"              "signal_b_period_max_d"             
      [169] "signal_b_mask_half_width_durations" "signal_b_match_tol_d"              
      [171] "signal_b_min_sectors"               "signal_b_frozen_stem"              
      [173] "signal_b_prereg_note_none"          "signal_b_prereg_note"              
      [175] "b_posthoc_stem"                     "b_posthoc_example"                 
      [177] "b_posthoc_label"                    "b_posthoc_note"                    
      [179] "b_posthoc_exofop_stem"              "b_posthoc_prereg_stem"             
      [181] "b_posthoc_match_period_share"       "confirm_far"                       
      [183] "confirm_min_sectors"                "confirm_n_sectors"                 
      [185] "confirm_window_d"                   "confirm_grid_oversample"           
      [187] "confirm_conf"                       "confirm_range_d"                   
      [189] "confirm_period_seed"                "confirm_split_seed"                
      [191] "confirm_inject_seed"                "confirm_n_classes"                 
      [193] "confirm_min_off_windows"            "confirm_mad_floor"                 
      [195] "confirm_mask_pad_durations"         "confirm_max_wall_hours"            
      [197] "confirm_prereg_stem"                "confirm_n_period_bins"             
      [199] "confirm_spread_rule"                "confirm_fresh_sectors"             
      [201] "confirm_fresh_n"                    "confirm_fresh_seed"                
      [203] "confirm_target_list_pattern"        "confirm_fetch_max_hours"           
      [205] "confirm_fetch_max_fail_share"       "confirm_ref_exptime_s"             
      [207] "b110_sector"                        "b110_n"                            
      [209] "b110_seed"                          "b110_mask_seed"                    
      [211] "b110_min_sectors"                   "b110_n_sectors"                    
      [213] "b110_min_transits"                  "b110_transit_min_share"            
      [215] "b110_mask_ratio"                    "b110_step3"                        
      [217] "b110_prereg_stem"                   "b110_exofop_id_b"                  
      [219] "b110_exofop_id_a"                   "b110_fetch_max_hours"              
      [221] "b110_fetch_max_fail_share"          "s110_score"                        
      [223] "s110_b_posthoc_score"               "s110_b110_result_file"             
      [225] "s110_stem"                          "s110_bph_stem"                     
      [227] "s110_prereg_timing_k"               "s110_prereg_min_sensitivity"       
      [229] "s110_prereg_min_cadences"           "s110_prereg_min_pool_windows"      
      [231] "s110_watch_stem"                    "s110_alias_step_tol"               
      [233] "control_claims_file"                "control_alias_factors"             
      [235] "control_cutoff_metric"              "control_radius_nsigma"             
      [237] "tic_api_url"                        "prereg_record_url"                 
      [239] "prereg_file_key"                    "prereg_member"                     
      [241] "prereg_zip_cache_dir"               "prereg_zip_log_stage"              
      [243] "prereg_zip_max_bytes"               "prereg_zip_timeout_s"              
      [245] "prereg_zip_expected_bytes"          "prereg_zip_earlier_md5"            
      [247] "prereg_signals"                     "prereg_sigma_field"                
      [249] "prereg_minutes_per_day"             "prereg_cov_signal"                 
      [251] "prereg_cov_field"                   "prereg_sigma_check_tol_min"        
      [253] "prereg_radius_record_url"           "prereg_radius_zip_key"             
      [255] "prereg_radius_member"               "prereg_radius_json_key"            
      [257] "prereg_radius_max_zip_bytes"        "other_years_provenance"            
      [259] "followup_tic_id"                    "followup_rank"                     
      [261] "gaia_tap_url"                       "gaia_adql_dr3_id"                  
      [263] "gaia_param_columns"                 "gaia_adql_params"                  
      [265] "gaia_adql_vari"                     "gaia_vari_tables"                  
      [267] "exofop_toi_url"                     "exofop_ctoi_url"                   
      [269] "followup_tries"                     "followup_retry_wait_s"             
      [271] "faq_orbit_times_url"                "faq_orbit_times_path"              
      [273] "faq_orbit_checked_path"             "faq_orbit_max_age_d"               
      [275] "faq_orbit_timeout_s"                "faq_orbit_max_bytes"               
      [277] "faq_user_agent"                     "faq_quantile_type"                 
      [279] "faq_quartile_probs"                 "faq_spread_probs"                  
      [281] "faq_scales"                         "faq_btjd_tolerance_d"              
      [283] "faq_mjd_jd_offset"                  "quiz_seed"                         
      [285] "quiz_n_options"                     "quiz_scale_factors"                
      [287] "quiz_int_offsets"                   "quiz_date_offsets_d"               
      [289] "quiz_min_distractor_gap"            "quiz_pair_ratio_min"               
      [291] "quiz_pair_ratio_max"                "quiz_max_uses_per_item"            
      [293] "quiz_questions_per_round"           "data_dir"                          
      [295] "run_log_csv"                        "control_log_stage"                 
      [297] "plans_dir"                          "plan_files"                        
      [299] "hf_repo"                            "hf_stage_dir"                      
      [301] "hf_row_group"                       "hf_star_columns"                   
      [303] "read_one_star_target_s"             "read_speed_reps"                   
      [305] "metrics_db"                         "metrics_csv"                       
      [307] "metrics_seconds"                    "disk_min_free_gib"                 
      [309] "disk_hard_floor_gib"                "disk_poll_seconds"                 
      [311] "disk_per_star_parents"             

# stage_cfg returns only the stage's settings and rejects a typo

    Code
      stage_cfg(CONFIG, c("sector", "no_such_setting"))
    Condition
      Error in `stage_cfg()`:
      ! Config lacks setting: no_such_setting.

# search settings never reach the fetch stage; n_stars does not either

    Code
      print(CONFIG_STAGES)
    Output
      $list_file
      [1] "target_list_url" "data_dir"       
      
      $sample
      [1] "n_stars"      "seed"         "prev_stage_n"
      
      $fetch
      [1] "sector"             "mast_base"          "download_tries"    
      [4] "download_timeout_s" "orbit_gap_days"    
      
      $search
       [1] "bin_minutes"          "seg_gap_days"         "seg_min_points"      
       [4] "seg_edge_trim_days"   "min_binned_points"    "bls_durations"       
       [7] "bls_min_period"       "bls_max_period"       "bls_frequency_factor"
      [10] "bls_period_grid"      "bls_grid_oversample"  "bls_grid_density"    
      [13] "bls_objective"        "bls_top_n"            "peak_mask_frac"      
      
      $inject_design
      [1] "inj_seed"         "inj_n_stars"      "inj_depths"       "inj_period_range"
      
      $calibrate
       [1] "bin_minutes"          "seg_gap_days"         "seg_min_points"      
       [4] "seg_edge_trim_days"   "min_binned_points"    "bls_durations"       
       [7] "bls_min_period"       "bls_max_period"       "bls_frequency_factor"
      [10] "bls_period_grid"      "bls_grid_oversample"  "bls_grid_density"    
      [13] "bls_objective"        "bls_top_n"            "peak_mask_frac"      
      [16] "inj_period"           "inj_duration"         "inj_depth_sigma"     
      [19] "inj_tolerance"        "inj_alias_factors"    "inj_seed"            
      [22] "inj_n_stars"          "inj_depths"           "inj_period_range"    
      
      $threshold
      [1] "threshold_probs"
      
      $vet
      [1] "min_events"        "variable_flag"     "variable_flag_tol"
      
      $inspect
       [1] "inspect_edge_window_d"        "inspect_gap_window_d"        
       [3] "inspect_gap_min_d"            "inspect_binom_alpha"         
       [5] "inspect_min_near"             "inspect_period_tol"          
       [7] "inspect_share_min"            "inspect_share_min_events"    
       [9] "inspect_same_camera_min"      "inspect_null_excess_min"     
      [11] "inspect_flipped_snr_frac"     "inspect_odd_even_sigma"      
      [13] "inspect_secondary_sigma"      "inspect_secondary_frac"      
      [15] "inspect_secondary_min_bins"   "inspect_shape_min_duration_d"
      [17] "inspect_v_ratio"              "inspect_u_ratio"             
      [19] "inspect_rjup_max"             "inspect_chisq_alpha"         
      [21] "inspect_top_share_max"        "inspect_duration_factor"     
      [23] "inspect_min_events_planet"   
      
      $timing
       [1] "timing_window_d"          "timing_step_d"           
       [3] "timing_min_window_cover"  "timing_min_box_cover"    
       [5] "timing_min_dchi2"         "timing_n_inject"         
       [7] "timing_min_inject_accept" "timing_inject_seed"      
       [9] "timing_sigma_min_d"       "timing_sigma_max_d"      
      [11] "timing_min_sector_times"  "timing_min_holdout_times"
      [13] "timing_alias_dchi2"       "timing_match_k"          
      [15] "timing_pass_frac"         "timing_min_matched"      
      [17] "timing_chance_alpha"      "timing_neg_shift_phase"  
      [19] "inj_tolerance"           
      
      $timing_prediction
      [1] "timing_pred_min_timed_s98"     "timing_pred_min_timed_s32"    
      [3] "timing_pred_min_timed_s6"      "timing_pred_min_holdout_pass" 
      [5] "timing_pred_max_holdout_fail"  "timing_pred_max_negative_pass"
      [7] "timing_pred_n_alias"          
      
      $timing_epoch
      [1] "epoch_min_windows"  "epoch_min_dchi2"    "epoch_settle_dchi2"
      [4] "epoch_stack_times"  "epoch_inject_seed" 
      
      $timing_epoch_prediction
      [1] "epoch_pred_max_negative_stack" "epoch_pred_max_negative_pass" 
      [3] "epoch_pred_max_holdout_fail"   "epoch_pred_min_holdout_pass"  
      
      $forecast
       [1] "forecast_signal"                "forecast_s110_sector"          
       [3] "forecast_s110_start_utc"        "forecast_s110_end_utc"         
       [5] "forecast_backtest_fit_sectors"  "forecast_backtest_held_sector" 
       [7] "forecast_scale_floor"           "forecast_weight_cut"           
       [9] "forecast_inner"                 "forecast_outer"                
      [11] "forecast_cdf_at_obs_lo"         "forecast_cdf_at_obs_hi"        
      [13] "forecast_wide_period_share"     "forecast_naive_label"          
      [15] "forecast_shift_period_fraction" "forecast_shift_sd_multiple"    
      [17] "forecast_quantile_tol_d"        "forecast_drift_tol_d"          
      [19] "forecast_prereg_match_tol_d"    "forecast_b_none_label"         
      [21] "forecast_frozen_stem"           "forecast_freeze_deadline"      
      [23] "forecast_amended_stem"          "forecast_record_status"        
      [25] "forecast_superseded_status"     "forecast_superseded_example"   
      [27] "forecast_btjd_offset"           "forecast_unix_epoch_jd"        
      [29] "forecast_tdb_minus_utc_s"       "forecast_db_file"              
      
      $forecast_history
      [1] "history_stem"         "history_sources_stem"
      
      $exofop
       [1] "exofop_help_url"            "exofop_functions_link_text"
       [3] "exofop_target_url"          "exofop_target_ext"         
       [5] "exofop_toi_table_url"       "exofop_user_agent"         
       [7] "exofop_min_gap_s"           "exofop_max_bytes"          
       [9] "exofop_timeout_s"           "exofop_cache_dir"          
      [11] "exofop_log_stage"           "exofop_bjd_min"            
      [13] "exofop_frozen_stem"         "exofop_columns"            
      [15] "data_dir"                   "run_log_csv"               
      
      $signal_b
       [1] "signal_b_signal"                    "signal_b_example"                  
       [3] "signal_b_period_d"                  "signal_b_period_min_d"             
       [5] "signal_b_period_max_d"              "signal_b_mask_half_width_durations"
       [7] "signal_b_match_tol_d"               "signal_b_min_sectors"              
       [9] "signal_b_frozen_stem"               "signal_b_prereg_note_none"         
      [11] "signal_b_prereg_note"              
      
      $b_posthoc
      [1] "b_posthoc_stem"               "b_posthoc_example"           
      [3] "b_posthoc_label"              "b_posthoc_note"              
      [5] "b_posthoc_exofop_stem"        "b_posthoc_prereg_stem"       
      [7] "b_posthoc_match_period_share"
      
      $confirm
       [1] "confirm_far"                "confirm_min_sectors"       
       [3] "confirm_n_sectors"          "confirm_window_d"          
       [5] "confirm_grid_oversample"    "confirm_conf"              
       [7] "confirm_range_d"            "confirm_period_seed"       
       [9] "confirm_split_seed"         "confirm_inject_seed"       
      [11] "confirm_n_classes"          "confirm_min_off_windows"   
      [13] "confirm_mad_floor"          "confirm_mask_pad_durations"
      [15] "confirm_max_wall_hours"     "confirm_prereg_stem"       
      [17] "confirm_n_period_bins"      "control_claims_file"       
      [19] "sector"                    
      
      $confirm_fresh
      [1] "confirm_spread_rule"          "confirm_fresh_sectors"       
      [3] "confirm_fresh_n"              "confirm_fresh_seed"          
      [5] "confirm_target_list_pattern"  "confirm_fetch_max_hours"     
      [7] "confirm_fetch_max_fail_share" "confirm_ref_exptime_s"       
      
      $b110
       [1] "b110_sector"               "b110_n"                   
       [3] "b110_seed"                 "b110_mask_seed"           
       [5] "b110_min_sectors"          "b110_n_sectors"           
       [7] "b110_min_transits"         "b110_transit_min_share"   
       [9] "b110_mask_ratio"           "b110_step3"               
      [11] "b110_prereg_stem"          "b110_exofop_id_b"         
      [13] "b110_exofop_id_a"          "b110_fetch_max_hours"     
      [15] "b110_fetch_max_fail_share"
      
      $s110
       [1] "s110_score"                   "s110_b_posthoc_score"        
       [3] "s110_b110_result_file"        "s110_stem"                   
       [5] "s110_bph_stem"                "s110_prereg_timing_k"        
       [7] "s110_prereg_min_sensitivity"  "s110_prereg_min_cadences"    
       [9] "s110_prereg_min_pool_windows" "s110_watch_stem"             
      [11] "s110_alias_step_tol"         
      
      $control
      [1] "control_claims_file"   "control_alias_factors" "control_cutoff_metric"
      [4] "control_radius_nsigma" "tic_api_url"           "inj_tolerance"        
      [7] "sector"                "download_tries"        "download_timeout_s"   
      
      $prereg
      [1] "prereg_record_url"  "prereg_file_key"    "prereg_member"     
      [4] "download_tries"     "download_timeout_s"
      
      $prereg_zip
       [1] "prereg_record_url"          "prereg_file_key"           
       [3] "prereg_member"              "prereg_zip_cache_dir"      
       [5] "prereg_zip_log_stage"       "prereg_zip_max_bytes"      
       [7] "prereg_zip_timeout_s"       "prereg_zip_expected_bytes" 
       [9] "prereg_zip_earlier_md5"     "prereg_signals"            
      [11] "prereg_sigma_field"         "prereg_minutes_per_day"    
      [13] "prereg_cov_signal"          "prereg_cov_field"          
      [15] "prereg_sigma_check_tol_min" "data_dir"                  
      [17] "run_log_csv"               
      
      $prereg_radius
      [1] "prereg_radius_record_url"    "prereg_radius_zip_key"      
      [3] "prereg_radius_member"        "prereg_radius_json_key"     
      [5] "prereg_radius_max_zip_bytes" "data_dir"                   
      [7] "download_tries"              "download_timeout_s"         
      
      $other_years
      [1] "tic_api_url"            "other_years_provenance" "download_tries"        
      [4] "download_timeout_s"    
      
      $followup
       [1] "followup_tic_id"       "followup_rank"         "tic_api_url"          
       [4] "gaia_tap_url"          "gaia_adql_dr3_id"      "gaia_param_columns"   
       [7] "gaia_adql_params"      "gaia_adql_vari"        "gaia_vari_tables"     
      [10] "exofop_toi_url"        "exofop_ctoi_url"       "followup_tries"       
      [13] "followup_retry_wait_s" "download_tries"        "download_timeout_s"   
      
      $faq
       [1] "faq_orbit_times_url"    "faq_orbit_times_path"   "faq_orbit_checked_path"
       [4] "faq_orbit_max_age_d"    "faq_orbit_timeout_s"    "faq_orbit_max_bytes"   
       [7] "faq_user_agent"         "faq_quantile_type"      "faq_quartile_probs"    
      [10] "faq_spread_probs"       "faq_scales"             "faq_btjd_tolerance_d"  
      [13] "faq_mjd_jd_offset"     
      
      $quiz
       [1] "quiz_seed"                "quiz_n_options"          
       [3] "quiz_scale_factors"       "quiz_int_offsets"        
       [5] "quiz_date_offsets_d"      "quiz_min_distractor_gap" 
       [7] "quiz_pair_ratio_min"      "quiz_pair_ratio_max"     
       [9] "quiz_max_uses_per_item"   "quiz_questions_per_round"
      
      $output
      [1] "data_dir"
      
      $plans
      [1] "plans_dir"
      
      $plan_files
      [1] "plan_files"
      
      $plan_run_log
      [1] "run_log_csv"       "control_log_stage"
      
      $quality_findings
      [1] "quality_flag_bits"             "quality_flag_share_probs"     
      [3] "quality_flag_share_thresholds" "quality_flag_group_thresholds"
      [5] "quality_flag_run_prob"         "quality_flag_consensus_share" 
      [7] "quality_flag_star_frac"        "quality_flag_stage"           
      
      $eb_reproduction
      [1] "eb_repro_min_events" "inspect_six_flags"  
      
      $min_events_report
      [1] "min_events_proposed" "min_events_single"   "min_events_stays"   
      
      $variable_flag_report
      [1] "followup_tic_id"            "variable_flag_leave"       
      [3] "variable_flag_stay"         "variable_flag_n_shuffles"  
      [5] "variable_flag_shuffle_seed" "variable_flag_shuffle_prob"
      [7] "variable_flag_top_n"        "inspect_six_list"          
      [9] "inspect_six_n"             
      

# each cfg_* target reads its own per-stage global, never CONFIG

    Code
      print(g[order(names(g))])
    Output
      $cfg_b110
      [1] "CFG_B110"
      
      $cfg_b_posthoc
      [1] "CFG_B_POSTHOC"
      
      $cfg_calibrate
      [1] "CFG_CALIBRATE"
      
      $cfg_confirm
      [1] "CFG_CONFIRM"
      
      $cfg_confirm_fresh
      [1] "CFG_CONFIRM_FRESH"
      
      $cfg_control
      [1] "CFG_CONTROL"
      
      $cfg_eb_reproduction
      [1] "CFG_EB_REPRODUCTION"
      
      $cfg_exofop
      [1] "CFG_EXOFOP"
      
      $cfg_faq
      [1] "CFG_FAQ"
      
      $cfg_fetch
      [1] "CFG_FETCH"
      
      $cfg_followup
      [1] "CFG_FOLLOWUP"
      
      $cfg_forecast
      [1] "CFG_FORECAST"
      
      $cfg_forecast_history
      [1] "CFG_FORECAST_HISTORY"
      
      $cfg_inject_design
      [1] "CFG_INJECT_DESIGN"
      
      $cfg_inspect
      [1] "CFG_INSPECT"
      
      $cfg_list_file
      [1] "CFG_LIST_FILE"
      
      $cfg_min_events_report
      [1] "CFG_MIN_EVENTS_REPORT"
      
      $cfg_other_years
      [1] "CFG_OTHER_YEARS"
      
      $cfg_output
      [1] "CFG_OUTPUT"
      
      $cfg_plan_files
      [1] "CFG_PLAN_FILES"
      
      $cfg_plan_run_log
      [1] "CFG_PLAN_RUN_LOG"
      
      $cfg_plans
      [1] "CFG_PLANS"
      
      $cfg_prereg
      [1] "CFG_PREREG"
      
      $cfg_prereg_radius
      [1] "CFG_PREREG_RADIUS"
      
      $cfg_prereg_zip
      [1] "CFG_PREREG_ZIP"
      
      $cfg_quality_findings
      [1] "CFG_QUALITY_FINDINGS"
      
      $cfg_quiz
      [1] "CFG_QUIZ"
      
      $cfg_s110
      [1] "CFG_S110"
      
      $cfg_sample
      [1] "CFG_SAMPLE"
      
      $cfg_search
      [1] "CFG_SEARCH"
      
      $cfg_signal_b
      [1] "CFG_SIGNAL_B"
      
      $cfg_threshold
      [1] "CFG_THRESHOLD"
      
      $cfg_timing
      [1] "CFG_TIMING"
      
      $cfg_timing_epoch
      [1] "CFG_TIMING_EPOCH"
      
      $cfg_timing_epoch_prediction
      [1] "CFG_TIMING_EPOCH_PREDICTION"
      
      $cfg_timing_prediction
      [1] "CFG_TIMING_PREDICTION"
      
      $cfg_variable_flag_report
      [1] "CFG_VARIABLE_FLAG_REPORT"
      
      $cfg_vet
      [1] "CFG_VET"
      

