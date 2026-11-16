testthat::local_edition(3)

# plans/0030-confirm-cutoff.md: a cutoff for confirming one named period, with a stated false-alarm rate.
# Written before R/confirm.R. Nothing here touches TIC 4206066 or the survey cutoff.

cfg_c <- function(...) {
  x <- stage_cfg(CONFIG, CONFIG_STAGES$confirm)
  mods <- list(...)
  x[names(mods)] <- mods
  x
}
cfg_s <- function() stage_cfg(CONFIG, CONFIG_STAGES$search)
cfg_cal <- function() stage_cfg(CONFIG, CONFIG_STAGES$calibrate)

# The code of R/confirm.R without comments (deparsed), for the text guards.
confirm_code_text <- function() {
  exprs <- parse(file.path(project_root, "R", "confirm.R"), keep.source = FALSE)
  paste(vapply(exprs, function(e) paste(deparse(e), collapse = "\n"), character(1)), collapse = "\n")
}

# ---- synthetic stars and statistics ---------------------------------------------------------------
# `n` stars in three brightness classes, half derive and half check, with the columns confirm_eligible() returns.
fake_ids <- function(n_derive = 200L, n_check = 200L, cfg = cfg_c()) {
  n <- n_derive + n_check
  w <- cfg$confirm_window_d
  tibble::tibble(
    tic_id = 1000 + seq_len(n),
    half = rep(c("derive", "check"), c(n_derive, n_check)),
    tessmag = withr::with_seed(7, stats::runif(n, 8, 12)),
    camera = rep(1:4, length.out = n),
    period_d = withr::with_seed(8, stats::runif(n, cfg$confirm_range_d[1] + w, cfg$confirm_range_d[2] - w)),
    t0_u = withr::with_seed(9, stats::runif(n))
  )
}
fake_ids_classed <- function(...) {
  ids <- fake_ids(...)
  br <- confirm_class_breaks(ids$tessmag, cfg_c()$confirm_n_classes)
  ids$class <- confirm_class(ids$tessmag, br)
  ids
}

# One real statistic row per star; the stats table of the pipeline has more columns, these are the ones the tables read.
fake_stats <- function(ids, z) {
  tibble::tibble(tic_id = ids$tic_id, half = ids$half, class = ids$class, camera = ids$camera, period_d = ids$period_d,
                 kind = "real", depth = NA_real_, t0 = NA_real_, s = NA_real_, z = z)
}

p_sector <- function(cfg = cfg_c()) confirm_sector_far(cfg$confirm_far, cfg$confirm_n_sectors, cfg$confirm_min_sectors)

# ---- 1. the gate never reuses the survey cutoff --------------------------------------------------
# a confirm_cutoffs table (the same star population standing in for each of three sectors) written to disk, with the
# overall cutoff of its tables; returns the pieces
fake_gate_setup <- function(dir, z_derive = NULL, z_check = NULL, sectors = c(6L, 32L, 98L)) {
  cfg <- cfg_c()
  ids <- fake_ids_classed()
  p <- p_sector(cfg)
  zd <- if (is.null(z_derive)) seq(0.1, 5, length.out = sum(ids$half == "derive")) else z_derive
  tabs0 <- confirm_cutoffs_tables(fake_stats(ids, c(zd, rep(0, sum(ids$half == "check")))), ids, cfg, cfg_s())
  cut <- tabs0$cutoffs$cutoff_z[tabs0$cutoffs$scope == "overall"]
  nck <- sum(ids$half == "check")
  zc <- if (is.null(z_check)) {
    ex <- round(p * nck)
    flag <- seq_len(nck) %% ceiling(nck / ex) == 0
    ifelse(flag, cut + 1, cut - 1)
  } else z_check
  tabs <- confirm_cutoffs_tables(fake_stats(ids, c(zd, zc)), ids, cfg, cfg_s())
  per_sector <- do.call(rbind, lapply(sectors, function(s) {
    x <- as.data.frame(tabs$cutoffs)
    x$sector <- s
    x
  }))
  csv <- file.path(dir, "confirm_cutoffs.csv")
  ev_csv(per_sector, csv, na = "NA")
  list(cfg = cfg, ids = ids, tabs = tabs, csv = csv, cut = cut)
}

