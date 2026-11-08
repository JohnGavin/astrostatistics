# The generated tables of the plans (plans/*.md) as functions of the evidence the pipeline already wrote. They are
# what the former scripts/render_plan_0011.R, _0013.R, _0015.R, _0016.R, _0022.R and _0023.R did by hand after
# tar_make(); the plan_00NN targets now call them, so a rerun of the pipeline refreshes the plan tables.
# A renderer replaces ONLY the lines between a `<!-- BEGIN table:NAME -->` / `<!-- END table:NAME -->` pair (or between
# `<!-- BEGIN NAME -->` / `<!-- END NAME -->` for a text block): every other byte of the plan, the pre-registered text and
# the dated notes, is written back as it was read (tests/testthat/test-plan-render.R). Each returns the plan's path
# (a file target); the plan is rewritten in place, with the same bytes when its inputs are the same.

# The names of the table markers of a plan.
plan_markers <- function(lines) {
  unique(sub("^<!-- BEGIN table:(.*) -->$", "\\1", grep("^<!-- BEGIN table:", lines, value = TRUE)))
}

# `paths` (CSV files named <prefix><name>.csv) as a list named by <name>, what render_plan_tables() takes.
plan_table_paths <- function(paths, prefix) {
  base <- basename(paths)
  if (!all(startsWith(base, prefix))) {
    cli::cli_abort(c("x" = "Not every table file starts with {.val {prefix}}.", "i" = "Files: {.file {base}}."))
  }
  stats::setNames(as.list(paths), sub("\\.csv$", "", substring(base, nchar(prefix) + 1L)))
}

# Fill the tables of `plan_file` in place. `tables`: a list name -> CSV path (the table of the marker `NAME`);
# `text`: a list name -> character vector, used instead of a CSV (generated sentences and tables). A marker with
# neither, or whose CSV does not exist, is filled with "Not yet run.". Aborts if a marker pair is missing or repeated
# (fill_tables()). Returns the path of the plan.
render_plan_tables <- function(plan_file, tables = list(), text = list()) {
  lines <- readLines(plan_file)
  dir <- tempfile("plan_tables_")
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  for (nm in plan_markers(lines)) {
    if (!is.null(text[[nm]])) next
    src <- tables[[nm]]
    if (is.null(src) || !file.exists(src)) {
      text[[nm]] <- "Not yet run."
    } else {
      file.copy(src, file.path(dir, paste0(nm, ".csv")), overwrite = TRUE)
    }
  }
  ev_lines(fill_tables(lines, dir, text), plan_file)
}

# Replace the lines of the block `<!-- BEGIN name -->` ... `<!-- END name -->` of `plan_file` with the lines of
# `text_file` (a file target of the pipeline). Returns the path of the plan.
render_plan_block <- function(plan_file, name, text_file) {
  ev_lines(ev_fill_block(readLines(plan_file), name, readLines(text_file)), plan_file)
}

