// Dashboard core: settings, the duckdb-wasm connection, the hosted tables, the
// one-star byte-range read, and the small DOM components every page uses
// (status, chips, sortable table, tabset). No chart code lives here.
//
// Loading order (why a page is fast): every small table is one whole-file
// fetch(), started when the page mounts and in parallel with the duckdb-wasm
// start-up; the bytes are registered with registerFileBuffer and queried
// locally. Reading them through registerFileURL would cost a probe, the footer
// and the data (several round trips, one after another on one connection).
// Only the light curve is a byte-range read, and cadences_10min.parquet is
// touched only by sectorTimeRange(), after the page is up.
//
// Every value has one home. The dataset id and the pinned library versions are
// below; pages and charts read them from here (tests/testthat/test-dashboard-*
// check that the dataset id equals config.R and that every CDN URL is pinned).

import { parseCsv, sectorFromRepo, dataBase } from "./astro.js";

// ---- the single home of the dashboard's settings --------------------------------
export const HF_REPO = "JohnGavin/tess-qlp-s0098-prototype";
export const VERSIONS = { duckdbWasm: "1.29.0", plot: "0.6.16" };
export const SOURCES = {
  doi: "10.17909/t9-r086-e880",
  mast: "https://archive.stsci.edu/hlsp/qlp",
  targetList: "https://archive.stsci.edu/hlsps/qlp/target_lists/s0098.csv",
};
const HF_BASE = `https://huggingface.co/datasets/${HF_REPO}/resolve/main/`;
// Every data read uses DATA_BASE: Hugging Face, unless a page served from this
// machine asks for its own staged copy with ?data=local (astro.js dataBase).
const DATA_BASE = dataBase(location, HF_BASE);
export const HF_PAGE = `https://huggingface.co/datasets/${HF_REPO}`;
const BLOB_FILE = "cadences_by_star.bin";
const HTTP_PARTIAL_CONTENT = 206;   // the status a byte-range request must answer with
const TABLES = ["stars", "signals", "events", "calibration", "threshold", "manifest",
  // positive controls (plans/0011): stars with a published signal, kept out of the sample
  "controls", "control_signals", "control_events", "control_cadences"];
const DUCKDB_URL = `https://cdn.jsdelivr.net/npm/@duckdb/duckdb-wasm@${VERSIONS.duckdbWasm}/+esm`;
const DUCKDB_DIST = `https://cdn.jsdelivr.net/npm/@duckdb/duckdb-wasm@${VERSIONS.duckdbWasm}/dist/`;
const PLOT_URL = `https://cdn.jsdelivr.net/npm/@observablehq/plot@${VERSIONS.plot}/+esm`;

export const sector = sectorFromRepo(HF_REPO);

// ---- DOM helper -----------------------------------------------------------------
// el("div", {class: "x", title: "y"}, child, "text", ...) -> element. Text is
// always set as text, never as HTML.
export function el(tag, attrs = {}, ...children) {
  const node = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v === null || v === undefined || v === false) continue;
    if (k === "class") node.className = v;
    else if (k.startsWith("on") && typeof v === "function") node.addEventListener(k.slice(2), v);
    else node.setAttribute(k, v === true ? "" : String(v));
  }
  for (const c of children.flat()) {
    if (c === null || c === undefined || c === false) continue;
    node.append(c instanceof Node ? c : document.createTextNode(String(c)));
  }
  return node;
}

export const fmt = {
  int: (x) => (x === null || x === undefined || Number.isNaN(x) ? "" : Number(x).toLocaleString("en-GB", { maximumFractionDigits: 0 })),
  fixed: (d) => (x) => (x === null || x === undefined || !Number.isFinite(x) ? "" : Number(x).toLocaleString("en-GB", { minimumFractionDigits: d, maximumFractionDigits: d })),
  id: (x) => (x === null || x === undefined ? "" : String(Math.round(x))),
  plain: (d) => (x) => Number(x).toLocaleString("en-GB", { minimumFractionDigits: d, maximumFractionDigits: d, useGrouping: false }),
};

