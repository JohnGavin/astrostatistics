testthat::local_edition(3)

# plans/0031-confirm-cap.md: the confirmation cutoff with a capped spread, checked on sectors it was not designed on.
# Written before R/confirm_fresh.R. Nothing here touches TIC 4206066, the survey cutoff or R/confirm.R.

cfgc <- function(...) {
  x <- stage_cfg(CONFIG, CONFIG_STAGES$confirm)
  mods <- list(...)
  x[names(mods)] <- mods
  x
}
cfgf <- function(...) {
  x <- stage_cfg(CONFIG, CONFIG_STAGES$confirm_fresh)
  mods <- list(...)
  x[names(mods)] <- mods
  x
}
cfgs <- function() stage_cfg(CONFIG, CONFIG_STAGES$search)
cfgcal <- function() stage_cfg(CONFIG, CONFIG_STAGES$calibrate)
astropy_ok <- function() {
  testthat::skip_if_not(reticulate::py_module_available("astropy"), "astropy is not available")
}

# The code of R/confirm_fresh.R without comments (deparsed), for the text guards.
fresh_code_text <- function() {
  exprs <- parse(file.path(project_root, "R", "confirm_fresh.R"), keep.source = FALSE)
  paste(vapply(exprs, function(e) paste(deparse(e), collapse = "\n"), character(1)), collapse = "\n")
}

# ---- synthetic statistics -------------------------------------------------------------------------
# `n_derive` + `n_check` stars with the columns confirm_eligible() returns (tessmag, camera, period, class).
fk_ids <- function(n_derive = 400L, n_check = 400L, cfg = cfgc()) {
  n <- n_derive + n_check
  w <- cfg$confirm_window_d
  ids <- tibble::tibble(
    tic_id = 1000 + seq_len(n),
    half = rep(c("derive", "check"), c(n_derive, n_check)),
    tessmag = withr::with_seed(7, stats::runif(n, 8, 12)),
    camera = rep(1:4, length.out = n),
    period_d = withr::with_seed(8, stats::runif(n, cfg$confirm_range_d[1] + w, cfg$confirm_range_d[2] - w)),
    t0_u = withr::with_seed(9, stats::runif(n))
  )
  ids$class <- confirm_class(ids$tessmag, confirm_class_breaks(ids$tessmag, cfg$confirm_n_classes))
  ids
}

# Real statistic rows from a "raw" z (s = med + mad * zraw), so z = (s - med) / mad under the old rule; `mad` may be
# a vector (a small value puts a star under the old rule's floor).
fk_stats <- function(ids, zraw, med = 3, mad = 0.3, kind = "real", depth = NA_real_) {
  tibble::tibble(tic_id = ids$tic_id, half = ids$half, class = ids$class, camera = ids$camera, period_d = ids$period_d,
                 kind = kind, depth = depth, t0 = NA_real_, s = med + mad * zraw, med_off = med, mad_off = mad, n_off = 23L)
}

# 0030's z for those rows (its rule), as confirm_cutoffs_tables() expects it in the `z` column.
old_z <- function(st, cfg = cfgc()) {
  ok <- st$mad_off > 0 & st$mad_off >= cfg$confirm_mad_floor * abs(st$med_off)
  ifelse(ok, (st$s - st$med_off) / st$mad_off, NA_real_)
}

