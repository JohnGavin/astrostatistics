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