write_prereg <- function(dir, csv, sectors = "6;32;98", period = 11.2, owner = "owner decision 2026-11-20", hash = NULL,
                         stem = "confirm_prereg_t") {
  pre <- file.path(dir, paste0(stem, ".csv"))
  utils::write.csv(data.frame(tic_id = 5, signal = "X", named_period_d = period, sectors = sectors,
                              cutoff_file = basename(csv), cutoff_sha256 = if (is.null(hash)) file_sha256(csv) else hash,
                              owner_decision = owner), pre, row.names = FALSE)
  writeLines(paste(file_sha256(pre), basename(pre), sep = "  "), file.path(dir, paste0(stem, ".sha256")))
  pre
}

# the three sectors' statistics of a target of magnitude 10
gate_stats <- function(cad, z, sectors = c(6L, 32L, 98L), tessmag = 10) {
  tibble::tibble(sector = sectors, cadence = cad, tessmag = tessmag, z = z)
}

test_that("the gate refuses the survey cutoff, a bare number and a threshold table", {
  d <- withr::local_tempdir()
  g <- fake_gate_setup(d)
  pre <- confirm_prereg_read(write_prereg(d, g$csv), file.path(d, "confirm_prereg_t.sha256"), file.path(d, "result.csv"))
  stats <- gate_stats(g$tabs$cutoffs$cadence[1], c(9, 9, 9))
  threshold <- tibble::tibble(metric = c("flipped_q99", "n_flipped"), value = c(52, 800))
  expect_error(confirm_gate(stats, signal_b_cutoff(threshold, "flipped_q99"), pre, g$cfg), "confirm_cutoffs")
  expect_error(confirm_gate(stats, 52, pre, g$cfg), "confirm_cutoffs")
  expect_error(confirm_gate(stats, threshold, pre, g$cfg), "confirm_cutoffs")
  # a confirm_cutoffs table whose source is not the cross-star null is refused too
  bad <- confirm_cutoffs_read(g$csv)
  bad$source <- "survey_flipped_q99"
  expect_error(confirm_gate(stats, bad, pre, g$cfg), "source")
  # the falsification: the same call with the real table decides
  ok <- confirm_gate(stats, confirm_cutoffs_read(g$csv), pre, g$cfg)
  expect_true(ok$verdict %in% c("CONFIRMED", "NOT CONFIRMED", "INDETERMINATE"))
})

test_that("nothing upstream of confirm_cutoffs is the survey cutoff or a control setting", {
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
  expect_true("confirm_cutoffs" %in% net$vertices$name)
  up <- upstream("confirm_cutoffs")
  expect_gt(length(up), 3L)
  expect_identical(grep("threshold|signal_b_cutoff|cfg_control|control_cutoff", up, value = TRUE), character(0))
  # the falsification: signal B's search does read the survey cutoff
  expect_true("threshold" %in% upstream("signal_b_search_result"))
  # and no target calls the gate (plan: defined and tested, not run on real data)
  man <- withr::with_dir(project_root, targets::tar_manifest(fields = c("name", "command")))
  expect_false(any(grepl("confirm_gate\\(", man$command)))
})

test_that("R/confirm.R never mentions the survey cutoff", {
  txt <- confirm_code_text()
  expect_gt(nchar(txt), 1000L)
  expect_false(grepl("control_cutoff_metric|flipped_q|signal_b_cutoff", txt))
})

