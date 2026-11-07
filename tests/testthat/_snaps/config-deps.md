# every CONFIG key belongs to a stage or is declared unused by targets

    Code
      names(CONFIG)
    Output
        [1] "stage"                        "sector"                      
        [3] "target_list_url"              "n_stars"                     
        [5] "seed"                         "prev_stage_n"                
        [7] "n_workers"                    "mast_base"                   
        [9] "download_tries"               "download_timeout_s"          
       [11] "min_binned_points"            "bin_minutes"                 
       [13] "seg_gap_days"                 "seg_min_points"              
       [15] "seg_edge_trim_days"           "bls_durations"               
       [17] "bls_min_period"               "bls_max_period"              
       [19] "bls_frequency_factor"         "bls_period_grid"             
       [21] "bls_grid_oversample"          "bls_grid_density"            
       [23] "bls_objective"                "bls_top_n"                   
       [25] "peak_mask_frac"               "orbit_gap_days"              
       [27] "inj_period"                   "inj_duration"                
       [29] "inj_depth_sigma"              "inj_tolerance"               
       [31] "inj_alias_factors"            "inj_seed"                    
       [33] "inj_n_stars"                  "inj_depths"                  
       [35] "inj_period_range"             "threshold_probs"             
       [37] "min_events"                   "variable_flag"               
       [39] "variable_flag_tol"            "variable_flag_leave"         
       [41] "variable_flag_stay"           "variable_flag_n_shuffles"    
       [43] "variable_flag_shuffle_seed"   "variable_flag_shuffle_prob"  
       [45] "variable_flag_top_n"          "inspect_six_list"            
       [47] "inspect_six_n"                "inspect_edge_window_d"       
       [49] "inspect_gap_window_d"         "inspect_gap_min_d"           
       [51] "inspect_binom_alpha"          "inspect_min_near"            
       [53] "inspect_period_tol"           "inspect_share_min"           
       [55] "inspect_share_min_events"     "inspect_same_camera_min"     
       [57] "inspect_null_excess_min"      "inspect_flipped_snr_frac"    
       [59] "inspect_odd_even_sigma"       "inspect_secondary_sigma"     
       [61] "inspect_secondary_frac"       "inspect_secondary_min_bins"  
       [63] "inspect_shape_min_duration_d" "inspect_v_ratio"             
       [65] "inspect_u_ratio"              "inspect_rjup_max"            
       [67] "inspect_chisq_alpha"          "inspect_top_share_max"       
       [69] "inspect_duration_factor"      "inspect_min_events_planet"   
       [71] "eb_repro_min_events"          "inspect_six_flags"           
       [73] "control_claims_file"          "control_alias_factors"       
       [75] "control_cutoff_metric"        "control_radius_nsigma"       
       [77] "tic_api_url"                  "prereg_record_url"           
       [79] "prereg_file_key"              "prereg_member"               
       [81] "prereg_radius_record_url"     "prereg_radius_zip_key"       
       [83] "prereg_radius_member"         "prereg_radius_json_key"      
       [85] "prereg_radius_max_zip_bytes"  "other_years_provenance"      
       [87] "followup_tic_id"              "followup_rank"               
       [89] "gaia_tap_url"                 "gaia_adql_dr3_id"            
       [91] "gaia_param_columns"           "gaia_adql_params"            
       [93] "gaia_adql_vari"               "gaia_vari_tables"            
       [95] "exofop_toi_url"               "exofop_ctoi_url"             
       [97] "followup_tries"               "followup_retry_wait_s"       
       [99] "data_dir"                     "run_log_csv"                 
      [101] "plans_dir"                    "hf_repo"                     
      [103] "hf_stage_dir"                 "hf_row_group"                
      [105] "hf_star_columns"              "read_one_star_target_s"      
      [107] "read_speed_reps"              "metrics_db"                  
      [109] "metrics_csv"                  "metrics_seconds"             
      [111] "disk_min_free_gib"            "disk_hard_floor_gib"         
      [113] "disk_poll_seconds"            "disk_per_star_parents"       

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
      
      $eb_reproduction
      [1] "eb_repro_min_events" "inspect_six_flags"  
      
      $variable_flag_report
       [1] "variable_flag"              "variable_flag_tol"         
       [3] "followup_tic_id"            "variable_flag_leave"       
       [5] "variable_flag_stay"         "variable_flag_n_shuffles"  
       [7] "variable_flag_shuffle_seed" "variable_flag_shuffle_prob"
       [9] "variable_flag_top_n"        "inspect_six_list"          
      [11] "inspect_six_n"             
      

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
      
      $cfg_other_years
      [1] "CFG_OTHER_YEARS"
      
      $cfg_output
      [1] "CFG_OUTPUT"
      
      $cfg_plans
      [1] "CFG_PLANS"
      
      $cfg_prereg
      [1] "CFG_PREREG"
      
      $cfg_prereg_radius
      [1] "CFG_PREREG_RADIUS"
      
      $cfg_sample
      [1] "CFG_SAMPLE"
      
      $cfg_search
      [1] "CFG_SEARCH"
      
      $cfg_threshold
      [1] "CFG_THRESHOLD"
      
      $cfg_variable_flag_report
      [1] "CFG_VARIABLE_FLAG_REPORT"
      
      $cfg_vet
      [1] "CFG_VET"
      

