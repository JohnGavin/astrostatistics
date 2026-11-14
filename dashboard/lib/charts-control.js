// The Positive control page: the verdict table, fold, transits and SNR of the control star, and the page's chips.

import { el, gl, fmt, getPlot, loadTable, dataTable, chips } from "./dash.js";
import { epochOf, controlLimits, nTestsStatus } from "./astro.js";
import {
  TABLE_ROWS, stars, thresholds, legend, DEPTH_PPM, f1, ppm, foldedFigure, foldTable, halfWindow, snrStrip,
  eventsFigure,
} from "./charts-common.js";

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

// ---- hero chips ----------------------------------------------------------------------------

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

export { renderControlVerdict, renderControlFold, renderControlEvents, renderControlSnr, controlChips };
