# One-CCD slice (plans/0019-ccd-slice.md, ISSUES.md #7). The QLP target list has
# only TIC_ID, RA and DEC, so which camera and detector (CCD) a star falls on is
# not known until its file is read. The slice therefore labels every target-list
# star by its nearest labelled neighbours on the sky: the labelled stars are the
# 1,000-star prototype sample (camera and ccd from its FITS headers), kept in
# plans/ccd_slice_training_labels.csv. After the fetch, the header's own camera
# and ccd say how many of the slice's stars are on the chosen CCD (purity).
# No function here reads CONFIG; settings arrive as arguments.

CCD_TRAINING_COLUMNS <- c("tic_id", "ra", "dec", "camera", "ccd")

# The labelled stars from the committed CSV (format = "file" target input). The
# TIC id is read as text and then as a number, so a 10-digit id keeps every digit.
read_ccd_training <- function(path) {
  x <- utils::read.csv(path, colClasses = c(tic_id = "character"))
  x$tic_id <- as.numeric(x$tic_id)
  assert_ccd_training(x)
  x[, CCD_TRAINING_COLUMNS]
}

# Fails (cli_abort) unless the slice's tables agree: a manifest row for every
# sampled star, and a stars row for every manifest row.
check_slice_integrity <- function(sampled_ids, manifest, stars) {
  if (!setequal(manifest$tic_id, sampled_ids) || anyDuplicated(manifest$tic_id) > 0L) {
    cli::cli_abort("The manifest does not hold each sampled star exactly once.")
  }
  if (!setequal(stars$tic_id, sampled_ids) || anyDuplicated(stars$tic_id) > 0L) {
    cli::cli_abort("The stars table does not hold each sampled star exactly once.")
  }
  TRUE
}

# "camera-ccd", the label of one detector (e.g. "2-3")
ccd_label <- function(camera, ccd) {
  ifelse(is.na(camera) | is.na(ccd), NA_character_,
         sprintf("%d-%d", as.integer(camera), as.integer(ccd)))
}

# Points on the unit sphere from right ascension and declination in degrees.
sky_unit_vectors <- function(ra, dec) {
  r <- ra * pi / 180
  d <- dec * pi / 180
  cbind(cos(d) * cos(r), cos(d) * sin(r), sin(d))
}

# Checks the labelled stars: the columns exist, ids are unique, every position
# is finite and every camera / ccd is a whole number from 1 to 4.
assert_ccd_training <- function(train) {
  absent <- setdiff(CCD_TRAINING_COLUMNS, names(train))
  if (length(absent) > 0) {
    cli::cli_abort("The labelled stars lack column{?s} {.field {absent}}.")
  }
  if (nrow(train) < 10L) {
    cli::cli_abort("Only {nrow(train)} labelled star{?s}: too few to label a sky position.")
  }
  if (anyDuplicated(train$tic_id) > 0L) {
    cli::cli_abort("The labelled stars hold a duplicated tic_id.")
  }
  ok <- is.finite(train$ra) & is.finite(train$dec) &
    train$camera %in% 1:4 & train$ccd %in% 1:4
  if (!all(ok)) {
    cli::cli_abort("{sum(!ok)} labelled row{?s} without a finite position or a camera and ccd from 1 to 4.")
  }
  invisible(TRUE)
}

# Label each query position with the majority camera-ccd of its k nearest
# labelled stars (angular distance). `agree` is the share of the k that carry the
# winning label (1 = all agree, so the position is well inside one detector).
# Ties between labels go to the label of the nearest neighbour among the tied.
# `skip_self`: the query IS the training set; a star is not its own neighbour
# (leave-one-out). Returns a data frame (label, agree), one row per query row.
ccd_classify <- function(train, query_ra, query_dec, k = 7L, chunk = 4000L,
                         skip_self = FALSE) {
  assert_ccd_training(train)
  if (length(k) != 1L || k < 1L || k >= nrow(train)) {
    cli::cli_abort("{.arg k} must be one whole number below the number of labelled stars.")
  }
  lab <- ccd_label(train$camera, train$ccd)
  tv <- sky_unit_vectors(train$ra, train$dec)
  n <- length(query_ra)
  label <- character(n)
  agree <- numeric(n)
  starts <- seq.int(1L, max(n, 1L), by = chunk)
  for (s in starts[starts <= n]) {
    idx <- s:min(s + chunk - 1L, n)
    sim <- sky_unit_vectors(query_ra[idx], query_dec[idx]) %*% t(tv)
    if (skip_self) sim[cbind(seq_along(idx), idx)] <- -Inf
    for (j in seq_along(idx)) {
      nb <- order(sim[j, ], decreasing = TRUE)[seq_len(k)]
      votes <- table(lab[nb])
      top <- names(votes)[votes == max(votes)]
      win <- lab[nb][lab[nb] %in% top][1L]
      label[idx[j]] <- win
      agree[idx[j]] <- max(votes) / k
    }
  }
  data.frame(label = label, agree = agree, stringsAsFactors = FALSE)
}

# Fraction of the labelled stars whose leave-one-out label equals their header
# label (how well sky position alone gives the detector), and the same among the
# stars whose k neighbours all agree.
ccd_loo_accuracy <- function(train, k = 7L) {
  got <- ccd_classify(train, train$ra, train$dec, k = k, skip_self = TRUE)
  truth <- ccd_label(train$camera, train$ccd)
  full <- got$agree == 1
  data.frame(n = nrow(train), k = k, accuracy = mean(got$label == truth),
             n_unanimous = sum(full),
             accuracy_unanimous = if (any(full)) mean(got$label[full] == truth[full]) else NA_real_)
}

