# Generates default.nix. Re-run after changing the package list:
#   nix-shell -p R rPackages.rix --run "Rscript --vanilla default.R"
library(rix)
rix(
  r_pkgs = c(
    "targets", "crew", "FITSio", "nanoparquet", "duckdb",
    "reticulate", "dplyr", "tibble", "curl", "testthat", "withr", "cli",
    "ragg",
    # pipeline metrics (R/pipeline_metrics.R): crew worker memory/CPU, the
    # background space watcher, the metrics DuckDB
    "autometric", "callr", "DBI"
  ),
  system_pkgs = c("pandoc", "quarto"),
  py_conf = list(
    py_version = "3.13",
    py_pkgs = c("numpy", "astropy")
  ),
  ide = "none",
  date = "2026-02-02",
  project_path = ".",
  overwrite = TRUE,
  # Closure-rebuild: discard R_LIBS_SITE inherited from an outer nix shell,
  # then point reticulate at this shell's python. Written without `${` so the
  # string is safe inside a Nix '' string.
  shell_hook = paste(
    'R_LIBS_SITE="";',
    'for pkg in $buildInputs; do',
    '  for dep in $(nix-store -qR "$pkg" 2>/dev/null); do',
    '    if [ -d "$dep/library" ]; then',
    '      case ":$R_LIBS_SITE:" in',
    '        *":$dep/library:"*) ;;',
    '        *) if [ -z "$R_LIBS_SITE" ]; then R_LIBS_SITE="$dep/library";',
    '           else R_LIBS_SITE="$R_LIBS_SITE:$dep/library"; fi ;;',
    '      esac',
    '    fi',
    '  done',
    'done;',
    'export R_LIBS_SITE;',
    'unset R_LIBS_USER R_LIBS;',
    'export RETICULATE_PYTHON="$(command -v python3)"',
    sep = "\n"
  )
)
