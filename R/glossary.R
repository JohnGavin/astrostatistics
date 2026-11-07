# Glossary, part 1: the formulas and their worked examples (ISSUES.md #19).
#
# The terms live in glossary/terms.yml (one home); the page, the popup data and
# the standalone page are built from it by R/glossary_build.R. This file holds
# what the formula entries need: one small function per formula, and
# build_glossary_examples(), the body of the `glossary_examples` target, which
# applies those functions to the pipeline's own outputs (followup, controls,
# threshold, the search summary) and to physical constants read from
# astropy.constants. Nothing in an example is typed: every number shown is
# computed here, with the table or setting it came from recorded beside it, and
# the target stops if a recomputed value differs from the value the pipeline
# stored (so a formula and the pipeline cannot drift apart unnoticed).
#
# Reused, not copied: radius_from_depth() / implied_radius() (R/control.R),
# absolute_mag_g() (R/followup.R). The Sun's constants (R_SUN_M, TEFF_SUN_K,
# M_G_SUN) are those of R/followup.R, as is RJUP_IN_RSUN (R_JUP_M / R_SUN_M). No
# function here reads the global CONFIG; settings come in as arguments.

GLOSSARY_EXAMPLES_SCHEMA <- 1L

# The committed copy of the examples target (what the page build and the tests read).
GLOSSARY_EXAMPLES_PATH <- "glossary/examples.json"

# Relative tolerance when a recomputed value is compared with the pipeline's.
GLOSSARY_CHECK_TOL <- 1e-9

# ---- the formulas -------------------------------------------------------------------------
# Largest star radius (solar radii) for which a box dip of `depth` can come from
# a companion no larger than rp_max_rjup Jupiter radii: R* = Rp_max / sqrt(depth).
max_star_radius_rsun <- function(depth, rp_max_rjup, rjup_in_rsun) {
  if (!all(is.finite(c(depth, rp_max_rjup, rjup_in_rsun))) || depth <= 0) {
    return(NA_real_)
  }
  rp_max_rjup * rjup_in_rsun / sqrt(depth)
}

# Distance in parsecs from a parallax in milliarcseconds: d = 1000 / parallax.
distance_pc_from_parallax <- function(parallax_mas) {
  if (!is.finite(parallax_mas) || parallax_mas <= 0) {
    return(NA_real_)
  }
  1000 / parallax_mas
}

# Luminosity in solar luminosities from an absolute magnitude, given the Sun's
# absolute magnitude in the same band (no bolometric correction).
luminosity_from_abs_mag <- function(abs_mag, mg_sun) {
  if (!all(is.finite(c(abs_mag, mg_sun)))) {
    return(NA_real_)
  }
  10^(-0.4 * (abs_mag - mg_sun))
}

# Effective temperature (K) of a star of luminosity lum_lsun (solar luminosities)
# and radius radius_rsun (solar radii): T = T_sun (L / L_sun)^(1/4) (R / R_sun)^(-1/2).
teff_needed_k <- function(lum_lsun, radius_rsun, teff_sun_k) {
  if (!all(is.finite(c(lum_lsun, radius_rsun, teff_sun_k))) || lum_lsun <= 0 || radius_rsun <= 0) {
    return(NA_real_)
  }
  teff_sun_k * (lum_lsun / radius_rsun^2)^0.25
}

# Signal-to-noise as astropy's BLS reports it (depth_snr): depth / depth error.
snr_from_depth <- function(depth, depth_err) {
  if (!all(is.finite(c(depth, depth_err))) || depth_err <= 0) {
    return(NA_real_)
  }
  depth / depth_err
}

# The p-quantile (type 7, as threshold_table()) of the finite flipped best SNRs.
noise_cutoff_snr <- function(flipped_snr, p) {
  x <- flipped_snr[is.finite(flipped_snr)]
  if (length(x) == 0 || !is.finite(p) || p <= 0 || p >= 1) {
    return(NA_real_)
  }
  stats::quantile(x, p, names = FALSE, type = 7)
}

