# Fill the generated tables of plans/0011-positive-control.md.
#   claims : controls/article_claims.csv (the single home of the article's values)
#   rule   : config.R, and the noise cutoff from the sample's threshold table
#   verdict, result, signals, events, isolation : plans/control_<name>.csv,
#            written by scripts/record_control.R after the run
#   runlog : the stage 1c-control rows of plans/run_log.csv
# A marker whose source does not exist yet is filled with "Not yet run."
# Idempotent. Usage (any working directory):
#   Rscript --vanilla scripts/render_plan_0011.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

plan <- "plans/0011-positive-control.md"
lines <- readLines(plan)
claims <- read_control_claims(CONFIG$control_claims_file)
cl <- as.data.frame(claims)
for (k in names(cl)) if (inherits(cl[[k]], "Date")) cl[[k]] <- as.character(cl[[k]])

thr_path <- file.path(CONFIG$data_dir, "threshold.parquet")
cutoff <- if (file.exists(thr_path)) {
  thr <- as.data.frame(nanoparquet::read_parquet(thr_path))
  thr$value[thr$metric == CONFIG$control_cutoff_metric]
} else {
  NA_real_
}
text <- list(
  claims = md_table(cl),
  rule = md_table(data.frame(
    setting = c("inj_tolerance", "control_alias_factors", "bls_top_n",
                "control_cutoff_metric", "cutoff value (sample threshold table)",
                "control_radius_nsigma"),
    value = c(format(CONFIG$inj_tolerance), paste(format(CONFIG$control_alias_factors), collapse = ", "),
              format(CONFIG$bls_top_n), CONFIG$control_cutoff_metric,
              if (is.finite(cutoff)) format(signif(cutoff, 4)) else "threshold table not found",
              format(CONFIG$control_radius_nsigma)),
    meaning = c("a period matches when its relative error is below this (strict)",
                "multiples of the claimed period tried: the claim, its half and its double",
                "top signals per star that may match",
                "noise cutoff the control's SNR is compared with",
                "its value in the stage 1c-trim sample, not changed by the control",
                "implied and claimed radius agree within this many errors")
  ))
)
csv <- function(nm) file.path("plans", paste0("control_", nm, ".csv"))
if (file.exists(csv("result"))) {
  res <- utils::read.csv(csv("result"), stringsAsFactors = FALSE)
  text$verdict <- control_sentence(res)
  text$prediction <- md_table(control_prediction_table(res))
}
log <- utils::read.csv(CONFIG$run_log_csv, stringsAsFactors = FALSE)
log <- log[log$stage == CONFIG$stage, c("run", "step", "n_stars", "seconds_sum", "bytes_in", "bytes_out"), drop = FALSE]
if (nrow(log) > 0) text$runlog <- md_table(log)

dir_tmp <- file.path(tempdir(), "control_csv")
dir.create(dir_tmp, showWarnings = FALSE)
markers <- unique(sub("^<!-- BEGIN table:(.*) -->$", "\\1", grep("^<!-- BEGIN table:", lines, value = TRUE)))
for (nm in markers) {
  if (!is.null(text[[nm]])) next
  if (file.exists(csv(nm))) {
    file.copy(csv(nm), file.path(dir_tmp, paste0(nm, ".csv")), overwrite = TRUE)
  } else {
    text[[nm]] <- "Not yet run."
  }
}
writeLines(fill_tables(lines, dir_tmp, text), plan)
message("filled ", plan)
