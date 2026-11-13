// The Star page: the light curve, one fold per signal, the signals table and the page's chips.

import { el, gl, fmt, getPlot, dataTable, chips, rangeSlider, links } from "./dash.js";
import { thin, sliceRange, parityDepth, BTJD_OFFSET } from "./astro.js";
import {
  MAX_POINTS, TABLE_ROWS, starRow, signalsOf, lightCurve, baseOpts, lcNote, cls, DEPTH_PPM, ppm, foldedFigure,
  foldTable, halfWindow,
} from "./charts-common.js";

// ---- light curves ---------------------------------------------------------------------
async function renderLightCurve(ctx) {
  const [Plot, lc, row] = await Promise.all([getPlot(), lightCurve(ctx.tic), starRow(ctx.tic)]);
  const t0 = lc.time[0], t1 = lc.time[lc.time.length - 1];
  const slider = rangeSlider({ lo: t0, hi: t1, step: 0.1, label: "Days", unit: " d" });
  const host = el("div");
  const cap = el("span");
  // the table lists the whole sector; the slider changes the chart, not the table
  const tableRows = Array.from(lc.time, (time, i) => ({ time, rel_flux: lc.flux[i] }));
  function draw() {
    const [a, b] = slider.get();
    const r = sliceRange(lc.time, lc.flux, a, b);
    const th = thin(r.x, r.y, MAX_POINTS);
    const pts = th.x.map((x, i) => ({ x, y: th.y[i] }));
    host.replaceChildren(Plot.plot({
      ...baseOpts(), height: 340,
      x: { label: `Time (days, BTJD: Barycentric Julian Date minus ${BTJD_OFFSET}) →`, grid: true, tickFormat: "d" },
      y: { label: "↑ Relative flux (÷ median, unitless)", grid: true },
      marks: [Plot.dot(pts, { x: "x", y: "y", r: 1.3, fillOpacity: 0.6, ...cls("s-primary") }),
        Plot.tip(pts, Plot.pointer({ x: "x", y: "y" }))],
    }));
    cap.replaceChildren(`n = ${fmt.int(r.x.length)} `, gl("cadence", "cadences"), ` in the chosen days (${fmt.int(lc.time.length)} in the sector; one cadence is ${fmt.int(lc.cadenceSeconds)} s). ` +
      (th.binned ? `More than ${fmt.int(MAX_POINTS)} cadences are shown as ${fmt.int(th.x.length)} bin means. ` : "All cadences are drawn. ") +
      `Method: detrended `, gl("flux", "flux"), ` (DET_FLUX, the pipeline's own correction) divided by the star's median; cadences with a `, gl("quality-flags", "quality flag"),
      ` are already removed. Caveat: slow trends the pipeline did not remove can look like dips.${lcNote(lc)}`);
  }
  slider.onChange(() => requestAnimationFrame(draw));
  draw();
  return {
    figure: el("div", {}, slider.node, host),
    caption: cap,
    table: { columns: [{ key: "time", label: "Time d", term: "epoch-t0", num: true, fmt: fmt.plain(4) }, { key: "rel_flux", label: "Relative flux", term: "flux", num: true, fmt: fmt.fixed(5) }],
      rows: tableRows, maxRows: TABLE_ROWS },
  };
}

async function renderStarFold(ctx, rank) {
  const [Plot, lc, sigs] = await Promise.all([getPlot(), lightCurve(ctx.tic), signalsOf(ctx.tic)]);
  const sig = sigs.find((s) => s.rank === rank);
  if (!sig) throw new Error(`star ${ctx.tic} has no signal of rank ${rank}`);
  const f = foldedFigure(Plot, lc, sig, halfWindow(sig));
  const oddD = parityDepth(lc.time, lc.flux, sig.period, sig.t0, sig.duration, 1);
  const evenD = parityDepth(lc.time, lc.flux, sig.period, sig.t0, sig.duration, 0);
  return {
    figure: f.figure,
    caption: el("span", {}, `Signal ${sig.rank}: `, gl("period", "period"), ` ${sig.period.toFixed(4)} d (${(sig.period * 24).toFixed(2)} h), `, gl("epoch-t0", "mid-transit"),
      ` ${sig.t0.toFixed(3)} d, box `, gl("duration", "duration"), ` ${(sig.duration * 24).toFixed(1)} h, `, gl("snr", "SNR"), ` ${sig.snr.toFixed(1)}. n = ${fmt.int(f.n)} `,
      gl("cadence", "cadences"), ` within ${(halfWindow(sig) * 24).toFixed(1)} h of mid-transit. `,
      `Method: the light curve is `, gl("phase-fold", "folded"), ` in this browser at the `, gl("bls", "BLS (box least squares)"), ` period; lines are bin means. `,
      gl("depth", "Depth"), ` measured here: `, gl("odd-even-test", "odd"), ` ${fmt.int(ppm(oddD))} ppm, even ${fmt.int(ppm(evenD))} ppm. `,
      `Caveat: a dip that is deeper on odd than on even epochs suggests an `, gl("eclipsing-binary", "eclipsing binary"), `, not a planet.${lcNote(lc)} `, el("a", { href: links.signal(ctx.tic, sig.rank) }, "Open this signal")),
    table: foldTable(f.rows),
  };
}

