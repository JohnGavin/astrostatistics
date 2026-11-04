# H7, second stage (plans/0022-flipped-tail.md, Amendment 1b, committed before any JPL request).
# Windows with no SkyBoT answer (the service's TESS ephemeris ends inside the data) are answered by JPL:
# Horizons for the geocentric state of TESS, then the small-body identification API (sb_ident) with that
# state as the observer. The match rule is unchanged (R/skybot.R, R/jpl.R). Cached responses are reused:
# nothing already answered is requested again. Writes plans/flipped_tail_asteroids_combined_*.csv.
#
# Usage: Rscript --vanilla scripts/check_flipped_asteroids_jpl.R
# Exit: 0 done (verdicts in plans/flipped_tail_asteroids_combined_decision.csv), 3 INDETERMINATE.
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
suppressMessages(library(dplyr))
msg <- function(...) message("PROGRESS: ", ...)
wr <- function(df, name) {
  utils::write.csv(df, file.path("plans", paste0("flipped_tail_asteroids_combined_", name, ".csv")), row.names = FALSE, na = "")
}

MATCH_RADIUS <- 42
SKYBOT_LAST_GOOD_JD <- 2461036.5 # beyond this the same fixed position gave "not spanned" in every repeat (plan 1b)
JPL_CAP <- 250L
GATE_N <- 30L
GATE_MIN_AGREE <- 26L
cache_sb <- file.path("data", "ephemeris", "tess")
cache_jpl <- file.path("data", "ephemeris", "jpl")

# ---- windows: identical to scripts/check_flipped_asteroids.R -------------------------------------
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
win <- dplyr::bind_rows(mk(top, "TOP", 0), mk(ctrl, "CTRL", 0), mk(top, "SHIFT", ifelse(top$rank %% 2L == 1L, -2, 2)))
win$win_ix <- seq_len(nrow(win))
win$jd <- sb_btjd_to_jd(win$mid_btjd)
win$v_lim <- sb_v_limit(win$tessmag, win$flip_depth)

# ---- stage A: SkyBoT, from the cache; one extra attempt for a failed window inside the span ----------
n_sb_http <- 0L
last_t <- 0
fetch_polite <- function(url) {
  gap <- proc.time()[["elapsed"]] - last_t
  if (gap < 1) Sys.sleep(1 - gap)
  on.exit(last_t <<- proc.time()[["elapsed"]], add = TRUE)
  sb_default_fetch(url)
}
sb_path <- function(w) file.path(cache_sb, sprintf("%s_%.0f_%s.json", tolower(w$condition), w$tic_id, format(w$jd, nsmall = 5, trim = TRUE)))
sb_one <- function(i) {
  w <- win[i, ]
  path <- sb_path(w)
  cached <- file.exists(path)
  if (!cached && w$jd <= SKYBOT_LAST_GOOD_JD) {
    url <- sb_request_url(w$jd, w$ra, w$dec, radius = 300, observer = "@tess")
    n_sb_http <<- n_sb_http + 1L
    fr <- sb_fetch_cached(url, path, fetch_polite, waits = numeric(), accept = function(b) isTRUE(sb_parse_response(b)$ok))
  } else if (cached) {
    fr <- sb_fetch_cached("", path, function(u) stop("no network"))
  } else {
    return(list(ok = FALSE, objects = NULL, note = "beyond the SkyBoT TESS span (not requested again)"))
  }
  if (!fr$ok) return(list(ok = FALSE, objects = NULL, note = fr$note))
  ob <- sb_window_match(sb_parse_response(fr$body)$objects, w$ra, w$dec, w$duration / 2 * 24, w$v_lim, MATCH_RADIUS)
  list(ok = TRUE, objects = ob, note = "")
}
msg("stage A: SkyBoT, ", nrow(win), " windows (cache first)")
sb <- lapply(seq_len(nrow(win)), sb_one)
sb_ok <- vapply(sb, function(r) r$ok, logical(1))
msg("SkyBoT answered ", sum(sb_ok), " of ", nrow(win), "; extra requests ", n_sb_http)

