# Cross-star analysis of QUALITY flag bits (plans/0007, "Stage 1b fixes").
# Input: quality_cadences, one row per file row: tic_id, cadenceno, orbit,
# time, quality, finite. A flag set by the instrument or the pipeline on a
# whole cadence (a pointing event, say) would be set on almost every star
# that has that cadence; a flag tied to one star's pixels would not.
# Nothing here says what a bit MEANS.

# TRUE where `bit` (value 2^bit) is set on a valid QUALITY value.
bit_flag <- function(quality, bit) {
  quality_valid(quality) & quality_bit_set(quality, bit)
}

# Per cadence: how many stars have a row, and on how many `flag` is TRUE.
# share = n_flagged / n_present. `flag` is a logical vector, one per row.
cadence_share <- function(cadenceno, flag) {
  if (length(cadenceno) != length(flag)) {
    cli::cli_abort("cadenceno and flag must have the same length.")
  }
  s <- rowsum(cbind(n_present = 1, n_flagged = as.numeric(flag)), cadenceno,
              reorder = TRUE)
  tibble::tibble(
    cadenceno = as.integer(rownames(s)),
    n_present = as.integer(s[, "n_present"]),
    n_flagged = as.integer(s[, "n_flagged"]),
    share = unname(s[, "n_flagged"] / s[, "n_present"])
  )
}

# How shared is the flag? For each threshold t: the number of cadences where
# the flag is set on at least one star, how many of those have share >= t, and
# the fraction of all flagged ROWS that sit on cadences with share >= t.
share_summary <- function(sh, thresholds = c(0.5, 0.9, 0.99)) {
  any_flag <- sh[sh$n_flagged > 0, , drop = FALSE]
  total_rows <- sum(any_flag$n_flagged)
  out <- lapply(thresholds, function(t) {
    hit <- any_flag$share >= t
    tibble::tibble(
      threshold = t,
      n_cadences_flagged_any = nrow(any_flag),
      n_cadences_at_or_above = sum(hit),
      frac_rows_on_such_cadences = if (total_rows > 0) {
        sum(any_flag$n_flagged[hit]) / total_rows
      } else {
        NA_real_
      }
    )
  })
  dplyr::bind_rows(out)
}

# Same, but sharing is measured WITHIN each group (a camera, or a camera and
# CCD): share = flagged stars / stars present, in that group. A flag set on
# every star of one camera only is 100% shared within the camera and far
# below that across all stars. Groups are pooled, so n_cadences counts
# (group, cadence) pairs.
grouped_share_summary <- function(group, cadenceno, flag,
                                  thresholds = c(0.5, 0.9, 0.99)) {
  parts <- lapply(split(seq_along(flag), group), function(i) {
    cadence_share(cadenceno[i], flag[i])
  })
  share_summary(dplyr::bind_rows(parts, .id = "group"), thresholds)
}

# Runs of consecutive cadence numbers with `flag` TRUE, within each group.
# Returns one row per run: group, start and end cadenceno, length (cadences).
flag_runs <- function(group, cadenceno, flag) {
  ord <- order(group, cadenceno)
  g <- group[ord]
  cad <- cadenceno[ord]
  f <- flag[ord]
  n <- length(g)
  if (n == 0) {
    return(tibble::tibble(group = g, start = cad, end = cad, length = integer()))
  }
  new_run <- c(TRUE, g[-1] != g[-n] | cad[-1] - cad[-n] != 1L | f[-1] != f[-n])
  id <- cumsum(new_run)
  keep <- f
  tibble::tibble(group = g[keep], start = cad[keep], end = cad[keep],
                 id = id[keep]) |>
    dplyr::summarise(group = dplyr::first(group), start = min(start),
                     end = max(end), length = dplyr::n(), .by = id) |>
    dplyr::select(-id)
}

# Median spacing of finite times in days (the cadence length).
cadence_days <- function(time) {
  t <- sort(time[is.finite(time)])
  stats::median(diff(t))
}
