// The Calibration page (internals): injection-recovery and the noise distribution.

import { el, gl, fmt, getPlot, loadTable } from "./dash.js";
import { histogram, wilson, WILSON_PCT } from "./astro.js";
import { CUT, stars, thresholds, baseOpts, cls, legend, logTicks, DEPTH_PPM, ppm } from "./charts-common.js";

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

export { renderRecovery, renderNoise };
