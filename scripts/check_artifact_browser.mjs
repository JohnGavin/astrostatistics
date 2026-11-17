// Open the built artifact folder in headless Chrome and check what a viewer sees.
// Serves dashboard/_artifact/ on 127.0.0.1, opens every page by its #fragment, and
// writes one row per check to a CSV (default plans/artifact_browser_check.csv):
//   check, page, result (PASS | FAIL | INDETERMINATE), detail, utc
// Checks: no console error or failed request on any page; the page drew a chart
// or table from the snapshot; a glossary link lands on its term; A+ and A- change
// the computed font size and the size survives a reload; the default size is used
// when the saved one is from an older default; no horizontal scroll at 400 px; no
// request to any host but the allowed ones; and, from what the engine computed on
// every page and every tab, at 1280 and 400 px: no text under 12 pt (16 px), every
// technical label a glossary link whose hover popup opens, and text contrast in the
// light and the dark theme (scripts/artifact_page_probes.mjs).
// Env: PLANT_OVERFLOW=1 adds a 1200 px block, PLANT_SMALL_FONT=1 sets one caption
// to 11 px, PLANT_LOW_CONTRAST=1 gives the captions a low-contrast colour: each
// shows its check can fail.
// Usage: node scripts/check_artifact_browser.mjs [--dir DIR] [--csv FILE]
// Exit codes: 0 every check passed, 1 a check failed, 3 INDETERMINATE (no Chrome).
import { createServer } from "node:http";
import { readFileSync, existsSync, writeFileSync } from "node:fs";
import path from "node:path";
import { Cdp, CHROME, launch, sleep, stopChrome } from "./cdp_client.mjs";
import { FONT_PROBE, CONTRAST_PROBE, labelProbe, MIN_FONT_PX } from "./artifact_page_probes.mjs";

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
const PLANTED_CSS = (process.env.PLANT_SMALL_FONT ? ".caption{font-size:11px !important}" : "") + (process.env.PLANT_LOW_CONTRAST ? ".caption{color:#bbbbbb !important}" : "");
const hostPage = (content) => `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">${PLANTED_CSS ? `<style>${PLANTED_CSS}</style>` : ""}</head><body>${content}${process.env.PLANT_OVERFLOW ? '<div style="width:1200px;height:5px"></div>' : ""}</body></html>`;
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
// The default size, and the smallest and largest the buttons allow, are read from the
// shipped files (dashboard.css token, textsize.js), not typed again here.
const pageText = readFileSync(path.join(DIR, "index.html"), "utf8");
const sizeText = readFileSync(path.join(DIR, "lib", "textsize.js"), "utf8");
const DEFAULT_PX = Number(/--fs-base:\s*([0-9.]+)px/.exec(pageText)[1]);
const sizeConst = (name) => Number(new RegExp(`${name} = ([0-9.]+);`).exec(sizeText)[1]);
const RATIO = sizeConst("RATIO"), STEPS_DOWN = sizeConst("STEPS_DOWN"), STEPS_UP = sizeConst("STEPS_UP");
const MIN_PX = Math.round(DEFAULT_PX / RATIO ** STEPS_DOWN);   // the range is relative to the stylesheet default
const MAX_PX = Math.round(DEFAULT_PX * RATIO ** STEPS_UP);
const DEFAULT_VERSION = Number(/DEFAULT_VERSION = ([0-9]+)/.exec(sizeText)[1]); // a saved size counts only with this version
const LABEL_ALLOW = Object.keys(JSON.parse(readFileSync(path.resolve(import.meta.dirname, "..", "glossary", "label_allow.json"), "utf8")).labels);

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
// the computed size of running text, not just the root: what a reader sees change
const bodyPx = () => cdp.eval("parseFloat(getComputedStyle(document.querySelector('.page.active .prose p, .page.active p, .page.active .term .body')).fontSize)");
const storedSize = () => cdp.eval("[localStorage.getItem('astro-fs'), localStorage.getItem('astro-fs-default-version')].join('/')");

