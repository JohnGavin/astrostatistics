# The unexplained half of the flipped tail (plans/0022-flipped-tail.md, Amendment 3).
# Pure functions for the three hypotheses H8a (known asteroids a little fainter than the limit),
# H8b (a brightening shared with other stars at the same time) and H8c (single-point or edge
# artefacts), their decision rule and the combined share that would justify a cadence mask.
# Every threshold below is fixed in the plan before any number was computed; none is tuned.
# No function here reads the network: scripts/amendment3_unexplained.R supplies cached tables.

FU_BAND_MAG <- 1.5 # H8a: how much fainter than V_lim an object may be and still count (Amendment 1's allowance)
FU_RADIUS_ARCSEC <- 42 # the aperture radius of Amendments 1 and 2
FU_SPIKE_SHARE <- 0.5 # H8c: the two largest binned points hold at least this share of the positive excess
FU_SPIKE_MIN_POINTS <- 3L # H8c: fewer points in the window cannot be called a spike
FU_COVER_MIN <- 0.75 # H8c: share of the box covered by binned points below which the window has a gap
FU_EDGE_DAYS <- 0.7 # H8c: twice the 0.35 d edge trim of plan 0010
FU_ALPHA_TOTAL <- 0.05
FU_N_HYPOTHESES <- 3L
FU_ALPHA_EACH <- FU_ALPHA_TOTAL / FU_N_HYPOTHESES # Bonferroni split over the three hypotheses
FU_EXCESS_SUPPORT <- 0.25 # at least a quarter of U beyond chance
FU_EXCESS_REFUTE <- 0.10 # below a tenth of U beyond chance
FU_SHARE_MASK <- 0.80 # combined share of the top windows explained that justifies a mask

# ---- the set U ---------------------------------------------------------------------------------

# Tic ids of the answered TOP windows with no hit (rows of flipped_tail_a2_windows.csv). A failed
# window (query_ok not TRUE) is in neither half, and an NA hit is never read as "no hit".
fu_unexplained_set <- function(windows) {
  windows$tic_id[windows$condition == "TOP" & windows$query_ok %in% TRUE & windows$hit %in% FALSE]
}

# ---- H8a ---------------------------------------------------------------------------------------

# `m`: the matched objects of one window (columns vmag, v_lim, near, hit: the output of
# ab_window_match() / jpl_window_match()). TRUE when the window has no hit and at least one object near
# the star over the window with v_lim < V <= v_lim + band. A missing magnitude or limit never counts.
fu_faint_flag <- function(m, band = FU_BAND_MAG) {
  if (nrow(m) == 0L) return(FALSE)
  if (any(m$hit %in% TRUE)) return(FALSE)
  faint <- m$near %in% TRUE & is.finite(m$vmag) & is.finite(m$v_lim) & m$vmag > m$v_lim & m$vmag <= m$v_lim + band + 1e-9
  any(faint)
}

# ---- H8b ---------------------------------------------------------------------------------------

# For each window (centre, width), the number of other windows (other_centre, other_width) that overlap
# it: |centre - other_centre| <= (width + other_width) / 2. Missing others are ignored.
fu_overlap_count <- function(centre, width, other_centre, other_width) {
  n <- length(centre)
  width <- rep_len(width, n)
  other_width <- rep_len(other_width, length(other_centre))
  vapply(seq_len(n), function(i) {
    ok <- is.finite(other_centre) & is.finite(other_width)
    sum(abs(other_centre[ok] - centre[i]) <= (width[i] + other_width[ok]) / 2 + 1e-9)
  }, numeric(1))
}

# The 99th percentiles of the two null statistics (c_w: standardised cross-star deviation; n_c: number of
# overlapping dominant windows).
fu_cutoffs <- function(null_cw, null_nc, prob = 0.99) {
  list(cw = unname(stats::quantile(null_cw[is.finite(null_cw)], prob)),
       nc = unname(stats::quantile(null_nc[is.finite(null_nc)], prob)))
}

# A window carries the H8b flag when c_w or n_c is strictly above the null's cut-off. A missing statistic
# cannot raise the flag.
fu_shared_flag <- function(cw, nc, cut) {
  n <- max(length(cw), length(nc))
  cw <- rep_len(cw, n)
  nc <- rep_len(nc, n)
  (is.finite(cw) & cw > cut$cw) | (is.finite(nc) & nc > cut$nc)
}

