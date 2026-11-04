# Trial periods for the box least squares (BLS) search (plans/0018-period-grid.md).
#
# "autoperiod" is astropy's grid: equal steps in frequency of
# frequency_factor * min(duration) / baseline^2 (the pipeline's grid so far).
# "ofir" is a grid sized by the transit itself, written here from the argument
# of Ofir (2014, A&A 561, A138) and not copied from any implementation:
#
#   Over a baseline T, the last of the T / P transits of a trial period moves by
#   (T / P) dP = T P df when the frequency changes by df. The box must still
#   cover the transit, so that shift may be at most a fraction 1 / os of the
#   duration q P, with q = duration / P and os the oversampling. Hence
#   df = q / (T os).
#
#   A central transit of a circular orbit around a star of mean density rho lasts
#   q P = (P / pi) (R / a), and Kepler's third law gives a / R = (G rho P^2 / (3 pi))^(1/3),
#   so q = q1 P^(-2/3) = q1 f^(2/3), with q1 the fractional duration at P = 1 d.
#   Then df/dn = q1 f^(2/3) / (T os): equal steps in f^(1/3).

SECONDS_PER_DAY <- 86400

# Fractional transit duration (duration / period) at a period of 1 day, for a
# star of `density_solar` times the Sun's mean density. With G rho = 3 GM / (4 pi R^3)
# for the Sun, q1 = (1 / pi) (4 pi^2 R^3 / (GM rho))^(1/3), P in seconds, then
# the period in days. GM and R are the IAU 2015 nominal values (R/followup.R).
ofir_q1 <- function(density_solar = 1) {
  check_positive(density_solar, "density_solar")
  q1_s <- (1 / pi) * (4 * pi^2 * R_SUN_M^3 / (GM_SUN_M3_S2 * density_solar))^(1 / 3)
  q1_s / SECONDS_PER_DAY^(2 / 3)
}

# One finite number > 0, or stop.
check_positive <- function(x, name) {
  if (length(x) != 1L || !is.numeric(x) || !is.finite(x) || x <= 0) {
    cli::cli_abort(c(
      "x" = "{.arg {name}} must be one finite number > 0.",
      "i" = "Got {.val {x}}."
    ))
  }
  invisible(x)
}

# Number of trial periods of the Ofir grid, from the formula in the header:
# N = ceiling(3 (f_max^(1/3) - f_min^(1/3)) / A) + 1, A = q1 / (baseline os).
ofir_grid_size <- function(baseline, min_period, max_period, oversample, q1) {
  check_positive(baseline, "baseline")
  check_positive(min_period, "min_period")
  check_positive(max_period, "max_period")
  check_positive(oversample, "oversample")
  check_positive(q1, "q1")
  if (min_period >= max_period) {
    cli::cli_abort(c(
      "x" = "{.arg min_period} must be below {.arg max_period}.",
      "i" = "Got {min_period} and {max_period}."
    ))
  }
  a <- q1 / (baseline * oversample)
  span <- (1 / min_period)^(1 / 3) - (1 / max_period)^(1 / 3)
  as.integer(ceiling(3 * span / a) + 1)
}

# The Ofir grid: periods in days, ascending, first = min_period, last =
# max_period, equal steps in f^(1/3) (never coarser than the required step; the
# last step is the one that lands on the end point).
ofir_period_grid <- function(baseline, min_period, max_period, oversample = 3,
                             q1 = ofir_q1()) {
  n <- ofir_grid_size(baseline, min_period, max_period, oversample, q1)
  cube <- seq((1 / max_period)^(1 / 3), (1 / min_period)^(1 / 3), length.out = n)
  rev(1 / cube^3)
}

# ---- the two-pass grid ("twopass", plans/0018 amendment 2) --------------------------
# Pass 1 is the Ofir grid. Its highest peak p (finite power, the same pick as the
# search's rank 1) opens windows of +-TWOPASS_WINDOW (relative) around p, p / 2 and
# 2 p; pass 2 adds every autoperiod-grid trial period inside a window to the Ofir
# grid. The union is what the search then runs BLS on, so every peak (rank 1 to
# top_n) is picked from one spectrum. Why p / 2 and 2 p: where alternate transits
# fall in data gaps, P and 2 P are the same data and the coarse grid breaks that tie
# arbitrarily (plans/0018 amendment 1b). The window is fixed here, not a setting: a
# setting would change the search settings' hash.
TWOPASS_WINDOW <- 0.05

# Trial periods of the two-pass search, from pass 1's periods `p1` and power
# `power1` and the autoperiod grid `auto`. Sorted, unique. `harmonics = FALSE`
# keeps only the window around p (the post hoc control variant of amendment 1b).
twopass_union <- function(p1, power1, auto, harmonics = TRUE, window = TWOPASS_WINDOW) {
  if (length(p1) == 0L || length(p1) != length(power1) || !any(is.finite(power1))) {
    cli::cli_abort(c("x" = "Pass 1 needs periods and at least one finite power of the same length."))
  }
  best <- p1[which.max(replace(power1, !is.finite(power1), -Inf))]
  centres <- if (harmonics) c(best, best / 2, 2 * best) else best
  sort(unique(c(p1, refine_periods(auto, centres, window))))
}

