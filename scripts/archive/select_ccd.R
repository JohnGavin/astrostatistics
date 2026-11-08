# Choose the detector (camera/CCD) of the one-detector slice and record how
# (plans/0019-ccd-slice.md). Reads the network never: it needs the prototype's
# stars table (for the labelled stars) and the target list, both local.
# Usage (any working directory):
#   Rscript --vanilla scripts/archive/select_ccd.R <stars.parquet> <target_list.csv>
# Writes, under plans/:
#   ccd_slice_training_labels.csv  the labelled stars (tic_id, ra, dec, camera, ccd);
#                                  an existing file must be identical, else this stops
#   ccd_slice_selection.csv        every detector's number of target-list stars by
#                                  predicted label, and the chosen one
#   ccd_slice_loo.csv              leave-one-out accuracy of the labelling
# Exit: 0 done, 2 usage.
args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 2L) {
  message("usage: select_ccd.R <stars.parquet> <target_list.csv>")
  quit(status = 2)
}
args <- normalizePath(args, mustWork = TRUE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

stars <- as.data.frame(nanoparquet::read_parquet(args[1]))
train <- stars[!is.na(stars$camera) & !is.na(stars$ccd), CCD_TRAINING_COLUMNS]
train$tic_id <- as.numeric(train$tic_id)
train <- train[order(train$tic_id), ]
assert_ccd_training(train)

csv <- CONFIG_CCD$ccd_training_file
if (file.exists(csv)) {
  old <- utils::read.csv(csv, colClasses = c(tic_id = "character"))
  old$tic_id <- as.numeric(old$tic_id)
  if (!isTRUE(all.equal(old, train, check.attributes = FALSE, tolerance = 1e-9))) {
    cli::cli_abort("{.file {csv}} exists and differs from the stars table; the labels are an input, not overwritten.")
  }
} else {
  utils::write.csv(transform(train, tic_id = sprintf("%.0f", tic_id)), csv, row.names = FALSE)
}

k <- CONFIG_CCD$ccd_k
tl <- read_target_list(args[2])
t0 <- proc.time()[["elapsed"]]
classes <- ccd_classify(train, tl$ra, tl$dec, k = k)
cat(sprintf("labelled %d target-list stars in %.1f s\n", nrow(tl), proc.time()[["elapsed"]] - t0))
ch <- ccd_choose(classes)
unan <- tapply(classes$agree == 1, classes$label, sum)
sel <- transform(ch$counts, share = n_stars / sum(n_stars),
                 n_unanimous = as.integer(unan[label]),
                 chosen = label == ch$label)
sel <- sel[, c("label", "camera", "ccd", "n_stars", "share", "n_unanimous", "chosen")]
utils::write.csv(sel, "plans/ccd_slice_selection.csv", row.names = FALSE)
loo <- ccd_loo_accuracy(train, k)
utils::write.csv(loo, "plans/ccd_slice_loo.csv", row.names = FALSE)
print(sel, row.names = FALSE)
print(loo, row.names = FALSE)
cat(sprintf("chosen: camera %d CCD %d (%s) with %d predicted stars, %d with %d of %d neighbours agreeing\n",
            ch$camera, ch$ccd, ch$label, ch$counts$n_stars[1], sel$n_unanimous[1], k, k))
