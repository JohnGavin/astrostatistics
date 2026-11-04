# POST HOC (plans/0022-flipped-tail.md, "Post hoc"): after the pre-registered measurements all
# came out REFUTED, the table of TOP stars showed stripes of nearly constant declination whose
# event times fall steadily with right ascension. This script measures that on the committed
# plans/flipped_tail_stars.csv: per declination group, a straight-line fit of event time on right
# ascension and a permutation p-value. It was written after seeing the pre-registered result and
# is not part of the decision rule.
# Usage: Rscript --vanilla scripts/posthoc_flipped_tail_tracks.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
x <- utils::read.csv("plans/flipped_tail_stars.csv", stringsAsFactors = FALSE)
top <- x[x$cohort == "TOP" & x$reproduced %in% TRUE, ]
ctrl <- x[x$cohort == "CTRL" & x$reproduced %in% TRUE & is.finite(x$dom_time), ]
tr <- ft_track_fit(top$ra, top$dec, top$dom_time, gap = 0.15, min_n = 5L, n_perm = 2000L, seed = 24098L)
# the same grouping on 100 random CTRL stars, for scale
set.seed(1)
tr_ctrl <- ft_track_fit(ctrl$ra[1:100], ctrl$dec[1:100], ctrl$dom_time[1:100], gap = 0.15, min_n = 5L,
                        n_perm = 2000L, seed = 24098L)
tr$cohort <- "TOP"
if (nrow(tr_ctrl) > 0L) tr_ctrl$cohort <- "CTRL"
out <- rbind(tr, tr_ctrl)
print(as.data.frame(out), digits = 4)
utils::write.csv(out, "plans/flipped_tail_posthoc_tracks.csv", row.names = FALSE, na = "")
# stars in groups with R squared >= 0.5 and p < 0.01
good <- tr$group[tr$r_squared >= 0.5 & tr$p_perm < 0.01]
cat("TOP stars in track-like groups:", "see csv; groups:", length(good), "of", nrow(tr), "\n")
