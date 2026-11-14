// Run with: node --test dashboard/tests/history.test.mjs
// (tests/testthat/test-dashboard-history.R does it.) The History tab's helpers on rows whose answer is known by construction.
import test from "node:test";
import assert from "node:assert/strict";
import { transitSeries, hypothesisSeries, runSummary, HOURS_PER_DAY } from "../lib/history.js";

const forecasts = [
  { example: "s110_forward", source: "ours", cycle: 1, median: 4345.5 },
  { example: "s110_forward", source: "ours", cycle: 2, median: 4348.7 },
  { example: "s110_forward", source: "ours_naive", cycle: 1, median: 4345.4 },
  { example: "s110_forward_b", source: "ours", cycle: 1, median: 9999 },   // signal B: never the zero line of signal A
];
const row = (run, key, row_type, cycle, extra) => ({ run_utc: run, run_key: key, git_sha: "abc", git_dirty: false, changed: "first record",
  row_type, source: "ours", cycle, median_btjd: null, hyp: null, weight: null, ...extra });
const run1 = [
  row("2026-11-14T10:00:00Z", "k1", "forecast", 1, { median_btjd: 4345.5 }),
  row("2026-11-14T10:00:00Z", "k1", "forecast", 2, { median_btjd: 4348.7 }),
  row("2026-11-14T10:00:00Z", "k1", "component", 1, { hyp: 3, weight: 0.7 }),
  row("2026-11-14T10:00:00Z", "k1", "component", 1, { hyp: 5, weight: 0.3 }),
  row("2026-11-14T10:00:00Z", "k1", "component", 2, { hyp: 3, weight: 0.7 }),
];
const run2 = [
  row("2026-11-15T10:00:00Z", "k2", "forecast", 1, { median_btjd: 4345.5 + 1 / 24, changed: "settings" }),
  row("2026-11-15T10:00:00Z", "k2", "forecast", 2, { median_btjd: 4348.7 - 2 / 24, changed: "settings" }),
  row("2026-11-15T10:00:00Z", "k2", "component", 1, { hyp: 3, weight: 0.6, changed: "settings" }),
  row("2026-11-15T10:00:00Z", "k2", "component", 1, { hyp: 5, weight: 0.4, changed: "settings" }),
];

test("one run: a point per transit at 0 h from the forecast of record, no lines needed", () => {
  const s = transitSeries(run1, forecasts);
  assert.equal(s.length, 2);
  assert.deepEqual(s.map((p) => p.delta_h), [0, 0]);
  assert.deepEqual(s.map((p) => p.cycle), [1, 2]);
  const sum = runSummary(run1);
  assert.equal(sum.n, 1);
  assert.equal(sum.first, sum.latest);
  assert.equal(sum.latestChanged, "first record");
  assert.equal(hypothesisSeries(run1).length, 2);   // the lowest cycle's two hypotheses
});

test("two runs: the median minus the frozen median is in hours, per cycle, in run order; hypothesis weights follow the run", () => {
  const s = transitSeries([...run2, ...run1], forecasts);
  assert.deepEqual(s.map((p) => [p.run_utc.slice(0, 10), p.cycle]), [["2026-11-14", 1], ["2026-11-14", 2], ["2026-11-15", 1], ["2026-11-15", 2]]);
  assert.ok(Math.abs(s[2].delta_h - 1) < 1e-9);
  assert.ok(Math.abs(s[3].delta_h + 2) < 1e-9);
  assert.equal(s[2].date.getTime() - s[0].date.getTime(), 24 * 3600 * 1000);
  const h = hypothesisSeries([...run1, ...run2]);
  assert.deepEqual(h.map((p) => [p.run_utc.slice(0, 10), p.hyp, p.weight]), [["2026-11-14", 3, 0.7], ["2026-11-14", 5, 0.3], ["2026-11-15", 3, 0.6], ["2026-11-15", 5, 0.4]]);
  const sum = runSummary([...run2, ...run1]);
  assert.equal(sum.n, 2);
  assert.equal(sum.latest, "2026-11-15T10:00:00Z");
  assert.equal(sum.latestChanged, "settings");
  assert.equal(HOURS_PER_DAY, 24);
});

test("a revert is a run of its own: the same key twice, at two times, is two runs", () => {
  const back = run1.map((r) => ({ ...r, run_utc: "2026-11-16T10:00:00Z", changed: "settings" }));
  assert.equal(runSummary([...run1, ...run2, ...back]).n, 3);
});

test("a missing frozen median stops the helper instead of drawing against a made-up zero", () => {
  const noCycle2 = forecasts.filter((r) => !(r.source === "ours" && r.cycle === 2));
  assert.throws(() => transitSeries(run1, noCycle2), /no frozen median of ours for cycle 2/);
  assert.throws(() => transitSeries(run1, []), /no frozen median/);
  const noMedian = [{ ...run1[0], median_btjd: null }];
  assert.throws(() => transitSeries(noMedian, forecasts), /no median for cycle 1/);
});
