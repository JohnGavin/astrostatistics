# Amendment 2 of plans/0022-flipped-tail.md, step 3: do known minor planets at or brighter than the
# physics-derived limit (R/asteroid_limit.R) cross the unseen top windows (TOP2), and not the fresh
# controls (CTRL2) nor the same stars two days away (SHIFT2)? The rule, the budgets and the thresholds
# were committed before this ran. Reads plans/flipped_tail_a2_stars.csv (written by
# scripts/amendment2_windows.R). Requests: SkyBoT (cap 450 including retries) and JPL (cap 250 including
# the Horizons table), at most 1 per second each, counted in code and logged under data/ephemeris/a2/
# (gitignored; the log is read back, so a rerun continues the count and never exceeds the cap; a cached
# response is never requested again). Windows are processed interleaved by condition.
# The cached responses of Amendment 1 are read, without any request, only for the post hoc row.
# Writes plans/flipped_tail_a2_*.csv and appends rows to plans/run_log.csv.
#
# Usage: Rscript --vanilla scripts/amendment2_check.R
# Exit: 0 verdict SUPPORTED or REFUTED, 3 INDETERMINATE.
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
suppressMessages(library(dplyr))
msg <- function(...) message("PROGRESS: ", ...)
wr <- function(df, name) utils::write.csv(df, file.path("plans", paste0("flipped_tail_a2_", name, ".csv")), row.names = FALSE, na = "")
now_utc <- function() format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
git_sha <- substr(system2("git", c("rev-parse", "HEAD"), stdout = TRUE), 1, 12)
run_label <- paste0("a2-check-", format(Sys.time(), "%Y%m%dT%H%M%S", tz = "UTC"))

SKYBOT_LAST_GOOD_JD <- 2461036.5 # end of SkyBoT's TESS ephemeris (plan 0022, Amendment 1b)
SB_CAP <- 450L
JPL_CAP <- 250L
SHIFT_DAYS <- 2
BIN_MIN <- CONFIG_CCD_SEARCH$bin_minutes
thr_main <- utils::read.csv("plans/ccd_search_main_threshold.csv", stringsAsFactors = FALSE)
thr_ccd <- utils::read.csv("plans/ccd_search_threshold.csv", stringsAsFactors = FALSE)
S_RULE <- thr_main$value[thr_main$metric == "flipped_q99"]
S_CCD <- thr_ccd$value[thr_ccd$metric == "flipped_q99"]
S_TAIL <- 500
cache_old <- file.path("data", "ephemeris")
cache_a2 <- file.path(cache_old, "a2")
dir.create(file.path(cache_a2, "tess"), recursive = TRUE, showWarnings = FALSE)
dir.create(file.path(cache_a2, "jpl"), recursive = TRUE, showWarnings = FALSE)
b_sb <- ab_budget(SB_CAP, log = file.path(cache_a2, "skybot_requests.csv"))
b_jpl <- ab_budget(JPL_CAP, log = file.path(cache_a2, "jpl_requests.csv"))
sb_used0 <- ab_budget_used(b_sb)
jpl_used0 <- ab_budget_used(b_jpl)
fetch_sb <- ab_budgeted_fetch(sb_default_fetch, b_sb)
fetch_jpl <- ab_budgeted_fetch(sb_default_fetch, b_jpl)
msg("budgets at start: SkyBoT ", sb_used0, " of ", SB_CAP, ", JPL ", jpl_used0, " of ", JPL_CAP)

# ---- windows ------------------------------------------------------------------------------------------
st <- utils::read.csv("plans/flipped_tail_a2_stars.csv", stringsAsFactors = FALSE)
st$usable <- st$read_ok %in% TRUE & st$reproduced %in% TRUE & is.finite(st$dom_time) & is.finite(st$sigma_bls) &
  is.finite(st$flip_duration) & is.finite(st$ra) & is.finite(st$dec) & is.finite(st$tessmag)