# ---- 2. the budget -------------------------------------------------------------------------------
test_that("the per-sector rate solves the binomial equation, and k = n = 1 gives alpha", {
  p <- confirm_sector_far(0.01, 3, 2)
  expect_lt(abs(3 * p^2 - 2 * p^3 - 0.01), 1e-10)
  expect_lt(abs(stats::pbinom(1, 3, p, lower.tail = FALSE) - 0.01), 1e-10)
  expect_equal(p, 0.059, tolerance = 0.01)
  expect_equal(confirm_sector_far(0.01, 1, 1), 0.01, tolerance = 1e-10)
  # not Bonferroni (alpha / n would be 0.0033): a 2-of-3 rule allows a larger per-sector rate
  expect_gt(p, 0.01 / 3)
  expect_error(confirm_sector_far(0.01, 2, 3), "k")
  expect_error(confirm_sector_far(1.5, 3, 2), "alpha")
})

# ---- 3. the cutoff rule --------------------------------------------------------------------------
test_that("the cutoff is the smallest observed z whose exact upper bound is at most p", {
  n <- 400L
  z <- seq_len(n)
  p <- 0.06
  conf <- 0.95
  ct <- confirm_cutoff(z, p, conf)
  expect_true(ct$ok)
  # independent: the exact upper bound of k exceedances is <= p exactly when pbinom(k, n, p) <= 1 - conf
  k_ok <- vapply(0:n, function(k) stats::pbinom(k, n, p) <= 1 - conf, logical(1))
  k_max <- max(which(k_ok)) - 1L # the largest k that still qualifies
  expect_identical(ct$k, k_max)
  expect_equal(ct$cutoff, n - k_max + 1) # z >= c holds for k_max values: n - c + 1 = k_max
  expect_equal(ct$n, n)
  expect_equal(ct$estimate, k_max / n)
  expect_lte(ct$ci_hi, p)
  # the next lower value breaks the bound
  worse <- confirm_cutoff(z[z >= ct$cutoff - 1], p, conf) # same z set, but check the bound at c - 1 directly:
  k_lower <- sum(z >= ct$cutoff - 1)
  expect_gt(stats::qbeta(conf, k_lower + 1, n - k_lower), p)
  expect_true(is.list(worse))
  # shuffled input gives the same answer
  expect_identical(confirm_cutoff(withr::with_seed(1, sample(z)), p, conf)$cutoff, ct$cutoff)
  # it is a value that was observed
  expect_true(ct$cutoff %in% z)
})

test_that("no cutoff when no observed value satisfies the bound; never min() of an empty set", {
  z <- c(1, 2, 3)
  ct <- confirm_cutoff(z, 0.001, 0.95)
  expect_false(ct$ok)
  expect_true(is.na(ct$cutoff))
  expect_match(ct$reason, "no observed")
  expect_false(is.null(confirm_cutoff(numeric(), 0.05, 0.95)))
})

# ---- 4. the check can go red ---------------------------------------------------------------------
# exactly `k` exceedances of `cutoff` in each class, the rest below
check_z_by_class <- function(n_per_class, k_per_class, cutoff = 5) {
  cls <- rep(seq_along(n_per_class), n_per_class)
  z <- unlist(Map(function(n, k) c(rep(cutoff + 1, k), rep(cutoff - 1, n - k)), n_per_class, k_per_class))
  list(z = z, class = cls)
}

test_that("the check FAILs at three times the rate, FAILs on one class alone, PASSes at the rate, is INDETERMINATE when small", {
  p <- p_sector()
  conf <- 0.95
  # rate p everywhere: PASS
  at_p <- check_z_by_class(c(130, 130, 130), rep(round(p * 130), 3))
  v <- confirm_check(at_p$z, at_p$class, 5, p, conf)
  expect_identical(v$verdict, "PASS")
  # rate 3p everywhere: FAIL overall
  tri <- check_z_by_class(c(130, 130, 130), rep(round(3 * p * 130), 3))
  v3 <- confirm_check(tri$z, tri$class, 5, p, conf)
  expect_identical(v3$verdict, "FAIL")
  expect_gt(v3$overall$ci_lo, p)
  # the excess in one class only: the overall lower bound stays under p, the class's does not
  one <- check_z_by_class(c(130, 130, 130), c(2, round(3 * p * 130), 2))
  v1 <- confirm_check(one$z, one$class, 5, p, conf)
  expect_lt(v1$overall$ci_lo, p)
  expect_identical(v1$verdict, "FAIL")
  expect_gt(v1$by_class$ci_lo[v1$by_class$class == 2], p)
  # 20 stars cannot tell
  few <- check_z_by_class(c(7, 7, 6), c(1, 0, 0))
  vf <- confirm_check(few$z, few$class, 5, p, conf)
  expect_identical(vf$verdict, "INDETERMINATE")
  expect_match(vf$reason, "too few")
  # FAIL takes precedence over a PASS on the overall bound
  expect_identical(v1$overall$ci_hi <= 2 * p, TRUE)
  expect_identical(v1$verdict, "FAIL")
})

