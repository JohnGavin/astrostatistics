// Run with: node --test dashboard/tests/astro.test.mjs
// (tests/testthat/test-dashboard-astro.R does it.) Checks the pure functions in
// lib/astro.js on synthetic light curves whose answer is known by construction.
import test from "node:test";
import assert from "node:assert/strict";
import {
  median, phaseDays, epochOf, fold, binMeans, thin, sliceRange, parityDepth,
  histogram, wilson, sectorFromRepo, parseId, parseCsv, normalise, jitter, plainNumber, resultRows,
  signalSummary, planetDepthLimit, ODD_EVEN_SIGMA_FLAG, R_SUN_M, R_JUP_M,
} from "../lib/astro.js";

const near = (a, b, tol = 1e-9) => assert.ok(Math.abs(a - b) <= tol, `${a} is not within ${tol} of ${b}`);

test("median handles odd, even, NaN and empty input", () => {
  assert.equal(median([3, 1, 2]), 2);
  assert.equal(median([4, 1, 2, 3]), 2.5);
  assert.equal(median([1, NaN, 3]), 2);
  assert.ok(Number.isNaN(median([])));
});

test("phaseDays is the signed distance to the nearest mid-transit", () => {
  near(phaseDays(10.1, 2, 4), 0.1);
  near(phaseDays(9.9, 2, 4), -0.1);
  near(phaseDays(3.9, 2, 4), -0.1);
  near(phaseDays(5, 2, 4), -1);      // half a period: the boundary maps to -P/2
  assert.equal(epochOf(10.1, 2, 4), 3);
});

test("a planted transit lands at phase zero when folded at its period", () => {
  const P = 3.2, t0 = 1.5, dur = 0.2, depth = 0.01;
  const time = Float64Array.from({ length: 4000 }, (_, i) => 0.01 * i);
  const flux = time.map((t) => (Math.abs(phaseDays(t, P, t0)) < dur / 2 ? 1 - depth : 1));
  const f = fold(time, flux, P, t0, 0.5);
  const inside = f.flux.filter((_, i) => Math.abs(f.phase[i]) < dur / 2 - 0.01);
  assert.ok(inside.length > 20);
  assert.ok(inside.every((v) => v < 1));
  const wrong = fold(time, flux, P * 1.37, t0, 0.5);
  const wrongInside = wrong.flux.filter((_, i) => Math.abs(wrong.phase[i]) < dur / 2 - 0.01);
  assert.ok(wrongInside.filter((v) => v < 1).length < wrongInside.length * 0.5, "the wrong period must not fold the dips together");
});

test("parityDepth separates odd and even transits of different depth", () => {
  const P = 2, t0 = 1, dur = 0.2;
  const time = Float64Array.from({ length: 6000 }, (_, i) => 0.005 * i);
  const depthFor = (t) => (Math.abs(epochOf(t, P, t0)) % 2 === 1 ? 0.004 : 0.002);
  const flux = time.map((t) => (Math.abs(phaseDays(t, P, t0)) < dur / 2 ? 1 - depthFor(t) : 1));
  near(parityDepth(time, flux, P, t0, dur, 1), 0.004, 1e-6);
  near(parityDepth(time, flux, P, t0, dur, 0), 0.002, 1e-6);
  // no point inside any transit window: nothing to measure, so NaN, not zero
  assert.ok(Number.isNaN(parityDepth([0.5, 0.6], [1, 1], P, t0, dur, 1)));
});

test("binMeans, thin and sliceRange keep their promises", () => {
  const b = binMeans([0.1, 0.2, 1.1, 1.9], [1, 3, 5, 7], 0, 2, 2);
  assert.deepEqual(b.map((x) => x.y), [2, 6]);
  assert.deepEqual(b.map((x) => x.n), [2, 2]);
  const t = Float64Array.from({ length: 10000 }, (_, i) => i);
  const th = thin(t, t.map((x) => x * 2), 500);
  assert.ok(th.binned && th.x.length <= 500);
  assert.equal(thin([1, 2, 3], [4, 5, 6], 10).binned, false);
  assert.deepEqual(sliceRange([1, 2, 3, 4], [10, 20, 30, 40], 2, 3), { x: [2, 3], y: [20, 30] });
});

test("normalise gives a median of one", () => {
  near(median(normalise(Float64Array.from([10, 20, 30, 40, 50]))), 1);
});

test("histogram counts every value in range once", () => {
  const h = histogram([0.1, 0.2, 0.6, 1.5, 2.5], 0, 2, 4);
  assert.equal(h.reduce((s, b) => s + b.n, 0), 4);   // 2.5 is outside [0, 2)
  assert.deepEqual(h.map((b) => b.n), [2, 1, 0, 1]);   // bins of width 0.5: 0.1 0.2 | 0.6 | none | 1.5
});

test("wilson interval is inside [0, 1], contains the proportion and shrinks with n", () => {
  const a = wilson(7, 10), b = wilson(70, 100);
  assert.ok(a.lo < 0.7 && a.hi > 0.7 && a.lo >= 0 && a.hi <= 1);
  assert.ok(b.hi - b.lo < a.hi - a.lo);
  assert.ok(Number.isNaN(wilson(0, 0).p));
  assert.equal(wilson(0, 10).lo, 0);
});

