testthat::local_edition(3)

# plans/0032-b-s110-test.md: a pre-registered test of signal B in Sector 110. Written before R/b110.R. Everything here is
# synthetic: no Sector 110 file, no light curve of TIC 4206066 (the catalogue values of plans/exofop_rows.csv are read, as the
# plan allows), no network.

mod <- function(x, ...) {
  m <- list(...)
  x[names(m)] <- m
  x
}
cfgb <- function(...) mod(stage_cfg(CONFIG, CONFIG_STAGES$b110), ...)
cfgc <- function(...) mod(stage_cfg(CONFIG, CONFIG_STAGES$confirm), ...)
cfgf <- function(...) mod(stage_cfg(CONFIG, CONFIG_STAGES$confirm_fresh), ...)
cfgs <- function() stage_cfg(CONFIG, CONFIG_STAGES$search)
cfgcal <- function() stage_cfg(CONFIG, CONFIG_STAGES$calibrate)
cfgsb <- function() stage_cfg(CONFIG, CONFIG_STAGES$signal_b)
cfgfc <- function() stage_cfg(CONFIG, CONFIG_STAGES$forecast)
cfgg <- function(...) mod(b110_gate_cfg(cfgc(), cfgb()), ...) # the unchanged gate's settings: one sector of one
astropy_ok <- function() testthat::skip_if_not(reticulate::py_module_available("astropy"), "astropy is not available")
exofop_csv <- function() file.path(project_root, "plans", "exofop_rows.csv")
claims_csv <- function() file.path(project_root, CONFIG$control_claims_file)
ex_real <- function() b110_exofop_read(exofop_csv(), cfgb())

# The code of R/b110.R without comments (deparsed), for the text guards.
b110_code_text <- function() {
  exprs <- parse(file.path(project_root, "R", "b110.R"), keep.source = FALSE)
  paste(vapply(exprs, function(e) paste(deparse(e), collapse = "\n"), character(1)), collapse = "\n")
}

# ---- synthetic statistics, shaped like confirm_fresh_stats_one()'s rows --------------------------------------------------
# One group of `n` real rows. `z` is the statistic wanted: s = med + z * den, with the spread under the floor (capped: the cap
# binds, den = 0.05 * med) or above it (not capped, den = mad). `z` NA gives a star whose z is undefined.
bs_group <- function(z, half, capped, id0, seed = 1, exptime_s = 200) {
  n <- length(z)
  med <- 3
  mad <- if (capped) 0.1 else 0.3
  den <- if (capped) 0.05 * med else mad
  tibble::tibble(
    tic_id = id0 + seq_len(n), sector = 110L, half = half, class = NA_integer_, camera = rep(1:4, length.out = n),
    tessmag = 8 + 4 * (withr::with_seed(seed, sample(n)) - 0.5) / n, period_d = 11, kind = "real", depth = NA_real_,
    t0 = NA_real_, exptime_s = exptime_s, n_transits = 2L, s = med + z * den, med_off = med, mad_off = mad,
    n_off = 23L, n_binned = 3000L, eligible = TRUE
  )
}
grid <- function(n, scale = 1, shift = 0.5) scale * (seq_len(n) - shift) / n

# Two strata, `n` stars in each half of each: the capped stratum's z is spread over 0..1, the not capped stratum's over
# 0..1/3. The check halves are below the cutoffs (no exceedance) except where `ex_nc` indices of the not capped check half are
# raised to 1 (above its cutoff).
bs_stats <- function(n = 1000L, ex_nc = integer(), n_nc = n, undefined_derive = 0L, check_scale = 0.5) {
  zcd <- grid(n)
  zcc <- check_scale * grid(n, shift = 0.25)
  znd <- grid(n_nc, 1 / 3)
  znc <- check_scale * grid(n_nc, 1 / 3, shift = 0.25)
  znc[ex_nc] <- 1
  parts <- list(bs_group(zcd, "derive", TRUE, 1e6, 1), bs_group(zcc, "check", TRUE, 2e6, 2),
                bs_group(znd, "derive", FALSE, 3e6, 3), bs_group(znc, "check", FALSE, 4e6, 4))
  if (undefined_derive > 0L) {
    u <- bs_group(rep(NA_real_, undefined_derive), "derive", FALSE, 5e6, 5)
    u$s <- NA_real_
    parts[[5]] <- u
  }
  dplyr::bind_rows(parts)
}

bs_table <- function(st, ...) b110_cutoffs(st, cfgg(...), cfgf(), cfgs(), 110L, 200)
lab_capped <- function() b110_cadence(200, cfgs()$bin_minutes, "capped")
lab_nc <- function() b110_cadence(200, cfgs()$bin_minutes, "not capped")

# A committed-style cutoff table, its pre-registration and the gate's inputs, written in `dir`.
bs_setup <- function(dir, st = bs_stats(), ex = ex_real()) {
  tab <- bs_table(st)
  csv <- file.path(dir, "b110_cutoffs.csv")
  ev_csv(tab$cutoffs, csv, na = "NA")
  pre <- file.path(dir, "confirm_prereg_b_s110.csv")
  utils::write.csv(data.frame(tic_id = sprintf("%.0f", ex$tic_id), signal = "B", named_period_d = format(ex$b$period_d, digits = 17), sectors = "110",
                              cutoff_file = basename(csv), cutoff_sha256 = file_sha256(csv),
                              owner_decision = "a test decision"), pre, row.names = FALSE)
  writeLines(paste(file_sha256(pre), basename(pre), sep = "  "), file.path(dir, "confirm_prereg_b_s110.sha256"))
  list(tab = tab, csv = csv, pre = pre, sha = file.path(dir, "confirm_prereg_b_s110.sha256"), result = file.path(dir, "b110_result.csv"),
       cutoffs = confirm_cutoffs_read(csv),
       prereg = confirm_prereg_read(pre, file.path(dir, "confirm_prereg_b_s110.sha256"), file.path(dir, "b110_result.csv")))
}
bs_obs <- function(...) {
  mod(list(z = 2, stratum = "capped", tessmag = 10, n_binned = 3000L, exptime_s = 200, n_kept = 3L, leak_fired = FALSE,
           stop_reason = NA_character_), ...)
}
decide <- function(s, obs) b110_outcome(obs, s$cutoffs, s$prereg, cfgg(), cfgb(), cfgs())

