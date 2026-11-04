// Address fragments of the single-page artifact. The host allows a plain
// #name only (letters, digits and hyphens: no query string, no #/path, no
// #key=value), so the page and its parameters are spelled in one word:
//   #sector              a page
//   #star-<tic>          the star page for one star      (#star: the default star)
//   #signal-<tic>-<rank> the signal page for one signal  (#signal-<tic>: rank 1)
//   #control-<tic>       the positive-control page for one control star
//   #term-<id>           a glossary entry (opens the Glossary page at that term)
// Pure functions, no DOM: tests/testthat runs them in node.

const TERM_PREFIX = "term-";
// Names the host reserves for itself; no page may be called one of them.
export const RESERVED = ["settings", "sidebar", "customize", "upgrade", "downloads"];

const isId = (s) => /^[0-9]{1,12}$/.test(s);

// fragment text (with or without the leading #) -> {page, tic, rank, term, known}
// `pages` lists the page names; an unknown or empty fragment opens the first page.
export function parseHash(hash, pages) {
  const text = String(hash || "").replace(/^#/, "");
  const none = { page: pages[0], tic: null, rank: null, term: null, known: text === "" };
  if (text === "") return none;
  if (text.startsWith(TERM_PREFIX) && text.length > TERM_PREFIX.length) {
    return { page: "glossary", tic: null, rank: null, term: text.slice(TERM_PREFIX.length), known: true };
  }
  const parts = text.split("-");
  const [name, a, b] = parts;
  if (!pages.includes(name) || parts.length > 3) return none;
  if (a !== undefined && !isId(a)) return none;
  if (b !== undefined && (name !== "signal" || !isId(b))) return none;
  return { page: name, tic: a === undefined ? null : Number(a), rank: b === undefined ? null : Number(b), term: null, known: true };
}

// The fragment for a page and its parameters (the inverse of parseHash).
export function hashFor(page, tic = null, rank = null) {
  let h = `#${page}`;
  if (tic !== null && tic !== undefined) h += `-${tic}`;
  if (rank !== null && rank !== undefined && tic !== null && tic !== undefined) h += `-${rank}`;
  return h;
}

// A key that changes exactly when the page's content must be drawn again.
export function mountKey(route) {
  return [route.page, route.tic ?? "", route.rank ?? ""].join(":");
}
