// A run with no time: the page verdict must not depend on what the run would have taken.
// With N runs, the page time is the median of all N; a missing run could have taken any
// value, so PASS/FAIL is given only when every possible value lands on the same side.
import test from "node:test";
import assert from "node:assert/strict";
import { EXIT_CODE, judge } from "../../scripts/dashboard_timing_judge.mjs";

const lim = { sector: { limitMs: 5000, aimMs: 2500 }, star: { limitMs: 2000 }, signal: { limitMs: 2000 } };
const ok = (ms) => ({ ms, error: null });
const none = (why, run) => ({ run, ms: null, error: why });
const one = (page, ...r) => judge([{ page, runs: r }], lim);

test("missing run: two valid runs both over the limit is a determinate FAIL", () => {
  const j = one("star", ok(2500), none("x"), ok(2600));
  assert.equal(j.pages[0].status, "FAIL");
  assert.equal(EXIT_CODE[j.verdict], 1);
});

test("missing run: two valid runs both under the limit is a determinate PASS", () => {
  const j = one("star", ok(900), none("x"), ok(1000));
  assert.equal(j.pages[0].status, "PASS");
  assert.equal(EXIT_CODE[j.verdict], 0);
});

test("missing run: one over and one under is INDETERMINATE (exit 3) naming the run and its reason", () => {
  // the case that was wrongly called FAIL: 3490, none, 1751 against 2000 ms
  const j = one("signal", { run: 1, ms: 3490, error: null }, none("ENOTEMPTY while measuring", 2), { run: 3, ms: 1751, error: null });
  assert.equal(j.pages[0].status, "INDETERMINATE");
  assert.match(j.pages[0].reason, /run 2/);
  assert.match(j.pages[0].reason, /ENOTEMPTY while measuring/);
  assert.equal(j.pages[0].median_ms, null, "the median of the valid runs is not the median of all runs");
  assert.equal(EXIT_CODE[j.verdict], 3);
});

test("missing run: a determinate verdict is the one every possible value of the missing run gives", () => {
  const pairs = [[3490, 1751], [2500, 2600], [900, 1000], [1900, 2100], [100, 5000], [2001, 2001], [2000, 2000]];
  let determinate = 0;
  for (const [a, b] of pairs) {
    const status = one("star", ok(a), none("x"), ok(b)).pages[0].status;
    if (status === "INDETERMINATE") continue;
    determinate++;
    for (const guess of [0, 1000, 1999, 2000, 2001, 50000]) {
      assert.equal(one("star", ok(a), ok(guess), ok(b)).pages[0].status, status, `${a},${b} with a missing run of ${guess}`);
    }
  }
  assert.equal(determinate, 4, "four of the seven pairs are decided");
});

test("missing run with N=4 and N=5 follows the same rule", () => {
  // N=4, the median is the mean of the middle two: 2500, 2600, 2700 + missing is over whatever the fourth is
  assert.equal(one("star", ok(2500), ok(2600), ok(2700), none("x")).pages[0].status, "FAIL");
  // 1000, 1100, 5000 + missing: median between 1050 and 3050, undecided
  assert.equal(one("star", ok(1000), ok(1100), ok(5000), none("x")).pages[0].status, "INDETERMINATE");
  // N=5, two missing: the median is the 3rd smallest, at most the largest valid run (1000): PASS
  assert.equal(one("star", ok(900), ok(950), ok(1000), none("x"), none("y")).pages[0].status, "PASS");
  // N=5, two missing, largest valid run over the limit: the 3rd smallest is between 900 and 2500
  assert.equal(one("star", ok(900), ok(950), ok(2500), none("x"), none("y")).pages[0].status, "INDETERMINATE");
  // N=5, one missing, four valid under the limit: the median is at most the third smallest valid run
  assert.equal(one("star", ok(900), ok(950), ok(1000), ok(1100), none("x")).pages[0].status, "PASS");
});

test("missing run: no valid run, or one valid run of three, cannot decide", () => {
  assert.equal(one("star", none("a"), none("b"), none("c")).pages[0].status, "INDETERMINATE");
  assert.equal(one("star", ok(9000), none("a"), none("b")).pages[0].status, "INDETERMINATE");
});

test("missing run: the aim line follows the same rule", () => {
  const missed = one("sector", ok(3000), none("x"), ok(3100)).pages[0];
  assert.equal(missed.meets_aim, false);
  assert.equal(missed.status, "PASS");
  assert.equal(one("sector", ok(1000), none("x"), ok(1200)).pages[0].meets_aim, true);
  assert.equal(one("sector", ok(1000), none("x"), ok(3100)).pages[0].meets_aim, null);
});
