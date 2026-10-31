# Whole-number columns are stored as integers, not DOUBLE (ISSUES.md #8,
# plans/0012-integer-ids.md). THE single home of those types.
#
# Why here and not at the source: the ids come from the target list as R numbers
# and are the input of the download branches; changing their type at the source
# would give every branch a new name and re-download all stars. So the type is
# set where every table is written (write_parquet_file() for the pipeline's
# parquet, write_parquet_ordered(types =) for the hosted files).
#
# INTEGER = 32-bit signed (up to 2,147,483,647). The largest tic_id of the
# Sector 98 target list is 806,269,899. An id past the limit stops the write;
# change tic_id to BIGINT here then (R carries it as a double, DuckDB casts it).
# cad_offset is a byte position in cadences_by_star.bin, which passes 2^31 bytes
# for a full sector, so it is BIGINT; it exists only in the hosted stars table.
WHOLE_NUMBER_TYPES <- c(
  tic_id = "INTEGER",
  camera = "INTEGER",
  ccd = "INTEGER",
  bytes = "INTEGER", # manifest: size of one downloaded light-curve file
  cad_rows = "INTEGER",
  cad_bytes = "INTEGER",
  cad_offset = "BIGINT"
)

R_INT_MAX <- .Machine$integer.max

# `x` (a number or integer vector) as an R integer. Stops, naming `name`, unless
# every non-missing value is a whole number inside the 32-bit range, so a lossy
# conversion can never pass silently. NA stays NA.
as_whole_integer <- function(x, name) {
  if (is.integer(x)) {
    return(x)
  }
  bad_value <- is.nan(x) | is.infinite(x) # NaN and Inf are not whole numbers (NaN is also is.na)
  if (any(bad_value)) {
    cli::cli_abort(c(
      "x" = "Column {.field {name}} holds {sum(bad_value)} non-finite value{?s}; it cannot be an integer."
    ))
  }
  frac <- !is.na(x) & x != trunc(x)
  if (any(frac)) {
    cli::cli_abort(c(
      "x" = "Column {.field {name}} holds {sum(frac)} value{?s} that {?is/are} not whole (first: {x[frac][1]}).",
      "i" = "It is listed as a whole-number column in WHOLE_NUMBER_TYPES (R/schema_types.R)."
    ))
  }
  big <- !is.na(x) & abs(x) > R_INT_MAX
  if (any(big)) {
    cli::cli_abort(c(
      "x" = "Column {.field {name}} holds {sum(big)} value{?s} past the 32-bit limit {R_INT_MAX} (first: {format(x[big][1], scientific = FALSE)}).",
      "i" = "Change its type to BIGINT in WHOLE_NUMBER_TYPES (R/schema_types.R)."
    ))
  }
  as.integer(x)
}

# `df` with every INTEGER-typed column of WHOLE_NUMBER_TYPES that it has turned
# into an R integer (nanoparquet then writes INT32). BIGINT columns are left:
# R cannot hold them as integers; write_parquet_ordered() casts them.
as_whole_number_columns <- function(df, types = WHOLE_NUMBER_TYPES) {
  for (col in intersect(names(df), names(types)[types == "INTEGER"])) {
    df[[col]] <- as_whole_integer(df[[col]], col)
  }
  df
}

# SQL select list for COPY: "*" or "* REPLACE (CAST(a AS INTEGER) AS a, ...)" for
# the mapped columns among `columns`. DuckDB's CAST stops on a value that does
# not fit, so no value is changed silently.
typed_select_list <- function(columns, types = WHOLE_NUMBER_TYPES) {
  hit <- intersect(columns, names(types))
  if (length(hit) == 0) {
    return("*")
  }
  paste0("* REPLACE (",
         paste(sprintf("CAST(%s AS %s) AS %s", sql_ident(hit), types[hit], sql_ident(hit)),
               collapse = ", "),
         ")")
}
