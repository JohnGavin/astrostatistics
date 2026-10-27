// Offline check of the request recorder in browser/read_timing.html.
// Usage: node scripts/check_read_timing_hook.mjs <path to read_timing.html>
// Extracts the HOOK template, runs it against fake XMLHttpRequest, fetch and
// BroadcastChannel objects, and prints one JSON line with what it recorded.
// This checks the recorder's logic only; it is not a browser test.
import { readFileSync } from "node:fs";

const html = readFileSync(process.argv[2], "utf8");
const m = html.match(/const HOOK = `([\s\S]*?)`;\n/);
if (!m) {
  console.error("HOOK template not found");
  process.exit(3);
}
const src = m[1].replace("${runId}", "test");

const sent = [];
class FakeBC { constructor(name) { this.name = name; } postMessage(e) { sent.push(e); } }
class FakeXHR {
  open(method, url, async) { this.m = method; this.u = url; this.a = async; }
  setRequestHeader() {}
  send() {
    this.status = 206; this.responseType = this.responseType || "arraybuffer";
    this.response = new ArrayBuffer(100);
    if (this.a !== false) queueMicrotask(() => this.l && this.l());
  }
  addEventListener(_t, f) { this.l = f; }
}
const fakeSelf = { fetch: async () => ({ status: 200, headers: { get: () => "123" } }) };
const run = new Function("XMLHttpRequest", "BroadcastChannel", "self", "performance", src + "\nreturn self;");
const self2 = run(FakeXHR, FakeBC, fakeSelf, { timeOrigin: 0, now: () => Date.now() });

const x = new FakeXHR();            // sync request with a Range header
x.open("GET", "https://example.org/a.parquet", false);
x.setRequestHeader("Range", "bytes=0-99");
x.send();
const y = new FakeXHR();            // async request, no Range header
y.responseType = "arraybuffer";
y.open("GET", "https://example.org/b.parquet", true);
y.send();
await new Promise((r) => setTimeout(r, 10));
await self2.fetch("https://example.org/m.wasm");

console.log(JSON.stringify(sent.map((e) => ({ kind: e.kind, range: e.range, status: e.status, bytes: e.bytes, hasMs: typeof e.ms === "number" }))));
