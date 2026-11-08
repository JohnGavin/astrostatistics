# Prove that storing whole-number columns as integers changed types only
# (plans/0012-integer-ids.md). Compares two project data directories, the OLD one
# (columns stored as DOUBLE) and the NEW one, for every parquet table, column by
# column, with DuckDB:
#   * same number of rows;
#   * every value equal after the integer is read as a number (IS DISTINCT FROM,
#     so NULL equals NULL and a NULL against a value counts as different);
#   * the largest absolute difference of any numeric column;
#   * the join row counts stars-signals, stars-events, stars-cadences,
#     stars-manifest (the join key is tic_id, whose type changed).
# Rows are paired by position (file_row_number): both runs keep the order.
#
# Usage (any working directory):
#   Rscript --vanilla scripts/archive/compare_int_ids.R <old data dir> <new data dir> [out csv]
# The data dirs are the pipeline's `data/` directories; <dir>/hf_stage is compared
# too when both have one. Output default: plans/int_ids_compare.csv (column
# comparison) and plans/int_ids_bytes.csv (bytes per file, old and new).
# Exit codes: 0 every value equal and every row count equal; 1 a difference;
# 2 usage; 3 INDETERMINATE (a table is missing from one side, or none was
# compared: nothing can be said).
args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 2 || length(args) > 3) {
  message("usage: compare_int_ids.R <old data dir> <new data dir> [out csv]")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
old_dir <- normalizePath(args[1], mustWork = TRUE)
new_dir <- normalizePath(args[2], mustWork = TRUE)
out_csv <- if (length(args) == 3) args[3] else file.path(root, "plans", "int_ids_compare.csv")
bytes_csv <- file.path(dirname(out_csv), "int_ids_bytes.csv")

q_str <- function(x) paste0("'", gsub("'", "''", x, fixed = TRUE), "'")
q_id <- function(x) paste0('"', gsub('"', '""', x, fixed = TRUE), '"')
NUMERIC_TYPE <- "^(U?(TINY|SMALL|BIG|HUGE)?INT(EGER)?|DOUBLE|FLOAT|REAL)$"

con <- DBI::dbConnect(duckdb::duckdb())
on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
src <- function(path) sprintf("read_parquet(%s, file_row_number = true)", q_str(path))
one <- function(sql) DBI::dbGetQuery(con, sql)

rows <- list()
bytes <- list()
missing_files <- character()

compare_table <- function(scope, a_dir, b_dir, tbl) {
  pa <- file.path(a_dir, paste0(tbl, ".parquet"))
  pb <- file.path(b_dir, paste0(tbl, ".parquet"))
  if (!file.exists(pa) || !file.exists(pb)) {
    missing_files <<- c(missing_files, paste(scope, tbl))
    return(invisible())
  }
  bytes[[length(bytes) + 1L]] <<- data.frame(
    scope = scope, file = paste0(tbl, ".parquet"),
    bytes_old = as.numeric(file.size(pa)), bytes_new = as.numeric(file.size(pb)))
  da <- one(sprintf("DESCRIBE SELECT * FROM %s", src(pa)))
  db <- one(sprintf("DESCRIBE SELECT * FROM %s", src(pb)))
  da <- da[da$column_name != "file_row_number", ]
  db <- db[db$column_name != "file_row_number", ]
  na <- one(sprintf("SELECT count(*) AS n FROM %s", src(pa)))$n
  nb <- one(sprintf("SELECT count(*) AS n FROM %s", src(pb)))$n
  cols <- union(da$column_name, db$column_name)
  for (cn in cols) {
    ta <- da$column_type[match(cn, da$column_name)]
    tb <- db$column_type[match(cn, db$column_name)]
    if (is.na(ta) || is.na(tb)) {
      rows[[length(rows) + 1L]] <<- data.frame(
        scope = scope, table = tbl, column = cn, type_old = ta, type_new = tb,
        rows_old = na, rows_new = nb, n_unequal = NA_real_, max_abs_diff = NA_real_,
        verdict = "DIFF: column on one side only")
      next
    }
    both_num <- grepl(NUMERIC_TYPE, ta) && grepl(NUMERIC_TYPE, tb)
    mx <- if (both_num) {
      sprintf("max(abs(CAST(a.%s AS DOUBLE) - CAST(b.%s AS DOUBLE)))", q_id(cn), q_id(cn))
    } else {
      "NULL"
    }
    r <- one(sprintf(
      "SELECT count(*) AS n, sum(CASE WHEN a.%s IS DISTINCT FROM b.%s THEN 1 ELSE 0 END) AS ne, %s AS mx
       FROM %s a FULL OUTER JOIN %s b ON a.file_row_number = b.file_row_number",
      q_id(cn), q_id(cn), mx, src(pa), src(pb)))
    ne <- as.numeric(r$ne)
    mxv <- if (is.na(r$mx)) NA_real_ else as.numeric(r$mx)
    ok <- na == nb && !is.na(ne) && ne == 0 && (is.na(mxv) || mxv == 0)
    rows[[length(rows) + 1L]] <<- data.frame(
      scope = scope, table = tbl, column = cn, type_old = ta, type_new = tb,
      rows_old = na, rows_new = nb, n_unequal = ne, max_abs_diff = mxv,
      verdict = if (ok) "OK" else "DIFF")
  }
}

join_count <- function(scope, dir, left, right) {
  pl <- file.path(dir, paste0(left, ".parquet"))
  pr <- file.path(dir, paste0(right, ".parquet"))
  one(sprintf("SELECT count(*) AS n FROM read_parquet(%s) l JOIN read_parquet(%s) r ON l.tic_id = r.tic_id",
              q_str(pl), q_str(pr)))$n
}

compare_joins <- function(scope, a_dir, b_dir, others) {
  for (o in others) {
    need <- c(file.path(a_dir, c("stars.parquet", paste0(o, ".parquet"))),
              file.path(b_dir, c("stars.parquet", paste0(o, ".parquet"))))
    if (!all(file.exists(need))) {
      missing_files <<- c(missing_files, paste(scope, "join stars-", o))
      next
    }
    ja <- join_count(scope, a_dir, "stars", o)
    jb <- join_count(scope, b_dir, "stars", o)
    rows[[length(rows) + 1L]] <<- data.frame(
      scope = scope, table = paste0("join stars-", o), column = "tic_id (row count)",
      type_old = NA_character_, type_new = NA_character_,
      rows_old = ja, rows_new = jb, n_unequal = abs(ja - jb), max_abs_diff = NA_real_,
      verdict = if (ja == jb && ja > 0) "OK" else "DIFF")
  }
}

tables <- c("stars", "signals", "events", "manifest", "calibration", "threshold",
            "quality_bits", "quality_cadences", "cadences", "controls",
            "control_signals", "control_events", "control_cadences")
compare_tables_in <- function(scope, a_dir, b_dir, tbls) {
  for (t in tbls) compare_table(scope, a_dir, b_dir, t)
}
compare_tables_in("data", old_dir, new_dir, tables)
compare_joins("data", old_dir, new_dir, c("signals", "events", "cadences", "manifest"))

old_stage <- file.path(old_dir, "hf_stage")
new_stage <- file.path(new_dir, "hf_stage")
if (dir.exists(old_stage) && dir.exists(new_stage)) {
  compare_tables_in("hf_stage", old_stage, new_stage,
                    c(setdiff(tables, "quality_cadences"), "cadences_10min"))
  compare_joins("hf_stage", old_stage, new_stage, c("signals", "events", "cadences", "manifest"))
  for (f in c("cadences_by_star.bin", "MANIFEST.csv", "README.md")) {
    pa <- file.path(old_stage, f)
    pb <- file.path(new_stage, f)
    if (file.exists(pa) && file.exists(pb)) {
      bytes[[length(bytes) + 1L]] <- data.frame(
        scope = "hf_stage", file = f, bytes_old = as.numeric(file.size(pa)),
        bytes_new = as.numeric(file.size(pb)))
    }
  }
  # the per-star file must be byte for byte the same (its inner files hold time, flux, flux_err)
  ba <- file.path(old_stage, "cadences_by_star.bin")
  bb <- file.path(new_stage, "cadences_by_star.bin")
  if (file.exists(ba) && file.exists(bb)) {
    same <- identical(unname(tools::md5sum(ba)), unname(tools::md5sum(bb)))
    rows[[length(rows) + 1L]] <- data.frame(
      scope = "hf_stage", table = "cadences_by_star.bin", column = "(md5 of the file)",
      type_old = NA_character_, type_new = NA_character_,
      rows_old = as.numeric(file.size(ba)), rows_new = as.numeric(file.size(bb)),
      n_unequal = if (same) 0 else 1, max_abs_diff = NA_real_,
      verdict = if (same) "OK" else "DIFF")
  }
}

if (length(rows) == 0 || length(missing_files) > 0) {
  message("INDETERMINATE: nothing compared, or a table is missing from one side: ",
          paste(missing_files, collapse = "; "))
  quit(status = 3)
}
res <- do.call(rbind, rows)
# Only the columns of WHOLE_NUMBER_TYPES may change type, and to the chosen type.
source(file.path(root, "R", "schema_types.R"))
typed <- !is.na(res$type_old) & !is.na(res$type_new)
expected <- unname(WHOLE_NUMBER_TYPES[res$column])
moved <- typed & res$type_old != res$type_new
res$verdict[moved & is.na(expected)] <- "DIFF: unexpected type change"
res$verdict[!is.na(res$type_new) & !is.na(expected) & res$type_new != expected] <-
  "DIFF: not the chosen type"
by <- do.call(rbind, bytes)
by$delta <- by$bytes_new - by$bytes_old
by$percent <- round(100 * by$delta / by$bytes_old, 3)
utils::write.csv(res, out_csv, row.names = FALSE, na = "")
utils::write.csv(by, bytes_csv, row.names = FALSE, na = "")

changed <- res$type_old != res$type_new & !is.na(res$type_old) & !is.na(res$type_new)
cat(sprintf("%d column comparisons, %d changed type, %d OK, %d DIFF\n",
            sum(!is.na(res$type_old) | !is.na(res$type_new)), sum(changed),
            sum(res$verdict == "OK"), sum(res$verdict != "OK")))
print(res[changed, c("scope", "table", "column", "type_old", "type_new", "n_unequal", "max_abs_diff", "verdict")],
      row.names = FALSE)
print(res[grepl("^join|md5", res$column) | grepl("^join", res$table), c("scope", "table", "rows_old", "rows_new", "verdict")],
      row.names = FALSE)
cat("bytes written to", bytes_csv, "\n")
quit(status = if (all(res$verdict == "OK")) 0 else 1)
