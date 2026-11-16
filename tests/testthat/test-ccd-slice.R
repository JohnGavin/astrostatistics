testthat::local_edition(3)

# Four clusters of labelled stars on the sky, one per detector label; each
# cluster is tight (0.5 degree) and well apart from the others.
synthetic_train <- function(n_each = 12L, seed = 1L) {
  centres <- data.frame(camera = c(1L, 1L, 2L, 2L), ccd = c(1L, 2L, 1L, 2L),
                        ra = c(10, 40, 70, 100), dec = c(-20, 0, 20, 40))
  withr::with_seed(seed, {
    do.call(rbind, lapply(seq_len(nrow(centres)), function(i) {
      data.frame(tic_id = i * 1000 + seq_len(n_each),
                 ra = centres$ra[i] + stats::rnorm(n_each, 0, 0.5),
                 dec = centres$dec[i] + stats::rnorm(n_each, 0, 0.5),
                 camera = centres$camera[i], ccd = centres$ccd[i])
    }))
  })
}

test_that("a position is labelled by its nearest labelled stars, with the agreement share", {
  train <- synthetic_train()
  got <- ccd_classify(train, c(10, 70, 100), c(-20, 20, 40), k = 5L)
  expect_identical(got$label, c("1-1", "2-1", "2-2"))
  expect_identical(got$agree, c(1, 1, 1))
})

test_that("the labelling can fail: a position between two clusters is split, not unanimous", {
  train <- synthetic_train(n_each = 4L)
  # k = 6 over clusters of 4: the 6 nearest of a point halfway between cluster 1 and 2
  # include stars of both, so agreement is below 1
  mid <- ccd_classify(train, 25, -10, k = 6L)
  expect_lt(mid$agree, 1)
  # and a wrong guess is a wrong label: the cluster-3 centre is not "1-1"
  expect_false(ccd_classify(train, 70, 20, k = 3L)$label == "1-1")
})

test_that("leave-one-out excludes the star itself", {
  train <- synthetic_train()
  loo <- ccd_loo_accuracy(train, k = 5L)
  expect_identical(loo$n, nrow(train))
  expect_gte(loo$accuracy, 0.99)
  # with k = n - 1 and skip_self the label is the majority of everyone else: not perfect
  hard <- ccd_loo_accuracy(synthetic_train(n_each = 3L), k = 11L)
  expect_lt(hard$accuracy, 1)
})

test_that("ccd_classify refuses bad input", {
  train <- synthetic_train()
  expect_error(ccd_classify(train, 1, 1, k = 0L), "whole number")
  expect_error(ccd_classify(train, 1, 1, k = nrow(train)), "whole number")
  expect_error(ccd_classify(train[, c("tic_id", "ra")], 1, 1), "camera")
  bad <- train
  bad$camera[1] <- 7L
  expect_error(ccd_classify(bad, 1, 1), "camera and ccd")
  dup <- rbind(train, train[1, ])
  expect_error(ccd_classify(dup, 1, 1), "duplicated")
  expect_error(ccd_classify(train[1:5, ], 1, 1, k = 2L), "too few")
})

test_that("the detector with most stars is chosen; ties go to the lowest camera, then ccd", {
  cls <- data.frame(label = c(rep("2-1", 3), rep("1-4", 3), rep("1-2", 3), "4-4"),
                    agree = 1)
  ch <- ccd_choose(cls)
  expect_identical(c(ch$camera, ch$ccd, ch$label), c(1L, 2L, "1-2"))
  expect_identical(ch$counts$label, c("1-2", "1-4", "2-1", "4-4"))
  expect_identical(ch$counts$n_stars, c(3L, 3L, 3L, 1L))
  # a clear winner wins whatever its number
  cls2 <- data.frame(label = c(rep("4-4", 5), "1-1"), agree = 1)
  expect_identical(ccd_choose(cls2)$label, "4-4")
  expect_error(ccd_choose(data.frame(label = character(), agree = numeric())), "No star")
})

