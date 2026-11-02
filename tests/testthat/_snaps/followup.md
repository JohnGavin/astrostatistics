# the result table, in long form, has a fixed content (snapshot)

    Code
      print(as.data.frame(followup_result_long(r)), right = FALSE)
    Output
         quantity              value                                            
      1  tic_id                111                                              
      2  rank                  1                                                
      3  period_d              2.5262                                           
      4  duration_d            0.081                                            
      5  depth                 0.025                                            
      6  depth_err             0.0005                                           
      7  snr                   46.8                                             
      8  n_events_data         11                                               
      9  tic_version           20190415                                         
      10 tic_status            ok                                               
      11 tic_rad               <NA>                                             
      12 tic_contratio         <NA>                                             
      13 tic_gaia_dr2_id       1234567890123456781                              
      14 gaia_dr3_id           1234567890123456789                              
      15 n_dr3_candidates      1                                                
      16 ids_status            ok                                               
      17 params_status         ok                                               
      18 ap_source_id          1234567890123456789                              
      19 g_mag                 9                                                
      20 parallax_mas          5                                                
      21 parallax_err_mas      0.05                                             
      22 ruwe                  1.1                                              
      23 ruwe_high             FALSE                                            
      24 non_single_star       0                                                
      25 teff_gspphot          5800                                             
      26 logg_gspphot          4.4                                              
      27 mass_flame            1                                                
      28 radius_flame          2.5                                              
      29 radius_gspphot        <NA>                                             
      30 eb_status             not_found                                        
      31 in_gaia_eb            FALSE                                            
      32 nss_eclipsing         FALSE                                            
      33 vari_tables           vari_eclipsing_binary=0; vari_classifier_result=0
      34 vari_classes          <NA>                                             
      35 toi_status            ok                                               
      36 in_toi                FALSE                                            
      37 toi_disposition       <NA>                                             
      38 ctoi_status           ok                                               
      39 in_ctoi               FALSE                                            
      40 ctoi_disposition      <NA>                                             
      41 rstar                 2.5                                              
      42 rstar_err             0.1                                              
      43 rstar_source          radius_flame                                     
      44 dilution_applied      FALSE                                            
      45 depth_used            0.025                                            
      46 radius_rsun           0.395285                                         
      47 radius_rjup           3.93514                                          
      48 radius_err_rjup       0.16225                                          
      49 radius_earth          43.1162                                          
      50 radius_err_earth      1.77773                                          
      51 photometry_degenerate FALSE                                            
      52 mass_msun             5.72549                                          
      53 mass_source           logg_gspphot                                     
      54 expected_duration_d   0.167939                                         
      55 duration_ratio        0.482319                                         
      56 duration_consistent   TRUE                                             
      57 crude_duration_d      0.202076                                         
      58 rstar_max_planet_rsun 1.2706                                           
      59 abs_mag_g             2.49485                                          
      60 abs_mag_g_err         0.0217147                                        
      61 lum_g_lsun            7.41413                                          
      62 teff_needed_k         8449.6                                           

---

    Code
      print(as.data.frame(followup_verdict_table(r)))
    Output
                                      verdict
      1 stellar companion (> 2 Jupiter radii)
                                                                                                                                                   reason
      1 companion radius 3.94 +/- 0.16 Jupiter radii (stellar radius 2.500 from radius_flame); lower end of the 2-error interval is above 2 Jupiter radii

