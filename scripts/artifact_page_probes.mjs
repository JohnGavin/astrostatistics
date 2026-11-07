// Page probes for scripts/check_artifact_browser.mjs: functions that run inside the
// page (as source text, evaluated by the DevTools protocol) and answer from what the
// rendering engine computed, not from the stylesheet text.
//   FONT_PROBE      the computed font size of every visible piece of text on the
//                   active page (text nodes, SVG text, form controls), and the smallest
//   LABEL_PROBE     every technical label (chip, table head, legend entry, tab) that
//                   has no glossary link and no data-term, minus the allowed ones
//   CONTRAST_PROBE  the WCAG contrast ratio of every visible piece of text against the
//                   background it is drawn on, and the weakest
// Each returns a plain object; nothing here touches the network.

// Smallest computed size, in px, that any text may have: 12 pt.
export const MIN_FONT_PX = 16;
// Smallest WCAG contrast ratio: 4.5 for text under 24 px (18 pt), 3 for larger text.
export const MIN_CONTRAST = 4.5;
export const MIN_CONTRAST_LARGE = 3;

// Shared by the probes: is this element drawn on the screen (not display:none, not
// hidden, not collapsed, not inside the screen-reader-only clip)?
const VISIBLE = `
  const drawn = (el) => {
    if (!el || el.nodeType !== 1) return false;
    if (el.closest('.sr-only, [hidden], script, style, title, template')) return false;
    const cs = getComputedStyle(el);
    if (cs.visibility === 'hidden' || cs.display === 'none') return false;
    return el.getClientRects().length > 0;
  };
  const label = (el) => (el.tagName.toLowerCase() + (el.classList.length ? '.' + Array.from(el.classList).join('.') : ''));
`;

// Visible text on the active page, plus any open glossary popup and chart tooltip.
export const FONT_PROBE = `(() => {
  ${VISIBLE}
  const scope = [document.querySelector('.page.active'), document.querySelector('.gl-pop:not([hidden])')].filter(Boolean);
  const header = document.querySelector('.topnav');
  if (header) scope.push(header);
  let min = { px: Infinity, what: null, text: null };
  let n = 0;
  const note = (el, text) => {
    const px = parseFloat(getComputedStyle(el).fontSize);
    n++;
    if (px < min.px) min = { px, what: label(el), text: String(text).trim().slice(0, 40) };
  };
  for (const root of scope) {
    const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    for (let node = walker.nextNode(); node; node = walker.nextNode()) {
      if (!node.nodeValue.trim()) continue;
      if (drawn(node.parentElement)) note(node.parentElement, node.nodeValue);
    }
    for (const c of root.querySelectorAll('input, select, textarea')) {
      if (drawn(c)) note(c, c.placeholder || c.value || c.name || 'control');
    }
  }
  return { min: min.px === Infinity ? null : min.px, what: min.what, text: min.text, n };
})()`;

// Labels that should be glossary links. \`allowed\` is the list of label texts that
// need none (glossary/label_allow.json), passed in as JSON.
export const labelProbe = (allowed) => `(() => {
  ${VISIBLE}
  const allowed = new Set(${JSON.stringify(allowed)});
  const root = document.querySelector('.page.active');
  const missing = [];
  let seen = 0;
  const text = (el, skip) => {
    const clone = el.cloneNode(true);
    for (const s of clone.querySelectorAll(skip)) s.remove();
    return clone.textContent.replace(/\\s+/g, ' ').trim();
  };
  const linked = (el) => !!el.querySelector('a.gl, [data-term]') || el.hasAttribute('data-term');
  for (const chip of root.querySelectorAll('.chip')) {
    if (!drawn(chip)) continue;
    seen++;
    const t = text(chip, 'b, svg, .gl-pop');
    if (!linked(chip) && !allowed.has(t)) missing.push('chip: ' + t);
  }
  for (const th of root.querySelectorAll('table.data th')) {
    if (!drawn(th)) continue;
    seen++;
    const t = text(th, 'button, .gl-pop');
    const sortName = (th.querySelector('button.sort') || {}).getAttribute ? th.querySelector('button.sort').getAttribute('aria-label') : null;
    const btn = th.querySelector('button');
    const name = t || (sortName || (btn ? btn.textContent : '') || '').replace(/^Sort by /, '').trim();
    if (!linked(th) && !allowed.has(name)) missing.push('table head: ' + name);
  }
  for (const tab of root.querySelectorAll('[role=tab]')) {
    if (!drawn(tab)) continue;
    seen++;
    const t = text(tab, '.gl-pop');
    if (!tab.hasAttribute('data-term') && !allowed.has(t)) missing.push('tab: ' + t);
  }
  return { seen, missing };
})()`;