// ---- loading, errors -------------------------------------------------------------
export function loading(text) {
  return el("p", { class: "loading", role: "status" }, text);
}
export function errorBox(err, what) {
  const msg = err && err.message ? err.message : String(err);
  return el("div", { class: "error", role: "alert" }, what ? `${what}: ` : "", msg);
}

// Show `placeholder` text in `host` while `work()` runs, then the node it
// returns; on failure show the error in the same place. Never silent.
export async function showWhile(host, text, work) {
  host.replaceChildren(loading(text));
  try {
    const node = await work();
    host.replaceChildren(node);
    return node;
  } catch (err) {
    console.error(err);
    host.replaceChildren(errorBox(err, "Could not load"));
    return null;
  }
}

// ---- readiness, for measuring ------------------------------------------------------
// Milliseconds since the navigation started (performance.now() counts from the
// navigation's time origin), written when a page's first chart or table is on the
// screen. scripts/time_dashboard.mjs reads these two attributes; nothing else does.
// Named milestones (performance marks, ms since navigation start) so a timing run
// can say where the time went: db:start, db:module, db:ready, table:<name>,
// star:fetch, star:decoded. scripts/time_dashboard.mjs lists them with each run.
const mark = (name) => performance.mark(name);

export function markReady(ok) {
  document.body.dataset.readyMs = String(Math.round(performance.now()));
  document.body.dataset.ready = ok ? "1" : "error";
}

// ---- library loading --------------------------------------------------------------
let plotPromise = null;
export function getPlot() {
  if (!plotPromise) plotPromise = import(PLOT_URL);
  return plotPromise;
}

// ---- duckdb-wasm and the hosted tables ---------------------------------------------
const BUNDLES = {
  mvp: { mainModule: `${DUCKDB_DIST}duckdb-mvp.wasm`, mainWorker: `${DUCKDB_DIST}duckdb-browser-mvp.worker.js` },
  eh: { mainModule: `${DUCKDB_DIST}duckdb-eh.wasm`, mainWorker: `${DUCKDB_DIST}duckdb-browser-eh.worker.js` },
};

// The engine's WebAssembly file (6 MB over the wire) is most of the start-up
// time, and the worker only asks for it after the module import chain has run.
// Fetching it now, in parallel with that chain, puts it in the HTTP cache so the
// worker's own request is answered from there. It guesses the "eh" bundle (what
// current Chrome, Edge, Firefox and Safari pick); a browser that picks "mvp"
// wastes this download and nothing else.
function warmEngine() {
  for (const url of [BUNDLES.eh.mainModule, BUNDLES.eh.mainWorker]) {
    fetch(url).then((r) => r.arrayBuffer()).catch(() => { /* a warm-up only: the real request reports any failure */ });
  }
}

let dbPromise = null;
export function getDb() {
  if (!dbPromise) {
    mark("db:start");
    warmEngine();
    dbPromise = (async () => {
      // The dist .mjs imports "apache-arrow" by bare name, which a browser cannot
      // resolve; the +esm build rewrites it (browser/read_timing.html does the same).
      const duckdb = await import(DUCKDB_URL);
      mark("db:module");
      const bundle = await duckdb.selectBundle(BUNDLES);
      // A cross-origin worker script must be wrapped in a same-origin blob.
      const workerUrl = URL.createObjectURL(new Blob([`importScripts(${JSON.stringify(bundle.mainWorker)});`], { type: "text/javascript" }));
      const worker = new Worker(workerUrl);
      const db = new duckdb.AsyncDuckDB(new duckdb.VoidLogger(), worker);
      await db.instantiate(bundle.mainModule, bundle.pthreadWorker);
      URL.revokeObjectURL(workerUrl);
      const conn = await db.connect();
      mark("db:ready");
      return { duckdb, db, conn };
    })();
    dbPromise.catch(() => { dbPromise = null; });   // a failed start can be retried by reloading a tab
  }
  return dbPromise;
}

