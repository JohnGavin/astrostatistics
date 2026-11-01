# Base-graphics figures for the by-eye check (plans/0014-inspect-six.md). The
# Nix R has no png or cairo device, so figures are drawn into a PDF and turned
# into a PNG with pdftoppm (or sips). Each panel's title states the question it
# answers; the legend sits below the panels.

# y limits from the data (robust), always including `extra`.
inspect_ylim <- function(y, extra = NULL) {
  y <- y[is.finite(y)]
  q <- if (length(y) > 0L) stats::quantile(y, c(0.005, 0.995), names = FALSE) else NULL
  r <- range(c(q, extra[is.finite(extra)]))
  pad <- 0.08 * diff(r)
  if (!is.finite(pad) || pad == 0) pad <- 1e-4
  c(r[1] - pad, r[2] + pad)
}

# Median flux in bins of `width` along `x`: data frame x, y (n >= 1 per bin).
inspect_bin_median <- function(x, y, width) {
  ok <- is.finite(x) & is.finite(y)
  if (!any(ok) || width <= 0) {
    return(data.frame(x = numeric(), y = numeric()))
  }
  x <- x[ok]
  y <- y[ok]
  b <- floor((x - min(x)) / width)
  data.frame(x = as.numeric(tapply(x, b, stats::median)),
             y = as.numeric(tapply(y, b, stats::median)))
}

# One legend across the bottom of the whole figure.
inspect_figure_legend <- function(labels, col, pch = NA, lty = NA, lwd = 1,
                                  pt.bg = NA, ncol = length(labels)) {
  graphics::par(fig = c(0, 1, 0, 1), oma = c(0, 0, 0, 0), mar = c(0, 0, 0, 0),
                new = TRUE)
  graphics::plot.new()
  graphics::legend("bottom", legend = labels, col = col, pch = pch, lty = lty,
                   lwd = lwd, pt.bg = pt.bg, ncol = ncol, bty = "n",
                   cex = 0.95, inset = c(0, 0.004))
}

inspect_panel_title <- function(txt) {
  graphics::title(main = txt, adj = 0, cex.main = 0.9, font.main = 1)
}

# Draw the BLS box (flat reference, dip of `depth` over `duration`) on a folded
# panel centred on phase 0.
inspect_box <- function(ref, depth, duration, half, col = "red3", lty = 1) {
  graphics::lines(c(-half, -duration / 2, -duration / 2, duration / 2,
                    duration / 2, half),
                  c(ref, ref, ref - depth, ref - depth, ref, ref),
                  col = col, lwd = 2, lty = lty)
}