# ---- 1. the cap ------------------------------------------------------------------------------------
test_that("the cap: a floor on the spread, exact where the spread is large, never above the raw z, undefined without a median", {
  cfg <- cfgc()
  f <- cfg$confirm_mad_floor
  m <- 4
  nm <- cfg$confirm_min_off_windows + 5L
  # mad = 0: finite z = (s - m) / (f m)
  expect_equal(confirm_z_rule(7, m, 0, nm, "cap", cfg), (7 - m) / (f * m))
  # mad at or above f m: exactly the raw z, and 0030's z
  for (mad in c(f * m, 0.3, 1.5)) {
    expect_identical(confirm_z_rule(7, m, mad, nm, "cap", cfg), (7 - m) / mad)
    expect_identical(confirm_z_rule(7, m, mad, nm, "cap", cfg), confirm_z_rule(7, m, mad, nm, "undefined", cfg))
  }
  # 0 < mad < f m and s >= m: capped z <= raw, strictly below when s > m (property test)
  withr::with_seed(11, {
    n <- 300
    med <- stats::runif(n, 1, 10)
    mad <- stats::runif(n, 1e-4, 0.999) * f * med
    s <- med + stats::runif(n, 0, 20)
    s[1:20] <- med[1:20]
    zc <- confirm_z_rule(s, med, mad, rep(nm, n), "cap", cfg)
    raw <- (s - med) / mad
    expect_true(all(is.finite(zc)))
    expect_true(all(zc <= raw + 1e-12))
    expect_true(all(zc[s > med] < raw[s > med]))
    expect_identical(zc[s == med], rep(0, sum(s == med)))
  })
  # undefined: median not positive; too few finite windows; no statistic
  expect_true(is.na(confirm_z_rule(7, 0, 0.3, nm, "cap", cfg)))
  expect_true(is.na(confirm_z_rule(7, -1, 0.3, nm, "cap", cfg)))
  expect_true(is.na(confirm_z_rule(7, m, 0.3, cfg$confirm_min_off_windows - 1L, "cap", cfg)))
  expect_true(is.finite(confirm_z_rule(7, m, 0.3, cfg$confirm_min_off_windows, "cap", cfg)))
  expect_true(is.na(confirm_z_rule(NA_real_, m, 0.3, nm, "cap", cfg)))
  expect_true(is.na(confirm_z_rule(7, NA_real_, 0.3, nm, "cap", cfg)))
  expect_true(is.na(confirm_z_rule(7, m, NA_real_, nm, "cap", cfg)))
  # the old rule: undefined below the floor and at zero spread (0030)
  expect_true(is.na(confirm_z_rule(7, m, 0.5 * f * m, nm, "undefined", cfg)))
  expect_true(is.na(confirm_z_rule(7, m, 0, nm, "undefined", cfg)))
  expect_error(confirm_z_rule(7, m, 0.3, nm, "other", cfg), "rule")
  # vectorised: one z per input
  expect_length(confirm_z_rule(c(5, 6, 7), m, 0.3, nm, "cap", cfg), 3L)
})

# ---- 2. the old rule is reproducible ---------------------------------------------------------------
test_that("rule 'undefined' reproduces plan 0030's committed table from its committed statistics", {
  if (!expect_tracked(file.path(project_root, "plans", "confirm_stats.csv"))) return(invisible())
  st <- utils::read.csv(file.path(project_root, "plans", "confirm_stats.csv"), stringsAsFactors = FALSE)
  old <- utils::read.csv(file.path(project_root, "plans", "confirm_cutoffs.csv"), stringsAsFactors = FALSE)
  cfg <- cfgc()
  breaks <- c(old$tessmag_lo[old$scope == "overall"], old$tessmag_hi[old$scope != "overall"])
  expect_length(breaks, cfg$confirm_n_classes + 1L)
  # the committed z is what the rule gives from its own columns
  z0 <- confirm_z_rule(st$s, st$med_off, st$mad_off, st$n_off, "undefined", cfg)
  expect_identical(is.na(z0), is.na(st$z))
  expect_equal(z0[!is.na(z0)], st$z[!is.na(st$z)], tolerance = 1e-9)
  new <- confirm_recompute(st, breaks, cfg, "undefined", 98L, "QLP binned to 10 min", "post hoc: test")
  a <- new$cutoffs
  expect_identical(a$scope, old$scope)
  expect_identical(a$verdict, old$verdict)
  expect_identical(a$reason, old$reason)
  expect_identical(as.integer(a$n_derive), as.integer(old$n_derive))
  expect_identical(as.integer(a$n_undefined_derive), as.integer(old$n_undefined_derive))
  expect_lt(max(abs(a$far_target - old$far_target)), 1e-12)
  expect_lt(max(abs(a$sector_far - old$sector_far)), 1e-12)
  expect_identical(a$usable[1], FALSE)
  # the capped rule on the same statistics defines z for the stars the floor removed
  cap <- confirm_recompute(st, breaks, cfg, "cap", 98L, "QLP binned to 10 min", "post hoc: test")
  expect_lt(cap$cutoffs$n_undefined_derive[1], a$n_undefined_derive[1])
})