# ---- 5. the statistic ----------------------------------------------------------------------------
astropy_ok <- function() {
  testthat::skip_if_not(reticulate::py_module_available("astropy"), "astropy is not available")
}

# a binned light curve (the synthetic one is already 10-minute binned) with a box at `period` of `depth`
syn_b <- function(depth, period = 11.2, seed = 1, sd = 1e-3) {
  lc <- synthetic_lc(period = period, depth = depth, seed = seed, sd = sd)
  tibble::tibble(time = lc$time, flux = lc$flux, err = lc$err)
}

test_that("z is larger with the box than without it; the trial grid is the same; the noise scale cancels", {
  astropy_ok()
  cfg <- cfg_c()
  s <- cfg_s()
  P <- 11.2
  a <- syn_b(0, P)
  b <- syn_b(3e-3, P)
  expect_identical(confirm_grid(a$time, s, cfg), confirm_grid(b$time, s, cfg))
  za <- confirm_stat(a, P, s, cfg)
  zb <- confirm_stat(b, P, s, cfg)
  expect_false(za$undefined)
  expect_false(zb$undefined)
  expect_gt(zb$z, za$z + 3)
  expect_gt(zb$s, za$s)
  # three times the noise with the same stated errors: raw SNR moves, z does not
  a3 <- a
  a3$flux <- 1 + 3 * (a$flux - 1)
  z3 <- confirm_stat(a3, P, s, cfg)
  expect_gt(z3$s, 2.5 * za$s)
  expect_equal(z3$z, za$z, tolerance = 1e-6)
  # over several noise realisations the null z is the same at both noise levels
  zs <- vapply(2:6, function(sd_seed) {
    x <- syn_b(0, P, seed = sd_seed)
    x3 <- x
    x3$flux <- 1 + 3 * (x$flux - 1)
    c(confirm_stat(x, P, s, cfg)$z, confirm_stat(x3, P, s, cfg)$z)
  }, numeric(2))
  expect_equal(zs[1, ], zs[2, ], tolerance = 1e-6)
})

test_that("z does not fall as the injected depth rises, and a deep box exceeds a fixed high value; the off-window mask matters", {
  astropy_ok()
  cfg <- cfg_c()
  s <- cfg_s()
  P <- 11.2
  depths <- cfg_cal()$inj_depths
  z <- vapply(depths, function(d) confirm_stat(syn_b(d, P), P, s, cfg)$z, numeric(1))
  expect_false(is.unsorted(z))
  expect_gt(z[length(z)], 100)
  # without the mask the off windows also see the real signal, so z saturates (plan: seen red with the mask removed)
  local_override("confirm_keep_mask", function(time, best, pad) rep(TRUE, length(time)))
  z_nomask <- confirm_stat(syn_b(depths[length(depths)], P), P, s, cfg)$z
  expect_lt(z_nomask, z[length(z)])
})

# ---- 8. undefined z ------------------------------------------------------------------------------
test_that("z is undefined with too few off windows or a spread under the floor, and is never dropped", {
  astropy_ok()
  s <- cfg_s()
  P <- 11.2
  x <- syn_b(0, P)
  few <- confirm_stat(x, P, s, cfg_c(confirm_min_off_windows = 100L))
  expect_true(few$undefined)
  expect_true(is.na(few$z))
  expect_match(few$reason, "off windows")
  flat <- confirm_stat(x, P, s, cfg_c(confirm_mad_floor = 1000))
  expect_true(flat$undefined)
  expect_true(is.na(flat$z))
  expect_match(flat$reason, "spread")
  expect_false(confirm_stat(x, P, s, cfg_c())$undefined)
})