# ---- 1. B is not in the null fetch -----------------------------------------------------------------------------------
test_that("the step-2 fetch list never holds TIC 4206066 or a claims-file star, and is seeded", {
  ex <- ex_real()
  claims <- read_control_claims(claims_csv())$tic_id
  expect_true(4206066 %in% claims)
  expect_identical(ex$tic_id, 4206066)
  cf <- cfgf()
  tl <- tibble::tibble(tic_id = c(4206066, claims, 9e6 + seq_len(400)), ra = 1, dec = 2)
  tl <- tl[!duplicated(tl$tic_id), ]
  n_keep <- nrow(tl) - length(unique(c(claims, 4206066)))
  # n takes every remaining star, so an exclusion that is missing shows at once
  cb <- cfgb(b110_n = n_keep)
  s <- b110_fetch_list(tl, claims, ex, cb, cf)
  expect_identical(nrow(s), n_keep)
  expect_false(4206066 %in% s$tic_id)
  expect_false(any(s$tic_id %in% claims))
  # the control: without the exclusion the same shuffle holds B and the claims stars
  raw <- confirm_fresh_sample(tl, numeric(), numeric(), nrow(tl), cb$b110_seed)
  expect_true(4206066 %in% raw$tic_id)
  # B excluded even when the claims file did not name it
  s2 <- b110_fetch_list(tl, setdiff(claims, 4206066), ex, cb, cf)
  expect_false(4206066 %in% s2$tic_id)
  # seeded: the same seed, the same list; the first b110_n of one shuffle
  expect_identical(b110_fetch_list(tl, claims, ex, cb, cf), s)
  small <- b110_fetch_list(tl, claims, ex, cfgb(b110_n = 50L), cf)
  expect_identical(small$tic_id, s$tic_id[1:50])
  expect_false(identical(b110_fetch_list(tl, claims, ex, cfgb(b110_n = n_keep, b110_seed = 1L), cf)$tic_id, s$tic_id))
  # the stars table the fetch maps over carries the sector of the stage
  stars <- b110_stars(s, cb)
  expect_identical(names(stars), c("sector", "tic_id"))
  expect_true(all(stars$sector == cb$b110_sector))
  expect_false(4206066 %in% stars$tic_id)
})

# ---- 2. step 3 cannot run before step 2 -------------------------------------------------------------------------------
test_that("step 3 refuses without the pre-registration, with a changed cutoff table and with a result file", {
  d <- withr::local_tempdir()
  s <- bs_setup(d)
  on <- cfgb(b110_step3 = TRUE)
  # no pre-registration file: refused
  expect_error(b110_prereg_read(on, file.path(d, "none.csv"), s$sha, s$result), "missing")
  # present and hashed: read
  rec <- b110_prereg_read(on, s$pre, s$sha, s$result)
  expect_s3_class(rec, "confirm_prereg_record")
  expect_identical(rec$sectors, 110L)
  # a changed pre-registration file does not match its hash
  writeLines("tic_id,signal\n1,B", s$pre)
  expect_error(b110_prereg_read(on, s$pre, s$sha, s$result), "hash")
  # a result file that exists refuses (write-once)
  s2 <- bs_setup(withr::local_tempdir())
  writeLines("x", s2$result)
  expect_error(b110_prereg_read(on, s2$pre, s2$sha, s2$result), "write-once")
  # a changed cutoff table: the hash the pre-registration holds no longer matches, so the decision refuses
  s3 <- bs_setup(withr::local_tempdir())
  tab <- utils::read.csv(s3$csv, stringsAsFactors = FALSE)
  tab$cutoff_z[tab$scope == "overall"] <- tab$cutoff_z[tab$scope == "overall"] + 1
  utils::write.csv(tab, s3$csv, row.names = FALSE, na = "NA")
  s3$cutoffs <- confirm_cutoffs_read(s3$csv)
  expect_error(decide(s3, bs_obs()), "hash")
  # the control: the untouched table decides
  expect_identical(decide(s, bs_obs())$verdict, "CONFIRMED")
  # a pre-registration for another period or sector is refused before B's light curve is fetched
  fake_fetch <- function(tic_id, sector, cfg) list(manifest = tibble::tibble(tic_id = tic_id, status = "ok"), cadences = NULL)
  s4 <- bs_setup(withr::local_tempdir())
  rec4 <- b110_prereg_read(on, s4$pre, s4$sha, s4$result)
  got <- b110_b_fetch(rec4, ex_real(), stage_cfg(CONFIG, CONFIG_STAGES$fetch), on, fake_fetch)
  expect_identical(got$manifest$tic_id, ex_real()$tic_id)
  expect_identical(got$manifest$status, "ok")
  rec_bad <- rec4
  rec_bad$named_period_d <- rec4$named_period_d + 0.01
  expect_error(b110_b_fetch(rec_bad, ex_real(), stage_cfg(CONFIG, CONFIG_STAGES$fetch), on, fake_fetch), "period")
  rec_bad2 <- rec4
  rec_bad2$sectors <- c(6L, 32L)
  expect_error(b110_b_fetch(rec_bad2, ex_real(), stage_cfg(CONFIG, CONFIG_STAGES$fetch), on, fake_fetch), "sector")
  rec_bad3 <- rec4
  rec_bad3$tic_id <- "123"
  expect_error(b110_b_fetch(rec_bad3, ex_real(), stage_cfg(CONFIG, CONFIG_STAGES$fetch), on, fake_fetch), "TIC")
  expect_error(b110_b_fetch(list(tic_id = "1"), ex_real(), stage_cfg(CONFIG, CONFIG_STAGES$fetch), on, fake_fetch), "pre-registration")
})

test_that("in the target graph every step-3 target is downstream of the pre-registration and B's fetch needs it", {
  skip_if_not(file.exists(file.path(project_root, "_targets.R")))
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
  names_all <- net$vertices$name
  expect_true(all(c("b110_prereg", "b110_b_lc", "b110_b_obs", "b110_result", "out_b110_result") %in% names_all))
  # B's light curve cannot be fetched without the pre-registration record
  expect_true("b110_prereg" %in% upstream("b110_b_lc"))
  expect_true("b110_prereg_file" %in% upstream("b110_prereg"))
  expect_true("b110_prereg_sha_file" %in% upstream("b110_prereg"))
  for (t in c("b110_b_obs", "b110_result", "out_b110_result")) {
    expect_true("b110_b_lc" %in% upstream(t), info = t)
  }
  # and nothing of step 2's computation is an ancestor of step 3 (it reads the committed table, hash-checked)
  step2 <- c("b110_stats", "b110_cutres", "b110_fetched", "b110_prep")
  expect_identical(intersect(step2, upstream("b110_result")), character(0))
})

