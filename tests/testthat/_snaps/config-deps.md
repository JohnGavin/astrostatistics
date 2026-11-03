# every CONFIG key belongs to a stage or is declared unused by targets

    Code
      names(CONFIG)
    Output
       [1] "stage"                  "sector"                 "target_list_url"       
       [4] "n_stars"                "seed"                   "prev_stage_n"          
       [7] "n_workers"              "mast_base"              "download_tries"        
      [10] "download_timeout_s"     "min_binned_points"      "bin_minutes"           
      [13] "seg_gap_days"           "seg_min_points"         "seg_edge_trim_days"    
      [16] "bls_durations"          "bls_min_period"         "bls_max_period"        
      [19] "bls_frequency_factor"   "bls_objective"          "bls_top_n"             
      [22] "peak_mask_frac"         "orbit_gap_days"         "inj_period"            
      [25] "inj_duration"           "inj_depth_sigma"        "inj_tolerance"         
      [28] "inj_seed"               "inj_n_stars"            "inj_depths"            
      [31] "inj_period_range"       "threshold_probs"        "min_events"            
      [34] "variable_flag"          "variable_flag_tol"      "control_claims_file"   
      [37] "control_alias_factors"  "control_cutoff_metric"  "control_radius_nsigma" 
      [40] "tic_api_url"            "prereg_record_url"      "prereg_file_key"       
      [43] "prereg_member"          "followup_tic_id"        "followup_rank"         
      [46] "gaia_tap_url"           "gaia_adql_dr3_id"       "gaia_param_columns"    
      [49] "gaia_adql_params"       "gaia_adql_vari"         "gaia_vari_tables"      
      [52] "exofop_toi_url"         "exofop_ctoi_url"        "followup_tries"        
      [55] "followup_retry_wait_s"  "data_dir"               "run_log_csv"           
      [58] "hf_repo"                "hf_stage_dir"           "hf_row_group"          
      [61] "hf_star_columns"        "read_one_star_target_s" "read_speed_reps"       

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
      [10] "bls_objective"        "bls_top_n"            "peak_mask_frac"      
      
      $inject_design
      [1] "inj_seed"         "inj_n_stars"      "inj_depths"       "inj_period_range"
      
      $calibrate
       [1] "bin_minutes"          "seg_gap_days"         "seg_min_points"      
       [4] "seg_edge_trim_days"   "min_binned_points"    "bls_durations"       
       [7] "bls_min_period"       "bls_max_period"       "bls_frequency_factor"
      [10] "bls_objective"        "bls_top_n"            "peak_mask_frac"      
      [13] "inj_period"           "inj_duration"         "inj_depth_sigma"     
      [16] "inj_tolerance"        "inj_seed"             "inj_n_stars"         
      [19] "inj_depths"           "inj_period_range"    
      
      $threshold
      [1] "threshold_probs"
      
      $vet
      [1] "min_events"        "variable_flag"     "variable_flag_tol"
      
      $control
      [1] "control_claims_file"   "control_alias_factors" "control_cutoff_metric"
      [4] "control_radius_nsigma" "tic_api_url"           "inj_tolerance"        
      [7] "sector"                "download_tries"        "download_timeout_s"   
      
      $prereg
      [1] "prereg_record_url"  "prereg_file_key"    "prereg_member"     
      [4] "download_tries"     "download_timeout_s"
      
      $followup
       [1] "followup_tic_id"       "followup_rank"         "tic_api_url"          
       [4] "gaia_tap_url"          "gaia_adql_dr3_id"      "gaia_param_columns"   
       [7] "gaia_adql_params"      "gaia_adql_vari"        "gaia_vari_tables"     
      [10] "exofop_toi_url"        "exofop_ctoi_url"       "followup_tries"       
      [13] "followup_retry_wait_s" "download_tries"        "download_timeout_s"   
      
      $output
      [1] "data_dir"
      

# each cfg_* target reads its own per-stage global, never CONFIG

    Code
      print(g[order(names(g))])
    Output
      $cfg_calibrate
      [1] "CFG_CALIBRATE"
      
      $cfg_control
      [1] "CFG_CONTROL"
      
      $cfg_fetch
      [1] "CFG_FETCH"
      
      $cfg_followup
      [1] "CFG_FOLLOWUP"
      
      $cfg_inject_design
      [1] "CFG_INJECT_DESIGN"
      
      $cfg_list_file
      [1] "CFG_LIST_FILE"
      
      $cfg_output
      [1] "CFG_OUTPUT"
      
      $cfg_prereg
      [1] "CFG_PREREG"
      
      $cfg_sample
      [1] "CFG_SAMPLE"
      
      $cfg_search
      [1] "CFG_SEARCH"
      
      $cfg_threshold
      [1] "CFG_THRESHOLD"
      
      $cfg_vet
      [1] "CFG_VET"
      