# ---- stage B: Horizons state of TESS, one request --------------------------------------------------
gate_ix <- head(which(win$condition == "TOP" & sb_ok), GATE_N)
need <- which(!sb_ok)
use <- sort(unique(c(gate_ix, need)))
tdb <- win$mid_btjd + 2457000
span <- c(floor(min(tdb[use])) - 1, ceiling(max(tdb[use])) + 1)
hor_path <- file.path(cache_jpl, "horizons_tess_vectors.json")
msg("stage B: Horizons vectors of TESS, JD ", span[1], " to ", span[2])
n_jpl_http <- 0L
fetch_jpl <- function(url) {
  if (n_jpl_http >= JPL_CAP) stop("JPL request cap reached")
  gap <- proc.time()[["elapsed"]] - last_t
  if (gap < 1) Sys.sleep(1 - gap)
  n_jpl_http <<- n_jpl_http + 1L
  on.exit(last_t <<- proc.time()[["elapsed"]], add = TRUE)
  sb_default_fetch(url)
}
hf <- sb_fetch_cached(jpl_horizons_url(span[1], span[2]), hor_path, fetch_jpl, waits = c(5, 15),
                      accept = function(b) isTRUE(jpl_parse_vectors(b)$ok))
horizons_ok <- hf$ok
vec <- if (horizons_ok) jpl_parse_vectors(hf$body)$table else NULL
if (horizons_ok && (min(vec$jd) > span[1] || max(vec$jd) < span[2])) horizons_ok <- FALSE
msg("Horizons ok: ", horizons_ok, "; rows ", if (horizons_ok) nrow(vec) else 0)

# ---- stage C: sb_ident for the gate windows and the windows SkyBoT could not answer -------------------
jpl_one <- function(i) {
  w <- win[i, ]
  if (!horizons_ok) return(list(ok = FALSE, objects = NULL, note = "no TESS state from Horizons"))
  state <- jpl_state_at(vec, w$mid_btjd + 2457000)[1, ]
  url <- jpl_ident_url(w$jd, w$ra, w$dec, state)
  path <- file.path(cache_jpl, sprintf("%s_%.0f_%s.json", tolower(w$condition), w$tic_id, format(w$jd, nsmall = 5, trim = TRUE)))
  fr <- sb_fetch_cached(url, path, fetch_jpl, waits = 5, accept = function(b) isTRUE(jpl_parse_ident(b)$ok))
  if (!fr$ok) return(list(ok = FALSE, objects = NULL, note = fr$note))
  ob <- jpl_window_match(jpl_parse_ident(fr$body)$objects, w$ra, w$dec, w$duration / 2 * 24, w$v_lim, MATCH_RADIUS)
  list(ok = TRUE, objects = ob, note = "")
}
msg("stage C: sb_ident for ", length(use), " windows (", length(gate_ix), " gate + ", length(need), " not answered by SkyBoT)")
jp <- vector("list", nrow(win))
for (k in seq_along(use)) {
  jp[[use[k]]] <- jpl_one(use[k])
  if (k %% 25L == 0L) msg(k, " of ", length(use), " (JPL http ", n_jpl_http, ")")
}
jp_ok <- vapply(jp, function(r) !is.null(r) && r$ok, logical(1))
msg("JPL answered ", sum(jp_ok[use]), " of ", length(use), "; JPL http requests ", n_jpl_http)

# ---- the agreement gate ---------------------------------------------------------------------------------
nhit <- function(r) if (is.null(r$objects) || nrow(r$objects) == 0L) 0L else sum(r$objects$hit)
gate <- tibble::tibble(win_ix = gate_ix, tic_id = win$tic_id[gate_ix],
                       skybot_hit = vapply(sb[gate_ix], function(r) nhit(r) > 0L, logical(1)),
                       jpl_answered = jp_ok[gate_ix],
                       jpl_hit = vapply(jp[gate_ix], function(r) !is.null(r) && r$ok && nhit(r) > 0L, logical(1)))