try {
  // ---- every page opens, draws from the snapshot, and logs no error
  const first = await (async () => { await open("#star"); const s = await settle(); return s; })();
  const starHash = await cdp.eval("location.hash");
  const tic = (/^#star-([0-9]+)$/.exec(starHash) || [])[1];
  record("default star chosen", "star", tic ? "PASS" : "FAIL", starHash);
  const pages = [["sector", "#sector"], ["star", "#star"], ["signal", `#signal-${tic}-1`], ["control", "#control"], ["predictions", "#predictions"],
    ["calibration", "#calibration"], ["faq", "#faq"], ["quiz", "#quiz"], ["glossary", "#glossary"], ["details", "#details"]];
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
  record("default text size", "sector", base === DEFAULT_PX ? "PASS" : "FAIL", `${base}px, the stylesheet token says ${DEFAULT_PX}px`);
  const bodyBase = await bodyPx();
  await cdp.eval("document.getElementById('fs-inc').click()");
  const up = await fontPx();
  const bodyUp = await bodyPx();
  record("A+ makes the body text larger, visibly (at least 5%)", "sector", up > base && bodyUp >= bodyBase * 1.05 ? "PASS" : "FAIL", `root ${base} -> ${up}px, body text ${bodyBase} -> ${bodyUp}px`);
  await open("#sector");
  const kept = await fontPx();
  record("the chosen size survives a reload", "sector", kept === up ? "PASS" : "FAIL", `${kept}px, stored ${await storedSize()}`);
  await cdp.eval("document.getElementById('fs-dec').click(); document.getElementById('fs-dec').click()");
  const down = await fontPx();
  const bodyDown = await bodyPx();
  record("A- makes the body text smaller", "sector", down < up - 1 && bodyDown < bodyUp ? "PASS" : "FAIL", `root ${up} -> ${down}px, body text ${bodyUp} -> ${bodyDown}px`);
  // every click, from the default to both ends, changes the computed size (a click that does nothing is the fault)
  await cdp.eval("localStorage.clear()");
  await open("#sector");
  const walk = async (id, disabledAt) => {
    const seen = [await fontPx()];
    for (let i = 0; i < 30 && !(await cdp.eval(`document.getElementById('${id}').disabled`)); i++) { await cdp.eval(`document.getElementById('${id}').click()`); seen.push(await fontPx()); }
    return seen;
  };
  const upWalk = await walk("fs-inc");
  const upOk = upWalk.length >= STEPS_UP + 1 && upWalk.every((v, i) => i === 0 || v > upWalk[i - 1]) && upWalk[upWalk.length - 1] === MAX_PX;
  record("every A+ click enlarges the text, up to the maximum", "sector", upOk ? "PASS" : "FAIL", upWalk.join(" -> "));
  const downWalk = await walk("fs-dec");
  const downOk = downWalk.length >= STEPS_UP + STEPS_DOWN + 1 && downWalk.every((v, i) => i === 0 || v < downWalk[i - 1]) && downWalk[downWalk.length - 1] === MIN_PX;
  record("every A- click shrinks the text, down to the minimum", "sector", downOk ? "PASS" : "FAIL", downWalk.join(" -> "));
  await cdp.eval("localStorage.clear()");
  await open("#sector");
  await cdp.eval("for (let i = 0; i < 20; i++) document.getElementById('fs-dec').click()");
  const floor = await fontPx();
  record("A- stops at the minimum", "sector", floor === MIN_PX && await cdp.eval("document.getElementById('fs-dec').disabled") ? "PASS" : "FAIL", `${floor}px`);
  await cdp.eval("for (let i = 0; i < 20; i++) document.getElementById('fs-inc').click()");
  const ceil = await fontPx();
  record("A+ stops at the maximum", "sector", ceil === MAX_PX && await cdp.eval("document.getElementById('fs-inc').disabled") ? "PASS" : "FAIL", `${ceil}px`);
  await cdp.eval(`localStorage.setItem('astro-fs', '28'); localStorage.setItem('astro-fs-default-version', '${DEFAULT_VERSION - 1}')`);
  await open("#sector");
  const stale = await fontPx();
  record("a size saved against an older default is replaced by the default", "sector", stale === DEFAULT_PX ? "PASS" : "FAIL", `${stale}px`);
  // text in a chart follows the setting
  await cdp.eval("localStorage.clear()");
  await open("#star"); await settle();
  const chartText = async () => cdp.eval("parseFloat(getComputedStyle(document.querySelector('.page.active .plot-host svg text')).fontSize)");
  const t19 = await chartText();
  await cdp.eval("for (let i = 0; i < 2; i++) document.getElementById('fs-inc').click()");
  const t24 = await chartText();
  record("chart text follows the text size", "star", t24 > t19 ? "PASS" : "FAIL", `${t19}px -> ${t24}px`);
  record("chart text is at least 16 px at the default size", "star", t19 >= MIN_FONT_PX ? "PASS" : "FAIL", `${t19}px`);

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
    for (const size of [null, MAX_PX]) {
      await cdp.eval("localStorage.clear()");
      if (size) await cdp.eval(`localStorage.setItem('astro-fs', '${size}'); localStorage.setItem('astro-fs-default-version', '${DEFAULT_VERSION}')`);
      await open(hash, 400);
      // the largest-size run must really be at the largest size, or it only repeats the default run
      if (size) record("the saved largest size is applied", name, (await fontPx()) === size ? "PASS" : "FAIL", `${await fontPx()}px, wanted ${size}px, stored ${await storedSize()}`);
      await settle();
      const w = await cdp.eval("({ scroll: document.documentElement.scrollWidth, body: document.body.scrollWidth, inner: innerWidth })");
      record(`no horizontal scroll at 400 px${size ? ` with ${size} px text` : ""}`, name, w.scroll <= 400 && w.body <= 400 ? "PASS" : "FAIL", JSON.stringify(w));
    }
  }

  // ---- what the engine computed on every page and tab: text size, glossary labels, contrast
  const idle = async () => {
    for (let i = 0; i < 600; i++) {
      if (!(await cdp.eval("!!document.querySelector('.page.active .loading')"))) {
        await sleep(300);
        if (!(await cdp.eval("!!document.querySelector('.page.active .loading')"))) return;
      }
      await sleep(100);
    }
  };
  const tabIds = () => cdp.eval("Array.from(document.querySelectorAll('.page.active [role=tab]')).filter((t) => t.getClientRects().length > 0).map((t) => t.id)");
  const POPUP_STATE = `(() => { const p = document.querySelector('.gl-pop:not([hidden])'); if (!p) return null; const r = p.getBoundingClientRect();
    return { term: (p.querySelector('.gl-pop-term') || {}).textContent || null, links: p.querySelectorAll('a[href]').length, left: r.left, right: r.right, top: r.top, bottom: r.bottom, w: innerWidth, h: innerHeight }; })()`;
  // Move the pointer over the first element matching `sel` and wait for a glossary popup.
  const hover = async (sel) => {
    const pt = await cdp.eval(`(() => { const el = Array.from(document.querySelectorAll(${JSON.stringify(sel)})).find((e) => e.getClientRects().length > 0); if (!el) return null; el.scrollIntoView({ block: 'center', inline: 'center' });
      const r = el.getBoundingClientRect(); return { x: r.left + r.width / 2, y: r.top + r.height / 2 }; })()`);
    if (!pt) return { missing: true };
    await cdp.send("Input.dispatchMouseEvent", { type: "mouseMoved", x: 1, y: 1 });
    await sleep(450);                                   // a popup left open from before closes
    await cdp.send("Input.dispatchMouseEvent", { type: "mouseMoved", x: pt.x, y: pt.y });
    for (let i = 0; i < 40; i++) { await sleep(100); const p = await cdp.eval(POPUP_STATE); if (p) return p; }
    return { missing: false, none: true };
  };
  const popupOk = (p) => p && !p.missing && !p.none && p.term && p.links >= 2 && p.left >= 0 && p.right <= p.w && p.bottom > p.top;

  const minOverall = { px: Infinity, where: null };
  for (const width of [1280, 400]) {
    for (const [name, hash] of pages) {
      await cdp.eval("localStorage.clear()");
      await open(hash, width);
      await settle();
      await idle();
      let min = { px: Infinity }, n = 0, wide = 0;
      const missing = new Set(), failing = new Map();
      let seen = 0, weakest = { ratio: Infinity };
      const measure = async (view) => {
        await cdp.eval("document.querySelectorAll('.page.active details').forEach((d) => { d.open = true; })");
        await sleep(150);
        const f = await cdp.eval(FONT_PROBE);
        n += f.n;
        if (f.min !== null && f.min < min.px) min = { px: f.min, what: f.what, text: f.text, view };
        wide = Math.max(wide, await cdp.eval("document.documentElement.scrollWidth"));
        if (width !== 1280) return;
        const l = name === "glossary" ? { seen: 0, missing: [] } : await cdp.eval(labelProbe(LABEL_ALLOW));   // the glossary page is the glossary: its own tabs and tables are not labels to define
        seen += l.seen;
        for (const m of l.missing) missing.add(m);
        for (const theme of ["light", "dark"]) {
          await cdp.eval(`document.documentElement.dataset.theme = ${JSON.stringify(theme)}`);
          const c = await cdp.eval(CONTRAST_PROBE);
          if (c.worst && c.worst.ratio / c.worst.need < weakest.ratio / (weakest.need || 1)) weakest = { ...c.worst, theme, view };
          for (const x of c.failing) failing.set(`${theme}: ${x}`, view);
        }
        await cdp.eval("delete document.documentElement.dataset.theme");
      };
      const ids = await tabIds();
      await measure("first view");
      for (const id of ids) {
        await cdp.eval(`document.getElementById(${JSON.stringify(id)}).click()`);
        await sleep(200);
        await idle();
        await measure(id);
      }
      // a glossary popup and a chart tooltip are text too
      const pop = await hover(".page.active a.gl, .page.active [data-term]");
      if (popupOk(pop)) await measure("popup");
      const tip = await hover(".page.active figure svg");
      void tip;
      const f = await cdp.eval(FONT_PROBE);
      if (f.min !== null && f.min < min.px) min = { px: f.min, what: f.what, text: f.text, view: "tooltip" };
      if (min.px < minOverall.px) minOverall.px = min.px, minOverall.where = `${name} at ${width} px (${min.what} "${min.text}")`;
      record(`no text under ${MIN_FONT_PX} px (12 pt), computed, at ${width} px width`, name, min.px >= MIN_FONT_PX ? "PASS" : "FAIL",
        `smallest ${min.px}px in ${min.what} "${min.text}" (${min.view}); ${n} text items over ${ids.length + 1} views`);
      if (width === 400) record("no horizontal scroll at 400 px on any tab or popup", name, wide <= 400 ? "PASS" : "FAIL", `widest scrollWidth ${wide}`);
      if (width === 1280) {
        record("every technical label (chip, table head, legend, tab) is a glossary link or allowed", name, missing.size === 0 ? "PASS" : "FAIL",
          `${seen} labels seen; unlinked: ${[...missing].join("; ") || "none"}`);
        record("a glossary popup opens, with its entry link and reference links", name, popupOk(pop) ? "PASS" : "FAIL", JSON.stringify(pop));
        for (const theme of ["light", "dark"]) {
          const bad = [...failing.keys()].filter((k) => k.startsWith(`${theme}:`));
          record(`text contrast meets WCAG AA in the ${theme} theme`, name, bad.length === 0 ? "PASS" : "FAIL",
            `weakest ${weakest.ratio === Infinity ? "n/a" : `${weakest.ratio.toFixed(2)} (needs ${weakest.need}) in ${weakest.what} "${weakest.text}" [${weakest.theme}]`}; ${bad.length} failing: ${bad.slice(0, 4).join(" | ")}`);
        }
      }
    }
  }
  record("smallest computed text on any page, tab, popup and tooltip, at 1280 and 400 px", "all", minOverall.px >= MIN_FONT_PX ? "PASS" : "FAIL", `${minOverall.px}px at ${minOverall.where}`);

  // ---- the owner's Top-signals labels each open a popup with links (the signal page, by label)
  await cdp.eval("localStorage.clear()");
  await open(`#signal-${tic}-1`, 1280);
  await settle();
  await idle();
  const nChips = await cdp.eval("document.querySelectorAll('#chips-signal .chips > .chip').length");
  const labels = [];
  for (let i = 1; i <= nChips; i++) {
    const text = await cdp.eval(`(() => { const c = document.querySelector('#chips-signal .chips > .chip:nth-child(${i})'); const g = c && c.querySelector('a.gl'); return g ? g.textContent : null; })()`);
    const pop = await hover(`#chips-signal .chips > .chip:nth-child(${i}) a.gl`);
    labels.push({ text, ok: popupOk(pop), term: pop && pop.term });
  }
  record("each Top-signals chip label opens a glossary popup with links", "signal", nChips >= 6 && labels.every((l) => l.ok) ? "PASS" : "FAIL", labels.map((l) => `${l.text}=>${l.term}${l.ok ? "" : " (NO POPUP)"}`).join("; "));
  const tabPop = await hover("#page-signal [role=tab]");
  record("a tab label opens a glossary popup with links", "signal", popupOk(tabPop) ? "PASS" : "FAIL", JSON.stringify(tabPop));
  const summary = await cdp.eval("(document.querySelector('#chips-signal .signal-summary') || {}).textContent || null");
  record("the signal card says in a sentence what it shows", "signal", summary && /strongest of this star's [0-9]+ signals/.test(summary) ? "PASS" : "FAIL", summary);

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
