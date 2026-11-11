// Charts and page assembly. dashboard/catalogue.csv says which charts exist,
// on which page and under which tab; REGISTRY below holds one renderer per
// chart_name (tests/testthat/test-dashboard-catalogue.R keeps the two equal).
// A renderer returns {figure, caption, table, openTable}; chartPanel() in
// dash.js wraps it with the question as title and the "Show as a table
// instead" fallback built from the same rows.
//
// Prose rule: every number in a question or caption is computed here and
// interpolated with ${...}; none is typed (R/dashboard_checks.R enforces it).

import {
  el, gl, fmt, getPlot, loadTable, prefetch, markReady, readStar, sectorTimeRange, loadCatalogue,
  tabset, dataTable, chips, rangeSlider, singleSlider, showWhile, errorBox, loading, sector,
  links, pageParams, glParts,
} from "./dash.js";
import {
  median, normalise, thin, sliceRange, fold, binMeans, parityDepth, histogram,
  wilson, parseId, toPpm, jitter, epochOf, WILSON_PCT, BTJD_OFFSET, controlLimits, nTestsStatus, signalSummary,
} from "./astro.js";
import { peakMarks, peakSummary, BAR_WIDTH, LABEL_MIN_SHARE, LABEL_MIN_WIDTH_PX, NOTE_SHARE } from "./peaks.js";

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

// ---- the stars table (sector page) ---------------------------------------------------
function sparkline(snrs, lo, hi) {
  const ns = "http://www.w3.org/2000/svg";
  const svg = document.createElementNS(ns, "svg");
  svg.setAttribute("class", "spark"); svg.setAttribute("width", "54"); svg.setAttribute("height", "18");
  svg.setAttribute("role", "img");
  const t = document.createElementNS(ns, "title");
  t.textContent = `SNR of the top signals: ${snrs.map((s) => s.toFixed(1)).join(", ")}`;
  svg.append(t);
  const y = (s) => 16 - 14 * ((Math.log(s) - Math.log(lo)) / (Math.log(hi) - Math.log(lo)));
  snrs.forEach((s, k) => {
    const c = document.createElementNS(ns, "circle");
    c.setAttribute("cx", String(8 + k * 19)); c.setAttribute("cy", String(y(s))); c.setAttribute("r", "2.6");
    svg.append(c);
  });
  return svg;
}

async function renderStarsTable() {
  const [st, sg, th] = await Promise.all([stars(), signals(), thresholds()]);
  const cut = th[CUT.key];
  const snrByTic = new Map();
  for (const s of sg) {
    if (!snrByTic.has(s.tic_id)) snrByTic.set(s.tic_id, []);
    snrByTic.get(s.tic_id)[s.rank - 1] = s.snr;
  }
  const allSnr = sg.map((s) => s.snr).filter(Number.isFinite);
  const lo = Math.min(...allSnr), hi = Math.max(...allSnr);
  const rows = st.map((r) => ({ ...r, above: Number.isFinite(r.best_snr) && r.best_snr > cut, spark: snrByTic.get(r.tic_id) }));
  const cols = [
    { key: "tic_id", label: "TIC", term: "tic", num: true, title: "TESS Input Catalog identifier: the star's id", cell: (r) => el("a", { href: links.star(r.tic_id) }, fmt.id(r.tic_id)) },
    { key: "tessmag", label: "Tmag", term: "apparent-magnitude", num: true, title: "TESS magnitude: brightness in the TESS band (smaller is brighter)", fmt: fmt.fixed(2) },
    { key: "teff", label: "Teff K", term: "teff", num: true, title: "Effective temperature in kelvin", fmt: fmt.int },
    { key: "camera", label: "Cam", term: "tess", num: true, title: "TESS camera", fmt: fmt.int },
    { key: "noise_ppm", label: "Noise ppm", term: "ppm", num: true, title: "Scatter of the binned light curve in parts per million", fmt: fmt.int },
    { key: "best_snr", label: "Best SNR", term: "snr", num: true, title: "Signal-to-noise ratio of the strongest signal found", fmt: fmt.fixed(1) },
    { key: "flipped_best_snr", label: "Flipped SNR", term: "flipped-light-curve", num: true, title: "Strongest peak found in the same star's inverted light curve, where any dip is noise", fmt: fmt.fixed(1) },
    { key: "spark", label: "Top signals", term: "peak-rank", sortValue: (r) => (r.spark ? r.spark[0] : null), title: "SNR of the star's top signals, left to right by rank", cell: (r) => (r.spark ? sparkline(r.spark.filter(Number.isFinite), lo, hi) : "") },
    { key: "n_signals", label: "Signals", term: "peak-rank", num: true, fmt: fmt.int },
    { key: "flag", label: "Flag", term: "noise-cutoff", sortValue: (r) => (r.above ? 1 : 0),
      cell: (r) => (r.above ? el("span", { class: "badge", title: "Strongest signal is above the noise cutoff" }, "above cutoff")
        : r.search_status !== "ok" ? el("span", { class: "badge muted", title: "No usable rows, so the star was not searched" }, "not searched") : "") },
  ];
  const nSearched = st.filter((r) => r.search_status === "ok").length;
  return {
    figure: dataTable(cols, rows, { sortKey: "best_snr", sortDir: "desc", filter: true, label: "stars" }),
    caption: el("span", {}, `One row per sampled star (n = ${fmt.int(st.length)}; ${fmt.int(nSearched)} searched). Method: a `, gl("bls", "box least squares (BLS)"),
      ` search for repeating dips, top peaks per star; the `, gl("noise-cutoff", "cutoff"), ` is the ${CUT.pct}th `, gl("percentile", "percentile"),
      ` of the strongest peak in each `, gl("flipped-light-curve", "inverted light curve"),
      `. Caveat: the signals are unvetted search peaks, not planet detections. Click a `, gl("tic", "TIC"), ` id to open the star.`),
    table: null,
  };
}

async function renderSnrDots() {
  const [Plot, st, th] = await Promise.all([getPlot(), stars(), thresholds()]);
  const ok = st.filter((r) => r.search_status === "ok" && Number.isFinite(r.best_snr) && Number.isFinite(r.flipped_best_snr));
  const cutY = th[CUT.key];
  const above = ok.filter((r) => r.best_snr > cutY), rest = ok.filter((r) => !(r.best_snr > cutY));
  const rules = [CUT_LO, CUT, CUT_HI].filter((c) => Number.isFinite(th[c.key])).map((c) => ({ y: th[c.key], label: `${c.pct}% of flipped peaks` }));
  const lo = Math.min(...ok.map((r) => Math.min(r.best_snr, r.flipped_best_snr))) * 0.9;
  const hi = Math.max(...ok.map((r) => Math.max(r.best_snr, r.flipped_best_snr))) * 1.1;
  const tipText = (d) => `TIC ${d.tic_id}\nreal ${d.best_snr.toFixed(1)}, flipped ${d.flipped_best_snr.toFixed(1)}`;
  const figure = Plot.plot({
    ...baseOpts(), height: 460,
    x: { type: "log", domain: [lo, hi], ticks: logTicks(lo, hi), label: "Strongest peak in the flipped curve (SNR) →", grid: true },
    y: { type: "log", domain: [lo, hi], ticks: logTicks(lo, hi), label: "↑ Strongest peak in the real curve (SNR)", grid: true },
    marks: [
      Plot.line([[lo, lo], [hi, hi]], cls("l-muted")),
      Plot.ruleY(rules, { y: "y", ...cls("s-rule") }),
      Plot.text(rules, { y: "y", text: "label", frameAnchor: "left", dy: -6, dx: 6, ...cls("s-label") }),
      Plot.dot(rest, { x: "flipped_best_snr", y: "best_snr", r: 2.6, fillOpacity: 0.55, href: (d) => links.star(d.tic_id), ...cls("s-primary") }),
      Plot.dot(above, { x: "flipped_best_snr", y: "best_snr", r: 4.5, href: (d) => links.star(d.tic_id), ...cls("s-accent") }),
      Plot.tip(ok, Plot.pointer({ x: "flipped_best_snr", y: "best_snr", title: tipText })),
    ],
  });
  return {
    figure: el("div", {}, legend([["circle", "s-accent", `above the ${CUT.pct}% cutoff`, "noise-cutoff"], ["circle", "s-primary", "below it"]]), figure),
    caption: el("span", {}, `n = ${fmt.int(ok.length)} searched stars. Each dot is one star: its strongest peak in the real `, gl("light-curve", "light curve"),
      ` (up) against its strongest peak after `, gl("flipped-light-curve", "inverting the light curve"), ` (right), where any dip is noise. Dashed lines are `,
      gl("percentile", "percentiles"), ` of the flipped peaks; the diagonal is equal strength. `,
      el("strong", {}, `${fmt.int(above.length)} stars sit above the ${CUT.pct}% line`), `, about ${fmt.int(Math.round(ok.length * (1 - CUT.pct / 100)))} are expected by chance. Click a dot to open the star.`),
    table: { columns: [
      { key: "tic_id", label: "TIC", term: "tic", num: true, fmt: fmt.id },
      { key: "best_snr", label: "Real SNR", term: "snr", num: true, fmt: fmt.fixed(1) },
      { key: "flipped_best_snr", label: "Flipped SNR", term: "flipped-light-curve", num: true, fmt: fmt.fixed(1) }], rows: ok, sortKey: "best_snr", sortDir: "desc", filter: true, maxRows: TABLE_ROWS },
  };
}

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

