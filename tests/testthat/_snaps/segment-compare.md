# gap_class_table counts gaps per class and star

    Code
      print(as.data.frame(gt))
    Output
        gap_days n_gaps per_star
      1  [0,0.1]    141     70.5
      2  (0.1,1]      0      0.0
      3  (1,Inf]      2      1.0

# above_cutoff_table and the prediction check

    Code
      print(as.data.frame(p))
    Output
        tic_id                predicted observed_above observed_same_period held
      1      1 stays above, same period           TRUE                 TRUE TRUE
      2      2              drops below          FALSE                 TRUE TRUE

# md_table renders a pipe table and fill_tables swaps marked blocks

    Code
      writeLines(out)
    Output
      intro
      <!-- BEGIN table:t1 -->
      
      | a | b |
      |---|---|
      | x | 1.235 |
      |  |  |
      
      <!-- END table:t1 -->
      <!-- BEGIN table:s -->
      
      a sentence
      
      <!-- END table:s -->
      outro

