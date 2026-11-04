# Do known minor planets cross the top flipped stars? (plans/0022-flipped-tail.md, Amendment 1, H7.)
# The hypothesis, requests, match rule and decision rule were committed before this ran; the logic is
# R/skybot.R (tested). Reads plans/flipped_tail_stars.csv (committed) and queries the IMCCE SkyBoT cone
# search, one request per window, at most 1 per second, every response cached in data/ephemeris/
# (gitignored; a cached request is never repeated), at most 450 requests including retries.
# Writes plans/flipped_tail_asteroids_*.csv.
#
# Usage: Rscript --vanilla scripts/check_flipped_asteroids.R
# Exit: 0 done (verdict in plans/flipped_tail_asteroids_summary.csv), 3 INDETERMINATE.
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
suppressMessages(library(dplyr))
msg <- function(...) message("PROGRESS: ", ...)
wr <- function(df, name) {
  utils::write.csv(df, file.path("plans", paste0("flipped_tail_asteroids_", name, ".csv")), row.names = FALSE, na = "")
}

MATCH_RADIUS <- 42 # arcsec (2 TESS pixels)
CONE_RADIUS <- 300 # arcsec
SHIFT_DAYS <- 2
MAX_REQUESTS <- 400L # this process; the plan's cap is 450 in all; earlier attempts (a parser that did not match the real response, then a stopped run) used part of it and their successes are in the cache
cache_root <- file.path("data", "ephemeris")

# ---- windows (from the committed table only) ------------------------------------------------------
st <- utils::read.csv("plans/flipped_tail_stars.csv", stringsAsFactors = FALSE)
st <- st[st$read_ok %in% TRUE & st$reproduced %in% TRUE & is.finite(st$dom_time) & is.finite(st$flip_duration), ]
top <- st[st$cohort == "TOP", ]
top <- top[order(-top$stored_flipped_snr, top$tic_id), ]
top$rank <- seq_len(nrow(top))
ctrl <- st[st$cohort == "CTRL", ]
ctrl$rank <- NA_integer_
mk <- function(d, cond, shift_days) {
  tibble::tibble(condition = cond, tic_id = d$tic_id, rank = d$rank, ra = d$ra, dec = d$dec, tessmag = d$tessmag,
                 flip_depth = d$flip_depth, duration = d$flip_duration, mid_btjd = d$dom_time + shift_days,
                 shift_days = shift_days)
}
win <- dplyr::bind_rows(
  mk(top, "TOP", 0),
  mk(ctrl, "CTRL", 0),
  mk(top, "SHIFT", ifelse(top$rank %% 2L == 1L, -SHIFT_DAYS, SHIFT_DAYS))
)
win$jd <- sb_btjd_to_jd(win$mid_btjd)
win$v_lim <- sb_v_limit(win$tessmag, win$flip_depth)
msg(nrow(win), " windows: ", paste(names(table(win$condition)), table(win$condition), collapse = ", "))

# ---- the requests ---------------------------------------------------------------------------------
n_http <- 0L
last_t <- 0
fetch_polite <- function(url) {
  if (n_http >= MAX_REQUESTS) stop("request cap reached")
  gap <- proc.time()[["elapsed"]] - last_t
  if (gap < 1) Sys.sleep(1 - gap)
  n_http <<- n_http + 1L
  on.exit(last_t <<- proc.time()[["elapsed"]], add = TRUE)
  sb_default_fetch(url)
}
accept <- function(b) isTRUE(sb_parse_response(b)$ok)

run_window <- function(i, observer, cone, waits = c(5, 15)) {
  w <- win[i, ]
  url <- sb_request_url(w$jd, w$ra, w$dec, radius = cone, observer = observer)
  path <- file.path(cache_root, if (observer == "@tess") "tess" else "geo",
                    sprintf("%s_%.0f_%s.json", tolower(w$condition), w$tic_id, format(w$jd, nsmall = 5, trim = TRUE)))
  fr <- sb_fetch_cached(url, path, fetch_polite, waits = waits, accept = accept)
  if (!fr$ok) msg("window ", i, " failed after ", fr$attempts, " attempts: ", fr$note)
  base <- tibble::tibble(win_ix = i, url = url, query_ok = fr$ok, status = fr$status, attempts = fr$attempts,
                         from_cache = fr$from_cache, note = fr$note)
  if (!fr$ok) {
    return(list(row = dplyr::mutate(base, n_objects = NA_integer_, n_near = NA_integer_, n_hit = NA_integer_,
                                    n_hit21 = NA_integer_), objects = NULL))
  }
  ob <- sb_window_match(sb_parse_response(fr$body)$objects, w$ra, w$dec, w$duration / 2 * 24, w$v_lim, MATCH_RADIUS)
  ob$hit21 <- ob$dist_arcsec <= 21 & is.finite(ob$vmag) & ob$vmag <= w$v_lim
  ob$hit42_err <- ob$hit & is.finite(ob$err_arcsec) & ob$err_arcsec <= 42
  list(row = dplyr::mutate(base, n_objects = nrow(ob), n_near = sum(ob$near), n_hit = sum(ob$hit), n_hit21 = sum(ob$hit21)),
       objects = if (nrow(ob) > 0L) dplyr::mutate(ob, win_ix = i) else NULL)
}

