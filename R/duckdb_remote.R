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

# Load httpfs on `con`. Returns `con` invisibly. Raises an error that says httpfs
# could not be installed or loaded, and why.
#
# Inside the project Nix shell, httpfs is a pinned, hash-checked file (default.R,
# nix/duckdb-extensions.nix) and the shell exports its directory as
# ASTRO_DUCKDB_EXTENSION_DIR. When that variable is set, DuckDB is pointed at the
# directory and httpfs is only LOADed: no INSTALL, no download, no write to HOME.
# A set variable whose file is missing is an error, never a quiet fall back to a
# download, because the pin would then mean nothing. The file keeps the official
# signature, so allow_unsigned_extensions stays off.
# When the variable is unset (outside Nix), INSTALL then LOAD as before; INSTALL
# downloads from extensions.duckdb.org the first time.
duckdb_enable_httpfs <- function(con) {
  pinned <- Sys.getenv("ASTRO_DUCKDB_EXTENSION_DIR")
  stmts <- c("INSTALL httpfs", "LOAD httpfs")
  if (nzchar(pinned)) {
    stmts <- c(sprintf("SET extension_directory = '%s'", gsub("'", "''", pinned, fixed = TRUE)),
               "LOAD httpfs")
  }
  for (stmt in stmts) {
    err <- tryCatch({
      DBI::dbExecute(con, stmt)
      NULL
    }, error = function(e) conditionMessage(e))
    if (!is.null(err)) {
      cli::cli_abort(c(
        "x" = "The DuckDB httpfs extension could not be installed or loaded (step {.code {stmt}}).",
        "i" = "Remote reads cannot be made, so the data was not inspected.",
        if (nzchar(pinned)) c("i" = "The pinned directory ASTRO_DUCKDB_EXTENSION_DIR is {.path {pinned}}."),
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