gate$agree <- gate$jpl_answered & gate$skybot_hit == gate$jpl_hit
n_agree <- sum(gate$agree)
gate_pass <- length(gate_ix) == GATE_N && n_agree >= GATE_MIN_AGREE
print(as.data.frame(gate))
msg("gate: ", n_agree, " of ", length(gate_ix), " agree (need ", GATE_MIN_AGREE, "); gate_pass ", gate_pass)
wr(gate, "gate")

# ---- the combined window table ----------------------------------------------------------------------
pick_best <- function(r) {
  if (is.null(r$objects) || nrow(r$objects) == 0L || !any(r$objects$hit)) return(tibble::tibble(best_name = NA_character_, best_vmag = NA_real_, best_dist = NA_real_))
  o <- r$objects[r$objects$hit, ]
  o <- o[which.min(o$dist_arcsec), ]
  tibble::tibble(best_name = o$name, best_vmag = o$vmag, best_dist = o$dist_arcsec)
}
service <- ifelse(sb_ok, "skybot", ifelse(jp_ok & gate_pass, "jpl", NA_character_))
res_for <- function(i) if (identical(service[i], "skybot")) sb[[i]] else if (identical(service[i], "jpl")) jp[[i]] else NULL
comb <- dplyr::bind_rows(lapply(seq_len(nrow(win)), function(i) {
  r <- res_for(i)
  b <- if (is.null(r)) tibble::tibble(best_name = NA_character_, best_vmag = NA_real_, best_dist = NA_real_) else pick_best(r)
  dplyr::bind_cols(win[i, ], tibble::tibble(service = service[i], query_ok = !is.null(r), n_hit = if (is.null(r)) NA_integer_ else nhit(r),
                                            no_rates = if (!is.null(r) && !is.null(r$objects) && "no_rates" %in% names(r$objects)) sum(r$objects$no_rates) else NA_integer_,
                                            jpl_answered = jp_ok[i], skybot_answered = sb_ok[i]), b)
}))
comb$hit <- ifelse(comb$query_ok, comb$n_hit > 0L, NA)
comb$late <- !sb_ok
wr(comb, "windows")

cnt <- function(d) {
  d |>
    dplyr::group_by(condition) |>
    dplyr::summarise(n_requests = dplyr::n(), n_failed = sum(!query_ok), n_hit = sum(hit, na.rm = TRUE), .groups = "drop")
}
# (a) Amendment 1 as written: SkyBoT only; a window without a SkyBoT answer is a failure
sb_only <- comb
sb_only$query_ok <- sb_ok
sb_only$hit <- ifelse(sb_ok, vapply(sb, nhit, integer(1)) > 0L, NA)
cnt_a <- cnt(sb_only)
dec_a <- sb_decide(cnt_a)
# (b) combined, headline only when the gate passed and failures are at most 10 percent
cnt_b <- cnt(comb)
dec_b <- sb_decide(cnt_b)
if (!gate_pass) dec_b$verdict <- "INDETERMINATE (service)"
print(as.data.frame(cnt_a))
print(as.data.frame(dec_a))
print(as.data.frame(cnt_b))
print(as.data.frame(dec_b))
wr(dplyr::bind_rows(dplyr::mutate(cnt_a, which = "a SkyBoT only (Amendment 1 as written)"),
                    dplyr::mutate(cnt_b, which = "b combined (Amendment 1b)")), "counts")
wr(dplyr::bind_rows(dplyr::mutate(dec_a, which = "a SkyBoT only (Amendment 1 as written)"),
                    dplyr::mutate(dec_b, which = "b combined (Amendment 1b)", gate_pass = gate_pass, gate_agree = n_agree)), "decision")

