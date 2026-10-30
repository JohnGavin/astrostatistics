// Open one dashboard page in headless Chrome, open every tab, and report what
// is on screen: the chips, and per tab whether a chart (svg) or table drew, its
// caption, and any error box. Used to check a page against a locally served
// staged copy of the data before upload, e.g. (plans/0011):
//   python3 scripts/serve_browser.py 8766 --static-dir dashboard/_site --data-dir data/hf_stage_1c-control
//   node scripts/check_page_chrome.mjs "http://127.0.0.1:8766/control.html?data=local" --png-dir /tmp/shots
// Needs node 22+ (built-in WebSocket) and Chrome; no npm packages. Libraries
// (duckdb-wasm, Observable Plot) still come from their CDN.
// Exit codes: 0 every tab drew and none shows an error; 1 a tab shows an error
// or drew nothing; 2 usage; 3 INDETERMINATE (no Chrome, or the page never set
// <body data-ready>).
import { spawn } from "node:child_process";
import { existsSync, mkdtempSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { stopChrome } from "./dashboard_timing_chrome.mjs";

const CHROME = [process.env.CHROME, "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
  "/usr/bin/google-chrome", "/usr/bin/chromium"].filter(Boolean).find((c) => existsSync(c));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function usage(msg) {
  if (msg) console.error(`check_page_chrome.mjs: ${msg}`);
  console.error("usage: node scripts/check_page_chrome.mjs <url> [--png-dir DIR] [--timeout MS]");
  process.exit(2);
}
const argv = process.argv.slice(2);
if (argv.length < 1 || argv[0].startsWith("--")) usage("a page URL is required");
const opts = { url: argv[0], pngDir: null, timeout: 60000 };
for (let i = 1; i < argv.length; i++) {
  if (argv[i] === "--png-dir") opts.pngDir = argv[++i];
  else if (argv[i] === "--timeout") opts.timeout = Number(argv[++i]);
  else usage(`unknown argument ${argv[i]}`);
}
if (!/^http:\/\/(127\.0\.0\.1|localhost):[0-9]+\//.test(opts.url)) usage("the URL must be a page on 127.0.0.1 or localhost");
if (!CHROME) { console.error("INDETERMINATE: no Chrome found (set CHROME)"); process.exit(3); }

class Cdp {
  constructor(ws) {
    this.ws = ws; this.id = 0; this.wait = new Map();
    ws.addEventListener("message", (ev) => {
      const m = JSON.parse(ev.data);
      if (m.id !== undefined && this.wait.has(m.id)) {
        const { ok, no } = this.wait.get(m.id); this.wait.delete(m.id);
        if (m.error) no(new Error(m.error.message)); else ok(m.result);
      }
    });
  }
  static open(url) {
    return new Promise((ok, no) => {
      const ws = new WebSocket(url);
      ws.addEventListener("open", () => ok(new Cdp(ws)));
      ws.addEventListener("error", () => no(new Error(`cannot connect to ${url}`)));
    });
  }
  send(method, params = {}) {
    const id = ++this.id;
    return new Promise((ok, no) => { this.wait.set(id, { ok, no }); this.ws.send(JSON.stringify({ id, method, params })); });
  }
  async eval(expr) {
    try { return (await this.send("Runtime.evaluate", { expression: expr, returnByValue: true, awaitPromise: true })).result.value; } catch (_) { return null; }
  }
  close() { try { this.ws.close(); } catch (_) { /* closed */ } }
}

async function launch() {
  const dir = mkdtempSync(path.join(tmpdir(), "astro-check-"));
  const proc = spawn(CHROME, ["--headless=new", "--remote-debugging-port=0", `--user-data-dir=${dir}`, "--no-first-run",
    "--no-default-browser-check", "--disable-extensions", "--window-size=1280,1400", "about:blank"], { stdio: "ignore", detached: true });
  const portFile = path.join(dir, "DevToolsActivePort");
  const deadline = Date.now() + 15000;
  while (!existsSync(portFile)) {
    if (Date.now() > deadline) { await stopChrome({ proc, dir }); throw new Error("Chrome did not open its debugging port"); }
    await sleep(50);
  }
  const port = readFileSync(portFile, "utf8").split("\n")[0].trim();
  let target = null;
  while (!target && Date.now() < deadline) {
    try { target = (await (await fetch(`http://127.0.0.1:${port}/json/list`)).json()).find((t) => t.type === "page"); } catch (_) { /* not up yet */ }
    if (!target) await sleep(50);
  }
  if (!target) { await stopChrome({ proc, dir }); throw new Error("Chrome has no page"); }
  return { proc, dir, ws: target.webSocketDebuggerUrl };
}

// What one open tab shows: a chart (svg in the panel), a table, a caption, an error.
const PANEL = `(() => {
  const p = document.querySelector('[role=tabpanel]');
  if (!p) return null;
  const err = p.querySelector('.error');
  const loading = p.querySelector('.loading');
  return { svg: p.querySelectorAll('figure svg').length, rows: p.querySelectorAll('figure table tbody tr').length,
           caption: (p.querySelector('figcaption') || {}).textContent || null,
           figureText: ((p.querySelector('figure') || {}).textContent || '').slice(0, 1500),
           error: err ? err.textContent : null, loading: !!loading };
})()`;

async function settle(cdp, ms) {
  const end = Date.now() + ms;
  let s = null;
  while (Date.now() < end) {
    s = await cdp.eval(PANEL);
    if (s && !s.loading && (s.error || s.svg > 0 || s.rows > 0)) return s;
    await sleep(100);
  }
  return s;
}

const b = await launch();
let cdp;
let status = 0;
const report = { url: opts.url, chips: null, tabs: [] };
try {
  cdp = await Cdp.open(b.ws);
  await cdp.send("Runtime.enable");
  await cdp.send("Page.enable");
  await cdp.send("Page.navigate", { url: opts.url });
  const deadline = Date.now() + opts.timeout;
  let ready = null;
  while (Date.now() < deadline && !ready) {
    ready = await cdp.eval("document.body && document.body.dataset.ready || null");
    if (!ready) await sleep(100);
  }
  if (!ready) { console.error(`INDETERMINATE: the page did not set data-ready within ${opts.timeout} ms`); status = 3; }
  else {
    await sleep(500);
    report.ready = ready;
    report.chips = await cdp.eval("(document.querySelector('#chips') || {}).textContent || null");
    const tabs = await cdp.eval("Array.from(document.querySelectorAll('[role=tab]')).map((b) => ({ id: b.id, label: b.textContent }))");
    if (opts.pngDir) mkdirSync(opts.pngDir, { recursive: true });
    for (const t of tabs || []) {
      await cdp.eval(`document.getElementById(${JSON.stringify(t.id)}).click()`);
      const s = await settle(cdp, 30000);
      report.tabs.push({ ...t, ...s });
      if (!s || s.error || (s.svg === 0 && s.rows === 0)) status = 1;
      if (opts.pngDir) {
        const shot = await cdp.send("Page.captureScreenshot", { format: "png", captureBeyondViewport: true });
        writeFileSync(path.join(opts.pngDir, `${t.id}.png`), Buffer.from(shot.data, "base64"));
      }
    }
  }
} finally {
  if (cdp) cdp.close();
  await stopChrome(b);
}
console.log(JSON.stringify(report, null, 2));
process.exit(status);
