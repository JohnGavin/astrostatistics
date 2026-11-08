# Evidence and comparison tables for the per-segment normalisation experiment
# (plans/0009-segment-normalisation.md). Pure functions over data frames; the
# script scripts/archive/compare_segments.R reads the parquet files and writes the CSVs.

# Gap classes (days) for the gap-size evidence table.
GAP_CLASS_BREAKS <- c(0, 0.1, 0.2, 0.3, 0.4, 0.5, 1, 4, Inf)

# How many gaps between consecutive cadences of the same star fall in each
# class. `cadences` needs tic_id and time; any gap of at most one 200-s cadence
# plus a margin (below 0.1 d) is lumped into the first class.
gap_class_table <- function(cadences, breaks = GAP_CLASS_BREAKS) {
  cadences <- cadences[order(cadences$tic_id, cadences$time), , drop = FALSE]
  same <- cadences$tic_id[-1] == cadences$tic_id[-nrow(cadences)]
  gap <- diff(cadences$time)[same]
  cls <- cut(gap, breaks, include.lowest = TRUE)
  tab <- table(cls)
  tibble::tibble(
    gap_days = names(tab), n_gaps = as.integer(tab),
    per_star = as.numeric(tab) / length(unique(cadences$tic_id))
  )
}

# One row per star x segment: cadence count, time span, and whether the
# per-segment rule keeps it.
segment_table <- function(cadences, gap_days, min_points) {
  cadences <- cadences[order(cadences$tic_id, cadences$time), , drop = FALSE]
  parts <- split(cadences$time, cadences$tic_id)
  rows <- lapply(names(parts), function(id) {
    t <- parts[[id]]
    seg <- segment_ids(t, gap_days)
    n <- tabulate(seg)
    tibble::tibble(
      tic_id = as.numeric(id), segment = seq_along(n), n_cadences = n,
      t_start = as.numeric(tapply(t, seg, min)),
      t_end = as.numeric(tapply(t, seg, max)),
      kept = n >= min_points
    )
  })
  dplyr::bind_rows(rows)
}

# Segments per star (how many stars have 1, 2, ... segments) and how many
# segments / cadences / stars the short-segment rule drops.
segment_count_table <- function(seg) {
  per_star <- tapply(seg$segment, seg$tic_id, length)
  tab <- table(n_segments = as.integer(per_star))
  tibble::tibble(n_segments = as.integer(names(tab)), n_stars = as.integer(tab))
}

segment_drop_table <- function(seg) {
  dropped <- seg[!seg$kept, , drop = FALSE]
  tibble::tibble(
    quantity = c("segments", "segments dropped", "cadences", "cadences dropped",
                 "stars", "stars with a dropped segment",
                 "longest dropped segment (cadences)",
                 "shortest kept segment (cadences)"),
    value = c(nrow(seg), nrow(dropped), sum(seg$n_cadences),
              sum(dropped$n_cadences), length(unique(seg$tic_id)),
              length(unique(dropped$tic_id)),
              if (nrow(dropped) > 0) max(dropped$n_cadences) else NA_real_,
              min(seg$n_cadences[seg$kept]))
  )
}

# Old vs new for the threshold table (metric, value).
threshold_compare <- function(old, new) {
  metric <- old$metric
  old_value <- old$value
  new_value <- new$value[match(metric, new$metric)]
  tibble::tibble(
    metric = metric, old = old_value, new = new_value,
    change = new_value - old_value
  )
}

# Injection-recovery rate by injected depth.
recovery_by_depth <- function(calibration) {
  inj <- calibration[calibration$kind == "injection_recovery", , drop = FALSE]
  depths <- sort(unique(inj$inj_depth))
  tibble::tibble(
    inj_depth = depths,
    n = vapply(depths, function(d) sum(inj$inj_depth == d), integer(1)),
    n_recovered = vapply(depths, function(d)
      sum(inj$recovered[inj$inj_depth == d]), integer(1)),
    # reported beside the strict count, never added to it; NA for a table stored
    # before the column existed (could not be decided)
    n_recovered_alias = vapply(depths, function(d) {
      if ("recovered_alias" %in% names(inj)) sum(inj$recovered_alias[inj$inj_depth == d]) else NA_integer_
    }, integer(1))
  ) |>
    dplyr::mutate(rate = n_recovered / n)
}

