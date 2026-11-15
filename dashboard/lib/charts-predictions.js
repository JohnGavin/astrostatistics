// The Predictions page: the frozen forecast table, its peaks, the backtest and the page's chips.

import { el, gl, fmt, getPlot, loadTable, dataTable, chips } from "./dash.js";
import { median } from "./astro.js";
import { peakMarks, peakSummary, BAR_WIDTH, LABEL_MIN_SHARE, LABEL_MIN_WIDTH_PX, NOTE_SHARE } from "./peaks.js";
import { plotWidth, chartPx, baseOpts, cls, legend } from "./charts-common.js";
import { transitSeries, hypothesisSeries, runSummary } from "./history.js";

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
  const lo = rows[0].cdf_at_obs_lo, hi = rows[0].cdf_at_obs_hi;
  const kinds = [["transit", "circle"], ["epoch", "triangle"]];
  const marks = [Plot.ruleX([lo, hi], cls("s-rule"))];
  for (const s of ["ours", "ours_naive"]) {
    for (const [kind, symbol] of kinds) {
      const d = rows.filter((r) => r.source === s && r.kind === kind && Number.isFinite(r.cdf_at_obs));
      if (d.length) marks.push(Plot.dot(d, { x: "cdf_at_obs", y: "cycle", symbol, r: 5, ...cls(`s-${SOURCE_COLOUR[s]}`) }));
    }
  }
  marks.push(Plot.tip(rows, Plot.pointer({ x: "cdf_at_obs", y: "cycle", title: (d) => `${SOURCE_LABEL[d.source] ?? d.source}\n${d.kind} ${d.cycle}\nCDF at observed time ${fmt.fixed(3)(d.cdf_at_obs)}` })));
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
      { key: "cdf_at_obs", label: "CDF at observed time", term: "cdf-at-obs", num: true, fmt: fmt.fixed(3) },
      { key: "abs_error", label: "Absolute error d", term: "predictive-interval", num: true, fmt: fmt.fixed(3) },
      { key: "log_score", label: "Log score", term: "predictive-interval", num: true, fmt: fmt.fixed(2) },
      { key: "inside_68", label: "Inside inner range", term: "predictive-interval", cell: (r) => yesNo(r.inside_68), sortValue: (r) => r.inside_68 },
      { key: "inside_95", label: "Inside outer range", term: "predictive-interval", cell: (r) => yesNo(r.inside_95), sortValue: (r) => r.inside_95 },
      { key: "outcome", label: "Outcome", term: "indeterminate" },
      { key: "reason", label: "Reason", term: "indeterminate" }], rows, sortKey: "cycle" },
    openTable: true,
  };
}

// ---- the forecast history (plans/0029) ------------------------------------------------------------------------
// How our forecast of each transit moved from run to run, against the forecast of record (the frozen file, the zero line), and
// the weight of each cycle-count hypothesis. The rows are the table forecast_history; history.js holds the arithmetic.
const ONE_RUN_PAD_MS = 12 * 3600 * 1000;   // design: with one run the date axis spans a day around it, not a point
const dateOnly = (iso) => String(iso ?? "").slice(0, 10);

async function renderPredictionHistory() {
  const [Plot, { fc }, hist] = await Promise.all([getPlot(), predictionData(), loadTable("forecast_history")]);
  if (hist.length === 0) throw new Error("the forecast history is empty: run the pipeline so that the first run is recorded, then rebuild the page");
  const transits = transitSeries(hist, fc), weights = hypothesisSeries(hist), sum = runSummary(hist);
  const t0 = transits[0].date.getTime(), t1 = transits[transits.length - 1].date.getTime();
  const x = { type: "utc", label: "Run date →", grid: true, ...(sum.n === 1 ? { domain: [new Date(t0 - ONE_RUN_PAD_MS), new Date(t1 + ONE_RUN_PAD_MS)] } : {}) };
  const lastOf = (rows, key) => [...new Map(rows.map((r) => [r[key], r])).values()];
  const top = Plot.plot({
    ...baseOpts(), height: 320, x,
    y: { label: "↑ Our median minus the frozen median (h)", grid: true },
    marks: [
      Plot.ruleY([0], cls("s-rule")),
      Plot.line(transits, { x: "date", y: "delta_h", z: "cycle", strokeWidth: 1.5, ...cls("l-primary") }),
      Plot.dot(transits, { x: "date", y: "delta_h", r: 4, ...cls("s-primary") }),
      Plot.text(lastOf(transits, "cycle"), { x: "date", y: "delta_h", text: (d) => `cycle ${d.cycle}`, dx: 8, textAnchor: "start", ...cls("s-label") }),
      Plot.tip(transits, Plot.pointer({ x: "date", y: "delta_h", title: (d) => `cycle ${d.cycle}\n${d.run_utc}\n${fmt.fixed(3)(d.delta_h)} h from the frozen median\nchanged: ${d.changed ?? "n/a"}` })),
    ],
  });
  const low = Plot.plot({
    ...baseOpts(), height: 260, x,
    y: { label: "↑ Weight of each hypothesis", domain: [0, 1], grid: true },
    marks: [
      Plot.line(weights, { x: "date", y: "weight", z: "hyp", strokeWidth: 1.5, ...cls("l-secondary") }),
      Plot.dot(weights, { x: "date", y: "weight", r: 4, ...cls("s-secondary") }),
      Plot.text(lastOf(weights, "hyp"), { x: "date", y: "weight", text: (d) => `hypothesis ${d.hyp}`, dx: 8, textAnchor: "start", ...cls("s-label") }),
      Plot.tip(weights, Plot.pointer({ x: "date", y: "weight", title: (d) => `hypothesis ${d.hyp}\n${d.run_utc}\nweight ${fmt.fixed(3)(d.weight)}` })),
    ],
  });
  const cycles = new Set(transits.map((r) => r.cycle)).size;
  return {
    figure: el("div", {}, legend([["circle", "s-primary", "our median of one transit, from the frozen median", "forecast-history"], ["circle", "s-secondary", "weight of one cycle-count hypothesis", "cycle-alias"]]), top, low),
    caption: el("span", {}, `n = `, fact("history_runs", fmt.int(sum.n)),
      ...(sum.n === 1 ? [` run recorded so far, on `, fact("history_latest", dateOnly(sum.latest)), `, so each transit is a single point and there are no lines yet`]
        : [` runs recorded, from `, fact("history_first", dateOnly(sum.first)), ` to `, fact("history_latest", dateOnly(sum.latest))]),
      `, ${fmt.int(cycles)} transits. The `, gl("forecast-history", "forecast history"), ` keeps our recomputed forecast at the point in time of each run that changed it or anything it is made from. The zero line is the frozen forecast of record; a line moves when the code, the settings, the input data or the environment did (the tooltip names which). `,
      `Latest change: `, fact("history_changed", sum.latestChanged ?? "n/a"), `. Caveat: the history shows how the forecast moved, not whether it is calibrated; a move with changed "none" has a cause that is not recorded; the record starts at its first run (no earlier run is rebuilt).`),
    table: { columns: [
      { key: "run_utc", label: "Run (UTC)", term: "forecast-history" },
      { key: "git_sha", label: "Commit", term: "checksum" },
      { key: "git_dirty", label: "Uncommitted code", term: "forecast-history", cell: (r) => yesNo(r.git_dirty), sortValue: (r) => r.git_dirty },
      { key: "changed", label: "Changed", term: "forecast-history" }], rows: sum.runs, sortKey: "run_utc" },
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

export { renderPredictionTable, renderPredictionIntervals, renderPredictionBacktest, renderPredictionHistory, predictionChips };
