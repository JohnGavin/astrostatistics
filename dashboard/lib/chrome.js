// Page chrome: current-page pill, internals toggle, text-size toggle.
// Small and dependency-free so every page loads it. Preferences live in
// localStorage when it works; the page renders correctly without it.

const SIZES = [
  { id: "s", label: "A", px: 14 },
  { id: "m", label: "A+", px: 16 },
  { id: "l", label: "A++", px: 18 },
];

function readPref(key) {
  try { return window.localStorage.getItem(key); } catch (_) { return null; }
}
function writePref(key, value) {
  try { window.localStorage.setItem(key, value); } catch (_) { /* no storage: the choice lasts for this page only */ }
}

function applySize(id) {
  const s = SIZES.find((x) => x.id === id) || SIZES[1];
  document.documentElement.style.setProperty("--fs-base", `${s.px}px`);
  document.documentElement.dataset.size = s.id;
  return s;
}

export function initChrome() {
  // current page pill
  const here = location.pathname.split("/").pop() || "index.html";
  for (const a of document.querySelectorAll(".pills a")) {
    const target = a.getAttribute("href");
    if (target === here || (here === "" && target === "index.html")) a.setAttribute("aria-current", "page");
  }

  // internals toggle
  const btn = document.getElementById("toggle-internals");
  if (btn) {
    const set = (on) => {
      document.documentElement.dataset.internals = on ? "on" : "off";
      btn.setAttribute("aria-pressed", String(on));
      writePref("astro-internals", on ? "on" : "off");
    };
    set(readPref("astro-internals") === "on");
    btn.addEventListener("click", () => set(btn.getAttribute("aria-pressed") !== "true"));
  }

  // text-size toggle: one token (--fs-base) drives every size
  const sizeBtn = document.getElementById("toggle-size");
  if (sizeBtn) {
    let s = applySize(readPref("astro-size") || "m");
    sizeBtn.textContent = s.label;
    sizeBtn.addEventListener("click", () => {
      const next = SIZES[(SIZES.findIndex((x) => x.id === s.id) + 1) % SIZES.length];
      s = applySize(next.id);
      sizeBtn.textContent = s.label;
      writePref("astro-size", s.id);
    });
  }
}

initChrome();
