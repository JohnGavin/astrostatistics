// chartPanel gives each figure an accessible name: aria-labelledby points at the id of its own title.
// No browser: a minimal stand-in for the few DOM calls el() makes.
import test from "node:test";
import assert from "node:assert/strict";

class FakeNode {}
class FakeText extends FakeNode {
  constructor(text) { super(); this.text = text; }
}
class FakeElement extends FakeNode {
  constructor(tag) { super(); this.tag = tag; this.attrs = {}; this.children = []; this.className = ""; }
  setAttribute(k, v) { this.attrs[k] = v; }
  addEventListener() {}
  append(...kids) { this.children.push(...kids); }
  prepend(...kids) { this.children.unshift(...kids); }
  find(tag) {
    const out = [];
    const walk = (n) => { if (n.tag === tag) out.push(n); (n.children || []).forEach(walk); };
    walk(this);
    return out;
  }
}
globalThis.Node = FakeNode;
globalThis.document = {
  createElement: (tag) => new FakeElement(tag),
  createTextNode: (text) => new FakeText(text),
};

const { chartPanel, el } = await import("../lib/dash.js");

test("each chart figure is named by its own title", () => {
  const a = chartPanel("First question?", { figure: el("svg"), caption: "caption a" });
  const b = chartPanel("Second question?", { figure: el("svg"), caption: "caption b" });
  for (const panel of [a, b]) {
    const [figure] = panel.find("figure");
    const [title] = panel.find("h3");
    assert.ok(figure.attrs["aria-labelledby"], "the figure has aria-labelledby");
    assert.equal(figure.attrs["aria-labelledby"], title.attrs.id, "it points at the title's id");
  }
  assert.notEqual(a.find("h3")[0].attrs.id, b.find("h3")[0].attrs.id, "two panels never share an id");
});

test("the title text is the question and is not repeated as a label", () => {
  const p = chartPanel("What is plotted?", { figure: el("svg"), caption: "c" });
  assert.equal(p.find("h3")[0].children[0].text, "What is plotted?");
  assert.equal(p.find("figure")[0].attrs["aria-label"], undefined);
});
