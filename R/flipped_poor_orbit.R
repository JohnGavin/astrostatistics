# Poor-orbit asteroids at the unexplained flipped windows (plans/0022-flipped-tail.md, Amendment 4, H9).
# The SkyBoT request of Amendment 2 dropped every object with a position error above 120 arcseconds. H9 asks
# again with a looser filter (PO_FILTER) and counts the objects that appear only under it and that pass the
# same match and the same magnitude limit as before. Pure functions plus the pass loop of the requests; the
# HTTP call is always an argument, so the tests never reach the network. Every number below is fixed in the plan
# before any request of this amendment was made; none is tuned.

PO_FILTER <- 300 # arcseconds: the cone radius; above it the position says nothing at the scale of the 42" aperture
PO_OLD_FILTER <- 120 # arcseconds: the filter of Amendments 1 and 2 (the service default)
PO_SEED <- 24101L # the draw of the comparison windows (Amendment 2 used 24099, Amendment 3 24100)
PO_N_CONTROL <- 48L # comparison windows drawn from the SkyBoT-answered CTRL2 windows
PO_REQUEST_PLANNED <- 79L # 31 U windows answered by SkyBoT + 48 comparison windows, one request each
PO_REQUEST_CAP <- 100L # hard cap, retries included, counted in code
PO_PROBE_N <- 5L # if the first requests all fail the run stops
PO_MIN_ANSWERED <- 0.80 # share of each set that must have an answer
PO_MIN_SUPERSET <- 0.90 # share of answered windows whose new response holds every old object
PO_EXCESS_SUPPORT <- 0.25 # same bars as Amendment 3
PO_EXCESS_REFUTE <- 0.10
PO_ALPHA <- 0.05 # one hypothesis, not split
PO_MATCH_RADIUS <- 42 # arcseconds, as Amendment 2

# ---- objects ------------------------------------------------------------------------------------------------

# The key of an object across two responses of the same window: its number and its name.
po_object_key <- function(objects) {
  paste(objects$num, objects$name, sep = "|")
}

# The objects of the new response scored exactly as Amendment 2 scores them (ab_window_match(): track within
# `radius`, V at or brighter than the object's own limit), plus `is_new` (its key is not in the old response of
# the window) and `new_hit` (a hit that is new). An object in both responses is never a new match.
po_new_match <- function(old, new, star_ra, star_dec, box_days, tessmag, sigma, bin_minutes, snr,
                         radius = PO_MATCH_RADIUS) {
  m <- ab_window_match(new, star_ra, star_dec, box_days, tessmag, sigma, bin_minutes, snr, radius = radius)
  m$is_new <- !(po_object_key(new) %in% po_object_key(old))
  m$new_hit <- m$hit %in% TRUE & m$is_new
  m
}

# A window carries a new match when any object does. An empty table or a missing value is not a match.
po_window_flag <- function(m) any(m$new_hit %in% TRUE)

# Does the new response hold every object of the old one?
po_superset <- function(old, new) all(po_object_key(old) %in% po_object_key(new))

# Is the looser filter live? The pooled new responses must hold an object with an error above the old filter
# and the pooled old responses none. If the new ones hold none, the filter changed nothing that came back.
po_filter_live <- function(new_err, old_err, limit = PO_OLD_FILTER) {
  new_err <- new_err[is.finite(new_err)]
  old_err <- old_err[is.finite(old_err)]
  any(new_err > limit) && !any(old_err > limit)
}

# ---- the comparison windows ----------------------------------------------------------------------------------

# `n` of the eligible ids, a fixed draw: sorted ascending, then sample.int() under `seed` (Mersenne-Twister,
# Inversion, Rejection), as the cohorts of Amendment 2.
po_controls <- function(ids, n, seed) {
  ids <- sort(unique(ids))
  if (length(ids) < n) {
    cli::cli_abort("Only {length(ids)} eligible windows; {n} needed for the comparison set.")
  }
  withr::with_seed(
    seed, ids[sample.int(length(ids), n)],
    .rng_kind = "Mersenne-Twister", .rng_normal_kind = "Inversion", .rng_sample_kind = "Rejection"
  )
}

# ---- the requests --------------------------------------------------------------------------------------------

