# The evidence tables of Amendments 2 to 4 of plans/0022-flipped-tail.md (ISSUES #24) and the conclusion
# table, as functions of cached inputs. They are what scripts/amendment2_limits.R, amendment2_check.R,
# amendment3_unexplained.R and amendment4_poor_orbit.R computed, with every setting an argument (the lists
# ft_service, ft_core, ft_bars, ft_a1 to ft_a4 of CONFIG_FLIPPED_TAIL in config.R) and every network call
# removed: a response comes from a cache directory or it is missing, and a missing one is reported as such
# (a failed window, INDETERMINATE), never fetched. _targets_flipped_tail.R wires them into targets.
# Facts of the fetch runs that no cache holds (why a request failed, passes, attempts) come from the committed
# plans/flipped_tail_fetch_record.csv (scripts/archive/make_flipped_fetch_record.R); a window without a record says so.

# ---- small helpers ------------------------------------------------------------------------------

# Write a table and return its path (a file target). `na`: how a missing value is written.
ev_csv <- function(df, path, na = "") {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  utils::write.csv(df, path, row.names = FALSE, na = na)
  path
}

ev_read <- function(path) utils::read.csv(path, stringsAsFactors = FALSE)

# Write lines of text and return the path (a file target).
ev_lines <- function(lines, path) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  writeLines(lines, path)
  path
}

# The path of one evidence table: <plans_dir>/flipped_tail_<name>.csv
ev_out <- function(plans_dir, name) file.path(plans_dir, paste0("flipped_tail_", name, ".csv"))