test_that("an undefined z counts as an exceedance in the cutoff and in the check", {
  z <- c(seq_len(300), rep(NA_real_, 6))
  with_na <- confirm_cutoff(z, 0.06, 0.95)
  dropped <- confirm_cutoff(z[!is.na(z)], 0.06, 0.95) # what a stub that drops them would give
  expect_true(with_na$ok)
  expect_gt(with_na$cutoff, dropped$cutoff)
  expect_identical(with_na$n_undefined, 6L)
  expect_identical(with_na$k, with_na$k) # K includes the six
  expect_equal(with_na$k, sum(z >= with_na$cutoff, na.rm = TRUE) + 6)
  # in the check
  cz <- c(rep(1, 100), rep(NA_real_, 30))
  v <- confirm_check(cz, rep(1L, 130), 5, 0.06, 0.95)
  expect_equal(v$overall$k, 30)
  expect_equal(v$overall$n_undefined, 30)
  expect_identical(v$verdict, "FAIL")
  # more undefined stars than the bound allows: no cutoff
  many <- c(seq_len(50), rep(NA_real_, 40))
  nc <- confirm_cutoff(many, 0.06, 0.95)
  expect_false(nc$ok)
})

test_that("with too many undefined stars the table has no cutoff: usable FALSE and INDETERMINATE", {
  ids <- fake_ids_classed()
  nd <- sum(ids$half == "derive")
  zd <- c(seq_len(nd - 120), rep(NA_real_, 120))
  tabs <- confirm_cutoffs_tables(fake_stats(ids, c(zd, rep(0, sum(ids$half == "check")))), ids, cfg_c(), cfg_s())
  ov <- tabs$cutoffs[tabs$cutoffs$scope == "overall", ]
  expect_false(ov$usable)
  expect_identical(ov$verdict, "INDETERMINATE")
  expect_true(is.na(ov$cutoff_z))
  expect_match(ov$reason, "no cutoff")
  expect_identical(ov$n_undefined_derive, 120L)
})

# ---- the tables ----------------------------------------------------------------------------------
test_that("the cutoff table states the cutoff, its bounds, the verdict and the gate's rate of record", {
  d <- withr::local_tempdir()
  g <- fake_gate_setup(d)
  cu <- g$tabs$cutoffs
  expect_identical(cu$scope, c("overall", paste0("class_", seq_len(g$cfg$confirm_n_classes))))
  expect_true(all(cu$source == "confirm_null"))
  expect_true(all(cu$sector == g$cfg$sector))
  ov <- cu[1, ]
  expect_identical(ov$verdict, "PASS")
  expect_true(ov$usable)
  expect_gt(ov$gate_far_of_record, g$cfg$confirm_far)
  expect_lt(ov$gate_far_of_record, 1)
  expect_equal(ov$sector_far, p_sector(g$cfg))
  expect_lte(ov$far_ci_hi, ov$sector_far)
  # the rate of record is the largest over classes of P(Binomial(n, u_class) >= k)
  cls <- cu[-1, ]
  rec <- max(stats::pbinom(g$cfg$confirm_min_sectors - 1, g$cfg$confirm_n_sectors, cls$check_ci_hi, lower.tail = FALSE))
  expect_equal(ov$gate_far_of_record, rec)
  # class bounds cover the star population
  expect_equal(cls$tessmag_lo[1], ov$tessmag_lo)
  expect_equal(cls$tessmag_hi[nrow(cls)], ov$tessmag_hi)
  # the camera and period-bin tables and the power table are there
  expect_true(all(c("camera", "period_bin") %in% g$tabs$by_camera$by))
  expect_true(all(c("depth", "class", "n", "n_pass", "share") %in% names(g$tabs$power)))
})

