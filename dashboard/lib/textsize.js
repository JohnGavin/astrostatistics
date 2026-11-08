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
  // The default is NOT written here: it is --fs-base in css/dashboard.css, read below.
  // A click multiplies or divides the size by RATIO (rounded to whole px, at least 1 px),
  // so every click is as visible at 40 px as at 25 px. The range is relative to the
  // default: STEPS_DOWN clicks below it, STEPS_UP clicks above it.
  var RATIO = 1.1;
  var STEPS_DOWN = 5;        // A- can go this many steps below the default, never lower (small tokens keep their 16 px floor)
  var STEPS_UP = 4;
  var DEFAULT_VERSION = 3;   // raise it whenever --fs-base in dashboard.css changes (2: 19 -> 25 px; 3: 25 -> 40 px)

  var root = document.documentElement;
  var listeners = [];

  function readNumber(key) {
    try { return parseInt(window.localStorage.getItem(key), 10); } catch (e) { return NaN; }
  }
  function write(key, value) {
    try { window.localStorage.setItem(key, String(value)); } catch (e) { /* no storage: the size lasts for this page */ }
  }

  // The stylesheet's own default, read before any saved size is applied.
  var defaultPx = parseFloat(window.getComputedStyle(root).getPropertyValue("--fs-base"));
  var MIN_PX = Math.round(defaultPx / Math.pow(RATIO, STEPS_DOWN));
  var MAX_PX = Math.round(defaultPx * Math.pow(RATIO, STEPS_UP));
  function clamp(px) { return Math.max(MIN_PX, Math.min(MAX_PX, px)); }
  // The size one click away: x RATIO or / RATIO, rounded, and never the same size.
  function next(px, steps) {
    var n = steps > 0 ? Math.max(px + 1, Math.round(px * RATIO)) : Math.min(px - 1, Math.round(px / RATIO));
    return n;
  }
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
    change: function (steps) {
      var px = current;
      for (var i = 0; i < Math.abs(steps); i++) px = next(px, steps);
      return set(px);
    },
    onChange: function (f) { listeners.push(f); }
  };
})();
