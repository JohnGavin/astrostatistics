# every CONFIG key belongs to a stage or is declared unused by targets

    Code
      names(CONFIG)
    Output
       [1] "stage"                "sector"               "target_list_url"     
       [4] "n_stars"              "seed"                 "prev_stage_n"        
       [7] "n_workers"            "mast_base"            "download_tries"      
      [10] "download_timeout_s"   "min_binned_points"    "bin_minutes"         
      [13] "seg_gap_days"         "seg_min_points"       "seg_edge_trim_days"  
      [16] "bls_durations"        "bls_min_period"       "bls_max_period"      
      [19] "bls_frequency_factor" "bls_objective"        "bls_top_n"           
      [22] "peak_mask_frac"       "orbit_gap_days"       "inj_period"          
      [25] "inj_duration"         "inj_depth_sigma"      "inj_tolerance"       
      [28] "inj_seed"             "inj_n_stars"          "inj_depths"          
      [31] "inj_period_range"     "threshold_probs"      "data_dir"            
      [34] "run_log_csv"          "hf_repo"              "hf_stage_dir"        
      [37] "hf_row_group"         "hf_star_columns"     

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
      
      $output
      [1] "data_dir"
      

