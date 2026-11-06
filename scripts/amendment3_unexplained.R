# Amendment 3 of plans/0022-flipped-tail.md: what is the unexplained half of the flipped tail?
# Tests H8a (known asteroids a little fainter than the limit), H8b (a brightening shared with other stars at
# the same time) and H8c (single-point or edge artefacts) on the set U of Amendment 2's TOP2 windows that have
# no object at or brighter than the limit, applies the decision rule, and computes the combined share that
# decides whether a cadence mask is justified. The rule and thresholds were committed before this ran
# (R/flipped_unexplained.R, plans/0022-flipped-tail.md).
#
# NO network: the ephemeris answers come from the cache under data/ephemeris/a2/ and the light curves from
# data/flipped_tail/ (both copies of the main checkout's gitignored caches). The fetch function is replaced
# by one that refuses (fu_refusing_fetch()); the request count is 0 by construction and the attempts that
# would have been needed (cache misses) are counted and written.
# Writes plans/flipped_tail_a3_*.csv and appends rows to plans/run_log.csv.
#
# Usage: Rscript --vanilla scripts/amendment3_unexplained.R
# Exit: 0 done.
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
suppressMessages(library(dplyr))
msg <- function(...) message("PROGRESS: ", ...)
wr <- function(df, name) utils::write.csv(df, file.path("plans", paste0("flipped_tail_a3_", name, ".csv")), row.names = FALSE, na = "")
now_utc <- function() format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
git_sha <- substr(system2("git", c("rev-parse", "HEAD"), stdout = TRUE), 1, 12)
run_label <- paste0("a3-", format(Sys.time(), "%Y%m%dT%H%M%S", tz = "UTC"))

SEED <- 24100L
N_NULL <- 1000L
MIN_STARS <- 50L
cfg <- CONFIG_CCD_SEARCH
cfg_search <- stage_cfg(cfg, SEARCH_KEYS)
BIN_MIN <- cfg$bin_minutes
fetch0 <- fu_refusing_fetch()
sb_default_fetch <- fetch0$fn # nothing below can reach the network
thr_main <- utils::read.csv("plans/ccd_search_main_threshold.csv", stringsAsFactors = FALSE)
S_RULE <- thr_main$value[thr_main$metric == "flipped_q99"]
cache <- file.path("data", "ephemeris", "a2")
cad_dir <- file.path("data", "flipped_tail")
stopifnot(dir.exists(cache), dir.exists(cad_dir))

# ---- sets -------------------------------------------------------------------------------------------------
win <- utils::read.csv("plans/flipped_tail_a2_windows.csv", stringsAsFactors = FALSE)
st <- utils::read.csv("plans/flipped_tail_a2_stars.csv", stringsAsFactors = FALSE)
u_ids <- fu_unexplained_set(win)
n_top_answered <- sum(win$condition == "TOP" & win$query_ok %in% TRUE)
n_top_hits <- sum(win$condition == "TOP" & win$query_ok %in% TRUE & win$hit %in% TRUE)
n_top_failed <- sum(win$condition == "TOP" & !(win$query_ok %in% TRUE))
msg("U: ", length(u_ids), " windows; TOP answered ", n_top_answered, ", hits ", n_top_hits, ", failed ", n_top_failed)
win$set <- NA_character_
win$set[win$condition == "TOP" & win$tic_id %in% u_ids] <- "U"
win$set[win$condition == "TOP" & win$query_ok %in% TRUE & win$hit %in% TRUE] <- "E"
win$set[win$condition == "CTRL" & win$query_ok %in% TRUE] <- "C2"
win$set[win$condition == "SHIFT" & win$tic_id %in% u_ids & win$query_ok %in% TRUE] <- "S_U"
sets <- win[!is.na(win$set), ]
sets$jd <- sb_btjd_to_jd(sets$mid_btjd)
msg("sets: ", paste(names(table(sets$set)), table(sets$set), collapse = ", "))