# Stars whose best SNR exceeds `cutoff`, with their rank-1 signal.
above_cutoff_table <- function(stars, signals, cutoff) {
  above <- stars[!is.na(stars$best_snr) & stars$best_snr > cutoff, , drop = FALSE]
  r1 <- signals[signals$rank == 1, , drop = FALSE]
  m <- match(above$tic_id, r1$tic_id)
  out <- tibble::tibble(
    tic_id = above$tic_id, tessmag = above$tessmag, camera = above$camera,
    best_snr = above$best_snr, period_d = r1$period[m],
    duration_h = r1$duration[m] * 24, depth_ppm = r1$depth[m] * 1e6,
    snr_rank1 = r1$snr[m]
  )
  out[order(-out$best_snr), ]
}

# Old vs new rank-1 result for chosen stars.
tic_compare <- function(old_stars, old_signals, new_stars, new_signals,
                        old_cutoff, new_cutoff, tics) {
  one <- function(stars, signals, cutoff, tic) {
    r1 <- signals[signals$tic_id == tic & signals$rank == 1, , drop = FALSE]
    s <- stars$best_snr[match(tic, stars$tic_id)]
    list(
      period = if (nrow(r1) == 1) r1$period else NA_real_,
      snr = if (nrow(r1) == 1) r1$snr else NA_real_,
      depth_ppm = if (nrow(r1) == 1) r1$depth * 1e6 else NA_real_,
      above = isTRUE(s > cutoff)
    )
  }
  rows <- lapply(tics, function(tic) {
    o <- one(old_stars, old_signals, old_cutoff, tic)
    n <- one(new_stars, new_signals, new_cutoff, tic)
    tibble::tibble(
      tic_id = tic,
      old_period_d = o$period, new_period_d = n$period,
      old_snr = o$snr, new_snr = n$snr,
      old_depth_ppm = o$depth_ppm, new_depth_ppm = n$depth_ppm,
      old_above = o$above, new_above = n$above
    )
  })
  dplyr::bind_rows(rows)
}

# Prediction: `keep` stays above the cutoff with the same period (relative
# difference below `tol`), every other tic ends below it. Returns one row per
# star with the prediction, the observation and whether it held.
# With require_same_period = FALSE (plans/0010) a kept star only has to stay
# above; the period column is still reported.
prediction_check <- function(cmp, keep, tol = 0.01, require_same_period = TRUE) {
  predicted <- ifelse(cmp$tic_id %in% keep,
                      if (require_same_period) "stays above, same period" else "stays above",
                      "drops below")
  same_period <- is.finite(cmp$new_period_d) &
    abs(cmp$new_period_d - cmp$old_period_d) / cmp$old_period_d < tol
  stays <- if (require_same_period) cmp$new_above & same_period else cmp$new_above
  held <- ifelse(cmp$tic_id %in% keep, stays, !cmp$new_above)
  tibble::tibble(
    tic_id = cmp$tic_id, predicted = predicted,
    observed_above = cmp$new_above, observed_same_period = same_period,
    held = held
  )
}