# ---- 3. strata ---------------------------------------------------------------------------------------------------------
test_that("a stratum's cutoff keeps its own false-alarm rate where the pooled cutoff would not", {
  st <- bs_stats(check_scale = 1)
  g <- cfgg(confirm_far = 0.05)
  p <- confirm_sector_far(g$confirm_far, g$confirm_n_sectors, g$confirm_min_sectors)
  expect_equal(p, 0.05)
  tab <- b110_cutoffs(st, g, cfgf(), cfgs(), 110L, 200)$cutoffs
  ov <- tab[tab$scope == "overall", ]
  expect_setequal(ov$cadence, c(lab_capped(), lab_nc()))
  expect_setequal(ov$stratum, c("capped", "not capped"))
  c_cap <- ov$cutoff_z[ov$stratum == "capped"]
  c_nc <- ov$cutoff_z[ov$stratum == "not capped"]
  expect_true(is.finite(c_cap) && is.finite(c_nc))
  expect_gt(c_cap, c_nc)
  pooled <- b110_pooled(st, g, cfgf(), 110L, "pooled")
  c_pool <- pooled$cutoffs$cutoff_z[1]
  expect_true(is.finite(c_pool))
  real <- st[st$kind == "real", ]
  z <- confirm_z_rule(real$s, real$med_off, real$mad_off, real$n_off, "cap", g)
  cap_chk <- real$half == "check" & real$mad_off < g$confirm_mad_floor * real$med_off
  # the pooled cutoff lets the capped stratum through at more than the budget; its own cutoff does not
  expect_gt(mean(z[cap_chk] >= c_pool), p)
  expect_lte(mean(z[cap_chk] >= c_cap), p)
  # in derivation too: the pooled cutoff's capped share is above p, the capped cutoff's is within it
  cap_der <- real$half == "derive" & real$mad_off < g$confirm_mad_floor * real$med_off
  expect_gt(mean(z[cap_der] >= c_pool), p)
  expect_lte(mean(z[cap_der] >= c_cap), p)
  # the not capped stratum is judged by its own cutoff, which the pooled cutoff would miss by a wide margin
  nc_der <- real$half == "derive" & !cap_der
  expect_lte(mean(z[nc_der] >= c_nc), p)
  expect_equal(mean(z[nc_der] >= c_pool), 0)
  # each stratum's rate of record is its own overall check-half upper bound
  expect_equal(ov$gate_far_of_record, ov$check_ci_hi)
})

test_that("a star whose z is undefined counts as an exceedance in both strata, and is counted", {
  base <- bs_table(bs_stats())$cutoffs
  base <- base[base$scope == "overall", ]
  st <- bs_stats(undefined_derive = 2L)
  ov <- bs_table(st)$cutoffs
  ov <- ov[ov$scope == "overall", ]
  expect_identical(ov$n_undefined_derive, c(2L, 2L))
  expect_identical(ov$n_derive, base$n_derive + 2L)
  # two more exceedances in each derivation half can only raise the cutoff
  expect_true(all(ov$cutoff_z >= base$cutoff_z))
  expect_true(all(ov$cutoff_z > base$cutoff_z))
})

test_that("a stratum with too few derivation stars has no cutoff and is INDETERMINATE", {
  st <- bs_stats(n = 1000L, n_nc = 300L)
  ov <- bs_table(st)$cutoffs
  ov <- ov[ov$scope == "overall", ]
  nc <- ov[ov$stratum == "not capped", ]
  expect_true(is.na(nc$cutoff_z))
  expect_false(nc$usable)
  expect_identical(nc$verdict, "INDETERMINATE")
  expect_match(nc$reason, "no cutoff")
  expect_true(ov$usable[ov$stratum == "capped"])
})

# ---- 4. the outcome rule -----------------------------------------------------------------------------------------------
test_that("each branch of CONFIRMED / NOT CONFIRMED / INDETERMINATE fires on constructed inputs", {
  d <- withr::local_tempdir()
  s <- bs_setup(d)
  ov <- s$cutoffs[s$cutoffs$scope == "overall", ]
  cut_cap <- ov$cutoff_z[ov$stratum == "capped"]
  expect_true(all(ov$usable))
  hi <- decide(s, bs_obs(z = cut_cap + 1))
  expect_identical(hi$verdict, "CONFIRMED")
  expect_identical(hi$stratum, "capped")
  expect_equal(hi$cutoff_z, cut_cap)
  expect_identical(decide(s, bs_obs(z = cut_cap))$verdict, "CONFIRMED") # at the cutoff: CONFIRMED
  lo <- decide(s, bs_obs(z = cut_cap - 0.01))
  expect_identical(lo$verdict, "NOT CONFIRMED")
  # INDETERMINATE, each with its reason
  ind <- function(obs, pattern) {
    r <- decide(s, obs)
    expect_identical(r$verdict, "INDETERMINATE")
    expect_match(r$reason, pattern)
  }
  ind(bs_obs(n_kept = 1L), "transit")
  ind(bs_obs(n_kept = 0L), "transit")
  ind(bs_obs(leak_fired = TRUE), "leak of signal A")
  ind(bs_obs(z = NA_real_, stratum = NA_character_), "undefined")
  ind(bs_obs(tessmag = 99), "magnitude outside the calibrated range")
  ind(bs_obs(n_binned = 10L), "fewer than")
  ind(bs_obs(n_binned = NA_integer_), "missing")
  ind(bs_obs(exptime_s = 600), "not in the cutoff table")
  ind(bs_obs(stop_reason = "fetch failures: 30 of 100"), "fetch failures")
  # exactly the minimum number of transits is enough
  expect_identical(decide(s, bs_obs(n_kept = cfgb()$b110_min_transits, z = cut_cap + 1))$verdict, "CONFIRMED")
  # a failed or indeterminate stratum cutoff: INDETERMINATE, never a fall-back to the pooled cutoff (the not capped stratum
  # has too few derivation stars; B in it has a huge z that any pooled cutoff would pass)
  s2 <- bs_setup(withr::local_tempdir(), bs_stats(n = 1000L, n_nc = 300L))
  pooled <- b110_pooled(bs_stats(n = 1000L, n_nc = 300L), cfgg(), cfgf(), 110L, "pooled")
  expect_true(is.finite(pooled$cutoffs$cutoff_z[1]))
  r <- decide(s2, bs_obs(z = 100, stratum = "not capped"))
  expect_identical(r$verdict, "INDETERMINATE")
  expect_match(r$reason, "cutoff")
  # a stratum cutoff whose own check FAILs is not usable either
  tab <- utils::read.csv(s$csv, stringsAsFactors = FALSE)
  tab$verdict[tab$scope == "overall" & tab$stratum == "capped"] <- "FAIL"
  tab$usable[tab$scope == "overall" & tab$stratum == "capped"] <- FALSE
  csv <- file.path(withr::local_tempdir(), "b110_cutoffs.csv")
  utils::write.csv(tab, csv, row.names = FALSE, na = "NA")
  s3 <- s
  s3$cutoffs <- confirm_cutoffs_read(csv)
  s3$prereg$cutoff_sha256 <- attr(s3$cutoffs, "sha256")
  expect_match(decide(s3, bs_obs(z = 100))$reason, "FAIL")
  expect_identical(decide(s3, bs_obs(z = 100))$verdict, "INDETERMINATE")
})

