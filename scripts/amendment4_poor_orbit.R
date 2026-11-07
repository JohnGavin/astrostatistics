# Amendment 4 of plans/0022-flipped-tail.md: H9, poor-orbit asteroids. Ask SkyBoT again with a looser
# position-error filter (-filter=300 instead of 120, nothing else changed) for the 31 unexplained windows (U_T)
# that SkyBoT answered and for 48 random-star windows (C_T), and count the objects that appear only under the
# looser filter and that pass the match and the magnitude limit of Amendment 2. The rule, the budget and the
# thresholds were committed before this ran (plans/0022-flipped-tail.md, R/flipped_poor_orbit.R).
#
# Requests: SkyBoT only, at most PO_REQUEST_CAP (100) including retries, at most 1 per second, counted in code and
# logged under data/ephemeris/a4/ (gitignored; the log is read back, so a rerun continues the count and never exceeds
# the cap; a cached response is never requested again). No JPL request, no other host.
# Reads the cached Amendment 2 responses under data/ephemeris/a2/tess/ (a copy of the main checkout's cache).
# Writes plans/flipped_tail_a4_*.csv and appends rows to plans/run_log.csv.
#
# Usage: Rscript --vanilla scripts/amendment4_poor_orbit.R           (the real run)
#        Rscript --vanilla scripts/amendment4_poor_orbit.R --dry     (offline: a stub fetch, files under data/ephemeris/a4_dry/;
#                                                                      --inject=U / none / every_third chooses where the stub adds a poor-orbit object)
# Exit: 0 verdict SUPPORTED or REFUTED, 3 INDETERMINATE.
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
suppressMessages(library(dplyr))
DRY <- "--dry" %in% commandArgs(trailingOnly = TRUE)
# dry run only: where the stub adds a poor-orbit object: "every_third" window (default), "U" (only the U_T windows), "none"
DRY_INJECT <- sub("^--inject=", "", grep("^--inject=", commandArgs(trailingOnly = TRUE), value = TRUE))
if (length(DRY_INJECT) != 1L) DRY_INJECT <- "every_third"
msg <- function(...) message("PROGRESS: ", ...)
now_utc <- function() format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
git_sha <- substr(system2("git", c("rev-parse", "HEAD"), stdout = TRUE), 1, 12)
run_label <- paste0("a4-", if (DRY) "dry-" else "", format(Sys.time(), "%Y%m%dT%H%M%S", tz = "UTC"))