test_that("the pool keeps only the chosen label with every neighbour agreeing", {
  tl <- tibble::tibble(tic_id = 1:5, ra = 0, dec = 0)
  cls <- data.frame(label = c("1-1", "1-1", "2-2", "1-1", "1-1"),
                    agree = c(1, 5 / 7, 1, 1, 1))
  expect_identical(ccd_pool(tl, cls, "1-1")$tic_id, c(1L, 4L, 5L))
  expect_error(ccd_pool(tl, cls[1:2, ], "1-1"), "labels")
})

test_that("the committed labels load and reproduce the committed selection", {
  if (!expect_tracked(file.path(project_root, CONFIG_CCD$ccd_training_file))) return(invisible())
  train <- read_ccd_training(file.path(project_root, CONFIG_CCD$ccd_training_file))
  expect_identical(nrow(train), 1000L)
  expect_true(all(train$camera %in% 1:4 & train$ccd %in% 1:4))
  # a 10-digit TIC id keeps every digit through the text round trip
  expect_true(all(train$tic_id == round(train$tic_id)))
  sel <- utils::read.csv(file.path(project_root, "plans", "ccd_slice_selection.csv"))
  expect_identical(sum(sel$chosen), 1L)
  expect_identical(sel$label[sel$chosen], sel$label[1])
  # the chosen row is the one with the most stars
  expect_identical(sel$n_stars[sel$chosen], max(sel$n_stars))
  # and the recorded leave-one-out accuracy reproduces from the committed labels
  loo <- utils::read.csv(file.path(project_root, "plans", "ccd_slice_loo.csv"))
  expect_equal(ccd_loo_accuracy(train, CONFIG_CCD$ccd_k)$accuracy, loo$accuracy)
})

test_that("the slice's stars table: positions from the target list, search_status says why no search", {
  man <- tibble::tibble(tic_id = c(30, 10, 20), status = "ok", tessmag = 1, radius = NA_real_,
                        teff = NA_real_, camera = c(1, 1, 2), ccd = c(3, 3, 1),
                        rows_kept = c(100L, 0L, 50L))
  tl <- tibble::tibble(tic_id = c(10, 20, 30, 40), ra = 1:4, dec = 5:8)
  st <- build_slice_stars(man, tl)
  expect_identical(st$tic_id, c(10, 20, 30))
  expect_identical(st$search_status, c("no_good_rows", "not_searched", "not_searched"))
  expect_identical(st$ra, c(1L, 2L, 3L))
  expect_false("rows_kept" %in% names(st))
})

test_that("stack_fetched_slice stacks three tables and leaves the per-row quality table out", {
  one <- function(id) list(manifest = tibble::tibble(tic_id = id), cadences = tibble::tibble(tic_id = id, time = 1),
                           quality_bits = tibble::tibble(tic_id = id, kind = "rows_total"),
                           quality_cadences = tibble::tibble(tic_id = id, time = 1))
  s <- stack_fetched_slice(list(one(1), one(2)))
  expect_named(s, c("manifest", "cadences", "quality_bits"))
  expect_identical(s$manifest$tic_id, c(1, 2))
  # a failed star has NULL tables; bind_rows drops them
  s2 <- stack_fetched_slice(list(one(1), list(manifest = tibble::tibble(tic_id = 2), cadences = NULL,
                                              quality_bits = NULL, quality_cadences = NULL)))
  expect_identical(nrow(s2$cadences), 1L)
  expect_identical(nrow(s2$manifest), 2L)
})

test_that("purity counts header detectors; an unknown camera is counted apart", {
  man <- tibble::tibble(tic_id = 1:5, camera = c(1, 1, 1, 2, NA), ccd = c(3, 3, 2, 3, NA))
  p <- slice_purity(man, 1, 3)
  expect_identical(c(p$n, p$n_known, p$n_on_ccd), c(5L, 4L, 2L))
  expect_equal(p$purity, 0.5)
  expect_identical(p$by_ccd$label[order(p$by_ccd$label)], c("1-2", "1-3", "2-3"))
  expect_true(is.na(slice_purity(tibble::tibble(tic_id = 1, camera = NA_real_, ccd = NA_real_), 1, 3)$purity))
})

