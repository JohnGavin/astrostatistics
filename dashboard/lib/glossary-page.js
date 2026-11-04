// Glossary page behaviour: category tabs, the filter box, and opening the tab
// that holds the term named in the address (#term-<id>). A classic script so the
// standalone page can inline it unchanged. Without it the page still works: every
// category is shown, one after the other.
(function () {
  "use strict";

  var host = document.getElementById("glossary-tabs");
  if (!host) return;

  var tabs = Array.prototype.slice.call(host.querySelectorAll('[role="tab"]'));
  var panels = tabs.map(function (t) { return document.getElementById(t.getAttribute("aria-controls")); });
  var terms = Array.prototype.slice.call(host.querySelectorAll("article.term"));
  var search = document.getElementById("gl-search");
  var count = document.getElementById("gl-count");
  var current = 0;

  // lower-cased text of each entry, for the filter
  var haystack = terms.map(function (t) { return t.textContent.toLowerCase(); });

  function select(i, focusTab) {
    current = i;
    tabs.forEach(function (t, k) {
      var on = k === i;
      t.setAttribute("aria-selected", on ? "true" : "false");
      t.tabIndex = on ? 0 : -1;
      panels[k].hidden = !on;
    });
    if (focusTab) tabs[i].focus();
  }

  function panelIndexOf(node) {
    var p = node && node.closest ? node.closest('[role="tabpanel"]') : null;
    return panels.indexOf(p);
  }

  function markTarget() {
    var id = decodeURIComponent(location.hash.replace(/^#/, ""));
    terms.forEach(function (t) { t.classList.remove("is-target"); });
    var el = id ? document.getElementById(id) : null;
    if (!el || !host.contains(el)) return;
    var k = panelIndexOf(el);
    if (k >= 0) {
      if (search && search.value) { search.value = ""; applyFilter(); }
      select(k, false);
    }
    var art = el.closest("article.term") || el;
    art.classList.add("is-target");
    art.scrollIntoView({ block: "start" });
  }

  function applyFilter() {
    var q = search ? search.value.trim().toLowerCase() : "";
    var shown = 0;
    var perPanel = panels.map(function () { return 0; });
    terms.forEach(function (t, k) {
      var hit = q === "" || haystack[k].indexOf(q) >= 0;
      t.hidden = !hit;
      if (hit) {
        shown += 1;
        perPanel[panelIndexOf(t)] += 1;
      }
    });
    tabs.forEach(function (t, k) {
      t.classList.toggle("is-empty", perPanel[k] === 0);
      var n = t.querySelector(".tab-count");
      if (n) n.textContent = String(perPanel[k]);
    });
    if (count) count.textContent = q === "" ? "" : shown + " of " + terms.length + " entries";
    if (q !== "" && perPanel[current] === 0) {
      var first = perPanel.findIndex(function (n) { return n > 0; });
      if (first >= 0) select(first, false);
    }
  }

  tabs.forEach(function (t, i) {
    t.addEventListener("click", function () { select(i, false); });
    t.addEventListener("keydown", function (ev) {
      var next = null;
      if (ev.key === "ArrowRight") next = (i + 1) % tabs.length;
      else if (ev.key === "ArrowLeft") next = (i + tabs.length - 1) % tabs.length;
      else if (ev.key === "Home") next = 0;
      else if (ev.key === "End") next = tabs.length - 1;
      if (next !== null) {
        ev.preventDefault();
        select(next, true);
      }
    });
  });
  if (search) search.addEventListener("input", applyFilter);
  window.addEventListener("hashchange", markTarget);
  // A host page that shows this page only when its address asks for it (the
  // single-page artifact) dispatches this once the page is visible, because
  // scrolling to a term inside a hidden page does nothing.
  window.addEventListener("glossary:target", markTarget);

  select(0, false);
  applyFilter();
  markTarget();
})();