top <- st[st$cohort == "TOP", ]
top <- top[order(top$rank), ]
ctrl <- st[st$cohort == "CTRL", ]
ctrl$rank <- NA_integer_
mk <- function(d, cond, shift_days) {
  tibble::tibble(condition = cond, tic_id = d$tic_id, rank = d$rank, ra = d$ra, dec = d$dec, tessmag = d$tessmag,
                 sigma = d$sigma_bls, duration = d$flip_duration, mid_btjd = d$dom_time + shift_days,
                 shift_days = shift_days, usable = d$usable)
}
win <- dplyr::bind_rows(mk(top, "TOP", 0), mk(ctrl, "CTRL", 0), mk(top, "SHIFT", ifelse(top$rank %% 2L == 1L, -SHIFT_DAYS, SHIFT_DAYS)))
win$jd <- sb_btjd_to_jd(win$mid_btjd)
win$frac <- ave(seq_len(nrow(win)), win$condition, FUN = function(i) seq_along(i) / length(i))
win$order <- order(order(win$frac, match(win$condition, c("TOP", "CTRL", "SHIFT")))) # interleaved by condition
win$win_ix <- seq_len(nrow(win))
msg(nrow(win), " windows (", sum(win$usable), " usable): ", paste(names(table(win$condition)), table(win$condition), collapse = ", "))
proc_order <- win$win_ix[order(win$order)]
win_path <- function(w, service) file.path(cache_a2, service, sprintf("%s_%.0f_%s.json", tolower(w$condition), w$tic_id, format(w$jd, nsmall = 5, trim = TRUE)))

# ---- stage A: SkyBoT (epochs inside its TESS span) ---------------------------------------------------------
t_a <- proc.time()[["elapsed"]]
sb_body <- vector("list", nrow(win))
sb_note <- character(nrow(win))
msg("stage A: SkyBoT")
for (k in seq_along(proc_order)) {
  i <- proc_order[k]
  w <- win[i, ]
  if (!w$usable) next
  path <- win_path(w, "tess")
  if (w$jd > SKYBOT_LAST_GOOD_JD && !file.exists(path)) {
    sb_note[i] <- "beyond the SkyBoT TESS span (not requested)"
    next
  }
  if (!file.exists(path) && ab_budget_exhausted(b_sb)) {
    sb_note[i] <- "SkyBoT budget spent"
    next
  }
  url <- sb_request_url(w$jd, w$ra, w$dec, radius = 300, observer = "@tess")
  fr <- sb_fetch_cached(url, path, fetch_sb, waits = c(5, 15), accept = function(b) isTRUE(sb_parse_response(b)$ok))
  if (fr$ok) sb_body[[i]] <- fr$body else sb_note[i] <- fr$note
  if (k %% 50L == 0L) msg("window ", k, " of ", length(proc_order), "; SkyBoT requests ", ab_budget_used(b_sb), " of ", SB_CAP)
}
sb_ok <- !vapply(sb_body, is.null, logical(1))
t_a <- proc.time()[["elapsed"]] - t_a
msg("SkyBoT answered ", sum(sb_ok), " of ", sum(win$usable), " usable windows; requests this run ", ab_budget_used(b_sb) - sb_used0)

# ---- stage B: JPL for the windows SkyBoT did not answer ------------------------------------------------------
t_b <- proc.time()[["elapsed"]]
jp_body <- vector("list", nrow(win))
jp_note <- character(nrow(win))
need <- which(win$usable & !sb_ok)
horizons_ok <- FALSE
vec <- NULL
if (length(need) > 0L) {
  tdb <- win$mid_btjd + 2457000
  span <- c(floor(min(tdb[need])) - 1, ceiling(max(tdb[need])) + 1)
  covers <- function(v) !is.null(v) && min(v$jd) <= span[1] && max(v$jd) >= span[2]
  old_path <- file.path(cache_old, "jpl", "horizons_tess_vectors.json")
  parsed <- function(path) if (file.exists(path)) {
    r <- jpl_parse_vectors(paste(readLines(path, warn = FALSE, encoding = "UTF-8"), collapse = "\n"))
    if (r$ok) r$table else NULL
  } else NULL
  vec <- parsed(old_path)
  if (!covers(vec)) {
    hor_path <- file.path(cache_a2, "jpl", "horizons_tess_vectors.json")
    hf <- sb_fetch_cached(jpl_horizons_url(span[1], span[2]), hor_path, fetch_jpl, waits = c(5, 15),
                          accept = function(b) isTRUE(jpl_parse_vectors(b)$ok))
    vec <- if (hf$ok) jpl_parse_vectors(hf$body)$table else NULL
  }
  horizons_ok <- covers(vec)
  msg("stage B: JPL for ", length(need), " windows; Horizons table covers the span: ", horizons_ok)
  for (k in seq_along(proc_order)) {
    i <- proc_order[k]
    if (k %% 50L == 0L) msg("stage B, window ", k, " of ", length(proc_order), "; JPL requests ", ab_budget_used(b_jpl), " of ", JPL_CAP)
    if (!(i %in% need)) next
    w <- win[i, ]
    if (!horizons_ok) {
      jp_note[i] <- "no TESS state from Horizons"
      next
    }
    path <- win_path(w, "jpl")
    if (!file.exists(path) && ab_budget_exhausted(b_jpl)) {
      jp_note[i] <- "JPL budget spent"
      next
    }
    state <- jpl_state_at(vec, w$mid_btjd + 2457000)[1, ]
    fr <- sb_fetch_cached(jpl_ident_url(w$jd, w$ra, w$dec, state), path, fetch_jpl, waits = 5,
                          accept = function(b) isTRUE(jpl_parse_ident(b)$ok))
    if (fr$ok) jp_body[[i]] <- fr$body else jp_note[i] <- fr$note
  }
}
jp_ok <- !vapply(jp_body, is.null, logical(1))
t_b <- proc.time()[["elapsed"]] - t_b
msg("JPL answered ", sum(jp_ok), " of ", length(need), "; requests this run ", ab_budget_used(b_jpl) - jpl_used0)