# ---- 5. masks ----------------------------------------------------------------------------------------------------------
# a raw light curve of the sector's window: 2-minute cadences
raw_times <- function(by = 2 / 1440, lo = 4344.6, hi = 4371.4) seq(lo, hi, by = by)

test_that("B's mask removes exactly the cadences within 0.1110 d of the catalogue centres of A, on raw cadences", {
  ex <- ex_real()
  sb <- cfgsb()
  half <- b110_mask_half_width(ex, sb)
  expect_equal(round(half, 4), 0.1110)
  expect_equal(half, sb$signal_b_mask_half_width_durations * ex$a$duration_h / 24)
  tm <- raw_times()
  keep <- b110_mask_a(tm, ex, sb)
  n <- seq(floor((min(tm) - ex$a$epoch_btjd) / ex$a$period_d) - 1, ceiling((max(tm) - ex$a$epoch_btjd) / ex$a$period_d) + 1)
  centres <- ex$a$epoch_btjd + n * ex$a$period_d
  within <- vapply(tm, function(x) any(abs(x - centres) <= half), logical(1))
  expect_identical(keep, !within)
  expect_gt(sum(!keep), 100L)
  # before binning: the preparation sees the masked raw cadences, so none is left near a centre, and the count is of raw cadences
  lc <- tibble::tibble(tic_id = 1, time = tm, flux = 1 + withr::with_seed(2, stats::rnorm(length(tm), 0, 1e-3)), flux_err = 1e-3)
  p <- b110_b_prepare(lc, ex, cfgs(), cfgf(), sb)
  expect_identical(p$n_masked, sum(!keep))
  near <- vapply(p$p$nl$time, function(x) any(abs(x - centres) <= half), logical(1))
  expect_false(any(near))
  expect_gt(p$n_masked, 5L * length(centres)) # raw cadences (about 80 per transit at 2 min), not binned points (about 16)
})

test_that("a null star's mask is a comb at (2/7) x its named period, the same half-width, a seeded phase", {
  ex <- ex_real()
  sb <- cfgsb()
  cb <- cfgb()
  half <- b110_mask_half_width(ex, sb)
  tm <- raw_times()
  period <- 11.4
  u <- 0.37
  keep <- b110_mask_comb(tm, period, u, ex, sb, cb)
  p2 <- cb$b110_mask_ratio * period
  expect_equal(p2, 2 / 7 * period)
  n <- seq(-2, ceiling((max(tm) - min(tm)) / p2) + 2)
  centres <- min(tm) + (u + n) * p2
  within <- vapply(tm, function(x) any(abs(x - centres) <= half), logical(1))
  expect_identical(keep, !within)
  expect_gt(sum(!keep), 50L)
  # the same half-width as A's mask: the widths of the removed runs are the same
  expect_equal(max(rle(!keep)$lengths[rle(!keep)$values]) * 2 / 1440, 2 * half, tolerance = 0.02)
  # the phase: seeded, uniform, same seed same phase, another seed another phase, independent of the order stars come in
  u1 <- b110_mask_u(6L, cb$b110_mask_seed)
  expect_identical(u1, b110_mask_u(6L, cb$b110_mask_seed))
  expect_false(identical(u1, b110_mask_u(6L, 1L)))
  expect_identical(u1, confirm_seeded(cb$b110_mask_seed, stats::runif(6L)))
  expect_true(all(u1 >= 0 & u1 < 1))
  ids <- tibble::tibble(sector = 110L, tic_id = 1:6, half = "derive", class = 1L, camera = 1, tessmag = 10, period_d = 11, t0_u = 0.5)
  expect_identical(b110_ids(ids, cb)$mask_u, u1)
})

test_that("a null star's statistics carry the comb: its cadences are removed before preparation", {
  astropy_ok()
  cb <- cfgb()
  tm <- raw_times(by = 200 / 86400)
  lc <- tibble::tibble(tic_id = 7, time = tm, flux = 1 + withr::with_seed(3, stats::rnorm(length(tm), 0, 1e-3)), flux_err = 1e-3)
  row <- tibble::tibble(sector = 110L, tic_id = 7, half = "derive", class = 1L, camera = 1, tessmag = 10, period_d = 11.2,
                        t0_u = 0.5, mask_u = 0.3)
  out <- b110_stats_one(row, lc, ex_real(), cfgs(), cfgcal(), cfgc(), cfgf(), cb, cfgsb())
  keep <- b110_mask_comb(tm, 11.2, 0.3, ex_real(), cfgsb(), cb)
  expect_identical(out$n_comb_removed, rep(sum(!keep), nrow(out)))
  expect_gt(out$n_comb_removed[1], 0L)
  expect_true(out$eligible[1])
  expect_identical(out$n_binned[1], nrow(confirm_fresh_prepare(lc[keep, ], cfgs(), cfgf())$b))
  expect_true(out$stratum[1] %in% c("capped", "not capped"))
  expect_identical(out$stratum[1], b110_stratum(out$s[1], out$med_off[1], out$mad_off[1], out$n_off[1], cfgc(), "cap"))
  # a star left with too few binned points after the mask is recorded, and not eligible
  few <- b110_stats_one(row, lc[seq_len(300), ], ex_real(), cfgs(), cfgcal(), cfgc(), cfgf(), cb, cfgsb())
  expect_false(few$eligible[1])
  expect_lt(few$n_binned[1], cfgs()$min_binned_points)
  expect_error(b110_stats_one(row, transform(lc, tic_id = 8), ex_real(), cfgs(), cfgcal(), cfgc(), cfgf(), cb, cfgsb()), "wrong star")
})

# ---- 6. one-sector budget ------------------------------------------------------------------------------------------------
test_that("the one-sector budget is the false-alarm rate itself, from settings, and the gate copy changes only the two counts", {
  expect_equal(confirm_sector_far(0.01, 1, 1), 0.01)
  cb <- cfgb()
  g <- b110_gate_cfg(cfgc(), cb)
  expect_identical(g$confirm_min_sectors, cb$b110_min_sectors)
  expect_identical(g$confirm_n_sectors, cb$b110_n_sectors)
  expect_identical(g$confirm_min_sectors, 1L)
  expect_identical(g$confirm_n_sectors, 1L)
  expect_equal(confirm_sector_far(g$confirm_far, g$confirm_n_sectors, g$confirm_min_sectors), CONFIG$confirm_far)
  other <- setdiff(names(cfgc()), c("confirm_min_sectors", "confirm_n_sectors"))
  expect_identical(g[other], cfgc()[other])
  # plan 0030's own settings are not touched
  expect_identical(CONFIG$confirm_n_sectors, 3L)
  expect_identical(CONFIG$confirm_min_sectors, 2L)
  # the cutoff table built with the copy is a one-sector table
  tab <- bs_table(bs_stats())$cutoffs
  expect_true(all(tab$n_sectors == 1L & tab$min_sectors == 1L))
  expect_equal(unique(tab$sector_far), 0.01)
  # the fetch stop rules of the stage come from its own settings
  fr <- b110_cfg_fresh(cfgf(), cb)
  expect_identical(fr$confirm_fetch_max_fail_share, cb$b110_fetch_max_fail_share)
  expect_identical(fr$confirm_fetch_max_hours, cb$b110_fetch_max_hours)
})