# ---- H8c ---------------------------------------------------------------------------------------

# Is the brightening in (start, end) carried by one or two binned points? `b`: binned curve (time, flux).
# TRUE when at least `min_points` points lie in the window and the two largest positive excesses (flux
# minus the star's median) hold at least `share` of the window's total positive excess.
fu_spike <- function(b, start, end, share = FU_SPIKE_SHARE, min_points = FU_SPIKE_MIN_POINTS) {
  inw <- b$time >= start & b$time <= end
  if (sum(inw) < min_points) return(FALSE)
  pos <- pmax(b$flux[inw] - stats::median(b$flux), 0)
  total <- sum(pos)
  if (!is.finite(total) || total <= 0) return(FALSE)
  sum(sort(pos, decreasing = TRUE)[1:2]) / total >= share
}

# Does the window have a gap? TRUE when the binned points cover less than `cover_min` of the box, or when
# the centre is within `edge_days` of a segment edge. `edges`: list(start, end) as ft_prepare() returns.
fu_gap <- function(b, centre, duration, edges, bin_minutes, cover_min = FU_COVER_MIN, edge_days = FU_EDGE_DAYS) {
  n <- sum(b$time >= centre - duration / 2 & b$time <= centre + duration / 2)
  cover <- n * (bin_minutes / 1440) / duration
  cover < cover_min || ft_edge_distance(centre, edges) <= edge_days
}

# ---- tests and the rule -------------------------------------------------------------------------

# One-sided Fisher exact test that group 1 (k1 of n1) carries the flag more often than group 2 (k2 of n2).
fu_fisher_greater <- function(k1, n1, k2, n2) {
  stats::fisher.test(matrix(c(k1, n1 - k1, k2, n2 - k2), nrow = 2L, byrow = TRUE), alternative = "greater")$p.value
}

# One-sided exact binomial test that k of n flagged exceeds the rate p.
fu_binom_greater <- function(k, n, p) {
  stats::binom.test(k, n, p = p, alternative = "greater")$p.value
}

# The rule of the plan. `excess`: q_U minus the comparison rate; `p`: the named one-sided p-values.
# SUPPORTED iff excess >= 0.25 and every p < alpha / 3; REFUTED iff excess < 0.10 or any p >= 0.05;
# otherwise INDETERMINATE. A missing number gives INDETERMINATE.
fu_decide <- function(excess, p, alpha_each = FU_ALPHA_EACH, support = FU_EXCESS_SUPPORT,
                      refute = FU_EXCESS_REFUTE, refute_p = FU_ALPHA_TOTAL) {
  if (length(excess) != 1L || !is.finite(excess) || length(p) == 0L || anyNA(p)) return("INDETERMINATE")
  if (excess >= support && all(p < alpha_each)) return("SUPPORTED")
  if (excess < refute || any(p >= refute_p)) return("REFUTED")
  "INDETERMINATE"
}

# ---- combined share and the mask ---------------------------------------------------------------------

# Newly explained windows: the union of the flagged windows of the SUPPORTED hypotheses (`flags`: a list of
# logical vectors over U, in the same order) minus the number the comparison rates `rates` alone would
# flag, never below 0.
fu_new_explained <- function(flags, rates) {
  if (length(flags) == 0L) return(0)
  u <- Reduce(`|`, flags)
  max(0, sum(u) - length(u) * (1 - prod(1 - rates)))
}

# (hits + new) / answered, the share of the TOP2 windows explained.
fu_combined_share <- function(n_hits, n_answered, new) (n_hits + new) / n_answered

fu_mask_justified <- function(share, threshold = FU_SHARE_MASK) isTRUE(share >= threshold)

# ---- no network --------------------------------------------------------------------------------------

# A fetch function that refuses to make a request: this amendment's request budget is 0. It counts the
# attempts (cache misses) so the run can report them.
fu_refusing_fetch <- function() {
  env <- new.env(parent = emptyenv())
  env$n <- 0L
  list(
    fn = function(url) {
      env$n <- env$n + 1L
      cli::cli_abort("This amendment makes no request (budget 0); the cache has no answer for it.")
    },
    misses = function() env$n
  )
}