# Overview figure: A full light curve, B folded (whole period), C folded zoom,
# D odd and even, E flipped light curve folded at the same period and epoch.
# inp: inspect_star_checks() input; prep: inspect_prepare(); flagged: times of
# quality-flagged cadences.
inspect_plot_overview <- function(inp, prep, flagged, file) {
  sig <- inp$signal
  P <- sig$period
  D <- sig$duration
  t0 <- sig$t0
  b <- prep$binned
  ev <- inp$events
  have <- !is.na(ev$n_in) & ev$n_in > 0
  half <- min(max(4 * D, 0.25), P / 2)
  ph <- fold_phase(b$time, P, t0)
  inwin <- abs(ph) < D / 2
  ref <- stats::median(b$flux[!inwin])
  wbin <- max(D / 3, 10 / 1440)

  grDevices::pdf(file, width = 14, height = 11)
  on.exit(grDevices::dev.off(), add = TRUE)
  graphics::layout(matrix(c(1, 1, 2, 3, 4, 5), 3, byrow = TRUE),
                   heights = c(1.1, 1, 1))
  graphics::par(oma = c(4.5, 0, 3, 0), mar = c(4.2, 4.5, 3, 1))
  head_txt <- sprintf(
    "TIC %.0f: period %.4f d, epoch %.3f, box %.3f d, SNR %.1f, %d events with data of %d, camera %d CCD %d, EXPLORATORY",
    sig$tic_id, P, t0, D, sig$snr, sum(have), nrow(ev), inp$star$camera,
    inp$star$ccd)

  # A
  xr <- range(c(prep$raw$time, prep$dropped, b$time))
  yl <- inspect_ylim(c(b$flux, prep$raw$flux[prep$raw$trimmed]), ref - sig$depth)
  graphics::plot(b$time, b$flux, pch = 16, cex = 0.25, col = "grey35", xlim = xr,
                 ylim = yl, xlab = "time (BTJD, days)", ylab = "relative flux")
  inspect_panel_title(paste0(
    "A. Do the predicted events sit on data away from segment edges, gaps and flagged cadences?"))
  tr <- prep$raw[prep$raw$trimmed, , drop = FALSE]
  if (nrow(tr) > 0L) {
    graphics::points(tr$time, tr$flux, pch = 16, cex = 0.2, col = "darkorange")
  }
  graphics::abline(v = c(prep$bounds$start, prep$bounds$end), col = "grey60",
                   lty = 3)
  ylo <- yl[1]
  if (length(flagged) > 0L) {
    graphics::segments(flagged, ylo, flagged, ylo + 0.04 * diff(yl),
                       col = grDevices::adjustcolor("purple", 0.25))
  }
  if (length(prep$dropped) > 0L) {
    graphics::segments(prep$dropped, ylo + 0.045 * diff(yl), prep$dropped,
                       ylo + 0.075 * diff(yl), col = "grey50")
  }
  graphics::segments(ev$time, yl[2] - 0.06 * diff(yl), ev$time, yl[2],
                     col = ifelse(have, "red3", "blue3"), lwd = 2)
  graphics::points(ev$time, rep(yl[2], nrow(ev)), pch = ifelse(have, 25, 6),
                   bg = "red3", col = ifelse(have, "red3", "blue3"), cex = 1.1)

  # B
  fx <- c(-P / 2, P / 2)
  graphics::plot(ph, b$flux, pch = 16, cex = 0.3, col = "grey60", xlim = fx,
                 ylim = inspect_ylim(b$flux, c(ref - sig$depth, ref)),
                 xlab = "phase from transit centre (days)", ylab = "relative flux")
  inspect_panel_title("B. Is there one dip at phase 0 and nothing at phase 0.5 (secondary)?")
  bm <- inspect_bin_median(ph, b$flux, max(P / 150, D / 3))
  graphics::lines(bm$x, bm$y, col = "black", lwd = 1.5)
  inspect_box(ref, sig$depth, D, P / 2)
  graphics::abline(v = c(-P / 2, 0, P / 2), col = "grey70", lty = 3)

  # C
  inz <- abs(ph) <= half
  graphics::plot(ph[inz], b$flux[inz], pch = 16, cex = 0.5, col = "grey60",
                 xlim = c(-half, half),
                 ylim = inspect_ylim(b$flux[inz], c(ref - sig$depth, ref)),
                 xlab = "phase from transit centre (days)", ylab = "relative flux")
  inspect_panel_title("C. Is the dip flat-bottomed (U) or pointed (V), and as deep as the box?")
  zm <- inspect_bin_median(ph[inz], b$flux[inz], wbin)
  graphics::lines(zm$x, zm$y, col = "black", lwd = 2)
  graphics::points(zm$x, zm$y, pch = 16, cex = 0.6)
  inspect_box(ref, sig$depth, D, half)

  # D odd and even
  k <- round((b$time - t0) / P)
  odd <- k %% 2 == 1
  yz <- inspect_ylim(b$flux[inz], c(ref - sig$depth, ref))
  graphics::plot(NA, xlim = c(-half, half), ylim = yz,
                 xlab = "phase from transit centre (days)", ylab = "relative flux")
  inspect_panel_title(sprintf(
    "D. Do odd and even events have the same depth? (BLS sigma %s, from events %s)",
    format(signif(sig$odd_even_sigma, 3)),
    format(signif(odd_even_from_events(ev, P, t0), 3))))
  for (s in list(list(odd, "royalblue3"), list(!odd, "forestgreen"))) {
    sel <- inz & s[[1]]
    if (any(sel)) {
      graphics::points(ph[sel], b$flux[sel], pch = 16, cex = 0.4,
                       col = grDevices::adjustcolor(s[[2]], 0.35))
      m <- inspect_bin_median(ph[sel], b$flux[sel], wbin)
      graphics::lines(m$x, m$y, col = s[[2]], lwd = 2)
    }
  }
  inspect_box(ref, sig$depth, D, half, lty = 2)

  # E flipped
  flip <- 2 - b$flux
  reff <- 2 - ref
  graphics::plot(ph[inz], flip[inz], pch = 16, cex = 0.5, col = "grey60",
                 xlim = c(-half, half),
                 ylim = inspect_ylim(flip[inz], c(reff + sig$depth, reff)),
                 xlab = "phase from transit centre (days)",
                 ylab = "flipped relative flux (2 - flux)")
  fl <- inp$flipped[which.min(inp$flipped$rank), , drop = FALSE]
  inspect_panel_title(sprintf(
    "E. Does the flipped curve (no real dips) show a matching feature? Its own top peak: P %.3f d, SNR %.1f",
    fl$period, fl$snr))
  fm <- inspect_bin_median(ph[inz], flip[inz], wbin)
  graphics::lines(fm$x, fm$y, col = "darkorchid4", lwd = 2)
  graphics::points(fm$x, fm$y, pch = 16, cex = 0.6, col = "darkorchid4")
  inspect_box(reff, -sig$depth, D, half, col = "red3", lty = 2)

  graphics::mtext(head_txt, outer = TRUE, line = 1, cex = 1, font = 2)
  inspect_figure_legend(
    c("binned flux", "trimmed edge", "flagged cadence", "short segment dropped",
      "event with data", "event without data", "segment edge", "BLS box",
      "odd", "even", "flipped"),
    col = c("grey35", "darkorange", "purple", "grey50", "red3", "blue3",
            "grey60", "red3", "royalblue3", "forestgreen", "darkorchid4"),
    pch = c(16, 16, NA, NA, 25, 6, NA, NA, NA, NA, NA),
    lty = c(NA, NA, 1, 1, NA, NA, 3, 1, 1, 1, 1),
    pt.bg = c(NA, NA, NA, NA, "red3", NA, NA, NA, NA, NA, NA), ncol = 6
  )
  invisible(file)
}

