// Run with: node --test dashboard/tests/peaks.test.mjs
// (tests/testthat/test-dashboard-peaks.R does it.) peakMarks() on tables whose answer is known by construction.
import test from "node:test";
import assert from "node:assert/strict";
import { peakMarks, keptComponents, weightLabel, peakSummary, HOURS_PER_DAY } from "../lib/peaks.js";

// One transit, cycle 7, of a four-peak mixture about half a day apart, plus the other rows of the page.
const comp = (source, alias, weight, mean, sd, extra = {}) =>
  ({ example: "ex_forward", source, cycle: 7, alias, weight, mean, sd, mean_utc: `utc-${source}-${alias}`, weight_cut: 0.001, ...extra });
const fc = (source, median, extra = {}) =>
  ({ example: "ex_forward", signal: "A", source, cycle: 7, median, median_utc: `utc-${source}`, ours_label: null, ...extra });
const tables = () => ({
  forecasts: [fc("ours", 105.2), fc("ours_naive", 105.1), fc("prereg", 105.5), fc("exofop", 105.6)],
  components: [
    comp("ours", 1, 0.5, 105.0, 0.03), comp("ours", 2, 0.3, 105.55, 0.03), comp("ours", 3, 0.15, 104.45, 0.03), comp("ours", 4, 0.05, 106.1, 0.03),
    comp("ours", 5, 0.0005, 103.9, 0.03),                       // below the cut: not drawn
    comp("prereg", 1, 1, 105.5, 0.003), comp("exofop", 1, 1, 105.6, 0.002),
  ],
  observations: [],
});

test("a four-peak forecast is drawn as four peaks, each at its own mean with its own weight", () => {
  const { marks } = peakMarks(tables());
  const ours = marks.filter((m) => m.lane === "ours");
  assert.equal(ours.length, 4);
  assert.ok(ours.every((m) => m.kind === "peak"));
  assert.deepEqual(ours.map((m) => m.weight), [0.5, 0.3, 0.15, 0.05]);
  assert.equal(new Set(ours.map((m) => m.x)).size, 4);               // four places, not one
  assert.ok(ours.every((m) => m.lo < m.x && m.x < m.hi));            // a bar around each, from the component's own sd
  assert.ok(!ours.some((m) => m.kind === "interval"));
});

test("a single-interval drawing of a multi-peak forecast would fail this test: one mark per kept component, no fewer", () => {
  const t = tables();
  const kept = keptComponents(t.components.filter((c) => c.source === "ours")).length;
  const { marks } = peakMarks(t);
  assert.equal(marks.filter((m) => m.lane === "ours" && m.kind === "peak").length, kept);
  assert.ok(kept > 1);
});

test("every number in a mark comes from the tables: moving the data moves the marks, and nothing else does", () => {
  const a = peakMarks(tables()).marks.filter((m) => m.lane === "ours");
  const t = tables();
  t.components = t.components.map((c) => ({ ...c, mean: c.mean + 0.25, sd: c.sd * 2, mean_utc: `moved-${c.mean_utc}` }));
  t.forecasts = t.forecasts.map((f) => ({ ...f, median: f.median + 0.25 }));
  const b = peakMarks(t).marks.filter((m) => m.lane === "ours");
  assert.deepEqual(b.map((m) => m.x), a.map((m) => m.x));            // the shift is common, so positions relative to the reference are unchanged
  assert.deepEqual(b.map((m) => m.sd_h), a.map((m) => m.sd_h * 2));  // the error follows the data
  assert.ok(b.every((m) => m.mean_utc.startsWith("moved-")));
  assert.deepEqual(b.map((m) => m.mean), a.map((m) => m.mean + 0.25));
  // and a different cut, carried by the rows, changes what is kept
  const c = tables();
  c.components = c.components.map((x) => ({ ...x, weight_cut: 0.2 }));
  assert.equal(peakMarks(c).marks.filter((m) => m.lane === "ours").length, 2);
});

test("positions are hours from the heaviest peak's mean, computed with the unit constant", () => {
  const { marks } = peakMarks(tables());
  const p2 = marks.find((m) => m.lane === "ours" && m.alias === 2);
  assert.ok(Math.abs(p2.x - (105.55 - 105.0) * HOURS_PER_DAY) < 1e-9);
  assert.ok(Math.abs(p2.sd_h - 0.03 * HOURS_PER_DAY) < 1e-9);
  assert.equal(marks.find((m) => m.lane === "ours" && m.alias === 1).x, 0);
});

test("the pre-registered and ExoFOP times carry their own stated errors; without one the time is drawn with no bar", () => {
  const { marks } = peakMarks(tables());
  const pre = marks.find((m) => m.lane === "prereg"), exo = marks.find((m) => m.lane === "exofop");
  assert.equal(pre.kind, "point");
  assert.ok(Math.abs(pre.sd_h - 0.003 * HOURS_PER_DAY) < 1e-9);
  assert.ok(Math.abs(exo.sd_h - 0.002 * HOURS_PER_DAY) < 1e-9);
  const t = tables();
  t.components = t.components.filter((c) => c.source !== "prereg");
  const bare = peakMarks(t).marks.find((m) => m.lane === "prereg");
  assert.equal(bare.kind, "time");
  assert.equal(bare.lo, null);
});

test("signal B: the pre-registered time is shown, with the label that says we have no forecast", () => {
  const t = tables();
  t.forecasts.push({ example: "ex_forward_b", signal: "B", source: "prereg", cycle: 31, median: 110.0, median_utc: "utc-b", ours_label: "no forecast of ours (label from the table)" });
  const { marks, panels } = peakMarks(t);
  assert.deepEqual(panels, ["A 7", "B 31"]);
  const b = marks.filter((m) => m.panel === "B 31");
  assert.deepEqual(b.map((m) => m.kind).sort(), ["note", "time"]);
  assert.equal(b.find((m) => m.kind === "note").text, "no forecast of ours (label from the table)");
  assert.equal(b.find((m) => m.kind === "time").x, 0);
});

test("the observed time appears once the observations table has it, with its own error", () => {
  const t = tables();
  t.observations = [{ example: "ex_forward", cycle: 7, kind: "transit", t_obs: 105.56, sigma_obs: 0.004, t_obs_utc: "utc-obs" }];
  const o = peakMarks(t).marks.find((m) => m.lane === "observed");
  assert.equal(o.mean_utc, "utc-obs");
  assert.ok(Math.abs(o.x - (105.56 - 105.0) * HOURS_PER_DAY) < 1e-9);
});

test("weight labels keep a small weight visible; the table summary lists the kept components heaviest first", () => {
  assert.equal(weightLabel(0.5), "50%");
  assert.equal(weightLabel(0.001), "0.10%");
  const t = tables();
  const s = peakSummary(t.components, t.forecasts[0]);
  assert.equal(s.split("; ").length, 4);
  assert.ok(s.startsWith("50% at utc-ours-1"));
});
