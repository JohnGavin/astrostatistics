// Page chrome: current-page pill, internals toggle, text-size buttons. Small and
// dependency-free so every page loads it, on the Quarto site and in the
// single-page artifact alike. Preferences live in localStorage when it works; the
// page renders correctly without it. The text-size logic itself is in
// textsize.js (a classic script loaded in the head, so the saved size applies
// before the first paint); this file only wires the buttons to it.

import { readPref, writePref } from "./prefs.js";

const INTERNALS_KEY = "astro-internals";

// Turn the internals switch on or off. `remember` false shows the pages without
// changing what the viewer saved (a link to an internals page opens it that way).
export function setInternals(on, { remember = true } = {}) {
  document.documentElement.dataset.internals = on ? "on" : "off";
  const btn = document.getElementById("toggle-internals");
  if (btn) btn.setAttribute("aria-pressed", String(on));
  if (remember) writePref(INTERNALS_KEY, on ? "on" : "off");
}

function wireTextSize() {
  const dec = document.getElementById("fs-dec");
  const inc = document.getElementById("fs-inc");
  const size = window.AstroTextSize;
  if (!dec || !inc) return;
  if (!size) {
    // textsize.js did not load: say so rather than offer buttons that do nothing
    dec.disabled = true;
    inc.disabled = true;
    return;
  }
  const show = (px) => {
    dec.disabled = px <= size.min;
    inc.disabled = px >= size.max;
    const text = `Text size ${px} px`;
    dec.title = `Smaller text (${text})`;
    inc.title = `Larger text (${text})`;
  };
  dec.addEventListener("click", () => size.change(-1));
  inc.addEventListener("click", () => size.change(1));
  size.onChange(show);
  show(size.get());
}

export function initChrome() {
  // current page pill (the Quarto site: one file per page)
  const here = location.pathname.split("/").pop() || "index.html";
  for (const a of document.querySelectorAll(".pills a")) {
    const target = a.getAttribute("href");
    if (target === here || (here === "" && target === "index.html")) a.setAttribute("aria-current", "page");
  }

  // internals toggle
  const btn = document.getElementById("toggle-internals");
  if (btn) {
    setInternals(readPref(INTERNALS_KEY) === "on", { remember: false });
    btn.addEventListener("click", () => setInternals(btn.getAttribute("aria-pressed") !== "true"));
  }

  wireTextSize();
}

initChrome();