# Artefact flags for one star's signal (rank 1): does the dip sit on a level
# step or a segment edge? `cad` is the star's raw cadences (time, flux),
# `signal` its rank-1 signal row, `events` its rank-1 events (time, depth).
# local depth = 1 - median(in-event flux) / median(flux within 1 d of the
# event, same segment, outside the event).
artefact_flags <- function(cad, signal, events, gap_days, edge_days = 0.25) {
  cad <- cad[order(cad$time), , drop = FALSE]
  seg <- segment_ids(cad$time, gap_days)
  n_seg <- max(seg)
  seg_med <- vapply(seq_len(n_seg), function(i) stats::median(cad$flux[seg == i]),
                    numeric(1))
  offset_ppm <- (seg_med / stats::median(cad$flux) - 1) * 1e6
  edges <- c(tapply(cad$time, seg, min), tapply(cad$time, seg, max))
  ev <- events[!is.na(events$depth), , drop = FALSE]
  half <- signal$duration / 2
  local <- vapply(ev$time, function(te) {
    dd <- abs(cad$time - te)
    inn <- dd <= half
    if (!any(inn)) {
      return(NA_real_)
    }
    base <- dd > half & dd <= half + 1 & seg == seg[which(inn)[1]]
    if (sum(base) < 10) {
      return(NA_real_)
    }
    (1 - stats::median(cad$flux[inn]) / stats::median(cad$flux[base])) * 1e6
  }, numeric(1))
  to_edge <- vapply(ev$time, function(te) min(abs(te - edges)), numeric(1))
  tibble::tibble(
    n_segments = n_seg,
    max_segment_offset_ppm = max(abs(offset_ppm)),
    n_events = nrow(ev),
    listed_depth_ppm = stats::median(ev$depth) * 1e6,
    local_depth_ppm = stats::median(local, na.rm = TRUE),
    local_over_listed = stats::median(local, na.rm = TRUE) /
      (stats::median(ev$depth) * 1e6),
    n_events_near_edge = sum(to_edge <= edge_days),
    share_near_edge = mean(to_edge <= edge_days)
  )
}

# ---- Segment-edge trim evidence (plans/0010-segment-edge-trim.md) ----

# Where each event centre sits relative to the kept segments. `time`,
# `segment`: one star's cadences after normalise_lc() or prepare_lc() (kept
# segments only). One row per event centre:
#   centre_in_gap       TRUE when the centre lies in a gap between kept segments
#                       (for example inside the trimmed edge); the BLS box can
#                       still overlap kept data at the edge of the gap
#   edge_before_t/after_t  the nearest kept-segment boundary at or before / at
#                       or after the centre (inside a segment: its start and
#                       end; in a gap: the previous segment's end and the next
#                       segment's start); NA when there is none
#   signed_edge_dist_d  SIGNED distance in days to the nearest edge of the
#                       kept segment that holds the centre: positive inside a
#                       segment, negative (minus the distance to the closest
#                       kept edge) when the centre is in a gap
event_edge_context <- function(time, segment, event_time) {
  start <- as.numeric(tapply(time, segment, min))
  end <- as.numeric(tapply(time, segment, max))
  bounds <- c(start, end)
  rows <- lapply(event_time, function(te) {
    inside <- te >= start & te <= end
    before <- bounds[bounds <= te]
    after <- bounds[bounds >= te]
    if (any(inside)) {
      i <- which(inside)[1]
      d <- min(te - start[i], end[i] - te)
    } else {
      d <- -min(abs(te - bounds))
    }
    tibble::tibble(
      centre_in_gap = !any(inside),
      edge_before_t = if (length(before)) max(before) else NA_real_,
      edge_after_t = if (length(after)) min(after) else NA_real_,
      signed_edge_dist_d = d
    )
  })
  dplyr::bind_rows(rows)
}

# The signed distance alone (see event_edge_context()): negative means the
# centre is in a gap, never a distance below zero in the unsigned sense.
event_signed_edge_distance <- function(time, segment, event_time) {
  event_edge_context(time, segment, event_time)$signed_edge_dist_d
}