# ---- scoring ---------------------------------------------------------------------------------------------------
t_c <- proc.time()[["elapsed"]]
objects_of <- function(i) {
  if (sb_ok[i]) list(service = "skybot", objects = sb_parse_response(sb_body[[i]])$objects)
  else if (jp_ok[i]) list(service = "jpl", objects = jpl_parse_ident(jp_body[[i]])$objects)
  else NULL
}
score <- function(o, w, snr) {
  if (is.null(o) || nrow(o$objects) == 0L) return(tibble::tibble(dist_arcsec = numeric(), vmag = numeric(), name = character(), v_lim = numeric(), hit = logical()))
  m <- if (o$service == "skybot") {
    ab_window_match(o$objects, w$ra, w$dec, w$duration, w$tessmag, w$sigma, BIN_MIN, snr)
  } else {
    vl <- ab_object_limits(o$objects, w$tessmag, w$sigma, w$duration, BIN_MIN, snr)
    jpl_window_match(o$objects, w$ra, w$dec, w$duration / 2 * 24, vl, 42)
  }
  m$hit <- m$hit %in% TRUE
  m[, c("dist_arcsec", "vmag", "name", "v_lim", "hit")]
}
res <- dplyr::bind_rows(lapply(seq_len(nrow(win)), function(i) {
  w <- win[i, ]
  o <- objects_of(i)
  s <- score(o, w, S_RULE)
  s95 <- score(o, w, S_CCD)
  s500 <- score(o, w, S_TAIL)
  best <- s[s$hit, ]
  best <- best[which.min(best$dist_arcsec), ]
  tibble::tibble(service = if (is.null(o)) NA_character_ else o$service, query_ok = !is.null(o),
                 n_hit = if (is.null(o)) NA_integer_ else sum(s$hit), n_hit_ccd_q99 = if (is.null(o)) NA_integer_ else sum(s95$hit),
                 n_hit_500 = if (is.null(o)) NA_integer_ else sum(s500$hit),
                 n_objects_in_cone = if (is.null(o)) NA_integer_ else nrow(o$objects),
                 best_name = if (nrow(best)) best$name else NA_character_, best_vmag = if (nrow(best)) best$vmag else NA_real_,
                 best_v_lim = if (nrow(best)) best$v_lim else NA_real_,
                 note = if (!w$usable) "star not read or not reproduced" else if (!is.null(o)) "" else paste(sb_note[i], jp_note[i]))
}))
comb <- dplyr::bind_cols(win, res)
comb$hit <- ifelse(comb$query_ok, comb$n_hit > 0L, NA)
comb$hit_ccd_q99 <- ifelse(comb$query_ok, comb$n_hit_ccd_q99 > 0L, NA)
comb$hit_500 <- ifelse(comb$query_ok, comb$n_hit_500 > 0L, NA)
wr(comb, "windows")

