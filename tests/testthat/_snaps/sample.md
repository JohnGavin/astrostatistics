# different seeds give different samples; oversampling errors

    Code
      sample_ids(tl, 10000, 1)
    Condition
      Error in `sample_ids()`:
      ! Cannot sample 10000 stars from 5000.

---

    Code
      names(sample_ids(tl, 10, 1))
    Output
      [1] "tic_id" "ra"     "dec"   

