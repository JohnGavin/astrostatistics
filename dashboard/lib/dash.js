// Dashboard core: settings, the data interface the pages call, and the small DOM
// components every page uses (status, chips, sortable table, tabset). No chart
// code lives here.
//
// Where data comes from is a backend (see configure() below). The live site's
// backend is lib/backend-live.js (duckdb-wasm reading Hugging Face); the
// single-page artifact configures lib/backend-snapshot.js (files published
// beside the page). A backend answers prefetch(names), loadTable(name) -> rows,
// readStar(row) and sectorTimeRange(); the pages and charts cannot tell them
// apart. How a page links to another page and where its parameters live (the
// address query on the live site, the address fragment in the artifact) is the
// same kind of choice, made once in configure().
//
// Every value has one home. The dataset id and the pinned library versions are
// below; pages and charts read them from here (tests/testthat/test-dashboard-*
// check that the dataset id equals config.R and that every CDN URL is pinned).

import { parseCsv, sectorFromRepo } from "./astro.js";
import { readPref, writePref } from "./prefs.js";

// ---- the single home of the dashboard's settings --------------------------------
export const HF_REPO = "JohnGavin/tess-qlp-s0098-prototype";
export const VERSIONS = { duckdbWasm: "1.29.0", plot: "0.6.16" };
export const DATA_ORIGIN = {
  doi: "10.17909/t9-r086-e880",
  mast: "https://archive.stsci.edu/hlsp/qlp",
  targetList: "https://archive.stsci.edu/hlsps/qlp/target_lists/s0098.csv",
};
export const HF_PAGE = `https://huggingface.co/datasets/${HF_REPO}`;
// The hosted tables every backend serves (the snapshot has the same names).
export const TABLES = ["stars", "signals", "events", "calibration", "threshold", "manifest",
  // positive controls (plans/0011): stars with a published signal, kept out of the sample
  "controls", "control_signals", "control_events", "control_cadences",
  // the project database (plans/0026): the frozen forecast, what was observed, how it scored
  "forecasts", "forecast_components", "observations", "scores",
  // the forecast history (plans/0029): our recomputed forecast at the point in time of each run
  "forecast_history"];
const PLOT_URL = `https://cdn.jsdelivr.net/npm/@observablehq/plot@${VERSIONS.plot}/+esm`;

export const sector = sectorFromRepo(HF_REPO);

// ---- configuration: backend, links, address parameters ------------------------------
const liveLinks = {
  page: (name) => (name === "sector" ? "index.html" : `${name}.html`),
  star: (tic) => `star.html?tic=${tic}`,
  signal: (tic, rank) => `signal.html?tic=${tic}&rank=${rank}`,
  term: (id) => `glossary.html#term-${id}`,
};
const config = {
  backend: null,                                   // null: load backend-live.js on first use
  links: liveLinks,
  params: () => new URLSearchParams(location.search),
  tabsInHash: true,                                // false when the fragment is the page route
};

// Call once, before anything is drawn. Any key may be left out.
export function configure(options) {
  Object.assign(config, options);
}

// Hrefs for the links the pages draw. They always go through here, so a page
// never spells an address of its own.
export const links = {
  page: (name) => config.links.page(name),
  star: (tic) => config.links.star(tic),
  signal: (tic, rank) => config.links.signal(tic, rank),
  term: (id) => config.links.term(id),
};

// The parameters of the current page: tic and rank for a star or signal page.
export const pageParams = () => config.params();

let backendPromise = null;
function backend() {
  if (!backendPromise) backendPromise = config.backend ? Promise.resolve(config.backend) : import("./backend-live.js");
  return backendPromise;
}
export const description = async () => (await backend()).description;
export function prefetch(names) {
  backend().then((b) => b.prefetch(names)).catch(() => { /* the error shows where the data is used */ });
}
export const loadTable = async (name) => (await backend()).loadTable(name);
export const readStar = async (row) => (await backend()).readStar(row);
export const sectorTimeRange = async () => (await backend()).sectorTimeRange();
// The snapshot backend describes its files (the Details page shows them); the
// live backend has no snapshot, so this gives null there.
export const snapshotInfo = async () => {
  const b = await backend();
  return b.snapshotInfo ? b.snapshotInfo() : null;
};
export const tabsInHash = () => config.tabsInHash;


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

// A link to a glossary term, in the form the popup script (glossary-popups.js)
// picks up. The id must be a term id in glossary/terms.yml: check_dashboard()
// fails the build on an unknown one.
export function gl(id, text) {
  return el("a", { class: "gl", href: links.term(id) }, text);
}