# ---- 7. the named period is read, not typed ----------------------------------------------------------------------------
test_that("the named period is the ExoFOP file's value and R/b110.R types no period, epoch or setting", {
  ex <- ex_real()
  raw <- utils::read.csv(exofop_csv(), stringsAsFactors = FALSE)
  expect_identical(ex$b$period_d, raw$period_d[raw$id == cfgb()$b110_exofop_id_b])
  expect_identical(ex$a$period_d, raw$period_d[raw$id == cfgb()$b110_exofop_id_a])
  expect_equal(ex$b$period_d, 11.1327267402094, tolerance = 1e-12)
  expect_identical(b110_named_period(ex), ex$b$period_d)
  # a file with the same id twice, or an id that is absent, is refused
  d <- withr::local_tempdir()
  dup <- rbind(raw, raw[1, ])
  utils::write.csv(dup, file.path(d, "dup.csv"), row.names = FALSE)
  expect_error(b110_exofop_read(file.path(d, "dup.csv"), cfgb()), "exactly one")
  expect_error(b110_exofop_read(file.path(d, "none.csv"), cfgb()), "missing")
  expect_error(b110_exofop_read(exofop_csv(), cfgb(b110_exofop_id_b = "TOI 1.01")), "exactly one")
  # no number typed in the code equals a catalogue value or a setting of the stage
  pd <- utils::getParseData(parse(file.path(project_root, "R", "b110.R"), keep.source = TRUE))
  nums <- suppressWarnings(as.numeric(sub("L$", "", pd$text[pd$token == "NUM_CONST"])))
  strs <- gsub("^[\"']|[\"']$", "", pd$text[pd$token == "STR_CONST"])
  vals <- unlist(c(raw[, c("period_d", "period_err_d", "epoch_btjd", "epoch_err_d", "duration_h", "depth")],
                   Filter(is.numeric, cfgb())), use.names = FALSE)
  expect_identical(intersect(nums, setdiff(as.numeric(vals), c(0, 1, 2))), numeric(0))
  expect_identical(intersect(strs, as.character(Filter(is.character, cfgb()))), character(0))
  expect_false(any(grepl("11\\.13|3\\.18|4206066|TOI 7930", c(strs, as.character(nums)))))
})

# ---- 8. settings and guards carried from plans 0030 and 0031 -----------------------------------------------------------
test_that("every b110 key is in the b110 stage, earlier stages are unchanged, and the new settings are the plan's", {
  keys <- c("b110_sector", "b110_n", "b110_seed", "b110_mask_seed", "b110_min_sectors", "b110_n_sectors", "b110_min_transits",
            "b110_transit_min_share", "b110_mask_ratio", "b110_step3", "b110_prereg_stem", "b110_exofop_id_b",
            "b110_exofop_id_a", "b110_fetch_max_hours", "b110_fetch_max_fail_share")
  expect_setequal(CONFIG_STAGES$b110, keys)
  expect_true(all(keys %in% names(CONFIG)))
  expect_identical(setdiff(grep("^b110_", names(CONFIG), value = TRUE), CONFIG_STAGES$b110), character(0))
  expect_identical(intersect(keys, c(CONFIG_STAGES$confirm, CONFIG_STAGES$confirm_fresh)), character(0))
  # the plan's values, fixed before any data
  expect_identical(CONFIG$b110_sector, 110L)
  expect_identical(CONFIG$b110_n, 8000L)
  expect_identical(CONFIG$b110_seed, 5110L)
  expect_identical(CONFIG$b110_mask_seed, 5111L)
  expect_identical(CONFIG$b110_min_sectors, 1L)
  expect_identical(CONFIG$b110_n_sectors, 1L)
  expect_identical(CONFIG$b110_min_transits, 2L)
  expect_identical(CONFIG$b110_transit_min_share, 0.5)
  expect_identical(CONFIG$b110_mask_ratio, 2 / 7)
  expect_identical(CONFIG$b110_step3, FALSE)
  expect_identical(CONFIG$b110_prereg_stem, "confirm_prereg_b_s110")
  expect_identical(CONFIG$b110_exofop_id_b, "TOI 7930.01")
  expect_identical(CONFIG$b110_exofop_id_a, "TOI 7930.02")
  expect_identical(CONFIG$b110_fetch_max_hours, 4)
  expect_identical(CONFIG$b110_fetch_max_fail_share, 0.2)
  # the reused settings are unchanged (plans 0030 and 0031)
  expect_identical(CONFIG$confirm_far, 0.01)
  expect_identical(CONFIG$confirm_window_d, 0.05)
  expect_identical(CONFIG$confirm_mad_floor, 0.05)
  expect_identical(CONFIG$confirm_range_d, c(10, 12.5))
  expect_identical(CONFIG$confirm_spread_rule, "cap")
  expect_identical(CONFIG$signal_b_mask_half_width_durations, 1.5)
  expect_setequal(CONFIG_STAGES$confirm_fresh, c("confirm_spread_rule", "confirm_fresh_sectors", "confirm_fresh_n",
                                                 "confirm_fresh_seed", "confirm_target_list_pattern", "confirm_fetch_max_hours",
                                                 "confirm_fetch_max_fail_share", "confirm_ref_exptime_s"))
  # the leak distance is the sum of its two terms from the ExoFOP file, and is no setting
  expect_false("b110_leak_d" %in% names(CONFIG))
  ex <- ex_real()
  expect_equal(b110_leak_distance(ex, cfgsb()), b110_mask_half_width(ex, cfgsb()) + ex$b$duration_h / 24 / 2)
  expect_equal(round(b110_leak_distance(ex, cfgsb()), 4), 0.1426)
})

test_that("no b110 target has the survey cutoff upstream, no target calls the gate, and R/b110.R mentions no survey cutoff", {
  skip_if_not(file.exists(file.path(project_root, "_targets.R")))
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
  mine <- grep("^(out_)?b110_|^cfg_b110$", net$vertices$name, value = TRUE)
  expect_true(all(c("b110_stats", "b110_cutres", "b110_result", "b110_sample", "cfg_b110") %in% mine))
  for (t in mine) {
    expect_identical(grep("threshold|signal_b_cutoff|cfg_control|control_cutoff", upstream(t), value = TRUE), character(0), info = t)
  }
  # the falsification: signal B's search does read the survey cutoff
  expect_true("threshold" %in% upstream("signal_b_search_result"))
  man <- withr::with_dir(project_root, targets::tar_manifest(fields = c("name", "command")))
  expect_false(any(grepl("confirm_gate\\(", man$command)))
  # no b110 target reads signal B's search or Sector 98's sample
  for (t in mine) {
    expect_false(any(c("sampled_tic", "signal_b_search_result", "timing_prepared") %in% upstream(t)), info = t)
  }
  txt <- b110_code_text()
  expect_gt(nchar(txt), 2000L)
  expect_false(grepl("control_cutoff_metric|flipped_q|signal_b_cutoff|threshold", txt))
  expect_false(grepl("signal_b_keep|signal_b_a_centres|signal_b_search", txt))
})