test_that("power counts the injected stars at or above the cutoff, per depth and class", {
  ids <- fake_ids_classed()
  zd <- seq(0.1, 5, length.out = sum(ids$half == "derive"))
  st <- fake_stats(ids, c(zd, rep(0, sum(ids$half == "check"))))
  chk <- ids[ids$half == "check", ]
  inj <- do.call(rbind, lapply(c(1e-3, 1e-2), function(dep) {
    data.frame(tic_id = chk$tic_id, half = "check", class = chk$class, camera = chk$camera, period_d = chk$period_d,
               kind = "injected", depth = dep, t0 = 0, s = 1, z = if (dep > 5e-3) 1e3 else -1)
  }))
  tabs <- confirm_cutoffs_tables(dplyr::bind_rows(st, tibble::as_tibble(inj)), ids, cfg_c(), cfg_s())
  pw <- tabs$power
  all_rows <- pw[pw$class == "all", ]
  expect_equal(all_rows$share[all_rows$depth == 1e-2], 1)
  expect_equal(all_rows$share[all_rows$depth == 1e-3], 0)
  expect_equal(all_rows$n[all_rows$depth == 1e-2], sum(ids$half == "check"))
})

# ---- the eligible stars ---------------------------------------------------------------------------
test_that("eligible stars exclude the named stars, flagged and unsearched ones; the split and periods are seeded", {
  cfg <- cfg_c()
  n <- 60L
  stars <- tibble::tibble(tic_id = 5000 + seq_len(n), search_status = "ok",
                          tessmag = withr::with_seed(2, stats::runif(n, 7, 13)), camera = rep(1:4, length.out = n))
  stars$search_status[3] <- "no_data"
  stars$tessmag[4] <- NA_real_
  flags <- tibble::tibble(tic_id = 5000 + c(5, 6, 7), flagged = c(TRUE, FALSE, TRUE))
  excl <- 5000 + 8
  ids <- confirm_eligible(stars, flags, excl, cfg)
  gone <- 5000 + c(3, 4, 5, 7, 8)
  expect_false(any(gone %in% ids$tic_id))
  expect_true((5000 + 6) %in% ids$tic_id)
  expect_identical(nrow(ids), n - length(gone))
  expect_equal(sum(ids$half == "derive"), ceiling(nrow(ids) / 2))
  w <- cfg$confirm_window_d
  expect_true(all(ids$period_d >= cfg$confirm_range_d[1] + w & ids$period_d <= cfg$confirm_range_d[2] - w))
  expect_true(all(ids$t0_u >= 0 & ids$t0_u < 1))
  expect_identical(confirm_eligible(stars, flags, excl, cfg), ids)
  other <- confirm_eligible(stars, flags, excl, cfg_c(confirm_period_seed = 1L))
  expect_false(isTRUE(all.equal(other$period_d, ids$period_d)))
  expect_identical(other$half, ids$half) # the split has its own seed
  # classes are terciles of the eligible stars' magnitude: bright stars are class 1
  expect_lte(diff(range(as.integer(table(ids$class)))), 1L)
  expect_true(all(ids$tessmag[ids$class == 1] <= min(ids$tessmag[ids$class == 3])))
  expect_error(confirm_eligible(stars[0, ], flags, excl, cfg), "no eligible")
})

test_that("a star's statistics are computed from its own light curve only", {
  lc <- tibble::tibble(tic_id = c(1, 1, 2), time = 1:3, flux = 1, flux_err = 1, quality = 0L)
  row <- tibble::tibble(tic_id = 1, half = "derive", class = 1L, camera = 1L, period_d = 11, t0_u = 0.5)
  expect_error(confirm_stats_one(row, lc, cfg_s(), cfg_cal(), cfg_c()), "wrong star")
})