cnt_of <- function(d, hitcol = "hit") {
  d |>
    dplyr::group_by(condition) |>
    dplyr::summarise(n_requests = dplyr::n(), n_failed = sum(!query_ok), n_hit = sum(.data[[hitcol]], na.rm = TRUE), .groups = "drop")
}
cnt <- cnt_of(comb)
gate_top <- sum(st$usable & st$cohort == "TOP")
gate_ctrl <- sum(st$usable & st$cohort == "CTRL")
gate_ok <- gate_top >= 95 && gate_ctrl >= 190
dec <- ab_decide(cnt)
if (!gate_ok) dec$verdict <- "INDETERMINATE (service)"
dec$gate_top_read <- gate_top
dec$gate_ctrl_read <- gate_ctrl
print(as.data.frame(cnt))
print(as.data.frame(dec))
wr(cnt, "counts")
wr(dec, "decision")
sec_dec <- lapply(c(hit_ccd_q99 = "hit_ccd_q99", hit_500 = "hit_500"), function(h) ab_decide(cnt_of(comb, h)))
wr(dplyr::bind_rows(lapply(names(sec_dec), function(n) dplyr::mutate(sec_dec[[n]], snr_used = if (n == "hit_500") S_TAIL else S_CCD))), "decision_secondary")

by_service <- comb |>
  dplyr::filter(query_ok) |>
  dplyr::group_by(condition, service) |>
  dplyr::summarise(n = dplyr::n(), hits = sum(hit), share = mean(hit), .groups = "drop")
print(as.data.frame(by_service))
wr(by_service, "by_service")

tw <- comb[comb$condition == "TOP" & comb$query_ok, ]
hits_top <- tw[tw$hit %in% TRUE, ]
sec <- list()
add <- function(metric, value) sec[[length(sec) + 1L]] <<- tibble::tibble(metric = metric, value = as.character(value))
add("rule SNR S (main flipped_q99)", S_RULE)
add("TOP2 windows answered / failed", paste(nrow(tw), sum(comb$condition == "TOP" & !comb$query_ok), sep = " / "))
add("TOP2 hits", nrow(hits_top))
add("TOP2 ranks", paste(min(top$rank), max(top$rank), sep = " to "))
add("matched V median / min / max (TOP2)", if (nrow(hits_top)) paste(stats::median(hits_top$best_vmag), min(hits_top$best_vmag), max(hits_top$best_vmag), sep = " / ") else NA)
add("derived limit median / min / max (all usable windows)", paste(stats::median(ab_limit_vmag(win$tessmag[win$usable], win$sigma[win$usable],
    win$duration[win$usable] / (BIN_MIN / 1440), S_RULE)), min(ab_limit_vmag(win$tessmag[win$usable], win$sigma[win$usable], win$duration[win$usable] / (BIN_MIN / 1440), S_RULE)),
    max(ab_limit_vmag(win$tessmag[win$usable], win$sigma[win$usable], win$duration[win$usable] / (BIN_MIN / 1440), S_RULE)), sep = " / "))
add("distinct objects matched (TOP2)", dplyr::n_distinct(hits_top$best_name))
if (nrow(hits_top)) {
  po <- sort(table(hits_top$best_name), decreasing = TRUE)
  add("TOP2 stars per most frequent objects", paste(names(po)[1:min(8, length(po))], po[1:min(8, length(po))], sep = ":", collapse = "; "))
}
add("windows answered by SkyBoT / JPL / neither (usable)", paste(sum(comb$service %in% "skybot"), sum(comb$service %in% "jpl"), sum(comb$usable & !comb$query_ok), sep = " / "))
add("stars not read or not reproduced (TOP2 / CTRL2)", paste(sum(!st$usable & st$cohort == "TOP"), sum(!st$usable & st$cohort == "CTRL"), sep = " / "))
sec <- dplyr::bind_rows(sec)
print(as.data.frame(sec))
wr(sec, "secondary")

