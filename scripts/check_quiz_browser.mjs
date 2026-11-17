// Plan 0035 test 16: drive the quiz page by real clicks in headless Chrome, in the Quarto site build and in the artifact build.
// Per build it opens the page, reads the round from the page's own data block, answers every question (the right option for the first
// question of each format, a wrong one for the next of that format, the right one for the rest, so both feedback states show), checks
// the feedback state, the links of the explanation (built for the build), previous/next bounds, the summary, the requests made, the
// horizontal scroll at 400 px, console errors and the contrast of the feedback states in the light and the dark theme.
// Writes one row per check to a CSV (default plans/quiz_browser_check.csv): check, build, result (PASS | FAIL | INDETERMINATE), detail, utc.
// Usage: node scripts/check_quiz_browser.mjs [--site DIR] [--artifact DIR] [--csv FILE]
// Exit codes: 0 every check passed, 1 a check failed, 2 usage (no built folder), 3 INDETERMINATE (no Chrome).
import { createServer } from "node:http";
import { readFileSync, existsSync, writeFileSync } from "node:fs";
import path from "node:path";
import { Cdp, CHROME, launch, sleep, stopChrome } from "./cdp_client.mjs";

const argv = process.argv.slice(2);
const opt = (name, dflt) => (argv.includes(name) ? argv[argv.indexOf(name) + 1] : dflt);
const BUILDS = [["site", path.resolve(opt("--site", "dashboard/_site")), "quiz.html"], ["artifact", path.resolve(opt("--artifact", "dashboard/_artifact")), "index.html#quiz"]];
const CSV = opt("--csv", "plans/quiz_browser_check.csv");
const TYPES = { ".html": "text/html", ".js": "text/javascript", ".json": "application/json", ".csv": "text/csv", ".css": "text/css", ".woff2": "font/woff2", ".svg": "image/svg+xml" };
const rows = [];
const record = (check, build, result, detail = "") => {
  rows.push({ check, build, result, detail: String(detail).replace(/\s+/g, " ").slice(0, 300), utc: new Date().toISOString().slice(0, 19) + "Z" });
  console.log(`${result.padEnd(14)} ${check} [${build}] ${rows[rows.length - 1].detail}`);
};
if (!CHROME) { console.error("INDETERMINATE: no Chrome found (set CHROME)"); process.exit(3); }
for (const [, dir] of BUILDS) if (!existsSync(dir)) { console.error(`no ${dir}: build both dashboards first`); process.exit(2); }

const hostPage = (content) => `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head><body>${content}</body></html>`;
const servers = {};
for (const [build, dir] of BUILDS) {
  const server = createServer((req, res) => {
    const rel = decodeURIComponent(new URL(req.url, "http://x").pathname).replace(/^\/+/, "") || "index.html";
    const file = path.join(dir, rel);
    if (!file.startsWith(dir) || !existsSync(file) || !TYPES[path.extname(file)]) { res.writeHead(404); res.end("not found"); return; }
    res.writeHead(200, { "content-type": TYPES[path.extname(file)] });
    res.end(build === "artifact" && rel === "index.html" ? hostPage(readFileSync(file, "utf8")) : readFileSync(file));
  });
  await new Promise((ok) => server.listen(0, "127.0.0.1", ok));
  servers[build] = server;
}

const b = await launch();
const cdp = await Cdp.open(b.ws);
let problems = [];
const hosts = new Set();
cdp.onEvent((method, p) => {
  if (method === "Runtime.exceptionThrown") problems.push(`exception: ${p.exceptionDetails.text} ${(p.exceptionDetails.exception || {}).description || ""}`);
  if (method === "Runtime.consoleAPICalled" && p.type === "error") problems.push(`console.error: ${p.args.map((a) => a.value ?? a.description ?? "").join(" ")}`);
  if (method === "Network.requestWillBeSent") hosts.add(new URL(p.request.url).origin);
  if (method === "Network.loadingFailed" && !p.canceled) problems.push(`request failed: ${p.errorText}`);
});
for (const m of ["Runtime", "Page", "Network"]) await cdp.send(`${m}.enable`);