# plans/0011-positive-control.md: the tables the pipeline itself knows (the claims, the rule, the sentences and the
# run log), as a `text` list for render_plan_tables().
#   claims          the control claims (read_control_claims())
#   cfg_control     the control settings: inj_tolerance, control_alias_factors, control_cutoff_metric,
#                   control_radius_nsigma
#   bls_top_n       the number of top signals per star (a search setting)
#   threshold_file  data/threshold.parquet, for the noise cutoff the control's SNR is compared with
#   result_file     plans/control_result.csv (the verdict sentence and the prediction table come from it)
#   run_log_file, stage  plans/run_log.csv and the stage whose rows the plan shows
plan_0011_text <- function(claims, cfg_control, bls_top_n, threshold_file, result_file, run_log_file, stage) {
  cl <- as.data.frame(claims)
  for (k in names(cl)) if (inherits(cl[[k]], "Date")) cl[[k]] <- as.character(cl[[k]])
  cutoff <- if (file.exists(threshold_file)) {
    thr <- rec_parquet(threshold_file)
    thr$value[thr$metric == cfg_control$control_cutoff_metric]
  } else {
    NA_real_
  }
  text <- list(
    claims = md_table(cl),
    rule = md_table(data.frame(
      setting = c("inj_tolerance", "control_alias_factors", "bls_top_n",
                  "control_cutoff_metric", "cutoff value (sample threshold table)",
                  "control_radius_nsigma"),
      value = c(format(cfg_control$inj_tolerance), paste(format(cfg_control$control_alias_factors), collapse = ", "),
                format(bls_top_n), cfg_control$control_cutoff_metric,
                if (length(cutoff) == 1L && is.finite(cutoff)) format(signif(cutoff, 4)) else "threshold table not found",
                format(cfg_control$control_radius_nsigma)),
      meaning = c("a period matches when its relative error is below this (strict)",
                  "multiples of the claimed period tried: the claim, its half and its double",
                  "top signals per star that may match",
                  "noise cutoff the control's SNR is compared with",
                  "its value in the stage 1c-trim sample, not changed by the control",
                  "implied and claimed radius agree within this many errors")
    ))
  )
  if (file.exists(result_file)) {
    res <- utils::read.csv(result_file, stringsAsFactors = FALSE)
    text$verdict <- control_sentence(res)
    text$prediction <- md_table(control_prediction_table(res))
  }
  log <- utils::read.csv(run_log_file, stringsAsFactors = FALSE)
  log <- log[log$stage == stage, c("run", "step", "n_stars", "seconds_sum", "bytes_in", "bytes_out"), drop = FALSE]
  if (nrow(log) > 0) text$runlog <- md_table(log)
  text
}

# plans/0023-eb-vetting.md: the tables and sentences from the four CSVs of the stage (plans/eb_vetting_*.csv).
# The derived tables are written to a temporary directory; only the plan is written to disk.
render_plan_eb_vetting <- function(plan_file, stars_file, checks_file, summary_file, reproduction_file) {
  rd <- function(path) utils::read.csv(path, check.names = FALSE, stringsAsFactors = FALSE)
  stars <- rd(stars_file)
  checks <- rd(checks_file)
  summ <- rd(summary_file)
  repro <- rd(reproduction_file)

  tmp <- tempfile("eb_vetting_tables_")
  dir.create(tmp)
  on.exit(unlink(tmp, recursive = TRUE), add = TRUE)
  wr <- function(df, name) {
    path <- file.path(tmp, paste0(name, ".csv"))
    utils::write.csv(df, path, row.names = FALSE, na = "")
    path
  }
  st <- stars
  for (cn in c("period_d", "duration_d", "snr", "radius_rsun")) st[[cn]] <- signif(st[[cn]], 4L)
  ctl <- checks[checks$kind == "control", c("tic_id", "check", "outcome", "value", "threshold", "reason")]
  ctl$value <- signif(ctl$value, 4L)
  ctl$threshold <- signif(ctl$threshold, 4L)
  rp <- do.call(rbind, lapply(split(repro, repro$tic_id), function(d) {
    data.frame(tic_id = d$tic_id[1], values = nrow(d), same = sum(d$same))
  }))
  ind <- checks[checks$outcome == "INDETERMINATE", c("tic_id", "check", "reason")]
  tables <- list(
    stars = wr(st, "stars"),
    summary_sample = wr(summ[summ$kind == "sample", c("check", "group", "n_stars", "n_pass", "n_flag", "n_indeterminate")],
                        "summary_sample"),
    control = wr(ctl, "control"),
    reproduction = wr(rp, "reproduction"),
    indeterminate = wr(ind, "indeterminate")
  )

  n_samp <- sum(stars$kind == "sample")
  text <- list(
    reproduction_sentence = sprintf(
      "%d of %d values (14 columns for each of %d stars) are the same as in plans/inspect_six_flags.csv.",
      sum(repro$same), nrow(repro), length(unique(repro$tic_id))),
    coverage_sentence = sprintf(
      "The stage ran on %d stars above the vetted cutoff and %d positive control; %d of the %d have prep_status ok.",
      n_samp, sum(stars$kind == "control"), sum(stars$prep_status == "ok"), nrow(stars)),
    outcome_sentence = sprintf(
      "Stage outcome of E1 to E4 over the %d sample stars: %d FLAG, %d INDETERMINATE, %d PASS.",
      n_samp, sum(stars$eb_outcome[stars$kind == "sample"] == "FLAG"),
      sum(stars$eb_outcome[stars$kind == "sample"] == "INDETERMINATE"),
      sum(stars$eb_outcome[stars$kind == "sample"] == "PASS"))
  )
  render_plan_tables(plan_file, tables, text)
}

