# The evidence tables of Amendments 2 to 4 of plans/0022-flipped-tail.md (ISSUES #24) and the conclusion table, as
# a targets project: the cached SkyBoT and JPL answers, the cohort tables and the cadences of the cohort stars are
# FILE targets; a changed cache or a changed setting rebuilds only what depends on it. A SEPARATE project (this
# script, the store _targets_flipped_tail/ and CONFIG_FLIPPED_TAIL of config.R) so the other pipelines are
# untouched. Why not a stage of _targets_ccd_search.R: that project is the hosted detector search (one branch
# per shard, network), and these targets read local caches only; sharing a store would make a cache change look
# like a change of the search.
# NO network call runs here: a response comes from a cache directory, or the window is reported as unanswered
# with the reason the fetch record holds. Run it only through
#   Rscript --vanilla scripts/run_pipeline.R --project=flipped_tail
# The tables are written to plans/ (the committed evidence) by file targets; a rerun that finds the same inputs
# writes the same bytes.
library(targets)

source("config.R")
project <- Sys.getenv("ASTRO_PROJECT", "flipped_tail")
CONFIG <- get(PIPELINE_PROJECTS[[project]]$config)
tar_source("R")

list2env(stage_cfg_globals(CONFIG, CONFIG_STAGES_FLIPPED_TAIL), envir = globalenv())
CFG_SEARCH <- stage_cfg(CONFIG, SEARCH_KEYS)

tar_option_set(
  packages = c("tibble", "dplyr"),
  controller = crew::crew_controller_local(
    workers = CONFIG$n_workers,
    options_local = crew::crew_options_local(log_directory = file.path(CONFIG$data_dir, "crewlogs")),
    options_metrics = crew::crew_options_metrics(
      path = file.path(CONFIG$data_dir, "metrics", "crew"), seconds_interval = CONFIG$metrics_seconds
    )
  )
)

# one file target per table of a list-valued target: out_<stage>_<part> -> <plans_dir>/flipped_tail_<stage>_<part>.csv
out_tables <- function(stage, parent, parts, na = "") {
  lapply(parts, function(part) {
    tar_target_raw(
      paste0("out_", stage, "_", part),
      bquote(ev_csv(.(as.name(parent))[[.(part)]], ev_out(cfg_files$ft_files$plans_dir, .(paste0(stage, "_", part))), na = .(na))),
      format = "file"
    )
  })
}