test_that("rule 'undefined' equals plan 0030's tables where a cutoff exists (every column but sector and cadence)", {
  cfg <- cfgc()
  ids <- fk_ids()
  nd <- sum(ids$half == "derive")
  nc <- sum(ids$half == "check")
  zraw <- c(withr::with_seed(21, stats::rexp(nd)), withr::with_seed(22, stats::rexp(nc)))
  mad <- rep(0.3, length(zraw))
  mad[c(3, 9, 15, nd + 4, nd + 8)] <- 0.01 # under the floor of 0.05 * 3: undefined under the old rule
  real <- fk_stats(ids, zraw, mad = mad)
  chk <- ids[ids$half == "check", ]
  inj <- do.call(rbind, lapply(c(1e-3, 1e-2), function(d) {
    x <- fk_stats(chk, if (d > 5e-3) rep(40, nc) else withr::with_seed(23, stats::rexp(nc)), kind = "injected", depth = d)
    x$t0 <- 0
    x
  }))
  st <- dplyr::bind_rows(real, inj)
  st0 <- st
  st0$z <- old_z(st)
  ref <- confirm_cutoffs_tables(st0, ids, cfg, cfgs())
  expect_true(ref$cutoffs$usable[1] || !is.na(ref$cutoffs$cutoff_z[1])) # a cutoff exists
  new <- confirm_recompute(st, confirm_class_breaks(ids$tessmag, cfg$confirm_n_classes), cfg, "undefined", 98L,
                           "same", "fresh: test")
  same <- setdiff(names(ref$cutoffs), c("sector", "cadence", "usable"))
  expect_equal(as.data.frame(new$cutoffs[, same]), as.data.frame(ref$cutoffs[, same]))
  expect_identical(new$cutoffs$usable, ref$cutoffs$usable)
  expect_equal(as.data.frame(new$by_camera), as.data.frame(ref$by_camera))
  expect_equal(as.data.frame(new$power), as.data.frame(ref$power))
  expect_gt(nrow(new$power), 0L)
})

# ---- 3. fresh stars are fresh -----------------------------------------------------------------------
test_that("the fresh sample never holds a claimed or already sampled star, is seeded and uses no statistic", {
  tl <- tibble::tibble(tic_id = 9e6 + seq_len(500), ra = 1, dec = 2)
  claims <- tl$tic_id[c(3, 4, 5, 100, 200)]
  sampled <- tl$tic_id[c(4, 6, 7, 8, 300, 301)]
  s <- confirm_fresh_sample(tl, claims, sampled, 100L, 4031L)
  expect_identical(nrow(s), 100L)
  expect_false(any(s$tic_id %in% c(claims, sampled)))
  expect_identical(confirm_fresh_sample(tl, claims, sampled, 100L, 4031L), s)
  other <- confirm_fresh_sample(tl, claims, sampled, 100L, 1L)
  expect_false(identical(other$tic_id, s$tic_id))
  # the exclusions are counted: claims first, then sampled stars not already counted
  rm <- attr(s, "removed")
  expect_identical(rm[["n_list"]], 500L)
  expect_identical(rm[["n_removed_claims"]], 5L)
  expect_identical(rm[["n_removed_sampled"]], 5L)
  # it takes the first n of one seeded shuffle of what remains: a smaller n is a prefix
  expect_identical(confirm_fresh_sample(tl, claims, sampled, 40L, 4031L)$tic_id, s$tic_id[1:40])
  # no statistic enters: the only inputs are the list, the two exclusion lists, n and the seed
  expect_identical(names(formals(confirm_fresh_sample)), c("target_list", "exclude_claims", "exclude_sampled", "n", "seed"))
  expect_error(confirm_fresh_sample(tl, claims, sampled, 600L, 1L), "Cannot sample")
})

# ---- 4. part A is never usable -----------------------------------------------------------------------
write_prereg_f <- function(dir, csv, sectors = "6;32;98", period = 11.2) {
  pre <- file.path(dir, "confirm_prereg_t.csv")
  utils::write.csv(data.frame(tic_id = 5, signal = "X", named_period_d = period, sectors = sectors,
                              cutoff_file = basename(csv), cutoff_sha256 = file_sha256(csv),
                              owner_decision = "owner decision"), pre, row.names = FALSE)
  writeLines(paste(file_sha256(pre), basename(pre), sep = "  "), file.path(dir, "confirm_prereg_t.sha256"))
  pre
}

# A table that PASSes, labelled with `evidence`, standing for three sectors; the gate's inputs.
gate_setup <- function(dir, evidence) {
  cfg <- cfgc()
  ids <- fk_ids()
  p <- confirm_sector_far(cfg$confirm_far, cfg$confirm_n_sectors, cfg$confirm_min_sectors)
  nd <- sum(ids$half == "derive")
  nc <- sum(ids$half == "check")
  br <- confirm_class_breaks(ids$tessmag, cfg$confirm_n_classes)
  zd <- seq(0.1, 5, length.out = nd)
  first <- confirm_recompute(fk_stats(ids, c(zd, rep(0, nc)), mad = 0.3), br, cfg, "cap", 98L, "cad", evidence)
  cut <- first$cutoffs$cutoff_z[1]
  ex <- round(p * nc)
  flag <- seq_len(nc) %% ceiling(nc / ex) == 0
  zc <- ifelse(flag, cut + 1, cut - 1)
  one <- function(sec) confirm_recompute(fk_stats(ids, c(zd, zc), mad = 0.3), br, cfg, "cap", sec, "cad", evidence)
  tabs <- do.call(rbind, lapply(c(6L, 32L, 98L), function(s) as.data.frame(one(s)$cutoffs)))
  csv <- file.path(dir, "confirm_cutoffs.csv")
  ev_csv(tabs, csv, na = "NA")
  list(cfg = cfg, csv = csv, cut = cut, tabs = tabs)
}

