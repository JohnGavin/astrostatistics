// The quiz page (plans/0035-faq-quiz.md): shows the seeded round that scripts/build_quiz.R put in the page as JSON, one question at a
// time, scores it and explains each answer. It makes no network request, draws nothing at random and keeps the answers in this page's
// memory only. Scoring, the round and the links' addresses are in quiz-core.js (loaded just before this file).
(function () {
  "use strict";
  const Q = window.QuizCore;
  const mount = document.getElementById("quiz-app");
  if (!mount) return;

  function el(tag, attrs, ...children) {
    const node = document.createElement(tag);
    for (const [k, v] of Object.entries(attrs || {})) {
      if (k === "class") node.className = v;
      else if (k.startsWith("on")) node.addEventListener(k.slice(2), v);
      else if (v !== false && v !== null && v !== undefined) node.setAttribute(k, v === true ? "" : v);
    }
    for (const c of children.flat()) {
      if (c !== null && c !== undefined && c !== false) node.append(c.nodeType ? c : document.createTextNode(String(c)));
    }
    return node;
  }

  function fail(message) {
    mount.replaceChildren(el("p", { class: "error", role: "alert" }, message));
  }

  // Which build this page is in is written on this file's own script tag by the page shell of each build.
  const marker = document.querySelector("script[data-build]");
  const build = marker ? marker.dataset.build : undefined;
  const dataNode = document.getElementById("quiz-data");
  if (!dataNode) return fail("The quiz data are missing from the page.");
  let bank;
  let questions;
  try {
    bank = JSON.parse(dataNode.textContent);
    questions = Q.roundQuestions(bank);
    Q.anchor(build, "faq", "x"); // a page that does not know its build cannot make a link: say so now, not on the first click
  } catch (err) {
    return fail(`The quiz could not be started: ${err.message}`);
  }

  const RULE_WORDS = { scales: "multiplied from the true value", int_offsets: "the true value moved by a few", date_offsets_d: "the true date moved by whole days" };
  let state = Q.createState(questions);

  const termName = (id) => (bank.terms[id] ? bank.terms[id].term : id);
  const plain = (segments) => segments.map((s) => s.text || "").join("");

  function segmentNode(seg) {
    if (seg.term) return el("a", { class: "gl", href: Q.anchor(build, "term", seg.term) }, seg.text);
    return seg.text;
  }

  // What an option was made from, said in words from its recorded origin.
  function noteFor(question, option) {
    const p = option.provenance;
    if (question.format === "pair_larger") return null;
    if (p.kind === "term") return `This describes ${termName(p.id)}.`;
    if (option.correct) return "This is the value the pipeline computed.";
    if (p.kind === "cell") return `A real value, but of another ${p.key_column}: ${p.key}.`;
    if (p.kind === "rule") return `Not a real value: ${RULE_WORDS[p.rule] || "made by a rule"}.`;
    return null;
  }

  function optionButton(question, option, chosenId, answered) {
    const isChosen = chosenId === option.id;
    let cls = "quiz-option";
    let mark = "";
    if (answered) {
      if (option.correct) { cls += " is-correct"; mark = "✓ Right answer. "; }
      else if (isChosen) { cls += " is-wrong"; mark = "✗ Your answer, not right. "; }
      else cls += " is-neutral";
    }
    const note = answered ? noteFor(question, option) : null;
    return el("li", {},
      el("button", {
        type: "button", class: cls, "aria-pressed": isChosen ? "true" : "false", disabled: answered,
        onclick: () => { state = Q.answer(state, question.id, option.id); render(); },
      }, answered ? el("span", { class: "quiz-mark" }, mark) : null, option.shown, note ? el("span", { class: "quiz-note" }, note) : null));
  }

  function explanation(question, chosenId) {
    const right = Q.points(question, chosenId) === 1;
    const refs = question.explanation.filter((s) => s.faq);
    const body = question.explanation.filter((s) => !s.faq).map(segmentNode);
    return el("div", { class: "quiz-explanation", role: "status" },
      el("p", { class: `quiz-verdict ${right ? "is-correct" : "is-wrong"}` }, right ? "✓ Correct." : "✗ Not quite."),
      el("p", {}, body),
      refs.map((r) => el("p", {}, "Read more in the FAQ: ", el("a", { href: Q.anchor(build, "faq", r.faq) }, bank.faq_questions[r.faq] || r.faq))));
  }

  function questionView() {
    const q = questions[state.index];
    const chosen = state.answers[q.id];
    const answered = chosen !== undefined;
    const last = Q.atLast(state);
    return [
      el("p", { class: "quiz-progress" }, `Question ${state.index + 1} of ${questions.length}`),
      el("p", { class: "quiz-stem" }, q.stem.map(segmentNode)),
      el("ul", { class: "quiz-options" }, q.options.map((o) => optionButton(q, o, chosen, answered))),
      answered ? explanation(q, chosen) : null,
      el("div", { class: "quiz-nav" },
        el("button", { type: "button", class: "quiz-prev", disabled: Q.atFirst(state), onclick: () => { state = Q.move(state, -1); render(); } }, "Previous"),
        last
          ? el("button", { type: "button", class: "quiz-finish", disabled: !answered, onclick: () => { state = Q.finish(state); render(); } }, "See your score")
          : el("button", { type: "button", class: "quiz-next", disabled: !answered, onclick: () => { state = Q.move(state, 1); render(); } }, "Next")),
    ];
  }

  function summaryView() {
    const s = Q.summarise(questions, state.answers);
    const shownOf = (q, id) => (id === null ? "no answer" : Q.optionOf(q, id).shown);
    return el("div", { class: "quiz-summary" },
      el("p", { class: "quiz-score" }, `Score: ${s.points} of ${s.max}. Guessing at random would be expected to score about ${s.baseline.toFixed(1)}.`),
      el("table", {},
        el("caption", {}, "Your answers, question by question"),
        el("thead", {}, el("tr", {}, ["Question", "Your answer", "Right answer", "Point"].map((h) => el("th", { scope: "col" }, h)))),
        el("tbody", {}, s.rows.map((r) => {
          const q = questions.find((x) => x.id === r.id);
          return el("tr", {}, el("td", {}, plain(q.stem)), el("td", {}, shownOf(q, r.chosen)), el("td", {}, shownOf(q, r.correct)), el("td", {}, r.points === 1 ? "✓ Yes" : "✗ No"));
        }))),
      el("div", { class: "quiz-nav" }, el("button", { type: "button", class: "quiz-back", onclick: () => { state = { ...state, finished: false }; render(); } }, "Back to the questions")));
  }

  function render() {
    mount.replaceChildren(...(state.finished ? [summaryView()] : questionView()));
  }

  render();
})();
