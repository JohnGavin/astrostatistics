// Pure functions for the dashboard: no DOM, no network. tests/testthat runs
// them in node (test-dashboard-astro.R), so every function here is checked
// without a browser. Times are days (TESS BTJD), flux is not normalised.

// Constants that prose and axis labels quote (one home each).
export const WILSON_PCT = 95;          // level of the interval wilson() returns
export const BTJD_OFFSET = 2457000;    // TESS time = Julian Date minus this

// Median of the finite values; NaN for none.
export function median(values) {
  const v = Array.from(values).filter(Number.isFinite).sort((a, b) => a - b);
  if (v.length === 0) return NaN;
  const m = v.length >> 1;
  return v.length % 2 ? v[m] : (v[m - 1] + v[m]) / 2;
}

export function mean(values) {
  let s = 0, n = 0;
  for (const x of values) if (Number.isFinite(x)) { s += x; n += 1; }
  return n ? s / n : NaN;
}

// Distance in days from the nearest mid-transit, in [-period/2, period/2).
export function phaseDays(time, period, t0) {
  const h = period / 2;
  return ((((time - t0 + h) % period) + period) % period) - h;
}

// Epoch number of the transit nearest to `time`.
export function epochOf(time, period, t0) {
  return Math.round((time - t0) / period);
}

// Divide by the median so flux is 1 out of transit. Returns a new array.
export function normalise(flux) {
  const m = median(flux);
  return Float64Array.from(flux, (f) => f / m);
}

// Fold a light curve. Returns parallel arrays: phase (days from mid-transit),
// flux (normalised), parity (0 even epoch, 1 odd epoch). Points farther than
// `halfWindow` days from mid-transit are dropped (Infinity keeps everything).
export function fold(time, flux, period, t0, halfWindow = Infinity) {
  const phase = [], f = [], parity = [];
  for (let i = 0; i < time.length; i++) {
    const p = phaseDays(time[i], period, t0);
    if (Math.abs(p) > halfWindow) continue;
    phase.push(p);
    f.push(flux[i]);
    parity.push(Math.abs(epochOf(time[i], period, t0)) % 2);
  }
  return { phase, flux: f, parity };
}

// Mean of y in equal-width bins of x over [lo, hi]. Empty bins are dropped.
export function binMeans(x, y, lo, hi, nBins) {
  const w = (hi - lo) / nBins;
  const sum = new Float64Array(nBins), cnt = new Int32Array(nBins);
  for (let i = 0; i < x.length; i++) {
    if (!(x[i] >= lo && x[i] < hi) || !Number.isFinite(y[i])) continue;
    const k = Math.min(nBins - 1, Math.floor((x[i] - lo) / w));
    sum[k] += y[i];
    cnt[k] += 1;
  }
  const out = [];
  for (let k = 0; k < nBins; k++) {
    if (cnt[k] > 0) out.push({ x: lo + (k + 0.5) * w, y: sum[k] / cnt[k], n: cnt[k] });
  }
  return out;
}

// Reduce a long series to at most `maxPoints` bin means, so a chart draws a few
// thousand marks, not tens of thousands. Returns {x, y, binned}.
export function thin(time, flux, maxPoints) {
  if (time.length <= maxPoints) {
    return { x: Array.from(time), y: Array.from(flux), binned: false };
  }
  const lo = time[0], hi = time[time.length - 1];
  const bins = binMeans(time, flux, lo, hi + 1e-9, maxPoints);
  return { x: bins.map((b) => b.x), y: bins.map((b) => b.y), binned: true };
}

// Keep the points with lo <= x <= hi (parallel arrays in, parallel arrays out).
export function sliceRange(x, y, lo, hi) {
  const ox = [], oy = [];
  for (let i = 0; i < x.length; i++) {
    if (x[i] >= lo && x[i] <= hi) { ox.push(x[i]); oy.push(y[i]); }
  }
  return { x: ox, y: oy };
}

// Depth (fraction of the out-of-transit level) of the transits on one parity of
// epoch: median flux out of transit minus mean flux in transit. NaN when there
// are no in-transit points. `duration` in days; in transit = within duration/2.
export function parityDepth(time, flux, period, t0, duration, parity) {
  const inT = [], out = [];
  for (let i = 0; i < time.length; i++) {
    const p = phaseDays(time[i], period, t0);
    const par = Math.abs(epochOf(time[i], period, t0)) % 2;
    if (Math.abs(p) <= duration / 2) {
      if (par === parity) inT.push(flux[i]);
    } else if (Math.abs(p) <= 3 * duration) {
      out.push(flux[i]);
    }
  }
  if (inT.length === 0 || out.length === 0) return NaN;
  return median(out) - mean(inT);
}

// Histogram counts for a step line (not bars): returns [{x0, x1, n}].
export function histogram(values, lo, hi, nBins) {
  const w = (hi - lo) / nBins;
  const n = new Int32Array(nBins);
  for (const v of values) {
    if (!Number.isFinite(v) || v < lo || v >= hi) continue;
    n[Math.min(nBins - 1, Math.floor((v - lo) / w))] += 1;
  }
  return Array.from(n, (c, k) => ({ x0: lo + k * w, x1: lo + (k + 1) * w, n: c }));
}

