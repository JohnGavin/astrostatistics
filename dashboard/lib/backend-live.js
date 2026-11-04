// The live data backend: duckdb-wasm reading the tables hosted on Hugging Face.
// dash.js loads it when a page does not configure another backend (the
// single-page artifact configures lib/backend-snapshot.js and never loads this
// file, so the artifact ships no code that talks to Hugging Face).
//
// A backend answers four questions for the pages: prefetch(names), loadTable(name)
// -> rows, readStar(row) -> one star's light curve, sectorTimeRange() -> {lo, hi}.
//
// Loading order (why a page is fast): every small table is one whole-file
// fetch(), started when the page mounts and in parallel with the duckdb-wasm
// start-up; the bytes are registered with registerFileBuffer and queried
// locally. Reading them through registerFileURL would cost a probe, the footer
// and the data (several round trips, one after another on one connection).
// Only the light curve is a byte-range read, and cadences_10min.parquet is
// touched only by sectorTimeRange(), after the page is up.

import { sectorFromRepo, dataBase, resultRows, plainNumber } from "./astro.js";
import { HF_REPO, VERSIONS, TABLES, mark } from "./dash.js";

const HF_BASE = `https://huggingface.co/datasets/${HF_REPO}/resolve/main/`;
// Every data read uses DATA_BASE: Hugging Face, unless a page served from this
// machine asks for its own staged copy with ?data=local (astro.js dataBase).
const DATA_BASE = dataBase(location, HF_BASE);
const BLOB_FILE = "cadences_by_star.bin";
const HTTP_PARTIAL_CONTENT = 206;   // the status a byte-range request must answer with
const DUCKDB_URL = `https://cdn.jsdelivr.net/npm/@duckdb/duckdb-wasm@${VERSIONS.duckdbWasm}/+esm`;
const DUCKDB_DIST = `https://cdn.jsdelivr.net/npm/@duckdb/duckdb-wasm@${VERSIONS.duckdbWasm}/dist/`;

export const description = { kind: "live", source: `Hugging Face dataset ${HF_REPO}`, sector: sectorFromRepo(HF_REPO) };

const BUNDLES = {
  mvp: { mainModule: `${DUCKDB_DIST}duckdb-mvp.wasm`, mainWorker: `${DUCKDB_DIST}duckdb-browser-mvp.worker.js` },
  eh: { mainModule: `${DUCKDB_DIST}duckdb-eh.wasm`, mainWorker: `${DUCKDB_DIST}duckdb-browser-eh.worker.js` },
};

// The engine's WebAssembly file (6 MB over the wire) is most of the start-up
// time, and the worker only asks for it after the module import chain has run.
// Fetching it now, in parallel with that chain, puts it in the HTTP cache so the
// worker's own request is answered from there. It guesses the "eh" bundle (what
// current Chrome, Edge, Firefox and Safari pick); a browser that picks "mvp"
// wastes this download and nothing else.
function warmEngine() {
  for (const url of [BUNDLES.eh.mainModule, BUNDLES.eh.mainWorker]) {
    fetch(url).then((r) => r.arrayBuffer()).catch(() => { /* a warm-up only: the real request reports any failure */ });
  }
}

let dbPromise = null;
export function getDb() {
  if (!dbPromise) {
    mark("db:start");
    warmEngine();
    dbPromise = (async () => {
      // The dist .mjs imports "apache-arrow" by bare name, which a browser cannot
      // resolve; the +esm build rewrites it (browser/read_timing.html does the same).
      const duckdb = await import(DUCKDB_URL);
      mark("db:module");
      const bundle = await duckdb.selectBundle(BUNDLES);
      // A cross-origin worker script must be wrapped in a same-origin blob.
      const workerUrl = URL.createObjectURL(new Blob([`importScripts(${JSON.stringify(bundle.mainWorker)});`], { type: "text/javascript" }));
      const worker = new Worker(workerUrl);
      const db = new duckdb.AsyncDuckDB(new duckdb.VoidLogger(), worker);
      await db.instantiate(bundle.mainModule, bundle.pthreadWorker);
      URL.revokeObjectURL(workerUrl);
      const conn = await db.connect();
      mark("db:ready");
      return { duckdb, db, conn };
    })();
    dbPromise.catch(() => { dbPromise = null; });   // a failed start can be retried by reloading a tab
  }
  return dbPromise;
}

// resultRows (Arrow result -> plain objects; BIGINT -> Number) lives in
// astro.js so node tests can run it (plans/0012-integer-ids.md).