# plans/0024-transit-timing.md: the tables and sentences from the three CSVs of the stage (plans/transit_{times,
# ephemeris,holdout}.csv; the former scripts/render_plan_0024.R). Nothing in the text is typed: the prediction
# thresholds are the `timing_pred_*` settings (config.R, stage timing_prediction), whose one home is the plan's
# section "Predictions" (a test keeps the two equal).
#   times_file, ephemeris_file, holdout_file  the file targets out_timing_result_{times,ephemeris,holdout}
#   claimed_period  the claimed period (days) the three-sector ephemeris is compared with
#   cfg   the timing stage (cfg_timing: timing_alias_dchi2, timing_min_holdout_times, timing_sigma_min_d, inj_tolerance)
#   pred  the prediction thresholds (cfg_timing_prediction)
plan_0024_text <- function(times_file, ephemeris_file, holdout_file, claimed_period, cfg, pred) {
  rd <- function(path) utils::read.csv(path, check.names = FALSE, stringsAsFactors = FALSE)
  times <- rd(times_file)
  eph <- rd(ephemeris_file)
  ho <- rd(holdout_file)
  claim <- claimed_period

  statuses <- c("timed", "not_covered", "no_dip", "at_window_edge", "calibration_failed", "sigma_too_large")
  counts <- do.call(rbind, lapply(split(times, list(times$variant, times$sector), drop = TRUE), function(d) {
    row <- data.frame(variant = d$variant[1], sector = d$sector[1], predicted = nrow(d))
    for (s in statuses) row[[s]] <- sum(d$status == s)
    row
  }))
  counts <- counts[order(match(counts$variant, TIMING_VARIANTS), counts$sector), ]

  # times and the bias at the decimal of their own uncertainty's leading digit; sigma_d to 1
  # significant figure, dchi2 to 2 (display only; the CSV keeps full precision)
  real_timed <- times[times$variant == "real" & times$status == "timed",
                      c("sector", "k", "centre", "mid", "sigma_d", "dchi2", "bias_d", "n_accept")]
  sg <- real_timed$sigma_d
  for (cn in c("centre", "mid", "bias_d")) real_timed[[cn]] <- timing_at_err(real_timed[[cn]], sg)
  real_timed$sigma_d <- timing_sig(sg, 1L)
  real_timed$dchi2 <- timing_sig(real_timed$dchi2, 2L)

  e <- eph
  e$dchi2_second_scaled <- e$dchi2_second / e$chi2_red
  # the period is shown with its effective uncertainty: the alias spacing (P^2 / span of the fitted
  # mid-times) when the next cycle count is within timing_alias_dchi2 once errors are scaled
  e$alias_spacing <- mapply(function(v, f, p) {
    secs <- as.integer(strsplit(f, ";", fixed = TRUE)[[1L]])
    timing_alias_spacing(p, times$mid[times$variant == v & times$status == "timed" & times$sector %in% secs])
  }, e$variant, e$fit_sectors, e$period)
  e$ambiguous <- timing_cycle_ambiguous(e$dchi2_second, e$chi2_red, cfg)
  no_second <- is.na(e$dchi2_second) # no fit, or no second cycle count: nothing to call ambiguous
  pd <- timing_period_display(e$period, e$period_err, e$alias_spacing, e$ambiguous)
  e$period <- pd$period
  e$period_err <- pd$err
  e$alias_spacing <- timing_sig(e$alias_spacing, 1L)
  e$t0_err <- timing_sig(e$t0_err, 1L)
  e$ambiguous <- ifelse(no_second, NA_character_, ifelse(e$ambiguous, "yes", "no"))
  for (cn in c("chi2_red", "dchi2_second", "dchi2_second_scaled")) e[[cn]] <- timing_sig(e[[cn]], 2L)
  e <- e[, c("variant", "fit", "fit_sectors", "n_times", "period", "period_err", "alias_spacing", "ambiguous",
             "t0_err", "chi2_red", "n_hyp", "n_alias", "dchi2_second", "dchi2_second_scaled", "reason")]

  h <- ho[, c("variant", "held_sector", "fit_sectors", "n_fit_times", "n_held_times", "n_alias",
              "n_matched", "chance_p", "outcome", "reason")]

  real <- ho[ho$variant == "real", ]
  neg <- ho[ho$variant != "real", ]
  n_out <- function(d, o) sum(d$outcome == o)
  verdict <- sprintf(
    "Real light curves, %d hold-outs: %d PASS, %d FAIL, %d INDETERMINATE. The pre-registered statement 'at least %d of %d hold-outs PASS' %s.",
    nrow(real), n_out(real, "PASS"), n_out(real, "FAIL"), n_out(real, "INDETERMINATE"),
    pred$timing_pred_min_holdout_pass, nrow(real),
    if (n_out(real, "PASS") >= pred$timing_pred_min_holdout_pass) "held" else "did not hold")
  reasons <- table(real$reason)
  verdict2 <- paste0("Reasons given by the rule: ",
                     paste(sprintf("%s (%d)", names(reasons), as.integer(reasons)), collapse = "; "), ".")

  scored <- !is.na(neg$n_matched)
  neg_sentence <- sprintf(
    "Negative control (flipped and shifted variants), %d hold-outs: %d PASS, %d FAIL, %d INDETERMINATE; %d of them reached the scoring step (an ephemeris was fitted and the held-out sector had at least %d timed transits). The rule 'no hold-out of a variant PASSes' %s%s",
    nrow(neg), n_out(neg, "PASS"), n_out(neg, "FAIL"), n_out(neg, "INDETERMINATE"), sum(scored),
    cfg$timing_min_holdout_times,
    if (any(neg$outcome == "PASS")) "did not hold: the procedure finds agreement in noise, so the real result is untrustworthy." else "held",
    if (sum(scored) == 0L && !any(neg$outcome == "PASS")) {
      ", but only because no hold-out was scored: the control could not have gone red this run, so it does not yet show that the procedure rejects noise."
    } else "."
  )

  # the plan's predictions; thresholds are the timing_pred_* settings (plan section "Predictions")
  n_timed <- function(s) sum(times$variant == "real" & times$sector == s & times$status == "timed")
  min_timed <- pred[grep("^timing_pred_min_timed_s[0-9]+$", names(pred))]
  min_timed <- min_timed[order(-as.integer(sub("^timing_pred_min_timed_s", "", names(min_timed))))]
  sectors <- as.integer(sub("^timing_pred_min_timed_s", "", names(min_timed)))
  all_fit <- eph[eph$variant == "real" & eph$fit == "all", ]
  all_made <- nrow(all_fit) == 1L && !is.na(all_fit$n_times)
  all_pd <- if (all_made) {
    secs <- as.integer(strsplit(all_fit$fit_sectors, ";", fixed = TRUE)[[1L]])
    d <- timing_period_display(all_fit$period, all_fit$period_err,
           timing_alias_spacing(all_fit$period, times$mid[times$variant == "real" & times$status == "timed" & times$sector %in% secs]),
           timing_cycle_ambiguous(all_fit$dchi2_second, all_fit$chi2_red, cfg))
    paste0(d$period, " ± ", d$err)
  }
  # "no hold-out FAILs" for a threshold of 0, "at most k ..." otherwise
  at_most <- function(k, what) if (k == 0L) paste("no", what) else sprintf("at most %d %s", k, what)
  pred_tbl <- data.frame(
    prediction = c(sprintf("1. Sector %d: at least %d transits timed", sectors, unlist(min_timed, use.names = FALSE)),
                   sprintf("2. at least %d of the %d hold-outs PASS", pred$timing_pred_min_holdout_pass, nrow(real)),
                   sprintf("2. %s", at_most(pred$timing_pred_max_holdout_fail, "hold-out FAILs")),
                   sprintf("3. %s", at_most(pred$timing_pred_max_negative_pass, "negative-control hold-out PASSes")),
                   "4. the three-sector ephemeris is unique and its period is within the claim's tolerance"),
    observed = c(vapply(sectors, n_timed, numeric(1)), n_out(real, "PASS"), n_out(real, "FAIL"), n_out(neg, "PASS"),
                 if (all_made) sprintf("n_alias %d, period %s d", all_fit$n_alias, all_pd) else
                   sprintf("not fitted: %s", all_fit$reason)),
    held = c(vapply(seq_along(sectors), function(i) n_timed(sectors[i]) >= min_timed[[i]], logical(1)),
             n_out(real, "PASS") >= pred$timing_pred_min_holdout_pass,
             n_out(real, "FAIL") <= pred$timing_pred_max_holdout_fail,
             n_out(neg, "PASS") <= pred$timing_pred_max_negative_pass,
             if (all_made) all_fit$n_alias == pred$timing_pred_n_alias && abs(all_fit$period - claim) / claim <= cfg$inj_tolerance else NA),
    stringsAsFactors = FALSE)
  pred_tbl$held <- ifelse(is.na(pred_tbl$held), "could not be tested", ifelse(pred_tbl$held, "held", "did not hold"))
  pred_tbl$observed <- as.character(pred_tbl$observed)

  # findings derived from the tables
  f_made <- eph[!is.na(eph$n_times), ]
  timed_real <- times[times$variant == "real" & times$status == "timed", ]
  floor_share <- mean(abs(timed_real$sigma_d - cfg$timing_sigma_min_d) < 1e-12)
  findings <- c(
    sprintf("- Sector 6 gave %d timed transit(s) of %d predicted (statuses: %s); the other sectors gave %d (Sector 32) and %d (Sector 98).",
            n_timed(6L), sum(times$variant == "real" & times$sector == 6L),
            paste(sprintf("%s %d", names(table(times$status[times$variant == "real" & times$sector == 6L])),
                          as.integer(table(times$status[times$variant == "real" & times$sector == 6L]))), collapse = ", "),
            n_timed(32L), n_timed(98L)),
    sprintf("- %d fit(s) of the real light curves could be made (%s). Their chi-squared per degree of freedom is %s; a value above 1 means the times scatter more than the injection-calibrated uncertainties say.",
            sum(f_made$variant == "real"), paste(f_made$fit[f_made$variant == "real"], collapse = ", "),
            paste(timing_sig(f_made$chi2_red[f_made$variant == "real"], 2L), collapse = ", ")),
    sprintf("- %.0f%% of the timed real transits have an uncertainty at the floor (timing_sigma_min_d = %g d): the injection scatter was below the floor, so the floor, not the calibration, set the weight.",
            100 * floor_share, cfg$timing_sigma_min_d),
    "- The column dchi2_second_scaled above is dchi2_second divided by chi2_red: the change in chi-squared to the next cycle count if the errors were as large as the times' scatter shows. The stage's n_alias uses the unscaled value, as pre-registered, so a 'unique' fit with chi2_red far above 1 is less certain than n_alias says.",
    "- A change that would let Sector 6 enter (for example a window or cover rule written for its 30-minute cadence) is a different rule and needs a new plan; none was applied here."
  )

  list(
    status_counts = md_table(counts),
    timed_real = md_table(real_timed),
    ephemeris = md_table(e),
    ephemeris_note = "Epoch 0 is the first timed transit of the earliest fitted sector; errors are scaled by the square root of chi2_red when it exceeds 1; they are conditional on the chosen cycle count. Where ambiguous is yes (the next cycle count is within the alias threshold once the errors are scaled), period_err is the alias spacing (P squared over the span of the fitted mid-times), not the formal error, and the period is shown to the same decimal.",
    holdout = md_table(h),
    verdict_sentence = c(verdict, "", verdict2),
    negative_sentence = neg_sentence,
    predictions = md_table(pred_tbl),
    findings = findings
  )
}