BIN_MIN <- CONFIG_CCD_SEARCH$bin_minutes
thr_main <- utils::read.csv("plans/ccd_search_main_threshold.csv", stringsAsFactors = FALSE)
S_RULE <- thr_main$value[thr_main$metric == "flipped_q99"]
cache_old <- file.path("data", "ephemeris", "a2", "tess")
cache_dir <- file.path("data", "ephemeris", if (DRY) "a4_dry" else "a4")
cache_new <- file.path(cache_dir, "tess")
out_dir <- if (DRY) file.path(cache_dir, "out") else "plans"
if (DRY) unlink(cache_dir, recursive = TRUE)
dir.create(cache_new, recursive = TRUE, showWarnings = FALSE)
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
wr <- function(df, name) utils::write.csv(df, file.path(out_dir, paste0("flipped_tail_a4_", name, ".csv")), row.names = FALSE, na = "")
read_body <- function(path) if (file.size(path) == 0L) "" else paste(readLines(path, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
stopifnot(dir.exists(cache_old))

# ---- the windows -----------------------------------------------------------------------------------------------
aw <- utils::read.csv("plans/flipped_tail_a2_windows.csv", stringsAsFactors = FALSE)
u_ids <- fu_unexplained_set(aw)
u_all <- aw[aw$condition == "TOP" & aw$tic_id %in% u_ids, ]
u_t <- u_all[u_all$service %in% "skybot", ]
u_j <- u_all[u_all$service %in% "jpl", ]
c_elig <- aw[aw$condition == "CTRL" & aw$query_ok %in% TRUE & aw$service %in% "skybot", ]
n_top_answered <- sum(aw$condition == "TOP" & aw$query_ok %in% TRUE)
n_top_hits <- sum(aw$condition == "TOP" & aw$query_ok %in% TRUE & aw$hit %in% TRUE)
setup <- tibble::tibble(
  quantity = c("U windows", "U answered by SkyBoT (U_T, requested)", "U answered by JPL (not requested)",
               "CTRL2 windows answered by SkyBoT (eligible)", "TOP2 answered", "TOP2 hits (Amendment 2)", "filter asked", "filter of Amendment 2", "seed of the draw"),
  value = c(nrow(u_all), nrow(u_t), nrow(u_j), nrow(c_elig), n_top_answered, n_top_hits, PO_FILTER, PO_OLD_FILTER, PO_SEED))
print(as.data.frame(setup))
# the counts the plan states; a different table is a different test, so stop
stopifnot(nrow(u_all) == 48L, nrow(u_t) == 31L, nrow(u_j) == 17L, nrow(c_elig) == 83L, n_top_answered == 99L, n_top_hits == 51L,
          PO_REQUEST_PLANNED == nrow(u_t) + PO_N_CONTROL)
c_sel <- c_elig[c_elig$tic_id %in% po_controls(c_elig$tic_id, PO_N_CONTROL, PO_SEED), ]
mk <- function(d, set) {
  d <- d[order(d$tic_id), ]
  tibble::tibble(set = set, condition = d$condition, tic_id = d$tic_id, ra = d$ra, dec = d$dec, tessmag = d$tessmag,
                 sigma = d$sigma, duration = d$duration, mid_btjd = d$mid_btjd, a2_service = d$service)
}
win <- dplyr::bind_rows(mk(u_t, "U_T"), mk(c_sel, "C_T"))
win$jd <- sb_btjd_to_jd(win$mid_btjd)
n <- nrow(win)
find_old <- function(i) {
  f <- list.files(cache_old, pattern = sprintf("^%s_%.0f_.*[.]json$", tolower(win$condition[i]), win$tic_id[i]), full.names = TRUE)
  if (length(f) != 1L) stop("expected one cached Amendment 2 response for window ", i, " (tic ", win$tic_id[i], "), found ", length(f))
  f
}
old_path <- vapply(seq_len(n), find_old, character(1))
new_path <- file.path(cache_new, basename(old_path))
win$frac <- ave(seq_len(n), win$set, FUN = function(i) seq_along(i) / length(i))
proc_order <- order(win$frac, match(win$set, c("U_T", "C_T"))) # interleaved: U_T k, C_T k by position
msg(n, " windows to ask: ", sum(win$set == "U_T"), " U_T and ", sum(win$set == "C_T"), " C_T; planned requests ", PO_REQUEST_PLANNED,
    ", cap ", PO_REQUEST_CAP, if (DRY) " (DRY RUN: stub fetch, no network)" else "")

# ---- the fetch ---------------------------------------------------------------------------------------------------
dry_fetch <- function() {
  # offline stand-in: the cached old response, plus one poor-orbit object at the star for every third window; ~25 percent fail
  set.seed(1)
  hms <- function(deg, h) {
    x <- abs(deg) / h
    a <- floor(x)
    b <- floor((x - a) * 60)
    s <- ((x - a) * 60 - b) * 60
    sprintf("%02d %02d %07.4f", a, b, s)
  }
  function(url) {
    if (stats::runif(1) < 0.25) return(list(status = 500L, body = ""))
    ra <- as.numeric(sub(".*-ra=([^&]+).*", "\\1", url))
    dec <- as.numeric(sub(".*-dec=([^&]+).*", "\\1", url))
    i <- which.min(abs(win$ra - ra) + abs(win$dec - dec))
    old_body <- read_body(old_path[i])
    objs <- if (nzchar(trimws(old_body))) jsonlite::fromJSON(old_body, simplifyVector = FALSE) else list() # an empty body is "no object"
    add <- switch(DRY_INJECT, every_third = i %% 3L == 0L, U = win$set[i] == "U_T", none = FALSE, stop("unknown --inject value"))
    if (add) {
      objs[[length(objs) + 1L]] <- list(Name = paste("Dry poor orbit", i), `RA (hms)` = hms(win$ra[i], 15),
                                        `DEC (dms)` = paste0(if (win$dec[i] < 0) "-" else "+", hms(win$dec[i], 1)),
                                        Class = "MB>Middle", `VMag (mag)` = 12, `Err (arcsec)` = 200, `dRA (arcsec/h)` = 30, `dDEC (arcsec/h)` = 0)
    }
    list(status = 200L, body = as.character(jsonlite::toJSON(objs, auto_unbox = TRUE)))
  }
}
b <- ab_budget(PO_REQUEST_CAP, log = file.path(cache_dir, "skybot_requests.csv"))
used0 <- ab_budget_used(b)
fetch <- ab_budgeted_fetch(if (DRY) dry_fetch() else sb_default_fetch, b, min_gap = if (DRY) 0 else 1,
                           sleep_fn = if (DRY) function(s) NULL else Sys.sleep)
msg("budget at start: ", used0, " of ", PO_REQUEST_CAP)
notes <- character(n)
try_fn <- function(i) {
  if (file.exists(new_path[i])) return("cached")
  url <- sb_request_url(win$jd[i], win$ra[i], win$dec[i], radius = 300, observer = "@tess", filter = PO_FILTER)
  fr <- sb_fetch_cached(url, new_path[i], fetch, waits = numeric(0), accept = function(x) isTRUE(sb_parse_response(x)$ok))
  if (fr$ok) {
    "ok"
  } else {
    notes[i] <<- fr$note
    "fail"
  }
}
t_a <- proc.time()[["elapsed"]]
fp <- po_fetch_passes(n, try_fn, function() ab_budget_exhausted(b), order = proc_order, probe_n = PO_PROBE_N,
                      is_cached = function(i) file.exists(new_path[i]))
t_a <- proc.time()[["elapsed"]] - t_a
used_run <- ab_budget_used(b) - used0
msg("answered ", sum(fp$answered), " of ", n, " windows; requests this run ", used_run, " (total ", ab_budget_used(b), " of ", PO_REQUEST_CAP,
    "); passes ", fp$passes, "; probe failed: ", fp$probe_failed)
if (fp$probe_failed) msg("service messages of the failed probe: ", paste(unique(notes[nzchar(notes)]), collapse = " | "))

# ---- scoring -----------------------------------------------------------------------------------------------------
t_c <- proc.time()[["elapsed"]]
pool_new_err <- numeric()
pool_old_err <- numeric()
rows <- lapply(seq_len(n), function(i) {
  w <- win[i, ]
  base <- tibble::tibble(set = w$set, tic_id = w$tic_id, a2_service = w$a2_service, attempts = fp$attempts[i], answered = fp$answered[i])
  if (!fp$answered[i]) {
    return(dplyr::bind_cols(base, tibble::tibble(n_old = NA_integer_, n_response = NA_integer_, n_new_objects = NA_integer_, n_new_over120 = NA_integer_,
                                                 n_new_near = NA_integer_, n_new_hit = NA_integer_, new_match = NA, superset = NA,
                                                 best_name = NA_character_, best_vmag = NA_real_, best_dist = NA_real_, best_err = NA_real_,
                                                 best_v_lim = NA_real_, note = notes[i])))
  }
  old <- sb_parse_response(read_body(old_path[i]))
  new <- sb_parse_response(read_body(new_path[i]))
  stopifnot(old$ok, new$ok)
  pool_new_err <<- c(pool_new_err, new$objects$err_arcsec)
  pool_old_err <<- c(pool_old_err, old$objects$err_arcsec)
  m <- po_new_match(old$objects, new$objects, w$ra, w$dec, w$duration, w$tessmag, w$sigma, BIN_MIN, S_RULE)
  best <- m[m$new_hit, ]
  best <- best[which.min(best$dist_arcsec), ]
  dplyr::bind_cols(base, tibble::tibble(
    n_old = nrow(old$objects), n_response = nrow(new$objects), n_new_objects = sum(m$is_new), n_new_over120 = sum(m$is_new & m$err_arcsec > PO_OLD_FILTER, na.rm = TRUE),
    n_new_near = sum(m$is_new & m$near %in% TRUE), n_new_hit = sum(m$new_hit), new_match = po_window_flag(m), superset = po_superset(old$objects, new$objects),
    best_name = if (nrow(best)) best$name else NA_character_, best_vmag = if (nrow(best)) best$vmag else NA_real_,
    best_dist = if (nrow(best)) best$dist_arcsec else NA_real_, best_err = if (nrow(best)) best$err_arcsec else NA_real_,
    best_v_lim = if (nrow(best)) best$v_lim else NA_real_, note = ""))
})
res <- dplyr::bind_cols(win[, c("condition", "ra", "dec", "tessmag", "sigma", "duration", "mid_btjd", "jd")], dplyr::bind_rows(rows))
res <- res[, c("set", "condition", "tic_id", "a2_service", "ra", "dec", "tessmag", "sigma", "duration", "mid_btjd", "jd", "attempts", "answered",
               "n_old", "n_response", "n_new_objects", "n_new_over120", "n_new_near", "n_new_hit", "new_match", "superset",
               "best_name", "best_vmag", "best_dist", "best_err", "best_v_lim", "note")]
wr(res, "windows")

cnt <- res |>
  dplyr::group_by(set) |>
  dplyr::summarise(n_asked = dplyr::n(), n_answered = sum(answered), n_failed = sum(!answered), n_new_match = sum(new_match, na.rm = TRUE),
                   n_windows_with_new_object = sum(n_new_objects > 0, na.rm = TRUE), n_new_objects = sum(n_new_objects, na.rm = TRUE),
                   n_new_objects_over120 = sum(n_new_over120, na.rm = TRUE), n_new_near = sum(n_new_near, na.rm = TRUE), .groups = "drop")
print(as.data.frame(cnt))
wr(cnt, "counts")
g <- function(s, col) cnt[[col]][cnt$set == s]
superset_share <- if (any(res$answered)) mean(res$superset[res$answered]) else NA_real_
live <- po_filter_live(pool_new_err, pool_old_err)
dec <- po_decide(g("U_T", "n_new_match"), g("U_T", "n_answered"), g("C_T", "n_new_match"), g("C_T", "n_answered"),
                 g("U_T", "n_asked"), g("C_T", "n_asked"), superset_share, live, fp$probe_failed)
print(as.data.frame(dec))
wr(dec, "decision")
checks <- tibble::tibble(
  check = c("filter live (new responses hold an error above 120, old ones none)", "max error in the old responses (arcsec)", "max error in the new responses (arcsec)",
            "windows whose new response holds every old object / answered", "windows answered / asked", "probe failed"),
  value = c(live, suppressWarnings(max(c(-Inf, pool_old_err[is.finite(pool_old_err)]))), suppressWarnings(max(c(-Inf, pool_new_err[is.finite(pool_new_err)]))),
            paste(sum(res$superset %in% TRUE), sum(res$answered), sep = " / "), paste(sum(res$answered), n, sep = " / "), fp$probe_failed))
checks$value <- as.character(checks$value)
print(as.data.frame(checks))
wr(checks, "checks")

# combined share and the mask bar
k_new_u <- g("U_T", "n_new_match")
share <- fu_combined_share(n_top_hits, n_top_answered, k_new_u)
q_c <- if (g("C_T", "n_answered") > 0) g("C_T", "n_new_match") / g("C_T", "n_answered") else NA_real_
chance <- q_c * g("U_T", "n_answered")
sh <- tibble::tibble(
  quantity = c("Amendment 2 hits", "TOP2 answered windows", "U_T windows with a new match (n_new_U)", "least n_new_U for the mask bar of 0.80",
               "combined share (51 + n_new_U) / 99", "mask bar", "mask justified", "secondary: chance part of n_new_U (q_C times answered U_T)",
               "secondary: n_new_U minus the chance part"),
  value = c(n_top_hits, n_top_answered, k_new_u, po_n_new_needed(n_top_hits, n_top_answered), share, FU_SHARE_MASK, fu_mask_justified(share), chance, k_new_u - chance))
sh$value <- as.character(sh$value)
print(as.data.frame(sh))
wr(sh, "share")
t_c <- proc.time()[["elapsed"]] - t_c

# ---- budget and run log ------------------------------------------------------------------------------------------
budget <- tibble::tibble(planned = PO_REQUEST_PLANNED, cap = PO_REQUEST_CAP, used_at_start_of_this_run = used0, requests_this_run = used_run,
                         used_in_total = ab_budget_used(b), exhausted = ab_budget_exhausted(b), passes = fp$passes,
                         windows_one_attempt = sum(fp$attempts == 1L), windows_two_attempts = sum(fp$attempts == 2L), windows_three_or_more = sum(fp$attempts >= 3L),
                         windows_unanswered = sum(!fp$answered), probe_failed = fp$probe_failed, filter_sent = PO_FILTER, dry_run = DRY)
print(as.data.frame(budget))
wr(budget, "budget")
wr(setup, "setup")
if (!DRY) {
  bytes <- sum(file.size(list.files(cache_new, full.names = TRUE)))
  append_run_log(dplyr::bind_rows(
    run_log_row("flipped-a4", run_label, "skybot_requests", used_run, 1L, t_a, bytes_out = bytes, timestamp_utc = now_utc(), git_sha = git_sha),
    run_log_row("flipped-a4", run_label, "score", n, 1L, t_c, bytes_out = file.size("plans/flipped_tail_a4_windows.csv"), timestamp_utc = now_utc(), git_sha = git_sha)),
    CONFIG$run_log_csv, CONFIG$data_dir)
}
cat("VERDICT (Amendment 4, H9):", dec$verdict, if (nzchar(dec$reason)) paste0("(", dec$reason, ")") else "", "\n")
quit(status = if (startsWith(dec$verdict, "INDETERMINATE")) 3L else 0L)