# ---- constants from astropy -----------------------------------------------------------------
# One astropy.constants entry: value, unit, and the reference astropy cites.
astropy_constant <- function(name) {
  ac <- reticulate::import("astropy.constants", convert = FALSE)
  k <- ac[[name]]
  list(name = name, value = as.numeric(reticulate::py_to_r(k$value)),
       unit = as.character(reticulate::py_to_r(k$unit$to_string())),
       reference = as.character(reticulate::py_to_r(k$reference)))
}

# Parsecs for a parallax in mas by astropy's own parallax equivalency: an
# independent route to d = 1000 / parallax.
astropy_distance_pc <- function(parallax_mas) {
  u <- reticulate::import("astropy.units", convert = FALSE)
  q <- u$Quantity(parallax_mas, u$mas)
  as.numeric(reticulate::py_to_r(q$to(u$pc, equivalencies = u$parallax())$value))
}

# ---- number formatting ----------------------------------------------------------------------
# `digits` significant digits, plain notation inside 1e-4 .. 1e6, scientific outside.
gl_fmt <- function(x, digits = 4L) {
  vapply(x, function(v) {
    if (is.na(v)) {
      return("n/a")
    }
    if (v == 0) {
      return("0")
    }
    big <- abs(v) >= 1e6 || abs(v) < 1e-4
    format(signif(v, digits), digits = digits, scientific = big, trim = TRUE)
  }, character(1), USE.NAMES = FALSE)
}

# With thousands separators (12,000), for round figures read aloud.
gl_fmt_round <- function(x, digits = 2L) {
  format(signif(x, digits), big.mark = ",", scientific = FALSE, trim = TRUE)
}

# ---- one input row, one case --------------------------------------------------------------
gl_input <- function(symbol, quantity, value, unit, source, digits = 4L, shown = NULL) {
  list(symbol = symbol, quantity = quantity, value = value, unit = unit, source = source,
       shown = if (is.null(shown)) gl_fmt(value, digits) else shown)
}

# Compare a recomputed value with the pipeline's stored one.
gl_check <- function(source, pipeline_value, value, tol = GLOSSARY_CHECK_TOL, digits = 4L) {
  ok <- isTRUE(is.finite(value) && is.finite(pipeline_value) &&
                 abs(value - pipeline_value) <= tol * abs(pipeline_value))
  list(source = source, pipeline_value = pipeline_value, shown = gl_fmt(pipeline_value, digits),
       tolerance = tol, ok = ok)
}

# Evaluate a case's function on its recorded arguments (the same call the test
# repeats from the stored JSON).
gl_eval <- function(fn, args, pick = NULL) {
  out <- do.call(get(fn, mode = "function"), args)
  if (is.null(pick)) out else out[[pick]]
}

