// Runs the page's own overallOf() (the SANITISER block of browser/read_timing.html)
// on synthetic step lists and prints the verdicts as JSON, in this order:
//   1. the judged steps (stars_cold, blob_cold) both inside their limits: PASS;
//   2. the same plus the superseded parquet range reads (full_cold, min10_cold) far over
//      their limits (they are reported, not judged, so the verdict must not change): PASS;
//   3. falsification: blob_cold at 2500 ms (limit 2000): FAIL;
//   4. blob_cold missing (nothing to judge one-star loading on): INDETERMINATE;
//   5. control: a judged step with an error: INDETERMINATE.
// Usage: node scripts/read_timing_overall.mjs <path to read_timing.html>
import { readFileSync } from "node:fs";

const html = readFileSync(process.argv[2], "utf8");
const m = html.match(/\/\/ SANITISER-BLOCK-START\n([\s\S]*?)\/\/ SANITISER-BLOCK-END/);
if (!m) {
  console.error("SANITISER block not found");
  process.exit(3);
}
const page = new Function(m[1] + "\nreturn { overallOf };")();
const stars = { id: "stars_cold", limit_ms: 5000, ms: 100, error: null };
const blob = { id: "blob_cold", limit_ms: 2000, ms: 500, error: null };
const old = [
  { id: "full_cold", limit_ms: 2000, ms: 9999, error: null },
  { id: "min10_cold", limit_ms: 2000, ms: 9999, error: null },
];
console.log(JSON.stringify([
  page.overallOf([stars, blob]),
  page.overallOf([stars, ...old, blob]),
  page.overallOf([stars, ...old, { ...blob, ms: 2500 }]),
  page.overallOf([stars, ...old]),
  page.overallOf([stars, { ...blob, error: "boom" }]),
]));
