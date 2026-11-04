// The snapshot data backend: the same tables and light curves as the live site,
// read from files published beside the page (relative addresses), with no
// database engine and no network access beyond the page's own files. The
// single-page artifact configures it (lib/artifact.js); scripts/
// build_dashboard_artifact.R writes the files (R/dashboard_artifact.R).
//
// Files, all under data/:
//   <table>.json    columnar JSON of one hosted table: {n, columns: {name: [..]}}
//   lc_index.json   where each star's light curve sits in the packed chunk files
//   lc_NNN.json     packed light curves, base64 text ({encoding, bytes, data}); the
//                   bytes are, per star, `rows` little-endian float32 times (days
//                   after time_base) then `rows` float32 fluxes
//   snapshot.json   when and from where the snapshot was taken, its time range
//   MANIFEST.csv    every file with its bytes, sha256 and source
//
// A backend answers prefetch(names), loadTable(name) -> rows, readStar(row),
// sectorTimeRange() and, for the Details page, snapshotInfo().

import { parseCsv } from "./astro.js";
import { TABLES, mark } from "./dash.js";

const DATA_DIR = "data/";

async function fetchOk(name, what) {
  const res = await fetch(`${DATA_DIR}${name}`);
  if (!res.ok) throw new Error(`${what ?? name} answered ${res.status}`);
  return res;
}

// A cached, retryable read of one data file.
function cached(load) {
  const store = new Map();
  return (key) => {
    if (!store.has(key)) {
      const p = load(key);
      p.catch(() => store.delete(key));
      store.set(key, p);
    }
    return store.get(key);
  };
}

const jsonFile = cached(async (name) => (await fetchOk(name)).json());
const chunkFile = cached(async (name) => {
  mark(`chunk:${name}:fetch`);
  const buf = decodeChunk(await (await fetchOk(name)).json(), name);
  mark(`chunk:${name}`);
  return buf;
});

// A chunk file's JSON ({encoding, bytes, data}) -> the packed bytes as an
// ArrayBuffer. The host serves no binary type, so the bytes travel as base64 text.
// Pure so a node test can run it.
export function decodeChunk(doc, name = "chunk") {
  if (!doc || doc.encoding !== "base64-float32-le" || typeof doc.data !== "string") {
    throw new Error(`${name} is not a base64-float32-le chunk`);
  }
  const text = atob(doc.data);
  const bytes = new Uint8Array(text.length);
  for (let i = 0; i < text.length; i++) bytes[i] = text.charCodeAt(i);
  if (bytes.length !== doc.bytes) throw new Error(`${name} decodes to ${bytes.length} bytes; it says ${doc.bytes}`);
  return bytes.buffer;
}

export const description = { kind: "snapshot", source: "files published beside the page" };

// Columnar JSON -> an array of plain row objects (what the live backend returns).
export function rowsFromColumns(table) {
  const names = Object.keys(table.columns);
  const out = new Array(table.n);
  for (let i = 0; i < table.n; i++) {
    const o = {};
    for (const k of names) o[k] = table.columns[k][i];
    out[i] = o;
  }
  return out;
}

const tableCache = cached(async (name) => rowsFromColumns(await jsonFile(`${name}.json`)));

export function prefetch(names) {
  for (const n of names) if (TABLES.includes(n)) tableCache(n).catch(() => { /* the error shows where the table is used */ });
}

export function loadTable(name) {
  if (!TABLES.includes(name)) return Promise.reject(new Error(`unknown table ${name}`));
  return tableCache(name);
}

export async function sectorTimeRange() {
  const meta = await jsonFile("snapshot.json");
  const r = meta.time_range;
  if (!r || !Number.isFinite(r.lo) || !Number.isFinite(r.hi)) throw new Error("snapshot.json has no time range");
  return { lo: r.lo, hi: r.hi };
}

// One star's packed light curve, cut out of its chunk file. Pure so a node test
// can run it on bytes it builds itself.
export function decodeStar(buf, offset, rows, timeBase) {
  const need = offset + rows * 8;
  if (!Number.isInteger(rows) || rows < 1 || offset % 4 !== 0 || need > buf.byteLength) {
    throw new Error(`the light curve (${rows} rows at byte ${offset}) does not fit its chunk of ${buf.byteLength} bytes`);
  }
  const t = new Float32Array(buf, offset, rows);
  const f = new Float32Array(buf, offset + rows * 4, rows);
  return { time: Float64Array.from(t, (x) => timeBase + x), flux: Float64Array.from(f) };
}

export async function readStar(row) {
  const index = await jsonFile("lc_index.json");
  const at = index.stars[String(row.tic_id)];
  if (!at) throw new Error(`TIC ${row.tic_id} has no light curve in this snapshot (it has none in the dataset, or it was left out)`);
  const [chunk, offset, rows] = at;
  const buf = await chunkFile(index.chunks[chunk].file);
  if (buf.byteLength !== index.chunks[chunk].bytes) {
    throw new Error(`${index.chunks[chunk].file} decodes to ${buf.byteLength} bytes; the index says ${index.chunks[chunk].bytes}`);
  }
  mark("star:fetch");
  const lc = decodeStar(buf, offset, rows, index.time_base);
  mark("star:decoded");
  return { ...lc, note: `In this snapshot a light curve is ${index.bin_minutes}-minute bin means, not single cadences.` };
}

// For the Details page: the snapshot's description and its file list.
export async function snapshotInfo() {
  const [meta, manifest] = await Promise.all([jsonFile("snapshot.json"), fetchOk("MANIFEST.csv").then((r) => r.text())]);
  return { meta, files: parseCsv(manifest) };
}