// Wilson 95% interval for a proportion k of n (z = 1.96). Used for the
// recovered fraction by injected depth.
export function wilson(k, n) {
  if (n === 0) return { p: NaN, lo: NaN, hi: NaN };
  const z = 1.96, p = k / n, d = 1 + (z * z) / n;
  const c = (p + (z * z) / (2 * n)) / d;
  const h = (z * Math.sqrt((p * (1 - p)) / n + (z * z) / (4 * n * n))) / d;
  return { p, lo: Math.max(0, c - h), hi: Math.min(1, c + h) };
}

// "tess-qlp-s0098-prototype" -> 98. null when the id has no sector.
export function sectorFromRepo(repo) {
  const m = /-s0*([0-9]+)-/.exec(String(repo));
  return m ? Number(m[1]) : null;
}

// A tic id from the address: digits only, at most 12. null when absent or bad.
export function parseId(text) {
  if (text === null || text === undefined) return null;
  return /^[0-9]{1,12}$/.test(text) ? Number(text) : null;
}

// One value read from an Arrow vector. duckdb-wasm returns a 64-bit integer
// column (BIGINT, e.g. cad_offset) as a JavaScript BigInt, which cannot be mixed
// with a Number (1n + 1 throws), is not === to a Number (1n === 1 is false) and
// breaks toLocaleString/Plot scales. 32-bit integers (INTEGER, e.g. tic_id,
// camera, ccd) and doubles already arrive as Numbers. A BigInt becomes a Number
// when that is exact (inside +/- 2^53 - 1); otherwise it throws instead of
// rounding. Everything else (null, string, boolean, Number) is returned as is.
export function plainNumber(v) {
  if (typeof v !== "bigint") return v;
  if (v > BigInt(Number.MAX_SAFE_INTEGER) || v < -BigInt(Number.MAX_SAFE_INTEGER)) {
    throw new RangeError(`the BIGINT value ${v} does not fit a JavaScript number exactly`);
  }
  return Number(v);
}

// Arrow result -> array of plain objects. `res` needs numRows, schema.fields and
// getChild(name).get(i). Nulls stay null; 64-bit integers become Numbers
// (plainNumber), so a row's ids and counts compare with === and do arithmetic.
export function resultRows(res) {
  const names = res.schema.fields.map((f) => f.name);
  const vecs = names.map((n) => res.getChild(n));
  const out = new Array(res.numRows);
  for (let i = 0; i < res.numRows; i++) {
    const o = {};
    for (let k = 0; k < names.length; k++) o[names[k]] = plainNumber(vecs[k].get(i));
    out[i] = o;
  }
  return out;
}

// Period in days, with the hours as the hover hint (plan 0008 "unit hint").
export function periodHint(days) {
  return `${(days * 24).toFixed(2)} h`;
}

// Fractional depth -> parts per million.
export function toPpm(depth) {
  return depth * 1e6;
}

// Deterministic jitter in [-0.5, 0.5) from an index, so a strip plot does not
// move between renders.
export function jitter(i) {
  const x = Math.sin(i * 12.9898 + 78.233) * 43758.5453;
  return x - Math.floor(x) - 0.5;
}

// Minimal CSV reader for the catalogue: a header row, comma separators, double
// quotes around a field that holds a comma, "" for a quote inside one.
// Returns an array of objects keyed by the header.
export function parseCsv(text) {
  const rows = [];
  let row = [], field = "", quoted = false;
  const s = String(text).replace(/\r\n?/g, "\n");
  for (let i = 0; i < s.length; i++) {
    const c = s[i];
    if (quoted) {
      if (c === '"' && s[i + 1] === '"') { field += '"'; i++; }
      else if (c === '"') quoted = false;
      else field += c;
    } else if (c === '"') quoted = true;
    else if (c === ",") { row.push(field); field = ""; }
    else if (c === "\n") { row.push(field); rows.push(row); row = []; field = ""; }
    else field += c;
  }
  if (field !== "" || row.length) { row.push(field); rows.push(row); }
  const [head, ...body] = rows.filter((r) => r.some((x) => x !== ""));
  return body.map((r) => Object.fromEntries(head.map((h, k) => [h, r[k] ?? ""])));
}

// Where the hosted tables are read from. The default is Hugging Face
// (`hfBase`). Only a page served from this machine (127.0.0.1 or localhost)
// may read its own /data/ path instead, with ?data=local in the address: that
// checks a staged copy before it is uploaded (scripts/serve_browser.py
// --static-dir dashboard/_site --data-dir <staged dir>). Any other host, or no
// flag, keeps Hugging Face.
export function dataBase(loc, hfBase) {
  const local = loc.hostname === "127.0.0.1" || loc.hostname === "localhost";
  const wanted = new URLSearchParams(loc.search).get("data") === "local";
  return local && wanted ? `${loc.origin}/data/` : hfBase;
}