# Zoom figure: one panel per predicted event (events with data first, at most
# `max_panels`), each answering whether that event is a dip on clean data.
inspect_plot_events <- function(inp, prep, flagged, file, max_panels = 24L) {
  sig <- inp$signal
  D <- sig$duration
  b <- prep$binned
  ev <- inp$events
  ev <- ev[order(is.na(ev$n_in) | ev$n_in == 0, ev$time), , drop = FALSE]
  n_all <- nrow(ev)
  ev <- utils::head(ev, max_panels)
  half <- max(4 * D, 0.3)
  ph_all <- fold_phase(b$time, sig$period, sig$t0)
  ref <- stats::median(b$flux[abs(ph_all) >= D / 2])
  ncol <- 4L
  nrow <- max(1L, ceiling(nrow(ev) / ncol))

  grDevices::pdf(file, width = 14, height = max(5, 3 * nrow + 1.5))
  on.exit(grDevices::dev.off(), add = TRUE)
  graphics::par(mfrow = c(nrow, ncol), oma = c(3, 0, 3, 0), mar = c(4.2, 4.2, 2.6, 0.6))
  head_txt <- sprintf(
    "TIC %.0f: each predicted event (period %.4f d, box %.3f d). Does every event show a dip on clean data? %s EXPLORATORY",
    sig$tic_id, sig$period, D,
    if (n_all > nrow(ev)) sprintf("First %d of %d events, those with data first.", nrow(ev), n_all) else "")
  for (i in seq_len(nrow(ev))) {
    tc <- ev$time[i]
    w <- abs(b$time - tc) <= half
    r <- prep$raw[abs(prep$raw$time - tc) <= half, , drop = FALSE]
    yl <- inspect_ylim(c(r$flux, b$flux[w]), c(ref - sig$depth, ref))
    graphics::plot(NA, xlim = tc + c(-half, half), ylim = yl,
                   xlab = "time (BTJD, days)", ylab = "relative flux")
    graphics::rect(tc - D / 2, yl[1], tc + D / 2, yl[2],
                   col = grDevices::adjustcolor("red3", 0.12), border = NA)
    if (nrow(r) > 0L) {
      graphics::points(r$time, r$flux, pch = 16, cex = 0.25,
                       col = ifelse(r$trimmed, "darkorange", "grey70"))
    }
    if (any(w)) {
      graphics::points(b$time[w], b$flux[w], pch = 16, cex = 0.6)
    }
    graphics::segments(tc - D / 2, ref - sig$depth, tc + D / 2, ref - sig$depth,
                       col = "red3", lwd = 2)
    graphics::abline(h = ref, col = "grey60", lty = 3)
    edges <- c(prep$bounds$start, prep$bounds$end)
    edges <- edges[abs(edges - tc) <= half]
    if (length(edges) > 0L) graphics::abline(v = edges, col = "grey40", lty = 3)
    fl <- flagged[abs(flagged - tc) <= half]
    if (length(fl) > 0L) {
      graphics::segments(fl, yl[1], fl, yl[1] + 0.05 * diff(yl),
                         col = grDevices::adjustcolor("purple", 0.4))
    }
    n_in <- ev$n_in[i]
    graphics::title(main = sprintf("t=%.2f  %s", tc,
                                   if (is.na(n_in) || n_in == 0) "no data in box" else
                                     sprintf("%d bins, depth %.0f ppm, SNR %.1f", n_in,
                                             ev$depth[i] * 1e6, ev$snr[i])),
                    adj = 0, cex.main = 0.8, font.main = 1)
  }
  graphics::mtext(head_txt, outer = TRUE, line = 1, cex = 0.9, font = 2)
  inspect_figure_legend(
    c("binned (10 min)", "cadence", "trimmed cadence", "BLS box", "segment edge",
      "flagged cadence"),
    col = c("black", "grey70", "darkorange", "red3", "grey40", "purple"),
    pch = c(16, 16, 16, NA, NA, NA), lty = c(NA, NA, NA, 1, 3, 1)
  )
  invisible(file)
}