# plans/0025-sector-epoch.md: the tables and sentences from the four CSVs of the stage (plans/transit_epoch_{stacks,
# ephemeris,holdout,negative}.csv). Nothing in the text is typed: the prediction thresholds are the `epoch_pred_*`
# settings (config.R, stage timing_epoch_prediction), whose one home is the plan's section "Predictions" (a test keeps
# the two equal).
#   neg_status  the negative control's check (timing_epoch_assert_negative(): PASS or INDETERMINATE here, FAIL stops the run)
#   cfg         c(cfg_timing, cfg_timing_epoch)
#   pred        the prediction thresholds (cfg_timing_epoch_prediction)
plan_0025_text <- function(stacks_file, ephemeris_file, holdout_file, negative_file, neg_status, claimed_period, cfg, pred) {
  rd <- function(path) utils::read.csv(path, check.names = FALSE, stringsAsFactors = FALSE)
  st <- rd(stacks_file)
  eph <- rd(ephemeris_file)
  ho <- rd(holdout_file)
  neg <- rd(negative_file)
  claim <- claimed_period
  yn <- function(x) ifelse(is.na(x), NA_character_, ifelse(x, "yes", "no"))

  # stacks: each time to the decimal of its own uncertainty's leading digit (display only; the CSV keeps full precision)
  s <- st
  sg <- s$sigma_d
  for (cn in c("centre", "mid", "bias_d")) s[[cn]] <- ifelse(is.na(sg), timing_sig(s[[cn]], 6L), timing_at_err(s[[cn]], sg))
  s$delta <- ifelse(is.na(sg), timing_sig(s$delta, 2L), timing_at_err(s$delta, sg))
  s$sigma_d <- timing_sig(sg, 1L)
  s$dchi2 <- timing_sig(s$dchi2, 2L)
  s$null_share <- timing_sig(s$null_share, 2L)

  # ephemeris: the period with its effective uncertainty (the alias spacing when the cycle count is not settled)
  e <- eph
  e$dchi2_second_scaled <- e$dchi2_second / pmax(1, e$chi2_red, na.rm = TRUE)
  e$alias_spacing <- ifelse(is.na(e$span_d) | e$span_d <= 0, NA_real_, e$period^2 / e$span_d)
  settled <- as.logical(e$settled)
  pd <- timing_period_display(e$period, e$period_err, e$alias_spacing, !settled)
  e$period <- pd$period
  e$period_err <- pd$err
  e$alias_spacing <- timing_sig(e$alias_spacing, 1L)
  e$t0_err <- timing_sig(e$t0_err, 1L)
  e$settled <- yn(settled)
  for (cn in c("chi2_red", "dchi2_second", "dchi2_second_scaled")) e[[cn]] <- timing_sig(e[[cn]], 2L)
  e <- e[, c("fit", "fit_sectors", "n_times", "period", "period_err", "alias_spacing", "settled", "t0_err",
             "chi2_red", "n_hyp", "n_alias", "dchi2_second", "dchi2_second_scaled", "reason")]

  h <- ho[, c("held_sector", "fit_sectors", "held_entry", "n_fit_times", "n_held_times", "n_alias", "settled",
              "n_matched", "chance_p", "outcome", "reason")]
  h$settled <- yn(as.logical(h$settled))
  h$chance_p <- timing_sig(h$chance_p, 2L)

  n_out <- function(d, o) sum(d$outcome == o)
  verdict <- sprintf(
    "Real light curves, %d hold-outs: %d PASS, %d FAIL, %d INDETERMINATE. The pre-registered statement 'at least %d of %d hold-outs PASS' %s.",
    nrow(ho), n_out(ho, "PASS"), n_out(ho, "FAIL"), n_out(ho, "INDETERMINATE"),
    pred$epoch_pred_min_holdout_pass, nrow(ho),
    if (n_out(ho, "PASS") >= pred$epoch_pred_min_holdout_pass) "held" else "did not hold")
  reasons <- table(ho$reason)
  verdict2 <- paste0("Reasons given by the rule: ",
                     paste(sprintf("%s (%d)", names(reasons), as.integer(reasons)), collapse = "; "), ".")

  ng <- neg[, c("variant", "held_sector", "fit_sectors", "held_entry", "n_placebo_times", "n_required", "reached",
                "n_matched", "chance_p", "outcome", "reason")]
  ng$chance_p <- timing_sig(ng$chance_p, 2L)
  neg_sentence <- sprintf(
    "Negative control (flipped and shifted variants scored against the real ephemeris), %d placebo hold-outs: %d PASS, %d FAIL, %d INDETERMINATE; %d of them reached the scoring step. The check that every one is scored: %s (%s). The rule 'no placebo hold-out PASSes' %s.",
    nrow(neg), n_out(neg, "PASS"), n_out(neg, "FAIL"), n_out(neg, "INDETERMINATE"), sum(neg$reached), neg_status,
    switch(neg_status, PASS = "all were scored",
           INDETERMINATE = "a real ephemeris was missing for at least one, so it could not be scored against",
           "not all were scored"),
    if (any(neg$outcome == "PASS")) "did not hold: the procedure finds agreement in noise, so the real result is untrustworthy" else "held")

  real_st <- st[st$variant == "real", ]
  neg_st <- st[st$variant != "real" & !is.na(st$stack_status) & st$stack_status != "not needed", ]
  n_neg_stack <- sum(neg_st$stack_status == "stacked")
  s6_stacked <- any(real_st$sector == 6L & real_st$entry == "stacked") &&
    all(real_st$entry[real_st$sector != 6L] == "per_transit")
  all_fit <- eph[eph$fit == "all", ]
  all_made <- nrow(all_fit) == 1L && !is.na(all_fit$n_times)
  all_pd <- if (all_made) {
    d <- timing_period_display(all_fit$period, all_fit$period_err,
                               if (!is.na(all_fit$span_d) && all_fit$span_d > 0) all_fit$period^2 / all_fit$span_d else NA_real_,
                               !as.logical(all_fit$settled))
    paste0(d$period, " ± ", d$err)
  }
  at_most <- function(k, what) if (k == 0L) paste("no", what) else sprintf("at most %d %s", k, what)
  entries <- paste(sprintf("Sector %d %s", real_st$sector, real_st$entry), collapse = ", ")
  pred_tbl <- data.frame(
    prediction = c("1. Sector 6 enters as a stacked epoch; Sectors 32 and 98 stay per_transit",
                   sprintf("2. %s", at_most(pred$epoch_pred_max_negative_stack, "negative-variant stack passes its gate")),
                   sprintf("3. the negative control is scored in all %d placebo hold-outs", nrow(neg)),
                   sprintf("3. %s", at_most(pred$epoch_pred_max_negative_pass, "placebo hold-out PASSes")),
                   "4. the three-sector real ephemeris is fitted and its period is within the claim's tolerance",
                   sprintf("5. %s", at_most(pred$epoch_pred_max_holdout_fail, "real hold-out FAILs")),
                   sprintf("6. at least %d of the %d real hold-outs PASS", pred$epoch_pred_min_holdout_pass, nrow(ho))),
    observed = c(entries, n_neg_stack, sprintf("%d of %d (check %s)", sum(neg$reached), nrow(neg), neg_status),
                 n_out(neg, "PASS"),
                 if (all_made) sprintf("settled %s, period %s d", yn(as.logical(all_fit$settled)), all_pd) else
                   sprintf("not fitted: %s", all_fit$reason),
                 n_out(ho, "FAIL"), n_out(ho, "PASS")),
    held = c(s6_stacked,
             n_neg_stack <= pred$epoch_pred_max_negative_stack,
             identical(neg_status, "PASS"),
             n_out(neg, "PASS") <= pred$epoch_pred_max_negative_pass,
             if (all_made) abs(all_fit$period - claim) / claim <= cfg$inj_tolerance else NA,
             n_out(ho, "FAIL") <= pred$epoch_pred_max_holdout_fail,
             n_out(ho, "PASS") >= pred$epoch_pred_min_holdout_pass),
    stringsAsFactors = FALSE)
  pred_tbl$held <- ifelse(is.na(pred_tbl$held), "could not be tested", ifelse(pred_tbl$held, "held", "did not hold"))
  pred_tbl$observed <- as.character(pred_tbl$observed)

  s6 <- real_st[real_st$sector == 6L, ]
  findings <- c(
    sprintf("- Real entries: %s.", entries),
    if (nrow(s6) == 1L && !is.na(s6$n_windows)) {
      sprintf("- Sector 6 stack: status %s, %d covered transits, delta chi-squared %s.",
              s6$stack_status, as.integer(s6$n_windows), timing_sig(s6$dchi2, 2L))
    },
    if (nrow(s6) == 1L && !is.na(s6$null_n)) {
      sprintf("- Diagnostic added after the first computation (not a rule): with no box injected, the Sector 6 stack of the real light curve at %d random phases where no signal is predicted reaches the stack gate (delta chi-squared of at least %g) in %s of them, against %s for the same stack of the flipped and %s of the shifted light curve at their own random phases; the stack at the predicted phase has delta chi-squared %s.",
              as.integer(s6$null_n), cfg$epoch_min_dchi2, sprintf("%.0f%%", 100 * s6$null_share),
              paste(sprintf("%.0f%%", 100 * st$null_share[st$variant == "flipped" & st$sector == 6L]), collapse = ""),
              paste(sprintf("%.0f%%", 100 * st$null_share[st$variant == "shifted" & st$sector == 6L]), collapse = ""),
              timing_sig(s6$dchi2, 2L))
    },
    if (all_made) {
      sprintf("- The three-sector fit: chi-squared per degree of freedom %s; the next cycle count is %s chi-squared away (%s once the errors are scaled); settled: %s.",
              timing_sig(all_fit$chi2_red, 2L), timing_sig(all_fit$dchi2_second, 2L),
              timing_sig(all_fit$dchi2_second / pmax(1, all_fit$chi2_red), 2L), yn(as.logical(all_fit$settled)))
    },
    sprintf("- Settled cycle counts in the %d real hold-out fits: %d.", nrow(ho), sum(as.logical(ho$settled), na.rm = TRUE)),
    "- Where the cycle count is not settled the period is shown with the alias spacing as its uncertainty, not the formal error."
  )

  list(
    stacks = md_table(s[, c("variant", "sector", "entry", "n_timed", "stack_status", "n_windows", "k_ref", "centre",
                            "mid", "delta", "dchi2", "sigma_d", "bias_d", "n_accept", "null_n", "null_share")]),
    ephemeris = md_table(e),
    ephemeris_note = "Epoch 0 is the first entry time of the earliest fitted sector; errors are scaled by the square root of chi2_red when it exceeds 1; they are conditional on the chosen cycle count. settled is the plan's Rule 4 (the next cycle count is at least epoch_settle_dchi2 away after dividing by max(1, chi2_red)). Where settled is no, period_err is the alias spacing (P squared over the span of the fitted mid-times), not the formal error, and the period is shown to the same decimal.",
    holdout = md_table(h),
    verdict_sentence = c(verdict, "", verdict2),
    negative = md_table(ng),
    negative_sentence = neg_sentence,
    predictions = md_table(pred_tbl),
    findings = findings
  )
}