# ---- split by service, and secondary ------------------------------------------------------------------
split <- comb |>
  dplyr::filter(query_ok) |>
  dplyr::group_by(condition, service) |>
  dplyr::summarise(n = dplyr::n(), hits = sum(hit), share = mean(hit), .groups = "drop")
print(as.data.frame(split))
wr(split, "by_service")
sec <- list()
add <- function(metric, value) sec[[length(sec) + 1L]] <<- tibble::tibble(metric = metric, value = as.character(value))
tw <- comb[comb$condition == "TOP" & comb$query_ok, ]
hits_top <- tw[tw$hit %in% TRUE, ]
add("TOP windows answered / failed", paste(nrow(tw), sum(comb$condition == "TOP" & !comb$query_ok), sep = " / "))
add("TOP hits", nrow(hits_top))
add("matched VMag median (TOP)", if (nrow(hits_top)) stats::median(hits_top$best_vmag) else NA)
add("matched VMag min / max (TOP)", if (nrow(hits_top)) paste(min(hits_top$best_vmag), max(hits_top$best_vmag), sep = " / ") else NA)
vp <- hits_top$tessmag - 2.5 * log10(pmax(hits_top$flip_depth, .Machine$double.xmin))
add("share of TOP matches with VMag <= v_pred + 2", if (nrow(hits_top)) mean(hits_top$best_vmag <= vp + 2) else NA)
add("distinct objects matched (TOP)", dplyr::n_distinct(hits_top$best_name))
if (nrow(hits_top)) {
  po <- sort(table(hits_top$best_name), decreasing = TRUE)
  add("TOP stars per most frequent objects", paste(names(po)[1:min(8, length(po))], po[1:min(8, length(po))], sep = ":", collapse = "; "))
}
tt <- tw[order(tw$dec), ]
tt$group <- cumsum(c(TRUE, diff(tt$dec) > 0.15))
trk <- utils::read.csv("plans/flipped_tail_posthoc_tracks.csv", stringsAsFactors = FALSE)
trk <- trk[trk$cohort == "TOP" & trk$r_squared > 0.9, ]
tt$on_track <- tt$group %in% trk$group
add("TOP stars answered on / off the post hoc tracks", paste(sum(tt$on_track), sum(!tt$on_track), sep = " / "))
add("hit share on the post hoc tracks", mean(tt$hit[tt$on_track] %in% TRUE))
add("hit share off the post hoc tracks", mean(tt$hit[!tt$on_track] %in% TRUE))
for (g in sort(unique(tt$group[tt$on_track]))) {
  s <- tt[tt$group == g, ]
  nm <- sort(table(s$best_name[s$hit %in% TRUE]), decreasing = TRUE)
  add(sprintf("track group %d: stars / hit share / most frequent object (stars)", g),
      sprintf("%d / %.2f / %s (%d)", nrow(s), mean(s$hit %in% TRUE), if (length(nm)) names(nm)[1] else "none", if (length(nm)) nm[[1]] else 0L))
}
add("windows answered by SkyBoT / JPL / neither", paste(sum(comb$service %in% "skybot"), sum(comb$service %in% "jpl"), sum(is.na(comb$service)), sep = " / "))
add("windows answered by JPL that had objects without rates", sum(comb$no_rates > 0, na.rm = TRUE))
add("SkyBoT extra requests in this stage", n_sb_http)
add("JPL http requests (cap 250)", n_jpl_http)
sec <- dplyr::bind_rows(sec)
print(as.data.frame(sec))
wr(sec, "secondary")
cat("VERDICT (a, SkyBoT only):", dec_a$verdict, "\n")
cat("VERDICT (b, combined):", dec_b$verdict, "\n")
quit(status = if (startsWith(dec_b$verdict, "INDETERMINATE")) 3L else 0L)
