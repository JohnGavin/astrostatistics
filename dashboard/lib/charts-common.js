// Shared by the chart modules: the data each page reads (tables, light curves), the chart
// helpers (size, margins, legend, ticks, number formats) and the figures that more than one
// page draws (the folded light curve, the SNR strip, the single-transit events).

import { el, gl, fmt, loadTable, readStar } from "./dash.js";
import { median, normalise, fold, binMeans, toPpm, jitter } from "./astro.js";

// The noise cutoffs come from the `threshold` table by metric name; the
// percentage shown is derived from the same constant (one home).
const CUT = { key: "flipped_q99", pct: 99 };
const CUT_HI = { key: "flipped_q99_9", pct: 99.9 };
const CUT_LO = { key: "flipped_q95", pct: 95 };
const MAX_POINTS = 5000;      // marks drawn per light-curve chart
const TABLE_ROWS = 500;       // rows listed in a "show as a table" fallback

// ---- shared data access -------------------------------------------------------------
const stars = () => loadTable("stars");
const signals = () => loadTable("signals");
const thresholds = async () => Object.fromEntries((await loadTable("threshold")).map((r) => [r.metric, r.value]));

async function starRow(tic) {
  const row = (await stars()).find((r) => r.tic_id === tic);
  if (!row) throw new Error(`TIC ${tic} is not in the sampled stars of this sector`);
  return row;
}
async function signalsOf(tic) {
  return (await signals()).filter((r) => r.tic_id === tic).sort((a, b) => a.rank - b.rank);
}
const lcCache = new Map();
function lightCurve(tic) {
  if (!lcCache.has(tic)) {
    const p = starRow(tic).then(readStar).then((lc) => {
      const mid = median(lc.flux);
      const dt = median(Array.from(lc.time.slice(1), (t, i) => t - lc.time[i]));
      return { time: lc.time, flux: normalise(lc.flux), median: mid, cadenceSeconds: dt * 86400, note: lc.note ?? null };
    });
    p.catch(() => lcCache.delete(tic));
    lcCache.set(tic, p);
  }
  return lcCache.get(tic);
}

// ---- chart helpers -------------------------------------------------------------------
const plotWidth = () => Math.max(300, Math.min(980, document.documentElement.clientWidth - 90));
// Text drawn in a chart is the --fs-chart token (dashboard.css: at least 16 px, and it
// follows the text-size buttons). Axis margins are in units of that size, so larger
// axis labels are not clipped.
const chartPx = () => {
  const probe = document.createElement("span");
  probe.style.cssText = "position:absolute;visibility:hidden;font-size:var(--fs-chart)";
  document.body.append(probe);
  const px = parseFloat(getComputedStyle(probe).fontSize);
  probe.remove();
  return px;
};
const MARGIN_LEFT_EM = 5, MARGIN_BOTTOM_EM = 3.7;   // room for tick labels and the axis label, in chart-text sizes
const baseOpts = () => {
  const px = chartPx();
  return { width: plotWidth(), style: { background: "transparent", fontSize: "var(--fs-chart)" }, marginLeft: Math.round(MARGIN_LEFT_EM * px), marginBottom: Math.round(MARGIN_BOTTOM_EM * px) };
};
// A backend may say how its light curves differ from the full-resolution ones.
const lcNote = (lc) => (lc.note ? ` ${lc.note}` : "");
// Plot accepts one class name per mark; the .s-* (filled) and .l-* (line) classes are in dashboard.css.
const cls = (name) => ({ className: name });
const swatch = (shape, klass) => {
  const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
  svg.setAttribute("width", "14"); svg.setAttribute("height", "14"); svg.setAttribute("viewBox", "0 0 14 14");
  svg.setAttribute("aria-hidden", "true"); svg.setAttribute("class", klass);
  const s = shape === "triangle"
    ? document.createElementNS("http://www.w3.org/2000/svg", "path")
    : document.createElementNS("http://www.w3.org/2000/svg", "circle");
  if (shape === "triangle") s.setAttribute("d", "M7 2 L12 12 L2 12 Z");
  else { s.setAttribute("cx", "7"); s.setAttribute("cy", "7"); s.setAttribute("r", "4.5"); }
  svg.append(s);
  return svg;
};
// Legend on top, no title: [[shape, class, text, term?], ...]
// A legend entry may carry a glossary term (4th item): its text then links to the entry.
const legend = (items) => el("div", { class: "chips" }, items.map(([shape, klass, text, term]) =>
  el("span", { class: "chip" }, swatch(shape, klass), term ? gl(term, text) : text)));

// Major gridlines only: log axes get one tick per 1-2-5 step, not one per integer.
const logTicks = (lo, hi) => [1, 2, 3, 5].flatMap((m) => [0.1, 1, 10, 100, 1000].map((d) => m * d)).filter((t) => t >= lo && t <= hi).sort((a, b) => a - b);
// A column head or chip label that holds two glossary terms (see glParts in dash.js).
const DEPTH_PPM = [{ term: "depth", text: "Depth" }, " ", { term: "ppm", text: "ppm" }];
const f1 = (x) => (Number.isFinite(x) ? x.toFixed(1) : "n/a");
const ppm = (x) => (Number.isFinite(x) ? Math.round(toPpm(x)) : null);

