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
