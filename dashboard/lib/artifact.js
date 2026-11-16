// Entry of the single-page artifact: the whole dashboard in one HTML page, each
// dashboard page a <section> shown by the address fragment (route.js). It
// configures the shared data layer (dash.js) with the snapshot backend, links
// that are fragments, and parameters read from the fragment; the charts
// (charts.js) are the same code the Quarto site runs.
//
// index.html is written by scripts/build_dashboard_artifact.R; this file expects
// its markup: a nav of .pills a[data-page], one section#page-<name> per page, and
// in each chart page a #tabs-<name> host (and #chips-<name> where the page has
// headline chips).

import { configure, el, loadTable, sector } from "./dash.js";
import * as snapshot from "./backend-snapshot.js";
import { parseHash, hashFor, mountKey } from "./route.js";
import "./chrome.js";   // wires the internals switch and the text-size buttons
import { mountPage } from "./charts.js";
import { renderDetails } from "./details.js";

// Where the current page's parameters live: in the route, not in a query string.
const params = { tic: null, rank: null };
configure({
  backend: snapshot,
  links: {
    page: (name) => hashFor(name),
    star: (tic) => hashFor("star", tic),
    signal: (tic, rank) => hashFor("signal", tic, rank),
    term: (id) => `#term-${id}`,
  },
  params: () => {
    const q = new URLSearchParams();
    if (params.tic !== null) q.set("tic", String(params.tic));
    if (params.rank !== null) q.set("rank", String(params.rank));
    return q;
  },
  tabsInHash: false,
});

const pages = Array.from(document.querySelectorAll(".pills a[data-page]")).map((a) => a.dataset.page);
const section = (name) => document.getElementById(`page-${name}`);
const mounted = new Map();   // page -> mountKey of what is drawn there

// The star the Star page opens when the fragment names none: the searched star
// with the strongest signal that has a light curve in the snapshot.
async function defaultStar() {
  const rows = (await loadTable("stars")).filter((r) => r.cad_offset !== null && Number.isFinite(r.best_snr));
  if (rows.length === 0) throw new Error("the snapshot has no star with a light curve");
  return rows.reduce((a, b) => (b.best_snr > a.best_snr ? b : a)).tic_id;
}

// A box to open a star by its TIC id, with the ids that have a light curve offered.
async function starPicker(host) {
  const stars = (await loadTable("stars")).filter((r) => r.cad_offset !== null).sort((a, b) => a.tic_id - b.tic_id);
  const ids = new Set(stars.map((r) => r.tic_id));
  const status = el("span", { role: "status" });
  const input = el("input", { type: "text", inputmode: "numeric", list: "star-ids", autocomplete: "off", placeholder: "TIC id", "aria-label": "TIC id of the star to open" });
  const go = () => {
    const tic = Number(input.value.trim());
    if (ids.has(tic)) { status.textContent = ""; location.hash = hashFor("star", tic); }
    else status.textContent = `${input.value.trim() || "That"} is not a star with a light curve in this snapshot.`;
  };
  input.addEventListener("keydown", (e) => { if (e.key === "Enter") go(); });
  host.replaceChildren(
    el("div", { class: "controls" },
      el("label", {}, "Open a star by TIC id", input),
      el("button", { type: "button", class: "toggle", onclick: go }, "Open"),
      status),
    el("datalist", { id: "star-ids" }, stars.map((r) => el("option", { value: String(r.tic_id) }))));
}

async function mountRoute(route) {
  const key = mountKey(route);
  if (mounted.get(route.page) === key) return;
  mounted.set(route.page, key);
  params.tic = route.tic;
  params.rank = route.rank;
  if (document.getElementById(`page-${route.page}`)?.hasAttribute("data-static")) return;   // glossary, FAQ: static content, written by the build
  if (route.page === "details") {
    renderDetails(document.getElementById("facts"), { builtWith: document.querySelector('meta[name="generator"]').content });
    return;
  }
  const tabs = document.getElementById(`tabs-${route.page}`);
  const chips = document.getElementById(`chips-${route.page}`);
  await mountPage(route.page, tabs, chips);
}

let current = null;
async function show() {
  let route = parseHash(location.hash, pages);
  if (route.page === "star" && route.tic === null) {
    try {
      route = { ...route, tic: await defaultStar() };
      history.replaceState(null, "", hashFor("star", route.tic));
    } catch (err) {
      console.error(err);
    }
  }
  const changedPage = !current || current.page !== route.page;
  current = route;
  for (const name of pages) section(name).classList.toggle("active", name === route.page);
  for (const a of document.querySelectorAll(".pills a[data-page]")) {
    if (a.dataset.page === route.page) a.setAttribute("aria-current", "page");
    else a.removeAttribute("aria-current");
  }
  if (changedPage && route.term === null) window.scrollTo(0, 0);
  await mountRoute(route);
  if (route.term !== null) window.dispatchEvent(new Event("glossary:target"));   // glossary-page.js opens the term's tab and scrolls to it
}

window.addEventListener("hashchange", () => { show(); });
document.getElementById("eyebrow").textContent = `TESS sector ${sector} transit search`;
show().then(() => starPicker(document.getElementById("picker-star")))
  .catch((err) => { console.error(err); document.getElementById("picker-star").replaceChildren(el("div", { class: "error", role: "alert" }, `The star list could not be read: ${err.message}`)); });
