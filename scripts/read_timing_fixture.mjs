// Build a results object the way browser/read_timing.html does, from synthetic
// inputs that include SIGNED redirect URLs, by running the page's own result
// shaping code (the block between SANITISER-BLOCK-START and -END).
// Usage: node scripts/read_timing_fixture.mjs <path to read_timing.html> [--raw]
// Prints the results JSON as the page would output it. With --raw, prints the
// same results WITHOUT the final scrub() (the signed URL is still inside the
// note text; request records are already reduced by the page's own shaping):
// the tests use --raw as the positive control that the input really carried a
// signature. Offline: no network, no browser. Not a browser test.
import { readFileSync } from "node:fs";

const html = readFileSync(process.argv[2], "utf8");
const raw = process.argv.includes("--raw");
const m = html.match(/\/\/ SANITISER-BLOCK-START\n([\s\S]*?)\/\/ SANITISER-BLOCK-END/);
if (!m) {
  console.error("SANITISER block not found");
  process.exit(3);
}
const page = new Function(m[1] + "\nreturn { newResults, verdictFor, overallOf, assignEventsTo, scrub };")();

const PAGE = "http://127.0.0.1:8765/read_timing.html?save=1";
const RESOLVE = "https://huggingface.co/datasets/JohnGavin/tess-qlp-s0098-prototype/resolve/main/";
const SIGNED = (f) => `https://cdn-lfs.example.test/repos/ab/cd/${f}?X-Amz-Algorithm=AWS4-HMAC-SHA256&X-Amz-Signature=0123fake4567&X-Amz-Expires=3600&Expires=1790000000&Signature=fakefake#frag`;

const results = page.newResults({
  started_utc: "2026-10-27T21:45:12.345Z",
  user_agent: "Mozilla/5.0 (fixture) Chrome/0",
  duckdb_wasm_version: "1.29.0",
  dataset: "JohnGavin/tess-qlp-s0098-prototype",
  limits_ms: { stars: 5000, one_star: 2000 },
});
results.tic_id = 201374538;
results.bundle = "duckdb-eh.wasm";

const pr = { entries: 0, withheld_entries: 0, transfer_bytes: null };
const spec = [
  // id, label, ms, rows, limit
  ["instantiate", "1. Instantiate duckdb-wasm (module, worker, connection)", 4210.4, null, null],
  ["register", "2. Register the hosted files (no data read yet)", 3.2, null, null],
  ["stars_cold", "3. stars, full read (cold)", 3200.7, 100, 5000],
  ["stars_warm", "4. stars, full read (warm: same query again)", 40.1, 100, null],
  ["full_cold", "5. one star 201374538, cadences.parquet (cold)", 2600.3, 18000, 2000],
  ["full_warm", "6. same star, cadences.parquet (warm)", 35.9, 18000, null],
  ["min10_cold", "7. one star 201374538, cadences_10min.parquet (cold)", 1500.8, 3100, 2000],
  ["min10_warm", "8. same star, cadences_10min.parquet (warm)", 22.5, 3100, null],
  ["blob_cold", "11. B: one star 201374538, one Range request into cadences_by_star.bin (judged)", 650.2, 11882, 2000],
  ["blob_next", "12. B: a second star 201374539, same path", 600.4, 9000, null],
];
const windows = [];
const events = [];
let t = 1_000_000;
for (const [id, label, ms, rows, limit] of spec) {
  results.steps.push({ id, label, ms, rows, limit_ms: limit, error: null, page_resource_timing: { ...pr } });
  windows.push({ id, t0: t, t1: t + Math.round(ms) });
  if (id === "instantiate") {
    events.push({ kind: "fetch", method: "GET", url: "https://cdn.jsdelivr.net/npm/@duckdb/duckdb-wasm@1.29.0/dist/duckdb-eh.wasm",
      final_url: null, range: null, t0: t + 5, ms: 3900.2, status: 200, bytes: 35659694 });
  } else if (id === "blob_cold") {
    // the page's own fetch of one star's byte range (a single request, redirected to the CDN)
    events.push({ kind: "fetch", method: "GET", url: RESOLVE + "cadences_by_star.bin", final_url: SIGNED("cadences_by_star.bin"),
      range: "bytes=500000-597656", t0: t + 10, ms: 560.1, status: 206, bytes: 97657 });
  } else if (id === "stars_cold" || id === "full_cold" || id === "min10_cold") {
    const f = id === "stars_cold" ? "stars.parquet" : id === "full_cold" ? "cadences.parquet" : "cadences_10min.parquet";
    events.push(
      { kind: "xhr", method: "GET", url: RESOLVE + f, final_url: SIGNED(f), range: "bytes=1000-65535", t0: t + 10, ms: 620.4, status: 206, bytes: 64536 },
      { kind: "xhr", method: "GET", url: RESOLVE + f, final_url: SIGNED(f), range: "bytes=65536-70000", t0: t + 700, ms: 480.9, status: 206, bytes: 4465 });
  }
  t += 20000;
}
page.assignEventsTo(results.steps, windows, events, PAGE);
results.overall = page.overallOf(results.steps);
for (const s of results.steps) s.verdict = page.verdictFor(s);
results.notes.push("Fixture note that quotes a signed address " + SIGNED("stars.parquet") + " and continues.");

console.log(JSON.stringify(raw ? results : page.scrub(results), null, 2));
