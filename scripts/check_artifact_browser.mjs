// Open the built artifact folder in headless Chrome and check what a viewer sees.
// Serves dashboard/_artifact/ on 127.0.0.1, opens every page by its #fragment, and
// writes one row per check to a CSV (default plans/artifact_browser_check.csv):
//   check, page, result (PASS | FAIL | INDETERMINATE), detail, utc
// Checks: no console error or failed request on any page; the page drew a chart
// or table from the snapshot; a glossary link lands on its term; A+ and A- change
// the computed font size and the size survives a reload; the default size is used
// when the saved one is from an older default; no horizontal scroll at 400 px; no
// request to any host but the allowed ones.
// Usage: node scripts/check_artifact_browser.mjs [--dir DIR] [--csv FILE]
// Exit codes: 0 every check passed, 1 a check failed, 3 INDETERMINATE (no Chrome).
import { createServer } from "node:http";
import { readFileSync, existsSync, writeFileSync } from "node:fs";
import path from "node:path";
import { Cdp, CHROME, launch, sleep, stopChrome } from "./cdp_client.mjs";

const argv = process.argv.slice(2);
const opt = (name, dflt) => (argv.includes(name) ? argv[argv.indexOf(name) + 1] : dflt);
const DIR = path.resolve(opt("--dir", "dashboard/_artifact"));
const CSV = opt("--csv", "plans/artifact_browser_check.csv");
const ALLOWED_HOSTS = ["127.0.0.1", "cdn.jsdelivr.net", "fonts.googleapis.com", "fonts.gstatic.com"];
const TYPES = { ".html": "text/html", ".js": "text/javascript", ".json": "application/json", ".csv": "text/csv" };   // the host serves no other type here (R/dashboard_artifact.R ARTIFACT_SERVED_EXT)
const rows = [];
const record = (check, page, result, detail = "") => {
  rows.push({ check, page, result, detail: String(detail).replace(/\s+/g, " ").slice(0, 300), utc: new Date().toISOString().slice(0, 19) + "Z" });
  console.log(`${result.padEnd(14)} ${check} ${page} ${rows[rows.length - 1].detail}`);
};

if (!CHROME) { console.error("INDETERMINATE: no Chrome found (set CHROME)"); process.exit(3); }
if (!existsSync(path.join(DIR, "index.html"))) { console.error(`no ${DIR}/index.html: build the artifact first`); process.exit(2); }

// The host wraps the page content in a document skeleton; this stands in for it.
// PLANT_OVERFLOW=1 adds a 1200 px wide block, to show the 400 px check can fail.
const hostPage = (content) => `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"></head><body>${content}${process.env.PLANT_OVERFLOW ? '<div style="width:1200px;height:5px"></div>' : ""}</body></html>`;
const server = createServer((req, res) => {
  const rel = decodeURIComponent(new URL(req.url, "http://x").pathname).replace(/^\/+/, "") || "index.html";
  const file = path.join(DIR, rel);
  if (!file.startsWith(DIR) || !existsSync(file)) { res.writeHead(404); res.end("not found"); return; }
  if (!TYPES[path.extname(file)]) { res.writeHead(415); res.end("the host would not serve this type"); return; }
  res.writeHead(200, { "content-type": TYPES[path.extname(file)] });
  if (rel === "index.html") { res.end(hostPage(readFileSync(file, "utf8"))); return; }
  res.end(readFileSync(file));
});
await new Promise((ok) => server.listen(0, "127.0.0.1", ok));
const BASE = `http://127.0.0.1:${server.address().port}/index.html`;

const b = await launch();
const cdp = await Cdp.open(b.ws);
let problems = [];       // console errors and failed requests since the last reset
const hosts = new Set();
cdp.onEvent((method, p) => {
  if (method === "Runtime.exceptionThrown") problems.push(`exception: ${p.exceptionDetails.text} ${(p.exceptionDetails.exception || {}).description || ""}`);
  if (method === "Runtime.consoleAPICalled" && p.type === "error") problems.push(`console.error: ${p.args.map((a) => a.value ?? a.description ?? "").join(" ")}`);
  if (method === "Log.entryAdded" && p.entry.level === "error") problems.push(`log: ${p.entry.text} ${p.entry.url || ""}`);
  if (method === "Network.requestWillBeSent") hosts.add(new URL(p.request.url).hostname);
  if (method === "Network.loadingFailed" && !p.canceled) problems.push(`request failed: ${p.errorText}`);
});
await cdp.send("Runtime.enable"); await cdp.send("Page.enable"); await cdp.send("Log.enable"); await cdp.send("Network.enable");