# astropy's autoperiod grid for one BLS object.
autoperiod_periods <- function(bls, cfg) {
  bls$autoperiod(cfg$bls_durations, minimum_period = cfg$bls_min_period,
                 maximum_period = cfg$bls_max_period,
                 frequency_factor = cfg$bls_frequency_factor)
}

# The Ofir grid for a light curve with times `time`.
ofir_periods <- function(time, cfg) {
  ofir_period_grid(diff(range(time)), cfg$bls_min_period, cfg$bls_max_period,
                   cfg$bls_grid_oversample, ofir_q1(cfg$bls_grid_density))
}

# The union grid for one BLS object: pass 1 is "ofir" with the configured
# oversampling and density, pass 2 as in twopass_union(). It calls the two
# grid helpers, not search_periods(): a call back into search_periods() is a
# cycle in the targets dependency graph and tar_make() refuses to start.
twopass_periods <- function(bls, time, cfg) {
  p1 <- as.numeric(ofir_periods(time, cfg))
  r1 <- bls$power(p1, cfg$bls_durations, objective = cfg$bls_objective, method = "fast")
  twopass_union(p1, as.numeric(r1$power), as.numeric(autoperiod_periods(bls, cfg)))
}

# The trial periods one BLS object searches. `bls` is an astropy
# BoxLeastSquares, `time` the light curve's times, `cfg` the search settings.
search_periods <- function(bls, time, cfg) {
  grid <- cfg$bls_period_grid
  if (identical(grid, "autoperiod")) {
    return(autoperiod_periods(bls, cfg))
  }
  if (identical(grid, "ofir")) {
    return(ofir_periods(time, cfg))
  }
  if (identical(grid, "twopass")) {
    return(twopass_periods(bls, time, cfg))
  }
  cli::cli_abort(c(
    "x" = "{.field bls_period_grid} must be \"autoperiod\", \"ofir\" or \"twopass\".",
    "i" = "Got {.val {grid}}."
  ))
}

# ---- the decision rule of plans/0018-period-grid.md, as code -----------------------
# Thresholds are the plan's words: 3 of 300 and 2 of 100 fewer recoveries at most,
# a time ratio of at least 5. Each rule is PASS, FAIL or INDETERMINATE (an input is
# missing), never a default.
PERIOD_GRID_RULE <- list(max_loss_total = 3L, max_loss_depth = 2L, min_time_ratio = 5)

# R1 of the plan: recovered counts per depth (`rec`) are within the rule's losses
# of autoperiod's (`rec_auto`): at most max_loss_total fewer in all and
# max_loss_depth fewer at each depth. NA when a count is missing or the lengths differ.
non_inferior_r1 <- function(rec, rec_auto, rule = PERIOD_GRID_RULE) {
  if (anyNA(rec) || anyNA(rec_auto) || length(rec) != length(rec_auto)) {
    return(NA)
  }
  sum(rec) >= sum(rec_auto) - rule$max_loss_total &&
    all(rec >= rec_auto - rule$max_loss_depth)
}

# `rec_*`: recovered counts per depth level (same length, same order); `*_rank`:
# matched rank of the control (NA = not recovered or not run); `time_ratio`: median
# of autoperiod / ofir seconds over the stars; `harness_ok`: the autoperiod rerun
# reproduced the stored flags and control rank (TRUE / FALSE / NA).
period_grid_decision <- function(rec_auto, rec_ofir, rec_coarse, auto_rank, ofir_rank,
                                 time_ratio, harness_ok, rule = PERIOD_GRID_RULE) {
  state <- function(ok) if (is.na(ok)) "INDETERMINATE" else if (ok) "PASS" else "FAIL"
  non_inferior <- function(rec) non_inferior_r1(rec, rec_auto, rule)
  r1 <- non_inferior(rec_ofir)
  coarse_ok <- non_inferior(rec_coarse)
  r2 <- if (is.na(auto_rank)) NA else !is.na(ofir_rank) && ofir_rank <= auto_rank
  r3 <- if (is.na(time_ratio)) NA else time_ratio >= rule$min_time_ratio
  rules <- tibble::tibble(
    rule = c("R0 harness", "R1 injection", "R2 control", "R3 speed", "R4 rule can fail"),
    state = c(state(harness_ok), state(r1), state(r2), state(r3),
              state(if (is.na(coarse_ok)) NA else !coarse_ok))
  )
  st <- stats::setNames(rules$state, substr(rules$rule, 1, 2))
  outcome <- if (st[["R0"]] != "PASS" || st[["R4"]] != "PASS") {
    "INDETERMINATE"
  } else if (any(st[c("R1", "R2", "R3")] == "INDETERMINATE")) {
    "INDETERMINATE"
  } else if (all(st[c("R1", "R2", "R3")] == "PASS")) {
    "ADOPT"
  } else {
    "DO NOT ADOPT"
  }
  list(rules = rules, outcome = outcome)
}