// ---- signal page ------------------------------------------------------------------------
async function signalOf(ctx) {
  const sig = (await signalsOf(ctx.tic)).find((s) => s.rank === ctx.rank);
  if (!sig) throw new Error(`star ${ctx.tic} has no signal of rank ${ctx.rank}`);
  return sig;
}

async function renderSignalFold(ctx) {
  const [Plot, lc, sig] = await Promise.all([getPlot(), lightCurve(ctx.tic), signalOf(ctx)]);
  const maxH = (sig.period / 2) * 24;
  const lowH = Math.min(1, maxH);
  const startAt = Math.min(maxH, Math.max(6 * sig.duration * 24, 3));
  const slider = singleSlider({ lo: lowH, hi: maxH, step: 0.25, value: Math.max(lowH, startAt), label: "Window half-width", unit: " h" });
  const host = el("div"), cap = el("span");
  let rows = [];
  const draw = () => {
    const hw = slider.get() / 24;
    const f = foldedFigure(Plot, lc, sig, hw);
    host.replaceChildren(f.figure);
    rows = f.rows;
    cap.replaceChildren(`n = ${fmt.int(f.n)} cadences within ${(hw * 24).toFixed(1)} h of mid-transit, from ${fmt.int(lc.time.length)} in the sector. Method: folded in this browser at period ${sig.period.toFixed(4)} d and mid-transit ${sig.t0.toFixed(3)} d; the window slider zooms the horizontal axis; lines are bin means of the odd and even epochs. Caveat: a period that is twice or half the true one folds to a similar shape.`);
  };
  slider.onChange(() => requestAnimationFrame(draw));
  draw();
  // the table lists the bins of the window the page opens with
  return { figure: el("div", {}, slider.node, host), caption: cap, table: foldTable(rows) };
}

async function eventsOf(ctx, sig) {
  return (await loadTable("events")).filter((e) => e.tic_id === ctx.tic && e.rank === ctx.rank)
    .map((e) => ({ ...e, depth_ppm: ppm(e.depth), epoch: epochOf(e.time, sig.period, sig.t0), parity: Math.abs(epochOf(e.time, sig.period, sig.t0)) % 2 ? "odd" : "even" }));
}

async function renderOddEven(ctx) {
  const [Plot, sig] = await Promise.all([getPlot(), signalOf(ctx)]);
  const ev = await eventsOf(ctx, sig);
  const odd = ev.filter((e) => e.parity === "odd"), even = ev.filter((e) => e.parity === "even");
  const figure = Plot.plot({
    ...baseOpts(), height: 340,
    x: { label: "Transit number (epoch) →", grid: true, ticks: [...new Set(ev.map((e) => e.epoch))], tickFormat: "d" },
    y: { label: "↑ Depth of the single transit (ppm)", grid: true },
    marks: [
      Plot.ruleY([ppm(sig.depth_odd)].filter(Number.isFinite), cls("s-primary")),
      Plot.ruleY([ppm(sig.depth_even)].filter(Number.isFinite), cls("s-secondary")),
      Plot.dot(odd, { x: "epoch", y: "depth_ppm", r: 4, ...cls("s-primary") }),
      Plot.dot(even, { x: "epoch", y: "depth_ppm", r: 4, symbol: "triangle", ...cls("s-secondary") }),
      Plot.tip(ev, Plot.pointer({ x: "epoch", y: "depth_ppm", title: (d) => `epoch ${d.epoch} (${d.parity})\n${d.depth_ppm} ppm, SNR ${f1(d.snr)}` })),
    ],
  });
  const z = sig.odd_even_sigma;
  return {
    figure: el("div", {}, legend([["circle", "s-primary", "odd epochs (line: mean depth)", "odd-even-test"], ["triangle", "s-secondary", "even epochs (line: mean depth)", "odd-even-test"]]), figure),
    caption: el("span", {}, `n = ${fmt.int(ev.length)} single `, gl("transit", "transits"), ` (${fmt.int(odd.length)} `, gl("odd-even-test", "odd"), `, ${fmt.int(even.length)} even). Mean `,
      gl("depth", "depth"), `: odd ${fmt.int(ppm(sig.depth_odd))} ppm, even ${fmt.int(ppm(sig.depth_even))} ppm; difference ${Number.isFinite(z) ? z.toFixed(2) + " standard errors" : "not available (one parity has no transit)"}. Method: each event is one transit window of this signal. Caveat: with few events per parity the difference is noisy.`),
    table: { columns: [{ key: "epoch", label: "Epoch", term: "epoch-t0", num: true, fmt: fmt.int }, { key: "parity", label: "Parity", term: "odd-even-test" }, { key: "depth_ppm", label: "Depth ppm", parts: DEPTH_PPM, num: true, fmt: fmt.int }, { key: "snr", label: "SNR", term: "snr", num: true, fmt: fmt.fixed(1) }], rows: ev, sortKey: "epoch", maxRows: TABLE_ROWS },
  };
}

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

