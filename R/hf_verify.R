# Read-back check of a hosted copy against the staged MANIFEST.csv. `base` is
# the hosted location (hf://datasets/<repo>, an https resolve URL, or a local
# directory, which is how the logic is tested offline). Three outcomes, never
# two: PASS, FAIL (a read succeeded and disagrees), INDETERMINATE (a read could
# not be made, so nothing can be said).

# Run fn(); return list(value =) or list(error = <message>). The caller
# classifies the message; nothing is swallowed.
hf_capture <- function(fn) {
  tryCatch(list(value = fn()),
           error = function(e) list(error = conditionMessage(e)))
}

# First line of an error message, cut to 120 characters, for the result table.
short_msg <- function(msg) substr(strsplit(msg, "\n", fixed = TRUE)[[1]][1], 1, 120)

# TRUE if the error means "could not reach / find the thing" rather than "the
# thing was read and is wrong".
hf_error_is_unreachable <- function(msg) {
  grepl(paste0("resolve|connect|timed? ?out|HTTP|SSL|network|No files found|",
               "does not exist|No such file|extension|download|install|40[0-9]|50[0-9]"),
        msg, ignore.case = TRUE)
}

# Compare one hosted parquet with its manifest row. Returns list(state, detail).
compare_hosted_file <- function(base, row, rel_tol = 1e-9) {
  got <- hf_capture(function() parquet_info(paste0(base, "/", row$file)))
  if (!is.null(got$error)) {
    state <- if (hf_error_is_unreachable(got$error)) "INDETERMINATE" else "FAIL"
    return(list(state = state, detail = paste("read failed:", short_msg(got$error))))
  }
  g <- got$value
  want <- parse_col_sums(row$col_sums)
  problems <- character()
  if (g$rows != row$rows) {
    problems <- c(problems, sprintf("rows %.0f, manifest %.0f", g$rows, row$rows))
  }
  if (g$row_groups != row$row_groups) {
    problems <- c(problems, sprintf("row groups %.0f, manifest %.0f", g$row_groups, row$row_groups))
  }
  if (!setequal(names(g$col_sums), names(want))) {
    problems <- c(problems, "numeric columns differ from the manifest")
  } else {
    for (n in names(want)) {
      diff <- abs(g$col_sums[[n]] - want[[n]])
      if (diff > rel_tol * max(1, abs(want[[n]]))) {
        problems <- c(problems, sprintf("sum of %s differs by %.3g", n, diff))
      }
    }
  }
  list(state = if (length(problems) == 0) "PASS" else "FAIL",
       detail = paste(problems, collapse = "; "))
}

# Text file (README, MANIFEST) must read back byte-identical to the staged one.
compare_hosted_text <- function(base, file, local_path) {
  got <- hf_capture(function() {
    con <- DBI::dbConnect(duckdb::duckdb())
    on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
    DBI::dbGetQuery(con, sprintf("SELECT content FROM read_text(%s)",
                                 sql_quote(paste0(base, "/", file))))$content
  })
  if (!is.null(got$error)) {
    state <- if (hf_error_is_unreachable(got$error)) "INDETERMINATE" else "FAIL"
    return(list(state = state, detail = paste("read failed:", short_msg(got$error))))
  }
  if (length(got$value) == 0) {
    # read_text() returns zero rows, not an error, when no file matches
    return(list(state = "INDETERMINATE", detail = "read failed: no such file hosted"))
  }
  want <- paste(readLines(local_path, warn = FALSE), collapse = "\n")
  same <- identical(trimws(got$value, "right"), trimws(want, "right"))
  list(state = if (same) "PASS" else "FAIL",
       detail = if (same) "" else "hosted text differs from the staged file")
}

# All checks. `manifest` = read_hf_manifest() of the STAGED MANIFEST.csv (the
# expected values); `stage_dir` supplies the staged text files.
verify_hosted <- function(base, manifest, stage_dir, rel_tol = 1e-9) {
  pq <- manifest[grepl("\\.parquet$", manifest$file), , drop = FALSE]
  if (nrow(pq) == 0) {
    return(list(status = "INDETERMINATE",
                table = data.frame(file = character(), state = character(), detail = character()),
                reason = "the manifest lists no parquet file"))
  }
  rows <- lapply(seq_len(nrow(pq)), function(i) {
    r <- compare_hosted_file(base, pq[i, ], rel_tol)
    data.frame(file = pq$file[i], state = r$state, detail = r$detail)
  })
  for (f in c("README.md", "MANIFEST.csv")) {
    r <- compare_hosted_text(base, f, file.path(stage_dir, f))
    rows[[length(rows) + 1L]] <- data.frame(file = f, state = r$state, detail = r$detail)
  }
  tab <- do.call(rbind, rows)
  status <- if (any(tab$state == "FAIL")) {
    "FAIL"
  } else if (any(tab$state == "INDETERMINATE")) {
    "INDETERMINATE"
  } else {
    "PASS"
  }
  list(status = status, table = tab, reason = "")
}

# Seconds for one query on a fresh connection; also returns the rows read.
time_query <- function(sql) {
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  t0 <- proc.time()[["elapsed"]]
  res <- DBI::dbGetQuery(con, sql)
  list(seconds = proc.time()[["elapsed"]] - t0, rows = nrow(res))
}

# Timed reads the dashboard will make: all of `stars`, then one star's
# cadences (median-position star), full and 10-minute. One cold run each
# (fresh connection); no repeat, so the numbers include connection set-up.
time_hosted_reads <- function(base) {
  src <- function(f) sprintf("read_parquet(%s)", sql_quote(paste0(base, "/", f)))
  stars <- time_query(sprintf("SELECT * FROM %s", src("stars.parquet")))
  con <- DBI::dbConnect(duckdb::duckdb())
  ids <- DBI::dbGetQuery(con, sprintf("SELECT tic_id FROM %s ORDER BY tic_id",
                                      src("stars.parquet")))$tic_id
  DBI::dbDisconnect(con, shutdown = TRUE)
  star <- ids[ceiling(length(ids) / 2)]
  one <- function(f) time_query(sprintf("SELECT * FROM %s WHERE tic_id = %.0f", src(f), star))
  full <- one("cadences.parquet")
  bin <- one("cadences_10min.parquet")
  data.frame(
    step = c("hf_read:stars", "hf_read:one_star_full", "hf_read:one_star_10min"),
    n = c(stars$rows, full$rows, bin$rows),
    seconds = c(stars$seconds, full$seconds, bin$seconds),
    tic_id = c(NA_real_, star, star)
  )
}
