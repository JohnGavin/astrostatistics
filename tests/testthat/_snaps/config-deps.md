# every CONFIG key belongs to a stage or is declared unused by targets

    Code
      names(CONFIG)
    Output
        [1] "stage"                         "sector"                       
        [3] "target_list_url"               "n_stars"                      
        [5] "seed"                          "prev_stage_n"                 
        [7] "n_workers"                     "mast_base"                    
        [9] "download_tries"                "download_timeout_s"           
       [11] "min_binned_points"             "bin_minutes"                  
       [13] "seg_gap_days"                  "seg_min_points"               
       [15] "seg_edge_trim_days"            "bls_durations"                
       [17] "bls_min_period"                "bls_max_period"               
       [19] "bls_frequency_factor"          "bls_period_grid"              
       [21] "bls_grid_oversample"           "bls_grid_density"             
       [23] "bls_objective"                 "bls_top_n"                    
       [25] "peak_mask_frac"                "orbit_gap_days"               
       [27] "quality_flag_bits"             "quality_flag_share_probs"     
       [29] "quality_flag_share_thresholds" "quality_flag_group_thresholds"
       [31] "quality_flag_run_prob"         "quality_flag_consensus_share" 
       [33] "quality_flag_star_frac"        "inj_period"                   
       [35] "inj_duration"                  "inj_depth_sigma"              
       [37] "inj_tolerance"                 "inj_alias_factors"            
       [39] "inj_seed"                      "inj_n_stars"                  
       [41] "inj_depths"                    "inj_period_range"             
       [43] "threshold_probs"               "min_events"                   
       [45] "min_events_proposed"           "min_events_single"            
       [47] "min_events_stays"              "variable_flag"                
       [49] "variable_flag_tol"             "variable_flag_leave"          
       [51] "variable_flag_stay"            "variable_flag_n_shuffles"     
       [53] "variable_flag_shuffle_seed"    "variable_flag_shuffle_prob"   
       [55] "variable_flag_top_n"           "inspect_six_list"             
       [57] "inspect_six_n"                 "inspect_edge_window_d"        
       [59] "inspect_gap_window_d"          "inspect_gap_min_d"            
       [61] "inspect_binom_alpha"           "inspect_min_near"             
       [63] "inspect_period_tol"            "inspect_share_min"            
       [65] "inspect_share_min_events"      "inspect_same_camera_min"      
       [67] "inspect_null_excess_min"       "inspect_flipped_snr_frac"     
       [69] "inspect_odd_even_sigma"        "inspect_secondary_sigma"      
       [71] "inspect_secondary_frac"        "inspect_secondary_min_bins"   
       [73] "inspect_shape_min_duration_d"  "inspect_v_ratio"              
       [75] "inspect_u_ratio"               "inspect_rjup_max"             
       [77] "inspect_chisq_alpha"           "inspect_top_share_max"        
       [79] "inspect_duration_factor"       "inspect_min_events_planet"    
       [81] "eb_repro_min_events"           "inspect_six_flags"            
       [83] "timing_window_d"               "timing_step_d"                
       [85] "timing_min_window_cover"       "timing_min_box_cover"         
       [87] "timing_min_dchi2"              "timing_n_inject"              
       [89] "timing_min_inject_accept"      "timing_inject_seed"           
       [91] "timing_sigma_min_d"            "timing_sigma_max_d"           
       [93] "timing_min_sector_times"       "timing_min_holdout_times"     
       [95] "timing_alias_dchi2"            "timing_match_k"               
       [97] "timing_pass_frac"              "timing_min_matched"           
       [99] "timing_chance_alpha"           "timing_neg_shift_phase"       
      [101] "timing_pred_min_timed_s98"     "timing_pred_min_timed_s32"    
      [103] "timing_pred_min_timed_s6"      "timing_pred_min_holdout_pass" 
      [105] "timing_pred_max_holdout_fail"  "timing_pred_max_negative_pass"
      [107] "timing_pred_n_alias"           "control_claims_file"          
      [109] "control_alias_factors"         "control_cutoff_metric"        
      [111] "control_radius_nsigma"         "tic_api_url"                  
      [113] "prereg_record_url"             "prereg_file_key"              
      [115] "prereg_member"                 "prereg_radius_record_url"     
      [117] "prereg_radius_zip_key"         "prereg_radius_member"         
      [119] "prereg_radius_json_key"        "prereg_radius_max_zip_bytes"  
      [121] "other_years_provenance"        "followup_tic_id"              
      [123] "followup_rank"                 "gaia_tap_url"                 
      [125] "gaia_adql_dr3_id"              "gaia_param_columns"           
      [127] "gaia_adql_params"              "gaia_adql_vari"               
      [129] "gaia_vari_tables"              "exofop_toi_url"               
      [131] "exofop_ctoi_url"               "followup_tries"               
      [133] "followup_retry_wait_s"         "data_dir"                     
      [135] "run_log_csv"                   "plans_dir"                    
      [137] "plan_files"                    "hf_repo"                      
      [139] "hf_stage_dir"                  "hf_row_group"                 
      [141] "hf_star_columns"               "read_one_star_target_s"       
      [143] "read_speed_reps"               "metrics_db"                   
      [145] "metrics_csv"                   "metrics_seconds"              
      [147] "disk_min_free_gib"             "disk_hard_floor_gib"          
      [149] "disk_poll_seconds"             "disk_per_star_parents"        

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
      
      $control
      [1] "control_claims_file"   "control_alias_factors" "control_cutoff_metric"
      [4] "control_radius_nsigma" "tic_api_url"           "inj_tolerance"        
      [7] "sector"                "download_tries"        "download_timeout_s"   
      
      $prereg
      [1] "prereg_record_url"  "prereg_file_key"    "prereg_member"     
      [4] "download_tries"     "download_timeout_s"
      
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
      
      $output
      [1] "data_dir"
      
      $plans
      [1] "plans_dir"
      
      $plan_files
      [1] "plan_files"
      
      $plan_run_log
      [1] "run_log_csv" "stage"      
      
      $quality_findings
      [1] "quality_flag_bits"             "quality_flag_share_probs"     
      [3] "quality_flag_share_thresholds" "quality_flag_group_thresholds"
      [5] "quality_flag_run_prob"         "quality_flag_consensus_share" 
      [7] "quality_flag_star_frac"       
      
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
      $cfg_calibrate
      [1] "CFG_CALIBRATE"
      
      $cfg_control
      [1] "CFG_CONTROL"
      
      $cfg_eb_reproduction
      [1] "CFG_EB_REPRODUCTION"
      
      $cfg_fetch
      [1] "CFG_FETCH"
      
      $cfg_followup
      [1] "CFG_FOLLOWUP"
      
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
      
      $cfg_quality_findings
      [1] "CFG_QUALITY_FINDINGS"
      
      $cfg_sample
      [1] "CFG_SAMPLE"
      
      $cfg_search
      [1] "CFG_SEARCH"
      
      $cfg_threshold
      [1] "CFG_THRESHOLD"
      
      $cfg_timing
      [1] "CFG_TIMING"
      
      $cfg_timing_prediction
      [1] "CFG_TIMING_PREDICTION"
      
      $cfg_variable_flag_report
      [1] "CFG_VARIABLE_FLAG_REPORT"
      
      $cfg_vet
      [1] "CFG_VET"
      

