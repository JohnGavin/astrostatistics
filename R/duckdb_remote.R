# DuckDB reads of remote files (http://, https://, hf://) need the httpfs
# extension. The duckdb R package does not install it for you (its
# `autoinstall_known_extensions` is FALSE), so a read that worked only because
# somebody once installed httpfs by hand into ~/.duckdb is a hidden machine
# state: a clean machine or a CI runner fails (ISSUES #25). These helpers make
# the dependency explicit: INSTALL then LOAD, and a clear error when either fails.
# That error means the data was NOT inspected; callers that classify errors
# (hf_error_is_unreachable() in R/hf_verify.R) report it as INDETERMINATE.

# TRUE for each element of `x` that names a remote location.
is_remote_location <- function(x) {
  grepl("(^|[^A-Za-z0-9])(https?|hf)://", as.character(x))
}

# Install (a no-op when already installed) and load httpfs on `con`. Returns
# `con` invisibly. Raises an error that says httpfs could not be installed or
# loaded, and why. INSTALL downloads from extensions.duckdb.org the first time.
duckdb_enable_httpfs <- function(con) {
  for (stmt in c("INSTALL httpfs", "LOAD httpfs")) {
    err <- tryCatch({
      DBI::dbExecute(con, stmt)
      NULL
    }, error = function(e) conditionMessage(e))
    if (!is.null(err)) {
      cli::cli_abort(c(
        "x" = "The DuckDB httpfs extension could not be installed or loaded (step {.code {stmt}}).",
        "i" = "Remote reads cannot be made, so the data was not inspected.",
        "i" = "DuckDB said: {strsplit(err, '\n', fixed = TRUE)[[1]][1]}"
      ))
    }
  }
  invisible(con)
}

# A new in-memory DuckDB connection. When any of `where` (paths, URLs or SQL text
# that names them) is remote, httpfs is installed and loaded first; a purely
# local read needs no extension and no network. The caller disconnects.
duckdb_connect <- function(where = character()) {
  con <- DBI::dbConnect(duckdb::duckdb())
  if (any(is_remote_location(where))) {
    ok <- FALSE
    on.exit(if (!ok) DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
    duckdb_enable_httpfs(con)
    ok <- TRUE
  }
  con
}