test("the sector comes from the dataset id, not from typing it", () => {
  assert.equal(sectorFromRepo("JohnGavin/tess-qlp-s0098-prototype"), 98);
  assert.equal(sectorFromRepo("JohnGavin/tess-qlp-s0007-x"), 7);
  assert.equal(sectorFromRepo("JohnGavin/other"), null);
});

test("parseId accepts plain integers only", () => {
  assert.equal(parseId("201374538"), 201374538);
  for (const bad of [null, undefined, "", "12a", "-1", "1e5", " 5", "1234567890123"]) assert.equal(parseId(bad), null, String(bad));
});

test("parseCsv reads quoted commas, doubled quotes and CRLF", () => {
  const rows = parseCsv('a,b\r\n1,"x, y"\r\n2,"say ""hi"""\r\n');
  assert.deepEqual(rows, [{ a: "1", b: "x, y" }, { a: "2", b: 'say "hi"' }]);
});

test("jitter is deterministic and bounded", () => {
  assert.equal(jitter(5), jitter(5));
  for (let i = 0; i < 200; i++) assert.ok(jitter(i) >= -0.5 && jitter(i) < 0.5);
});

import { dataBase, controlLimits, nTestsStatus } from "../lib/astro.js";

test("dataBase keeps Hugging Face unless a local page asks for its own /data/", () => {
  const hf = "https://huggingface.co/datasets/o/n/resolve/main/";
  const at = (href) => new URL(href);
  assert.equal(dataBase(at("http://127.0.0.1:8766/control.html?data=local"), hf), "http://127.0.0.1:8766/data/");
  assert.equal(dataBase(at("http://localhost:9000/index.html?data=local&tic=1"), hf), "http://localhost:9000/data/");
  assert.equal(dataBase(at("http://127.0.0.1:8766/control.html"), hf), hf);
  // a public host never switches, whatever the address says
  assert.equal(dataBase(at("https://example.org/control.html?data=local"), hf), hf);
  assert.equal(dataBase(at("http://127.0.0.1:8766/control.html?data=elsewhere"), hf), hf);
});

test("controlLimits builds every sentence from the row", () => {
  const row = { sector: 7, other_years: "2001;2003", n_tests: 12, prediction_start: "2030-01-01", prediction_end: "2030-02-01" };
  const out = controlLimits(row);
  assert.equal(out.length, 4);
  assert.match(out[0], /2001 and 2003/);
  assert.match(out[0], /sector 7/);
  // the article's number of tests is dropped: it is never shown as a number
  assert.doesNotMatch(out[1], /12/);
  assert.match(out[1], /own tests are not repeated/);
  assert.match(out[3], /2030-01-01 to 2030-02-01/);
  const bare = controlLimits({ sector: 7, other_years: "", n_tests: null, prediction_start: "a", prediction_end: "b" });
  assert.doesNotMatch(bare[0], /appear/);
  assert.doesNotMatch(bare[1], /null/);
});

test("nTestsStatus reads the verdict and the reason from the row, never from a typed copy", () => {
  const row = { n_tests: 74, n_tests_verdict: "DROPPED", n_tests_reason: "a reason from the data" };
  assert.deepEqual(nTestsStatus(row), { verdict: "DROPPED", reason: "a reason from the data" });
  // a hosted controls table written before the column existed: INDETERMINATE, with why
  const old = nTestsStatus({ n_tests: 74 });
  assert.equal(old.verdict, "INDETERMINATE");
  assert.match(old.reason, /no n_tests_verdict/);
  assert.doesNotMatch(JSON.stringify(old), /74/);
});

// duckdb-wasm hands BIGINT back as a BigInt and INTEGER as a Number. The hosted
// stars table has tic_id, camera, ccd, cad_rows, cad_bytes as INTEGER and
// cad_offset as BIGINT (plans/0012-integer-ids.md). A fake Arrow result with
// exactly those JavaScript types:
const fakeArrow = (cols, n) => ({
  numRows: n,
  schema: { fields: Object.keys(cols).map((name) => ({ name })) },
  getChild: (name) => ({ get: (i) => cols[name][i] }),
});

test("a BigInt is not a Number: why rows must be converted", () => {
  assert.equal(5n === 5, false);                    // strict equality with a Number fails
  assert.throws(() => 5n + 1, TypeError);           // arithmetic with a Number throws
});

test("plainNumber turns a BigInt into an exact Number and leaves the rest", () => {
  assert.equal(plainNumber(7n), 7);
  assert.equal(plainNumber(81_000_000_000n), 81_000_000_000);       // a byte position past 2^31
  assert.equal(plainNumber(-3n), -3);
  assert.equal(plainNumber(BigInt(Number.MAX_SAFE_INTEGER)), Number.MAX_SAFE_INTEGER);
  for (const v of [null, undefined, 4, 1.5, NaN, "a", true]) assert.ok(Object.is(plainNumber(v), v), String(v));
  assert.throws(() => plainNumber(BigInt(Number.MAX_SAFE_INTEGER) + 1n), RangeError);
  assert.throws(() => plainNumber(-BigInt(Number.MAX_SAFE_INTEGER) - 1n), RangeError);
});