// Arrow result -> array of plain objects. Nulls stay null; 64-bit integers
// become numbers (every id and count here is far below 2^53).
export function resultRows(res) {
  const names = res.schema.fields.map((f) => f.name);
  const vecs = names.map((n) => res.getChild(n));
  const out = new Array(res.numRows);
  for (let i = 0; i < res.numRows; i++) {
    const o = {};
    for (let k = 0; k < names.length; k++) {
      const v = vecs[k].get(i);
      o[names[k]] = typeof v === "bigint" ? Number(v) : v;
    }
    out[i] = o;
  }
  return out;
}

// Whole-file fetch of one small table: started at most once, cached, never
// waits for duckdb-wasm. A failed fetch can be retried.
const bytesCache = new Map();
function tableBytes(name) {
  if (!TABLES.includes(name)) return Promise.reject(new Error(`unknown table ${name}`));
  if (!bytesCache.has(name)) {
    const p = (async () => {
      const res = await fetch(`${DATA_BASE}${name}.parquet`);
      if (!res.ok) throw new Error(`${name}.parquet answered ${res.status}`);
      return new Uint8Array(await res.arrayBuffer());
    })();
    p.catch(() => bytesCache.delete(name));
    bytesCache.set(name, p);
  }
  return bytesCache.get(name);
}

// Start what a page will need, all at once: the database and the named tables.
// Call it first thing; every later loadTable() then finds its fetch running.
export function prefetch(names) {
  getDb().catch(() => {});                       // errors surface where the data is used
  for (const n of names) tableBytes(n).catch(() => {});
}

const tableCache = new Map();
export function loadTable(name) {
  if (!TABLES.includes(name)) return Promise.reject(new Error(`unknown table ${name}`));
  if (!tableCache.has(name)) {
    const p = Promise.all([tableBytes(name), getDb()]).then(async ([buf, { db, conn }]) => {
      const file = `${name}.parquet`;
      await db.registerFileBuffer(file, buf);
      mark(`table:${name}:registered`);
      const res = await conn.query(`SELECT * FROM read_parquet('${file}')`);
      mark(`table:${name}:queried`);
      const rows = resultRows(res);
      mark(`table:${name}`);
      return rows;
    });
    p.catch(() => tableCache.delete(name));
    tableCache.set(name, p);
  }
  return tableCache.get(name);
}

// First and last observation time of the sector, in days. Reads only the
// parquet footer (column statistics) of the 10-minute cadences, not the light
// curves. It costs several round trips one after another, so a page calls it
// after it is up. The next restage should put the sector's time span in a
// small table instead (plans/0008-dashboard.md, "Loading speed").
let cadencesRegistered = null;
export async function sectorTimeRange() {
  const { duckdb, db, conn } = await getDb();
  if (!cadencesRegistered) {
    cadencesRegistered = db.registerFileURL("cadences_10min.parquet", `${DATA_BASE}cadences_10min.parquet`, duckdb.DuckDBDataProtocol.HTTP, false);
  }
  await cadencesRegistered;
  const res = await conn.query(
    "SELECT min(CAST(stats_min_value AS DOUBLE)) AS lo, max(CAST(stats_max_value AS DOUBLE)) AS hi " +
    "FROM parquet_metadata('cadences_10min.parquet') WHERE path_in_schema = 'time'");
  const [r] = resultRows(res);
  if (!r || !Number.isFinite(r.lo) || !Number.isFinite(r.hi)) throw new Error("the time range is missing from the parquet footer");
  return r;
}