# the first 20 requests decide the observer (plan: fallback when more than half of them fail)
observer <- "@tess"
cone <- CONE_RADIUS
radius_used <- MATCH_RADIUS
msg("probe: the first 20 requests with observer @tess")
res <- vector("list", nrow(win))
# one attempt each: an explicit service error ("epoch not spanned") is an answer, not a transient failure
for (i in 1:20) res[[i]] <- run_window(i, observer, cone, waits = numeric())
n_probe_fail <- sum(!vapply(res[1:20], function(r) r$row$query_ok, logical(1)))
msg("probe failures: ", n_probe_fail, " of 20; http requests so far: ", n_http)
wr(tibble::tibble(win_ix = 1:20, observer = "@tess", query_ok = vapply(res[1:20], function(r) r$row$query_ok, logical(1)),
                  note = vapply(res[1:20], function(r) r$row$note, character(1))), "probe")
if (n_probe_fail > 10L) {
  msg("FALLBACK: geocentre observer, match radius 600 arcsec (plan Amendment 1)")
  observer <- "500"
  radius_used <- 600
  cone <- 900
  MATCH_RADIUS <- radius_used
  res <- vector("list", nrow(win))
  for (i in 1:20) res[[i]] <- run_window(i, observer, cone)
}
t0 <- proc.time()[["elapsed"]]
for (i in 21:nrow(win)) {
  res[[i]] <- run_window(i, observer, cone)
  if (i %% 25L == 0L) msg(i, " of ", nrow(win), " windows (", round(proc.time()[["elapsed"]] - t0), " s; http ", n_http, ")")
}
rows <- dplyr::bind_rows(lapply(res, `[[`, "row"))
objs <- dplyr::bind_rows(lapply(res, `[[`, "objects"))
msg("done: http requests ", n_http, " (cap ", MAX_REQUESTS, ")")

# ---- per window table -----------------------------------------------------------------------------
best <- if (nrow(objs) > 0L) {
  objs |>
    dplyr::filter(hit) |>
    dplyr::arrange(win_ix, dist_arcsec) |>
    dplyr::group_by(win_ix) |>
    dplyr::slice(1L) |>
    dplyr::ungroup() |>
    dplyr::transmute(win_ix, best_num = num, best_name = name, best_vmag = vmag, best_dist_arcsec = dist_arcsec,
                     best_err_arcsec = err_arcsec, best_class = class)
} else {
  tibble::tibble(win_ix = integer(), best_num = character(), best_name = character(), best_vmag = numeric(),
                 best_dist_arcsec = numeric(), best_err_arcsec = numeric(), best_class = character())
}
wt <- win |>
  dplyr::mutate(win_ix = dplyr::row_number()) |>
  dplyr::left_join(rows, by = "win_ix") |>
  dplyr::left_join(best, by = "win_ix") |>
  dplyr::mutate(hit = n_hit > 0L, observer = observer, match_radius_arcsec = radius_used,
                v_pred = tessmag - 2.5 * log10(pmax(flip_depth, .Machine$double.xmin)))
wt$hit[!wt$query_ok] <- NA
wr(dplyr::select(wt, -url), "windows")
if (nrow(objs) > 0L) {
  wr(dplyr::left_join(objs, dplyr::select(wt, win_ix, condition, tic_id), by = "win_ix"), "objects")
}
wr(dplyr::select(wt, win_ix, condition, tic_id, url, query_ok, status, attempts, from_cache, note), "requests")