async function open(build, target, width = 1280) {
  await cdp.send("Emulation.setDeviceMetricsOverride", { width, height: 900, deviceScaleFactor: 1, mobile: false });
  await cdp.send("Page.navigate", { url: "about:blank" });
  await sleep(100);
  problems = []; hosts.clear();
  await cdp.send("Page.navigate", { url: `http://127.0.0.1:${servers[build].address().port}/${target}` });
  for (let i = 0; i < 200; i++) { if ((await cdp.eval("document.readyState")) === "complete") break; await sleep(50); }
  for (let i = 0; i < 200; i++) { if (await cdp.eval("!!document.querySelector('.quiz-stem')")) return; await sleep(100); }
}
const SEL_PAGE = "#quiz-app";
// Contrast of a text colour against the first opaque background above it, from what the engine computed.
const CONTRAST = `(() => {
  const parse = (c) => { const m = c.match(/[0-9.]+/g).map(Number); return { r: m[0], g: m[1], b: m[2], a: m.length > 3 ? m[3] : 1 }; };
  const lum = ({ r, g, b }) => { const f = (v) => { v /= 255; return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4; }; return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b); };
  const bg = (el) => { for (let e = el; e; e = e.parentElement) { const c = parse(getComputedStyle(e).backgroundColor); if (c.a > 0.99) return c; } return { r: 255, g: 255, b: 255, a: 1 }; };
  const out = [];
  for (const el of document.querySelectorAll('${SEL_PAGE} button.quiz-option, ${SEL_PAGE} .quiz-verdict, ${SEL_PAGE} .quiz-note, ${SEL_PAGE} .quiz-mark, ${SEL_PAGE} .quiz-explanation')) {
    const fg = parse(getComputedStyle(el).color), back = bg(el);
    const a = lum(fg), c = lum(back); const ratio = (Math.max(a, c) + 0.05) / (Math.min(a, c) + 0.05);
    out.push({ cls: el.className, ratio });
  }
  return out;
})()`;