test_that("the integrity check stops on a missing or duplicated star", {
  man <- tibble::tibble(tic_id = c(1, 2, 3))
  st <- tibble::tibble(tic_id = c(1, 2, 3))
  expect_true(check_slice_integrity(c(3, 2, 1), man, st))
  expect_error(check_slice_integrity(c(1, 2, 3, 4), man, st), "manifest")
  expect_error(check_slice_integrity(c(1, 2, 3), man, st[1:2, ]), "stars table")
  expect_error(check_slice_integrity(c(1, 2, 3), tibble::tibble(tic_id = c(1, 2, 2, 3)), st), "manifest")
})

test_that("the Hugging Face folder name has sector, camera, ccd and thousands of stars", {
  expect_identical(ccd_hf_prefix(98L, 1L, 3L, 5000L), "ccd/s0098-cam1-ccd3-5k")
  expect_identical(ccd_hf_prefix(5, 4, 4, 39000), "ccd/s0005-cam4-ccd4-39k")
  expect_error(ccd_hf_prefix(98L, 1L, 3L, 5500L), "multiple of 1,000")
})

test_that("the card sentence names the detector most stars are on and the header count", {
  st <- data.frame(camera = c(1, 1, 1, 2, NA), ccd = c(3, 3, 3, 1, NA))
  note <- slice_note(st, 98L)
  expect_match(note, "camera 1, CCD 3", fixed = TRUE)
  expect_match(note, "3 of the 4 stars with a header value", fixed = TRUE)
  expect_error(slice_note(data.frame(camera = NA_real_, ccd = NA_real_), 98L), "No star")
})

# ---- the slice's settings and its targets project -------------------------------

test_that("CONFIG_CCD changes only what it declares; every key is in a stage or declared unused", {
  changed <- names(CONFIG)[!vapply(names(CONFIG), function(k) identical(CONFIG[[k]], CONFIG_CCD[[k]]), logical(1))]
  expect_setequal(changed, c("stage", "n_stars", "seed", "prev_stage_n", "data_dir", "hf_stage_dir",
                             "disk_per_star_parents"))
  new <- setdiff(names(CONFIG_CCD), names(CONFIG))
  expect_setequal(new, c("ccd_training_file", "ccd_k", "hf_small_tables", "hf_extra_bin_minutes"))
  # used by the slice's targets; declared unused by targets; or a main-pipeline
  # setting the slice does not use (it has no search)
  covered <- c(unlist(CONFIG_STAGES_CCD, use.names = FALSE), CONFIG_NOT_IN_TARGETS,
               unlist(CONFIG_STAGES, use.names = FALSE), "hf_small_tables", "hf_extra_bin_minutes")
  expect_identical(setdiff(names(CONFIG_CCD), covered), character(0))
  expect_identical(setdiff(unlist(CONFIG_STAGES_CCD, use.names = FALSE), names(CONFIG_CCD)), character(0))
  # the slice reads its own output directory: it cannot overwrite the main pipeline's parquet
  expect_false(identical(CONFIG_CCD$data_dir, CONFIG$data_dir))
  expect_false(identical(PIPELINE_PROJECTS$ccd$store, PIPELINE_PROJECTS$main$store))
  expect_false(identical(PIPELINE_PROJECTS$ccd$script, PIPELINE_PROJECTS$main$script))
  # the stores are gitignored
  ign <- readLines(file.path(project_root, ".gitignore"))
  expect_true(all(paste0(c(PIPELINE_PROJECTS$main$store, PIPELINE_PROJECTS$ccd$store), "/") %in% ign))
})

test_that("the slice has no search table among the tables it hosts, and keeps the prototype's row group", {
  expect_false(any(c("signals", "events", "calibration") %in% CONFIG_CCD$hf_small_tables))
  expect_true("stars" %in% CONFIG_CCD$hf_small_tables)
  expect_identical(CONFIG_CCD$hf_row_group, CONFIG$hf_row_group)
  # the 5,000 stars are a multiple of 1,000 for the folder name
  expect_identical(CONFIG_CCD$n_stars %% 1000L, 0L)
})