# One row per event (with in-transit data) of each listed star's rank-1
# signal. cover_d = signed distance + duration / 2 is the smallest trim margin
# that removes every in-transit cadence of that event (the BLS box; a ramp
# wider than the box would need more). It holds for a centre in a gap too: the
# box reaches duration / 2 - |distance| into the kept segment, and that is the
# margin needed to remove it. `cad`: tic_id, time, flux, flux_err.
edge_event_table <- function(cad, stars, signals, events, tics, cutoff,
                             gap_days, min_points, trim_days) {
  rows <- lapply(tics, function(tic) {
    s1 <- signals[signals$tic_id == tic & signals$rank == 1, , drop = FALSE]
    ev <- events[events$tic_id == tic & events$rank == 1 & events$n_in > 0, ,
                 drop = FALSE]
    cd <- cad[cad$tic_id == tic, , drop = FALSE]
    cd <- cd[order(cd$time), , drop = FALSE]
    # edges as the search saw them: after the trim when trim_days > 0
    nl <- prepare_lc(cd$time, cd$flux, cd$flux_err, gap_days, min_points,
                     trim_days)
    ctx <- event_edge_context(nl$time, nl$segment, ev$time)
    snr <- stars$best_snr[match(tic, stars$tic_id)]
    dplyr::bind_cols(
      tibble::tibble(
        tic_id = tic, best_snr = snr, above_cutoff = snr > cutoff,
        period_d = s1$period, duration_d = s1$duration, n_events = nrow(ev),
        event_time = ev$time, event_depth_ppm = ev$depth * 1e6,
        n_in = ev$n_in
      ),
      ctx,
      tibble::tibble(cover_d = ctx$signed_edge_dist_d + s1$duration / 2)
    )
  })
  dplyr::bind_rows(rows)
}

# Per star: is its rank-1 signal a single event (one event with data), and the
# margin that would remove its events (max cover_d over its events, so every
# event goes) and its nearest-edge event (min cover_d).
# min_signed_edge_dist_d is the smallest SIGNED distance: negative when at
# least one event centre is in a gap (n_events_centre_in_gap counts them).
# n_events_within_0_25d counts events whose signed distance is at most 0.25 d,
# so a centre in a gap counts as near an edge, which it is: it can have data
# only within duration / 2 (at most 0.1 d) of the edge.
edge_signal_table <- function(ev) {
  ev |>
    dplyr::summarise(
      best_snr = dplyr::first(best_snr), above_cutoff = dplyr::first(above_cutoff),
      period_d = dplyr::first(period_d), n_events = dplyr::first(n_events),
      n_events_within_0_25d = sum(signed_edge_dist_d <= 0.25),
      n_events_centre_in_gap = sum(centre_in_gap),
      min_signed_edge_dist_d = min(signed_edge_dist_d),
      min_cover_d = min(cover_d), max_cover_d = max(cover_d),
      .by = tic_id
    ) |>
    dplyr::mutate(
      single_event_edge = n_events == 1L & n_events_within_0_25d == 1L
    ) |>
    dplyr::arrange(dplyr::desc(best_snr))
}

# Cadences lost to the trim, per candidate margin, over all stars' cadences
# AFTER normalisation (short segments already dropped). `cad`: tic_id, time
# (sorted by tic_id then time), flux, flux_err. Uses trim_edges() itself.
trim_loss_table <- function(cad, gap_days, min_points, margins) {
  parts <- split(cad, cad$tic_id)
  base <- lapply(parts, function(p) {
    nl <- normalise_lc(p$time, p$flux, p$flux_err, gap_days, min_points)
    list(time = nl$time, segment = nl$segment)
  })
  n_base <- sum(vapply(base, function(b) length(b$time), integer(1)))
  n_seg <- sum(vapply(base, function(b) length(unique(b$segment)), integer(1)))
  rows <- lapply(margins, function(m) {
    kept <- lapply(base, function(b) trim_edges(b$time, b$segment, m))
    n_kept <- sum(vapply(kept, sum, integer(1)))
    emptied <- sum(vapply(seq_along(base), function(i) {
      k <- tapply(kept[[i]], base[[i]]$segment, any)
      sum(!k)
    }, integer(1)))
    tibble::tibble(
      margin_d = m, cadences_before = n_base, cadences_dropped = n_base - n_kept,
      share_dropped = (n_base - n_kept) / n_base, segments = n_seg,
      segments_emptied = emptied
    )
  })
  dplyr::bind_rows(rows)
}

# How many of the listed signals each margin would remove completely (every
# event's cover_d <= margin), split by single-event edge signals and the rest.
margin_cover_table <- function(sig, margins) {
  one <- function(m, which) sum(sig$max_cover_d[which] <= m)
  dplyr::bind_rows(lapply(margins, function(m) {
    tibble::tibble(
      margin_d = m,
      single_event_edge_signals = sum(sig$single_event_edge),
      single_event_edge_removed = one(m, sig$single_event_edge),
      other_signals = sum(!sig$single_event_edge),
      other_removed = one(m, !sig$single_event_edge)
    )
  }))
}

