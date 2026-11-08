# Fill the tables and sentences of plans/0024-transit-timing.md between their BEGIN/END markers
# from plans/transit_*.csv (written by the targets out_timing_result_* or by
# scripts/run_transit_timing.R). Nothing between a marker is typed except the thresholds of the
# plan's predictions (MANUAL: no source other than the plan's own text, section "Predictions").
# Idempotent. Usage (any working directory):
#   Rscript --vanilla scripts/render_plan_0024.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

cfg <- stage_cfg(CONFIG, CONFIG_STAGES$timing)
rd <- function(name) utils::read.csv(file.path("plans", paste0("transit_", name, ".csv")),
                                     check.names = FALSE, stringsAsFactors = FALSE)
times <- rd("times")
eph <- rd("ephemeris")
ho <- rd("holdout")
claim <- read_control_claims(CONFIG$control_claims_file)$claimed_period_days[1]

statuses <- c("timed", "not_covered", "no_dip", "at_window_edge", "calibration_failed", "sigma_too_large")
counts <- do.call(rbind, lapply(split(times, list(times$variant, times$sector), drop = TRUE), function(d) {
  row <- data.frame(variant = d$variant[1], sector = d$sector[1], predicted = nrow(d))
  for (s in statuses) row[[s]] <- sum(d$status == s)
  row
}))
counts <- counts[order(match(counts$variant, TIMING_VARIANTS), counts$sector), ]

# fixed decimals as text (md_table cuts numbers to 4 significant digits, which would turn a time
# like 3998.73 into 3999)
fx <- function(x, d) ifelse(is.na(x), NA_character_, formatC(x, format = "f", digits = d))
real_timed <- times[times$variant == "real" & times$status == "timed",
                    c("sector", "k", "centre", "mid", "sigma_d", "dchi2", "bias_d", "n_accept")]
# times and the bias at the decimal of their own uncertainty's leading digit; sigma_d to 1
# significant figure, dchi2 to 2 (display only; the CSV keeps full precision)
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
  "Real light curves, %d hold-outs: %d PASS, %d FAIL, %d INDETERMINATE. The pre-registered statement 'at least 2 of 3 hold-outs PASS' %s.",
  nrow(real), n_out(real, "PASS"), n_out(real, "FAIL"), n_out(real, "INDETERMINATE"),
  if (n_out(real, "PASS") >= 2L) "held" else "did not hold")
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

# the plan's predictions; thresholds MANUAL: the plan's own text (section "Predictions")
n_timed <- function(s) sum(times$variant == "real" & times$sector == s & times$status == "timed")
all_fit <- eph[eph$variant == "real" & eph$fit == "all", ]
all_made <- nrow(all_fit) == 1L && !is.na(all_fit$n_times)
all_pd <- if (all_made) {
  secs <- as.integer(strsplit(all_fit$fit_sectors, ";", fixed = TRUE)[[1L]])
  d <- timing_period_display(all_fit$period, all_fit$period_err,
         timing_alias_spacing(all_fit$period, times$mid[times$variant == "real" & times$status == "timed" & times$sector %in% secs]),
         timing_cycle_ambiguous(all_fit$dchi2_second, all_fit$chi2_red, cfg))
  paste0(d$period, " \u00b1 ", d$err)
}
pred <- data.frame(
  prediction = c("1. Sector 98: at least 6 transits timed", "1. Sector 32: at least 3 transits timed",
                 "1. Sector 6: at least 2 transits timed", "2. at least 2 of the 3 hold-outs PASS",
                 "2. no hold-out FAILs", "3. no negative-control hold-out PASSes",
                 "4. the three-sector ephemeris is unique and its period is within the claim's tolerance"),
  observed = c(n_timed(98L), n_timed(32L), n_timed(6L), n_out(real, "PASS"), n_out(real, "FAIL"),
               n_out(neg, "PASS"),
               if (all_made) sprintf("n_alias %d, period %s d", all_fit$n_alias, all_pd) else
                 sprintf("not fitted: %s", all_fit$reason)),
  held = c(n_timed(98L) >= 6L, n_timed(32L) >= 3L, n_timed(6L) >= 2L, n_out(real, "PASS") >= 2L,
           n_out(real, "FAIL") == 0L, n_out(neg, "PASS") == 0L,
           if (all_made) all_fit$n_alias == 1L && abs(all_fit$period - claim) / claim <= cfg$inj_tolerance else NA),
  stringsAsFactors = FALSE)
pred$held <- ifelse(is.na(pred$held), "could not be tested", ifelse(pred$held, "held", "did not hold"))
pred$observed <- as.character(pred$observed)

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

tmp <- file.path(tempdir(), "plan0024")
dir.create(tmp, showWarnings = FALSE)
text <- list(
  status_counts = md_table(counts),
  timed_real = md_table(real_timed),
  ephemeris = md_table(e),
  ephemeris_note = "Epoch 0 is the first timed transit of the earliest fitted sector; errors are scaled by the square root of chi2_red when it exceeds 1; they are conditional on the chosen cycle count. Where ambiguous is yes (the next cycle count is within the alias threshold once the errors are scaled), period_err is the alias spacing (P squared over the span of the fitted mid-times), not the formal error, and the period is shown to the same decimal.",
  holdout = md_table(h),
  verdict_sentence = c(verdict, "", verdict2),
  negative_sentence = neg_sentence,
  predictions = md_table(pred),
  findings = findings
)
plan <- "plans/0024-transit-timing.md"
writeLines(fill_tables(readLines(plan), tmp, text), plan)
message("filled ", plan)
