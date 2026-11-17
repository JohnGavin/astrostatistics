// Run with: node --test dashboard/tests/quiz.test.mjs
// (tests/testthat/test-quiz-js.R does it.) The pure part of the quiz page, on inputs whose answer is known by construction
// (plans/0035-faq-quiz.md test 17).
import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const Q = require("../lib/quiz-core.js");

const opt = (id, correct) => ({ id, shown: id, correct, provenance: { kind: "scalar", key: "k" } });
const mc = (id, n, rightAt) => ({ id, format: "mc_number", n_options: n, options: Array.from({ length: n }, (_, i) => opt("abcdefgh"[i], i === rightAt)) });
const pair = (id) => ({ id, format: "pair_larger", n_options: 2, options: [opt("a", false), opt("b", true)] });
const term = (id) => ({ id, format: "mc_term", n_options: 4, options: [opt("a", true), opt("b", false), opt("c", false), opt("d", false)] });

test("each format scores one point for the right option and none for a wrong one", () => {
  assert.equal(Q.points(mc("q1", 4, 2), "c"), 1);
  assert.equal(Q.points(mc("q1", 4, 2), "a"), 0);
  assert.equal(Q.points(pair("p1"), "b"), 1);
  assert.equal(Q.points(pair("p1"), "a"), 0);
  assert.equal(Q.points(term("t1"), "a"), 1);
  assert.equal(Q.points(term("t1"), "d"), 0);
});

test("a skipped question scores nothing, and an option that is not there is an error", () => {
  assert.equal(Q.points(mc("q1", 4, 2), null), 0);
  assert.equal(Q.points(mc("q1", 4, 2), undefined), 0);
  assert.throws(() => Q.points(mc("q1", 4, 2), "z"), /no option z/);
});

test("the round summary adds the points and the chance baseline is one over the options of each question", () => {
  const qs = [mc("q1", 4, 0), pair("p1"), term("t1")];
  const s = Q.summarise(qs, { q1: "a", p1: "a" }); // t1 skipped
  assert.equal(s.points, 1);
  assert.equal(s.max, 3);
  assert.ok(Math.abs(s.baseline - (1 / 4 + 1 / 2 + 1 / 4)) < 1e-12); // not one half for every question
  assert.deepEqual(s.rows.map((r) => r.points), [1, 0, 0]);
  assert.equal(s.rows[2].chosen, null);
});

test("a question must have exactly one correct option", () => {
  assert.throws(() => Q.correctOption({ id: "x", options: [opt("a", true), opt("b", true)] }), /2 correct options/);
  assert.throws(() => Q.correctOption({ id: "x", options: [opt("a", false)] }), /0 correct options/);
});

test("previous and next stay inside the round, and an answer is kept once", () => {
  let st = Q.createState([mc("q1", 4, 0), mc("q2", 4, 0), mc("q3", 4, 0)]);
  assert.ok(Q.atFirst(st) && !Q.atLast(st));
  st = Q.move(st, -1);
  assert.equal(st.index, 0);
  st = Q.move(Q.move(Q.move(st, 1), 1), 1);
  assert.equal(st.index, 2);
  assert.ok(Q.atLast(st));
  st = Q.answer(st, "q1", "a");
  st = Q.answer(st, "q1", "b"); // a second answer to the same question is ignored
  assert.equal(st.answers.q1, "a");
});

test("a link's address is built from an id and the build, and a missing build is an error", () => {
  assert.equal(Q.anchor("site", "faq", "cadence"), "faq.html");
  assert.equal(Q.anchor("artifact", "faq", "cadence"), "#faq");
  assert.equal(Q.anchor("site", "term", "sector"), "glossary.html#term-sector");
  assert.equal(Q.anchor("artifact", "term", "sector"), "#term-sector");
  assert.throws(() => Q.anchor(undefined, "faq", "x"), /does not say which build/);
  assert.throws(() => Q.anchor("elsewhere", "term", "x"), /does not say which build/);
  assert.throws(() => Q.anchor("site", "other", "x"), /no link of kind/);
});

test("the round's questions come from the bank in the round's order, and a missing id is an error", () => {
  const bank = { rounds: [{ id: "round", questions: ["b", "a"] }], questions: [mc("a", 4, 0), mc("b", 4, 0)] };
  assert.deepEqual(Q.roundQuestions(bank).map((q) => q.id), ["b", "a"]);
  assert.throws(() => Q.roundQuestions({ ...bank, rounds: [{ questions: ["zzz"] }] }), /zzz/);
});

test("nothing is drawn at random in the page's scripts (the round was fixed by a seeded draw in R)", () => {
  for (const f of ["quiz-core.js", "quiz.js"]) {
    const text = fs.readFileSync(new URL(`../lib/${f}`, import.meta.url), "utf8");
    assert.ok(!/Math\.random|crypto\.getRandomValues/.test(text), f);
    assert.ok(!/\bfetch\s*\(|XMLHttpRequest|sendBeacon|WebSocket|new Image/.test(text), `${f} makes no network request`);
    assert.ok(!/localStorage|sessionStorage|document\.cookie/.test(text), `${f} stores nothing`);
  }
});
