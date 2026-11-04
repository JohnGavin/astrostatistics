// Viewer preferences kept in localStorage. Storage can be blocked or can throw
// (a private window, cleared site data), so every access is guarded and a page
// renders correctly without it: a read gives null, a write is dropped.

export function readPref(key) {
  try { return window.localStorage.getItem(key); } catch (_) { return null; }
}

export function writePref(key, value) {
  try { window.localStorage.setItem(key, value); } catch (_) { /* no storage: the choice lasts for this page only */ }
}