list(
  # 0. settings, one small target per stage
  tar_target(cfg_files, CFG_FILES),
  tar_target(cfg_a2_limits, CFG_A2_LIMITS),
  tar_target(cfg_posthoc, CFG_POSTHOC),
  tar_target(cfg_a2_windows, CFG_A2_WINDOWS),
  tar_target(cfg_a3, CFG_A3),
  tar_target(cfg_search, CFG_SEARCH),
  tar_target(cfg_a4, CFG_A4),
  tar_target(cfg_conclusion, CFG_CONCLUSION),

  # 1. inputs: the committed tables and the caches (gitignored data/, copied from the fetch runs)
  tar_target(in_thr_main, cfg_files$ft_files$thr_main, format = "file"),
  tar_target(in_thr_ccd, cfg_files$ft_files$thr_ccd, format = "file"),
  tar_target(in_stars_first, cfg_files$ft_files$stars_first, format = "file"),
  tar_target(in_stars_a2, cfg_files$ft_files$stars_a2, format = "file"),
  tar_target(in_asteroids, cfg_files$ft_files$asteroids_windows, format = "file"),
  tar_target(in_record_file, cfg_files$ft_files$fetch_record, format = "file"),
  tar_target(in_probe_decision, cfg_files$ft_files$probe_decision, format = "file"),
  tar_target(in_cache_a2, cfg_files$ft_files$cache_a2, format = "file"),
  tar_target(in_cache_a4, cfg_files$ft_files$cache_a4, format = "file"),
  tar_target(in_cache_old, file.path(cfg_files$ft_files$cache_root, c("tess", "jpl")), format = "file"),
  tar_target(in_cadences, cfg_files$ft_files$cadences, format = "file"),
  tar_target(record, ev_read(in_record_file)),

  # 2. Amendment 2: the derived limit, the gate, the windows against the cached answers
  tar_target(a2_limits, ev_a2_limits(in_stars_first, in_thr_main, in_thr_ccd, cfg_a2_limits$ft_service, cfg_a2_limits$ft_a2,
                                     cfg_a2_limits$bin_minutes)),
  tar_target(out_a2_limits, ev_csv(a2_limits, ev_out(cfg_files$ft_files$plans_dir, "a2_limits"), na = "NA"), format = "file"),
  tar_target(a2_gate, ev_a2_gate(in_stars_a2, cfg_a2_windows$ft_core)),
  tar_target(out_a2_gate, ev_csv(a2_gate, ev_out(cfg_files$ft_files$plans_dir, "a2_gate")), format = "file"),
  tar_target(a2_check, ev_a2_check(in_stars_a2, in_stars_first, in_thr_main, in_thr_ccd, in_asteroids, record, in_cache_a2,
                                   dirname(in_cache_old[1]), cfg_a2_windows$ft_service, cfg_a2_windows$ft_core,
                                   cfg_a2_windows$ft_a1, cfg_a2_windows$ft_a2, cfg_a2_windows$bin_minutes)),
  out_tables("a2", "a2_check", c("windows", "counts", "decision", "decision_secondary", "by_service", "secondary",
                                 "posthoc_counts", "posthoc_decision", "budget")),

  # 2b. post hoc: the track fit of the TOP stars by declination group (plan 0022, "Post hoc"; not a decision-rule input)
  tar_target(posthoc_tracks, ev_posthoc_tracks(in_stars_first, cfg_posthoc$ft_core)),
  tar_target(out_posthoc_tracks, ev_csv(posthoc_tracks, cfg_files$ft_files$posthoc_tracks), format = "file"),

  # 3. Amendment 3: the unexplained half, from the written Amendment 2 windows, the cached cones and the cadences
  tar_target(a3, ev_a3(out_a2_windows, in_stars_a2, in_thr_main, in_cache_a2, in_cadences, cfg_search, cfg_a3$ft_service,
                       cfg_a3$ft_core, cfg_a3$ft_bars, cfg_a3$ft_a3, cfg_a3$bin_minutes)),
  out_tables("a3", "a3", c("windows", "verdicts", "share", "setup", "cones")),

  # 4. Amendment 4: poor-orbit asteroids, from the cached looser-filter answers
  tar_target(a4, ev_a4(out_a2_windows, in_thr_main, in_cache_a2, in_cache_a4, record, cfg_a4$ft_service, cfg_a4$ft_bars,
                       cfg_a4$ft_a4, cfg_a4$bin_minutes)),
  out_tables("a4", "a4", c("windows", "counts", "decision", "checks", "share", "budget", "setup")),

  # 5. the conclusion of #24: a table read from the tables above, and the text of the plan's block
  tar_target(conclusion, ev_conclusion(cfg_conclusion$ft_files,
                                       list(a2_windows = out_a2_windows, a2_decision = out_a2_decision, a3_verdicts = out_a3_verdicts, a3_share = out_a3_share,
                                            a4_decision = out_a4_decision, probe_decision = in_probe_decision),
                                       cfg_conclusion$ft_conclusion, in_thr_ccd)),
  tar_target(out_conclusion, ev_csv(conclusion, ev_out(cfg_files$ft_files$plans_dir, "conclusion")), format = "file"),
  tar_target(out_conclusion_md, ev_lines(ev_conclusion_text(conclusion, cfg_conclusion$ft_conclusion),
                                         file.path(cfg_files$ft_files$plans_dir, "flipped_tail_conclusion.md")), format = "file"),
  # the conclusion block of plans/0022-flipped-tail.md is that file's text (it replaces scripts/render_plan_0022.R);
  # every other byte of the plan is written back unchanged (test-plan-render.R)
  tar_target(plan_0022, render_plan_block(cfg_files$ft_files$plan, "conclusion", out_conclusion_md), format = "file")
)