async function renderSignalSnr(ctx) {
  const [Plot, st, th, sig] = await Promise.all([getPlot(), stars(), thresholds(), signalOf(ctx)]);
  const above = sig.snr > th[CUT.key];
  const { figure, nFlipped } = snrStrip(Plot, st, th, sig.snr, above);
  return {
    figure: el("div", {}, legend([["circle", "s-muted", "strongest peak in each flipped curve", "flipped-light-curve"], ["circle", above ? "s-accent" : "s-primary", "this signal"]]), figure),
    caption: el("span", {}, `This signal: `, gl("snr", "SNR"), ` ${sig.snr.toFixed(1)}. Grey: the strongest peak found in each of ${fmt.int(nFlipped)} `, gl("flipped-light-curve", "inverted light curves"),
      `, so any peak there is noise. Lines mark `, gl("percentile", "percentiles"), ` of those peaks. `,
      el("strong", {}, above ? `Above the ${CUT.pct}% line.` : `Not above the ${CUT.pct}% line.`), ` Caveat: the `, gl("noise-cutoff", "cutoff"),
      ` compares only each star's strongest peak, so a lower-ranked signal of the same star is judged more leniently.`),
    table: { columns: [{ key: "metric", label: "Metric" }, { key: "value", label: "Value", num: true, fmt: fmt.fixed(2) }],
      rows: [{ metric: "this signal SNR", value: sig.snr }, ...Object.entries(th).filter(([k]) => k.startsWith("flipped_")).map(([metric, value]) => ({ metric, value }))] },
  };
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

async function renderSignalEvents(ctx) {
  const [Plot, sig] = await Promise.all([getPlot(), signalOf(ctx)]);
  const ev = await eventsOf(ctx, sig);
  return {
    figure: eventsFigure(Plot, ev),
    caption: el("span", {}, `n = ${fmt.int(ev.length)} single `, gl("transit", "transits"), ` at `, gl("period", "period"), ` ${sig.period.toFixed(4)} d. Method: each event is the flux inside one predicted transit window. Caveat: an event with few points in transit has a noisy `,
      gl("snr", "SNR"), `.`),
    table: { columns: [{ key: "time", label: "Time d", term: "epoch-t0", num: true, fmt: fmt.plain(3) }, { key: "epoch", label: "Epoch", term: "epoch-t0", num: true, fmt: fmt.int }, { key: "depth_ppm", label: "Depth ppm", parts: DEPTH_PPM, num: true, fmt: fmt.int }, { key: "n_in", label: "Points in transit", term: "transit", num: true, fmt: fmt.int }, { key: "snr", label: "SNR", term: "snr", num: true, fmt: fmt.fixed(1) }], rows: ev, sortKey: "time", maxRows: TABLE_ROWS },
    openTable: true,
  };
}

// ---- positive control (plans/0011) -------------------------------------------------------------
// The control star's row of the controls table: ?tic= when the address names
// one, else the first control star. The claims in it come from the pipeline's
// claims file; the verdict was computed by the pipeline, not here.
async function controlRow(ctx) {
  const rows = await loadTable("controls");
  const want = ctx.tic;
  const row = want === null ? rows[0] : rows.find((r) => r.tic_id === want);
  if (!row) throw new Error(want === null ? "the controls table has no rows" : `TIC ${want} is not a control star`);
  return row;
}
const controlLc = new Map();
function controlLightCurve(tic) {
  if (!controlLc.has(tic)) {
    const p = loadTable("control_cadences").then((rows) => {
      const mine = rows.filter((r) => r.tic_id === tic).sort((a, b) => a.time - b.time);
      if (mine.length === 0) throw new Error(`no light curve for control star ${tic}`);
      return { time: Float64Array.from(mine, (r) => r.time), flux: Float64Array.from(mine, (r) => r.flux) };
    });
    p.catch(() => controlLc.delete(tic));
    controlLc.set(tic, p);
  }
  return controlLc.get(tic);
}
const reportedSignal = (row) => ({ rank: row.reported_rank, period: row.period, t0: row.t0, duration: row.duration, snr: row.snr });
const pm = (x, e, d) => (Number.isFinite(x) ? `${x.toFixed(d)}${Number.isFinite(e) ? ` ± ${e.toFixed(d)}` : ""}` : "n/a");
const verdictBadge = (v) => el("span", { class: v === "RECOVERED" || v === "CONSISTENT" ? "badge" : "badge muted" }, v);

async function renderControlVerdict(ctx) {
  const [row, sigs] = await Promise.all([controlRow(ctx), loadTable("control_signals")]);
  const mine = sigs.filter((s) => s.tic_id === row.tic_id).sort((a, b) => a.rank - b.rank);
  const exact = row.match_factor === 1;
  const where = exact ? "at the claimed period" : String(row.match_factor) + " times the claimed period";
  const found = row.matched_rank === null || row.matched_rank === undefined
    ? "no top signal matches"
    : `rank ${row.matched_rank} of ${mine.length}, ${where}`;
  const rows = [
    { what: "Verdict", term: "positive-control", claim: "a dip that repeats", ours: el("span", {}, verdictBadge(row.verdict), ` ${row.verdict_reason}`) },
    { what: "Period, days", term: "period", claim: fmt.fixed(2)(row.claimed_period_days), ours: Number.isFinite(row.period) ? `${row.period.toFixed(4)} (${found})` : "n/a" },
    { what: "Planet radius, Earth radii", term: "formula-radius-from-depth", claim: fmt.fixed(1)(row.claimed_radius_earth), ours: el("span", {}, `${pm(row.implied_radius_earth, row.implied_radius_err, 2)} `, verdictBadge(row.radius_verdict), ` ${row.radius_reason}`) },
    { what: "Number of tests the article reports", term: "pre-registration", claim: "not shown", ours: el("span", {}, verdictBadge(nTestsStatus(row).verdict), ` ${nTestsStatus(row).reason}`) },
    { what: "Depth, ppm", term: "depth", claim: "not stated", ours: `${fmt.int(ppm(row.depth))} ± ${fmt.int(ppm(row.depth_err))}` },
    { what: "Duration, hours", term: "duration", claim: "not stated", ours: Number.isFinite(row.duration) ? (row.duration * 24).toFixed(1) : "n/a" },
    { what: "SNR against the noise cutoff", term: "noise-cutoff", claim: "not applicable", ours: `${f1(row.snr)} against ${f1(row.cutoff_snr)} (${row.cutoff_metric}): ${row.above_cutoff ? "above" : "below"}` },
    { what: "Transits", term: "events-with-data", claim: "not stated", ours: `${fmt.int(row.n_events_with_data)} of ${fmt.int(row.n_events_predicted)} predicted have data; ${fmt.int(row.n_events_near_edge)} nearer a segment edge than one duration` },
    { what: "Stellar radius, solar radii", term: "solar-radius", claim: "not stated", ours: `${pm(row.tic_rad, row.tic_e_rad, 3)} (TESS Input Catalog, ${row.tic_status})` },
  ];
  const cols = [
    { key: "what", label: "Quantity", cell: (r) => (r.term ? gl(r.term, r.what) : r.what), sortValue: (r) => r.what },
    { key: "claim", label: "Article" },
    { key: "ours", label: "Our pipeline", cell: (r) => r.ours, sortValue: (r) => String(r.ours.textContent ?? r.ours) },
  ];
  const limits = el("div", { class: "prose" },
    el("h4", {}, "What this check does not cover"),
    el("ul", {}, controlLimits(row).map((t) => el("li", {}, t))));
  return {
    figure: el("div", {}, dataTable(cols, rows, {}), limits),
    caption: el("span", {}, gl("tic", "TIC"), ` ${fmt.id(row.tic_id)}, `, gl("sector", "sector"), ` ${row.sector}, not in the random sample. Method: the star's light curve went through the same download, quality mask, normalisation, `,
      gl("segment-edge-trim", "edge trim"), ` and `, gl("bls", "BLS (box least squares)"), ` search as the sample; a top signal counts when its `, gl("period", "period"),
      ` is within ${row.period_tolerance * 100}% of the claimed period or of its half or double. The article's values were read on ${row.date_read} from `,
      el("a", { href: row.source_url }, "the article"), `. Caveat: matching a period is not vetting the signal; the radius uses the TIC stellar radius with no correction for light from neighbours.`),
    table: { columns: [
      { key: "rank", label: "Rank", term: "peak-rank", num: true, fmt: fmt.int },
      { key: "period", label: "Period d", term: "period", num: true, fmt: fmt.fixed(4) },
      { key: "duration", label: "Duration h", term: "duration", num: true, cell: (r) => (r.duration * 24).toFixed(1), sortValue: (r) => r.duration },
      { key: "depth", label: "Depth ppm", parts: DEPTH_PPM, num: true, cell: (r) => fmt.int(ppm(r.depth)), sortValue: (r) => r.depth },
      { key: "snr", label: "SNR", term: "snr", num: true, fmt: fmt.fixed(1) },
      { key: "odd_even_sigma", label: "Odd-even σ", term: "odd-even-test", num: true, fmt: fmt.fixed(2) }], rows: mine, sortKey: "rank" },
  };
}

async function renderControlFold(ctx) {
  const [Plot, row] = await Promise.all([getPlot(), controlRow(ctx)]);
  if (!Number.isFinite(row.period)) throw new Error(`no signal to fold: ${row.verdict_reason}`);
  const lc = await controlLightCurve(row.tic_id);
  const sig = reportedSignal(row);
  const f = foldedFigure(Plot, lc, sig, halfWindow(sig));
  return {
    figure: f.figure,
    caption: el("span", {}, `Signal ${sig.rank}: `, gl("period", "period"), ` ${sig.period.toFixed(4)} d, `, gl("epoch-t0", "mid-transit"), ` ${sig.t0.toFixed(3)} d, box duration ${(sig.duration * 24).toFixed(1)} h, `,
      gl("snr", "SNR"), ` ${sig.snr.toFixed(1)}. n = ${fmt.int(f.n)} `, gl("cadence", "cadences"), ` within ${(halfWindow(sig) * 24).toFixed(1)} h of mid-transit, from ${fmt.int(lc.time.length)}. Method: the light curve the search used (each `,
      gl("segment", "segment"), ` divided by its own median, segment edges `, gl("segment-edge-trim", "trimmed"), `) `, gl("phase-fold", "folded"),
      ` in this browser at the pipeline's period; lines are bin means of `, gl("odd-even-test", "odd and even transits"), `. Caveat: a period twice or half the true one folds to a similar shape.`),
    table: foldTable(f.rows),
  };
}

async function renderControlEvents(ctx) {
  const [Plot, row, all] = await Promise.all([getPlot(), controlRow(ctx), loadTable("control_events")]);
  const ev = all.filter((e) => e.tic_id === row.tic_id && e.n_in > 0)
    .map((e) => ({ ...e, depth_ppm: ppm(e.depth), epoch: epochOf(e.time, row.period, row.t0), flag: e.near_edge === true }));
  const gaps = all.filter((e) => e.tic_id === row.tic_id && !(e.n_in > 0)).length;
  return {
    figure: el("div", {}, legend([["circle", "s-primary", "single transit", "transit"], ["triangle", "s-accent", "nearer a segment edge than one transit duration", "segment-edge-trim"]]), eventsFigure(Plot, ev)),
    caption: el("span", {}, `n = ${fmt.int(ev.length)} single `, gl("transit", "transits"), ` `, gl("events-with-data", "with data"), ` at `, gl("period", "period"),
      ` ${row.period.toFixed(4)} d; ${fmt.int(gaps)} more fall in gaps between `, gl("segment", "segments"), `. The nearest to a segment edge is ${f1(row.min_edge_distance_days * 24)} h from it. Method: each event is the flux inside one predicted transit window of the binned light curve. Caveat: one transit has a low `,
      gl("snr", "SNR"), ` on its own; the signal is the sum of them.`),
    table: { columns: [{ key: "time", label: "Time d", term: "epoch-t0", num: true, fmt: fmt.plain(3) }, { key: "epoch", label: "Epoch", term: "epoch-t0", num: true, fmt: fmt.int }, { key: "depth_ppm", label: "Depth ppm", parts: DEPTH_PPM, num: true, fmt: fmt.int }, { key: "n_in", label: "Points in transit", term: "transit", num: true, fmt: fmt.int }, { key: "snr", label: "SNR", term: "snr", num: true, fmt: fmt.fixed(1) }, { key: "edge_distance_days", label: "Edge distance d", term: "segment-edge-trim", num: true, fmt: fmt.fixed(2) }], rows: ev, sortKey: "time", maxRows: TABLE_ROWS },
    openTable: true,
  };
}

async function renderControlSnr(ctx) {
  const [Plot, st, th, row] = await Promise.all([getPlot(), stars(), thresholds(), controlRow(ctx)]);
  const { figure, nFlipped } = snrStrip(Plot, st, th, row.snr, row.above_cutoff);
  return {
    figure: el("div", {}, legend([["circle", "s-muted", "strongest peak in each flipped curve of the sample", "flipped-light-curve"], ["circle", row.above_cutoff ? "s-accent" : "s-primary", "the control star's signal", "positive-control"]]), figure),
    caption: el("span", {}, `The `, gl("positive-control", "control"), ` star's signal: `, gl("snr", "SNR"), ` ${f1(row.snr)}. Grey: the strongest peak in each of ${fmt.int(nFlipped)} `,
      gl("flipped-light-curve", "inverted light curves"), ` of the random sample, so any peak there is noise; lines mark `, gl("percentile", "percentiles"), ` of those peaks. The `,
      gl("noise-cutoff", "cutoff"), ` (${row.cutoff_metric}) is ${f1(row.cutoff_snr)}. `,
      el("strong", {}, row.above_cutoff ? "Above the cutoff." : "Below the cutoff: a blind run of the sector would not flag this star."),
      ` The star's own inverted light curve peaks at SNR ${f1(row.flipped_best_snr)}. Caveat: the control is not part of the sample, so it does not move these percentiles.`),
    table: { columns: [{ key: "metric", label: "Metric" }, { key: "value", label: "Value", num: true, fmt: fmt.fixed(2) }],
      rows: [{ metric: "control signal SNR", value: row.snr }, { metric: "control star flipped SNR", value: row.flipped_best_snr }, ...Object.entries(th).filter(([k]) => k.startsWith("flipped_")).map(([metric, value]) => ({ metric, value }))] },
  };
}

// ---- calibration (internals) --------------------------------------------------------------
async function renderRecovery() {
  const [Plot, cal] = await Promise.all([getPlot(), loadTable("calibration")]);
  const inj = cal.filter((r) => r.kind === "injection_recovery");
  const depths = [...new Set(inj.map((r) => r.inj_depth))].sort((a, b) => a - b);
  const rows = depths.map((d) => {
    const g = inj.filter((r) => r.inj_depth === d);
    const k = g.filter((r) => r.recovered === true).length;
    return { depth_ppm: ppm(d), n: g.length, recovered: k, ...(({ p, lo, hi }) => ({ fraction: p, lo, hi }))(wilson(k, g.length)) };
  });
  const figure = Plot.plot({
    ...baseOpts(), height: 320,
    x: { type: "log", label: "Injected depth (ppm) →", grid: true, ticks: rows.map((r) => r.depth_ppm), tickFormat: "d" },
    y: { domain: [0, 1], label: "↑ Fraction recovered", grid: true },
    marks: [Plot.ruleX(rows, { x: "depth_ppm", y1: "lo", y2: "hi", strokeWidth: 2, ...cls("s-primary") }),
      Plot.dot(rows, { x: "depth_ppm", y: "fraction", r: 6, ...cls("s-primary") }),
      Plot.tip(rows, Plot.pointer({ x: "depth_ppm", y: "fraction", title: (d) => `${d.depth_ppm} ppm\n${d.recovered} of ${d.n} recovered` }))],
  });
  return {
    figure,
    caption: el("span", {}, `n = ${fmt.int(inj.length)} trials, ${fmt.int(inj.length / Math.max(1, depths.length))} per `, gl("depth", "depth"), `. Method: a box-shaped `, gl("transit", "transit"),
      ` of the stated depth is added to a real light curve and the search is run again (`, gl("injection-recovery", "injection-recovery"), `); recovered means the best period is within the stated tolerance of the injected one. Dots are the recovered fraction with a ${WILSON_PCT}% Wilson interval. Caveat: one injected period range and one duration, so this is a sensitivity sketch, not a full completeness map.`),
    table: { columns: [{ key: "depth_ppm", label: "Depth ppm", parts: DEPTH_PPM, num: true, fmt: fmt.int }, { key: "n", label: "Trials", term: "injection-recovery", num: true, fmt: fmt.int }, { key: "recovered", label: "Recovered", term: "injection-recovery", num: true, fmt: fmt.int }, { key: "fraction", label: "Fraction", term: "injection-recovery", num: true, fmt: fmt.fixed(2) }, { key: "lo", label: "Low", num: true, fmt: fmt.fixed(2) }, { key: "hi", label: "High", num: true, fmt: fmt.fixed(2) }], rows },
  };
}

async function renderNoise() {
  const [Plot, st, th] = await Promise.all([getPlot(), stars(), thresholds()]);
  const ok = st.filter((r) => r.search_status === "ok");
  const real = ok.map((r) => r.best_snr).filter(Number.isFinite), flip = ok.map((r) => r.flipped_best_snr).filter(Number.isFinite);
  const lo = Math.log10(Math.min(...real, ...flip)), hi = Math.log10(Math.max(...real, ...flip)) + 1e-9, nb = 24;
  const steps = (vals, label) => {
    const h = histogram(vals.map(Math.log10), lo, hi, nb);
    return h.flatMap((b) => [{ x: 10 ** b.x0, n: b.n, set: label }, { x: 10 ** b.x1, n: b.n, set: label }]);
  };
  const a = steps(flip, "flipped"), b = steps(real, "real");
  const figure = Plot.plot({
    ...baseOpts(), height: 340,
    x: { type: "log", domain: [10 ** lo, 10 ** hi], ticks: logTicks(10 ** lo, 10 ** hi), label: "Strongest peak per star (SNR) →", grid: true },
    y: { label: "↑ Stars per bin", grid: true },
    marks: [
      Plot.ruleX([th[CUT.key]].filter(Number.isFinite), cls("s-rule")),
      Plot.line(a, { x: "x", y: "n", strokeWidth: 2, ...cls("l-secondary") }),
      Plot.line(b, { x: "x", y: "n", strokeWidth: 2, ...cls("l-primary") }),
    ],
  });
  return {
    figure: el("div", {}, legend([["circle", "s-secondary", "flipped light curves (noise)", "flipped-light-curve"], ["circle", "s-primary", "real light curves", "light-curve"]]), figure),
    caption: el("span", {}, `n = ${fmt.int(ok.length)} searched stars, log-spaced bins. The search is run on each star's real `, gl("light-curve", "light curve"), ` and again on the `,
      gl("flipped-light-curve", "inverted one"), `; the second set shows how strong a peak noise alone produces. The dashed line is the ${CUT.pct}th `, gl("percentile", "percentile"),
      ` of the flipped peaks. Caveat: this noise floor is for this `, gl("sector", "sector"), ` and these search settings only.`),
    table: { columns: [{ key: "set", label: "Set" }, { key: "x", label: "SNR", term: "snr", num: true, fmt: fmt.fixed(1) }, { key: "n", label: "Stars", num: true, fmt: fmt.int }], rows: [...a, ...b] },
  };
}

// ---- predictions (plans/0026) --------------------------------------------------------------------
// The frozen forecast of a star's next transits, the backtest on a sector the method had not seen, and how
// each scored. Every number comes from the four tables of the project database (forecasts,
// forecast_components, observations, scores); the page types none. fact() marks a figure that the
// pipeline owns as <span data-fact="key">, so its one home stays the table it is read from.
const fact = (key, text) => el("span", { "data-fact": key }, text);
const SOURCE_LABEL = { ours: "our alias mixture", ours_naive: "naive forecast", prereg: "pre-registered" };
const SOURCE_COLOUR = { ours: "primary", ours_naive: "secondary", prereg: "accent" };
const SOURCE_TERM = { ours: "cycle-alias", ours_naive: "cycle-count", prereg: "pre-registration" };
const hours = (d) => (Number.isFinite(d) ? d * 24 : null);
const pct = (share) => fmt.int(share * 100);
const yesNo = (v) => (v === null || v === undefined ? "" : v ? "yes" : "no");

async function predictionData() {
  const [fc, comps, obs, sc] = await Promise.all([loadTable("forecasts"), loadTable("forecast_components"), loadTable("observations"), loadTable("scores")]);
  if (fc.length === 0) throw new Error("this snapshot holds no forecast: run the forecast_db target and rebuild the page");
  // the naive forecast's label is a setting (config.R forecast_naive_label); it travels with its rows
  const named = fc.find((r) => r.source === "ours_naive" && r.source_label);
  if (named) SOURCE_LABEL.ours_naive = named.source_label;
  const fwd = fc.filter((r) => r.example.endsWith("_forward")).sort((a, b) => a.cycle - b.cycle);
  const bt = fc.filter((r) => r.example.endsWith("_backtest"));
  if (fwd.length === 0) throw new Error("the forecasts table has no forward forecast");
  // the other signal's forward rows carry the forward example's name plus a suffix (R/forecast.R forecast_tables)
  const base = fwd[0].example;
  const other = fc.filter((r) => r.example.startsWith(`${base}_`));
  return { fc, comps, obs, sc, fwd, bt, other };
}

const bySource = (rows, source) => rows.filter((r) => r.source === source);

async function renderPredictionTable() {
  const { fwd, comps } = await predictionData();
  const detail = fwd.map((r) => ({ ...r, peaks: peakSummary(comps, r) }));
  const cycles = [...new Set(fwd.map((r) => r.cycle))].sort((a, b) => a - b);
  const rows = cycles.map((c) => {
    const mine = fwd.filter((r) => r.cycle === c);
    const ours = mine.find((r) => r.source === "ours"), naive = mine.find((r) => r.source === "ours_naive"), pre = mine.find((r) => r.source === "prereg");
    return {
      cycle: c, ours_utc: ours?.median_utc ?? "", ours_half_h: ours ? hours((ours.hi68 - ours.lo68) / 2) : null, n_alias: ours?.n_alias ?? null,
      naive_utc: naive?.median_utc ?? "", naive_half_h: naive ? hours((naive.hi68 - naive.lo68) / 2) : null,
      pre_utc: pre?.median_utc ?? "", gap_h: pre && ours ? hours(pre.median - ours.median) : null,
    };
  });
  const first = fwd[0], inner = pct(first.inner), outer = pct(first.outer);
  const ours = rows.map((r) => r.ours_half_h).filter(Number.isFinite), naive = rows.map((r) => r.naive_half_h).filter(Number.isFinite);
  const ratio = ours.length && naive.length ? median(ours) / median(naive) : null;
  const gaps = rows.map((r) => r.gap_h).filter(Number.isFinite);
  const medGap = gaps.length ? median(gaps) : null;
  return {
    figure: dataTable([
      { key: "cycle", label: "Cycle", term: "cycle-count", num: true, fmt: fmt.int },
      { key: "ours_utc", label: "Ours, UTC", term: "cycle-alias" },
      { key: "ours_half_h", label: `Ours ± ${inner}% h`, term: "predictive-interval", num: true, fmt: fmt.fixed(1) },
      { key: "n_alias", label: "Aliases kept", term: "cycle-alias", num: true, fmt: fmt.int },
      { key: "naive_utc", label: "Naive, UTC", term: "cycle-count" },
      { key: "naive_half_h", label: `Naive ± ${inner}% h`, term: "predictive-interval", num: true, fmt: fmt.fixed(2) },
      { key: "pre_utc", label: "Pre-registered, UTC", term: "pre-registration" },
      { key: "gap_h", label: "Pre-registered minus ours, h", term: "pre-registration", num: true, fmt: fmt.fixed(1) },
    ], rows, { sortKey: "cycle" }),
    caption: el("span", {}, `n = ${fmt.int(rows.length)} transits of signal ${first.signal} of `, gl("tic", "TIC"), ` ${fmt.id(first.star)} in `, gl("sector", "sector"), ` ${fmt.int(first.sector)}, frozen under `,
      gl("checksum", "checksum"), ` `, fact("frozen_sha256", String(first.frozen_sha256 ?? "").slice(0, 12)), `. Method: transit times from earlier sectors fit several `, gl("cycle-alias", "cycle-count aliases"),
      `; ours weights them by fit and gives the median and the central ${inner}% range of that mixture (the ${outer}% range is in the next tab), the naive forecast (${SOURCE_LABEL.ours_naive}) keeps the best alias alone, and the pre-registered times come from the published ephemeris. `,
      medGap === null ? null : `The pre-registered times fall a median ${fmt.fixed(1)(Math.abs(medGap))} h ${medGap >= 0 ? "later" : "earlier"} than ours. `,
      ratio === null ? null : `Our range is ${fmt.fixed(0)(ratio)} times the naive one, which ignores the rival aliases. `,
      `Caveat: the scale of the fit is ${first.scale_s === null ? "not stated" : fmt.fixed(2)(first.scale_s)}, so the fit is worse than its stated errors and the ranges are widened to match; the forecast stays unscored until the sector's data is public. Times are UTC, converted from `,
      gl("btjd", "BTJD"), ` without the barycentric correction.`),
    table: { columns: [
      { key: "cycle", label: "Cycle", term: "cycle-count", num: true, fmt: fmt.int },
      { key: "source", label: "Source", term: "cycle-alias", cell: (r) => SOURCE_LABEL[r.source] ?? r.source, sortValue: (r) => r.source },
      { key: "median_utc", label: "Median UTC", term: "btjd" },
      { key: "median", label: "Median BTJD", term: "btjd", num: true, fmt: fmt.fixed(4) },
      { key: "lo68", label: `Low ${inner}%`, term: "predictive-interval", num: true, fmt: fmt.fixed(4) },
      { key: "hi68", label: `High ${inner}%`, term: "predictive-interval", num: true, fmt: fmt.fixed(4) },
      { key: "lo95", label: `Low ${outer}%`, term: "predictive-interval", num: true, fmt: fmt.fixed(4) },
      { key: "hi95", label: `High ${outer}%`, term: "predictive-interval", num: true, fmt: fmt.fixed(4) },
      { key: "peaks", label: "Peaks: weight at mean UTC", term: "cycle-alias" }], rows: detail, sortKey: "cycle" },
  };
}

// One panel per transit. Our forecast is a mixture, so it is drawn as every component the weight cut keeps (a mark at its
// mean, a bar of one standard deviation each side, size and shade by weight), never as one interval; peaks.js turns the
// tables into the marks and holds no typed value.
const MARK_LABEL = { ours: "our peaks (size and shade: weight)", prereg: "pre-registered, with its stated error", exofop: "ExoFOP", observed: "observed" };
const MARK_COLOUR = { ours: "primary", prereg: "accent", exofop: "secondary", observed: "muted" };
const MARK_TERM = { ours: "cycle-alias", prereg: "pre-registration", exofop: "exofop", observed: "transit" };

// The x-axis title; on a narrow chart it is a line of the page under the figure (an in-chart title is cut off at the edges).
const X_TITLE = "Hours from our heaviest peak →";

async function renderPredictionIntervals() {
  const [Plot, { fwd, other, comps, obs }] = await Promise.all([getPlot(), predictionData()]);
  const { panels, marks } = peakMarks({ forecasts: [...fwd, ...other], components: comps, observations: obs });
  const drawn = marks.filter((m) => m.kind !== "note");
  const lanes = Object.keys(MARK_COLOUR).filter((k) => marks.some((m) => m.lane === k));
  const peaks = marks.filter((m) => m.kind === "peak");
  const narrow = plotWidth() < LABEL_MIN_WIDTH_PX;
  // a lane note ("no forecast of ours ...") is drawn in its lane on a wide chart; on a narrow one it would overprint the
  // row labels, so its text (from the table) is said once under the legend instead
  const noteTexts = [...new Set(marks.filter((m) => m.kind === "note").map((m) => m.text))];
  const noteSignals = [...new Set(marks.filter((m) => m.kind === "note").map((m) => m.signal))];
  const layers = [Plot.ruleX([0], cls("s-rule"))];
  for (const k of lanes) {
    const d = drawn.filter((m) => m.lane === k), c = MARK_COLOUR[k];
    layers.push(
      Plot.ruleY(d.filter((m) => Number.isFinite(m.lo) && Number.isFinite(m.hi)), { y: "lane", fy: "panel", x1: "lo", x2: "hi", strokeWidth: BAR_WIDTH, strokeLinecap: "butt", strokeOpacity: { value: "opacity", scale: null }, ...cls(`l-${c}`) }),
      Plot.dot(d, { y: "lane", fy: "panel", x: "x", r: { value: "radius", scale: null }, fillOpacity: { value: "opacity", scale: null }, symbol: k === "observed" ? "triangle" : "circle", ...cls(`s-${c}`) }));
  }
  layers.push(
    Plot.text(plotWidth() >= LABEL_MIN_WIDTH_PX ? peaks : [], { y: "lane", fy: "panel", x: "x", text: "label", dy: -16, ...cls("s-label") }),
    Plot.text(narrow ? [] : marks.filter((m) => m.kind === "note"), { y: "lane", fy: "panel", text: "text", frameAnchor: "left", dx: 6, lineWidth: Math.floor((plotWidth() / chartPx()) * NOTE_SHARE), ...cls("s-label") }),
    Plot.tip(drawn, Plot.pointer({ x: "x", y: "lane", fy: "panel", title: (d) => [
      `${MARK_LABEL[d.lane] ?? d.lane}, ${d.panel}`, `${d.mean_utc} UTC`, `BTJD ${fmt.fixed(4)(d.mean)}`,
      d.weight !== null && d.kind === "peak" ? `weight ${d.weight_text}` : null, Number.isFinite(d.sd_h) ? `one sd ${fmt.fixed(2)(d.sd_h)} h` : "no stated error",
      `${fmt.fixed(2)(d.x)} h from the reference`].filter(Boolean).join("\n") })));
  const figure = Plot.plot({
    ...baseOpts(), height: Math.max(340, 36 * lanes.length * panels.length + 90),
    x: { label: narrow ? null : X_TITLE, grid: true },
    y: { axis: null, domain: lanes },
    fy: { label: narrow ? null : "Signal and transit cycle ↓", domain: panels },
    marks: layers,
  });
  const nPanels = panels.length, cut = peaks.length ? fmt.fixed(3)(comps[0].weight_cut) : "n/a";
  const perPanel = peaks.length ? median(panels.map((p) => peaks.filter((m) => m.panel === p).length).filter((n) => n > 0)) : 0;
  const nOther = new Set(other.map((r) => r.cycle)).size;
  const rows = drawn.map((m) => ({ ...m, lane_label: MARK_LABEL[m.lane] ?? m.lane }));
  return {
    figure: el("div", {}, legend(lanes.map((k) => [k === "observed" ? "triangle" : "circle", `s-${MARK_COLOUR[k]}`, MARK_LABEL[k], MARK_TERM[k]])),
      narrow && noteTexts.length ? el("p", { class: "chart-note" }, `In the signal ${noteSignals.join(" and ")} panels, our row says: ${noteTexts.join("; ")}.`) : null, figure,
      narrow ? el("p", { class: "chart-note", style: "text-align:center" }, X_TITLE) : null),
    caption: el("span", {}, `n = ${fmt.int(nPanels)} transit panels (${fmt.int(nPanels - nOther)} of signal A, ${fmt.int(nOther)} of signal B), ${fmt.int(peaks.length)} peaks in all, a median of ${fmt.int(perPanel)} per panel. `,
      `Each peak is one `, gl("cycle-alias", "cycle-count alias"), ` of our forecast whose weight is at least ${cut}: the dot is its mean, the bar one `, gl("standard-deviation", "standard deviation"),
      ` each side, and its size and shade follow its weight (labelled when the weight is at least ${fmt.fixed(2)(LABEL_MIN_SHARE)}; the tooltip always gives it). The other rows are the pre-registered time with the error the record states, the `, gl("exofop", "ExoFOP"), ` time with its published error, and the observed time once it exists. `,
      `Method: every position is in hours from the mean of our heaviest peak in that panel (a signal B panel: from its pre-registered time, because we have no forecast of ours); hover a mark for its UTC time and `, gl("btjd", "BTJD"),
      `. Caveat: the peaks are rival cycle counts, so the forecast is not one interval; a time between two peaks has almost no probability under ours, and being near a peak says nothing until the sector's data is public.`),
    table: { columns: [
      { key: "panel", label: "Signal and cycle", term: "cycle-count", sortValue: (r) => r.panel },
      { key: "lane_label", label: "Row", term: "cycle-alias" },
      { key: "alias", label: "Alias", term: "cycle-alias", num: true, fmt: fmt.int },
      { key: "weight", label: "Weight", term: "cycle-alias", num: true, fmt: fmt.fixed(4) },
      { key: "mean_utc", label: "Mean UTC", term: "btjd" },
      { key: "mean", label: "Mean BTJD", term: "btjd", num: true, fmt: fmt.fixed(4) },
      { key: "x", label: "Mean h from reference", term: "btjd", num: true, fmt: fmt.fixed(2) },
      { key: "sd_h", label: "One sd h", term: "standard-deviation", num: true, fmt: fmt.fixed(2) }], rows, sortKey: "panel" },
  };
}

async function renderPredictionBacktest() {
  const [Plot, { obs, sc }] = await Promise.all([getPlot(), predictionData()]);
  if (sc.length === 0) throw new Error("the scores table is empty: no backtest was scored");
  const seen = new Map(obs.map((o) => [`${o.kind}:${o.cycle}`, o.t_obs_utc]));
  const rows = sc.map((r) => ({ ...r, cycle: String(r.cycle), observed_utc: seen.get(`${r.kind}:${r.cycle}`) ?? "" }))
    .sort((a, b) => Number(a.cycle) - Number(b.cycle));
  const lo = rows[0].pit_lo, hi = rows[0].pit_hi;
  const kinds = [["transit", "circle"], ["epoch", "triangle"]];
  const marks = [Plot.ruleX([lo, hi], cls("s-rule"))];
  for (const s of ["ours", "ours_naive"]) {
    for (const [kind, symbol] of kinds) {
      const d = rows.filter((r) => r.source === s && r.kind === kind && Number.isFinite(r.pit));
      if (d.length) marks.push(Plot.dot(d, { x: "pit", y: "cycle", symbol, r: 5, ...cls(`s-${SOURCE_COLOUR[s]}`) }));
    }
  }
  marks.push(Plot.tip(rows, Plot.pointer({ x: "pit", y: "cycle", title: (d) => `${SOURCE_LABEL[d.source] ?? d.source}\n${d.kind} ${d.cycle}\nCDF at observed time ${fmt.fixed(3)(d.pit)}` })));
  const cycles = [...new Set(rows.map((r) => r.cycle))];
  const figure = Plot.plot({
    ...baseOpts(), height: Math.max(320, 30 * cycles.length + 100),
    x: { domain: [0, 1], label: "CDF of the forecast at the observed time →", grid: true },
    y: { label: "↑ Transit cycle", domain: cycles },
    marks,
  });
  const epoch = rows.find((r) => r.source === "ours" && r.kind === "epoch");
  const nOurs = rows.filter((r) => r.source === "ours" && r.kind === "transit").length;
  return {
    figure: el("div", {}, legend([["circle", "s-primary", "ours: one transit", "cdf-at-obs"], ["triangle", "s-primary", "ours: the sector's epoch", "cdf-at-obs"],
      [ "circle", "s-secondary", `${SOURCE_LABEL.ours_naive}: one transit`, "cycle-count"], ["triangle", "s-secondary", `${SOURCE_LABEL.ours_naive}: the sector's epoch`, "cycle-count"]]), figure),
    caption: el("span", {}, `n = ${fmt.int(nOurs)} timed transits and one stacked epoch of the held-out `, gl("sector", "sector"), `. Method: the fit sees only the earlier sectors; each observed time is placed on the forecast's cumulative distribution (its `,
      gl("cdf-at-obs", "CDF at the observed time"), `), and the dashed lines are the limits ${fmt.fixed(3)(lo)} and ${fmt.fixed(3)(hi)}, fixed beforehand. `,
      epoch ? el("strong", {}, `Outcome on the epoch${epoch.post_hoc ? " (a rule set after this result was seen: post hoc)" : ""}: `, fact("backtest_outcome", epoch.outcome ?? "INDETERMINATE"), `. `) : null, epoch?.reason ? el("span", {}, fact("backtest_reason", epoch.reason), ` `) : null,
      `Caveat: one star gives few correlated values of the CDF at the observed time, so this tests the machinery and says nothing about calibration; a value near one half also comes from a forecast so wide that nothing could contradict it, which is why such a forecast is INDETERMINATE and is judged by its log score.`),
    table: { columns: [
      { key: "cycle", label: "Cycle", term: "cycle-count", num: true, fmt: fmt.int },
      { key: "source", label: "Source", term: "cycle-alias", cell: (r) => SOURCE_LABEL[r.source] ?? r.source, sortValue: (r) => r.source },
      { key: "kind", label: "Kind", term: "transit" },
      { key: "observed_utc", label: "Observed UTC", term: "btjd" },
      { key: "pit", label: "CDF at observed time", term: "cdf-at-obs", num: true, fmt: fmt.fixed(3) },
      { key: "abs_error", label: "Absolute error d", term: "predictive-interval", num: true, fmt: fmt.fixed(3) },
      { key: "log_score", label: "Log score", term: "predictive-interval", num: true, fmt: fmt.fixed(2) },
      { key: "inside_68", label: "Inside inner range", term: "predictive-interval", cell: (r) => yesNo(r.inside_68), sortValue: (r) => r.inside_68 },
      { key: "inside_95", label: "Inside outer range", term: "predictive-interval", cell: (r) => yesNo(r.inside_95), sortValue: (r) => r.inside_95 },
      { key: "outcome", label: "Outcome", term: "indeterminate" },
      { key: "reason", label: "Reason", term: "indeterminate" }], rows, sortKey: "cycle" },
    openTable: true,
  };
}

async function predictionChips() {
  const { fwd, bt, sc } = await predictionData();
  const first = fwd[0], ours = bySource(fwd, "ours")[0];
  const epoch = sc.find((r) => r.source === "ours" && r.kind === "epoch");
  return chips([
    { label: "star", term: "tic", value: fmt.id(first.star), hint: "TESS Input Catalog identifier" },
    { label: "forecast sector", term: "sector", value: fmt.int(first.sector), hint: "The sector whose transits are forecast" },
    { label: "transits forecast", term: "cycle-count", value: fmt.int(new Set(fwd.map((r) => r.cycle)).size), hint: "One per orbit counted from the last observed sector" },
    { label: "aliases kept", term: "cycle-alias", value: fmt.int(ours?.n_alias), hint: "Cycle counts that stay in the mixture after the weight cut" },
    { label: "frozen", term: "checksum", value: String(first.frozen_sha256 ?? "").slice(0, 12), hint: `Checksum of the frozen forecast file: ${first.frozen_sha256 ?? "n/a"}` },
    { label: epoch?.post_hoc ? "backtest outcome, post hoc" : "backtest outcome", term: "cdf-at-obs", value: epoch ? (epoch.outcome ?? "INDETERMINATE") : (bt.length ? "not scored" : "no backtest"), accent: epoch?.outcome === "PASS", hint: epoch?.reason ?? "The rule is fixed before the observations are seen" },
  ]);
}

// ---- registry and page assembly ---------------------------------------------------------
export const REGISTRY = {
  sector_stars_table: renderStarsTable,
  sector_snr_dots: renderSnrDots,
  star_lightcurve: renderLightCurve,
  star_folded: renderStarFold,
  star_signals: renderStarSignals,
  signal_folded: renderSignalFold,
  signal_odd_even: renderOddEven,
  signal_snr: renderSignalSnr,
  signal_events: renderSignalEvents,
  calibration_recovery: renderRecovery,
  calibration_noise: renderNoise,
  control_verdict: renderControlVerdict,
  control_folded: renderControlFold,
  control_events: renderControlEvents,
  control_snr: renderControlSnr,
  predictions_table: renderPredictionTable,
  predictions_intervals: renderPredictionIntervals,
  predictions_backtest: renderPredictionBacktest,
};

function notice(text, linkText, href) {
  return el("div", { class: "callout", role: "status" }, text, " ", linkText ? el("a", { href }, linkText) : null);
}

async function pageContext(page) {
  const q = pageParams();
  // the control page picks its star from the controls table (controlRow)
  if (page === "sector" || page === "calibration" || page === "predictions") return {};
  if (page === "control") return { tic: parseId(q.get("tic")) };   // no star named: the first control star
  const tic = parseId(q.get("tic"));
  if (tic === null) {
    const e = new Error(q.has("tic") ? "the star id in the address is not a plain integer" : "no star chosen: the address names no star");
    e.hint = true;
    throw e;
  }
  const rank = page === "signal" ? (parseId(q.get("rank")) ?? 1) : null;
  return { tic, rank };
}

// Tabs for a page: one per catalogue row; a row with repeats = "signal"
// becomes one tab per signal of the star.
async function specsFor(page, ctx, catalogue) {
  const rows = catalogue.filter((c) => c.page === page);
  const specs = [];
  for (const c of rows) {
    const render = REGISTRY[c.chart_name];
    if (!render) throw new Error(`catalogue chart ${c.chart_name} has no renderer`);
    const internal = c.internal === "yes";
    if (c.repeats === "signal") {
      for (const s of await signalsOf(ctx.tic)) {
        specs.push({ id: `${c.chart_name}-${s.rank}`, label: `${c.tab_label} ${s.rank}`, term: c.tab_term, question: c.title, internal, build: () => render(ctx, s.rank) });
      }
    } else {
      specs.push({ id: c.chart_name, label: c.tab_label, term: c.tab_term, question: c.title, internal, build: () => render(ctx) });
    }
  }
  return specs;
}

// ---- hero chips per page ------------------------------------------------------------------
async function sectorChips() {
  const [st, th] = await Promise.all([stars(), thresholds()]);
  return chips([
    { label: "sector", term: "sector", value: String(sector), hint: "TESS observing sector, taken from the dataset id" },
    { label: "stars sampled", term: "qlp", value: fmt.int(st.length), hint: "A random sample of the sector's QLP targets" },
    { label: "stars searched", term: "bls", value: fmt.int(st.filter((r) => r.search_status === "ok").length), hint: "Stars with usable rows; the rest were not searched" },
    { label: `signals above the flipped ${CUT.pct}% cutoff`, term: "noise-cutoff", value: fmt.int(th.n_real_above_flipped_q99), accent: true, hint: "Stars whose strongest signal beats the percentile of the strongest peaks found in inverted light curves" },
  ]);
}

// The "days of data" chip needs the footer of the 10-minute cadences (several
// round trips), so it is added last, once the page's first table is up.
async function addDaysChip(chipsHost) {
  const row = chipsHost.querySelector(".chips");
  if (!row) return;
  try {
    const range = await sectorTimeRange();
    row.append(chips([{ label: "days of data", term: "sector", value: (range.hi - range.lo).toFixed(1), hint: "First to last observation in the sector" }]).firstChild);
  } catch (err) {
    console.error(err);
    row.append(chips([{ label: "days of data", term: "sector", value: "n/a", hint: `Could not be read: ${err.message}` }]).firstChild);
  }
}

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

// The signal page's headline: the chips, then one plain sentence of what the signal
// shows, all from the signal's row and the star's other signals (nothing typed per
// star). Rank is shown as "1 of 3": a bare rank 1 says only that this is a star's
// strongest signal, which is true of every star's first card.
async function signalChips(ctx) {
  const [sig, all, th] = await Promise.all([signalOf(ctx), signalsOf(ctx.tic), thresholds()]);
  const summary = signalSummary({ rank: sig.rank, nSignals: all.length, period: sig.period, duration: sig.duration, depth: sig.depth,
    snr: sig.snr, oddEvenSigma: sig.odd_even_sigma, cutoff: th[CUT.key], cutoffPct: CUT.pct });
  return el("div", {}, chips([
    { label: "star", term: "tic", value: fmt.id(ctx.tic), href: links.star(ctx.tic), hint: "Open the star" },
    { label: "rank", term: "peak-rank", value: `${fmt.int(sig.rank)} of ${fmt.int(all.length)}`, hint: "Rank among this star's signals, strongest first" },
    { label: "period", term: "period", value: `${sig.period.toFixed(4)} d`, hint: `${(sig.period * 24).toFixed(2)} h` },
    { parts: [{ term: "depth", text: "depth" }, " ", { term: "ppm", text: "ppm" }], label: "depth ppm", value: fmt.int(ppm(sig.depth)), hint: `fraction ${sig.depth.toFixed(6)}` },
    { label: "duration h", term: "duration", value: (sig.duration * 24).toFixed(1) },
    { label: "SNR", term: "snr", value: sig.snr.toFixed(1), hint: "Signal-to-noise ratio" },
  ]), el("p", { class: "signal-summary" }, glParts(summary)));
}

async function controlChips(ctx) {
  const row = await controlRow(ctx);
  return chips([
    { label: "control star", term: "positive-control", value: fmt.id(row.tic_id), hint: "TESS Input Catalog identifier; not in the random sample" },
    { label: "verdict", term: "positive-control", value: row.verdict, accent: row.verdict === "RECOVERED", hint: row.verdict_reason },
    { label: "claimed period", term: "period", value: `${fmt.fixed(2)(row.claimed_period_days)} d`, hint: "From the article (typed by hand; one home in the pipeline's claims file)" },
    { label: "found period", term: "period", value: Number.isFinite(row.period) ? `${row.period.toFixed(4)} d` : "n/a", hint: `Signal of rank ${row.reported_rank}` },
    { label: `SNR, cutoff ${f1(row.cutoff_snr)}`, term: "snr", value: f1(row.snr), hint: `Signal-to-noise ratio against the sample's ${row.cutoff_metric}` },
    { label: "radius", term: "formula-radius-from-depth", value: row.radius_verdict, hint: row.radius_reason },
  ]);
}

const CHIPS = { sector: sectorChips, star: starChips, signal: signalChips, control: controlChips, predictions: predictionChips };
// Work that waits until the page's first chart is up (lowest priority).
const AFTER = { sector: addDaysChip };
// The small tables a page's first view needs; others are fetched when a tab opens.
const PAGE_TABLES = {
  sector: ["stars", "signals", "threshold"],
  star: ["stars", "signals"],
  signal: ["stars", "signals"],
  calibration: ["calibration"],
  control: ["controls", "control_signals"],
  predictions: ["forecasts", "forecast_components", "scores", "observations"],
};

// Mount a page: chips into `chipsHost` (if the page has them) and the page's
// tabset into `tabsHost`. Returns a promise that settles when the tabset is up.
export async function mountPage(page, tabsHost, chipsHost = null) {
  let ctx;
  try {
    ctx = await pageContext(page);
  } catch (err) {
    tabsHost.classList.remove("card");
    tabsHost.replaceChildren(err.hint
      ? notice(`${err.message}.`, "Pick a star on the Sector page.", links.page("sector"))
      : errorBox(err, "Cannot open this page"));
    return el("span", { hidden: true });
  }
  // Start every read this page needs at once: the database, the small tables
  // (whole-file fetches) and the catalogue. The light curve of a star page starts
  // as soon as the stars table can be queried. Chips and the first chart each
  // appear when their own data arrives; none waits for the other.
  prefetch(PAGE_TABLES[page] || []);
  if (page !== "sector") getPlot().catch(() => {});   // the first tab is a chart; the Sector's first tab is a table
  const catalogue = loadCatalogue();
  catalogue.catch(() => {});                         // the error is shown where the catalogue is awaited
  if (page === "star" || page === "signal") lightCurve(ctx.tic).catch(() => {});   // the error is shown by the chart
  if (chipsHost && CHIPS[page]) showWhile(chipsHost, "Loading the headline numbers...", () => CHIPS[page](ctx));
  tabsHost.replaceChildren(loading("Loading the chart list..."));
  try {
    const specs = await specsFor(page, ctx, await catalogue);
    if (specs.length === 0) throw new Error(`no charts are listed for the ${page} page`);
    tabset(tabsHost, specs, {
      storageKey: `astro-tab-${page}`,
      onFirst: (ok) => {
        markReady(ok);
        if (chipsHost && AFTER[page]) AFTER[page](chipsHost);
      },
    });
  } catch (err) {
    console.error(err);
    tabsHost.replaceChildren(errorBox(err, "Could not load"));
    markReady(false);
  }
  return el("span", { hidden: true });   // an OJS cell shows its value; a hidden node shows nothing
}