// Whole-file fetch of one small table: started at most once, cached, never
// waits for duckdb-wasm. A failed fetch can be retried.
const bytesCache = new Map();
function tableBytes(name) {
  if (!TABLES.includes(name)) return Promise.reject(new Error(`unknown table ${name}`));
  if (!bytesCache.has(name)) {
    const p = (async () => {
      const res = await fetch(`${DATA_BASE}${name}.parquet`);
      if (!res.ok) throw new Error(`${name}.parquet answered ${res.status}`);
      return new Uint8Array(await res.arrayBuffer());
    })();
    p.catch(() => bytesCache.delete(name));
    bytesCache.set(name, p);
  }
  return bytesCache.get(name);
}

// Start what a page will need, all at once: the database and the named tables.
// Call it first thing; every later loadTable() then finds its fetch running.
export function prefetch(names) {
  getDb().catch(() => {});                       // errors surface where the data is used
  for (const n of names) tableBytes(n).catch(() => {});
}

const tableCache = new Map();
export function loadTable(name) {
  if (!TABLES.includes(name)) return Promise.reject(new Error(`unknown table ${name}`));
  if (!tableCache.has(name)) {
    const p = Promise.all([tableBytes(name), getDb()]).then(async ([buf, { db, conn }]) => {
      const file = `${name}.parquet`;
      await db.registerFileBuffer(file, buf);
      mark(`table:${name}:registered`);
      const res = await conn.query(`SELECT * FROM read_parquet('${file}')`);
      mark(`table:${name}:queried`);
      const rows = resultRows(res);
      mark(`table:${name}`);
      return rows;
    });
    p.catch(() => tableCache.delete(name));
    tableCache.set(name, p);
  }
  return tableCache.get(name);
}

// First and last observation time of the sector, in days. Reads only the
// parquet footer (column statistics) of the 10-minute cadences, not the light
// curves. It costs several round trips one after another, so a page calls it
// after it is up. The next restage should put the sector's time span in a
// small table instead (plans/0008-dashboard.md, "Loading speed").
let cadencesRegistered = null;
export async function sectorTimeRange() {
  const { duckdb, db, conn } = await getDb();
  if (!cadencesRegistered) {
    cadencesRegistered = db.registerFileURL("cadences_10min.parquet", `${DATA_BASE}cadences_10min.parquet`, duckdb.DuckDBDataProtocol.HTTP, false);
  }
  await cadencesRegistered;
  const res = await conn.query(
    "SELECT min(CAST(stats_min_value AS DOUBLE)) AS lo, max(CAST(stats_max_value AS DOUBLE)) AS hi " +
    "FROM parquet_metadata('cadences_10min.parquet') WHERE path_in_schema = 'time'");
  const [r] = resultRows(res);
  if (!r || !Number.isFinite(r.lo) || !Number.isFinite(r.hi)) throw new Error("the time range is missing from the parquet footer");
  return r;
}

// One star's light curve with one Range request into cadences_by_star.bin.
// `row` is the star's row of the stars table (cad_offset, cad_bytes, cad_rows).
export async function readStar(row) {
  if (row.cad_offset === null || row.cad_offset === undefined) {
    throw new Error("this star has no light curve in the dataset (no usable rows)");
  }
  const off = plainNumber(row.cad_offset), len = plainNumber(row.cad_bytes);   // cad_offset is BIGINT in the hosted table
  mark("star:fetch");
  // the Range request leaves now; the database is usually ready by the time it returns
  const fetched = fetch(`${DATA_BASE}${BLOB_FILE}`, { headers: { Range: `bytes=${off}-${off + len - 1}` } })
    .then(async (r) => ({ res: r, buf: new Uint8Array(await r.arrayBuffer()) }));
  const [{ db, conn }, { res, buf }] = await Promise.all([getDb(), fetched]);
  if (res.status !== HTTP_PARTIAL_CONTENT || buf.byteLength !== len) {
    throw new Error(`the range request answered ${res.status} with ${buf.byteLength} bytes; expected ${HTTP_PARTIAL_CONTENT} and ${len}`);
  }
  const file = `star_${row.tic_id}.parquet`;
  await db.registerFileBuffer(file, buf);
  try {
    const out = await conn.query(`SELECT time, flux, flux_err FROM read_parquet('${file}') ORDER BY time`);
    const time = out.getChild("time").toArray();
    if (time.length !== Number(row.cad_rows)) {
      throw new Error(`read ${time.length} rows; the stars table says ${row.cad_rows}`);
    }
    mark("star:decoded");
    return { time, flux: out.getChild("flux").toArray(), flux_err: out.getChild("flux_err").toArray() };
  } finally {
    await db.dropFile(file);
  }
}