async function open(hash, width = 1280) {
  await cdp.send("Emulation.setDeviceMetricsOverride", { width, height: 900, deviceScaleFactor: 1, mobile: false });
  await cdp.send("Page.navigate", { url: "about:blank" });
  await sleep(100);
  problems = [];
  await cdp.send("Page.navigate", { url: `${BASE}${hash}` });
  for (let i = 0; i < 200; i++) { if ((await cdp.eval("document.readyState")) === "complete") break; await sleep(50); }
}
const PAGE_STATE = `(() => {
  const s = document.querySelector('.page.active');
  if (!s) return { none: true };
  const err = s.querySelector('.error');
  return { id: s.id, svg: s.querySelectorAll('figure svg').length, rows: s.querySelectorAll('figure table tbody tr, table.data tbody tr').length,
    terms: s.querySelectorAll('article.term').length, loading: !!s.querySelector('.loading'), error: err ? err.textContent : null };
})()`;
async function settle(ms = 60000) {
  const end = Date.now() + ms;
  let s = null;
  while (Date.now() < end) {
    s = await cdp.eval(PAGE_STATE);
    if (s && !s.none && !s.loading && (s.error || s.svg > 0 || s.rows > 0 || s.terms > 0)) { await sleep(300); return await cdp.eval(PAGE_STATE); }
    await sleep(100);
  }
  return s;
}
const fontPx = () => cdp.eval("parseFloat(getComputedStyle(document.documentElement).fontSize)");
const storedSize = () => cdp.eval("[localStorage.getItem('astro-fs'), localStorage.getItem('astro-fs-default-version')].join('/')");