# ---- 6. pre-registration -------------------------------------------------------------------------
test_that("a pre-registration is refused when missing, altered, without an owner decision, or its result exists", {
  d <- withr::local_tempdir()
  g <- fake_gate_setup(d)
  sha <- file.path(d, "confirm_prereg_t.sha256")
  res <- file.path(d, "confirm_result_t.csv")
  # missing file
  expect_error(confirm_prereg_read(file.path(d, "absent.csv"), sha, res), "missing")
  pre <- write_prereg(d, g$csv)
  ok <- confirm_prereg_read(pre, sha, res)
  expect_identical(ok$sectors, c(6L, 32L, 98L))
  expect_equal(ok$named_period_d, 11.2)
  expect_identical(ok$cutoff_sha256, file_sha256(g$csv))
  expect_identical(ok$sha256, file_sha256(pre))
  # a changed file
  txt <- readLines(pre)
  writeLines(sub("11.2", "11.3", txt, fixed = TRUE), pre)
  expect_error(confirm_prereg_read(pre, sha, res), "hash")
  # a missing hash file
  pre <- write_prereg(d, g$csv)
  file.remove(sha)
  expect_error(confirm_prereg_read(pre, sha, res), "hash")
  # an empty owner decision
  pre <- write_prereg(d, g$csv, owner = " ")
  expect_error(confirm_prereg_read(pre, sha, res), "owner_decision")
  # an existing result file
  pre <- write_prereg(d, g$csv)
  writeLines("x", res)
  expect_error(confirm_prereg_read(pre, sha, res), "write-once")
  file.remove(res)
  expect_identical(confirm_prereg_read(pre, sha, res)$sectors, c(6L, 32L, 98L))
})

test_that("the gate refuses a different cutoff table, a period outside the range, and a star outside the classes", {
  d <- withr::local_tempdir()
  g <- fake_gate_setup(d)
  sha <- file.path(d, "confirm_prereg_t.sha256")
  res <- file.path(d, "r.csv")
  cu <- confirm_cutoffs_read(g$csv)
  stats <- gate_stats(cu$cadence[1], c(9, 9, 9))
  # cutoff table hash differs from the pre-registered one
  pre <- confirm_prereg_read(write_prereg(d, g$csv, hash = strrep("a", 64)), sha, res)
  expect_error(confirm_gate(stats, cu, pre, g$cfg), "hash")
  # named period outside the calibrated range
  pre <- confirm_prereg_read(write_prereg(d, g$csv, period = 14), sha, res)
  expect_error(confirm_gate(stats, cu, pre, g$cfg), "range")
  pre <- confirm_prereg_read(write_prereg(d, g$csv), sha, res)
  # a target fainter than every calibrated star
  faint <- stats
  faint$tessmag <- 20
  expect_error(confirm_gate(faint, cu, pre, g$cfg), "class")
  # the number of sectors differs from the one the rate of record assumes
  pre2 <- confirm_prereg_read(write_prereg(d, g$csv, sectors = "6;32"), sha, res)
  stats2 <- tibble::tibble(sector = c(6L, 32L), cadence = cu$cadence[1], tessmag = 10, z = 9)
  expect_error(confirm_gate(stats2, cu, pre2, g$cfg), "sector")
  expect_s3_class(confirm_gate(stats, cu, pre, g$cfg)$table, "data.frame")
})

