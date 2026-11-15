# a good catalogue has no problems, and each planted fault is named

    Code
      cat(problems, sep = "\n")
    Output
      chart_name is not unique: sector_a
      sector_a: viz_type 'bar' is not allowed (no bar or pie charts): dot, line, point, histogram, table
      sector_a: title is not phrased as a question (no trailing ?)
      sector_a: title holds a typed number
      sector_a: hierarchy_level 'sector' is not the page's unit of observation 'star'
      sector_a: variables not in the hosted tables: nonsense_column
      sector_a: tab_label 'A much too long tab label' is longer than 14 characters

# tab labels are unique per page and short

    Code
      print(cat[, c("page", "tab_label", "internal", "repeats")], row.names = FALSE)
    Output
              page    tab_label internal repeats
            sector        Stars       no    none
            sector Noise cutoff       no    none
              star  Light curve       no    none
              star         Fold       no  signal
              star      Signals       no    none
            signal       Folded       no    none
            signal  Odd vs even       no    none
            signal Versus noise       no    none
            signal       Events       no    none
       calibration     Recovery      yes    none
       calibration        Noise      yes    none
           control      Verdict       no    none
           control         Fold       no    none
           control     Transits       no    none
           control Versus noise       no    none
       predictions     Forecast       no    none
       predictions        Peaks       no    none
       predictions     Backtest       no    none
       predictions      History       no    none

