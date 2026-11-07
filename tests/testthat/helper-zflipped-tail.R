# Handles on the #24 settings for the tests of the flipped-tail work (plans/0022-flipped-tail.md). The settings
# themselves live in config.R (CONFIG_FLIPPED_TAIL); a test reads them here instead of typing them again.
FT <- CONFIG_FLIPPED_TAIL
FT_SVC <- FT$ft_service
FT_RADIUS <- ft_aperture_radius(FT_SVC)