// Contrast of every visible text against what is behind it, in the current theme.
// Colours are normalised through a canvas, so any CSS colour syntax is read the way
// the engine reads it. A semi-transparent background is composited onto the one
// behind it; an element's opacity (and its ancestors') lowers the text's alpha.
export const CONTRAST_PROBE = `(() => {
  ${VISIBLE}
  const cv = document.createElement('canvas').getContext('2d', { willReadFrequently: true });
  const rgba = (css) => {
    cv.clearRect(0, 0, 1, 1);
    cv.fillStyle = '#000'; cv.fillStyle = css;
    cv.fillRect(0, 0, 1, 1);
    const d = cv.getImageData(0, 0, 1, 1).data;
    return [d[0], d[1], d[2], d[3] / 255];
  };
  const over = (top, under) => {
    const a = top[3] + under[3] * (1 - top[3]);
    if (a === 0) return [0, 0, 0, 0];
    return [0, 1, 2].map((i) => (top[i] * top[3] + under[i] * under[3] * (1 - top[3])) / a).concat([a]);
  };
  const lum = ([r, g, b]) => {
    const f = (c) => { c /= 255; return c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4); };
    return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b);
  };
  const ratio = (a, b) => { const x = lum(a), y = lum(b); return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05); };
  const backdrop = (el) => {
    let layers = [];
    for (let n = el; n && n.nodeType === 1; n = n.parentElement) {
      const bg = rgba(getComputedStyle(n).backgroundColor);
      if (bg[3] > 0) layers.push(bg);
      if (bg[3] === 1) break;
    }
    let out = [255, 255, 255, 1];                       // the host's white page
    for (let i = layers.length - 1; i >= 0; i--) out = over(layers[i], out);
    return out;
  };
  const opacity = (el) => { let o = 1; for (let n = el; n && n.nodeType === 1; n = n.parentElement) o *= parseFloat(getComputedStyle(n).opacity); return o; };
  const scope = [document.querySelector('.page.active'), document.querySelector('.gl-pop:not([hidden])'), document.querySelector('.topnav')].filter(Boolean);
  let worst = { ratio: Infinity, what: null, text: null, px: null, need: null };
  const failing = [];
  let n = 0;
  const seen = new Set();
  for (const root of scope) {
    const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    for (let node = walker.nextNode(); node; node = walker.nextNode()) {
      const el = node.parentElement;
      if (!node.nodeValue.trim() || !drawn(el)) continue;
      const cs = getComputedStyle(el);
      const svgText = el.closest('svg') && el.namespaceURI === 'http://www.w3.org/2000/svg';
      const fg = rgba(svgText ? cs.fill : cs.color);
      const key = label(el) + '|' + cs.color + '|' + cs.fill + '|' + cs.backgroundColor;
      const bg = backdrop(el);
      fg[3] *= opacity(el);
      const text = over(fg, bg);
      const r = ratio(text, bg);
      const px = parseFloat(cs.fontSize);
      const bold = parseInt(cs.fontWeight, 10) >= 700;
      const need = px >= 24 || (px >= 18.66 && bold) ? ${MIN_CONTRAST_LARGE} : ${MIN_CONTRAST};
      n++;
      if (r / need < worst.ratio / (worst.need || 1)) worst = { ratio: r, what: label(el), text: node.nodeValue.trim().slice(0, 30), px, need };
      if (r < need && !seen.has(key)) { seen.add(key); failing.push(label(el) + ' "' + node.nodeValue.trim().slice(0, 24) + '" ' + r.toFixed(2) + ' < ' + need); }
    }
  }
  return { n, worst: worst.ratio === Infinity ? null : worst, failing };
})()`;
