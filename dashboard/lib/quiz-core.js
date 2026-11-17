// The pure part of the quiz page (plans/0035-faq-quiz.md): scoring, the round, the state of a run and the address of a link. No DOM and
// no randomness: the questions, their options and their order were fixed when quiz/quiz.json was built (a seeded draw in R), so a
// reader sees the same round every time. Loaded once per build as a plain script (it sets window.QuizCore) and by node's test as a
// CommonJS module (dashboard/tests/quiz.test.mjs).
(function (root, factory) {
  const api = factory();
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.QuizCore = api;
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  // The address of a link in the quiz, by the build the page is in. The data holds ids only (never an address: the artifact's own
  // link rewrite and link check skip script text), so this is the one place an address is made.
  function anchor(build, kind, id) {
    if (build !== "site" && build !== "artifact") {
      throw new Error(`The page does not say which build it is in (found ${JSON.stringify(build)}), so no link can be made.`);
    }
    if (kind === "faq") return build === "site" ? "faq.html" : "#faq";
    if (kind === "term") return build === "site" ? `glossary.html#term-${id}` : `#term-${id}`;
    throw new Error(`There is no link of kind ${JSON.stringify(kind)}.`);
  }

  // The questions of a round, in the round's order, from the bank.
  function roundQuestions(bank, round) {
    const r = bank.rounds[round === undefined ? 0 : round];
    if (!r) throw new Error("The quiz has no such round.");
    const byId = new Map(bank.questions.map((q) => [q.id, q]));
    return r.questions.map((id) => {
      const q = byId.get(id);
      if (!q) throw new Error(`The round names the question ${id}, which the quiz does not hold.`);
      return q;
    });
  }

  function optionOf(question, optionId) {
    return question.options.find((o) => o.id === optionId);
  }

  function correctOption(question) {
    const ok = question.options.filter((o) => o.correct);
    if (ok.length !== 1) throw new Error(`The question ${question.id} has ${ok.length} correct options; it must have one.`);
    return ok[0];
  }

  // One point for the right option, none for a wrong one and none for a question left unanswered.
  function points(question, optionId) {
    if (optionId === null || optionId === undefined) return 0;
    const o = optionOf(question, optionId);
    if (!o) throw new Error(`The question ${question.id} has no option ${optionId}.`);
    return o.correct ? 1 : 0;
  }

  // The score a reader would be expected to get by guessing: one over the number of options, summed.
  function baseline(questions) {
    return questions.reduce((sum, q) => sum + 1 / q.n_options, 0);
  }

  function summarise(questions, answers) {
    const rows = questions.map((q) => {
      const chosen = answers[q.id] === undefined ? null : answers[q.id];
      return { id: q.id, chosen, correct: correctOption(q).id, points: points(q, chosen) };
    });
    return { points: rows.reduce((s, r) => s + r.points, 0), max: questions.length, baseline: baseline(questions), rows };
  }

  function createState(questions) {
    return { index: 0, answers: {}, finished: false, count: questions.length };
  }

  // An answer is kept the first time it is given; the page shows the reason straight after, so it cannot be changed.
  function answer(state, questionId, optionId) {
    if (state.answers[questionId] !== undefined) return state;
    return { ...state, answers: { ...state.answers, [questionId]: optionId } };
  }

  function move(state, delta) {
    const next = Math.min(Math.max(state.index + delta, 0), state.count - 1);
    return { ...state, index: next };
  }

  function atFirst(state) {
    return state.index === 0;
  }

  function atLast(state) {
    return state.index === state.count - 1;
  }

  function finish(state) {
    return { ...state, finished: true };
  }

  return { anchor, roundQuestions, optionOf, correctOption, points, baseline, summarise, createState, answer, move, atFirst, atLast, finish };
});
