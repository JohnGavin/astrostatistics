// Glossary popups. Any link to a glossary term (glossary.html#term-<id>, or
// #term-<id> on the glossary page and the standalone page), and any element with
// a data-term attribute (a tab button), shows a small
// interactive popup on hover and on keyboard focus: the term, its one-line
// definition, a link to the term's entry, and its authoritative links.
//
// The text comes from glossary.json, generated from glossary/terms.yml at build
// time (the standalone page embeds the same data in a script tag, id
// "glossary-data"). Nothing is typed here. A classic script, not a module, so
// the standalone page can inline it unchanged.
//
// Keyboard: focusing a term link opens its popup, which is placed right after
// the link in the page, so Tab moves into the popup's links and on; Escape
// closes it and returns focus to the link. The popup stays open while the
// pointer is over it, so its links can be clicked.
(function () {
  "use strict";

  var SHOW_DELAY_MS = 120;
  var HIDE_DELAY_MS = 260;
  var POP_ID = "gl-pop";

  var data = null;
  var loading = null;
  var pop = null;
  var current = null;
  var showTimer = null;
  var hideTimer = null;

  // The term id an element stands for, or null when it is not a glossary trigger. A
  // trigger is a link to a glossary entry, or any element carrying data-term (a
  // tab is a button, and a button cannot hold a link).
  function termId(a) {
    if (!a || a.nodeType !== 1 || a.classList.contains("permalink")) return null;
    if (pop && pop.contains(a)) return null;
    if (a.hasAttribute("data-term")) return a.getAttribute("data-term");
    if (a.tagName !== "A") return null;
    var href = a.getAttribute("href") || "";
    var i = href.indexOf("#term-");
    if (i < 0) return null;
    var path = href.slice(0, i);
    if (path !== "" && !/(^|\/)glossary(_standalone)?\.html$/.test(path)) return null;
    return decodeURIComponent(href.slice(i + 6));
  }

  function loadData() {
    if (data) return Promise.resolve(data);
    if (loading) return loading;
    var inline = document.getElementById("glossary-data");
    if (inline) {
      try {
        data = JSON.parse(inline.textContent);
        return Promise.resolve(data);
      } catch (e) {
        return Promise.reject(e);
      }
    }
    loading = fetch(new URL("glossary.json", document.baseURI).href)
      .then(function (r) {
        if (!r.ok) throw new Error("HTTP " + r.status);
        return r.json();
      })
      .then(function (d) {
        data = d;
        return d;
      });
    return loading;
  }

  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined) e.textContent = text;
    return e;
  }

  // Where a term's entry lives, seen from the current document.
  function entryHref(id) {
    if (document.getElementById("term-" + id)) return "#term-" + id;
    return ((data && data.page) || "") + "#term-" + id;
  }

  function ensurePop() {
    if (pop) return pop;
    pop = el("div", "gl-pop");
    pop.id = POP_ID;
    pop.setAttribute("role", "dialog");
    pop.setAttribute("aria-label", "Glossary entry");
    pop.hidden = true;
    pop.addEventListener("mouseenter", cancelHide);
    pop.addEventListener("mouseleave", scheduleHide);
    pop.addEventListener("focusout", function (ev) {
      if (!ev.relatedTarget || !(pop.contains(ev.relatedTarget) || ev.relatedTarget === current)) scheduleHide();
    });
    return pop;
  }

  function fill(id) {
    var t = data && data.terms && data.terms[id];
    pop.textContent = "";
    if (!t) {
      pop.appendChild(el("p", "gl-pop-short", "This term is not in the glossary."));
      return false;
    }
    var head = el("p", "gl-pop-head");
    head.appendChild(el("strong", "gl-pop-term", t.term));
    if (t.aka) head.appendChild(el("span", "gl-pop-aka", " (" + t.aka + ")"));
    pop.appendChild(head);
    pop.appendChild(el("p", "gl-pop-short", t.short));
    var links = el("p", "gl-pop-links");
    var open = el("a", null, "Full entry");
    open.href = entryHref(id);
    links.appendChild(open);
    if (t.formula) {
      var f = el("a", null, "Formula and worked example");
      f.href = entryHref(t.formula.id);
      f.title = t.formula.term;
      links.appendChild(f);
    }
    pop.appendChild(links);
    if (t.links && t.links.length) {
      var more = el("p", "gl-pop-more");
      t.links.forEach(function (l) {
        var a = el("a", null, l.label);
        a.href = l.url;
        a.rel = "noopener";
        a.target = "_blank";
        more.appendChild(a);
      });
      pop.appendChild(more);
    }
    return true;
  }

  // Is a scrolling or clipping box between the trigger and the page? A popup placed
  // inside one (a table's scroll area) would be cut off by it.
  function clipped(anchor) {
    for (var n = anchor.parentElement; n && n !== document.body; n = n.parentElement) {
      var o = window.getComputedStyle(n);
      if (/(auto|scroll|hidden|clip)/.test(o.overflowX + " " + o.overflowY)) return true;
    }
    return false;
  }

  // The popup goes right after its trigger, so Tab moves into its links; inside a
  // clipping box it goes to the end of the page instead (the trigger is itself a
  // link to the entry).
  function attach(anchor) {
    if (clipped(anchor)) document.body.appendChild(pop);
    else anchor.insertAdjacentElement("afterend", pop);
  }

  function place(anchor) {
    // measure from the trigger's rectangle so it works wherever the popup sits
    pop.style.left = "0px";
    pop.style.top = "0px";
    var t = anchor.getBoundingClientRect();
    var r = (anchor.getClientRects()[0]) || t;
    var p = pop.getBoundingClientRect();
    var margin = 8;
    var x = Math.min(Math.max(margin, r.left), Math.max(margin, window.innerWidth - p.width - margin));
    var y = r.bottom + 4;
    if (y + p.height > window.innerHeight - margin && r.top - p.height - 4 > margin) y = r.top - p.height - 4;
    pop.style.left = (x - p.left) + "px";
    pop.style.top = (y - p.top) + "px";
  }

  function show(anchor) {
    cancelHide();
    loadData().then(function () {
      var id = termId(anchor);
      if (!id) return;
      ensurePop();
      fill(id);
      attach(anchor);
      pop.hidden = false;
      current = anchor;
      anchor.setAttribute("aria-describedby", POP_ID);
      place(anchor);
    }).catch(function (e) {
      ensurePop();
      pop.textContent = "";
      pop.appendChild(el("p", "gl-pop-short", "The glossary data could not be loaded (" + (e && e.message ? e.message : "error") + ")."));
      attach(anchor);
      pop.hidden = false;
      current = anchor;
      place(anchor);
    });
  }

  function hide(force) {
    cancelShow();
    if (!pop || pop.hidden) return;
    // a pointer leaving must not close a popup the keyboard is inside
    if (force !== true && pop.contains(document.activeElement)) return;
    pop.hidden = true;
    if (current) current.removeAttribute("aria-describedby");
    current = null;
  }

  function cancelShow() {
    if (showTimer) clearTimeout(showTimer);
    showTimer = null;
  }
  function cancelHide() {
    if (hideTimer) clearTimeout(hideTimer);
    hideTimer = null;
  }
  function scheduleHide() {
    cancelShow();
    cancelHide();
    hideTimer = setTimeout(function () { hide(false); }, HIDE_DELAY_MS);
  }

  function triggerOf(node) {
    var a = node && node.closest ? node.closest("a, [data-term]") : null;
    return termId(a) ? a : null;
  }

  document.addEventListener("mouseover", function (ev) {
    var a = triggerOf(ev.target);
    if (!a) return;
    cancelHide();
    if (a === current && pop && !pop.hidden) return;
    cancelShow();
    showTimer = setTimeout(function () { show(a); }, SHOW_DELAY_MS);
  });
  document.addEventListener("mouseout", function (ev) {
    var a = triggerOf(ev.target);
    if (!a) return;
    if (ev.relatedTarget && pop && pop.contains(ev.relatedTarget)) return;
    scheduleHide();
  });
  document.addEventListener("focusin", function (ev) {
    var a = triggerOf(ev.target);
    if (a) {
      cancelShow();
      show(a);
    }
  });
  document.addEventListener("focusout", function (ev) {
    var a = triggerOf(ev.target);
    if (!a) return;
    if (ev.relatedTarget && pop && pop.contains(ev.relatedTarget)) return;
    scheduleHide();
  });
  document.addEventListener("keydown", function (ev) {
    if (ev.key !== "Escape" || !pop || pop.hidden) return;
    var back = current;
    var inside = pop.contains(document.activeElement);
    hide(true);
    if (inside && back) back.focus();
  });
})();
