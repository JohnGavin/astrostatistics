# a sampled star missing from the manifest fails

    Code
      check_integrity(x$ids, x$manifest, x$stars, x$signals, x$events)
    Condition
      Error in `check_integrity()`:
      ! Manifest lacks 1 sampled star.

# an orphan tic_id in signals or events fails

    Code
      check_integrity(x$ids, x$manifest, x$stars, x$signals, x$events)
    Condition
      Error in `check_integrity()`:
      ! events has 1 tic_id absent from stars.

---

    Code
      check_integrity(x$ids, x$manifest, x$stars, x$signals, x$events)
    Condition
      Error in `check_integrity()`:
      ! signals has 2 tic_ids absent from stars.