# The experiment's settings as a three-column table, read from CONFIG.
settings_table <- function(cfg) {
  tibble::tibble(
    setting = c("seg_gap_days", "seg_min_points"),
    value = c(cfg$seg_gap_days, cfg$seg_min_points),
    meaning = c("a gap between cadences longer than this (days) starts a new segment",
                "a segment with fewer cadences than this is dropped")
  )
}

# One sentence stating whether the prediction held, from the prediction table
# (tic_id, held, observed_above) and the headline table (quantity, value).
prediction_sentence <- function(pred, headline) {
  val <- function(q) headline$value[headline$quantity == q]
  sprintf(
    paste0("The prediction held for %d of %d stars (%d of them above the new ",
           "cutoff). Cutoff (flipped 99th percentile): %.2f before, %.2f ",
           "after. Stars above the cutoff: %d before, %d after."),
    sum(pred$held), nrow(pred), sum(pred$observed_above),
    val("old cutoff (flipped q99)"), val("new cutoff (flipped q99)"),
    as.integer(val("stars above cutoff, old")),
    as.integer(val("stars above cutoff, new"))
  )
}

# Render a data frame as a GitHub pipe table (fractional numbers formatted with
# `digits` significant digits, whole numbers and `_id` columns exact; NA as an
# empty cell).
md_table <- function(df, digits = 4) {
  fmt <- function(x, name) {
    if (is.numeric(x) && grepl("_id$", name)) {
      # identifiers are printed in full, never rounded
      out <- format(x, trim = TRUE, scientific = FALSE)
      out[is.na(x)] <- ""
      out
    } else if (is.numeric(x)) {
      # per cell: a whole number (a count) is printed exactly, only a fractional
      # value is cut to `digits` significant digits
      out <- vapply(x, function(v) {
        if (is.na(v)) {
          ""
        } else if (v == round(v)) {
          format(v, trim = TRUE, scientific = FALSE)
        } else {
          format(signif(v, digits), trim = TRUE, scientific = FALSE)
        }
      }, character(1))
      out
    } else {
      out <- as.character(x)
      out[is.na(x)] <- ""
      out
    }
  }
  cells <- Map(fmt, df, names(df))
  header <- paste0("| ", paste(names(df), collapse = " | "), " |")
  rule <- paste0("|", paste(rep("---", ncol(df)), collapse = "|"), "|")
  body <- vapply(seq_len(nrow(df)), function(i) {
    paste0("| ", paste(vapply(cells, `[`, character(1), i), collapse = " | "), " |")
  }, character(1))
  c(header, rule, body)
}

# Replace the text between `<!-- BEGIN table:NAME -->` and `<!-- END table:NAME -->`
# in `lines` with the rendered CSV `dir/NAME.csv` (or with `text[[NAME]]`, a
# character vector, for generated sentences). Aborts if a marker pair is missing.
fill_tables <- function(lines, dir, text = list()) {
  names_in <- unique(sub("^<!-- BEGIN table:(.*) -->$", "\\1",
                         grep("^<!-- BEGIN table:", lines, value = TRUE)))
  for (nm in names_in) {
    b <- which(lines == paste0("<!-- BEGIN table:", nm, " -->"))
    e <- which(lines == paste0("<!-- END table:", nm, " -->"))
    if (length(b) != 1L || length(e) != 1L || e < b) {
      cli::cli_abort("Marker pair for table {.val {nm}} is missing or repeated.")
    }
    body <- if (!is.null(text[[nm]])) {
      text[[nm]]
    } else {
      md_table(utils::read.csv(file.path(dir, paste0(nm, ".csv")),
                               check.names = FALSE))
    }
    lines <- c(lines[seq_len(b)], "", body, "", lines[e:length(lines)])
  }
  lines
}