ev_read_body <- function(path) {
  if (file.size(path) == 0L) "" else paste(readLines(path, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
}

# The value of a metric in a threshold table (columns metric, value).
ev_metric <- function(thr, metric) {
  v <- thr$value[thr$metric == metric]
  if (length(v) != 1L) cli::cli_abort("The threshold table has {length(v)} rows for {.val {metric}}, not one.")
  v
}

# The fetch record: columns scope, key, field, value (all text). One value, or the default when there is none.
ev_record <- function(rec, scope, key, field, default = NA_character_) {
  v <- rec$value[rec$scope == scope & rec$key == key & rec$field == field]
  if (length(v) == 1L) v else default
}

# Requests in a request log (a header and one row per request).
ev_log_count <- function(path) {
  if (!file.exists(path)) 0L else max(0L, length(readLines(path, warn = FALSE)) - 1L)
}

# The cache file of one window: <dir>/<condition>_<tic>_<jd>.json
ev_window_path <- function(dir, condition, tic_id, jd) {
  file.path(dir, sprintf("%s_%.0f_%s.json", tolower(condition), tic_id, format(jd, nsmall = 5, trim = TRUE)))
}

# The window table of Amendment 2 (TOP, CTRL, SHIFT) from the cohort stars.
ev_a2_window_frame <- function(st, a2, svc) {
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
  win <- dplyr::bind_rows(mk(top, "TOP", 0), mk(ctrl, "CTRL", 0),
                          mk(top, "SHIFT", ifelse(top$rank %% 2L == 1L, -a2$shift_days, a2$shift_days)))
  win$jd <- sb_btjd_to_jd(win$mid_btjd, svc$tt_minus_utc_s)
  win$frac <- stats::ave(seq_len(nrow(win)), win$condition, FUN = function(i) seq_along(i) / length(i))
  win$order <- order(order(win$frac, match(win$condition, c("TOP", "CTRL", "SHIFT"))))
  win$win_ix <- seq_len(nrow(win))
  list(win = win, st = st, top = top)
}

# One window's match table against the limit for SNR `snr`; `o`: list(service, objects) or NULL.
ev_score <- function(o, w, snr, svc, bin_minutes) {
  none <- tibble::tibble(dist_arcsec = numeric(), vmag = numeric(), name = character(), v_lim = numeric(), hit = logical())
  if (is.null(o) || nrow(o$objects) == 0L) return(none)
  radius <- ft_aperture_radius(svc)
  m <- if (o$service == "skybot") {
    ab_window_match(o$objects, w$ra, w$dec, w$duration, w$tessmag, w$sigma, bin_minutes, snr, svc$v_minus_t, svc$vmag_cap, radius)
  } else {
    vl <- ab_object_limits(o$objects, w$tessmag, w$sigma, w$duration, bin_minutes, snr, svc$v_minus_t, svc$vmag_cap, radius)
    jpl_window_match(o$objects, w$ra, w$dec, w$duration / 2 * 24, vl, radius, svc$no_rates_radius_arcsec)
  }
  m$hit <- m$hit %in% TRUE
  m[, c("dist_arcsec", "vmag", "name", "v_lim", "hit")]
}

# ---- Amendment 2, step 1: the derived limit ------------------------------------------------------------

ev_a2_limits <- function(stars_file, thr_main_file, thr_ccd_file, svc, a2, bin_minutes) {
  stars <- ev_read(stars_file)
  stars <- stars[stars$read_ok %in% TRUE & stars$reproduced %in% TRUE & is.finite(stars$flip_duration), ]
  s_main <- ev_metric(ev_read(thr_main_file), "flipped_q99")
  s_ccd <- ev_metric(ev_read(thr_ccd_file), "flipped_q99")
  sigma <- stars$err_ratio * stars$noise_ppm * 1e-6
  n_box <- stars$flip_duration / (bin_minutes / 1440)
  probs <- a2$limit_probs
  one <- function(label, snr, cohort) {
    i <- if (cohort == "all") rep(TRUE, nrow(stars)) else stars$cohort == cohort
    v <- ab_limit_vmag(stars$tessmag[i], sigma[i], n_box[i], snr, svc$v_minus_t, svc$vmag_cap)
    q <- function(k) unname(stats::quantile(v, probs[k]))
    tibble::tibble(snr_label = label, snr = snr, cohort = cohort, n_stars = sum(i),
                   q0 = q(1), q10 = q(2), q25 = q(3), median = q(4), q75 = q(5), q90 = q(6), q100 = q(7),
                   n_at_cap = sum(v >= svc$vmag_cap))
  }
  out <- dplyr::bind_rows(lapply(c("all", "TOP", "CTRL"), function(co) {
    dplyr::bind_rows(one("main flipped_q99 (used in the rule)", s_main, co),
                     one("CCD flipped_q99 (secondary)", s_ccd, co),
                     one(paste0(a2$snr_tail, " (the tail of ISSUES #24; secondary)"), a2$snr_tail, co))
  }))
  out$v_minus_t <- svc$v_minus_t
  out$bin_minutes <- bin_minutes
  out$n_in_basis <- "points in the star's own box (the faintest limit an object can have)"
  out
}

# ---- Amendment 2, step 2: the read-and-reproduce gate ----------------------------------------------------

ev_a2_gate <- function(stars_a2_file, core) {
  rows <- ev_read(stars_a2_file)
  good <- rows$read_ok & rows$reproduced %in% TRUE & is.finite(rows$dom_time) & is.finite(rows$sigma_bls)
  n_top <- sum(good & rows$cohort == "TOP")
  n_ctrl <- sum(good & rows$cohort == "CTRL")
  tibble::tibble(item = c("TOP2 read and reproduced", "TOP2 needed", "CTRL2 read and reproduced", "CTRL2 needed",
                          "largest relative SNR difference among reproduced", "stars not read"),
                 value = c(n_top, core$gate_top_min, n_ctrl, core$gate_ctrl_min,
                           max(rows$rel_diff_snr[good], na.rm = TRUE), sum(!rows$read_ok)))
}

# ---- Amendment 2, step 3: the windows against the cached ephemeris answers --------------------------------

# Returns list(windows, counts, decision, decision_secondary, by_service, secondary, posthoc_counts,
# posthoc_decision, budget). `cache_a2`: data/ephemeris/a2 (tess/ and jpl/ answers and the two request logs);
# `cache_old`: data/ephemeris (Amendment 1's tess/ and jpl/ answers, read only for the post hoc row).
ev_a2_check <- function(stars_a2_file, stars_first_file, thr_main_file, thr_ccd_file, asteroids_file, rec,
                        cache_a2, cache_old, svc, core, a1, a2, bin_minutes) {
  st <- ev_read(stars_a2_file)
  fr <- ev_a2_window_frame(st, a2, svc)
  win <- fr$win
  st <- fr$st
  top <- fr$top
  s_rule <- ev_metric(ev_read(thr_main_file), "flipped_q99")
  s_ccd <- ev_metric(ev_read(thr_ccd_file), "flipped_q99")
  s_tail <- a2$snr_tail
  n <- nrow(win)
  path_sb <- ev_window_path(file.path(cache_a2, "tess"), win$condition, win$tic_id, win$jd)
  path_jp <- ev_window_path(file.path(cache_a2, "jpl"), win$condition, win$tic_id, win$jd)
  sb_ok <- win$usable & file.exists(path_sb)
  jp_ok <- win$usable & !sb_ok & file.exists(path_jp)
  objects_of <- function(i) {
    if (sb_ok[i]) list(service = "skybot", objects = sb_parse_response(ev_read_body(path_sb[i]))$objects)
    else if (jp_ok[i]) list(service = "jpl", objects = jpl_parse_ident(ev_read_body(path_jp[i]))$objects)
    else NULL
  }
  why_missing <- function(i) {
    ev_record(rec, "a2_window_note", paste(win$condition[i], sprintf("%.0f", win$tic_id[i]), sep = ":"), "note",
              "no cached response and no fetch record")
  }
  res <- dplyr::bind_rows(lapply(seq_len(n), function(i) {
    w <- win[i, ]
    o <- objects_of(i)
    s <- ev_score(o, w, s_rule, svc, bin_minutes)
    s95 <- ev_score(o, w, s_ccd, svc, bin_minutes)
    s500 <- ev_score(o, w, s_tail, svc, bin_minutes)
    best <- s[s$hit, ]
    best <- best[which.min(best$dist_arcsec), ]
    tibble::tibble(service = if (is.null(o)) NA_character_ else o$service, query_ok = !is.null(o),
                   n_hit = if (is.null(o)) NA_integer_ else sum(s$hit),
                   n_hit_ccd_q99 = if (is.null(o)) NA_integer_ else sum(s95$hit),
                   n_hit_500 = if (is.null(o)) NA_integer_ else sum(s500$hit),
                   n_objects_in_cone = if (is.null(o)) NA_integer_ else nrow(o$objects),
                   best_name = if (nrow(best)) best$name else NA_character_, best_vmag = if (nrow(best)) best$vmag else NA_real_,
                   best_v_lim = if (nrow(best)) best$v_lim else NA_real_,
                   note = if (!w$usable) "star not read or not reproduced" else if (!is.null(o)) "" else why_missing(i))
  }))
  comb <- dplyr::bind_cols(win, res)
  comb$hit <- ifelse(comb$query_ok, comb$n_hit > 0L, NA)
  comb$hit_ccd_q99 <- ifelse(comb$query_ok, comb$n_hit_ccd_q99 > 0L, NA)
  comb$hit_500 <- ifelse(comb$query_ok, comb$n_hit_500 > 0L, NA)

  cnt_of <- function(d, hitcol = "hit") {
    d |>
      dplyr::group_by(condition) |>
      dplyr::summarise(n_requests = dplyr::n(), n_failed = sum(!query_ok), n_hit = sum(.data[[hitcol]], na.rm = TRUE), .groups = "drop")
  }
  cnt <- cnt_of(comb)
  gate_top <- sum(st$usable & st$cohort == "TOP")
  gate_ctrl <- sum(st$usable & st$cohort == "CTRL")
  gate_ok <- gate_top >= core$gate_top_min && gate_ctrl >= core$gate_ctrl_min
  dec <- ab_decide(cnt, a1, a2)
  if (!gate_ok) dec$verdict <- "INDETERMINATE (service)"
  dec$gate_top_read <- gate_top
  dec$gate_ctrl_read <- gate_ctrl
  sec_dec <- lapply(c(hit_ccd_q99 = "hit_ccd_q99", hit_500 = "hit_500"), function(h) ab_decide(cnt_of(comb, h), a1, a2))
  dec_secondary <- dplyr::bind_rows(lapply(names(sec_dec), function(nm) {
    dplyr::mutate(sec_dec[[nm]], snr_used = if (nm == "hit_500") s_tail else s_ccd)
  }))
  by_service <- comb |>
    dplyr::filter(query_ok) |>
    dplyr::group_by(condition, service) |>
    dplyr::summarise(n = dplyr::n(), hits = sum(hit), share = mean(hit), .groups = "drop")

  tw <- comb[comb$condition == "TOP" & comb$query_ok, ]
  hits_top <- tw[tw$hit %in% TRUE, ]
  sec <- list()
  add <- function(metric, value) sec[[length(sec) + 1L]] <<- tibble::tibble(metric = metric, value = as.character(value))
  lim_all <- ab_limit_vmag(win$tessmag[win$usable], win$sigma[win$usable], win$duration[win$usable] / (bin_minutes / 1440),
                           s_rule, svc$v_minus_t, svc$vmag_cap)
  add("rule SNR S (main flipped_q99)", s_rule)
  add("TOP2 windows answered / failed", paste(nrow(tw), sum(comb$condition == "TOP" & !comb$query_ok), sep = " / "))
  add("TOP2 hits", nrow(hits_top))
  add("TOP2 ranks", paste(min(top$rank), max(top$rank), sep = " to "))
  add("matched V median / min / max (TOP2)",
      if (nrow(hits_top)) paste(stats::median(hits_top$best_vmag), min(hits_top$best_vmag), max(hits_top$best_vmag), sep = " / ") else NA)
  add("derived limit median / min / max (all usable windows)", paste(stats::median(lim_all), min(lim_all), max(lim_all), sep = " / "))
  add("distinct objects matched (TOP2)", dplyr::n_distinct(hits_top$best_name))
  if (nrow(hits_top)) {
    po <- sort(table(hits_top$best_name), decreasing = TRUE)
    k <- seq_len(min(a2$report_top_objects, length(po)))
    add("TOP2 stars per most frequent objects", paste(names(po)[k], po[k], sep = ":", collapse = "; "))
  }
  add("windows answered by SkyBoT / JPL / neither (usable)",
      paste(sum(comb$service %in% "skybot"), sum(comb$service %in% "jpl"), sum(comb$usable & !comb$query_ok), sep = " / "))
  add("stars not read or not reproduced (TOP2 / CTRL2)", paste(sum(!st$usable & st$cohort == "TOP"), sum(!st$usable & st$cohort == "CTRL"), sep = " / "))
  sec <- dplyr::bind_rows(sec)

  # post hoc: the first windows, from the Amendment 1 cache
  first <- ev_read(stars_first_file)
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
  old <- dplyr::bind_rows(mk1(f_top, "TOP", 0), mk1(f_ctrl, "CTRL", 0),
                          mk1(f_top, "SHIFT", ifelse(f_top$rank %% 2L == 1L, -a2$shift_days, a2$shift_days)))
  old$jd <- sb_btjd_to_jd(old$mid_btjd, svc$tt_minus_utc_s)
  old_comb <- ev_read(asteroids_file)
  old$service <- vapply(seq_len(nrow(old)), function(i) {
    j <- which(old_comb$condition == old$condition[i] & old_comb$tic_id == old$tic_id[i])
    if (length(j) == 1L) as.character(old_comb$service[j]) else NA_character_
  }, character(1))
  old_res <- dplyr::bind_rows(lapply(seq_len(nrow(old)), function(i) {
    w <- old[i, ]
    svc_i <- w$service
    path <- if (is.na(svc_i)) NA_character_ else {
      ev_window_path(file.path(cache_old, if (svc_i == "skybot") "tess" else "jpl"), w$condition, w$tic_id, w$jd)
    }
    if (is.na(path) || !file.exists(path)) return(tibble::tibble(query_ok = FALSE, hit = NA))
    body <- ev_read_body(path)
    o <- if (svc_i == "skybot") {
      list(service = "skybot", objects = sb_parse_response(body)$objects)
    } else {
      list(service = "jpl", objects = jpl_parse_ident(body)$objects)
    }
    tibble::tibble(query_ok = TRUE, hit = any(ev_score(o, w, s_rule, svc, bin_minutes)$hit))
  }))
  old <- dplyr::bind_cols(old, old_res)
  cnt_old <- cnt_of(old)
  dec_old <- ab_decide(cnt_old, a1, a2)
  dec_old$label <- "post hoc, not confirmatory (the first 100 + 200 + 100 windows, limit applied after their results were seen)"

  budget <- tibble::tibble(
    service = c("SkyBoT", "JPL (with Horizons)"), cap = c(a2$skybot_cap, a2$jpl_cap),
    used_at_start_of_this_run = c(as.integer(ev_record(rec, "a2_budget", "skybot", "used_at_start", NA)),
                                  as.integer(ev_record(rec, "a2_budget", "jpl", "used_at_start", NA))),
    used_in_total = c(ev_log_count(file.path(cache_a2, "skybot_requests.csv")), ev_log_count(file.path(cache_a2, "jpl_requests.csv"))),
    exhausted = c(ev_log_count(file.path(cache_a2, "skybot_requests.csv")) >= a2$skybot_cap,
                  ev_log_count(file.path(cache_a2, "jpl_requests.csv")) >= a2$jpl_cap))
  list(windows = comb, counts = cnt, decision = dec, decision_secondary = dec_secondary, by_service = by_service,
       secondary = sec, posthoc_counts = dplyr::mutate(cnt_old, label = "post hoc, not confirmatory"),
       posthoc_decision = dec_old, budget = budget)
}

# ---- Amendment 3: the unexplained half ------------------------------------------------------------------------

# Returns list(windows, verdicts, share, setup, cones). `cache_a2`: the Amendment 2 answers; `cad_dir`: the
# cadences of the cohort stars (one rds per star); `search`: the search settings of the CCD project (the
# SEARCH_KEYS of config.R) that ft_prepare() reads.
ev_a3 <- function(windows_a2_file, stars_a2_file, thr_main_file, cache_a2, cad_dir, search, svc, core, bars, a3, bin_minutes) {
  fetch0 <- fu_refusing_fetch()
  s_rule <- ev_metric(ev_read(thr_main_file), "flipped_q99")
  win <- ev_read(windows_a2_file)
  st <- ev_read(stars_a2_file)
  u_ids <- fu_unexplained_set(win)
  n_top_answered <- sum(win$condition == "TOP" & win$query_ok %in% TRUE)
  n_top_hits <- sum(win$condition == "TOP" & win$query_ok %in% TRUE & win$hit %in% TRUE)
  n_top_failed <- sum(win$condition == "TOP" & !(win$query_ok %in% TRUE))
  win$set <- NA_character_
  win$set[win$condition == "TOP" & win$tic_id %in% u_ids] <- "U"
  win$set[win$condition == "TOP" & win$query_ok %in% TRUE & win$hit %in% TRUE] <- "E"
  win$set[win$condition == "CTRL" & win$query_ok %in% TRUE] <- "C2"
  win$set[win$condition == "SHIFT" & win$tic_id %in% u_ids & win$query_ok %in% TRUE] <- "S_U"
  sets <- win[!is.na(win$set), ]
  sets$jd <- sb_btjd_to_jd(sets$mid_btjd, svc$tt_minus_utc_s)
  radius <- ft_aperture_radius(svc)

  read_cached <- function(w) {
    sub <- if (identical(w$service, "skybot")) "tess" else "jpl"
    p <- ev_window_path(file.path(cache_a2, sub), w$condition, w$tic_id, w$jd)
    r <- sb_fetch_cached("none", p, fetch0$fn, waits = numeric(), note_max = svc$note_max_chars,
                         http_ok = svc$http_ok, http_empty = svc$http_empty)
    if (!r$ok) return(NULL)
    list(service = if (sub == "tess") "skybot" else "jpl",
         objects = if (sub == "tess") sb_parse_response(r$body)$objects else jpl_parse_ident(r$body)$objects)
  }
  match_window <- function(o, w) {
    if (o$service == "skybot") {
      ab_window_match(o$objects, w$ra, w$dec, w$duration, w$tessmag, w$sigma, bin_minutes, s_rule, svc$v_minus_t, svc$vmag_cap, radius)
    } else {
      vl <- ab_object_limits(o$objects, w$tessmag, w$sigma, w$duration, bin_minutes, s_rule, svc$v_minus_t, svc$vmag_cap, radius)
      jpl_window_match(o$objects, w$ra, w$dec, w$duration / 2 * 24, vl, radius, svc$no_rates_radius_arcsec)
    }
  }
  a_rows <- lapply(seq_len(nrow(sets)), function(i) {
    w <- sets[i, ]
    o <- read_cached(w)
    if (is.null(o)) return(tibble::tibble(cache_read = FALSE, hit_recomputed = NA, faint = NA, n_cone = NA_integer_, n_near = NA_integer_, n_near_faint = NA_integer_))
    m <- match_window(o, w)
    m$hit <- m$hit %in% TRUE
    band <- m$near %in% TRUE & is.finite(m$vmag) & is.finite(m$v_lim) & m$vmag > m$v_lim & m$vmag <= m$v_lim + svc$margin_mag + bars$float_tol
    tibble::tibble(cache_read = TRUE, hit_recomputed = any(m$hit), faint = fu_faint_flag(m, svc$margin_mag, bars$float_tol),
                   n_cone = nrow(m), n_near = sum(m$near %in% TRUE), n_near_faint = sum(band))
  })
  sets <- dplyr::bind_cols(sets, dplyr::bind_rows(a_rows))
  sets$hit_match_table <- ifelse(sets$cache_read, sets$hit_recomputed == (sets$hit %in% TRUE), NA)

  prep_cache <- new.env()
  prep <- function(tic) {
    key <- sprintf("%.0f", tic)
    if (!is.null(prep_cache[[key]])) return(prep_cache[[key]])
    p <- file.path(cad_dir, sprintf("cad_%s.rds", key))
    if (!file.exists(p)) return(NULL)
    cad <- readRDS(p)
    cad <- cad[order(cad$time), , drop = FALSE]
    r <- ft_prepare(cad, search)
    prep_cache[[key]] <- r
    r
  }
  st$usable <- st$read_ok %in% TRUE & st$reproduced %in% TRUE & is.finite(st$dom_time) & is.finite(st$flip_duration)
  ctrl_st <- st[st$cohort == "CTRL" & st$usable, ]
  ctrl_prep <- lapply(ctrl_st$tic_id, prep)
  ctrl_ok <- !vapply(ctrl_prep, is.null, logical(1))
  ctrl_st <- ctrl_st[ctrl_ok, ]
  ctrl_curves <- lapply(ctrl_prep[ctrl_ok], `[[`, "binned")
  u_st <- st[match(u_ids, st$tic_id), ]
  u_prep <- lapply(u_ids, prep)
  if (any(vapply(u_prep, is.null, logical(1)))) cli::cli_abort("A cadence file of a U star is missing in {.path {cad_dir}}.")
  u_curves <- lapply(u_prep, `[[`, "binned")

  cw_of <- function(centre, width) ft_cross_deviation(ctrl_curves, centre - width / 2, centre + width / 2, min_stars = core$cw_min_stars)
  nc_of <- function(centre, width) fu_overlap_count(centre, width, ctrl_st$dom_time, ctrl_st$flip_duration, bars$float_tol)
  u_centre <- u_st$dom_time
  u_width <- u_st$flip_duration
  u_cw <- cw_of(u_centre, u_width)
  u_nc <- nc_of(u_centre, u_width)
  n_null <- a3$n_null
  null <- withr::with_seed(a3$seed, {
    k <- sample.int(length(u_curves), n_null, replace = TRUE)
    centre <- vapply(seq_len(n_null), function(i) {
      t <- u_curves[[k[i]]]$time
      t[sample.int(length(t), 1L)]
    }, numeric(1))
    tibble::tibble(star = k, centre = centre, width = u_width[k])
  }, .rng_kind = "Mersenne-Twister", .rng_normal_kind = "Inversion", .rng_sample_kind = "Rejection")
  null$cw <- cw_of(null$centre, null$width)
  null$nc <- nc_of(null$centre, null$width)
  cut <- fu_cutoffs(null$cw, null$nc, core$null_prob)
  null$flag <- fu_shared_flag(null$cw, null$nc, cut)
  u_flag_b <- fu_shared_flag(u_cw, u_nc, cut)
  r_null <- mean(null$flag)

  flag_c <- function(w) {
    p <- prep(w$tic_id)
    if (is.null(p)) return(tibble::tibble(c_ok = FALSE, spike = NA, gap = NA))
    b <- p$binned
    tibble::tibble(c_ok = TRUE,
                   spike = fu_spike(b, w$mid_btjd - w$duration / 2, w$mid_btjd + w$duration / 2, a3$spike_share, a3$spike_min_points),
                   gap = fu_gap(b, w$mid_btjd, w$duration, p$edges, bin_minutes, a3$cover_min, a3$edge_days))
  }
  cflags <- dplyr::bind_rows(lapply(seq_len(nrow(sets)), function(i) {
    if (sets$set[i] %in% c("U", "E", "C2")) flag_c(sets[i, ]) else tibble::tibble(c_ok = NA, spike = NA, gap = NA)
  }))
  sets <- dplyr::bind_cols(sets, cflags)
  sets$artefact <- ifelse(sets$set %in% c("U", "E", "C2") & sets$c_ok %in% TRUE, sets$spike | sets$gap, NA)
  sets$cw <- NA_real_
  sets$nc <- NA_real_
  sets$shared <- NA
  ui <- match(sets$tic_id[sets$set == "U"], u_ids)
  sets$cw[sets$set == "U"] <- u_cw[ui]
  sets$nc[sets$set == "U"] <- u_nc[ui]
  sets$shared[sets$set == "U"] <- u_flag_b[ui]

  cnt <- function(set, col, nohit = FALSE) {
    d <- sets[sets$set == set & !is.na(sets[[col]]), ]
    if (nohit) d <- d[d$hit_recomputed %in% FALSE, ]
    c(k = sum(d[[col]]), n = nrow(d))
  }
  U_a <- cnt("U", "faint", TRUE)
  C_a <- cnt("C2", "faint", TRUE)
  S_a <- cnt("S_U", "faint", TRUE)
  U_c <- cnt("U", "artefact")
  E_c <- cnt("E", "artefact")
  C_c <- cnt("C2", "artefact")
  q <- function(x) unname(x["k"] / x["n"])
  rate_a <- max(q(C_a), q(S_a))
  rate_c <- max(q(E_c), q(C_c))
  predicted <- sprintf("REFUTED (excess below %.2f)", bars$excess_refute)
  rows <- list()
  add <- function(h, desc, ...) rows[[length(rows) + 1L]] <<- tibble::tibble(hypothesis = h, description = desc, ...)
  ex_a <- q(U_a) - rate_a
  p_a <- c(vs_C2 = fu_fisher_greater(U_a["k"], U_a["n"], C_a["k"], C_a["n"]), vs_S_U = fu_fisher_greater(U_a["k"], U_a["n"], S_a["k"], S_a["n"]))
  v_a <- fu_decide(ex_a, p_a, bars)
  add("H8a", paste0("no hit, an object near the star with V_lim < V <= V_lim + ", svc$margin_mag), k_U = U_a[["k"]], n_U = U_a[["n"]], q_U = q(U_a),
      comparison = sprintf("max(C2 %d/%d, S_U %d/%d)", C_a[["k"]], C_a[["n"]], S_a[["k"]], S_a[["n"]]), rate_comparison = rate_a,
      excess = ex_a, p_1 = p_a[[1]], p_2 = p_a[[2]], predicted = predicted, verdict = v_a)
  k_b <- sum(u_flag_b)
  n_b <- length(u_flag_b)
  ex_b <- k_b / n_b - r_null
  p_b <- fu_binom_greater(k_b, n_b, r_null)
  v_b <- fu_decide(ex_b, p_b, bars)
  add("H8b", paste0("c_w or n_c above the ", 100 * core$null_prob, "th percentile of the same-star null"), k_U = k_b, n_U = n_b, q_U = k_b / n_b,
      comparison = sprintf("null windows %d, flag rate %.4f", n_null, r_null), rate_comparison = r_null,
      excess = ex_b, p_1 = p_b, p_2 = NA_real_, predicted = predicted, verdict = v_b)
  ex_c <- q(U_c) - rate_c
  p_c <- c(vs_E = fu_fisher_greater(U_c["k"], U_c["n"], E_c["k"], E_c["n"]), vs_C2 = fu_fisher_greater(U_c["k"], U_c["n"], C_c["k"], C_c["n"]))
  v_c <- fu_decide(ex_c, p_c, bars)
  add("H8c", sprintf("spike (two points hold >= %s of the excess) or gap (cover < %s or centre within %s d of an edge)",
                     a3$spike_share, a3$cover_min, a3$edge_days),
      k_U = U_c[["k"]], n_U = U_c[["n"]], q_U = q(U_c),
      comparison = sprintf("max(E %d/%d, C2 %d/%d)", E_c[["k"]], E_c[["n"]], C_c[["k"]], C_c[["n"]]), rate_comparison = rate_c,
      excess = ex_c, p_1 = p_c[[1]], p_2 = p_c[[2]], predicted = predicted, verdict = v_c)
  verd <- dplyr::bind_rows(rows)

  u_set <- sets[sets$set == "U", ]
  u_set <- u_set[match(u_ids, u_set$tic_id), ]
  flag_list <- list(H8a = u_set$faint %in% TRUE, H8b = u_flag_b, H8c = u_set$artefact %in% TRUE)
  rate_list <- c(H8a = rate_a, H8b = r_null, H8c = rate_c)
  supported <- verd$hypothesis[verd$verdict == "SUPPORTED"]
  new <- fu_new_explained(flag_list[supported], rate_list[supported])
  share <- fu_combined_share(n_top_hits, n_top_answered, new)
  just <- fu_mask_justified(share, bars$share_mask)
  share_tbl <- tibble::tibble(
    item = c("U (answered TOP2 windows with no hit)", "TOP2 answered", "TOP2 hits (Amendment 2)", "TOP2 failed (in neither half)",
             "supported hypotheses", "union of their flagged windows", "windows the comparison rates alone would flag",
             "newly explained", "combined share", "threshold", "mask justified"),
    value = c(length(u_ids), n_top_answered, n_top_hits, n_top_failed, if (length(supported)) paste(supported, collapse = " ") else "none",
              if (length(supported)) sum(Reduce(`|`, flag_list[supported])) else 0,
              if (length(supported)) length(u_ids) * (1 - prod(1 - rate_list[supported])) else 0,
              new, share, bars$share_mask, just))
  all_union <- sum(Reduce(`|`, flag_list))
  extra <- tibble::tibble(item = c("union of flagged windows of ALL three (not the rule)", "share if all counted without chance correction (not the rule)"),
                          value = c(all_union, (n_top_hits + all_union) / n_top_answered))
  share_tbl <- dplyr::bind_rows(dplyr::mutate(share_tbl, value = as.character(value)), dplyr::mutate(extra, value = as.character(value)))

  setup <- tibble::tibble(
    item = c("c_w cut-off (99th percentile of the null)", "n_c cut-off", "null windows", "null flag rate", "CTRL2 curves used", "min stars for c_w",
             "seed", "S used for V_lim", "requests made", "cache misses (attempts that would have been requests)",
             "U windows with cached response read", "U windows whose recomputed hit differs from the table"),
    value = c(cut$cw, cut$nc, n_null, r_null, length(ctrl_curves), core$cw_min_stars, a3$seed, s_rule, 0L, fetch0$misses(),
              sum(sets$cache_read[sets$set == "U"]), sum(sets$hit_match_table[sets$set == "U"] == FALSE, na.rm = TRUE)))
  cones <- sets |>
    dplyr::filter(cache_read) |>
    dplyr::group_by(set) |>
    dplyr::summarise(windows = dplyr::n(), with_object_in_cone = sum(n_cone > 0), objects = sum(n_cone),
                     near_faint_windows = sum(n_near_faint > 0, na.rm = TRUE), .groups = "drop")
  keep <- c("set", "condition", "tic_id", "rank", "ra", "dec", "tessmag", "sigma", "duration", "mid_btjd", "service", "cache_read",
            "hit", "hit_recomputed", "hit_match_table", "n_cone", "n_near", "n_near_faint", "faint", "cw", "nc", "shared", "spike", "gap", "artefact")
  list(windows = sets[, keep], verdicts = verd, share = share_tbl, setup = setup, cones = cones)
}

# ---- Amendment 4: poor-orbit asteroids --------------------------------------------------------------------------

# Returns list(windows, counts, decision, checks, share, budget, setup). `cache_a2`: the Amendment 2 answers
# (the old responses); `cache_a4`: the Amendment 4 answers (log and tess/); `rec`: the fetch record (attempts and
# notes per window, the run's passes and counters).
ev_a4 <- function(windows_a2_file, thr_main_file, cache_a2, cache_a4, rec, svc, bars, a4, bin_minutes) {
  s_rule <- ev_metric(ev_read(thr_main_file), "flipped_q99")
  radius <- ft_aperture_radius(svc)
  aw <- ev_read(windows_a2_file)
  u_ids <- fu_unexplained_set(aw)
  u_all <- aw[aw$condition == "TOP" & aw$tic_id %in% u_ids, ]
  u_t <- u_all[u_all$service %in% "skybot", ]
  u_j <- u_all[u_all$service %in% "jpl", ]
  c_elig <- aw[aw$condition == "CTRL" & aw$query_ok %in% TRUE & aw$service %in% "skybot", ]
  n_top_answered <- sum(aw$condition == "TOP" & aw$query_ok %in% TRUE)
  n_top_hits <- sum(aw$condition == "TOP" & aw$query_ok %in% TRUE & aw$hit %in% TRUE)
  setup <- tibble::tibble(
    quantity = c("U windows", "U answered by SkyBoT (U_T, requested)", "U answered by JPL (not requested)",
                 "CTRL2 windows answered by SkyBoT (eligible)", "TOP2 answered", "TOP2 hits (Amendment 2)", "filter asked",
                 "filter of Amendment 2", "seed of the draw"),
    value = c(nrow(u_all), nrow(u_t), nrow(u_j), nrow(c_elig), n_top_answered, n_top_hits, a4$filter_arcsec,
              svc$pos_err_filter_arcsec, a4$seed))
  expected <- c(nrow(u_all), nrow(u_t), nrow(u_j), nrow(c_elig), n_top_answered, n_top_hits) ==
    c(a4$expect_u, a4$expect_u_t, a4$expect_u_j, a4$expect_c_eligible, a4$expect_top_answered, a4$expect_top_hits)
  if (!all(expected) || a4$request_planned != nrow(u_t) + a4$n_control) {
    # a different table is a different test: report it, do not score it
    dec <- tibble::tibble(k_u = NA_integer_, n_u = NA_integer_, k_c = NA_integer_, n_c = NA_integer_, q_U = NA_real_, q_C = NA_real_,
                          excess = NA_real_, p = NA_real_, verdict = "INDETERMINATE (input)",
                          reason = "the window table is not the one the plan states")
    return(list(windows = NULL, counts = NULL, decision = dec, checks = NULL, share = NULL, budget = NULL, setup = setup))
  }
  c_sel <- c_elig[c_elig$tic_id %in% po_controls(c_elig$tic_id, a4$n_control, a4$seed), ]
  mk <- function(d, set) {
    d <- d[order(d$tic_id), ]
    tibble::tibble(set = set, condition = d$condition, tic_id = d$tic_id, ra = d$ra, dec = d$dec, tessmag = d$tessmag,
                   sigma = d$sigma, duration = d$duration, mid_btjd = d$mid_btjd, a2_service = d$service)
  }
  win <- dplyr::bind_rows(mk(u_t, "U_T"), mk(c_sel, "C_T"))
  win$jd <- sb_btjd_to_jd(win$mid_btjd, svc$tt_minus_utc_s)
  n <- nrow(win)
  old_path <- ev_window_path(file.path(cache_a2, "tess"), win$condition, win$tic_id, win$jd)
  new_path <- ev_window_path(file.path(cache_a4, "tess"), win$condition, win$tic_id, win$jd)
  answered <- file.exists(new_path)
  key_of <- function(i) paste(win$set[i], sprintf("%.0f", win$tic_id[i]), sep = ":")
  attempts <- vapply(seq_len(n), function(i) as.integer(ev_record(rec, "a4_window", key_of(i), "attempts", NA)), integer(1))
  notes <- vapply(seq_len(n), function(i) ev_record(rec, "a4_window", key_of(i), "note", ""), character(1))
  pool_new_err <- numeric()
  pool_old_err <- numeric()
  rows <- lapply(seq_len(n), function(i) {
    w <- win[i, ]
    base <- tibble::tibble(set = w$set, tic_id = w$tic_id, a2_service = w$a2_service, attempts = attempts[i], answered = answered[i])
    if (!answered[i]) {
      return(dplyr::bind_cols(base, tibble::tibble(
        n_old = NA_integer_, n_response = NA_integer_, n_new_objects = NA_integer_, n_new_over120 = NA_integer_,
        n_new_near = NA_integer_, n_new_hit = NA_integer_, new_match = NA, superset = NA,
        best_name = NA_character_, best_vmag = NA_real_, best_dist = NA_real_, best_err = NA_real_,
        best_v_lim = NA_real_, note = notes[i])))
    }
    old <- sb_parse_response(ev_read_body(old_path[i]))
    new <- sb_parse_response(ev_read_body(new_path[i]))
    if (!isTRUE(old$ok) || !isTRUE(new$ok)) cli::cli_abort("A cached response of window {i} is not a usable body.")
    pool_new_err <<- c(pool_new_err, new$objects$err_arcsec)
    pool_old_err <<- c(pool_old_err, old$objects$err_arcsec)
    m <- po_new_match(old$objects, new$objects, w$ra, w$dec, w$duration, w$tessmag, w$sigma, bin_minutes, s_rule,
                      svc$v_minus_t, svc$vmag_cap, radius)
    best <- m[m$new_hit, ]
    best <- best[which.min(best$dist_arcsec), ]
    dplyr::bind_cols(base, tibble::tibble(
      n_old = nrow(old$objects), n_response = nrow(new$objects), n_new_objects = sum(m$is_new),
      n_new_over120 = sum(m$is_new & m$err_arcsec > svc$pos_err_filter_arcsec, na.rm = TRUE),
      n_new_near = sum(m$is_new & m$near %in% TRUE), n_new_hit = sum(m$new_hit), new_match = po_window_flag(m),
      superset = po_superset(old$objects, new$objects),
      best_name = if (nrow(best)) best$name else NA_character_, best_vmag = if (nrow(best)) best$vmag else NA_real_,
      best_dist = if (nrow(best)) best$dist_arcsec else NA_real_, best_err = if (nrow(best)) best$err_arcsec else NA_real_,
      best_v_lim = if (nrow(best)) best$v_lim else NA_real_, note = ""))
  })
  res <- dplyr::bind_cols(win[, c("condition", "ra", "dec", "tessmag", "sigma", "duration", "mid_btjd", "jd")], dplyr::bind_rows(rows))
  res <- res[, c("set", "condition", "tic_id", "a2_service", "ra", "dec", "tessmag", "sigma", "duration", "mid_btjd", "jd", "attempts", "answered",
                 "n_old", "n_response", "n_new_objects", "n_new_over120", "n_new_near", "n_new_hit", "new_match", "superset",
                 "best_name", "best_vmag", "best_dist", "best_err", "best_v_lim", "note")]
  cnt <- res |>
    dplyr::group_by(set) |>
    dplyr::summarise(n_asked = dplyr::n(), n_answered = sum(answered), n_failed = sum(!answered), n_new_match = sum(new_match, na.rm = TRUE),
                     n_windows_with_new_object = sum(n_new_objects > 0, na.rm = TRUE), n_new_objects = sum(n_new_objects, na.rm = TRUE),
                     n_new_objects_over120 = sum(n_new_over120, na.rm = TRUE), n_new_near = sum(n_new_near, na.rm = TRUE), .groups = "drop")
  g <- function(s, col) cnt[[col]][cnt$set == s]
  superset_share <- if (any(res$answered)) mean(res$superset[res$answered]) else NA_real_
  live <- po_filter_live(pool_new_err, pool_old_err, svc$pos_err_filter_arcsec)
  probe_failed <- ev_flag(rec, "probe_failed")
  dec <- po_decide(g("U_T", "n_new_match"), g("U_T", "n_answered"), g("C_T", "n_new_match"), g("C_T", "n_answered"),
                   g("U_T", "n_asked"), g("C_T", "n_asked"), superset_share, live, probe_failed, a4, bars)
  max_fin <- function(x) suppressWarnings(max(c(-Inf, x[is.finite(x)])))
  checks <- tibble::tibble(
    check = c(sprintf("filter live (new responses hold an error above %s, old ones none)", svc$pos_err_filter_arcsec),
              "max error in the old responses (arcsec)", "max error in the new responses (arcsec)",
              "windows whose new response holds every old object / answered", "windows answered / asked", "probe failed"),
    value = c(live, max_fin(pool_old_err), max_fin(pool_new_err),
              paste(sum(res$superset %in% TRUE), sum(res$answered), sep = " / "), paste(sum(res$answered), n, sep = " / "), probe_failed))
  checks$value <- as.character(checks$value)
  k_new_u <- g("U_T", "n_new_match")
  share <- fu_combined_share(n_top_hits, n_top_answered, k_new_u)
  q_c <- if (g("C_T", "n_answered") > 0) g("C_T", "n_new_match") / g("C_T", "n_answered") else NA_real_
  chance <- q_c * g("U_T", "n_answered")
  sh <- tibble::tibble(
    quantity = c("Amendment 2 hits", "TOP2 answered windows", "U_T windows with a new match (n_new_U)",
                 sprintf("least n_new_U for the mask bar of %.2f", bars$share_mask),
                 paste0("combined share (", n_top_hits, " + n_new_U) / ", n_top_answered), "mask bar", "mask justified",
                 "secondary: chance part of n_new_U (q_C times answered U_T)", "secondary: n_new_U minus the chance part"),
    value = c(n_top_hits, n_top_answered, k_new_u, po_n_new_needed(n_top_hits, n_top_answered, bars$share_mask, bars$float_tol), share,
              bars$share_mask, fu_mask_justified(share, bars$share_mask), chance, k_new_u - chance))
  sh$value <- as.character(sh$value)
  used_total <- ev_log_count(file.path(cache_a4, "skybot_requests.csv"))
  budget <- tibble::tibble(
    planned = a4$request_planned, cap = a4$request_cap,
    used_at_start_of_this_run = as.integer(ev_record(rec, "a4_run", "run", "used_at_start", NA)),
    requests_this_run = as.integer(ev_record(rec, "a4_run", "run", "requests_this_run", NA)),
    used_in_total = used_total, exhausted = used_total >= a4$request_cap,
    passes = as.integer(ev_record(rec, "a4_run", "run", "passes", NA)),
    windows_one_attempt = sum(attempts == 1L), windows_two_attempts = sum(attempts == 2L), windows_three_or_more = sum(attempts >= 3L),
    windows_unanswered = sum(!answered), probe_failed = probe_failed, filter_sent = a4$filter_arcsec,
    dry_run = ev_flag(rec, "dry_run"))
  list(windows = res, counts = cnt, decision = dec, checks = checks, share = sh, budget = budget, setup = setup)
}

# ---- the fetch record ---------------------------------------------------------------------------------------------

# A logical flag of the Amendment 4 run, read from the fetch record: TRUE for "TRUE" and for "1" (an older record
# stored the flags as 0/1), FALSE for "FALSE", "0" or a missing row.
ev_flag <- function(rec, field) {
  v <- ev_record(rec, "a4_run", "run", field, "FALSE")
  v %in% c("TRUE", "1")
}

# The facts of the fetch runs that no cache holds, as one long table (scope, key, field, value), made from the
# tables the runs committed: why a window got no answer (Amendment 2), the attempts and the note per window and the
# run counters (Amendment 4). A rerun of the evidence reads this table; it is not a second home for a result.
ev_make_fetch_record <- function(a2_windows, a2_budget, a4_windows, a4_budget) {
  miss <- a2_windows[a2_windows$usable %in% TRUE & !(a2_windows$query_ok %in% TRUE), ]
  one <- function(scope, key, field, value) tibble::tibble(scope = scope, key = key, field = field, value = as.character(value))
  a2_notes <- one("a2_window_note", paste(miss$condition, sprintf("%.0f", miss$tic_id), sep = ":"), "note", miss$note)
  a2_used <- one("a2_budget", c("skybot", "jpl"), "used_at_start", a2_budget$used_at_start_of_this_run)
  k4 <- paste(a4_windows$set, sprintf("%.0f", a4_windows$tic_id), sep = ":")
  has_note <- !is.na(a4_windows$note) & nzchar(a4_windows$note)
  a4_att <- one("a4_window", k4, "attempts", a4_windows$attempts)
  a4_note <- one("a4_window", k4[has_note], "note", a4_windows$note[has_note])
  b <- a4_budget
  a4_run <- one("a4_run", "run", c("used_at_start", "requests_this_run", "passes", "probe_failed", "dry_run"),
                # one value at a time: c() would turn the two logical flags into 0/1 (roborev 15343)
                vapply(list(b$used_at_start_of_this_run, b$requests_this_run, b$passes, b$probe_failed, b$dry_run), as.character, character(1)))
  dplyr::bind_rows(a2_notes, a2_used, a4_att, a4_note, a4_run)
}

# ---- the conclusion -----------------------------------------------------------------------------------------------

# One row per fact of the closing statement of #24: item, value (as text) and the file and column it is read from.
# Every number is read from a file; none is typed. `files`: ft_files of config.R (names of the inputs);
# `paths`: the written evidence tables (a list of file paths: a2_windows, a2_decision, a3_verdicts, a4_decision,
# probe_decision); `concl`: ft_conclusion of config.R.
ev_conclusion <- function(files, paths, concl, thr_ccd_file) {
  num <- function(x) format(signif(x, concl$cutoff_digits), trim = TRUE)
  # `thr_ccd_file`: the in_thr_ccd file target, so that a changed cutoff file rebuilds the conclusion (`files$thr_ccd`
  # is only the name printed in the source column)
  cutoff <- ev_metric(ev_read(thr_ccd_file), "flipped_q99")
  w <- ev_read(paths$a2_windows)
  answered <- sum(w$condition == "TOP" & w$query_ok %in% TRUE)
  hits <- sum(w$condition == "TOP" & w$query_ok %in% TRUE & w$hit %in% TRUE)
  a2 <- ev_read(paths$a2_decision)
  a3 <- ev_read(paths$a3_verdicts)
  a3s <- ev_read(paths$a3_share)
  a3v <- function(item) a3s$value[a3s$item == item]
  a4 <- ev_read(paths$a4_decision)
  pr <- ev_read(paths$probe_decision)
  row <- function(item, value, source) tibble::tibble(item = item, value = as.character(value), source = source)
  dplyr::bind_rows(
    row("noise cutoff (flipped search SNR, detector-wide 99th percentile)", num(cutoff), paste0(files$thr_ccd, ": flipped_q99")),
    row("top windows answered", answered, paste0(basename(paths$a2_windows), ": condition TOP, query_ok")),
    row("top windows explained by an asteroid at or brighter than the limit", hits, paste0(basename(paths$a2_windows), ": condition TOP, hit")),
    row("share of the answered top windows explained", num(hits / answered), "derived: the two rows above"),
    row("bar of the share the statement tests", concl$explained_bar, "config.R: ft_conclusion$explained_bar"),
    row("top windows left unexplained", answered - hits, "derived: answered minus explained"),
    row("Amendment 2 verdict", a2$verdict, paste0(basename(paths$a2_decision), ": verdict")),
    row(paste("Amendment 3", a3$hypothesis, "verdict"), a3$verdict, paste0(basename(paths$a3_verdicts), ": verdict")),
    row("Amendment 3 combined share (hits plus newly explained, over answered)", num(as.numeric(a3v("combined share"))), paste0(basename(paths$a3_share), ": combined share")),
    row("Amendment 3 mask bar", a3v("threshold"), paste0(basename(paths$a3_share), ": threshold")),
    row("Amendment 3 cadence mask justified", a3v("mask justified"), paste0(basename(paths$a3_share), ": mask justified")),
    row("Amendment 4 verdict", a4$verdict, paste0(basename(paths$a4_decision), ": verdict")),
    row("Amendment 4 reason", a4$reason, paste0(basename(paths$a4_decision), ": reason")),
    row("probe outcome", pr$outcome, paste0(basename(paths$probe_decision), ": outcome")),
    row("probe requests made", pr$requests_made, paste0(basename(paths$probe_decision), ": requests_made")),
    row("probe request cap", pr$request_cap, paste0(basename(paths$probe_decision), ": request_cap"))
  )
}

# The text of the conclusion block of the plan, from the table of ev_conclusion(): prose with no typed number,
# then the table. Returns the lines.
ev_conclusion_text <- function(tbl, concl) {
  v <- function(item) tbl$value[tbl$item == item]
  share <- as.numeric(v("share of the answered top windows explained"))
  bar <- as.numeric(v("bar of the share the statement tests"))
  is_h <- grepl("^Amendment 3 H[0-9a-z]+ verdict$", tbl$item)
  verdicts <- tbl$value[is_h]
  hyp <- sub(" verdict$", "", sub("^Amendment 3 ", "", tbl$item[is_h]))
  reach <- if (share >= bar) "at least" else "less than"
  c(
    paste0("The flipped-search cutoff of the detector search is a signal-to-noise ratio of ", v("noise cutoff (flipped search SNR, detector-wide 99th percentile)"),
           ": the flipped tail at or below it is noise."),
    paste0("Known minor planets at or brighter than the physical brightness limit explain ", v("top windows explained by an asteroid at or brighter than the limit"),
           " of the ", v("top windows answered"), " answered top windows (share ", v("share of the answered top windows explained"),
           "), which is ", reach, " the bar of ", v("bar of the share the statement tests"), "."),
    paste0("The other ", v("top windows left unexplained"), " windows are unexplained. The three hypotheses tested on them ended ",
           paste(paste0(hyp, " ", verdicts), collapse = ", "), "; the poor-orbit test (Amendment 4) ended ", v("Amendment 4 verdict"),
           " (", v("Amendment 4 reason"), "); the probe of the filter (", v("probe requests made"), " of at most ", v("probe request cap"),
           " requests) ended ", v("probe outcome"), "."),
    paste0("Amendment 3's combined share is ", v("Amendment 3 combined share (hits plus newly explained, over answered)"), " against the bar of ",
           v("Amendment 3 mask bar"), "; whether a cadence mask is justified: ", v("Amendment 3 cadence mask justified"), "."),
    "",
    "| Fact | Value | Read from |",
    "|---|---|---|",
    paste0("| ", tbl$item, " | ", tbl$value, " | ", tbl$source, " |")
  )
}

# Replace the lines between the markers `<!-- BEGIN <name> -->` and `<!-- END <name> -->` of a document.
ev_fill_block <- function(lines, name, text) {
  b <- which(lines == paste0("<!-- BEGIN ", name, " -->"))
  e <- which(lines == paste0("<!-- END ", name, " -->"))
  if (length(b) != 1L || length(e) != 1L || e < b) cli::cli_abort("The document needs one BEGIN and one END marker for {.val {name}}.")
  c(lines[seq_len(b)], text, lines[e:length(lines)])
}

# ---- post hoc: the track fit (plans/0022-flipped-tail.md, "Post hoc") ---------------------------
# What the former scripts/posthoc_flipped_tail_tracks.R computed: per declination group of the reproduced TOP stars,
# the straight-line fit of event time on right ascension and a permutation p-value, and the same grouping
# on the first `track_ctrl_n` reproduced CTRL stars (with a finite event time) for scale. Written after the
# pre-registered result was known, so it is not part of the decision rule. `core` is the ft_core list.
ev_posthoc_tracks <- function(stars_first_file, core) {
  x <- ev_read(stars_first_file)
  top <- x[x$cohort == "TOP" & x$reproduced %in% TRUE, ]
  ctrl <- x[x$cohort == "CTRL" & x$reproduced %in% TRUE & is.finite(x$dom_time), ]
  tr <- ft_track_fit(top$ra, top$dec, top$dom_time, gap = core$track_gap_deg, min_n = core$track_min_n,
                     n_perm = core$track_n_perm, seed = core$seed)
  k <- seq_len(core$track_ctrl_n)
  tr_ctrl <- ft_track_fit(ctrl$ra[k], ctrl$dec[k], ctrl$dom_time[k], gap = core$track_gap_deg, min_n = core$track_min_n,
                          n_perm = core$track_n_perm, seed = core$seed)
  tr$cohort <- "TOP"
  if (nrow(tr_ctrl) > 0L) tr_ctrl$cohort <- "CTRL"
  rbind(tr, tr_ctrl)
}
