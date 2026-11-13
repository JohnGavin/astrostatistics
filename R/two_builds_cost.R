# The cost of keeping two dashboard builds in step (the Quarto site and the single-file artifact), as numbers from
# sources that already exist: git history (lines changed per commit, by file set) and plans/run_log.csv (seconds per
# build stage). The file sets and stages are defined once, in config.R (DASHBOARD_COST); scripts/two_builds_cost.R
# writes plans/two_builds_cost.csv and plans/two_builds_cost_summary.csv.

# `git log --no-ext-diff --numstat --format=@@%H%x09%cI` output as data.frame(sha, date, path, added, deleted).
# A binary file (numstat "-") counts as no lines; a rename is counted under its new path.
parse_numstat_log <- function(lines) {
  empty <- data.frame(sha = character(), date = character(), path = character(), added = numeric(), deleted = numeric(),
                      stringsAsFactors = FALSE)
  head_at <- grep("^@@[0-9a-f]{7,40}\t", lines)
  if (length(head_at) == 0L) {
    return(empty)
  }
  commit <- cumsum(seq_along(lines) %in% head_at)
  stat <- grepl("^(-|[0-9]+)\t(-|[0-9]+)\t", lines) & commit > 0L
  if (!any(stat)) {
    return(empty)
  }
  heads <- strsplit(sub("^@@", "", lines[head_at]), "\t", fixed = TRUE)
  parts <- strsplit(lines[stat], "\t", fixed = TRUE)
  num <- function(x) {
    x[x == "-"] <- "0"   # the line pattern above admits only digits or "-"
    as.numeric(x)
  }
  path <- vapply(parts, function(p) paste(p[-(1:2)], collapse = "\t"), character(1))
  # renames: "a => b" or "dir/{a => b}/rest"
  path <- sub("^(.*)\\{[^{}]* => ([^{}]*)\\}(.*)$", "\\1\\2\\3", path)
  path <- sub("^.* => ", "", path)
  path <- gsub("//", "/", path, fixed = TRUE)
  data.frame(sha = vapply(heads[commit[stat]], `[`, character(1), 1L),
             date = substr(vapply(heads[commit[stat]], `[`, character(1), 2L), 1L, 10L),
             path = path, added = num(vapply(parts, `[`, character(1), 1L)), deleted = num(vapply(parts, `[`, character(1), 2L)),
             stringsAsFactors = FALSE)
}

# The set each path belongs to: the first of names(sets) (in order) with a pattern that matches, else NA (not a
# dashboard file). `sets`: named list of regex vectors, as DASHBOARD_COST$file_sets.
classify_dashboard_path <- function(paths, sets) {
  out <- rep(NA_character_, length(paths))
  for (nm in names(sets)) {
    hit <- is.na(out) & Reduce(`|`, lapply(sets[[nm]], grepl, x = paths, perl = TRUE), rep(FALSE, length(paths)))
    out[hit] <- nm
  }
  out
}

# One row per commit that touches a dashboard file: sha, date, lines (added + deleted) in each set, and the
# artifact-only share of those lines. Commits in `numstat` order (git log: newest first).
two_builds_cost_by_commit <- function(numstat, sets) {
  numstat$set <- classify_dashboard_path(numstat$path, sets)
  d <- numstat[!is.na(numstat$set), , drop = FALSE]
  shas <- unique(d$sha)
  rows <- lapply(shas, function(s) {
    x <- d[d$sha == s, , drop = FALSE]
    lines <- vapply(names(sets), function(nm) sum(x$added[x$set == nm] + x$deleted[x$set == nm]), numeric(1))
    total <- sum(lines)
    data.frame(sha = s, date = x$date[1], t(lines), total = total,
               artifact_share = if (total > 0 && "artifact" %in% names(sets)) lines[["artifact"]] / total else NA_real_,
               stringsAsFactors = FALSE, check.names = FALSE)
  })
  if (length(rows) == 0L) {
    z <- data.frame(sha = character(), date = character(), stringsAsFactors = FALSE)
    for (nm in names(sets)) z[[nm]] <- numeric()
    z$total <- numeric()
    z$artifact_share <- numeric()
    return(z)
  }
  out <- do.call(rbind, rows)
  names(out)[match(names(sets), names(out))] <- paste0(names(sets), "_lines")
  rownames(out) <- NULL
  out
}

# Seconds recorded in the run log per build: `stages` is a named list, build -> list(stage, steps) where `steps`
# NULL means every step of the stage. Returns data.frame(build, runs, seconds).
two_builds_seconds <- function(run_log, stages) {
  do.call(rbind, lapply(names(stages), function(b) {
    st <- stages[[b]]
    keep <- run_log$stage %in% st$stage & (if (is.null(st$steps)) TRUE else run_log$step %in% st$steps) & !is.na(run_log$seconds_sum)
    data.frame(build = b, runs = length(unique(run_log$run[keep])), seconds = sum(run_log$seconds_sum[keep]),
               stringsAsFactors = FALSE)
  }))
}

# The summary: lines by set over all commits (and over `since_sha`'s descendants when given: the commits listed
# before it in `by_commit`, git log being newest first), and seconds by build. Returns data.frame(measure, scope,
# artifact, shared, site, artifact_share).
two_builds_summary <- function(by_commit, seconds, scopes = list(all = by_commit$sha)) {
  line_rows <- lapply(names(scopes), function(sc) {
    x <- by_commit[by_commit$sha %in% scopes[[sc]], , drop = FALSE]
    a <- sum(x$artifact_lines); s <- sum(x$shared_lines); w <- sum(x$site_lines)
    data.frame(measure = "lines changed", scope = sc, commits = nrow(x), artifact = a, shared = s, site = w,
               artifact_share = if (a + s + w > 0) a / (a + s + w) else NA_real_, stringsAsFactors = FALSE)
  })
  sec <- stats::setNames(seconds$seconds, seconds$build)
  runs <- stats::setNames(seconds$runs, seconds$build)
  get <- function(v, k) if (k %in% names(v)) unname(v[[k]]) else NA_real_
  a <- get(sec, "artifact"); w <- get(sec, "site")
  sec_row <- data.frame(measure = "build and check seconds", scope = sprintf("run log (%s artifact runs, %s site runs)", get(runs, "artifact"), get(runs, "site")),
                        commits = NA_real_, artifact = a, shared = NA_real_, site = w,
                        artifact_share = if (is.finite(a) && is.finite(w) && a + w > 0) a / (a + w) else NA_real_,
                        stringsAsFactors = FALSE)
  rbind(do.call(rbind, line_rows), sec_row)
}