test_that("R/signal_b.R is the owner-approved version (GitHub #42), and R/confirm.R and R/confirm_fresh.R are byte-identical to origin/main", {
  expect_identical(file_sha256(file.path(project_root, "R", "signal_b.R")), SIGNAL_B_R_SHA256)
  skip_if_not(nzchar(Sys.which("git")))
  ref <- suppressWarnings(system2("git", c("-C", project_root, "rev-parse", "--verify", "--quiet", "origin/main"),
                                  stdout = TRUE, stderr = FALSE))
  skip_if(length(ref) == 0L, "no origin/main in this checkout")
  d <- system2("git", c("-C", project_root, "diff", "--no-ext-diff", "origin/main", "--", "R/confirm.R", "R/confirm_fresh.R"),
             stdout = TRUE)
  expect_identical(d, character(0))
})

# ---- 9. the stratum through the unchanged gate -------------------------------------------------------------------------
test_that("a capped B row is judged against the capped row only, and the pooled cutoff never reaches the gate", {
  d <- withr::local_tempdir()
  # eight check stars of the not capped stratum are above its cutoff, so its bound is the larger one
  s <- bs_setup(d, bs_stats(ex_nc = c(60L, 180L, 300L, 420L, 540L, 660L, 780L, 900L)))
  tab <- s$cutoffs
  ov <- tab[tab$scope == "overall", ]
  expect_setequal(ov$cadence, c(lab_capped(), lab_nc())) # exactly two overall rows: no pooled row
  expect_identical(nrow(ov), 2L)
  expect_true(all(grepl("; (capped|not capped)$", ov$cadence)))
  c_cap <- ov$cutoff_z[ov$cadence == lab_capped()]
  c_nc <- ov$cutoff_z[ov$cadence == lab_nc()]
  expect_gt(c_cap, c_nc)
  pooled <- b110_pooled(bs_stats(ex_nc = c(60L, 180L, 300L, 420L, 540L, 660L, 780L, 900L)), cfgg(), cfgf(), 110L, "pooled")
  expect_false(pooled$cutoffs$cadence[1] %in% ov$cadence)
  zmid <- (c_cap + c_nc) / 2
  gate <- function(label, z) {
    confirm_gate(tibble::tibble(sector = 110L, cadence = label, tessmag = 10, z = z), tab, s$prereg, cfgg())
  }
  # z between the two cutoffs: above the not capped cutoff, below the capped one
  expect_identical(gate(lab_capped(), zmid)$verdict, "NOT CONFIRMED")
  expect_identical(gate(lab_nc(), zmid)$verdict, "CONFIRMED")
  # above the capped cutoff the capped row confirms; the not capped row at that z confirms too, but a z below its own does not
  expect_identical(gate(lab_capped(), c_cap + 0.001)$verdict, "CONFIRMED")
  expect_identical(gate(lab_nc(), c_nc - 0.001)$verdict, "NOT CONFIRMED")
  # the gate's return value is the worse stratum's rate; b110_outcome reports B's own stratum's
  row_cap <- ov[ov$cadence == lab_capped(), ]
  row_nc <- ov[ov$cadence == lab_nc(), ]
  expect_gt(row_nc$gate_far_of_record, row_cap$gate_far_of_record)
  g <- gate(lab_capped(), zmid)
  expect_equal(g$gate_far_of_record, row_nc$gate_far_of_record)
  r <- decide(s, bs_obs(z = zmid, stratum = "capped"))
  expect_equal(r$rate_of_record, row_cap$gate_far_of_record)
  expect_false(isTRUE(all.equal(r$rate_of_record, g$gate_far_of_record)))
  r2 <- decide(s, bs_obs(z = zmid, stratum = "not capped"))
  expect_equal(r2$rate_of_record, row_nc$gate_far_of_record)
  expect_identical(r2$verdict, "CONFIRMED")
  expect_identical(r$verdict, "NOT CONFIRMED")
  # a table with a pooled row among the overall rows is refused by the decision
  bad <- utils::read.csv(s$csv, stringsAsFactors = FALSE)
  extra <- bad[bad$scope == "overall", ][1, ]
  extra$cadence <- "QLP 200 s binned to 10 min"
  bad <- rbind(bad, extra)
  csv <- file.path(withr::local_tempdir(), "b110_cutoffs.csv")
  utils::write.csv(bad, csv, row.names = FALSE, na = "NA")
  s5 <- s
  s5$cutoffs <- confirm_cutoffs_read(csv)
  s5$prereg$cutoff_sha256 <- attr(s5$cutoffs, "sha256")
  expect_error(decide(s5, bs_obs()), "stratum")
})

# ---- 10. kept transits and the leak rule -------------------------------------------------------------------------------
test_that("the three predicted transits of B are computed from the two ExoFOP ephemerides and none overlaps A's mask", {
  ex <- ex_real()
  w <- b110_window(cfgfc())
  expect_equal(unname(w), c(4344.5, 4371.5), tolerance = 1e-4)
  tr <- b110_predicted(ex, w)
  expect_equal(tr, c(4345.981, 4357.114, 4368.246), tolerance = 1e-3)
  dist <- vapply(tr, function(t) abs(((t - ex$a$epoch_btjd + ex$a$period_d / 2) %% ex$a$period_d) - ex$a$period_d / 2), numeric(1))
  expect_equal(dist, c(0.319, 1.279, 0.305), tolerance = 2e-3)
  expect_true(all(dist > b110_leak_distance(ex, cfgsb())))
  l <- b110_leak(list(period = ex$b$period_d, t0 = ex$b$epoch_btjd, duration = ex$b$duration_h / 24), ex, w, cfgsb())
  expect_false(l$fired)
  expect_equal(l$min_distance_d, min(dist), tolerance = 2e-3)
})

# a binned series on a regular grid with `keep_n` points left within half a duration of the first predicted transit
kept_series <- function(ex, w, keep_n, spacing = 10 / 1440, which = 1L) {
  tr <- b110_predicted(ex, w)
  tm <- seq(w[1] + 0.1, w[2] - 0.1, by = spacing)
  half <- ex$b$duration_h / 24 / 2
  near <- abs(tm - tr[which]) <= half
  idx <- which(near)
  drop <- idx[seq_along(idx) > keep_n]
  if (length(drop) > 0L) tm <- tm[-drop]
  tm
}