# ---- the examples -----------------------------------------------------------------------------
# Returns the whole examples object (see GLOSSARY_EXAMPLES_SCHEMA):
#   values:    named character vector-as-list, the {{placeholders}} of terms.yml
#   examples:  per formula id, a list of cases (and for formula-constants a table)
#   constants: pipeline constants against astropy's
# followup, controls, threshold: the pipeline targets of those names;
# search_summary: search_tables$summary; cfg_*: the stage settings lists.
build_glossary_examples <- function(followup, controls, threshold, search_summary,
                                    cfg_fetch, cfg_search, cfg_threshold, cfg_vet, cfg_control) {
  if (nrow(followup) != 1L || nrow(controls) < 1L) {
    cli::cli_abort(c("x" = "Expected one follow-up row and at least one control row.",
                     "i" = "followup has {nrow(followup)} row{?s}, controls {nrow(controls)}."))
  }
  ctl <- controls[1, , drop = FALSE]
  sun_r <- astropy_constant("R_sun")
  earth_r <- astropy_constant("R_earth")
  jup_r <- astropy_constant("R_jup")
  sun_l <- astropy_constant("L_sun")
  sigma <- astropy_constant("sigma_sb")

  fid <- sprintf("%.0f", followup$tic_id)
  cid <- sprintf("%.0f", ctl$tic_id)

  # ---- radius from depth: (a) the positive control, (b) the follow-up star's largest star
  a_args <- list(depth = ctl$depth, depth_err = ctl$depth_err, rstar = ctl$tic_rad,
                 rstar_err = ctl$tic_e_rad)
  a_out <- gl_eval("implied_radius", a_args)
  a_rsun <- ctl$tic_rad * sqrt(ctl$depth)
  a_rel <- sqrt((ctl$tic_e_rad / ctl$tic_rad)^2 + (0.5 * ctl$depth_err / ctl$depth)^2)
  case_a <- list(
    label = sprintf("The positive control, TIC %s: the size of the body behind its dip", cid),
    fn = "implied_radius", args = a_args, pick = "radius_earth",
    inputs = list(
      gl_input("depth", "BLS depth of the matched signal", ctl$depth, "fraction",
               "controls$depth", 4L),
      gl_input("σ(depth)", "error on that depth", ctl$depth_err, "fraction",
               "controls$depth_err", 4L),
      gl_input("R★", "star radius", ctl$tic_rad, "R☉", "controls$tic_rad (TIC row)", 4L),
      gl_input("σ(R★)", "error on the star radius", ctl$tic_e_rad, "R☉",
               "controls$tic_e_rad (TIC row)", 4L),
      gl_input("R☉ / R⊕", "solar radius in Earth radii", SOLAR_TO_EARTH_RADII, "",
               "SOLAR_TO_EARTH_RADII = R_SUN_M / R_EARTH_M in R/followup.R (IAU 2015 nominal values; same as astropy R_sun / R_earth)", 5L)
    ),
    steps = c(
      sprintf("√depth = √%s = %s", gl_fmt(ctl$depth), gl_fmt(sqrt(ctl$depth))),
      sprintf("Rₚ = R★ × √depth = %s × %s = %s R☉",
              gl_fmt(ctl$tic_rad), gl_fmt(sqrt(ctl$depth)), gl_fmt(a_rsun)),
      sprintf("Rₚ in Earth radii = %s × %s = %s R⊕",
              gl_fmt(a_rsun), gl_fmt(SOLAR_TO_EARTH_RADII, 5L), gl_fmt(a_out$radius_earth)),
      sprintf("relative error = √[(σ(R★) / R★)² + (σ(depth) / (2 × depth))²] = %s, so ± %s R⊕",
              gl_fmt(a_rel), gl_fmt(a_out$radius_err))
    ),
    result = list(symbol = "Rₚ", value = a_out$radius_earth, shown = gl_fmt(a_out$radius_earth),
                  unit = "R⊕", error_shown = gl_fmt(a_out$radius_err)),
    check = gl_check("controls$implied_radius_earth", ctl$implied_radius_earth, a_out$radius_earth),
    note = if (is.na(ctl$claimed_radius_earth)) NULL else
      sprintf("The article behind the control reports %s R⊕; the pipeline's own verdict: %s (%s).",
              gl_fmt(ctl$claimed_radius_earth), ctl$radius_verdict, ctl$radius_reason)
  )

  rjmax <- INSPECT$rjup_max
  b_args <- list(depth = followup$depth_used, rp_max_rjup = rjmax, rjup_in_rsun = RJUP_IN_RSUN)
  b_val <- gl_eval("max_star_radius_rsun", b_args)
  rp_max_rsun <- rjmax * RJUP_IN_RSUN
  case_b <- list(
    label = sprintf("TIC %s: the largest star that lets the dip come from a planet-sized body", fid),
    fn = "max_star_radius_rsun", args = b_args, pick = NULL,
    inputs = list(
      gl_input("depth", "BLS depth, after any dilution correction", followup$depth_used, "fraction",
               "followup$depth_used", 4L),
      gl_input("Rₚ,max", "largest companion radius called planet-sized", rjmax, "R♃",
               "inspect_rjup_max in config.R (read as INSPECT$rjup_max)", 2L),
      gl_input("R♃ / R☉", "Jupiter radius in solar radii", RJUP_IN_RSUN, "",
               "RJUP_IN_RSUN = R_JUP_M / R_SUN_M in R/followup.R (IAU 2015 nominal equatorial radii)", 5L)
    ),
    steps = c(
      sprintf("Rₚ,max = %s R♃ × %s R☉ per R♃ = %s R☉",
              gl_fmt(rjmax, 2L), gl_fmt(RJUP_IN_RSUN, 5L), gl_fmt(rp_max_rsun)),
      sprintf("√depth = √%s = %s", gl_fmt(followup$depth_used), gl_fmt(sqrt(followup$depth_used))),
      sprintf("R★,max = Rₚ,max / √depth = %s / %s = %s R☉",
              gl_fmt(rp_max_rsun), gl_fmt(sqrt(followup$depth_used)), gl_fmt(b_val))
    ),
    result = list(symbol = "R★,max", value = b_val, shown = gl_fmt(b_val), unit = "R☉"),
    check = gl_check("followup$rstar_max_planet_rsun", followup$rstar_max_planet_rsun, b_val),
    note = sprintf("The pipeline derives %s R☉ per R♃ (RJUP_IN_RSUN) from the IAU 2015 nominal equatorial Jupiter radius and nominal solar radius; astropy's R_jup / R_sun is the same ratio. See the constants entry.",
                   gl_fmt(RJUP_IN_RSUN, 5L))
  )

  # ---- distance from parallax
  d_args <- list(parallax_mas = followup$parallax_mas)
  d_val <- gl_eval("distance_pc_from_parallax", d_args)
  d_astropy <- astropy_distance_pc(followup$parallax_mas)
  case_d <- list(
    label = sprintf("TIC %s: how far away is the star", fid),
    fn = "distance_pc_from_parallax", args = d_args, pick = NULL,
    inputs = list(gl_input("ϖ", "Gaia DR3 parallax", followup$parallax_mas, "mas",
                           "followup$parallax_mas", 5L)),
    steps = c(sprintf("d = 1000 / ϖ = 1000 / %s = %s pc", gl_fmt(followup$parallax_mas, 5L), gl_fmt(d_val))),
    result = list(symbol = "d", value = d_val, shown = gl_fmt(d_val), unit = "pc"),
    check = gl_check("astropy.units parallax equivalency", d_astropy, d_val, tol = 1e-6),
    note = "No extinction (dimming by dust) and no parallax zero-point correction are applied."
  )

  # ---- absolute magnitude
  m_args <- list(g_mag = followup$g_mag, parallax_mas = followup$parallax_mas,
                 parallax_err_mas = followup$parallax_err_mas)
  m_out <- gl_eval("absolute_mag_g", m_args)
  case_m <- list(
    label = sprintf("TIC %s: how bright the star would look from a standard distance", fid),
    fn = "absolute_mag_g", args = m_args, pick = "mag",
    inputs = list(
      gl_input("m", "Gaia G magnitude (apparent)", followup$g_mag, "mag", "followup$g_mag", 5L),
      gl_input("ϖ", "parallax", followup$parallax_mas, "mas", "followup$parallax_mas", 5L),
      gl_input("σ(ϖ)", "error on the parallax", followup$parallax_err_mas, "mas",
               "followup$parallax_err_mas", 3L)
    ),
    steps = c(
      sprintf("5 × log₁₀(ϖ) = 5 × log₁₀(%s) = %s",
              gl_fmt(followup$parallax_mas, 5L), gl_fmt(5 * log10(followup$parallax_mas), 5L)),
      sprintf("M = m + 5 × log₁₀(ϖ) − 10 = %s + %s − 10 = %s",
              gl_fmt(followup$g_mag, 5L), gl_fmt(5 * log10(followup$parallax_mas), 5L), gl_fmt(m_out$mag)),
      sprintf("error from the parallax alone: 5 / ln(10) × σ(ϖ) / ϖ = %s mag", gl_fmt(m_out$err, 3L))
    ),
    result = list(symbol = "M_G", value = m_out$mag, shown = gl_fmt(m_out$mag), unit = "mag",
                  error_shown = gl_fmt(m_out$err, 3L)),
    check = gl_check("followup$abs_mag_g", followup$abs_mag_g, m_out$mag)
  )

  # ---- luminosity
  l_args <- list(abs_mag = followup$abs_mag_g, mg_sun = M_G_SUN)
  l_val <- gl_eval("luminosity_from_abs_mag", l_args)
  case_l <- list(
    label = sprintf("TIC %s: how much more light than the Sun (G band)", fid),
    fn = "luminosity_from_abs_mag", args = l_args, pick = NULL,
    inputs = list(
      gl_input("M_G", "absolute G magnitude of the star", followup$abs_mag_g, "mag", "followup$abs_mag_g", 5L),
      gl_input("M_G,☉", "absolute G magnitude of the Sun", M_G_SUN, "mag",
               "M_G_SUN in R/followup.R (Casagrande and VandenBerg 2018, rounded)", 3L)
    ),
    steps = c(
      sprintf("M_G − M_G,☉ = %s − %s = %s", gl_fmt(followup$abs_mag_g, 5L), gl_fmt(M_G_SUN, 3L),
              gl_fmt(followup$abs_mag_g - M_G_SUN, 5L)),
      sprintf("L / L☉ = 10^(−0.4 × %s) = %s", gl_fmt(followup$abs_mag_g - M_G_SUN, 5L), gl_fmt(l_val))
    ),
    result = list(symbol = "L / L☉", value = l_val, shown = gl_fmt(l_val), unit = ""),
    check = gl_check("followup$lum_g_lsun", followup$lum_g_lsun, l_val),
    note = "This is the light in Gaia's G band only. It ignores the bolometric correction (the share of a star's light that falls outside the band) and any dust dimming, so it is a lower bound; the same computation is in plan 0016's amendment."
  )

  # ---- Stefan-Boltzmann
  t_args <- list(lum_lsun = followup$lum_g_lsun, radius_rsun = followup$rstar_max_planet_rsun,
                 teff_sun_k = TEFF_SUN_K)
  t_val <- gl_eval("teff_needed_k", t_args)
  t_sun_astropy <- (sun_l$value / (4 * pi * sun_r$value^2 * sigma$value))^0.25
  case_t <- list(
    label = sprintf("TIC %s: how hot a star that small and that bright must be", fid),
    fn = "teff_needed_k", args = t_args, pick = NULL,
    inputs = list(
      gl_input("L / L☉", "luminosity from the previous example", followup$lum_g_lsun, "",
               "followup$lum_g_lsun", 5L),
      gl_input("R / R☉", "largest star radius from the first example", followup$rstar_max_planet_rsun, "",
               "followup$rstar_max_planet_rsun", 5L),
      gl_input("T☉", "effective temperature of the Sun", TEFF_SUN_K, "K",
               "TEFF_SUN_K in R/followup.R (IAU 2015 nominal)", 4L)
    ),
    steps = c(
      sprintf("(L / L☉)^(1/4) = %s^(1/4) = %s", gl_fmt(followup$lum_g_lsun, 5L), gl_fmt(followup$lum_g_lsun^0.25, 5L)),
      sprintf("(R / R☉)^(−1/2) = %s^(−1/2) = %s", gl_fmt(followup$rstar_max_planet_rsun, 5L),
              gl_fmt(followup$rstar_max_planet_rsun^-0.5, 5L)),
      sprintf("T = T☉ × %s × %s = %s K", gl_fmt(followup$lum_g_lsun^0.25, 5L),
              gl_fmt(followup$rstar_max_planet_rsun^-0.5, 5L), gl_fmt(t_val, 5L))
    ),
    result = list(symbol = "T", value = t_val, shown = gl_fmt(t_val, 5L), unit = "K"),
    check = gl_check("followup$teff_needed_k", followup$teff_needed_k, t_val),
    note = sprintf("Cross-check of the Sun's temperature: from astropy's L_sun, R_sun and sigma_sb, T☉ = (L☉ / (4π R☉² σ))^(1/4) = %s K, against %s K in the code.",
                   gl_fmt(t_sun_astropy, 5L), gl_fmt(TEFF_SUN_K, 4L))
  )

  # ---- SNR
  s_sig <- list(depth = followup$depth, depth_err = followup$depth_err)
  s_val <- gl_eval("snr_from_depth", s_sig)
  case_s <- list(
    label = sprintf("TIC %s: the strength of its rank-1 signal", fid),
    fn = "snr_from_depth", args = s_sig, pick = NULL,
    inputs = list(
      gl_input("depth", "BLS depth", followup$depth, "fraction", "followup$depth", 5L),
      gl_input("σ(depth)", "BLS depth error", followup$depth_err, "fraction", "followup$depth_err", 5L)
    ),
    steps = c(sprintf("SNR = depth / σ(depth) = %s / %s = %s", gl_fmt(followup$depth, 5L),
                      gl_fmt(followup$depth_err, 5L), gl_fmt(s_val, 5L))),
    result = list(symbol = "SNR", value = s_val, shown = gl_fmt(s_val, 5L), unit = ""),
    check = gl_check("followup$snr (astropy depth_snr, stored by the search)", followup$snr, s_val)
  )

  # ---- noise cutoff
  metric <- cfg_control$control_cutoff_metric
  probs <- cfg_threshold$threshold_probs
  p <- probs[paste0("flipped_", quantile_label(probs)) == metric]
  if (length(p) != 1L) {
    cli::cli_abort("The cutoff metric {.val {metric}} matches no threshold probability.")
  }
  ok <- search_summary[search_summary$search_status == "ok", , drop = FALSE]
  flipped <- ok$flipped_best_snr[is.finite(ok$flipped_best_snr)]
  c_args <- list(flipped_snr = flipped, p = p)
  c_val <- gl_eval("noise_cutoff_snr", c_args)
  cutoff_pipeline <- threshold$value[threshold$metric == metric]
  case_c <- list(
    label = "The noise cutoff the pipeline uses",
    fn = "noise_cutoff_snr", args = c_args, pick = NULL,
    inputs = list(
      gl_input("SNR (flipped)", "best flipped SNR of each searched star", NA_real_, "",
               "search_tables$summary$flipped_best_snr (searched stars, finite)",
               shown = sprintf("%d values, from %s to %s", length(flipped), gl_fmt(min(flipped)), gl_fmt(max(flipped)))),
      gl_input("p", "probability level", p, "", sprintf("cfg_threshold$threshold_probs, the entry named %s", metric), 3L)
    ),
    steps = c(
      sprintf("Sort the %d values and take the %s quantile (R's default, type 7, which interpolates between neighbours).",
              length(flipped), gl_fmt(p, 3L)),
      sprintf("cutoff = %s", gl_fmt(c_val, 5L))
    ),
    result = list(symbol = "cutoff", value = c_val, shown = gl_fmt(c_val), unit = ""),
    check = gl_check(sprintf("threshold$value for %s", metric), cutoff_pipeline, c_val)
  )

  # ---- constants table: the pipeline's against astropy's
  rel <- function(a, b) (a - b) / b
  rj_pipeline <- RJUP_IN_RSUN
  rj_astropy <- jup_r$value / sun_r$value
  re_pipeline <- SOLAR_TO_EARTH_RADII
  re_astropy <- sun_r$value / earth_r$value
  rs_pipeline <- R_SUN_M
  ts_astropy <- t_sun_astropy
  crow <- function(quantity, pipeline_value, pipeline_unit, pipeline_source, astropy_name,
                   astropy_value, astropy_unit, astropy_reference) {
    list(quantity = quantity, pipeline_value = pipeline_value, pipeline_unit = pipeline_unit,
         pipeline_source = pipeline_source, astropy_name = astropy_name, astropy_value = astropy_value,
         astropy_unit = astropy_unit, astropy_reference = astropy_reference,
         rel_diff = rel(pipeline_value, astropy_value),
         pipeline_shown = gl_fmt(pipeline_value, 5L), astropy_shown = gl_fmt(astropy_value, 5L),
         rel_diff_shown = paste(gl_fmt(100 * rel(pipeline_value, astropy_value), 2L), "%"))
  }
  const_rows <- list(
    crow("Solar radius", rs_pipeline, "m", "R_SUN_M in R/followup.R", "R_sun", sun_r$value, sun_r$unit, sun_r$reference),
    crow("Jupiter radius over solar radius", rj_pipeline, "", "RJUP_IN_RSUN = R_JUP_M / R_SUN_M in R/followup.R",
         "R_jup / R_sun", rj_astropy, "", paste(jup_r$reference, "(equatorial radius)")),
    crow("Solar radius over Earth radius", re_pipeline, "", "SOLAR_TO_EARTH_RADII = R_SUN_M / R_EARTH_M in R/followup.R",
         "R_sun / R_earth", re_astropy, "", earth_r$reference),
    crow("Effective temperature of the Sun", TEFF_SUN_K, "K", "TEFF_SUN_K in R/followup.R",
         "(L_sun / (4 pi R_sun^2 sigma_sb))^(1/4)", ts_astropy, "K",
         paste(sun_l$reference, "and", sigma$reference))
  )
  const_example <- list(table = const_rows)

  ex <- list(
    `formula-radius-from-depth` = list(cases = list(case_a, case_b)),
    `formula-distance-from-parallax` = list(cases = list(case_d)),
    `formula-absolute-magnitude` = list(cases = list(case_m)),
    `formula-luminosity` = list(cases = list(case_l)),
    `formula-stefan-boltzmann` = list(cases = list(case_t)),
    `formula-snr` = list(cases = list(case_s)),
    `formula-noise-cutoff` = list(cases = list(case_c)),
    `formula-constants` = const_example
  )

  bad <- character()
  for (id in names(ex)) {
    for (cs in ex[[id]]$cases) {
      if (!isTRUE(cs$check$ok)) {
        bad <- c(bad, sprintf("%s: %s (recomputed %s, pipeline %s)", id, cs$check$source,
                              format(cs$result$value, digits = 15), format(cs$check$pipeline_value, digits = 15)))
      }
    }
  }
  if (length(bad) > 0) {
    cli::cli_abort(c("x" = "A worked example does not reproduce the pipeline's stored value.",
                     stats::setNames(bad, rep("i", length(bad)))))
  }

  values <- list(
    sector = as.character(cfg_fetch$sector),
    followup_tic = fid, control_tic = cid,
    tic_version = as.character(followup$tic_version),
    followup_ruwe = gl_fmt(followup$ruwe, 3L), ruwe_max = gl_fmt(FOLLOWUP$ruwe_max, 2L),
    cutoff = gl_fmt(c_val), depth_pct = gl_fmt(100 * followup$depth_used, 2L),
    rjup_max = gl_fmt(rjmax, 2L), rstar_max = gl_fmt(b_val, 3L),
    teff_bound = gl_fmt_round(t_val, 2L), lum_gband = gl_fmt(l_val, 3L),
    mg = gl_fmt(m_out$mag, 2L), distance_pc = gl_fmt(d_val, 3L),
    parallax_mas = gl_fmt(followup$parallax_mas, 4L), g_mag = gl_fmt(followup$g_mag, 3L),
    bin_minutes = gl_fmt(cfg_search$bin_minutes, 3L), seg_gap_days = gl_fmt(cfg_search$seg_gap_days, 3L),
    seg_min_points = gl_fmt(cfg_search$seg_min_points, 4L),
    seg_edge_trim_days = gl_fmt(cfg_search$seg_edge_trim_days, 3L),
    min_events = gl_fmt(cfg_vet$min_events, 3L),
    bls_min_period = gl_fmt(cfg_search$bls_min_period, 3L), bls_max_period = gl_fmt(cfg_search$bls_max_period, 3L),
    bls_top_n = gl_fmt(cfg_search$bls_top_n, 3L), peak_mask_pct = gl_fmt(100 * cfg_search$peak_mask_frac, 3L)
  )

  list(schema = GLOSSARY_EXAMPLES_SCHEMA, values = values, examples = ex)
}

# Write the examples object as JSON (full precision, NA as null), a file target.
write_glossary_examples <- function(examples, path) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  jsonlite::write_json(examples, path, auto_unbox = TRUE, digits = NA, pretty = TRUE, na = "null",
                       null = "null")
  path
}

read_glossary_examples <- function(path) {
  jsonlite::read_json(path, simplifyVector = FALSE)
}
