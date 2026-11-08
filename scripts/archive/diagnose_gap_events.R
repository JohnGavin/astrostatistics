# POST HOC follow-up of plans/0018-period-grid.md Amendment 1b: in the lost rows,
# do alternate transits of the injected period fall in data gaps (so a 2P fold sees
# the same transits and P cannot be told from 2P)? Compared with all other rows
# recovered by autoperiod. Reads the store READ ONLY and plans/grid_loss_rows.csv.
# Writes plans/harmonic_tie_gap_events.csv. Usage:
#   Rscript --vanilla scripts/archive/diagnose_gap_events.R <targets store>
args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 1L || !dir.exists(args[1])) {
  message("usage: diagnose_gap_events.R <targets store directory>")
  quit(status = 2)
}
store <- normalizePath(args[1])
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
suppressMessages(library(dplyr))
tie <- utils::read.csv("plans/harmonic_tie_rows.csv", stringsAsFactors = FALSE)
design <- as.data.frame(targets::tar_read(inj_design, store = store))
cadences <- targets::tar_read(cadences, store = store)
lcs <- split_injection_lcs(cadences, design)
cfg <- stage_cfg(CONFIG, CONFIG_STAGES$calibrate)
ap <- reticulate::import("astropy.timeseries", convert = TRUE)
one <- function(i) {
  b <- injected_binned(lcs[[i]], design$period[i], design$depth[i], cfg)
  bls <- ap$BoxLeastSquares(b$time, b$flux, dy = b$err)
  r <- bls$power(design$period[i], cfg$bls_durations, objective = cfg$bls_objective, method = "fast")
  ev <- transit_events(b$time, b$flux, design$period[i], as.numeric(r$transit_time), as.numeric(r$duration))
  # fewer than two predicted events: no parity to speak of (NA, counted as not tied)
  par <- if (nrow(ev) >= 2L) parity_summary(ev$n_in) else
    tibble::tibble(events = nrow(ev), with_data = sum(ev$n_in > 0L), odd_with_data = NA_integer_,
                   even_with_data = NA_integer_, one_parity_empty = NA)
  dplyr::bind_cols(tibble::tibble(row = i, inj_period = design$period[i]), par)
}
out <- dplyr::bind_rows(lapply(tie$row, one)) # all 300 rows
out$status <- tie$status[match(out$row, tie$row)]
out$cause <- tie$cause[match(out$row, tie$row)]
out$r_auto <- tie$r_auto[match(out$row, tie$row)]
utils::write.csv(out, "plans/harmonic_tie_gap_events.csv", row.names = FALSE, na = "")
rec_out <- out[tie$auto_recovered[match(out$row, tie$row)], ]
out_all <- out
out <- rec_out
sm <- out |>
  dplyr::group_by(lost = status == "lost") |>
  dplyr::summarise(rows = dplyr::n(), one_parity_empty = sum(one_parity_empty, na.rm = TRUE),
                   median_events = stats::median(events), median_with_data = stats::median(with_data), .groups = "drop")
print(as.data.frame(sm))
cat("lost rows with one parity empty, by cause:\n")
print(as.data.frame(table(out$cause[out$status == "lost"], out$one_parity_empty[out$status == "lost"], dnn = c("cause", "one_parity_empty"))))
cat("rows recovered by autoperiod, one parity empty, by r_auto >= 0.9:\n")
print(as.data.frame(table(r_auto_ge_0.9 = out$r_auto >= 0.9, one_parity_empty = out$one_parity_empty)))

# POST HOC criterion variant (not the plan's rule): a row also counts as recovered
# when the best period is within the tolerance of 2P and one parity of the events is
# empty (the data cannot tell P from 2P). Applied to both grids; R1 is then judged
# with the plan's thresholds. The plan's own R1 (strict criterion) is unchanged.
a <- out_all
tol <- CONFIG$inj_tolerance
a$auto_best <- tie$auto_best_period[match(a$row, tie$row)]
a$ofir_best <- tie$ofir_best_period[match(a$row, tie$row)]
a$depth <- tie$inj_depth[match(a$row, tie$row)]
strict_a <- tie$auto_recovered[match(a$row, tie$row)]
strict_o <- tie$ofir_recovered[match(a$row, tie$row)]
alias_ok <- function(best) (a$one_parity_empty %in% TRUE) & abs(best - 2 * a$inj_period) / (2 * a$inj_period) < tol
loose_a <- strict_a | alias_ok(a$auto_best)
loose_o <- strict_o | alias_ok(a$ofir_best)
depths <- sort(unique(a$depth))
cnt <- function(flag) vapply(depths, function(d) sum(flag[a$depth == d]), integer(1))
alias_tab <- dplyr::bind_rows(lapply(list(autoperiod = loose_a, ofir = loose_o), function(f) {
  tibble::tibble(depth = c(depths, NA), recovered = c(cnt(f), sum(f)))
}), .id = "arm")
alias_tab$strict <- c(cnt(strict_a), sum(strict_a), cnt(strict_o), sum(strict_o))
print(as.data.frame(alias_tab))
r1_alias <- non_inferior_r1(cnt(loose_o), cnt(loose_a))
cat("R1 with the strict criterion (the plan):", non_inferior_r1(cnt(strict_o), cnt(strict_a)), "\n")
cat("R1 with the 2P-aware criterion (post hoc):", r1_alias, "\n")
utils::write.csv(alias_tab, "plans/harmonic_tie_alias_criterion.csv", row.names = FALSE, na = "")