# ---- H8a: objects in the cached cones ----------------------------------------------------------------------
t_a <- proc.time()[["elapsed"]]
read_cached <- function(w) {
  svc <- if (identical(w$service, "skybot")) "tess" else "jpl"
  p <- file.path(cache, svc, sprintf("%s_%.0f_%s.json", tolower(w$condition), w$tic_id, format(w$jd, nsmall = 5, trim = TRUE)))
  r <- sb_fetch_cached("none", p, fetch0$fn, waits = numeric())
  if (!r$ok) return(NULL)
  list(service = if (svc == "tess") "skybot" else "jpl",
       objects = if (svc == "tess") sb_parse_response(r$body)$objects else jpl_parse_ident(r$body)$objects)
}
match_window <- function(o, w) {
  if (o$service == "skybot") {
    ab_window_match(o$objects, w$ra, w$dec, w$duration, w$tessmag, w$sigma, BIN_MIN, S_RULE)
  } else {
    vl <- ab_object_limits(o$objects, w$tessmag, w$sigma, w$duration, BIN_MIN, S_RULE)
    jpl_window_match(o$objects, w$ra, w$dec, w$duration / 2 * 24, vl, FU_RADIUS_ARCSEC)
  }
}
a_rows <- lapply(seq_len(nrow(sets)), function(i) {
  w <- sets[i, ]
  o <- read_cached(w)
  if (is.null(o)) return(tibble::tibble(cache_read = FALSE, hit_recomputed = NA, faint = NA, n_cone = NA_integer_, n_near = NA_integer_, n_near_faint = NA_integer_))
  m <- match_window(o, w)
  m$hit <- m$hit %in% TRUE
  band <- m$near %in% TRUE & is.finite(m$vmag) & is.finite(m$v_lim) & m$vmag > m$v_lim & m$vmag <= m$v_lim + FU_BAND_MAG + 1e-9
  tibble::tibble(cache_read = TRUE, hit_recomputed = any(m$hit), faint = fu_faint_flag(m), n_cone = nrow(m),
                 n_near = sum(m$near %in% TRUE), n_near_faint = sum(band))
})
sets <- dplyr::bind_cols(sets, dplyr::bind_rows(a_rows))
t_a <- proc.time()[["elapsed"]] - t_a
sets$hit_match_table <- ifelse(sets$cache_read, sets$hit_recomputed == (sets$hit %in% TRUE), NA)
msg("cache read ", sum(sets$cache_read), " of ", nrow(sets), "; hit recomputed equals the table in ", sum(sets$hit_match_table, na.rm = TRUE), "; cache misses ", fetch0$misses())

# ---- light curves of the 300 stars from the cache --------------------------------------------------------------
t_b <- proc.time()[["elapsed"]]
prep_cache <- new.env()
prep <- function(tic) {
  key <- sprintf("%.0f", tic)
  if (!is.null(prep_cache[[key]])) return(prep_cache[[key]])
  p <- file.path(cad_dir, sprintf("cad_%s.rds", key))
  if (!file.exists(p)) return(NULL)
  cad <- readRDS(p)
  cad <- cad[order(cad$time), , drop = FALSE]
  r <- ft_prepare(cad, cfg_search)
  prep_cache[[key]] <- r
  r
}
st$usable <- st$read_ok %in% TRUE & st$reproduced %in% TRUE & is.finite(st$dom_time) & is.finite(st$flip_duration)
ctrl_st <- st[st$cohort == "CTRL" & st$usable, ]
ctrl_prep <- lapply(ctrl_st$tic_id, prep)
ctrl_ok <- !vapply(ctrl_prep, is.null, logical(1))
ctrl_st <- ctrl_st[ctrl_ok, ]
ctrl_curves <- lapply(ctrl_prep[ctrl_ok], `[[`, "binned")
msg("CTRL2 curves from the cache: ", length(ctrl_curves))
u_st <- st[match(u_ids, st$tic_id), ]
u_prep <- lapply(u_ids, prep)
stopifnot(!any(vapply(u_prep, is.null, logical(1))))
u_curves <- lapply(u_prep, `[[`, "binned")

