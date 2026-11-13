// The Signal page: the fold, odd against even, the SNR against noise, the single transits and the page's headline.

import { el, gl, fmt, getPlot, loadTable, chips, singleSlider, links, glParts } from "./dash.js";
import { epochOf, signalSummary } from "./astro.js";
import {
  CUT, TABLE_ROWS, stars, thresholds, signalsOf, lightCurve, baseOpts, cls, legend, DEPTH_PPM, f1, ppm,
  foldedFigure, foldTable, snrStrip, eventsFigure,
} from "./charts-common.js";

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

// ---- hero chips ----------------------------------------------------------------------------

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

export { renderSignalFold, renderOddEven, renderSignalSnr, renderSignalEvents, signalChips };
