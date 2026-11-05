# claims_vs_source agrees, disagrees, and says what it did not check

    Code
      print(as.data.frame(ok[, c("check", "claimed", "source", "verdict")]))
    Output
                                    check                  claimed
      1             record names the star                  4206066
      2                            period                     3.18
      3 predicted dates inside the window 2026-10-31 to 2026-11-26
      4              radius (Earth radii)                      1.4
      5                   number of tests                       74
      6                       other years                2018;2020
                                      source     verdict
      1 A test of two signals in TIC 4206066      AGREES
      2                               3.1827      AGREES
      3             2026-11-01 to 2026-11-26      AGREES
      4                                 <NA> NOT CHECKED
      5                                 <NA>     DROPPED
      6                                 <NA> NOT CHECKED