# H8b: c_w and n_c for the U windows, and the null (same star, random binned time)
cw_of <- function(centre, width) ft_cross_deviation(ctrl_curves, centre - width / 2, centre + width / 2, min_stars = MIN_STARS)
nc_of <- function(centre, width) fu_overlap_count(centre, width, ctrl_st$dom_time, ctrl_st$flip_duration)
u_centre <- u_st$dom_time
u_width <- u_st$flip_duration
u_cw <- cw_of(u_centre, u_width)
u_nc <- nc_of(u_centre, u_width)
null <- withr::with_seed(SEED, {
  k <- sample.int(length(u_curves), N_NULL, replace = TRUE)
  centre <- vapply(seq_len(N_NULL), function(i) {
    t <- u_curves[[k[i]]]$time
    t[sample.int(length(t), 1L)]
  }, numeric(1))
  tibble::tibble(star = k, centre = centre, width = u_width[k])
}, .rng_kind = "Mersenne-Twister", .rng_normal_kind = "Inversion", .rng_sample_kind = "Rejection")
null$cw <- cw_of(null$centre, null$width)
null$nc <- nc_of(null$centre, null$width)
cut <- fu_cutoffs(null$cw, null$nc)
null$flag <- fu_shared_flag(null$cw, null$nc, cut)
u_flag_b <- fu_shared_flag(u_cw, u_nc, cut)
r_null <- mean(null$flag)
t_b <- proc.time()[["elapsed"]] - t_b
msg("H8b: cut-offs c_w ", round(cut$cw, 3), ", n_c ", cut$nc, "; null flag rate ", round(r_null, 4), "; U flagged ", sum(u_flag_b))

# ---- H8c: spike and gap flags --------------------------------------------------------------------------------
t_c <- proc.time()[["elapsed"]]
flag_c <- function(w) {
  p <- prep(w$tic_id)
  if (is.null(p)) return(tibble::tibble(c_ok = FALSE, spike = NA, gap = NA))
  b <- p$binned
  tibble::tibble(c_ok = TRUE,
                 spike = fu_spike(b, w$mid_btjd - w$duration / 2, w$mid_btjd + w$duration / 2),
                 gap = fu_gap(b, w$mid_btjd, w$duration, p$edges, BIN_MIN))
}
cflags <- dplyr::bind_rows(lapply(seq_len(nrow(sets)), function(i) if (sets$set[i] %in% c("U", "E", "C2")) flag_c(sets[i, ]) else tibble::tibble(c_ok = NA, spike = NA, gap = NA)))
sets <- dplyr::bind_cols(sets, cflags)
sets$artefact <- ifelse(sets$set %in% c("U", "E", "C2") & sets$c_ok %in% TRUE, sets$spike | sets$gap, NA)
t_c <- proc.time()[["elapsed"]] - t_c

# H8b flags into the table (U only)
sets$cw <- NA_real_
sets$nc <- NA_real_
sets$shared <- NA
ui <- match(sets$tic_id[sets$set == "U"], u_ids)
sets$cw[sets$set == "U"] <- u_cw[ui]
sets$nc[sets$set == "U"] <- u_nc[ui]
sets$shared[sets$set == "U"] <- u_flag_b[ui]

# ---- rates, tests, verdicts -------------------------------------------------------------------------------------
cnt <- function(set, col, nohit = FALSE) {
  d <- sets[sets$set == set & !is.na(sets[[col]]), ]
  if (nohit) d <- d[d$hit_recomputed %in% FALSE, ]
  c(k = sum(d[[col]]), n = nrow(d))
}
U_a <- cnt("U", "faint", TRUE); C_a <- cnt("C2", "faint", TRUE); S_a <- cnt("S_U", "faint", TRUE)
U_c <- cnt("U", "artefact"); E_c <- cnt("E", "artefact"); C_c <- cnt("C2", "artefact")
q <- function(x) unname(x["k"] / x["n"])
rate_a <- max(q(C_a), q(S_a))
rate_c <- max(q(E_c), q(C_c))
rows <- list()
add <- function(h, desc, ...) rows[[length(rows) + 1L]] <<- tibble::tibble(hypothesis = h, description = desc, ...)