try {
  for (const [build, , target] of BUILDS) {
    await open(build, target);
    const data = await cdp.eval("JSON.parse(document.getElementById('quiz-data').textContent)");
    const byId = new Map(data.questions.map((q) => [q.id, q]));
    hosts.clear(); // the shell's own page-load requests (fonts) are not the quiz's: from here on only what answering causes is recorded
    const ids = data.rounds[0].questions;
    const formats = [...new Set(ids.map((i) => byId.get(i).format))];
    record("the round holds more than one format, and the page names its length", build, formats.length >= 3 && (await cdp.eval("document.querySelector('.quiz-progress').textContent")).endsWith(`of ${ids.length}`) ? "PASS" : "FAIL", `${formats.join(",")} ${ids.length} questions`);
    record("previous is disabled on the first question", build, (await cdp.eval("document.querySelector('.quiz-prev').disabled")) ? "PASS" : "FAIL");
    record("next is disabled until the question is answered", build, (await cdp.eval("document.querySelector('.quiz-next').disabled")) ? "PASS" : "FAIL");
    const seen = {};
    const want = build === "site" ? { site: "glossary.html#term-", faq: "faq.html" } : { site: "#term-", faq: "#faq" };
    let right = 0, linkProblems = [], feedbackProblems = [], contrast = { light: Infinity, dark: Infinity };
    for (let i = 0; i < ids.length; i++) {
      const q = byId.get(ids[i]);
      seen[q.format] = (seen[q.format] || 0) + 1;
      const wantRight = seen[q.format] % 2 === 1;
      const k = q.options.findIndex((o) => o.correct === wantRight);
      await cdp.eval(`document.querySelectorAll('#quiz-app button.quiz-option')[${k}].click()`);
      await sleep(80);
      const st = await cdp.eval(`(() => { const bs = Array.from(document.querySelectorAll('#quiz-app button.quiz-option'));
        const x = document.querySelector('#quiz-app .quiz-explanation');
        return { cls: bs.map((e) => e.className), disabled: bs.every((e) => e.disabled), verdict: x ? x.querySelector('.quiz-verdict').textContent : null,
          faq: x ? Array.from(x.querySelectorAll('a')).filter((a) => !a.classList.contains('gl')).map((a) => a.getAttribute('href')) : [],
          terms: x ? Array.from(x.querySelectorAll('a.gl')).map((a) => a.getAttribute('href')) : [],
          stemTerms: Array.from(document.querySelectorAll('#quiz-app .quiz-stem a.gl')).map((a) => a.getAttribute('href')) }; })()`);
      const okCls = st.cls.every((c, j) => (q.options[j].correct ? c.includes("is-correct") : j === k ? c.includes("is-wrong") : c.includes("is-neutral")));
      if (!okCls || !st.disabled || !st.verdict) feedbackProblems.push(`${q.id}: ${st.cls.join("|")} ${st.verdict}`);
      if (wantRight !== (q.options[k].correct)) feedbackProblems.push(`${q.id}: picked the wrong kind`);
      if (st.verdict && st.verdict.includes("Correct") !== wantRight) feedbackProblems.push(`${q.id}: verdict ${st.verdict}`);
      if (wantRight) right++;
      if (!st.faq.length || !st.faq.every((h) => h === want.faq)) linkProblems.push(`${q.id}: faq ${st.faq}`);
      if (!st.terms.length || !st.terms.every((h) => h.startsWith(want.site))) linkProblems.push(`${q.id}: terms ${st.terms}`);
      if (!st.stemTerms.every((h) => h.startsWith(want.site))) linkProblems.push(`${q.id}: stem ${st.stemTerms}`);
      for (const theme of ["light", "dark"]) {
        await cdp.eval(`document.documentElement.dataset.theme = ${JSON.stringify(theme)}; document.body.dataset.theme = ${JSON.stringify(theme)}`);
        const c = await cdp.eval(CONTRAST);
        for (const x of c) contrast[theme] = Math.min(contrast[theme], x.ratio);
      }
      await cdp.eval("delete document.documentElement.dataset.theme; delete document.body.dataset.theme");
      if (i < ids.length - 1) await cdp.eval("document.querySelector('.quiz-next').click()");
      await sleep(60);
      if (i === 0) record("previous goes back and next comes forward", build, await (async () => {
        await cdp.eval("document.querySelector('.quiz-prev').click()"); await sleep(50);
        const a = await cdp.eval("document.querySelector('.quiz-progress').textContent");
        await cdp.eval("document.querySelector('.quiz-next').click()"); await sleep(50);
        const c2 = await cdp.eval("document.querySelector('.quiz-progress').textContent");
        return a.startsWith("Question 1 ") && c2.startsWith("Question 2 ") ? "PASS" : "FAIL";
      })());
    }
    for (const f of formats) record(`one question of format ${f} answered by real clicks`, build, seen[f] >= 1 ? "PASS" : "FAIL", `${seen[f]} asked`);
    record("each answer shows its feedback state, a verdict and disables the options", build, feedbackProblems.length === 0 ? "PASS" : "FAIL", feedbackProblems.join(" | "));
    record("links in stems and explanations are made for this build (faq and glossary)", build, linkProblems.length === 0 ? "PASS" : "FAIL", linkProblems.join(" | ") || `${want.faq}, ${want.site}<id>`);
    for (const theme of ["light", "dark"]) record(`feedback states have text contrast of at least 4.5 in the ${theme} theme`, build, contrast[theme] >= 4.5 ? "PASS" : "FAIL", `lowest ${contrast[theme].toFixed(2)}`);
    await cdp.eval("document.querySelector('.quiz-finish').click()");
    await sleep(100);
    const score = await cdp.eval("document.querySelector('.quiz-score').textContent");
    const nrows = await cdp.eval("document.querySelectorAll('.quiz-summary tbody tr').length");
    const expectBase = ids.reduce((s, i) => s + 1 / byId.get(i).n_options, 0).toFixed(1);
    record("the summary shows the score and the chance baseline from the options", build, score.includes(`Score: ${right} of ${ids.length}.`) && score.includes(`about ${expectBase}`) && nrows === ids.length ? "PASS" : "FAIL", score);
    record("no console error", build, problems.length === 0 ? "PASS" : "FAIL", problems.join(" | "));
    const own = `http://127.0.0.1:${servers[build].address().port}`;
    const foreign = [...hosts].filter((h) => h !== own);
    record("answering the quiz makes no request to any other origin than the page's own", build, foreign.length === 0 ? "PASS" : "FAIL", `origins: ${[...hosts].join(", ")}`);
    await open(build, target, 400);
    const w = await cdp.eval("({ scroll: document.documentElement.scrollWidth, body: document.body.scrollWidth })");
    record("no horizontal scroll at 400 px", build, w.scroll <= 400 && w.body <= 400 ? "PASS" : "FAIL", JSON.stringify(w));
  }
} finally {
  cdp.close();
  await stopChrome(b);
  for (const s of Object.values(servers)) s.close();
}
writeFileSync(CSV, ["check,build,result,detail,utc", ...rows.map((r) => [r.check, r.build, r.result, r.detail, r.utc].map((x) => `"${String(x).replace(/"/g, '""')}"`).join(","))].join("\n") + "\n");
const failed = rows.filter((r) => r.result !== "PASS");
console.log(`${rows.length - failed.length} of ${rows.length} checks passed; wrote ${CSV}`);
process.exit(failed.length ? 1 : 0);
