// Pure helpers for the Predictions page's History tab (plans/0029-forecast-history.md). They read the rows of the exported
// tables forecast_history and forecasts and hold no typed number: the only constant is the unit (days to hours).
// No DOM and no network, so `node --test dashboard/tests/history.test.mjs` runs them.

export const HOURS_PER_DAY = 24;   // unit: days to hours

const runId = (r) => `${r.run_utc}|${r.run_key}`;
const byTime = (a, b) => (a.run_utc < b.run_utc ? -1 : a.run_utc > b.run_utc ? 1 : 0);

// The forecast of record, per cycle: the median of our forward forecast in the table `forecasts` (its rows carry the frozen
// file's hash). Throws when a cycle that the history records has none, which would draw a line against a made-up zero.
function frozenMedians(forecasts) {
  const out = new Map();
  for (const r of forecasts) {
    if (r.source === "ours" && typeof r.example === "string" && r.example.endsWith("_forward") && Number.isFinite(r.median) && !out.has(r.cycle)) out.set(r.cycle, r.median);
  }
  return out;
}

// One point per run and transit: our median minus the frozen median, in hours, against the run's time.
// Returns rows { run_id, run_utc, date, cycle, delta_h, changed, git_sha, git_dirty }, ordered by run time then cycle.
export function transitSeries(history, forecasts) {
  const frozen = frozenMedians(forecasts);
  const rows = history.filter((r) => r.row_type === "forecast" && r.source === "ours").sort(byTime);
  return rows.map((r) => {
    const f = frozen.get(r.cycle);
    if (f === undefined) throw new Error(`the forecasts table has no frozen median of ours for cycle ${r.cycle}, so the history cannot be drawn against the forecast of record`);
    if (!Number.isFinite(r.median_btjd)) throw new Error(`the history has no median for cycle ${r.cycle} in the run ${r.run_utc}`);
    return { run_id: runId(r), run_utc: r.run_utc, date: new Date(r.run_utc), cycle: r.cycle, delta_h: (r.median_btjd - f) * HOURS_PER_DAY,
      changed: r.changed ?? null, git_sha: r.git_sha ?? null, git_dirty: r.git_dirty ?? null };
  }).sort((a, b) => (a.run_utc < b.run_utc ? -1 : a.run_utc > b.run_utc ? 1 : a.cycle - b.cycle));
}

// The weight of each hypothesis (hyp) at each run, read from the lowest cycle of that run (the weights are the same in every
// cycle). Rows { run_id, run_utc, date, hyp, weight, cycle }.
export function hypothesisSeries(history) {
  const comps = history.filter((r) => r.row_type === "component" && r.source === "ours" && Number.isFinite(r.hyp) && Number.isFinite(r.weight));
  const lowest = new Map();
  for (const r of comps) {
    const id = runId(r);
    if (!lowest.has(id) || r.cycle < lowest.get(id)) lowest.set(id, r.cycle);
  }
  return comps.filter((r) => r.cycle === lowest.get(runId(r))).sort(byTime)
    .map((r) => ({ run_id: runId(r), run_utc: r.run_utc, date: new Date(r.run_utc), hyp: r.hyp, weight: r.weight, cycle: r.cycle }));
}

// One row per run, in time order: { run_id, run_utc, git_sha, git_dirty, changed }, and the figures of the caption.
export function runSummary(history) {
  const seen = new Map();
  for (const r of [...history].sort(byTime)) {
    const id = runId(r);
    if (!seen.has(id)) seen.set(id, { run_id: id, run_utc: r.run_utc, git_sha: r.git_sha ?? null, git_dirty: r.git_dirty ?? null, changed: r.changed ?? null });
  }
  const runs = [...seen.values()];
  return { runs, n: runs.length, first: runs.length ? runs[0].run_utc : null, latest: runs.length ? runs[runs.length - 1].run_utc : null,
    latestChanged: runs.length ? runs[runs.length - 1].changed : null };
}