test_that("a table whose evidence is post hoc is never usable, whatever its verdict, and the gate refuses it", {
  d <- withr::local_tempdir()
  ph <- gate_setup(d, "post hoc: rule chosen after seeing these stars")
  ov <- ph$tabs[ph$tabs$scope == "overall", ]
  expect_true(all(ov$verdict == "PASS"))
  expect_true(all(ov$usable == FALSE))
  expect_true(all(grepl("^post hoc", ov$usable_reason)))
  pre <- confirm_prereg_read(write_prereg_f(d, ph$csv), file.path(d, "confirm_prereg_t.sha256"), file.path(d, "r.csv"))
  stats <- tibble::tibble(sector = c(6L, 32L, 98L), cadence = "cad", tessmag = 10, z = ph$cut + 1)
  g <- confirm_gate(stats, confirm_cutoffs_read(ph$csv), pre, ph$cfg)
  expect_identical(g$verdict, "INDETERMINATE")
  expect_match(g$reason, "no usable cutoff")
  # the control: the same statistics with a fresh table decide (usable follows the PASS)
  d2 <- withr::local_tempdir()
  fr <- gate_setup(d2, "fresh: stars and sectors not seen when the rule was fixed")
  ov2 <- fr$tabs[fr$tabs$scope == "overall", ]
  expect_true(all(ov2$verdict == "PASS"))
  expect_true(all(ov2$usable == TRUE))
  pre2 <- confirm_prereg_read(write_prereg_f(d2, fr$csv), file.path(d2, "confirm_prereg_t.sha256"), file.path(d2, "r.csv"))
  g2 <- confirm_gate(stats, confirm_cutoffs_read(fr$csv), pre2, fr$cfg)
  expect_identical(g2$verdict, "CONFIRMED")
})

# ---- 5. guard carried from 0030 -----------------------------------------------------------------------
fresh_targets <- function(names) names[grepl("^confirm_(fresh|posthoc)", names)]

test_that("no new target reads the survey cutoff, a control setting or the gate", {
  if (!expect_tracked(file.path(project_root, "_targets.R"))) return(invisible())
  net <- withr::with_dir(project_root, targets::tar_network(targets_only = TRUE, outdated = FALSE))
  ed <- net$edges
  upstream <- function(node) {
    seen <- character()
    todo <- node
    while (length(todo) > 0) {
      parents <- setdiff(ed$from[ed$to %in% todo], seen)
      seen <- c(seen, parents)
      todo <- parents
    }
    seen
  }
  mine <- fresh_targets(net$vertices$name)
  expect_true(all(c("confirm_fresh_stats", "confirm_fresh_cutoffs", "confirm_posthoc") %in% mine))
  for (t in mine) {
    up <- upstream(t)
    expect_identical(grep("threshold|signal_b_cutoff|cfg_control|control_cutoff", up, value = TRUE), character(0), info = t)
  }
  expect_gt(length(upstream("confirm_fresh_cutoffs")), 5L)
  # falsification: signal B's search does read the survey cutoff
  expect_true("threshold" %in% upstream("signal_b_search_result"))
  man <- withr::with_dir(project_root, targets::tar_manifest(fields = c("name", "command")))
  expect_false(any(grepl("confirm_gate\\(", man$command)))
  # plan 0030's targets do not read the new stage
  old <- man[grepl("^confirm_", man$name) & !grepl("^confirm_(fresh|posthoc)", man$name), ]
  expect_false(any(grepl("cfg_confirm_fresh", old$command)))
})

test_that("R/confirm_fresh.R never mentions the survey cutoff", {
  txt <- fresh_code_text()
  expect_gt(nchar(txt), 1000L)
  expect_false(grepl("control_cutoff_metric|flipped_q|signal_b_cutoff|threshold", txt))
})

