# one card passes, two stacked cards and a nested card fail

    Code
      print(out$kind)
    Output
      [1] "stacked"

# a number typed into prose fails; a number from data, code or the header does not

    Code
      print(hits)
    Output
        line                       text
      1    6 The sector has 1000 stars.
      2   12              Is it 3 or 4?

# the allow-list lets a number through only with a stated reason

    Code
      find_typed_numbers_qmd(qmd, no_reason)
    Condition
      Error in `check_allow()`:
      x Every allow-list entry needs a pattern and a reason.

# a small table read through registerFileURL is named; the lazy cadences read and comments are not

    Code
      cat(gsub("\\s+", " ", hits), "\n")
    Output
      registerFileURL(`${t}.parquet`, `${HF_BASE}${t}.parquet`, proto, false); 

# css tokens: the shipped sheet is clean, and planted faults are named

    Code
      cat(css_token_problems(broken), sep = "\n")
    Output
      token --accent has no dark value in the prefers-color-scheme block
      token --accent has no dark value in the data-theme=dark block
      literal colour outside the tokens: #123456