test_that("a predicted transit is kept at at least half the points of a full one, and a partly masked one only if it still meets that", {
  ex <- ex_real()
  w <- b110_window(cfgfc())
  cb <- cfgb()
  spacing <- 10 / 1440
  # a duration that holds 8.5 spacings: full = 8 points, half of full = 4
  ex8 <- ex
  ex8$b$duration_h <- 8.5 * spacing * 24
  k <- function(n_keep, which = 1L) b110_transits_kept(kept_series(ex8, w, n_keep, spacing, which), ex8, w, cb)
  full <- k(99L)
  expect_identical(nrow(full), 3L)
  expect_true(all(full$full == 8))
  expect_true(all(full$kept))
  expect_identical(sum(k(5L)$kept), 3L)
  expect_identical(sum(k(4L)$kept), 3L) # at 0.5 of full: kept
  r3 <- k(3L)
  expect_identical(sum(r3$kept), 2L) # just under: not kept
  expect_false(r3$kept[1])
  expect_identical(r3$n_points[1], 3)
  expect_identical(sum(k(0L)$kept), 2L)
  # a transit partly masked by A: the cadences on one side removed, the rest counted
  tm <- kept_series(ex8, w, 99L, spacing)
  tr <- b110_predicted(ex8, w)
  tm_half <- tm[!(tm > tr[2] & tm < tr[2] + 0.05)]
  rk <- b110_transits_kept(tm_half, ex8, w, cb)
  expect_true(rk$n_points[2] < rk$full[2])
  expect_identical(rk$kept[2], rk$n_points[2] >= cb$b110_transit_min_share * rk$full[2])
  # the share is a setting: at 0.9 the partly masked transit goes
  expect_false(b110_transits_kept(kept_series(ex8, w, 5L, spacing), ex8, w, cfgb(b110_transit_min_share = 0.9))$kept[1])
  # a series whose spacing is longer than the transit has no full transit to compare with: nothing is kept
  none <- b110_transits_kept(seq(w[1], w[2], by = 0.2), ex, w, cb)
  expect_false(any(none$kept))
})

test_that("the leak rule fires for a best box within 0.1426 d of an A centre, and not just outside it", {
  ex <- ex_real()
  sb <- cfgsb()
  w <- b110_window(cfgfc())
  dist <- b110_leak_distance(ex, sb)
  # the A centre nearest the middle of the window
  n_a <- round((mean(w) - ex$a$epoch_btjd) / ex$a$period_d)
  c_a <- ex$a$epoch_btjd + n_a * ex$a$period_d
  best_at <- function(offset) list(period = 40, t0 = c_a + offset, duration = 0.06) # one transit in the window
  fired <- function(offset) b110_leak(best_at(offset), ex, w, sb)
  expect_true(fired(0.14)$fired)
  expect_true(fired(-0.14)$fired)
  expect_true(fired(0)$fired)
  expect_false(fired(0.15)$fired)
  expect_false(fired(-0.15)$fired)
  expect_true(fired(dist - 1e-6)$fired)
  expect_false(fired(dist + 1e-6)$fired)
  expect_equal(fired(0.14)$min_distance_d, 0.14, tolerance = 1e-9)
  # any one transit of the box is enough: a short period puts several in the window
  expect_true(b110_leak(list(period = 3, t0 = c_a + 0.1, duration = 0.06), ex, w, sb)$fired)
  # a box with nothing in the window cannot leak
  expect_false(b110_leak(list(period = 400, t0 = w[2] + 50, duration = 0.06), ex, w, sb)$fired)
  # no best box: no statement
  expect_true(is.na(b110_leak(list(period = NA_real_, t0 = NA_real_, duration = NA_real_), ex, w, sb)$fired))
})

# ---- 11. the switch ---------------------------------------------------------------------------------------------------
test_that("with b110_step3 FALSE every step-3 target refuses, and the committed value is FALSE", {
  expect_identical(CONFIG$b110_step3, FALSE)
  off <- cfgb(b110_step3 = FALSE)
  on <- cfgb(b110_step3 = TRUE)
  expect_error(b110_step3_check(off), "switched off")
  expect_true(b110_step3_check(on))
  expect_error(b110_step3_path(off, "plans", "x.csv"), "switched off")
  expect_identical(b110_step3_path(on, "plans", "x.csv"), file.path("plans", "x.csv"))
  d <- withr::local_tempdir()
  s <- bs_setup(d)
  expect_error(b110_prereg_read(off, s$pre, s$sha, s$result), "switched off") # even with a valid pre-registration in place
  expect_s3_class(b110_prereg_read(on, s$pre, s$sha, s$result), "confirm_prereg_record")
  # the targets themselves: each step-3 target whose command is a path guard is refused with the committed settings
  skip_if_not(file.exists(file.path(project_root, "_targets.R")))
  man <- withr::with_dir(project_root, targets::tar_manifest(fields = c("name", "command")))
  guards <- man[grepl("b110_step3_path\\(", man$command), ]
  expect_setequal(guards$name, c("b110_prereg_file", "b110_prereg_sha_file", "b110_cutoffs_file", "b110_report_file", "b110_result_path"))
  env <- list2env(list(cfg_b110 = off, cfg_plans = list(plans_dir = d)), parent = environment())
  for (i in seq_len(nrow(guards))) {
    expect_error(eval(parse(text = guards$command[i])[[1]], env), "switched off", info = guards$name[i])
  }
  env$cfg_b110 <- on
  for (i in seq_len(nrow(guards))) {
    expect_true(is.character(eval(parse(text = guards$command[i])[[1]], env)), info = guards$name[i])
  }
  # the prereg target and the B fetch are never computed without the switch: their commands read the record
  cmd <- stats::setNames(man$command, man$name)
  expect_match(cmd[["b110_prereg"]], "b110_prereg_read\\(cfg_b110")
  expect_match(cmd[["b110_b_lc"]], "b110_b_fetch\\(b110_prereg")
})

