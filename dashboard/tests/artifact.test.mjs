// Run with: node --test dashboard/tests/artifact.test.mjs
// (tests/testthat/test-dashboard-artifact.R does it.) The address grammar and the
// snapshot decoders, on inputs whose answer is known by construction.
import test from "node:test";
import assert from "node:assert/strict";
import { parseHash, hashFor, mountKey, RESERVED } from "../lib/route.js";
import { decodeStar, decodeChunk, rowsFromColumns } from "../lib/backend-snapshot.js";

const pages = ["sector", "star", "signal", "control", "predictions", "calibration", "faq", "quiz", "glossary", "details"];

test("an empty or unknown address opens the first page", () => {
  assert.equal(parseHash("", pages).page, "sector");
  assert.equal(parseHash("#nonsense", pages).page, "sector");
  assert.equal(parseHash("#nonsense", pages).known, false);
  assert.equal(parseHash("", pages).known, true);
});

test("page, star and signal addresses parse and round-trip", () => {
  assert.deepEqual(parseHash("#star-123", pages), { page: "star", tic: 123, rank: null, term: null, known: true });
  assert.deepEqual(parseHash("#signal-123-2", pages), { page: "signal", tic: 123, rank: 2, term: null, known: true });
  for (const h of ["#sector", "#star-9", "#signal-9-3", "#control-7"]) {
    const r = parseHash(h, pages);
    assert.equal(hashFor(r.page, r.tic, r.rank), h);
  }
});

test("a term address opens the glossary at that term", () => {
  const r = parseHash("#term-bls", pages);
  assert.equal(r.page, "glossary");
  assert.equal(r.term, "bls");
});

test("malformed addresses are not taken as routes", () => {
  assert.equal(parseHash("#star-abc", pages).known, false);
  assert.equal(parseHash("#star-1-2", pages).known, false);   // a rank belongs to signal only
  assert.equal(parseHash("#signal-1-2-3", pages).known, false);
  assert.equal(parseHash("#term-", pages).known, false);
});

test("the mount key changes exactly when the content must be drawn again", () => {
  const a = mountKey(parseHash("#star-1", pages));
  assert.notEqual(a, mountKey(parseHash("#star-2", pages)));
  assert.equal(a, mountKey(parseHash("#star-1", pages)));
  assert.notEqual(mountKey(parseHash("#signal-1-1", pages)), mountKey(parseHash("#signal-1-2", pages)));
});

test("no page is named like a name the host reserves", () => {
  for (const p of pages) assert.ok(!RESERVED.includes(p), p);
});

test("rowsFromColumns turns columns into rows, including one row and null", () => {
  assert.deepEqual(rowsFromColumns({ n: 2, columns: { a: [1, 2], b: ["x", null] } }), [{ a: 1, b: "x" }, { a: 2, b: null }]);
  assert.deepEqual(rowsFromColumns({ n: 1, columns: { a: [5] } }), [{ a: 5 }]);
  assert.deepEqual(rowsFromColumns({ n: 0, columns: { a: [] } }), []);
});

test("decodeStar reads time offsets then flux at a byte offset", () => {
  const buf = new ArrayBuffer(8 + 16);                 // 8 bytes of another star, then 2 rows
  const v = new Float32Array(buf);
  v.set([99, 99, 0.5, 1.5, 10, 20], 0);
  const lc = decodeStar(buf, 8, 2, 4000);
  assert.deepEqual(Array.from(lc.time), [4000.5, 4001.5]);
  assert.deepEqual(Array.from(lc.flux), [10, 20]);
});

test("decodeStar refuses a cut that does not fit its chunk", () => {
  const buf = new ArrayBuffer(16);
  assert.throws(() => decodeStar(buf, 8, 2, 0), /does not fit/);
  assert.throws(() => decodeStar(buf, 2, 1, 0), /does not fit/);
  assert.throws(() => decodeStar(buf, 0, 0, 0), /does not fit/);
});

const chunkDoc = (floats) => {
  const bytes = Buffer.from(new Float32Array(floats).buffer);
  return { encoding: "base64-float32-le", bytes: bytes.length, data: bytes.toString("base64") };
};

test("a base64 chunk round-trips through decodeChunk and decodeStar", () => {
  const buf = decodeChunk(chunkDoc([99, 99, 0.5, 1.5, 10, 20]));
  assert.equal(buf.byteLength, 24);
  const lc = decodeStar(buf, 8, 2, 4000);
  assert.deepEqual(Array.from(lc.time), [4000.5, 4001.5]);
  assert.deepEqual(Array.from(lc.flux), [10, 20]);
});

test("decodeChunk refuses a corrupted chunk (planted faults)", () => {
  const good = chunkDoc([1, 2, 3, 4]);
  assert.throws(() => decodeChunk({ ...good, bytes: good.bytes + 4 }), /decodes to 16 bytes; it says 20/);
  assert.throws(() => decodeChunk({ ...good, data: good.data.slice(0, 8) }), /decodes to 6 bytes/);
  assert.throws(() => decodeChunk({ ...good, encoding: "raw" }), /not a base64-float32-le chunk/);
  assert.throws(() => decodeChunk({ ...good, data: "!!!" }));
});
