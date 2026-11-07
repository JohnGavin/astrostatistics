// Text size: one number, in pixels, drives every size on the page. The root font
// size is the --fs-base token (css/dashboard.css, the one home of the default);
// every other size is rem or em, so changing the token scales text, tables,
// charts and popups together.
//
// A classic script, loaded in the page head right after the stylesheet so the
// saved size is applied before the first paint (no flash). chrome.js wires the
// A- and A+ buttons to window.AstroTextSize. Used by the Quarto site and by the
// single-page artifact: one implementation.
//
// A choice is kept per viewer in localStorage. Storage may be blocked or throw,
// so every access is guarded and the page works without it. The saved size is
// stored with the version of the default it was made against: when the default in
// the stylesheet changes, DEFAULT_VERSION is raised and a size saved against an
// older default is ignored once, so the new default reaches returning viewers; a
// size chosen after that is kept exactly as before.
(function () {
  "use strict";

  var SIZE_KEY = "astro-fs";
  var VERSION_KEY = "astro-fs-default-version";
  var MIN_PX = 19;           // the old default: A- can go back to it, never below (small tokens keep their 16 px floor)
  var MAX_PX = 32;
  var STEP_PX = 1;
  var DEFAULT_VERSION = 2;   // raise it whenever --fs-base in dashboard.css changes (2: 19 px -> 25 px)

  var root = document.documentElement;
  var listeners = [];

  function readNumber(key) {
    try { return parseInt(window.localStorage.getItem(key), 10); } catch (e) { return NaN; }
  }
  function write(key, value) {
    try { window.localStorage.setItem(key, String(value)); } catch (e) { /* no storage: the size lasts for this page */ }
  }
  function clamp(px) { return Math.max(MIN_PX, Math.min(MAX_PX, px)); }

  // The stylesheet's own default, read before any saved size is applied.
  var defaultPx = parseFloat(window.getComputedStyle(root).getPropertyValue("--fs-base"));
  var current = defaultPx;

  var saved = readNumber(SIZE_KEY);
  var savedVersion = readNumber(VERSION_KEY);
  if (isFinite(saved) && saved >= MIN_PX && saved <= MAX_PX && savedVersion === DEFAULT_VERSION) {
    current = saved;
    root.style.setProperty("--fs-base", current + "px");
  }

  function set(px) {
    if (!isFinite(px)) return current;
    current = clamp(px);
    root.style.setProperty("--fs-base", current + "px");
    write(SIZE_KEY, current);
    write(VERSION_KEY, DEFAULT_VERSION);
    listeners.forEach(function (f) { f(current); });
    return current;
  }

  window.AstroTextSize = {
    min: MIN_PX,
    max: MAX_PX,
    get: function () { return current; },
    change: function (steps) { return set(current + steps * STEP_PX); },
    onChange: function (f) { listeners.push(f); }
  };
})();