# Turn a one-page PDF into a PNG with pdftoppm (poppler) or, failing that,
# sips. Returns the PNG path; aborts when neither tool exists or it fails.
inspect_pdf_to_png <- function(pdf, png, dpi = 100) {
  if (!file.exists(pdf)) {
    cli::cli_abort(c("x" = "PDF not found: {.path {pdf}}.",
                     "i" = "The figure function must write it before conversion."))
  }
  ppm <- Sys.which("pdftoppm")
  sips <- Sys.which("sips")
  if (nzchar(ppm)) {
    status <- system2(ppm, c("-png", "-singlefile", "-r", dpi, shQuote(pdf),
                             shQuote(sub("\\.png$", "", png))))
  } else if (nzchar(sips)) {
    status <- system2(sips, c("-s", "format", "png", shQuote(pdf), "--out",
                              shQuote(png)), stdout = FALSE)
  } else {
    cli::cli_abort(c(
      "x" = "No PDF-to-PNG converter found.",
      "i" = "Install poppler (pdftoppm) or use macOS sips; the Nix R has no png device."
    ))
  }
  if (!identical(as.integer(status), 0L) || !file.exists(png)) {
    cli::cli_abort(c(
      "x" = "PDF-to-PNG conversion failed for {.path {pdf}}.",
      "i" = "Exit status {status}."
    ))
  }
  png
}