// One star's light curve with one Range request into cadences_by_star.bin.
// `row` is the star's row of the stars table (cad_offset, cad_bytes, cad_rows).
export async function readStar(row) {
  if (row.cad_offset === null || row.cad_offset === undefined) {
    throw new Error("this star has no light curve in the dataset (no usable rows)");
  }
  const off = Number(row.cad_offset), len = Number(row.cad_bytes);
  mark("star:fetch");
  // the Range request leaves now; the database is usually ready by the time it returns
  const fetched = fetch(`${DATA_BASE}${BLOB_FILE}`, { headers: { Range: `bytes=${off}-${off + len - 1}` } })
    .then(async (r) => ({ res: r, buf: new Uint8Array(await r.arrayBuffer()) }));
  const [{ db, conn }, { res, buf }] = await Promise.all([getDb(), fetched]);
  if (res.status !== HTTP_PARTIAL_CONTENT || buf.byteLength !== len) {
    throw new Error(`the range request answered ${res.status} with ${buf.byteLength} bytes; expected ${HTTP_PARTIAL_CONTENT} and ${len}`);
  }
  const file = `star_${row.tic_id}.parquet`;
  await db.registerFileBuffer(file, buf);
  try {
    const out = await conn.query(`SELECT time, flux, flux_err FROM read_parquet('${file}') ORDER BY time`);
    const time = out.getChild("time").toArray();
    if (time.length !== Number(row.cad_rows)) {
      throw new Error(`read ${time.length} rows; the stars table says ${row.cad_rows}`);
    }
    mark("star:decoded");
    return { time, flux: out.getChild("flux").toArray(), flux_err: out.getChild("flux_err").toArray() };
  } finally {
    await db.dropFile(file);
  }
}

export async function loadCatalogue() {
  const res = await fetch("catalogue.csv");
  if (!res.ok) throw new Error(`catalogue.csv answered ${res.status}`);
  return parseCsv(await res.text());
}

// ---- small components ---------------------------------------------------------------

// Hero chips: [{label, value, hint, accent}] -> a row of pills.
export function chips(items) {
  return el("div", { class: "chips" }, items.map((c) =>
    el(c.href ? "a" : "span", { class: `chip${c.accent ? " accent" : ""}`, title: c.hint, href: c.href },
      el("span", { class: "dot", "aria-hidden": "true" }), el("b", {}, c.value), c.label)));
}

// A sortable, filterable table.
//   columns: [{key, label, num, fmt, cell(row) -> Node|string, title, sortValue(row)}]
//   opts: {sortKey, sortDir ("asc"|"desc"), filter (bool), maxRows, label}
// Filter box: plain words match any shown cell; `key>12`, `key<3`, `key=abc`
// compare a column by its key.
export function dataTable(columns, rows, opts = {}) {
  const state = { key: opts.sortKey || null, dir: opts.sortDir || "asc", text: "" };
  const colByKey = Object.fromEntries(columns.map((c) => [c.key, c]));
  const shown = (r, c) => (c.cell ? null : (c.fmt ? c.fmt(r[c.key]) : (r[c.key] ?? "")));
  const sortVal = (r, c) => (c.sortValue ? c.sortValue(r) : r[c.key]);
  const info = el("span", { role: "status" });
  const tbody = el("tbody");
  const thead = el("thead", {}, el("tr", {}, columns.map((c) => {
    const th = el("th", { class: c.num ? "num" : "", scope: "col", title: c.title, "aria-sort": "none" },
      el("button", { type: "button" }, c.label));
    th.querySelector("button").addEventListener("click", () => {
      state.dir = state.key === c.key && state.dir === "asc" ? "desc" : "asc";
      state.key = c.key;
      draw();
    });
    c.th = th;
    return th;
  })));

  function matches(r) {
    if (!state.text) return true;
    for (const tok of state.text.toLowerCase().split(/\s+/).filter(Boolean)) {
      const m = /^([a-z_0-9]+)(>=|<=|>|<|=)(.+)$/.exec(tok);
      if (m && colByKey[m[1]]) {
        const col = colByKey[m[1]], v = sortVal(r, col), q = m[3];
        if (m[2] === "=") { if (!String(v ?? "").toLowerCase().includes(q)) return false; continue; }
        const n = Number(q);
        if (!Number.isFinite(n) || !Number.isFinite(v)) return false;
        if (m[2] === ">" && !(v > n)) return false;
        if (m[2] === "<" && !(v < n)) return false;
        if (m[2] === ">=" && !(v >= n)) return false;
        if (m[2] === "<=" && !(v <= n)) return false;
      } else {
        const hay = columns.map((c) => (c.cell ? String(c.sortValue ? c.sortValue(r) : r[c.key] ?? "") : String(shown(r, c))).toLowerCase()).join(" ");
        if (!hay.includes(tok)) return false;
      }
    }
    return true;
  }

  function draw() {
    const col = state.key ? colByKey[state.key] : null;
    let view = rows.filter(matches);
    if (col) {
      const sgn = state.dir === "asc" ? 1 : -1;
      view = view.slice().sort((a, b) => {
        const x = sortVal(a, col), y = sortVal(b, col);
        const xn = x === null || x === undefined || Number.isNaN(x), yn = y === null || y === undefined || Number.isNaN(y);
        if (xn || yn) return xn === yn ? 0 : xn ? 1 : -1;     // missing values last, either direction
        return (x < y ? -1 : x > y ? 1 : 0) * sgn;
      });
    }
    for (const c of columns) c.th.setAttribute("aria-sort", c === col ? (state.dir === "asc" ? "ascending" : "descending") : "none");
    const cap = opts.maxRows || view.length;
    tbody.replaceChildren(...view.slice(0, cap).map((r) =>
      el("tr", {}, columns.map((c) => el("td", { class: c.num ? "num" : "" }, c.cell ? c.cell(r) : shown(r, c))))));
    info.textContent = view.length > cap
      ? `showing the first ${fmt.int(cap)} of ${fmt.int(view.length)} rows (${fmt.int(rows.length)} in all)`
      : `${fmt.int(view.length)} of ${fmt.int(rows.length)} rows`;
  }

  const tools = el("div", { class: "table-tools" }, info);
  if (opts.filter) {
    const input = el("input", { type: "search", placeholder: "filter, e.g. 201 or best_snr>10", "aria-label": opts.label ? `Filter ${opts.label}` : "Filter rows" });
    input.addEventListener("input", () => { state.text = input.value.trim(); draw(); });
    tools.prepend(input);
  }
  draw();
  return el("div", {}, tools, el("div", { class: "table-scroll" }, el("table", { class: "data" }, thead, tbody)));
}