# The pass loop. `n` windows; `try_fn(i)` returns "ok" or "fail" for a request made, or "cached" when the
# answer was already on disk (no request). Pass 1 tries every window once, in `order`; each later pass tries
# only the windows without an answer, once each, in the same order, until all have an answer or
# `exhausted_fn()` says the budget is spent (a window that is not cached is then not tried; a cached one still is
# read). If the first `probe_n` requests all fail and nothing has an answer, the run stops (`probe_failed`).
# Returns list(answered, attempts, probe_failed, passes). A failure is never an answer.
po_fetch_passes <- function(n, try_fn, exhausted_fn, order = seq_len(n), probe_n = PO_PROBE_N,
                            is_cached = function(i) FALSE, max_passes = 50L) {
  answered <- rep(FALSE, n)
  attempts <- integer(n)
  requests <- 0L
  probe_failed <- FALSE
  passes <- 0L
  for (p in seq_len(max_passes)) {
    todo <- order[!answered[order]]
    if (length(todo) == 0L || probe_failed) break
    passes <- p
    made <- 0L
    for (i in todo) {
      if (!is_cached(i) && exhausted_fn()) next
      out <- try_fn(i)
      if (identical(out, "cached")) {
        answered[i] <- TRUE
        next
      }
      attempts[i] <- attempts[i] + 1L
      requests <- requests + 1L
      made <- made + 1L
      if (identical(out, "ok")) answered[i] <- TRUE
      if (requests == probe_n && !any(answered)) {
        probe_failed <- TRUE
        break
      }
    }
    if (made == 0L) break
  }
  list(answered = answered, attempts = attempts, probe_failed = probe_failed, passes = passes)
}

# ---- decision ------------------------------------------------------------------------------------------------

# The rule of the plan. `k_u`, `n_u`: windows of U_T with a new match, answered windows of U_T; `k_c`, `n_c`: the same
# for the comparison set; `n_u_asked`, `n_c_asked`: windows requested in each set. The data checks come first:
# the probe, the share answered in each set, the superset share, then whether the filter is live. Then
# SUPPORTED iff excess >= 0.25 and the one-sided Fisher p < 0.05; REFUTED iff excess < 0.10 or p > 0.05; else
# INDETERMINATE. A missing number is INDETERMINATE, never a quiet FALSE.
po_decide <- function(k_u, n_u, k_c, n_c, n_u_asked, n_c_asked, superset_share, filter_live, probe_failed,
                      min_answered = PO_MIN_ANSWERED, min_superset = PO_MIN_SUPERSET,
                      support = PO_EXCESS_SUPPORT, refute = PO_EXCESS_REFUTE, alpha = PO_ALPHA) {
  tol <- 1e-9
  row <- function(verdict, reason, q_u = NA_real_, q_c = NA_real_, excess = NA_real_, p = NA_real_) {
    tibble::tibble(k_u = k_u, n_u = n_u, k_c = k_c, n_c = n_c, q_U = q_u, q_C = q_c, excess = excess, p = p,
                   verdict = verdict, reason = reason)
  }
  if (isTRUE(probe_failed)) return(row("INDETERMINATE (service)", "the first requests all failed (probe)"))
  if (!isTRUE(n_u > 0) || !isTRUE(n_c > 0)) return(row("INDETERMINATE (service)", "a set has no answered window"))
  if (n_u / n_u_asked < min_answered - tol || n_c / n_c_asked < min_answered - tol) {
    return(row("INDETERMINATE (service)", "fewer than 80 percent of a set answered"))
  }
  if (!isTRUE(superset_share >= min_superset - tol)) {
    return(row("INDETERMINATE (service)", "the new responses do not hold the old objects"))
  }
  if (!isTRUE(filter_live)) {
    return(row("INDETERMINATE (filter)", "the looser filter returned no object above the old filter"))
  }
  if (!is.finite(k_u) || !is.finite(k_c)) return(row("INDETERMINATE", "a count is missing"))
  q_u <- k_u / n_u
  q_c <- k_c / n_c
  excess <- q_u - q_c
  p <- fu_fisher_greater(k_u, n_u, k_c, n_c)
  verdict <- if (excess >= support - tol && p < alpha) {
    "SUPPORTED"
  } else if (excess < refute - tol || p > alpha) {
    "REFUTED"
  } else {
    "INDETERMINATE"
  }
  row(verdict, "", q_u, q_c, excess, p)
}

# The least number of new U windows that brings (hits + new) / answered to the mask threshold.
po_n_new_needed <- function(hits, answered, threshold = FU_SHARE_MASK) {
  ceiling(threshold * answered - hits - 1e-9)
}