test_that("the gate: CONFIRMED when enough sectors pass, NOT CONFIRMED when not, INDETERMINATE when a sector cannot be judged", {
  d <- withr::local_tempdir()
  g <- fake_gate_setup(d)
  sha <- file.path(d, "confirm_prereg_t.sha256")
  res <- file.path(d, "r.csv")
  cu <- confirm_cutoffs_read(g$csv)
  cutoff <- cu$cutoff_z[1]
  cad <- cu$cadence[1]
  cu3 <- cu
  pre <- confirm_prereg_read(write_prereg(d, g$csv, sectors = "6;32;98"), sha, res)
  st <- function(z) gate_stats(cad, z)
  yes <- confirm_gate(st(c(cutoff + 1, cutoff + 1, cutoff - 1)), cu3, pre, g$cfg)
  expect_identical(yes$verdict, "CONFIRMED")
  expect_identical(yes$table$pass, c(TRUE, TRUE, FALSE))
  no <- confirm_gate(st(c(cutoff + 1, cutoff - 1, cutoff - 1)), cu3, pre, g$cfg)
  expect_identical(no$verdict, "NOT CONFIRMED")
  # exactly at the cutoff passes (at or above)
  edge <- confirm_gate(st(c(cutoff, cutoff, cutoff - 1)), cu3, pre, g$cfg)
  expect_identical(edge$verdict, "CONFIRMED")
  # an undefined statistic: INDETERMINATE, never a drop
  ind <- confirm_gate(st(c(cutoff + 1, cutoff + 1, NA)), cu3, pre, g$cfg)
  expect_identical(ind$verdict, "INDETERMINATE")
  expect_match(ind$reason, "no finite statistic")
  # a sector with no cutoff row
  cu2 <- cu3[cu3$sector != 32L, ]
  attr(cu2, "sha256") <- attr(cu, "sha256")
  class(cu2) <- c("confirm_cutoffs", "data.frame")
  none <- confirm_gate(st(c(cutoff + 1, cutoff + 1, cutoff + 1)), cu2, pre, g$cfg)
  expect_identical(none$verdict, "INDETERMINATE")
  expect_match(none$reason, "no usable cutoff")
})

test_that("the gate's result file is written once", {
  p <- withr::local_tempfile(fileext = ".csv")
  confirm_gate_write(tibble::tibble(a = 1), p)
  expect_true(file.exists(p))
  expect_error(confirm_gate_write(tibble::tibble(a = 2), p), "write-once")
  expect_identical(utils::read.csv(p)$a, 1L)
})

# ---- cost ----------------------------------------------------------------------------------------
test_that("the wall-time projection compares the first timed spectra with the limit", {
  cfg <- cfg_c()
  fast <- confirm_wall_projection(rep(0.5, 20), 6000L, 2L, cfg)
  expect_false(fast$over)
  expect_equal(fast$hours, 0.5 * 6000 / 2 / 3600)
  slow <- confirm_wall_projection(rep(5, 20), 6000L, 2L, cfg)
  expect_true(slow$over)
  expect_error(confirm_wall_projection(numeric(), 6000L, 2L, cfg), "timed")
})

# ---- 7. settings ---------------------------------------------------------------------------------
test_that("every confirm_ key is in the confirm stage, and no setting value is typed in R/confirm.R", {
  keys <- grep("^confirm_", names(CONFIG), value = TRUE)
  expect_gt(length(keys), 10L)
  # plan 0031 added the stage confirm_fresh with its own confirm_ keys; the two stages together hold every confirm_ key
  expect_identical(setdiff(keys, c(CONFIG_STAGES$confirm, CONFIG_STAGES$confirm_fresh)), character(0))
  expect_identical(setdiff(grep("^confirm_", CONFIG_STAGES$confirm, value = TRUE), keys), character(0))
  # the stage reads no control setting and no survey cutoff
  expect_identical(grep("cutoff|threshold", CONFIG_STAGES$confirm, value = TRUE), character(0))
  expect_identical(grep("^control_", setdiff(CONFIG_STAGES$confirm, "control_claims_file"), value = TRUE), character(0))
  pd <- utils::getParseData(parse(file.path(project_root, "R", "confirm.R"), keep.source = TRUE))
  nums <- suppressWarnings(as.numeric(sub("L$", "", pd$text[pd$token == "NUM_CONST"])))
  strs <- gsub("^[\"']|[\"']$", "", pd$text[pd$token == "STR_CONST"])
  vals <- unlist(Filter(is.numeric, CONFIG[keys]), use.names = FALSE)
  typed_numbers <- intersect(nums, setdiff(as.numeric(vals), c(0, 1, 2)))
  expect_identical(typed_numbers, numeric(0))
  expect_false(CONFIG$confirm_prereg_stem %in% strs)
})