// Key-value list for the Details page: [[key, node|string], ...].
export function keyValue(pairs) {
  return el("dl", { class: "kv" }, pairs.flatMap(([k, v]) => [el("dt", {}, k), el("dd", {}, v)]));
}

// A chart panel: question as the title, the figure, a caption, and the same
// data as a table. `r` is what a renderer returns: {figure, caption, table:
// {columns, rows, maxRows}, openTable}.
export function chartPanel(question, r) {
  const captionNode = el("figcaption", { class: "caption" }, r.caption);
  const parts = [
    el("h3", {}, question),
    el("figure", {}, el("div", { class: "plot-host" }, r.figure), captionNode),
  ];
  if (r.table) {
    parts.push(el("details", { open: r.openTable ? true : null },
      el("summary", {}, "Show as a table instead"),
      dataTable(r.table.columns, r.table.rows, { maxRows: r.table.maxRows, sortKey: r.table.sortKey, sortDir: r.table.sortDir, filter: !!r.table.filter, label: "table" })));
  }
  return el("div", { class: "chart" }, parts);
}

// The one card of a page: a tabset. One chart per tab, the first tab shown,
// each tab built when first opened. `specs`: [{id, label, question, internal,
// build: async () => renderer result}]. A link to #<id> opens that tab and
// scrolls to it (smart anchor).
// `onFirst(ok)` is called once, when the first tab's content (or its error) is on
// the page.
export function tabset(host, specs, { onFirst = null } = {}) {
  host.classList.add("card");
  host.setAttribute("data-tabset", "");
  const list = el("div", { class: "tablist", role: "tablist" });
  const panel = el("div", { class: "tabpanel", role: "tabpanel", tabindex: "0" });
  host.replaceChildren(list, panel);
  const built = new Map();
  const buttons = new Map();
  let firstDone = false;

  async function open(id, { scroll = false, push = true } = {}) {
    const spec = specs.find((s) => s.id === id) || specs[0];
    if (!spec) return;
    for (const [sid, b] of buttons) {
      b.setAttribute("aria-selected", String(sid === spec.id));
      b.tabIndex = sid === spec.id ? 0 : -1;
    }
    panel.setAttribute("aria-labelledby", `tab-${spec.id}`);
    if (!built.has(spec.id)) {
      const slot = el("div");
      built.set(spec.id, slot);
      const shown = showWhile(slot, `Loading ${spec.label.toLowerCase()}...`, async () => chartPanel(spec.question, await spec.build()));
      if (onFirst && !firstDone) { firstDone = true; shown.then((node) => onFirst(node !== null)); }
    }
    panel.replaceChildren(built.get(spec.id));
    if (push) { try { history.replaceState(null, "", `#${spec.id}`); } catch (_) { /* no history: the tab still opens */ } }
    if (scroll) host.scrollIntoView({ block: "start" });
  }

  // Advanced tabs hide behind the internals toggle only on a page that also has
  // public tabs; a page whose tabs are all internal (Calibration) shows them.
  const hideInternal = specs.some((s) => !s.internal);
  for (const s of specs) {
    const b = el("button", { class: "tab", type: "button", role: "tab", id: `tab-${s.id}`, "data-internal": s.internal && hideInternal ? true : null, "aria-selected": "false" }, s.label);
    b.addEventListener("click", () => open(s.id));
    b.addEventListener("keydown", (e) => {
      const ids = specs.filter((x) => !(hideInternal && x.internal && document.documentElement.dataset.internals !== "on")).map((x) => x.id);
      const i = ids.indexOf(s.id);
      const next = e.key === "ArrowRight" ? ids[(i + 1) % ids.length] : e.key === "ArrowLeft" ? ids[(i - 1 + ids.length) % ids.length] : null;
      if (next) { e.preventDefault(); open(next).then(() => buttons.get(next).focus()); }
    });
    buttons.set(s.id, b);
    list.append(b);
  }
  const fromHash = decodeURIComponent(location.hash.slice(1));
  const firstPublic = specs.find((s) => !s.internal) || specs[0];
  open(specs.some((s) => s.id === fromHash) ? fromHash : firstPublic.id, { scroll: false, push: false });
  window.addEventListener("hashchange", () => {
    const id = decodeURIComponent(location.hash.slice(1));
    if (specs.some((s) => s.id === id)) open(id, { scroll: true, push: false });
  });
  return host;
}