ex_a <- q(U_a) - rate_a
p_a <- c(vs_C2 = fu_fisher_greater(U_a["k"], U_a["n"], C_a["k"], C_a["n"]), vs_S_U = fu_fisher_greater(U_a["k"], U_a["n"], S_a["k"], S_a["n"]))
v_a <- fu_decide(ex_a, p_a)
add("H8a", "no hit, an object near the star with V_lim < V <= V_lim + 1.5", k_U = U_a[["k"]], n_U = U_a[["n"]], q_U = q(U_a),
    comparison = sprintf("max(C2 %d/%d, S_U %d/%d)", C_a[["k"]], C_a[["n"]], S_a[["k"]], S_a[["n"]]), rate_comparison = rate_a,
    excess = ex_a, p_1 = p_a[[1]], p_2 = p_a[[2]], predicted = "REFUTED (excess below 0.10)", verdict = v_a)

k_b <- sum(u_flag_b)
n_b <- length(u_flag_b)
ex_b <- k_b / n_b - r_null
p_b <- fu_binom_greater(k_b, n_b, r_null)
v_b <- fu_decide(ex_b, p_b)
add("H8b", "c_w or n_c above the 99th percentile of the same-star null", k_U = k_b, n_U = n_b, q_U = k_b / n_b,
    comparison = sprintf("null windows %d, flag rate %.4f", N_NULL, r_null), rate_comparison = r_null,
    excess = ex_b, p_1 = p_b, p_2 = NA_real_, predicted = "REFUTED (excess below 0.10)", verdict = v_b)

ex_c <- q(U_c) - rate_c
p_c <- c(vs_E = fu_fisher_greater(U_c["k"], U_c["n"], E_c["k"], E_c["n"]), vs_C2 = fu_fisher_greater(U_c["k"], U_c["n"], C_c["k"], C_c["n"]))
v_c <- fu_decide(ex_c, p_c)
add("H8c", "spike (two points hold >= 0.5 of the excess) or gap (cover < 0.75 or centre within 0.7 d of an edge)",
    k_U = U_c[["k"]], n_U = U_c[["n"]], q_U = q(U_c),
    comparison = sprintf("max(E %d/%d, C2 %d/%d)", E_c[["k"]], E_c[["n"]], C_c[["k"]], C_c[["n"]]), rate_comparison = rate_c,
    excess = ex_c, p_1 = p_c[[1]], p_2 = p_c[[2]], predicted = "REFUTED (excess below 0.10)", verdict = v_c)
verd <- dplyr::bind_rows(rows)
print(as.data.frame(verd))

# ---- combined share ---------------------------------------------------------------------------------------------
u_set <- sets[sets$set == "U", ]
u_set <- u_set[match(u_ids, u_set$tic_id), ]
flag_list <- list(H8a = u_set$faint %in% TRUE, H8b = u_flag_b, H8c = u_set$artefact %in% TRUE)
rate_list <- c(H8a = rate_a, H8b = r_null, H8c = rate_c)
supported <- verd$hypothesis[verd$verdict == "SUPPORTED"]
new <- fu_new_explained(flag_list[supported], rate_list[supported])
share <- fu_combined_share(n_top_hits, n_top_answered, new)
just <- fu_mask_justified(share)
share_tbl <- tibble::tibble(
  item = c("U (answered TOP2 windows with no hit)", "TOP2 answered", "TOP2 hits (Amendment 2)", "TOP2 failed (in neither half)",
           "supported hypotheses", "union of their flagged windows", "windows the comparison rates alone would flag",
           "newly explained", "combined share", "threshold", "mask justified"),
  value = c(length(u_ids), n_top_answered, n_top_hits, n_top_failed, if (length(supported)) paste(supported, collapse = " ") else "none",
            if (length(supported)) sum(Reduce(`|`, flag_list[supported])) else 0,
            if (length(supported)) length(u_ids) * (1 - prod(1 - rate_list[supported])) else 0,
            new, share, FU_SHARE_MASK, just))
