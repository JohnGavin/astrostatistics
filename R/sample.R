# Target list and the reproducible random sample.

# Download the QLP target list into data/ (format = "file" target).
download_target_list <- function(url = CONFIG$target_list_url,
                                 dir = CONFIG$data_dir) {
  dir.create(dir, showWarnings = FALSE, recursive = TRUE)
  dest <- file.path(dir, basename(url))
  h <- curl::new_handle(timeout = 600)
  res <- curl::curl_fetch_disk(url, dest, handle = h)
  if (res$status_code != 200L) {
    cli::cli_abort(c(
      "x" = "Target list download failed with HTTP {res$status_code}.",
      "i" = url
    ))
  }
  dest
}

# Read the target list: columns TIC_ID, RA, DEC; the header line starts with "#".
read_target_list <- function(path) {
  x <- utils::read.csv(path, header = TRUE, comment.char = "",
                       colClasses = c("character", "numeric", "numeric"))
  names(x) <- c("tic_id", "ra", "dec")
  x$tic_id <- as.numeric(x$tic_id)
  if (anyNA(x$tic_id) || anyDuplicated(x$tic_id)) {
    cli::cli_abort("Target list has missing or duplicated TIC ids.")
  }
  tibble::as_tibble(x)
}

# First n rows of ONE seeded shuffle of the target list, so the n = 100
# sample is a superset (prefix) of the n = 10 sample.
sample_ids <- function(target_list, n = CONFIG$n_stars, seed = CONFIG$seed) {
  total <- nrow(target_list)
  if (n > total) {
    cli::cli_abort("Cannot sample {n} stars from {total}.")
  }
  perm <- withr::with_seed(
    seed,
    sample.int(total),
    .rng_kind = "Mersenne-Twister",
    .rng_normal_kind = "Inversion",
    .rng_sample_kind = "Rejection"
  )
  target_list[perm[seq_len(n)], , drop = FALSE]
}

# Fails unless `small` is exactly the first length(small) entries of `big`.
assert_prefix <- function(big, small) {
  if (length(small) > length(big) ||
        !identical(as.numeric(big[seq_along(small)]), as.numeric(small))) {
    cli::cli_abort("The sample does not start with the previous stage's sample.")
  }
  TRUE
}
