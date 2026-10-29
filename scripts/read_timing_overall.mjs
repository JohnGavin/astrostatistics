// Runs the page's own overallOf() (the SANITISER block of browser/read_timing.html)
// on three synthetic step lists and prints the verdicts as JSON:
//   1. the owner's three criteria, all passing;
//   2. the same plus a CANDIDATE step over its limit (must not change the verdict);
//   3. the same step without the candidate flag (control: it must turn the verdict to FAIL).
// Usage: node scripts/read_timing_overall.mjs <path to read_timing.html>
import { readFileSync } from "node:fs";

const html = readFileSync(process.argv[2], "utf8");
const m = html.match(/\/\/ SANITISER-BLOCK-START\n([\s\S]*?)\/\/ SANITISER-BLOCK-END/);
if (!m) {
  console.error("SANITISER block not found");
  process.exit(3);
}
const page = new Function(m[1] + "\nreturn { overallOf };")();
const base = [
  { id: "stars_cold", limit_ms: 5000, ms: 100, error: null },
  { id: "full_cold", limit_ms: 2000, ms: 100, error: null },
  { id: "min10_cold", limit_ms: 2000, ms: 100, error: null },
];
const cand = { id: "blob_cold", limit_ms: 2000, ms: 9999, error: null, candidate: true };
console.log(JSON.stringify([
  page.overallOf(base),
  page.overallOf([...base, cand]),
  page.overallOf([...base, { ...cand, candidate: false }]),
]));
