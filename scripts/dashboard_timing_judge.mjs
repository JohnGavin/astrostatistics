// The single home of the dashboard's loading-time limits and of the rule that
// judges a set of cold page loads against them. Pure (no browser, no network),
// so dashboard/tests/timing.test.mjs can show it passes, fails and refuses.
//
// A page's time is the median of its cold runs (one slow run on a shared network
// should not fail a page, and one lucky run should not pass it); the slowest run
// is reported too. Three outcomes, never two:
//   PASS           every page was measured and its median is within its limit
//   FAIL           a measured page's median is over its limit
//   INDETERMINATE  a page has no usable time (it never became ready, or it showed
//                  an error), so nothing can be said about it
// FAIL beats INDETERMINATE: a page that is already over its limit stays over it
// whatever the unmeasured pages do. The CLI maps the verdict to exit codes
// 0 / 1 / 3.

export const LIMITS = {
  sector: { limitMs: 5000, aimMs: 2500 },   // the stars table
  star: { limitMs: 2000 },                  // one star's light curve
  signal: { limitMs: 2000 },                // one signal's folded curve
};

export function median(xs) {
  if (xs.length === 0) return null;
  const s = xs.slice().sort((a, b) => a - b);
  const m = Math.floor(s.length / 2);
  return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2;
}

// pages: [{page, runs: [{ms, error}]}]; limits: {page: {limitMs, aimMs?}}.
// Returns {verdict, pages: [{page, n, usable, median_ms, max_ms, limit_ms, aim_ms,
// meets_aim, status, reason}]}.
export function judge(pages, limits = LIMITS) {
  const out = pages.map((p) => {
    const lim = limits[p.page];
    if (!lim) {
      return { page: p.page, n: p.runs.length, usable: 0, median_ms: null, max_ms: null, limit_ms: null, aim_ms: null, meets_aim: null, status: "INDETERMINATE", reason: `no limit is defined for page "${p.page}"` };
    }
    const good = p.runs.filter((r) => !r.error && Number.isFinite(r.ms));
    const bad = p.runs.filter((r) => r.error || !Number.isFinite(r.ms));
    const base = { page: p.page, n: p.runs.length, usable: good.length, limit_ms: lim.limitMs, aim_ms: lim.aimMs ?? null };
    if (good.length === 0 || bad.length > 0) {
      const why = bad.length > 0 ? bad[0].error || "no time was recorded" : "no runs";
      // a page with some good runs that are already over the limit is still a FAIL
      const med = median(good.map((r) => r.ms));
      if (good.length > 0 && med > lim.limitMs) {
        return { ...base, median_ms: med, max_ms: Math.max(...good.map((r) => r.ms)), meets_aim: lim.aimMs == null ? null : false, status: "FAIL", reason: `median ${Math.round(med)} ms is over ${lim.limitMs} ms (${bad.length} of ${p.runs.length} runs had no time: ${why})` };
      }
      return { ...base, median_ms: med, max_ms: good.length ? Math.max(...good.map((r) => r.ms)) : null, meets_aim: null, status: "INDETERMINATE", reason: `${bad.length} of ${p.runs.length} runs had no time: ${why}` };
    }
    const med = median(good.map((r) => r.ms));
    const max = Math.max(...good.map((r) => r.ms));
    const meetsAim = lim.aimMs == null ? null : med <= lim.aimMs;
    const pass = med <= lim.limitMs;
    return { ...base, median_ms: med, max_ms: max, meets_aim: meetsAim, status: pass ? "PASS" : "FAIL",
      reason: pass ? "within the limit" : `median ${Math.round(med)} ms is over ${lim.limitMs} ms` };
  });
  const verdict = out.length === 0 ? "INDETERMINATE"
    : out.some((p) => p.status === "FAIL") ? "FAIL"
    : out.some((p) => p.status === "INDETERMINATE") ? "INDETERMINATE" : "PASS";
  return { verdict, pages: out };
}

export const EXIT_CODE = { PASS: 0, FAIL: 1, INDETERMINATE: 3 };

// One text table of a judged result, for the terminal and the plan.
export function formatTable(judged, runsByPage) {
  const rows = [["page", "runs (ms)", "median", "slowest", "limit", "aim", "verdict"]];
  for (const p of judged.pages) {
    const runs = (runsByPage[p.page] || []).map((r) => (Number.isFinite(r.ms) ? String(Math.round(r.ms)) : "none")).join(", ");
    const aim = p.aim_ms == null ? "" : `${p.aim_ms}${p.meets_aim === null ? "" : p.meets_aim ? " met" : " missed"}`;
    rows.push([p.page, runs, p.median_ms == null ? "" : String(Math.round(p.median_ms)), p.max_ms == null ? "" : String(Math.round(p.max_ms)),
      p.limit_ms == null ? "" : String(p.limit_ms), aim, p.status]);
  }
  const w = rows[0].map((_, c) => Math.max(...rows.map((r) => r[c].length)));
  return rows.map((r) => r.map((cell, c) => cell.padEnd(w[c])).join("  ").trimEnd()).join("\n");
}