// Text with glossary links in it: a list of parts, each a string or {term, text}.
export function glParts(parts) {
  return parts.map((p) => (typeof p === "string" ? p : gl(p.term, p.text)));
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
export const mark = (name) => performance.mark(name);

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

export async function loadCatalogue() {
  const res = await fetch("catalogue.csv");
  if (!res.ok) throw new Error(`catalogue.csv answered ${res.status}`);
  return parseCsv(await res.text());
}


// ---- small components ---------------------------------------------------------------

// Hero chips: [{label, value, hint, accent, href, term}] -> a row of pills. `term` is
// the glossary id of the label (the label becomes a link with the hover popup), or
// `parts` (see glParts) when the label holds two terms; `href` makes the value a
// link. Two links in one chip, never one link around the other.
export function chips(items) {
  return el("div", { class: "chips" }, items.map((c) =>
    el("span", { class: `chip${c.accent ? " accent" : ""}`, title: c.hint },
      el("span", { class: "dot", "aria-hidden": "true" }),
      el("b", {}, c.href ? el("a", { href: c.href }, c.value) : c.value),
      c.parts ? glParts(c.parts) : c.term ? gl(c.term, c.label) : c.label)));
}

// A sortable, filterable table.
//   columns: [{key, label, term or parts, num, fmt, cell(row) -> Node|string, title, sortValue(row)}]
//   `term` is the glossary id of the column head: the label becomes a link with the
//   hover popup, and the sort control is a separate button beside it.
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
    // a head with a glossary term: link (the label) + sort button (an arrow, named for screen readers)
    const linked = c.term || c.parts;
    const sortBtn = linked
      ? el("button", { type: "button", class: "sort", "aria-label": `Sort by ${c.label}` })
      : el("button", { type: "button" }, c.label);
    // the popup replaces the native hint on a linked head
    const th = el("th", { class: c.num ? "num" : "", scope: "col", title: linked ? null : c.title, "aria-sort": "none" },
      c.parts ? glParts(c.parts) : c.term ? gl(c.term, c.label) : null, sortBtn);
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
// The figure is named by its title (aria-labelledby), so the question has one home.
let chartPanelCount = 0;
export function chartPanel(question, r) {
  const captionNode = el("figcaption", { class: "caption" }, r.caption);
  const titleId = `chart-title-${++chartPanelCount}`;
  const parts = [
    el("h3", { id: titleId }, question),
    el("figure", { "aria-labelledby": titleId }, el("div", { class: "plot-host" }, r.figure), captionNode),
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
// term, build: async () => renderer result}]. `term` is the glossary id of the tab label (the popup opens on hover and focus). A link to #<id> opens that tab and
// scrolls to it (smart anchor) where the fragment is free for tabs (the live
// site; see configure()). The tab a viewer last chose is remembered per page in
// localStorage under `storageKey`; a tab named in the address wins over it.
// `onFirst(ok)` is called once, when the first tab's content (or its error) is on
// the page.
export function tabset(host, specs, { onFirst = null, storageKey = null } = {}) {
  host.classList.add("card");
  host.setAttribute("data-tabset", "");
  const list = el("div", { class: "tablist", role: "tablist" });
  const panel = el("div", { class: "tabpanel", role: "tabpanel", tabindex: "0" });
  host.replaceChildren(list, panel);
  const built = new Map();
  const buttons = new Map();
  let firstDone = false;

  async function open(id, { scroll = false, push = true, remember = false } = {}) {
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
    if (remember && storageKey) writePref(storageKey, spec.id);
    if (push && tabsInHash()) { try { history.replaceState(null, "", `#${spec.id}`); } catch (_) { /* no history: the tab still opens */ } }
    if (scroll) host.scrollIntoView({ block: "start" });
  }

  // Advanced tabs hide behind the internals toggle only on a page that also has
  // public tabs; a page whose tabs are all internal (Calibration) shows them.
  const hideInternal = specs.some((s) => !s.internal);
  for (const s of specs) {
    const b = el("button", { class: "tab", type: "button", role: "tab", id: `tab-${s.id}`, "data-term": s.term || null, "data-internal": s.internal && hideInternal ? true : null, "aria-selected": "false" }, s.label);
    b.addEventListener("click", () => open(s.id, { remember: true }));
    b.addEventListener("keydown", (e) => {
      const ids = specs.filter((x) => !(hideInternal && x.internal && document.documentElement.dataset.internals !== "on")).map((x) => x.id);
      const i = ids.indexOf(s.id);
      const next = e.key === "ArrowRight" ? ids[(i + 1) % ids.length] : e.key === "ArrowLeft" ? ids[(i - 1 + ids.length) % ids.length] : null;
      if (next) { e.preventDefault(); open(next, { remember: true }).then(() => buttons.get(next).focus()); }
    });
    buttons.set(s.id, b);
    list.append(b);
  }
  const fromHash = tabsInHash() ? decodeURIComponent(location.hash.slice(1)) : "";
  // a remembered tab that is now hidden behind the internals switch is not reopened
  const hidden = (s) => hideInternal && s.internal && document.documentElement.dataset.internals !== "on";
  const remembered = storageKey ? readPref(storageKey) : null;
  const firstPublic = specs.find((s) => !s.internal) || specs[0];
  const start = [fromHash, remembered].find((id) => id && specs.some((s) => s.id === id && (id === fromHash || !hidden(s)))) || firstPublic.id;
  open(start, { scroll: false, push: false });
  if (tabsInHash()) {
    window.addEventListener("hashchange", () => {
      const id = decodeURIComponent(location.hash.slice(1));
      if (specs.some((s) => s.id === id)) open(id, { scroll: true, push: false });
    });
  }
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
