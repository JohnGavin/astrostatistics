# a clean periodic box dip on a solar-radius star comes out planet-like

    Code
      print(data.frame(check = names(row), value = vapply(row, function(x) {
        if (is.numeric(x)) format(signif(x, 3)) else format(x)
      }, character(1)), row.names = NULL))
    Output
                           check       value
      1                   tic_id          99
      2                     rank           1
      3                 period_d        3.18
      4                 epoch_t0        3990
      5               duration_d        0.08
      6                      snr          20
      7                   camera           1
      8                      ccd           2
      9                  tessmag          10
      10             radius_rsun           1
      11                    teff        5800
      12               depth_ppm        2000
      13                n_events          18
      14           n_events_data          18
      15             near_edge_n           1
      16         near_edge_share      0.0556
      17      near_edge_expected      0.0348
      18             near_edge_p       0.471
      19                 S1_edge       FALSE
      20              near_gap_n           0
      21          near_gap_share           0
      22       near_gap_expected           0
      23              near_gap_p          NA
      24                  S2_gap          NA
      25      shared_same_camera           0
      26         shared_same_ccd           0
      27       shared_any_camera           0
      28 shared_null_same_camera           0
      29          S3_other_stars       FALSE
      30       flipped_rank1_snr          NA
      31  flipped_rank1_period_d          NA
      32       flipped_match_snr          NA
      33              S4_flipped       FALSE
      34          odd_even_sigma          NA
      35   odd_even_sigma_events      -0.235
      36             E1_odd_even       FALSE
      37     secondary_depth_ppm       -48.8
      38         secondary_sigma      -0.702
      39  secondary_over_primary     -0.0229
      40            E2_secondary       FALSE
      41             shape_ratio        1.02
      42              E3_v_shape       FALSE
      43     implied_radius_rjup       0.435
      44            E4_too_large       FALSE
      45          events_chisq_p        0.65
      46     top_event_snr_share      0.0967
      47              P1_repeats        TRUE
      48         P2_depths_agree        TRUE
      49                P3_not_v        TRUE
      50     expected_duration_d       0.111
      51  duration_over_expected       0.718
      52             P4_duration        TRUE
      53                 P5_size        TRUE
      54       primary_depth_ppm        2130
      55          primary_n_bins         206
      56        secondary_n_bins         207
      57            rule_verdict planet-like

