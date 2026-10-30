// Cold-load timing of the dashboard pages in real (headless) Chrome.
//
// For every page and every run: start a fresh Chrome with an empty profile (no
// HTTP cache, no storage), open the page, and wait for the page to set
// <body data-ready> (lib/dash.js, markReady). The page also writes
// data-ready-ms: milliseconds since the navigation started until its first
// chart or table was on screen. That number is the time reported. The request
// waterfall (what was fetched, when, how many bytes) is recorded for every run.
//
// The site in dashboard/_site is served from 127.0.0.1; the data and the
// libraries come from the real Hugging Face and jsDelivr hosts, so a run needs
// the network. Nothing is uploaded and no credentials are used.
//
// Usage (needs node 22+ and Google Chrome or Chromium; no npm packages):
//   node scripts/time_dashboard.mjs [--runs 3] [--pages sector,star,signal]
//        [--tic 436639526] [--site dashboard/_site] [--json out.json]
//        [--limit page=ms ...] [--timeout 30000] [--chrome /path/to/chrome]
//        [--waterfall] [--cache-off]
// Exit codes: 0 PASS, 1 FAIL (a page's median is over its limit), 2 usage,
// 3 INDETERMINATE (no Chrome, no site, a page never became ready or showed an
// error: nothing can be said about it). Limits live in dashboard_timing_judge.mjs.
// Record the result in plans/run_log.csv with scripts/record_dashboard_timing.R.
import { spawn } from "node:child_process";
import { existsSync, mkdtempSync, readFileSync, writeFileSync, statSync } from "node:fs";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { stopChrome } from "./dashboard_timing_chrome.mjs";
import { EXIT_CODE, LIMITS, formatTable, judge } from "./dashboard_timing_judge.mjs";

const HERE = path.dirname(fileURLToPath(import.meta.url));
// A star with a light curve and several signals in the hosted sample; any id in
// the sample works (--tic). It names a test subject, not a data value.
const DEFAULT_TIC = "436639526";
const CHROME_CANDIDATES = [
  process.env.CHROME,
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
  "/usr/bin/google-chrome", "/usr/bin/chromium", "/usr/bin/chromium-browser",
].filter(Boolean);
const POLL_MS = 40;

function usage(msg) {
  if (msg) console.error(`time_dashboard.mjs: ${msg}`);
  console.error("usage: node scripts/time_dashboard.mjs [--runs N] [--pages sector,star,signal] [--tic ID] [--site DIR] [--json FILE] [--limit page=ms] [--timeout MS] [--chrome PATH] [--waterfall] [--cache-off]");
  process.exit(2);
}

function parseArgs(argv) {
  const o = { runs: 3, pages: ["sector", "star", "signal"], tic: DEFAULT_TIC, site: path.join(HERE, "..", "dashboard", "_site"), json: null, limits: {}, timeout: 30000, chrome: null, waterfall: false, cacheOff: false };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    const val = () => { if (i + 1 >= argv.length) usage(`${a} needs a value`); return argv[++i]; };
    if (a === "--runs") o.runs = Number(val());
    else if (a === "--pages") o.pages = val().split(",").filter(Boolean);
    else if (a === "--tic") o.tic = val();
    else if (a === "--site") o.site = val();
    else if (a === "--json") o.json = val();
    else if (a === "--timeout") o.timeout = Number(val());
    else if (a === "--chrome") o.chrome = val();
    else if (a === "--waterfall") o.waterfall = true;
    else if (a === "--cache-off") o.cacheOff = true;
    else if (a === "--limit") {
      const m = /^([a-z]+)=([0-9]+)$/.exec(val());
      if (!m) usage("--limit needs page=ms, e.g. star=2000");
      o.limits[m[1]] = Number(m[2]);
    } else usage(`unknown argument ${a}`);
  }
  if (!Number.isInteger(o.runs) || o.runs < 1) usage("--runs must be a positive integer");
  if (!Number.isFinite(o.timeout) || o.timeout < 1000) usage("--timeout must be at least 1000 ms");
  if (!/^[0-9]+$/.test(o.tic)) usage("--tic must be a plain integer");
  for (const p of o.pages) if (!(p in LIMITS)) usage(`unknown page ${p}; pages are ${Object.keys(LIMITS).join(", ")}`);
  for (const p of Object.keys(o.limits)) if (!(p in LIMITS)) usage(`--limit names unknown page ${p}`);
  return o;
}