# ---- the stage entry: eligibility after the mask, an unscored sector ------------------------------------------------
test_that("the cutoff tables use only stars eligible after the mask, and a sector that was not scored is INDETERMINATE", {
  st <- bs_stats()
  inel <- st
  inel$eligible[c(1:30, 1001:1030, 2001:2030, 3001:3030)] <- FALSE
  prep <- tibble::tibble(sector = 110L, tic_id = st$tic_id, status = "ok", message = NA_character_, bytes = 1, seconds = 1,
                         tessmag = st$tessmag, camera = 1, exptime_s = 200, n_binned = 3000L, eligible = TRUE, reason = NA_character_)
  status <- confirm_fresh_sector_status(prep, b110_cfg_fresh(cfgf(), cfgb()))
  expect_true(status$scored)
  out <- b110_cutoff_tables(inel, prep, status, cfgg(), cfgf(), cfgs(), 110L)
  full <- b110_cutoff_tables(st, prep, status, cfgg(), cfgf(), cfgs(), 110L)
  ov <- out$cutoffs[out$cutoffs$scope == "overall", ]
  ovf <- full$cutoffs[full$cutoffs$scope == "overall", ]
  expect_identical(ov$n_derive, ovf$n_derive - 30L)
  expect_true(all(c("cutoffs", "by_camera", "power", "report") %in% names(out)))
  expect_true(all(ov$cadence == c(lab_capped(), lab_nc())))
  # not scored: both strata INDETERMINATE with the reason, never usable, no cutoff
  prep_bad <- prep
  prep_bad$status[seq_len(nrow(prep) * 3 / 10)] <- "download_failed"
  status_bad <- confirm_fresh_sector_status(prep_bad, b110_cfg_fresh(cfgf(), cfgb()))
  expect_false(status_bad$scored)
  un <- b110_cutoff_tables(st[0, ], prep_bad, status_bad, cfgg(), cfgf(), cfgs(), 110L)
  uo <- un$cutoffs[un$cutoffs$scope == "overall", ]
  expect_identical(nrow(uo), 2L)
  expect_true(all(uo$verdict == "INDETERMINATE"))
  expect_false(any(uo$usable))
  expect_true(all(is.na(uo$cutoff_z)))
  expect_match(uo$reason[1], "fetch failures")
  expect_setequal(uo$stratum, c("capped", "not capped"))
})

test_that("power by injection is reported per stratum, the stratum decided from the injected row's own windows", {
  st <- bs_stats()
  chk <- st[st$half == "check" & st$mad_off == 0.3, ][1:40, ]
  inj <- chk
  inj$kind <- "injected"
  inj$depth <- 1e-3
  inj$t0 <- 0
  # half of the injected rows have their spread pulled under the floor: their own windows put them in the capped stratum
  inj$mad_off[1:20] <- 0.1
  inj$s <- 3 + 5 * 0.15
  inj$s[21:40] <- 3 + 5 * 0.3
  out <- b110_cutoffs(rbind(st, inj), cfgg(), cfgf(), cfgs(), 110L, 200)
  pw <- out$power
  expect_true(all(c("stratum", "depth", "class", "n", "n_pass", "share") %in% names(pw)))
  all_rows <- pw[pw$class == "all", ]
  expect_identical(all_rows$n[all_rows$stratum == "capped"], 20L)
  expect_identical(all_rows$n[all_rows$stratum == "not capped"], 20L)
  ov <- out$cutoffs[out$cutoffs$scope == "overall", ]
  # z = 5 clears the not capped cutoff (about 0.33) and not the capped one (about 1)
  expect_identical(all_rows$n_pass[all_rows$stratum == "not capped"], 20L)
  expect_identical(all_rows$n_pass[all_rows$stratum == "capped"], 20L * (5 > ov$cutoff_z[ov$stratum == "capped"]))
})

# ---- B's statistic on a synthetic light curve -----------------------------------------------------------------------
test_that("B's statistic masks A on the raw cadences, reports its stratum, and a missing or short light curve is not an error", {
  astropy_ok()
  ex <- ex_real()
  sb <- cfgsb()
  tm <- c(raw_times(by = 200 / 86400, lo = 4344.6, hi = 4357.6), raw_times(by = 200 / 86400, lo = 4358.6, hi = 4371.4))
  flux <- 1 + withr::with_seed(4, stats::rnorm(length(tm), 0, 1e-3))
  flux <- inject_box(tm, flux, ex$a$period_d, ex$a$epoch_btjd, 0.074, 5e-4) # an A-like box, which the mask removes
  lc <- tibble::tibble(tic_id = 4206066, time = tm, flux = flux, flux_err = 1e-3)
  b <- b110_b_stat(lc, ex, 9.68, cfgs(), cfgc(), cfgf(), sb, cfgb())
  expect_true(b$ok)
  expect_identical(b$n_masked, sum(!b110_mask_a(tm, ex, sb)))
  expect_gt(b$n_binned, cfgs()$min_binned_points)
  expect_true(b$stat$stratum %in% c("capped", "not capped") || is.na(b$stat$stratum))
  expect_identical(b$stat$period_d, ex$b$period_d)
  expect_true(is.finite(b$stat$z))
  expect_true(is.finite(b$depth) && is.finite(b$snr))
  expect_identical(b$exptime_s, 200)
  # missing or short: a reason, not an abort
  miss <- b110_b_stat(NULL, ex, 9.68, cfgs(), cfgc(), cfgf(), sb, cfgb())
  expect_false(miss$ok)
  expect_match(miss$reason, "missing")
  short <- b110_b_stat(lc[seq_len(200), ], ex, 9.68, cfgs(), cfgc(), cfgf(), sb, cfgb())
  expect_false(short$ok)
  expect_match(short$reason, "fewer than|binned")
})

test_that("the observation and the decision assemble into one result row, with the unjudged items beside the verdict", {
  ex <- ex_real()
  s <- bs_setup(withr::local_tempdir())
  b <- list(ok = TRUE, reason = NA_character_, n_masked = 10L, n_binned = 3000L, exptime_s = 200, depth = 9e-4, snr = 7,
            stat = tibble::tibble(tic_id = 4206066, period_d = ex$b$period_d, z = 2, stratum = "capped", s = 5, med_off = 3, mad_off = 0.1,
                                  n_off = 23L, best_period = ex$b$period_d + 0.01, best_t0 = ex$b$epoch_btjd + 11.1327 * 28 + 0.02,
                                  best_duration = 0.06))
  w <- b110_window(cfgfc())
  obs <- b110_observe(b, 9.68, kept = b110_transits_kept(kept_series(ex, w, 99L), ex, w, cfgb()),
                      leak = list(fired = FALSE, min_distance_d = 0.3, n_transits = 3L), ex, cfgb(), stop_reason = NA_character_)
  expect_identical(obs$stratum, "capped")
  expect_identical(obs$n_kept, 3L)
  expect_identical(obs$tessmag, 9.68)
  res <- b110_decide(obs, b, s$cutoffs, s$prereg, ex, cfgg(), cfgb(), cfgs(), pooled_cutoff_z = 1.5)
  expect_identical(nrow(res$table), 1L)
  expect_true(all(c("verdict", "reason", "stratum", "z", "cutoff_z", "rate_of_record", "n_kept", "leak_fired", "other_cutoff_z",
                    "z_above_other", "pooled_cutoff_z", "z_above_pooled", "depth", "snr", "t0_offset_d", "t0_offset_sigma")
                  %in% names(res$table)))
  expect_identical(res$table$verdict, res$verdict)
  expect_identical(res$table$stratum, "capped")
  expect_identical(res$table$pooled_cutoff_z, 1.5)
})
