// The Sector page: the stars table, the noise-cutoff dots and the page's chips.

import { el, gl, fmt, getPlot, sectorTimeRange, dataTable, chips, sector, links } from "./dash.js";
import {
  CUT, CUT_HI, CUT_LO, TABLE_ROWS, stars, signals, thresholds, baseOpts, cls, legend, logTicks,
} from "./charts-common.js";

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

// ---- hero chips ----------------------------------------------------------------------------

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

export { renderStarsTable, renderSnrDots, sectorChips, addDaysChip };