const pagePath = (page, tic) => ({
  sector: "index.html",
  star: `star.html?tic=${tic}`,
  signal: `signal.html?tic=${tic}&rank=1`,
}[page]);

// ---- a tiny static server for the rendered site ---------------------------------------
const MIME = { ".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".mjs": "text/javascript; charset=utf-8", ".css": "text/css; charset=utf-8", ".csv": "text/csv; charset=utf-8", ".json": "application/json", ".svg": "image/svg+xml", ".woff2": "font/woff2", ".wasm": "application/wasm" };

function serve(root) {
  const base = path.resolve(root);
  const server = createServer((req, res) => {
    const url = new URL(req.url, "http://127.0.0.1");
    const rel = decodeURIComponent(url.pathname === "/" ? "/index.html" : url.pathname);
    const file = path.resolve(base, "." + rel);
    if (file !== base && !file.startsWith(base + path.sep)) { res.writeHead(403).end("forbidden"); return; }
    let ok = false;
    try { ok = statSync(file).isFile(); } catch (_) { ok = false; }
    if (!ok) { res.writeHead(404).end("not found"); return; }
    res.writeHead(200, { "content-type": MIME[path.extname(file)] || "application/octet-stream", "cache-control": "no-store" });
    res.end(readFileSync(file));
  });
  return new Promise((resolve, reject) => {
    server.once("error", reject);
    server.listen(0, "127.0.0.1", () => resolve({ server, origin: `http://127.0.0.1:${server.address().port}` }));
  });
}

// ---- Chrome DevTools Protocol over a WebSocket (node's built-in) ----------------------------
class Cdp {
  constructor(ws) {
    this.ws = ws; this.nextId = 0; this.pending = new Map(); this.listeners = [];
    ws.addEventListener("message", (ev) => {
      const m = JSON.parse(ev.data);
      if (m.id !== undefined && this.pending.has(m.id)) {
        const { resolve, reject } = this.pending.get(m.id);
        this.pending.delete(m.id);
        if (m.error) reject(new Error(`${m.error.message}`)); else resolve(m.result);
      } else if (m.method) for (const f of this.listeners) f(m);
    });
  }
  static open(url) {
    return new Promise((resolve, reject) => {
      const ws = new WebSocket(url);
      ws.addEventListener("open", () => resolve(new Cdp(ws)));
      ws.addEventListener("error", () => reject(new Error(`cannot connect to ${url}`)));
    });
  }
  send(method, params = {}) {
    const id = ++this.nextId;
    return new Promise((resolve, reject) => { this.pending.set(id, { resolve, reject }); this.ws.send(JSON.stringify({ id, method, params })); });
  }
  on(f) { this.listeners.push(f); }
  close() { try { this.ws.close(); } catch (_) { /* already closed */ } }
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function findChrome(explicit) {
  for (const c of explicit ? [explicit] : CHROME_CANDIDATES) if (existsSync(c)) return c;
  return null;
}

async function launch(chrome) {
  const dir = mkdtempSync(path.join(tmpdir(), "astro-chrome-"));
  const proc = spawn(chrome, ["--headless=new", "--remote-debugging-port=0", `--user-data-dir=${dir}`, "--no-first-run", "--no-default-browser-check", "--disable-extensions", "--window-size=1280,900", "about:blank"], { stdio: "ignore", detached: true });   // own process group: stopChrome ends Chrome and its helpers together
  let exited = false;
  proc.once("exit", () => { exited = true; });
  const portFile = path.join(dir, "DevToolsActivePort");
  const deadline = Date.now() + 15000;
  while (!existsSync(portFile)) {
    if (exited || Date.now() > deadline) { await stopChrome({ proc, dir }); throw new Error("Chrome did not open its debugging port"); }
    await sleep(50);
  }
  const port = readFileSync(portFile, "utf8").split("\n")[0].trim();
  let target = null;
  while (!target && Date.now() < deadline) {
    try {
      const list = await (await fetch(`http://127.0.0.1:${port}/json/list`)).json();
      target = list.find((t) => t.type === "page");
    } catch (_) { /* not up yet */ }
    if (!target) await sleep(50);
  }
  if (!target) { await stopChrome({ proc, dir }); throw new Error("Chrome has no page to drive"); }
  const version = await (await fetch(`http://127.0.0.1:${port}/json/version`)).json();
  return { proc, dir, wsUrl: target.webSocketDebuggerUrl, version: version.Browser };
}

// Host and path only: a redirect target carries a signed query string.
const clean = (u) => { try { const x = new URL(u); return `${x.host}${x.pathname}`; } catch (_) { return "(unparsable)"; } };

// One cold load of `url`. Returns {ms, error, bytes, requests, chrome}.
async function coldLoad(url, o, chrome) {
  const tStart = Date.now();
  const b = await launch(chrome);
  const launchMs = Date.now() - tStart;
  let tReady = null;
  const phases = {};   // filled in when the run ends: where the wall time went
  let cdp;
  try {
    cdp = await Cdp.open(b.wsUrl);
    const reqs = [];
    const byId = new Map();
    let t0 = null;
    let lastError = null;
    cdp.on((m) => {
      const p = m.params;
      if (m.method === "Network.requestWillBeSent") {
        if (t0 === null) t0 = p.timestamp;
        const r = { url: clean(p.request.url), range: p.request.headers.Range || p.request.headers.range || null, start: (p.timestamp - t0) * 1000, end: null, status: null, bytes: null, failed: null };
        if (p.redirectResponse && byId.has(p.requestId)) { const prev = byId.get(p.requestId); prev.end = (p.timestamp - t0) * 1000; prev.status = p.redirectResponse.status; }
        byId.set(p.requestId, r);
        reqs.push(r);
      } else if (m.method === "Network.responseReceived" && byId.has(p.requestId)) {
        byId.get(p.requestId).status = p.response.status;
      } else if (m.method === "Network.loadingFinished" && byId.has(p.requestId)) {
        const r = byId.get(p.requestId); r.end = (p.timestamp - t0) * 1000; r.bytes = p.encodedDataLength;
      } else if (m.method === "Network.loadingFailed" && byId.has(p.requestId)) {
        const r = byId.get(p.requestId); r.end = (p.timestamp - t0) * 1000; r.failed = p.errorText;
      } else if (m.method === "Runtime.exceptionThrown") {
        lastError = p.exceptionDetails.exception?.description || p.exceptionDetails.text;
      }
    });
    await cdp.send("Network.enable");
    // Cold = a fresh profile with an empty cache, as a first-time visitor has. The
    // cache itself stays on (a real browser uses it within one page load);
    // --cache-off turns it off to see the cost of every repeated request.
    if (o.cacheOff) await cdp.send("Network.setCacheDisabled", { cacheDisabled: true });
    await cdp.send("Runtime.enable");
    await cdp.send("Page.enable");
    await cdp.send("Page.navigate", { url });
    const deadline = Date.now() + o.timeout;
    const probe = "document.body && document.body.dataset.ready ? JSON.stringify({ ready: document.body.dataset.ready, ms: Number(document.body.dataset.readyMs), error: (document.querySelector('.error') || {}).textContent || null, marks: performance.getEntriesByType('mark').map((m) => [m.name, Math.round(m.startTime)]) }) : ''";
    while (Date.now() < deadline) {
      let got = "";
      try { got = (await cdp.send("Runtime.evaluate", { expression: probe, returnByValue: true })).result.value; } catch (_) { got = ""; }   // no document yet during navigation
      if (got) {
        const s = JSON.parse(got);
        const finished = reqs.filter((r) => r.bytes !== null);
        const bytes = finished.reduce((a, r) => a + r.bytes, 0);
        const snapshot = reqs.map((r) => ({ ...r }));
        tReady = Date.now();
        if (s.ready === "1") return { ms: s.ms, error: null, bytes, marks: s.marks, requests: snapshot, chrome: b.version, phases };
        return { ms: null, error: `the page showed an error: ${s.error || lastError || "no message"}`, bytes, marks: s.marks, requests: snapshot, chrome: b.version, phases };
      }
      await sleep(POLL_MS);
    }
    return { ms: null, error: `the page was not ready after ${o.timeout} ms${lastError ? `; last script error: ${lastError}` : ""}`, bytes: null, requests: reqs, chrome: b.version, phases };
  } finally {
    if (cdp) cdp.close();
    // Housekeeping after the measurement: stopChrome never throws, so it cannot
    // replace a timing (or the reason a run has none) with a cleanup error.
    const tStop = Date.now();
    await stopChrome(b);
    phases.launch_ms = launchMs;
    phases.load_ms = (tReady ?? tStop) - tStart - launchMs;
    phases.stop_ms = Date.now() - tStop;
  }
}

function waterfallText(requests) {
  const rows = requests.slice().sort((a, b) => a.start - b.start).map((r) => {
    const end = r.end === null ? "open" : String(Math.round(r.end));
    const what = `${r.url}${r.range ? ` [${r.range}]` : ""}`;
    return `${String(Math.round(r.start)).padStart(6)} -> ${end.padStart(6)} ms  ${r.status ?? (r.failed ? "fail" : "?")}  ${r.bytes === null ? "" : `${r.bytes} B`}  ${what}`;
  });
  return rows.join("\n");
}

async function main() {
  const o = parseArgs(process.argv.slice(2));
  const chrome = findChrome(o.chrome);
  if (!chrome) { console.error("INDETERMINATE: no Chrome or Chromium found (set CHROME or pass --chrome)"); process.exit(EXIT_CODE.INDETERMINATE); }
  if (!existsSync(path.join(o.site, "index.html"))) { console.error(`INDETERMINATE: no rendered site in ${o.site}; run scripts/build_dashboard.R first`); process.exit(EXIT_CODE.INDETERMINATE); }
  const { server, origin } = await serve(o.site);
  const started = new Date().toISOString().replace(/\.\d+Z$/, "Z");
  const limits = {};
  for (const p of o.pages) limits[p] = { ...LIMITS[p], ...(o.limits[p] !== undefined ? { limitMs: o.limits[p] } : {}) };
  const pages = [];
  try {
    for (const page of o.pages) {
      const runs = [];
      for (let k = 1; k <= o.runs; k++) {
        let r;
        try { r = await coldLoad(`${origin}/${pagePath(page, o.tic)}`, o, chrome); }
        catch (err) { r = { ms: null, error: err.message, bytes: null, requests: [], chrome: null }; }
        runs.push({ run: k, ...r });
        console.error(`${page} run ${k}: ${r.ms === null ? `no time (${r.error})` : `${r.ms} ms, ${r.bytes} bytes`}${r.marks && r.marks.length ? `; ${r.marks.map(([n, t]) => `${n} ${t}`).join(", ")}` : ""}${r.phases ? ` [wall: launch ${r.phases.launch_ms} ms, load ${r.phases.load_ms} ms, stop ${r.phases.stop_ms} ms]` : ""}`);
        if (o.waterfall && r.requests.length) console.error(waterfallText(r.requests));
      }
      pages.push({ page, runs });
    }
  } finally {
    server.close();
  }
  const judged = judge(pages.map((p) => ({ page: p.page, runs: p.runs })), limits);
  console.log(formatTable(judged, Object.fromEntries(pages.map((p) => [p.page, p.runs]))));
  for (const p of judged.pages) if (p.status !== "PASS") console.log(`${p.page}: ${p.status}: ${p.reason}`);
  console.log(`verdict: ${judged.verdict}`);
  if (o.json) {
    const result = { started_utc: started, tic: o.tic, chrome: pages.flatMap((p) => p.runs).find((r) => r.chrome)?.chrome ?? null, verdict: judged.verdict,
      pages: judged.pages.map((j) => ({ ...j, runs: pages.find((p) => p.page === j.page).runs })) };
    writeFileSync(o.json, JSON.stringify(result, null, 1));
  }
  process.exit(EXIT_CODE[judged.verdict]);
}

main().catch((err) => { console.error(`INDETERMINATE: ${err.message}`); process.exit(EXIT_CODE.INDETERMINATE); });