// One slider: returns {node, get(), onChange(fn)}.
export function singleSlider({ lo, hi, step, value, label, unit }) {
  let v = value;
  const listeners = [];
  const out = el("output", {}, fmt.plain(1)(v));
  const input = el("input", { type: "range", min: lo, max: hi, step, value: v, "aria-label": label });
  input.addEventListener("input", () => { v = Number(input.value); out.value = fmt.plain(1)(v); for (const f of listeners) f(v); });
  return { node: el("div", { class: "controls" }, el("label", {}, label, input, out, unit)), get: () => v, onChange: (f) => listeners.push(f) };
}

// A range slider pair over [lo, hi]: returns {node, get(), onChange(fn)}.
export function rangeSlider({ lo, hi, step, label, unit }) {
  let a = lo, b = hi;
  const listeners = [];
  const outA = el("output", {}, fmt.plain(1)(a)), outB = el("output", {}, fmt.plain(1)(b));
  const inA = el("input", { type: "range", min: lo, max: hi, step, value: a, "aria-label": `${label} from` });
  const inB = el("input", { type: "range", min: lo, max: hi, step, value: b, "aria-label": `${label} to` });
  const emit = () => { outA.value = fmt.plain(1)(a); outB.value = fmt.plain(1)(b); for (const f of listeners) f(a, b); };
  inA.addEventListener("input", () => { a = Math.min(Number(inA.value), b); inA.value = a; emit(); });
  inB.addEventListener("input", () => { b = Math.max(Number(inB.value), a); inB.value = b; emit(); });
  const node = el("div", { class: "controls" },
    el("label", {}, `${label} from`, inA, outA, unit), el("label", {}, "to", inB, outB, unit));
  return { node, get: () => [a, b], onChange: (f) => listeners.push(f) };
}
