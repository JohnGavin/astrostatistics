# Load config and pipeline functions into the test environment.
project_root <- normalizePath(file.path(testthat::test_path(), "..", ".."))
source(file.path(project_root, "config.R"))
for (f in list.files(file.path(project_root, "R"), pattern = "\\.R$",
                     full.names = TRUE)) {
  source(f)
}

# Synthetic light curve shaped like a binned QLP series: ~57.4 d at 10 min.
# Box transit of `depth` every `period` days when depth > 0.
synthetic_lc <- function(period = 3.18, depth = 2e-3, seed = 1, sd = 1e-3,
                         t0 = 3989.0, duration = 0.08) {
  n <- 8280
  time <- 3988.5 + (seq_len(n) - 1) * (10 / 1440)
  flux <- withr::with_seed(seed, 1 + stats::rnorm(n, 0, sd))
  if (depth > 0) {
    flux <- inject_box(time, flux, period, t0, duration, depth)
  }
  list(time = time, flux = flux, err = rep(sd, n))
}

# Replace a pipeline function for the calling test, restore on exit.
local_override <- function(name, fn, env = globalenv(), frame = parent.frame()) {
  old <- get(name, envir = env)
  assign(name, fn, envir = env)
  withr::defer(assign(name, old, envir = env), envir = frame)
}