print(as.data.frame(share_tbl))
# what the share would be if every flagged window of every hypothesis counted, for the record (not in the rule)
all_union <- sum(Reduce(`|`, flag_list))
extra <- tibble::tibble(item = c("union of flagged windows of ALL three (not the rule)", "share if all counted without chance correction (not the rule)"),
                        value = c(all_union, (n_top_hits + all_union) / n_top_answered))
share_tbl <- dplyr::bind_rows(share_tbl |> dplyr::mutate(value = as.character(value)), extra |> dplyr::mutate(value = as.character(value)))

# ---- evidence files ---------------------------------------------------------------------------------------------
wr(sets[, c("set", "condition", "tic_id", "rank", "ra", "dec", "tessmag", "sigma", "duration", "mid_btjd", "service", "cache_read",
            "hit", "hit_recomputed", "hit_match_table", "n_cone", "n_near", "n_near_faint", "faint", "cw", "nc", "shared", "spike", "gap", "artefact")], "windows")
wr(verd, "verdicts")
wr(share_tbl, "share")
wr(tibble::tibble(item = c("c_w cut-off (99th percentile of the null)", "n_c cut-off", "null windows", "null flag rate", "CTRL2 curves used", "min stars for c_w",
                           "seed", "S used for V_lim", "requests made", "cache misses (attempts that would have been requests)",
                           "U windows with cached response read", "U windows whose recomputed hit differs from the table"),
                  value = c(cut$cw, cut$nc, N_NULL, r_null, length(ctrl_curves), MIN_STARS, SEED, S_RULE, 0L, fetch0$misses(),
                            sum(sets$cache_read[sets$set == "U"]), sum(sets$hit_match_table[sets$set == "U"] == FALSE, na.rm = TRUE))), "setup")
# cone composition of each set, for the record
wr(sets |> dplyr::filter(cache_read) |> dplyr::group_by(set) |>
     dplyr::summarise(windows = dplyr::n(), with_object_in_cone = sum(n_cone > 0), objects = sum(n_cone), near_faint_windows = sum(n_near_faint > 0, na.rm = TRUE), .groups = "drop"), "cones")

dir_bytes <- function(d) sum(file.size(list.files(d, recursive = TRUE, full.names = TRUE)))
append_run_log(dplyr::bind_rows(
  run_log_row("flipped-a3", run_label, "h8a_cached_cones", nrow(sets), 1L, t_a, bytes_in = dir_bytes(cache), bytes_out = NA_real_, timestamp_utc = now_utc(), git_sha = git_sha),
  run_log_row("flipped-a3", run_label, "h8b_curves_and_null", length(ctrl_curves) + length(u_curves), 1L, t_b, bytes_in = dir_bytes(cad_dir), bytes_out = NA_real_, timestamp_utc = now_utc(), git_sha = git_sha),
  run_log_row("flipped-a3", run_label, "h8c_flags", sum(sets$set %in% c("U", "E", "C2")), 1L, t_c, bytes_in = dir_bytes(cad_dir),
              bytes_out = sum(file.size(list.files("plans", pattern = "^flipped_tail_a3_.*\\.csv$", full.names = TRUE))), timestamp_utc = now_utc(), git_sha = git_sha)),
  CONFIG$run_log_csv, CONFIG$data_dir)
cat("VERDICTS:", paste(verd$hypothesis, verd$verdict, collapse = "; "), "| combined share", round(share, 4), "| mask justified:", just, "\n")