// What the positive control does not cover, as sentences built from the
// control star's row of the controls table (the claims' only home is the
// claims file the pipeline read; no value is typed here).
export function controlLimits(row) {
  const years = String(row.other_years ?? "").split(";").map((s) => s.trim()).filter(Boolean);
  return [
    years.length
      ? `Other sectors: the article says the same dips appear in its data from ${years.join(" and ")}; only sector ${row.sector} is searched here.`
      : `Other sectors: only sector ${row.sector} is searched here.`,
    "The article's own tests are not repeated here.",
    "Astrophysical vetting: an eclipsing binary, or light from a neighbouring star, can make the same dip. Finding the period does not rule either out.",
    `The prediction posted on Zenodo, to be tested by new TESS observations from ${row.prediction_start} to ${row.prediction_end}, is not tested here.`,
  ];
}

// The state of the claim of the number of tests, read from the controls row
// (the pipeline writes n_tests_verdict and n_tests_reason; no number and no
// reason is typed here). A hosted table without those columns is
// INDETERMINATE, with the reason, never a silent DROPPED.
export function nTestsStatus(row) {
  const verdict = String(row.n_tests_verdict ?? "");
  if (!verdict) {
    return { verdict: "INDETERMINATE", reason: "the hosted controls table has no n_tests_verdict column" };
  }
  return { verdict, reason: String(row.n_tests_reason ?? "") };
}

// ---- what a signal means, in words ---------------------------------------------------------
// Nominal radii (IAU 2015), in metres; the same values as R_SUN_M and R_JUP_M in
// R/followup.R (tests/testthat/test-dashboard-astro.R keeps the two equal).
export const R_SUN_M = 6.957e8;
export const R_JUP_M = 7.1492e7;
// Odd and even transits differing by this many standard errors or more are called
// different (the conventional three-sigma rule); the one home of that threshold.
export const ODD_EVEN_SIGMA_FLAG = 3;

// The depth a Jupiter-sized planet makes crossing a Sun-sized star: (R_Jup / R_Sun)^2.
// Few planets are much larger than Jupiter, so a deeper dip around a Sun-like star
// points to a star, not a planet (a bigger host star only makes the same planet shallower).
export const planetDepthLimit = () => (R_JUP_M / R_SUN_M) ** 2;

const ordinal = (n) => {
  const t = n % 100;
  const suffix = t >= 11 && t <= 13 ? "th" : { 1: "st", 2: "nd", 3: "rd" }[n % 10] || "th";
  return `${n}${suffix}`;
};
const sig2 = (x) => String(Number(x.toPrecision(2)));   // two significant figures: 2.6, 0.04, 218

// A plain description of one signal, built from its row only: a list of parts, each
// a string or {term, text} (a glossary term the page links). Nothing here is typed
// per star: every number is read or computed, and a judgement follows from a named
// constant (planetDepthLimit, ODD_EVEN_SIGMA_FLAG). `cutoff` and `oddEvenSigma` may be
// missing (NaN or null): then that sentence is left out, never reported as zero.
export function signalSummary({ rank, nSignals, period, duration, depth, snr, oddEvenSigma, cutoff, cutoffPct }) {
  const place = rank === 1 ? "the strongest" : `the ${ordinal(rank)} strongest`;
  const parts = [
    `This is ${place} of this star's ${nSignals} `, { term: "peak-rank", text: "signals" },
    `: a `, { term: "transit", text: "dip" }, ` ${sig2(depth * 100)}% deep that lasts ${sig2(duration * 24)} hours and repeats every ${period.toFixed(4)} days, found with an `,
    { term: "snr", text: "SNR" }, ` of ${snr.toFixed(1)}. `,
  ];
  const limit = planetDepthLimit();
  if (depth > limit) {
    parts.push(`That is about ${sig2(depth / limit)} times the depth a Jupiter-sized planet makes crossing a Sun-like star, far deeper than a small planet, and is typical of an `,
      { term: "eclipsing-binary", text: "eclipsing binary" }, ` (two stars passing in front of each other). `);
  } else {
    parts.push(`That is within what a planet around a Sun-like star can cause, but the search alone does not show that it is one. `);
  }
  if (Number.isFinite(oddEvenSigma) && Math.abs(oddEvenSigma) >= ODD_EVEN_SIGMA_FLAG) {
    parts.push(`Its `, { term: "odd-even-test", text: "odd and even transits" }, ` differ in depth by ${sig2(Math.abs(oddEvenSigma))} standard errors, which fits a binary with a true period twice this one. `);
  }
  if (Number.isFinite(cutoff)) {
    parts.push(snr > cutoff
      ? `Its SNR is above the noise cutoff (${cutoff.toFixed(1)}, the ${ordinal(cutoffPct)} percentile of the strongest peaks found in inverted light curves).`
      : `Its SNR is not above the noise cutoff (${cutoff.toFixed(1)}), so noise alone can make a peak this strong.`);
  }
  return parts;
}
