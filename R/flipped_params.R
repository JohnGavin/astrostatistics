# Derived quantities of the #24 settings (plans/0022-flipped-tail.md). The settings themselves live in
# config.R (CONFIG_FLIPPED_TAIL); a number that follows from two of them is computed here, so that it has no
# second home.

# The aperture radius in arcseconds: `aperture_pixels` pixels of `pixel_arcsec` each (ft_service of config.R).
# It is the match radius of Amendments 1 to 4 and the "one pixel" radius of the secondary count.
ft_aperture_radius <- function(svc) {
  svc$aperture_pixels * svc$pixel_arcsec
}

# The seed of one stream of the first diagnosis: the plan's seed plus the stream's offset (`stream`: a name of
# `par$seed_offsets`), so that the measurements do not share a random stream (ft_core of config.R).
ft_stream_seed <- function(par, stream) {
  if (!stream %in% names(par$seed_offsets)) cli::cli_abort("No seed offset named {.val {stream}}.")
  par$seed + par$seed_offsets[[stream]]
}
