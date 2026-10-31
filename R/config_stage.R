# Pick one stage's settings out of the full config. A stage's targets depend on
# the value of this list only, so an unrelated setting changing does not
# invalidate them. Fails on an unknown key (a typo must not silently drop a
# setting).
stage_cfg <- function(config, keys) {
  absent <- setdiff(keys, names(config))
  if (length(absent) > 0) {
    cli::cli_abort("Config lacks setting{?s}: {absent}.")
  }
  config[keys]
}

# One list per stage, named CFG_<STAGE> (CFG_FETCH, CFG_SEARCH, ...), built from
# CONFIG and CONFIG_STAGES (the one home for values and stage membership).
# _targets.R assigns these as globals and each cfg_* target mentions exactly one.
# targets hashes every global separately, so editing a setting changes only the
# global(s) of the stage(s) that use it; a cfg_* target that mentions CONFIG
# itself would change on every edit.
stage_cfg_globals <- function(config, stages) {
  out <- lapply(stages, function(keys) stage_cfg(config, keys))
  stats::setNames(out, paste0("CFG_", toupper(names(stages))))
}
