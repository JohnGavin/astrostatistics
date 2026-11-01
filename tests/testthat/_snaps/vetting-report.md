# the prediction table reads each prediction off the tables

    Code
      print(as.data.frame(p[, c("id", "observed", "held")]))
    Output
          id                                     observed  held
      1   P1                cutoff 50 vs 50; above 3 vs 3  TRUE
      2   P2                     above after the rule: no  TRUE
      3   P3                     above after the rule: no  TRUE
      4   P4                    above after the rule: yes  TRUE
      5   P5     1 such stars above before; 1 still above  TRUE
      6   P6              vetted cutoff 40 vs baseline 50  TRUE
      7   P7                             3 stars above 40 FALSE
      8   P8                                2 of 100 (2%)  TRUE
      9   P9       RECOVERED, rank 2, 10 events with data  TRUE
      10 P10 2 stars above 50 vs 3 above 40; same set: no FALSE

