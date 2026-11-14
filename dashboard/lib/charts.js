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
  el, getPlot, prefetch, markReady, loadCatalogue, tabset, showWhile, errorBox, loading, links, pageParams,
} from "./dash.js";
import { parseId } from "./astro.js";
import { signalsOf, lightCurve } from "./charts-common.js";
import { renderStarsTable, renderSnrDots, sectorChips, addDaysChip } from "./charts-sector.js";
import { renderLightCurve, renderStarFold, renderStarSignals, starChips } from "./charts-star.js";
import { renderSignalFold, renderOddEven, renderSignalSnr, renderSignalEvents, signalChips } from "./charts-signal.js";
import {
  renderControlVerdict, renderControlFold, renderControlEvents, renderControlSnr, controlChips,
} from "./charts-control.js";
import { renderRecovery, renderNoise } from "./charts-calibration.js";
import {
  renderPredictionTable, renderPredictionIntervals, renderPredictionBacktest, renderPredictionHistory, predictionChips,
} from "./charts-predictions.js";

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
  predictions_history: renderPredictionHistory,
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
  predictions: ["forecasts", "forecast_components", "scores", "observations", "forecast_history"],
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