try {
  // ---- every page opens, draws from the snapshot, and logs no error
  const first = await (async () => { await open("#star"); const s = await settle(); return s; })();
  const starHash = await cdp.eval("location.hash");
  const tic = (/^#star-([0-9]+)$/.exec(starHash) || [])[1];
  record("default star chosen", "star", tic ? "PASS" : "FAIL", starHash);
  const pages = [["sector", "#sector"], ["star", "#star"], ["signal", `#signal-${tic}-1`], ["control", "#control"],
    ["calibration", "#calibration"], ["glossary", "#glossary"], ["details", "#details"]];
  for (const [name, hash] of pages) {
    await open(hash);
    const s = await settle();
    const drew = s && !s.none && !s.error && (s.svg > 0 || s.rows > 0 || s.terms > 0) && s.id === `page-${name}`;
    record("page draws from the snapshot", name, drew ? "PASS" : "FAIL", JSON.stringify(s));
    record("no console error or failed request", name, problems.length === 0 ? "PASS" : "FAIL", problems.join(" | "));
    if (name === "star" || name === "signal") record("a chart (svg) is on the page", name, s && s.svg > 0 ? "PASS" : "FAIL", `svg=${s && s.svg}`);
  }
  void first;

  // ---- a glossary link lands on its term (clicked on the sector page)
  await open("#sector");
  await settle();
  const clicked = await cdp.eval(`(() => { const a = document.querySelector('.page.active a.gl'); if (!a) return null; const h = a.getAttribute('href'); a.click(); return h; })()`);
  await sleep(800);
  const landed = await cdp.eval(`(() => { const id = location.hash.slice(1); const t = document.getElementById(id); if (!t) return { id, found: false };
    const r = t.getBoundingClientRect(); const art = t.closest('article.term') || t;
    return { id, found: true, glossaryActive: !!document.querySelector('#page-glossary.active'), visible: r.height > 0 && r.top >= 0 && r.top < innerHeight, marked: art.classList.contains('is-target') }; })()`);
  record("a glossary link from a page lands on its term", "sector->glossary", clicked && landed.found && landed.glossaryActive && landed.visible && landed.marked ? "PASS" : "FAIL", `${clicked} ${JSON.stringify(landed)}`);
  // and by address, in a term of another tab (the last category)
  const lastTerm = await (async () => { await open("#glossary"); await settle(); return cdp.eval("Array.from(document.querySelectorAll('article.term')).pop().id"); })();
  await open(`#${lastTerm}`);
  await settle();
  await sleep(500);
  const direct = await cdp.eval(`(() => { const t = document.getElementById(${JSON.stringify(lastTerm)}); const r = t.getBoundingClientRect();
    return { visible: r.height > 0 && r.top >= 0 && r.top < innerHeight, marked: t.classList.contains('is-target') }; })()`);
  record("an address #term-<id> opens the glossary at that term and its tab", lastTerm, direct.visible && direct.marked ? "PASS" : "FAIL", JSON.stringify(direct));

  // ---- text size: default, A+ / A-, persistence, default-version guard
  await open("#sector");
  await cdp.eval("localStorage.clear()");
  await open("#sector");
  const base = await fontPx();
  record("default text size", "sector", base === 19 ? "PASS" : "FAIL", `${base}px`);
  await cdp.eval("document.getElementById('fs-inc').click()");
  const up = await fontPx();
  record("A+ makes the text one step larger", "sector", up === base + 1 ? "PASS" : "FAIL", `${base} -> ${up}`);
  await open("#sector");
  const kept = await fontPx();
  record("the chosen size survives a reload", "sector", kept === up ? "PASS" : "FAIL", `${kept}px, stored ${await storedSize()}`);
  await cdp.eval("document.getElementById('fs-dec').click(); document.getElementById('fs-dec').click()");
  const down = await fontPx();
  record("A- makes the text smaller", "sector", down === up - 2 ? "PASS" : "FAIL", `${up} -> ${down}`);
  await cdp.eval("for (let i = 0; i < 20; i++) document.getElementById('fs-dec').click()");
  const floor = await fontPx();
  record("A- stops at the minimum", "sector", floor === 13 && await cdp.eval("document.getElementById('fs-dec').disabled") ? "PASS" : "FAIL", `${floor}px`);
  await cdp.eval("for (let i = 0; i < 20; i++) document.getElementById('fs-inc').click()");
  const ceil = await fontPx();
  record("A+ stops at the maximum", "sector", ceil === 24 && await cdp.eval("document.getElementById('fs-inc').disabled") ? "PASS" : "FAIL", `${ceil}px`);
  await cdp.eval("localStorage.setItem('astro-fs', '15'); localStorage.setItem('astro-fs-default-version', '0')");
  await open("#sector");
  const stale = await fontPx();
  record("a size saved against an older default is replaced by the default", "sector", stale === 19 ? "PASS" : "FAIL", `${stale}px`);
  // text in a chart follows the setting
  await cdp.eval("localStorage.clear()");
  await open("#star"); await settle();
  const chartText = async () => cdp.eval("parseFloat(getComputedStyle(document.querySelector('.page.active .plot-host svg text')).fontSize)");
  const t19 = await chartText();
  await cdp.eval("for (let i = 0; i < 5; i++) document.getElementById('fs-inc').click()");
  const t24 = await chartText();
  record("chart text follows the text size", "star", t24 > t19 ? "PASS" : "FAIL", `${t19}px -> ${t24}px`);

  // ---- remembered tab
  await cdp.eval("localStorage.clear()");
  await open("#sector"); await settle();
  await cdp.eval("document.querySelectorAll('.page.active [role=tab]')[1].click()");
  await sleep(300);
  await open("#sector"); await settle();
  const sel = await cdp.eval("Array.from(document.querySelectorAll('.page.active [role=tab]')).findIndex((t) => t.getAttribute('aria-selected') === 'true')");
  record("the chosen tab is remembered", "sector", sel === 1 ? "PASS" : "FAIL", `selected tab index ${sel}`);

  // ---- no horizontal scroll at phone width, at the default and the largest size
  for (const [name, hash] of pages) {
    for (const size of [null, 24]) {
      await cdp.eval("localStorage.clear()");
      if (size) await cdp.eval(`localStorage.setItem('astro-fs', '${size}'); localStorage.setItem('astro-fs-default-version', '1')`);
      await open(hash, 400);
      await settle();
      const w = await cdp.eval("({ scroll: document.documentElement.scrollWidth, body: document.body.scrollWidth, inner: innerWidth })");
      record(`no horizontal scroll at 400 px${size ? ` with ${size} px text` : ""}`, name, w.scroll <= 400 && w.body <= 400 ? "PASS" : "FAIL", JSON.stringify(w));
    }
  }

  // ---- only allowed hosts were requested
  const bad = [...hosts].filter((h) => !ALLOWED_HOSTS.includes(h));
  record("requests went only to allowed hosts", "all", bad.length === 0 ? "PASS" : "FAIL", `hosts: ${[...hosts].join(", ")}`);
} finally {
  cdp.close();
  await stopChrome(b);
  server.close();
}
writeFileSync(CSV, ["check,page,result,detail,utc", ...rows.map((r) => [r.check, r.page, r.result, r.detail, r.utc].map((x) => `"${String(x).replace(/"/g, '""')}"`).join(","))].join("\n") + "\n");
const failed = rows.filter((r) => r.result !== "PASS");
console.log(`${rows.length - failed.length} of ${rows.length} checks passed; wrote ${CSV}`);
process.exit(failed.length ? 1 : 0);
