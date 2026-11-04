# Controls, determinism and fidelity of the detector search (plans/0021-ccd-search.md), on the
# HOSTED shard 1. Run it after the smoke project (it takes the control star from that run's
# results) and keep the output with the plan.
#   Rscript --vanilla scripts/ccd_search_controls.R [--project=ccd_search_smoke]
# 1. published control: is any star of controls/article_claims.csv in the hosted stars table?
# 2. injection control: in the lowest-noise searched star of shard 1, a box of the calibration's
#    period, duration and depth is injected (positive: must be recovered) and none (negative:
#    must not be) -- run_injection() on the star as read from the hosted file.
# 3. determinism: five stars of shard 1 searched twice give the same rows (except seconds).
# 4. fidelity: three stars of shard 1 fetched again from MAST by fetch_reduce_star() have the
#    hosted cadences and the same search row. A fetch that fails is INDETERMINATE for that star.
# Writes NEW csv files under plans/ (refuses to overwrite). Exit: 0 all pass, 1 a check failed,
# 3 nothing failed but a fidelity check could not be made, 2 usage.
args <- commandArgs(trailingOnly = TRUE)
flags <- grep("^--", args, value = TRUE)
project <- "ccd_search_smoke"
for (fl in flags) if (grepl("^--project=", fl)) project <- sub("^--project=", "", fl)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
if (length(setdiff(args, flags)) > 0L || length(setdiff(flags, grep("^--project=", flags, value = TRUE))) > 0L ||
      !project %in% c("ccd_search", "ccd_search_smoke")) {
  message("usage: ccd_search_controls.R [--project=ccd_search|ccd_search_smoke]")
  quit(save = "no", status = 2L)
}
proj <- PIPELINE_PROJECTS[[project]]
cfg <- get(proj$config)
paths <- file.path("plans", c("ccd_search_published_control.csv", "ccd_search_controls.csv",
                              "ccd_search_determinism.csv", "ccd_search_fidelity.csv"))
if (any(file.exists(paths))) {
  message("refusing to overwrite: ", paste(paths[file.exists(paths)], collapse = ", "))
  quit(save = "no", status = 1L)
}
cfg_source <- stage_cfg(cfg, CONFIG_STAGES_CCD_SEARCH$source)
cfg_search <- stage_cfg(cfg, CONFIG_STAGES_CCD_SEARCH$search)
cfg_cal <- stage_cfg(cfg, CONFIG_STAGES$calibrate)
cfg_fetch <- stage_cfg(cfg, CONFIG_STAGES$fetch)
cat("PROGRESS: reading the hosted tables\n")

# 1. the published control against the detector's star list
claims <- read_control_claims(cfg$control_claims_file)
hosted_stars <- read_hosted_table(cfg_source, "stars.parquet")
claim_tic <- as.numeric(claims$tic_id)
pub <- tibble::tibble(tic_id = claim_tic,
                      hosted_rows_for_star = vapply(claim_tic, function(t) sum(hosted_stars$tic_id == t), numeric(1)),
                      hosted_stars = nrow(hosted_stars))
pub$on_this_detector <- pub$hosted_rows_for_star > 0
print(pub)

# the shard-1 file, checked against shards.parquet
shards <- read_hosted_shards(cfg_source)
job <- make_search_jobs(shards, max_shards = 1L)[[1]]
local <- tempfile(fileext = ".parquet")
on.exit(unlink(local), add = TRUE)
ccd_search_get(hf_object_url(ccd_search_base(cfg_source), shard_file_path("cadences", job$shard)), local,
               cfg_source$source_tries, cfg_source$source_wait_s, cfg_source$source_timeout_s)
check_shard_file(local, job)
cad <- as.data.frame(nanoparquet::read_parquet(local))
star_cad <- function(tic) {
  d <- cad[cad$tic_id == tic, c("tic_id", "time", "flux", "flux_err")]
  tibble::as_tibble(d)
}
item_of <- function(tic) list(manifest = tibble::tibble(tic_id = as.numeric(tic)), cadences = star_cad(tic))

# 2. injection controls on the lowest-noise searched star of the shard
res <- targets::tar_read(search_results, store = proj$store)
res1 <- res[res$shard == job$shard & res$search_status == "ok", ]
control_tic <- res1$tic_id[which.min(res1$noise_ppm)]
cat(sprintf("PROGRESS: injection controls on star %.0f of shard %d\n", control_tic, job$shard))
controls <- ccd_search_injection_controls(star_cad(control_tic), cfg_cal)
print(controls)

# 3. determinism on the first five stars of the shard
first <- sort(unique(cad$tic_id))
cat("PROGRESS: determinism, 5 stars searched twice\n")
det <- ccd_search_determinism(lapply(first[1:5], item_of), cfg_search, job$shard)
print(det)

# 4. fidelity on three stars (the first three searched ok in the run's results)
fid_tics <- utils::head(sort(res1$tic_id), 3)
cat("PROGRESS: fidelity, 3 stars fetched again from MAST\n")
fid <- dplyr::bind_rows(lapply(fid_tics, function(t) {
  f <- fetch_reduce_star(t, cfg_fetch)
  if (!identical(f$manifest$status, "ok") || is.null(f$cadences)) {
    return(tibble::tibble(tic_id = t, rows_hosted = NA_integer_, rows_fetched = NA_integer_, max_diff_time = NA_real_,
                          max_diff_flux = NA_real_, max_diff_flux_err = NA_real_, same = NA, search_same = NA,
                          state = "INDETERMINATE", detail = paste("fetch:", f$manifest$status)))
  }
  fetched <- as.data.frame(f$cadences)
  cmp <- ccd_search_fidelity(star_cad(t), fetched, t)
  a <- search_item_row(item_of(t), cfg_search, job$shard)
  b <- search_item_row(list(manifest = tibble::tibble(tic_id = as.numeric(t)),
                            cadences = tibble::as_tibble(fetched[, c("tic_id", "time", "flux", "flux_err")])),
                       cfg_search, job$shard)
  drop <- c("seconds", "bin_seconds", "bls_seconds", "flipped_seconds")
  cmp$search_same <- isTRUE(all.equal(a[, setdiff(names(a), drop)], b[, setdiff(names(b), drop)], tolerance = 0))
  cmp$state <- if (cmp$same && cmp$search_same) "PASS" else "FAIL"
  cmp$detail <- ""
  cmp
}))
print(fid)

utils::write.csv(pub, paths[1], row.names = FALSE)
utils::write.csv(controls, paths[2], row.names = FALSE)
utils::write.csv(det, paths[3], row.names = FALSE)
utils::write.csv(fid, paths[4], row.names = FALSE)
cat("wrote", paths, "\n")
failed <- !all(controls$pass) || !all(det$identical) || any(fid$state == "FAIL", na.rm = TRUE)
if (failed) {
  cat("a check FAILED\n")
  quit(save = "no", status = 1L)
}
if (any(fid$state == "INDETERMINATE")) {
  cat("fidelity: INDETERMINATE for", sum(fid$state == "INDETERMINATE"), "star(s); the other checks passed\n")
  quit(save = "no", status = 3L)
}
cat("all checks passed\n")
quit(save = "no", status = 0L)
