# URL builder is vectorised and rejects bad ids

    Code
      tic_to_url(NA_real_, CONFIG$sector, CONFIG$mast_base)
    Condition
      Error in `tic_to_url()`:
      x `tic_id` must be positive numbers, no NA.

---

    Code
      tic_to_url(-5, CONFIG$sector, CONFIG$mast_base)
    Condition
      Error in `tic_to_url()`:
      x `tic_id` must be positive numbers, no NA.