# The detector with the most target-list stars (by predicted label); ties go to
# the lowest camera, then the lowest ccd. `classes` is ccd_classify()'s result for
# the whole target list. Returns list(camera, ccd, label, counts) where counts is
# a data frame of every label with its number of stars, largest first.
ccd_choose <- function(classes) {
  counts <- as.data.frame(table(label = classes$label), responseName = "n_stars",
                          stringsAsFactors = FALSE)
  if (nrow(counts) == 0L) {
    cli::cli_abort("No star was labelled; cannot choose a detector.")
  }
  counts$camera <- as.integer(substr(counts$label, 1L, 1L))
  counts$ccd <- as.integer(substr(counts$label, 3L, 3L))
  counts <- counts[order(-counts$n_stars, counts$camera, counts$ccd), , drop = FALSE]
  rownames(counts) <- NULL
  list(camera = counts$camera[1L], ccd = counts$ccd[1L], label = counts$label[1L],
       counts = counts)
}

# Target-list stars labelled with `label` AND with all k neighbours agreeing:
# the pool the sample is drawn from. Rows keep the target list's order.
ccd_pool <- function(target_list, classes, label) {
  if (nrow(classes) != nrow(target_list)) {
    cli::cli_abort("{nrow(classes)} labels for {nrow(target_list)} target-list stars.")
  }
  target_list[classes$label == label & classes$agree == 1, , drop = FALSE]
}

# The slice's stars table: one row per sampled star from the manifest (status,
# magnitude, radius, temperature, camera, ccd), the position from the target
# list, and a search_status that says why there is no search (the storage test
# runs no search). A star with no usable row is `no_good_rows`, as in the
# prototype; every other star is `not_searched`.
build_slice_stars <- function(manifest, target_list) {
  stars <- manifest[, c("tic_id", "status", "tessmag", "radius", "teff", "camera", "ccd")]
  stars <- merge(stars, target_list[, c("tic_id", "ra", "dec")], by = "tic_id",
                 all.x = TRUE, sort = FALSE)
  usable <- manifest$rows_kept[match(stars$tic_id, manifest$tic_id)]
  stars$search_status <- ifelse(is.na(usable) | usable == 0L, "no_good_rows", "not_searched")
  stars <- stars[order(stars$tic_id), , drop = FALSE]
  tibble::as_tibble(stars)
}

# Stack the per-star branches into the tables the slice keeps: manifest,
# cadences and quality_bits. The per-file-row table (quality_cadences) stays in
# the branches and is not stacked: stacking it needs ~6 bytes x 8 columns per
# file row in memory, which the storage test does not use.
stack_fetched_slice <- function(fetched) {
  list(
    manifest = dplyr::bind_rows(lapply(fetched, `[[`, "manifest")),
    cadences = dplyr::bind_rows(lapply(fetched, `[[`, "cadences")),
    quality_bits = dplyr::bind_rows(lapply(fetched, `[[`, "quality_bits"))
  )
}

# Of the slice's stars with a camera and ccd from the file header, the share on
# the chosen detector (purity), and counts per detector. `manifest` rows with an
# unknown camera (download or parse failed) are counted apart.
slice_purity <- function(manifest, camera, ccd) {
  known <- !is.na(manifest$camera) & !is.na(manifest$ccd)
  on <- known & manifest$camera == camera & manifest$ccd == ccd
  by <- as.data.frame(table(label = ccd_label(manifest$camera[known], manifest$ccd[known])),
                      responseName = "n_stars", stringsAsFactors = FALSE)
  list(n = nrow(manifest), n_known = sum(known), n_on_ccd = sum(on),
       purity = if (any(known)) sum(on) / sum(known) else NA_real_, by_ccd = by)
}

# Folder of the slice inside the Hugging Face repo: ccd/s<sector>-cam<c>-ccd<d>-<n>k.
# A new subfolder, so an upload cannot touch a file of the prototype at the root.
ccd_hf_prefix <- function(sector, camera, ccd, n_stars) {
  if (n_stars %% 1000 != 0) {
    cli::cli_abort("{.arg n_stars} must be a multiple of 1,000 for the folder name; got {n_stars}.")
  }
  sprintf("ccd/s%04d-cam%d-ccd%d-%dk", as.integer(sector), as.integer(camera),
          as.integer(ccd), as.integer(n_stars / 1000))
}

# One sentence for the dataset card of a slice, from the staged stars table: the
# detector most of its stars are on (header values) and the number of stars.
slice_note <- function(stars, sector) {
  lab <- ccd_label(stars$camera, stars$ccd)
  lab <- lab[!is.na(lab)]
  if (length(lab) == 0L) {
    cli::cli_abort("No star of the slice has a camera and ccd; cannot describe the slice.")
  }
  top <- names(sort(table(lab), decreasing = TRUE))[1L]
  on <- sum(lab == top)
  sprintf(paste0("**This is a one-detector slice.** Its %s stars were drawn at random from the stars ",
                 "that fall on one detector of Sector %s (camera %s, CCD %s, per the file headers: %s ",
                 "of the %s stars with a header value are on it). No transit search was run on it: it ",
                 "tests how much a detector's light curves cost to host and read, so `stars` has no ",
                 "search result (`search_status` is `not_searched` or `no_good_rows`) and the tables ",
                 "of search results are absent."),
          format(nrow(stars), big.mark = ",", trim = TRUE), sector,
          substr(top, 1L, 1L), substr(top, 3L, 3L),
          format(on, big.mark = ",", trim = TRUE), format(length(lab), big.mark = ",", trim = TRUE))
}