async function renderStarSignals(ctx) {
  const sigs = await signalsOf(ctx.tic);
  const cols = [
    { key: "rank", label: "Rank", term: "peak-rank", num: true, fmt: fmt.int },
    { key: "period", label: "Period d", term: "period", num: true, title: "Days; hover a value for hours", cell: (r) => el("span", { title: `${(r.period * 24).toFixed(2)} h` }, r.period.toFixed(4)), sortValue: (r) => r.period },
    { key: "depth", label: "Depth ppm", parts: DEPTH_PPM, num: true, title: "Parts per million; hover a value for the fraction", cell: (r) => el("span", { title: `fraction ${r.depth.toFixed(6)}` }, fmt.int(ppm(r.depth))), sortValue: (r) => r.depth },
    { key: "duration", label: "Duration h", term: "duration", num: true, cell: (r) => (r.duration * 24).toFixed(1), sortValue: (r) => r.duration },
    { key: "snr", label: "SNR", term: "snr", num: true, fmt: fmt.fixed(1) },
    { key: "odd_even_sigma", label: "Odd-even σ", term: "odd-even-test", num: true, title: "Difference between odd and even depths, in standard errors", fmt: fmt.fixed(2) },
    { key: "open", label: "Open", sortValue: (r) => r.rank, cell: (r) => el("a", { href: links.signal(ctx.tic, r.rank) }, "signal") },
  ];
  return {
    figure: sigs.length ? dataTable(cols, sigs, { sortKey: "rank" }) : el("p", {}, "The search found no signals for this star."),
    caption: el("span", {}, `n = ${fmt.int(sigs.length)} signals for this star: the top peaks of the `, gl("bls", "BLS"), ` search, after masking each chosen `, gl("period", "period"),
      ` and its simple `, gl("harmonic-alias", "harmonics"), `. They are unvetted.`),
    table: null,
  };
}

// ---- hero chips ----------------------------------------------------------------------------

async function starChips(ctx) {
  const [r, sigs] = await Promise.all([starRow(ctx.tic), signalsOf(ctx.tic)]);
  const items = [
    { label: "TIC", term: "tic", value: fmt.id(r.tic_id), hint: "TESS Input Catalog identifier" },
    { label: "Tmag", term: "apparent-magnitude", value: Number.isFinite(r.tessmag) ? r.tessmag.toFixed(2) : "n/a", hint: "TESS magnitude (smaller is brighter)" },
    { label: "Teff K", term: "teff", value: Number.isFinite(r.teff) ? fmt.int(r.teff) : "n/a", hint: "Effective temperature" },
    { label: "camera", term: "tess", value: fmt.int(r.camera), hint: "TESS camera" },
    { label: "noise ppm", term: "ppm", value: Number.isFinite(r.noise_ppm) ? fmt.int(r.noise_ppm) : "n/a", hint: "Scatter of the binned light curve" },
  ];
  for (const s of sigs) {
    items.push({ label: `signal ${s.rank}, SNR ${s.snr.toFixed(1)}`, term: "peak-rank", value: `${s.period.toFixed(3)} d`, hint: `Period ${(s.period * 24).toFixed(2)} h; open the signal`, href: links.signal(ctx.tic, s.rank) });
  }
  return chips(items);
}

export { renderLightCurve, renderStarFold, renderStarSignals, starChips };