test("resultRows gives Numbers for INTEGER and BIGINT columns, null stays null", () => {
  const rows = resultRows(fakeArrow({
    tic_id: [201374538, 4206066, 12],
    camera: [1, 4, null],
    cad_offset: [0n, 81_000_000_000n, null],      // BIGINT
    cad_bytes: [84000, 90000, null],
    flux: [1.5, 2.5, NaN],
  }, 3));
  assert.equal(rows.length, 3);
  // equality with an id read from the address bar (parseId gives a Number)
  assert.equal(rows[0].tic_id, parseId("201374538"));
  assert.equal(rows.find((r) => r.tic_id === parseId("4206066")).camera, 4);
  // arithmetic the Range request does: offset + length - 1
  assert.equal(rows[1].cad_offset + rows[1].cad_bytes - 1, 81_000_089_999);
  for (const r of rows) for (const v of Object.values(r)) assert.notEqual(typeof v, "bigint");
  assert.equal(rows[2].cad_offset, null);
  assert.equal(rows[2].camera, null);
  assert.ok(Number.isNaN(rows[2].flux));
  // formatting that a BigInt breaks (toLocaleString works, Math does not)
  assert.equal(Math.max(rows[0].cad_offset, rows[1].cad_offset), 81_000_000_000);
});

// ---- what a signal means, in words (derived from the row, nothing typed per star)
const text = (parts) => parts.map((p) => (typeof p === "string" ? p : p.text)).join("");
const termsOf = (parts) => parts.filter((p) => typeof p !== "string").map((p) => p.term);
const sig = { rank: 1, nSignals: 3, period: 1.4687, duration: 0.12, depth: 0.0258, snr: 218.8, oddEvenSigma: 5.26, cutoff: 52.04, cutoffPct: 99 };

test("the planet depth limit is the Jupiter-over-Sun radius ratio squared, about one percent", () => {
  near(planetDepthLimit(), (R_JUP_M / R_SUN_M) ** 2, 1e-15);
  assert.ok(planetDepthLimit() > 0.009 && planetDepthLimit() < 0.012);
});

test("a deep, strong, odd-even-different signal is called eclipsing-binary-like, with the numbers from the row", () => {
  const t = text(signalSummary(sig));
  assert.match(t, /strongest of this star's 3 signals/);
  assert.match(t, /2\.6% deep/);
  assert.match(t, /every 1\.4687 days/);
  assert.match(t, /2\.9 hours/);
  assert.match(t, /SNR of 218\.8/);
  assert.match(t, /2\.4 times/);                      // 0.0258 / 0.01056
  assert.match(t, /eclipsing binary/);
  assert.match(t, /odd and even/i);
  assert.match(t, /above the noise cutoff/);
  assert.deepEqual(termsOf(signalSummary(sig)).includes("eclipsing-binary"), true);
});

test("a shallow signal below the cutoff is not called a binary, and says what it does not show", () => {
  const t = text(signalSummary({ ...sig, rank: 2, depth: 0.0004, snr: 6.1, oddEvenSigma: 0.4 }));
  assert.match(t, /2nd strongest of this star's 3 signals/);
  assert.match(t, /0\.04% deep/);
  assert.doesNotMatch(t, /eclipsing binary/);
  assert.match(t, /within what a planet/);
  assert.match(t, /not above the noise cutoff/);
  assert.match(t, /does not show/);
});

test("a missing odd-even difference or cutoff is left out, not reported as zero", () => {
  const t = text(signalSummary({ ...sig, depth: 0.0004, oddEvenSigma: NaN, cutoff: NaN }));
  assert.doesNotMatch(t, /odd and even/i);
  assert.doesNotMatch(t, /noise cutoff/);
  assert.doesNotMatch(t, /NaN/);
});

test("the odd-even flag uses the named threshold, not a number typed in the sentence", () => {
  const justBelow = text(signalSummary({ ...sig, depth: 0.0004, oddEvenSigma: ODD_EVEN_SIGMA_FLAG - 0.01 }));
  const atFlag = text(signalSummary({ ...sig, depth: 0.0004, oddEvenSigma: ODD_EVEN_SIGMA_FLAG }));
  assert.doesNotMatch(justBelow, /odd and even/i);
  assert.match(atFlag, /odd and even/i);
});

test("the percentile of the cutoff has the right ordinal suffix (92nd, not 92th)", () => {
  const pct = (p) => text(signalSummary({ ...sig, cutoffPct: p }));
  assert.match(pct(91), /the 91st percentile/);
  assert.match(pct(92), /the 92nd percentile/);
  assert.match(pct(93), /the 93rd percentile/);
  assert.match(pct(99), /the 99th percentile/);
  assert.match(pct(111), /the 111th percentile/);
});