# ---- 6. settings --------------------------------------------------------------------------------------
test_that("every new key is in the confirm_fresh stage, plan 0030's stage is unchanged, no value is typed in R/confirm_fresh.R", {
  new_keys <- c("confirm_spread_rule", "confirm_fresh_sectors", "confirm_fresh_n", "confirm_fresh_seed",
                "confirm_target_list_pattern", "confirm_fetch_max_hours", "confirm_fetch_max_fail_share",
                "confirm_ref_exptime_s")
  expect_true("confirm_fresh" %in% names(CONFIG_STAGES))
  expect_setequal(CONFIG_STAGES$confirm_fresh, new_keys)
  expect_true(all(new_keys %in% names(CONFIG)))
  expect_identical(intersect(new_keys, CONFIG_STAGES$confirm), character(0))
  expect_identical(CONFIG$confirm_spread_rule, "cap")
  expect_identical(CONFIG$confirm_mad_floor, 0.05)
  # every confirm_ key of CONFIG is in one of the two stages
  all_keys <- grep("^confirm_", names(CONFIG), value = TRUE)
  expect_identical(setdiff(all_keys, c(CONFIG_STAGES$confirm, CONFIG_STAGES$confirm_fresh)), character(0))
  # no setting value typed in R/confirm_fresh.R
  pd <- utils::getParseData(parse(file.path(project_root, "R", "confirm_fresh.R"), keep.source = TRUE))
  nums <- suppressWarnings(as.numeric(sub("L$", "", pd$text[pd$token == "NUM_CONST"])))
  strs <- gsub("^[\"']|[\"']$", "", pd$text[pd$token == "STR_CONST"])
  vals <- unlist(Filter(is.numeric, CONFIG[new_keys]), use.names = FALSE)
  expect_identical(intersect(nums, setdiff(as.numeric(vals), c(0, 1, 2))), numeric(0))
  expect_false(CONFIG$confirm_target_list_pattern %in% strs)
  # "cap" is the rule's name (code vocabulary, like "real" / "injected"); the code never picks the rule itself
  expect_false(grepl("rule = \"cap\"", fresh_code_text(), fixed = TRUE))
  expect_false(grepl("rule = \"undefined\"", fresh_code_text(), fixed = TRUE))
})

# ---- fetch: failures are recorded, not dropped ---------------------------------------------------------
# a 30-minute light curve of `n_orbit` cadences in each of two orbits; the step is built so the raw median spacing is
# just under `step_s` seconds
syn_lc <- function(tic = 1, step_s = 1800, n_orbit = 648L, sd = 1e-3, seed = 1, gap_d = 14) {
  dt <- (step_s - 1e-4) / 86400
  t1 <- 1325.3 + (seq_len(n_orbit) - 1) * dt
  time <- c(t1, t1 + gap_d)
  n <- length(time)
  tibble::tibble(tic_id = tic, time = time, flux = withr::with_seed(seed, 1 + stats::rnorm(n, 0, sd)),
                 flux_err = sd, quality = 0L)
}
fake_item <- function(tic, sector, tessmag = 10, status = "ok", step_s = 1800) {
  lc <- if (identical(status, "ok")) syn_lc(tic, step_s, seed = as.integer(tic %% 1000)) else NULL
  list(manifest = tibble::tibble(tic_id = tic, status = status, bytes = 100, seconds = 1.5, tessmag = tessmag, camera = 2,
                                 message = if (identical(status, "ok")) NA_character_ else "HTTP 404"),
       cadences = lc, quality_bits = NULL, quality_cadences = NULL)
}

