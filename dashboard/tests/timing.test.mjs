// Tests for the loading-time judge (scripts/dashboard_timing_judge.mjs): it must
// pass a fast page, fail a slow one, and refuse (INDETERMINATE) when a page has no
// time, never mixing the last two.
import test from "node:test";
import assert from "node:assert/strict";
import { EXIT_CODE, LIMITS, formatTable, judge, median } from "../../scripts/dashboard_timing_judge.mjs";

const runs = (...ms) => ms.map((m) => ({ ms: m, error: null }));
const lim = { sector: { limitMs: 5000, aimMs: 2500 }, star: { limitMs: 2000 }, signal: { limitMs: 2000 } };

test("every page inside its limit passes", () => {
  const j = judge([{ page: "sector", runs: runs(2100, 2000, 2300) }, { page: "star", runs: runs(1500, 1700, 1600) }], lim);
  assert.equal(j.verdict, "PASS");
  assert.equal(EXIT_CODE[j.verdict], 0);
  assert.equal(j.pages[0].meets_aim, true);
});

test("a median over the limit fails, and the aim is reported separately", () => {
  const j = judge([{ page: "sector", runs: runs(2600, 2700, 2800) }, { page: "star", runs: runs(2400, 2500, 2600) }], lim);
  assert.equal(j.pages[0].status, "PASS");
  assert.equal(j.pages[0].meets_aim, false);
  assert.equal(j.pages[1].status, "FAIL");
  assert.equal(j.verdict, "FAIL");
  assert.equal(EXIT_CODE[j.verdict], 1);
});

test("the median decides: one slow run among fast ones does not fail, one fast run among slow ones does not pass", () => {
  assert.equal(judge([{ page: "star", runs: runs(900, 1000, 9000) }], lim).verdict, "PASS");
  assert.equal(judge([{ page: "star", runs: runs(900, 3000, 9000) }], lim).verdict, "FAIL");
  assert.equal(median([4, 1, 3, 2]), 2.5);
  assert.equal(median([]), null);
});

test("a run with no time makes the page INDETERMINATE, not PASS and not FAIL", () => {
  const j = judge([{ page: "star", runs: [{ ms: 800, error: null }, { ms: null, error: "the page showed an error: boom" }] }], lim);
  assert.equal(j.pages[0].status, "INDETERMINATE");
  assert.match(j.pages[0].reason, /boom/);
  assert.equal(EXIT_CODE[j.verdict], 3);
  assert.equal(judge([{ page: "star", runs: [] }], lim).verdict, "INDETERMINATE");
  assert.equal(judge([], lim).verdict, "INDETERMINATE");
});

test("a measured page over its limit stays FAIL when another page could not be measured", () => {
  const j = judge([{ page: "star", runs: runs(2500, 2600, 2700) }, { page: "signal", runs: [{ ms: null, error: "not ready" }] }], lim);
  assert.equal(j.verdict, "FAIL");
  const mixed = judge([{ page: "star", runs: [{ ms: 2500, error: null }, { ms: 2600, error: null }, { ms: null, error: "x" }] }], lim);
  assert.equal(mixed.pages[0].status, "FAIL");
});

test("a page with no limit is refused rather than passed", () => {
  const j = judge([{ page: "details", runs: runs(10) }], lim);
  assert.equal(j.verdict, "INDETERMINATE");
  assert.match(j.pages[0].reason, /no limit/);
});

test("the shipped limits are the owner's: sector 5000 (aim 2500), star and signal 2000", () => {
  assert.deepEqual(LIMITS, { sector: { limitMs: 5000, aimMs: 2500 }, star: { limitMs: 2000 }, signal: { limitMs: 2000 } });
});

test("the table lists every run and the verdict", () => {
  const j = judge([{ page: "star", runs: runs(2400, 2500) }, { page: "signal", runs: [{ ms: null, error: "x" }] }], lim);
  const t = formatTable(j, { star: runs(2400, 2500), signal: [{ ms: null, error: "x" }] });
  assert.match(t, /star\s+2400, 2500\s+2450\s+2500\s+2000\s+FAIL/);
  assert.match(t, /signal\s+none\s+2000\s+INDETERMINATE/);
});