# ---- the rule ---------------------------------------------------------------------------------------
counts <- wt |>
  dplyr::group_by(condition) |>
  dplyr::summarise(n_requests = dplyr::n(), n_failed = sum(!query_ok), n_hit = sum(hit, na.rm = TRUE),
                   n_hit21 = sum(n_hit21 > 0L, na.rm = TRUE), n_hit_err42 = NA_integer_, .groups = "drop")
if (nrow(objs) > 0L) {
  e42 <- objs |> dplyr::filter(hit42_err) |> dplyr::distinct(win_ix) |> dplyr::left_join(dplyr::select(wt, win_ix, condition), by = "win_ix")
  counts$n_hit_err42 <- vapply(counts$condition, function(cn) sum(e42$condition == cn), numeric(1))
} else {
  counts$n_hit_err42 <- 0
}
dec <- sb_decide(counts)
print(as.data.frame(counts))
print(as.data.frame(dec))
wr(dplyr::bind_cols(counts[match(c("TOP", "CTRL", "SHIFT"), counts$condition), ], tibble::tibble(observer = observer,
   match_radius_arcsec = radius_used, http_requests = n_http)), "counts")
wr(dec, "decision")

# ---- secondary (reported, not in the rule) ----------------------------------------------------------
tw <- wt[wt$condition == "TOP" & wt$query_ok, ]
sec <- list()
add <- function(metric, value) sec[[length(sec) + 1L]] <<- tibble::tibble(metric = metric, value = as.character(value))
hits_top <- tw[tw$hit %in% TRUE, ]
add("TOP hit windows", nrow(hits_top))
add("matched VMag median (TOP)", if (nrow(hits_top) > 0L) stats::median(hits_top$best_vmag) else NA)
add("matched VMag min (TOP)", if (nrow(hits_top) > 0L) min(hits_top$best_vmag) else NA)
add("matched VMag max (TOP)", if (nrow(hits_top) > 0L) max(hits_top$best_vmag) else NA)
add("share of TOP matches with VMag <= v_pred + 2", if (nrow(hits_top) > 0L) mean(hits_top$best_vmag <= hits_top$v_pred + 2) else NA)
add("median of matched V minus v_pred (TOP)", if (nrow(hits_top) > 0L) stats::median(hits_top$best_vmag - hits_top$v_pred) else NA)
add("distinct objects matched (TOP, best match per star)", dplyr::n_distinct(hits_top$best_name))
if (nrow(hits_top) > 0L) {
  per_obj <- sort(table(hits_top$best_name), decreasing = TRUE)
  add("TOP stars explained by the most frequent objects", paste(names(per_obj)[1:min(8, length(per_obj))], per_obj[1:min(8, length(per_obj))], sep = ":", collapse = "; "))
}
# the four post hoc track groups (declination stripes, as ft_track_fit() groups them)
tt <- tw[order(tw$dec), ]
tt$group <- cumsum(c(TRUE, diff(tt$dec) > 0.15))
trk <- utils::read.csv("plans/flipped_tail_posthoc_tracks.csv", stringsAsFactors = FALSE)
trk <- trk[trk$cohort == "TOP" & trk$r_squared > 0.9, ]
tt$on_track <- tt$group %in% trk$group
add("TOP stars on the post hoc tracks / off", paste(sum(tt$on_track), sum(!tt$on_track), sep = " / "))
add("hit share on the post hoc tracks", mean(tt$hit[tt$on_track] %in% TRUE))
add("hit share off the post hoc tracks", mean(tt$hit[!tt$on_track] %in% TRUE))
for (g in sort(unique(tt$group[tt$on_track]))) {
  s <- tt[tt$group == g, ]
  nm <- sort(table(s$best_name[s$hit %in% TRUE]), decreasing = TRUE)
  add(sprintf("track group %d: stars / hit share / most frequent object (stars)", g),
      sprintf("%d / %.2f / %s (%d)", nrow(s), mean(s$hit %in% TRUE), if (length(nm)) names(nm)[1] else "none", if (length(nm)) nm[[1]] else 0L))
}
add("windows answered / failed", paste(sum(wt$query_ok), sum(!wt$query_ok), sep = " / "))
add("observer used", observer)
add("http requests made (cap 450)", n_http)
add("requests answered from cache", sum(wt$from_cache, na.rm = TRUE))
sec <- dplyr::bind_rows(sec)
print(as.data.frame(sec))
wr(sec, "secondary")
cat("VERDICT:", dec$verdict, "\n")
quit(status = if (startsWith(dec$verdict, "INDETERMINATE")) 3L else 0L)