test_that("a failed fetch is recorded with its reason and counted in the cutoff table's excluded count", {
  cfg <- cfgc()
  cf <- cfgf(confirm_fresh_sectors = 6L)
  tl_ids <- 4e6 + 1:40
  fake_fetch <- function(tic_id, sector, cfg) {
    if (tic_id == tl_ids[5]) stop("boom: connection reset")
    fake_item(tic_id, sector, tessmag = 8 + (tic_id %% 7))
  }
  stars <- tibble::tibble(sector = 6L, tic_id = tl_ids)
  items <- lapply(seq_len(nrow(stars)), function(i) confirm_fresh_fetch_one(stars[i, ], stage_cfg(CONFIG, CONFIG_STAGES$fetch), fake_fetch))
  expect_identical(items[[5]]$manifest$status, "fetch_error")
  expect_match(items[[5]]$manifest$message, "boom")
  expect_identical(items[[5]]$manifest$sector, 6L)
  expect_null(items[[5]]$cadences)
  prep <- dplyr::bind_rows(lapply(items, confirm_fresh_prep_one, cfgs(), cf))
  bad <- prep[prep$tic_id == tl_ids[5], ]
  expect_false(bad$eligible)
  expect_match(bad$reason, "boom")
  expect_identical(nrow(prep), 40L)
  expect_identical(sum(prep$eligible), 39L)
  expect_true(all(prep$exptime_s[prep$eligible] == 1800))
  # one more bad star: no header magnitude
  # the cutoff table says how many stars were sampled, failed and entered the null
  status <- confirm_fresh_sector_status(prep, cf)
  expect_identical(status$n_fetch_failed, 1L)
  expect_true(status$scored)
  ids <- confirm_fresh_eligible(prep, status, cfg)
  expect_identical(nrow(ids), 39L)
  expect_false(tl_ids[5] %in% ids$tic_id)
  st <- fk_stats(ids, withr::with_seed(5, stats::rexp(nrow(ids))))
  st$sector <- 6L
  removed <- tibble::tibble(sector = 6L, n_list = 100L, n_removed_claims = 2L, n_removed_sampled = 3L)
  out <- confirm_fresh_cutoff_tables(st, ids, prep, removed, cfg, cf, cfgs())
  ov <- out$cutoffs[out$cutoffs$scope == "overall", ]
  expect_identical(ov$n_sampled, 40L)
  expect_identical(ov$n_fetch_failed, 1L)
  expect_identical(ov$n_eligible, 39L)
  expect_identical(ov$n_removed_claims, 2L)
  expect_identical(ov$n_removed_sampled, 3L)
  expect_identical(ov$sector, 6L)
  expect_identical(ov$cadence, "QLP 1800 s binned to 10 min")
  # a fetch that raises is a recorded status, never a silently shorter list
  expect_identical(nrow(items[[5]]$manifest), 1L)
})

test_that("a star fetched ok with no cadence left after reduction is ineligible with that reason, not 'no message'", {
  empty <- function(tic_id, sector, cfg) {
    it <- fake_item(tic_id, sector)
    it$cadences <- it$cadences[0, ]
    it
  }
  item <- confirm_fresh_fetch_one(tibble::tibble(sector = 6L, tic_id = 4e6 + 1), stage_cfg(CONFIG, CONFIG_STAGES$fetch), empty)
  expect_identical(item$manifest$status, "ok")
  pr <- confirm_fresh_prep_one(item, cfgs(), cfgf())
  expect_false(pr$eligible)
  expect_match(pr$reason, "no cadence left after reduction")
  expect_false(grepl("no message", pr$reason))
})

test_that("a sector with too many failed fetches, or too many missing magnitudes, is not scored", {
  cf <- cfgf()
  mk <- function(n, n_fail, n_notess) {
    tibble::tibble(sector = 6L, tic_id = seq_len(n), status = c(rep("download_failed", n_fail), rep("ok", n - n_fail)),
                   message = NA_character_, bytes = 1, seconds = 1,
                   tessmag = c(rep(NA_real_, n_fail), rep(10, n - n_fail - n_notess), rep(NA_real_, n_notess)),
                   camera = 1, exptime_s = 1800, n_binned = 900L,
                   eligible = FALSE, reason = NA_character_)
  }
  ok <- confirm_fresh_sector_status(mk(100, 20, 0), cf) # exactly the share: not more than
  expect_true(ok$scored)
  bad <- confirm_fresh_sector_status(mk(100, 21, 0), cf)
  expect_false(bad$scored)
  expect_match(bad$reason, "fetch failures")
  ok2 <- confirm_fresh_sector_status(mk(100, 0, 20), cf)
  expect_true(ok2$scored)
  bad2 <- confirm_fresh_sector_status(mk(100, 0, 21), cf)
  expect_false(bad2$scored)
  expect_match(bad2$reason, "no magnitude in the header")
  # the shares: failures of all sampled; missing magnitudes of the fetched
  expect_equal(bad$fail_share, 0.21)
  expect_equal(bad2$no_tessmag_share, 0.21)
  # the missing-magnitude share is of the fetched stars, not of all sampled
  half <- confirm_fresh_sector_status(mk(100, 10, 18), cf) # 18 of the 90 fetched = 0.2: not more than
  expect_true(half$scored)
  expect_equal(half$no_tessmag_share, 0.2)
  # an unscored sector gives an INDETERMINATE overall row with no cutoff and no usable table
  prep <- mk(100, 21, 0)
  prep$eligible <- prep$status == "ok"
  ids <- confirm_fresh_eligible(prep, confirm_fresh_sector_status(prep, cf), cfgc())
  expect_identical(nrow(ids), 0L)
  out <- confirm_fresh_cutoff_tables(fk_stats(fk_ids(2, 2), 1)[0, ], ids, prep,
                               tibble::tibble(sector = 6L, n_list = 10L, n_removed_claims = 0L, n_removed_sampled = 0L),
                               cfgc(), cfgf(confirm_fresh_sectors = 6L), cfgs())
  ov <- out$cutoffs[out$cutoffs$scope == "overall", ]
  expect_identical(ov$verdict, "INDETERMINATE")
  expect_false(ov$usable)
  expect_true(is.na(ov$cutoff_z))
  expect_match(ov$reason, "fetch failures")
})