# ---- post hoc: the first windows, from the Amendment 1 cache, no request ------------------------------------------
first <- utils::read.csv("plans/flipped_tail_stars.csv", stringsAsFactors = FALSE)
first <- first[first$read_ok %in% TRUE & first$reproduced %in% TRUE & is.finite(first$dom_time) & is.finite(first$flip_duration), ]
f_top <- first[first$cohort == "TOP", ]
f_top <- f_top[order(-f_top$stored_flipped_snr, f_top$tic_id), ]
f_top$rank <- seq_len(nrow(f_top))
f_ctrl <- first[first$cohort == "CTRL", ]
f_ctrl$rank <- NA_integer_
mk1 <- function(d, cond, shift_days) {
  tibble::tibble(condition = cond, tic_id = d$tic_id, rank = d$rank, ra = d$ra, dec = d$dec, tessmag = d$tessmag,
                 sigma = d$err_ratio * d$noise_ppm * 1e-6, duration = d$flip_duration, mid_btjd = d$dom_time + shift_days)
}
old <- dplyr::bind_rows(mk1(f_top, "TOP", 0), mk1(f_ctrl, "CTRL", 0), mk1(f_top, "SHIFT", ifelse(f_top$rank %% 2L == 1L, -SHIFT_DAYS, SHIFT_DAYS)))
old$jd <- sb_btjd_to_jd(old$mid_btjd)
old_comb <- utils::read.csv("plans/flipped_tail_asteroids_combined_windows.csv", stringsAsFactors = FALSE)
old$service <- vapply(seq_len(nrow(old)), function(i) {
  j <- which(old_comb$condition == old$condition[i] & old_comb$tic_id == old$tic_id[i])
  if (length(j) == 1L) as.character(old_comb$service[j]) else NA_character_
}, character(1))
old_res <- dplyr::bind_rows(lapply(seq_len(nrow(old)), function(i) {
  w <- old[i, ]
  svc <- w$service
  path <- if (is.na(svc)) NA_character_ else file.path(cache_old, if (svc == "skybot") "tess" else "jpl",
                                                       sprintf("%s_%.0f_%s.json", tolower(w$condition), w$tic_id, format(w$jd, nsmall = 5, trim = TRUE)))
  if (is.na(path) || !file.exists(path)) return(tibble::tibble(query_ok = FALSE, hit = NA))
  body <- if (file.size(path) == 0L) "" else paste(readLines(path, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  o <- if (svc == "skybot") list(service = "skybot", objects = sb_parse_response(body)$objects) else list(service = "jpl", objects = jpl_parse_ident(body)$objects)
  tibble::tibble(query_ok = TRUE, hit = any(score(o, w, S_RULE)$hit))
}))
old <- dplyr::bind_cols(old, old_res)
cnt_old <- cnt_of(old)
dec_old <- ab_decide(cnt_old)
dec_old$label <- "post hoc, not confirmatory (the first 100 + 200 + 100 windows, limit applied after their results were seen)"
print(as.data.frame(cnt_old))
print(as.data.frame(dec_old))
wr(dplyr::mutate(cnt_old, label = "post hoc, not confirmatory"), "posthoc_counts")
wr(dec_old, "posthoc_decision")
t_c <- proc.time()[["elapsed"]] - t_c

# ---- budget and run log -----------------------------------------------------------------------------------------
budget <- tibble::tibble(service = c("SkyBoT", "JPL (with Horizons)"), cap = c(SB_CAP, JPL_CAP),
                         used_at_start_of_this_run = c(sb_used0, jpl_used0),
                         used_in_total = c(ab_budget_used(b_sb), ab_budget_used(b_jpl)),
                         exhausted = c(ab_budget_exhausted(b_sb), ab_budget_exhausted(b_jpl)))
print(as.data.frame(budget))
wr(budget, "budget")
dir_size <- function(d) sum(file.size(list.files(file.path(cache_a2, d), full.names = TRUE)))
append_run_log(dplyr::bind_rows(
  run_log_row("flipped-a2", run_label, "skybot_requests", ab_budget_used(b_sb) - sb_used0, 1L, t_a, bytes_out = dir_size("tess"),
              timestamp_utc = now_utc(), git_sha = git_sha),
  run_log_row("flipped-a2", run_label, "jpl_requests", ab_budget_used(b_jpl) - jpl_used0, 1L, t_b, bytes_out = dir_size("jpl"),
              timestamp_utc = now_utc(), git_sha = git_sha),
  run_log_row("flipped-a2", run_label, "score", nrow(win) + nrow(old), 1L, t_c, bytes_out = file.size("plans/flipped_tail_a2_windows.csv"),
              timestamp_utc = now_utc(), git_sha = git_sha)), CONFIG$run_log_csv, CONFIG$data_dir)
cat("VERDICT (Amendment 2, confirmatory):", dec$verdict, "\n")
quit(status = if (startsWith(dec$verdict, "INDETERMINATE")) 3L else 0L)