test_that("_targets_ccd.R parses, builds a manifest with the slice's targets and no search target", {
  expect_no_error(parse(file.path(project_root, "_targets_ccd.R")))
  # (a separate R process: the script assigns globals such as CONFIG)
  m <- withr::with_dir(project_root, targets::tar_manifest(script = "_targets_ccd.R"))
  expect_true(all(c("fetched", "stacked", "cadences_file", "stars_file", "ccd_choice", "sampled") %in% m$name))
  expect_false(any(grepl("search|bls|signals|calibration|injection", m$name)))
  # one branch per star, mapped over the sample
  expect_match(m$pattern[m$name == "fetched"], "map(sampled_tic)", fixed = TRUE)
  # the fetch reads the flux with read_qlp_fits (through fetch_reduce_sector)
  expect_true("read_qlp_fits" %in% codetools::findGlobals(fetch_reduce_sector))
  # the main project's script is untouched by the slice: it has no ccd target
  mm <- withr::with_dir(project_root, targets::tar_manifest(script = "_targets.R"))
  expect_false(any(grepl("ccd", mm$name)))
})

test_that("the slice's sample is a seeded shuffle of the pool: same seed, same stars", {
  pool <- tibble::tibble(tic_id = as.numeric(1:200), ra = 0, dec = 0)
  a <- sample_ids(pool, 50L, CONFIG_CCD$seed)
  b <- sample_ids(pool, 50L, CONFIG_CCD$seed)
  c2 <- sample_ids(pool, 50L, CONFIG_CCD$seed + 1L)
  expect_identical(a$tic_id, b$tic_id)
  expect_false(identical(a$tic_id, c2$tic_id))
})

# ---- staging a slice ------------------------------------------------------------

test_that("a slice stages only the tables it has, one more bin width, and a card that says what it is", {
  root <- withr::local_tempdir()
  input <- file.path(root, "in")
  make_hf_input(input)
  # a slice has no search tables: remove them from the input to prove they are not read
  unlink(file.path(input, paste0(c("signals", "events", "calibration", "threshold", HF_CONTROL_TABLES), ".parquet")))
  out <- file.path(root, "stage")
  note <- "**This is a one-detector slice.** Test sentence."
  res <- stage_hf(input, out, repo = "owner/name", sector = 98L, bin_minutes = 10, row_group = 2048L,
                  small_tables = c("stars", "manifest", "quality_bits"), extra_bin_minutes = 30,
                  slice_note = note)
  files <- sort(list.files(out))
  expect_identical(files, sort(c("stars.parquet", "manifest.parquet", "quality_bits.parquet", "cadences.parquet",
                                 "cadences_10min.parquet", "cadences_30min.parquet", STAR_BLOB_NAME,
                                 "README.md", "MANIFEST.csv")))
  card <- paste(readLines(file.path(out, "README.md")), collapse = "\n")
  expect_match(card, note, fixed = TRUE)
  expect_match(card, "cadences_30min.parquet", fixed = TRUE)
  expect_false(grepl("positive control", card, fixed = TRUE))
  expect_false(grepl("run through a transit search", card, fixed = TRUE))
  # 30-minute bins are coarser than 10-minute bins of the same stars
  n10 <- res$manifest$rows[res$manifest$file == "cadences_10min.parquet"]
  n30 <- res$manifest$rows[res$manifest$file == "cadences_30min.parquet"]
  expect_lt(n30, n10)
  # every staged file is in the manifest, so the upload script would accept it
  expect_setequal(res$manifest$file, setdiff(files, "MANIFEST.csv"))
})

test_that("staging with the defaults is unchanged: the prototype's files, and no 30-minute file", {
  root <- withr::local_tempdir()
  st <- make_hf_stage(root)
  expect_false("cadences_30min.parquet" %in% list.files(st$out))
  expect_true(all(paste0(HF_SMALL_TABLES, ".parquet") %in% list.files(st$out)))
  card <- paste(readLines(file.path(st$out, "README.md")), collapse = "\n")
  expect_match(card, "This is a prototype", fixed = TRUE)
  expect_match(card, "positive control", fixed = TRUE)
})

test_that("a slice without the stars table is refused (it carries the per-star index)", {
  root <- withr::local_tempdir()
  make_hf_input(file.path(root, "in"))
  expect_error(stage_hf(file.path(root, "in"), file.path(root, "out"), "o/n", 98L,
                        small_tables = c("manifest")), "stars")
})