test_that("the fresh eligible stars are drawn as confirm_eligible() draws them", {
  prep <- tibble::tibble(sector = 32L, tic_id = 7e6 + c(5, 3, 9, 1, 8, 2, 7, 4, 6, 10), status = "ok", message = NA_character_,
                         bytes = 1, seconds = 1, tessmag = c(8, 9, 10, 11, 12, 8.5, 9.5, 10.5, 11.5, NA),
                         camera = rep(1:2, 5), exptime_s = 600, n_binned = c(900L, 900L, 100L, rep(900L, 7)),
                         eligible = NA, reason = NA_character_)
  prep$eligible <- is.finite(prep$tessmag) & prep$n_binned >= cfgs()$min_binned_points
  st <- confirm_fresh_sector_status(prep, cfgf())
  ids <- confirm_fresh_eligible(prep, st, cfgc())
  expect_setequal(ids$tic_id, prep$tic_id[prep$eligible])
  expect_identical(ids$tic_id, sort(ids$tic_id))
  stars <- tibble::tibble(tic_id = prep$tic_id, search_status = ifelse(prep$eligible, "ok", "x"), tessmag = prep$tessmag,
                          camera = prep$camera)
  ref <- confirm_eligible(stars, tibble::tibble(tic_id = numeric(), flagged = logical()), numeric(), cfgc())
  expect_identical(ids$half, ref$half)
  expect_identical(ids$period_d, ref$period_d)
  expect_identical(ids$t0_u, ref$t0_u)
  expect_true(all(ids$sector == 32L))
})

# ---- 8. scaled preparation ----------------------------------------------------------------------------
test_that("the segment minimum is scaled to the cadence and rounded: 80 at 1800 s, 240 at 600 s, both orbits kept", {
  cs <- cfgs()
  cf <- cfgf()
  lc <- syn_lc()
  raw_s <- stats::median(diff(lc$time)) * 86400
  expect_lt(raw_s, 1800) # the spacing is just under 1800 s ...
  expect_gt(raw_s, 1799.9)
  expect_identical(as.integer(ceiling(cs$seg_min_points * cf$confirm_ref_exptime_s / raw_s)), 81L) # ... which unrounded gives 81
  p <- confirm_fresh_prepare(lc, cs, cf)
  expect_identical(p$exptime_s, 1800)
  expect_identical(p$cfg$seg_min_points, 80L)
  expect_identical(confirm_fresh_prepare(syn_lc(step_s = 600, n_orbit = 1944L), cs, cf)$cfg$seg_min_points, 240L)
  # unscaled settings drop both orbits (648 cadences each, fewer than 720); the scaled ones keep both
  nl0 <- prepare_lc(lc$time, lc$flux, lc$flux_err, cs$seg_gap_days, cs$seg_min_points, cs$seg_edge_trim_days)
  b0 <- bin_lightcurve(nl0$time, nl0$flux, nl0$err, width = cs$bin_minutes / 1440)
  expect_lt(nrow(b0), cs$min_binned_points)
  expect_gte(nrow(p$b), cs$min_binned_points)
  expect_identical(length(unique(p$nl$segment)), 2L)
  # a light curve with no usable cadence spacing leaves the settings as they are
  expect_identical(confirm_fresh_prepare(lc[1, ], cs, cf)$cfg$seg_min_points, cs$seg_min_points)
})