// Folded light curve at a signal's period: points, odd and even binned lines.
function foldedFigure(Plot, lc, sig, halfWindowDays) {
  const f = fold(lc.time, lc.flux, sig.period, sig.t0, halfWindowDays);
  const hrs = f.phase.map((p) => p * 24);
  const lim = halfWindowDays * 24;
  const pts = hrs.map((x, i) => ({ x, y: f.flux[i] }));
  const nb = 60;
  const bins = (par) => binMeans(hrs.filter((_, i) => f.parity[i] === par), f.flux.filter((_, i) => f.parity[i] === par), -lim, lim, nb);
  const odd = bins(1), even = bins(0);
  const inTransit = sig.duration * 24 / 2;
  const figure = Plot.plot({
    ...baseOpts(), height: 360,
    x: { label: "Hours from mid-transit →", domain: [-lim, lim], grid: true },
    y: { label: "↑ Relative flux (÷ median, unitless)", grid: true },
    marks: [
      Plot.dot(pts, { x: "x", y: "y", r: 1.2, fillOpacity: 0.28, ...cls("s-muted") }),
      Plot.ruleX([-inTransit, inTransit], cls("s-rule")),
      Plot.line(odd, { x: "x", y: "y", strokeWidth: 2, ...cls("l-primary") }),
      Plot.line(even, { x: "x", y: "y", strokeWidth: 2, ...cls("l-secondary") }),
      Plot.dot(odd, { x: "x", y: "y", r: 2.5, ...cls("s-primary") }),
      Plot.dot(even, { x: "x", y: "y", r: 2.5, symbol: "triangle", ...cls("s-secondary") }),
    ],
  });
  const rows = [...odd.map((b) => ({ parity: "odd", hours: b.x, rel_flux: b.y, n: b.n })), ...even.map((b) => ({ parity: "even", hours: b.x, rel_flux: b.y, n: b.n }))];
  return { figure: el("div", {}, legend([["circle", "s-primary", "odd transits (binned)", "odd-even-test"], ["triangle", "s-secondary", "even transits (binned)", "odd-even-test"], ["circle", "s-muted", "single cadences", "cadence"]]), figure), n: pts.length, rows };
}

const foldTable = (rows) => ({ columns: [
  { key: "parity", label: "Epoch", term: "epoch-t0" }, { key: "hours", label: "Hours", term: "phase-fold", num: true, fmt: fmt.fixed(2) },
  { key: "rel_flux", label: "Relative flux", term: "flux", num: true, fmt: fmt.fixed(5) }, { key: "n", label: "n", num: true, fmt: fmt.int }], rows, maxRows: TABLE_ROWS });

const halfWindow = (sig) => Math.min(sig.period / 2, Math.max(5 * sig.duration, 0.25));

// One signal's SNR (a large dot) against the strongest peak of every inverted
// light curve in the sample (grey) and the percentile lines of those peaks.
// Shared by the Signal and Positive control pages.
function snrStrip(Plot, st, th, snr, above) {
  const flipped = st.filter((r) => r.search_status === "ok" && Number.isFinite(r.flipped_best_snr)).map((r, i) => ({ snr: r.flipped_best_snr, j: jitter(i) }));
  const rules = [CUT_LO, CUT, CUT_HI].filter((c) => Number.isFinite(th[c.key])).map((c) => ({ x: th[c.key], label: `${c.pct}%` }));
  const allSnr = [...flipped.map((d) => d.snr), snr, ...rules.map((r) => r.x)];
  const snrDomain = [Math.min(...allSnr) * 0.9, Math.max(...allSnr) * 1.1];
  const figure = Plot.plot({
    ...baseOpts(), height: 240,
    x: { type: "log", domain: snrDomain, ticks: logTicks(snrDomain[0], snrDomain[1]), label: "Signal-to-noise ratio (SNR) →", grid: true },
    y: { axis: null, domain: [-1, 1] },
    marks: [
      Plot.dot(flipped, { x: "snr", y: (d) => d.j, r: 2, fillOpacity: 0.4, ...cls("s-muted") }),
      Plot.ruleX(rules, { x: "x", ...cls("s-rule") }),
      Plot.text(rules, { x: "x", y: () => 0.95, text: "label", dx: 4, textAnchor: "start", ...cls("s-label") }),
      Plot.dot([{ snr }], { x: "snr", y: () => 0, r: 7, ...cls(above ? "s-accent" : "s-primary") }),
    ],
  });
  return { figure, nFlipped: flipped.length };
}

// Single transits over time. `ev` rows: time, snr, depth_ppm, n_in (and epoch);
// rows with `flag` true are drawn in the accent colour.
function eventsFigure(Plot, ev) {
  const plain = ev.filter((e) => !e.flag), flagged = ev.filter((e) => e.flag);
  return Plot.plot({
    ...baseOpts(), height: 300,
    x: { label: "Time of the transit (days, BTJD) →", grid: true, tickFormat: "d" },
    y: { label: "↑ SNR of the single transit", grid: true },
    marks: [Plot.dot(plain, { x: "time", y: "snr", r: 4, ...cls("s-primary") }),
      Plot.dot(flagged, { x: "time", y: "snr", r: 5, symbol: "triangle", ...cls("s-accent") }),
      Plot.tip(ev, Plot.pointer({ x: "time", y: "snr", title: (d) => `${d.time.toFixed(3)} d\n${d.depth_ppm} ppm, ${d.n_in} points` }))],
  });
}

export {
  CUT, CUT_HI, CUT_LO, MAX_POINTS, TABLE_ROWS, stars, signals, thresholds, starRow, signalsOf, lightCurve,
  plotWidth, chartPx, baseOpts, lcNote, cls, legend, logTicks, DEPTH_PPM, f1, ppm, foldedFigure, foldTable,
  halfWindow, snrStrip, eventsFigure,
};
