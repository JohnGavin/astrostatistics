# ISSUES #9: one FITS reader. Compare the old read_qlp_fits() (R/fetch.R at
# commit 07b4279, DET_FLUX only) with the new one on real Sector 98 files, and
# check that a KSPSAP_FLUX file (sectors 6, 32) still reads.
# Output: plans/single_reader_identity.csv. Run from the repo root:
#   Rscript scripts/archive/check_single_reader.R [store]
# `store` is the targets store to read the star list from (read only).
args <- commandArgs(trailingOnly = TRUE)
store <- if (length(args) >= 1) args[1] else "_targets"
for (f in list.files("R", full.names = TRUE)) source(f)
cfg <- list(mast_base = "https://mast.stsci.edu/api/v0.1/Download/file/?uri=mast:HLSP/qlp/")

# the OLD reader, from git history, in its own environment
old_env <- new.env(parent = globalenv())
old_src <- system2("git", c("show", "07b4279:R/fetch.R"), stdout = TRUE)
eval(parse(text = old_src), envir = old_env)
stopifnot(!any(grepl("KSPSAP", old_src)))

stars <- targets::tar_read(stars, store = store)
tics <- head(stars$tic_id, 3)
fetch <- function(tic, sector) {
  dest <- tempfile(fileext = ".fits")
  dl <- download_with_retry(tic_to_url(tic, sector, cfg$mast_base), dest, 3, 120)
  if (!dl$ok) stop("download failed: ", dl$message)
  dest
}
# the new reader returns one extra element, flux_column; everything else must match
same <- function(a, b) identical(a$data, b$data) && identical(a$stellar, b$stellar) &&
  identical(a$orbit_source, b$orbit_source)

rows <- lapply(tics, function(tic) {
  p <- fetch(tic, 98L)
  on.exit(unlink(p))
  o <- old_env$read_qlp_fits(p, 1)
  n <- read_qlp_fits(p, 1)
  perturbed <- n
  perturbed$data$flux[1] <- perturbed$data$flux[1] + 1e-12 # the deliberate failure
  data.frame(tic_id = tic, sector = 98L, rows = nrow(n$data),
             flux_column = n$flux_column, identical = same(o, n),
             identical_when_perturbed = same(o, perturbed),
             old_reader_refuses = NA)
})
# KSPSAP_FLUX file: the old reader must refuse it, the new one read it
ctl <- 4206066
p <- fetch(ctl, 6L)
n6 <- read_qlp_fits(p, 1)
old_refuses <- inherits(try(old_env$read_qlp_fits(p, 1), silent = TRUE), "try-error")
unlink(p)
rows[[length(rows) + 1]] <- data.frame(tic_id = ctl, sector = 6L, rows = nrow(n6$data),
  flux_column = n6$flux_column, identical = NA, identical_when_perturbed = NA,
  old_reader_refuses = old_refuses)
out <- do.call(rbind, rows)
utils::write.csv(out, "plans/single_reader_identity.csv", row.names = FALSE)
print(out)
stopifnot(all(out$identical[out$sector == 98L]), !any(out$identical_when_perturbed[out$sector == 98L], na.rm = TRUE),
          n6$flux_column == "KSPSAP_FLUX", old_refuses, nrow(n6$data) > 0)