test_that("confirm_fresh_stats_one scales the preparation and records the cadence and the transits covered", {
  astropy_ok()
  cs <- cfgs()
  cf <- cfgf()
  row <- tibble::tibble(tic_id = 1, sector = 6L, half = "derive", class = 1L, camera = 1L, tessmag = 10, period_d = 11.2,
                        t0_u = 0.5)
  out <- confirm_fresh_stats_one(row, syn_lc(), cs, cfgcal(), cfgc(), cf)
  expect_identical(nrow(out), 1L)
  expect_identical(out$kind, "real")
  expect_identical(out$sector, 6L)
  expect_identical(out$exptime_s, 1800)
  expect_false(grepl("binned points", out$reason %||% ""))
  expect_true(out$n_off >= 15L)
  expect_true(out$n_transits >= 1L && out$n_transits <= 3L)
  expect_true(all(c("z", "z_0030", "med_off", "mad_off", "s") %in% names(out)))
  expect_identical(out$z, confirm_z_rule(out$s, out$med_off, out$mad_off, out$n_off, cf$confirm_spread_rule, cfgc()))
  # a check star carries an injected row per depth
  chk <- confirm_fresh_stats_one(transform(row, half = "check"), syn_lc(), cs, cfgcal(), cfgc(), cf)
  expect_identical(nrow(chk), 1L + length(cfgcal()$inj_depths))
  # the 0030 function on the same light curve, unscaled, finds nothing to search
  old <- confirm_stats_one(row[, c("tic_id", "half", "class", "camera", "period_d", "t0_u")], syn_lc(), cs, cfgcal(), cfgc())
  expect_true(old$undefined)
  expect_match(old$reason, "binned points")
  # a light curve with another star's rows is refused
  expect_error(confirm_fresh_stats_one(row, transform(syn_lc(), tic_id = 2), cs, cfgcal(), cfgc(), cf), "wrong star")
})

# ---- cost ----------------------------------------------------------------------------------------------
test_that("the fetch projection compares the first timed fetches with the limit", {
  cf <- cfgf()
  fast <- confirm_fetch_projection(rep(0.5, 50), 2000L, 8L, cf)
  expect_false(fast$over)
  expect_equal(fast$hours, 0.5 * 2000 / 8 / 3600)
  slow <- confirm_fetch_projection(rep(60, 50), 2000L, 8L, cf)
  expect_true(slow$over)
  expect_error(confirm_fetch_projection(numeric(), 2000L, 8L, cf), "timed")
})

# ---- the capped / not capped report ----------------------------------------------------------------------
test_that("the unjudged report splits the check half by capped / not capped, n_off and transits covered", {
  cfg <- cfgc()
  ids <- fk_ids()
  nd <- sum(ids$half == "derive")
  nc <- sum(ids$half == "check")
  zraw <- c(withr::with_seed(31, stats::rexp(nd)), withr::with_seed(32, stats::rexp(nc)))
  mad <- rep(0.3, length(zraw))
  cap_idx <- c(nd + (1:50)) # 50 check stars sit under the floor (0.05 * 3 = 0.15)
  mad[cap_idx] <- 0.1
  st <- fk_stats(ids, zraw, mad = mad)
  st$n_transits <- rep(1:3, length.out = nrow(st))
  out <- confirm_recompute(st, confirm_class_breaks(ids$tessmag, cfg$confirm_n_classes), cfg, "cap", 6L, "cad", "fresh: t")
  r <- out$report
  expect_true(all(c("by", "group", "n", "k", "share") %in% names(r)))
  sp <- r[r$by == "spread", ]
  expect_identical(sp$n[sp$group == "capped"], 50L)
  expect_identical(sp$n[sp$group == "not capped"], as.integer(nc - 50L))
  expect_identical(out$cutoffs$n_capped_check[1], 50L)
  expect_identical(out$cutoffs$n_capped_derive[1], 0L)
  expect_true(all(c("n_off", "transits") %in% r$by))
  expect_identical(sum(r$n[r$by == "transits"]), as.integer(nc))
  # under the old rule nothing is capped: the stars under the floor are undefined instead
  out0 <- confirm_recompute(st, confirm_class_breaks(ids$tessmag, cfg$confirm_n_classes), cfg, "undefined", 6L, "cad", "fresh: t")
  expect_identical(out0$cutoffs$n_capped_check[1], 0L)
  expect_identical(out0$cutoffs$n_undefined_check[1], 50L)
})

# ---- 9. plan 0030 untouched ----------------------------------------------------------------------------
test_that("R/confirm.R is byte-identical to origin/main", {
  skip_if_not(nzchar(Sys.which("git")))
  ref <- suppressWarnings(system2("git", c("-C", project_root, "rev-parse", "--verify", "--quiet", "origin/main"),
                                  stdout = TRUE, stderr = FALSE))
  skip_if(length(ref) == 0L, "no origin/main in this checkout")
  d <- system2("git", c("-C", project_root, "diff", "--no-ext-diff", "origin/main", "--", "R/confirm.R"), stdout = TRUE)
  expect_identical(d, character(0))
})
