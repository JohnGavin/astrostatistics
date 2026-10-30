// Removing the throw-away Chrome profile is housekeeping: when it fails after a
// completed measurement the timing must survive, with a warning naming the directory.
import test from "node:test";
import assert from "node:assert/strict";
import { EventEmitter } from "node:events";
import { removeProfile, stopChrome } from "../../scripts/dashboard_timing_chrome.mjs";

const notEmpty = () => Object.assign(new Error("Directory not empty"), { code: "ENOTEMPTY" });
const fakeProc = () => {
  const p = new EventEmitter();
  p.exitCode = null;
  p.signals = [];
  p.kill = (sig) => { p.signals.push(sig); p.exitCode = 0; queueMicrotask(() => p.emit("exit", 0)); };
  return p;
};

test("removeProfile retries a removal that fails at first, then reports nothing", async () => {
  let calls = 0;
  const rm = () => { if (++calls < 3) throw notEmpty(); };
  assert.equal(await removeProfile("/tmp/astro-chrome-x", { rm, attempts: 5, pauseMs: 0 }), null);
  assert.equal(calls, 3);
});

test("removeProfile never throws: a removal that always fails becomes a warning naming the directory", async () => {
  const w = await removeProfile("/tmp/astro-chrome-x", { rm: () => { throw notEmpty(); }, attempts: 3, pauseMs: 0 });
  assert.match(w, /\/tmp\/astro-chrome-x/);
  assert.match(w, /ENOTEMPTY|not empty/);
});

test("stopChrome waits for Chrome to exit, then removes the profile; a failing removal is a warning, not an error", async () => {
  const proc = fakeProc();
  const warnings = [];
  const w = await stopChrome({ proc, dir: "/tmp/astro-chrome-y" }, { rm: () => { throw notEmpty(); }, attempts: 2, pauseMs: 0, warn: (m) => warnings.push(m), killGroup: (sig) => proc.kill(sig) });
  assert.deepEqual(proc.signals, ["SIGTERM"]);
  assert.match(w, /astro-chrome-y/);
  assert.equal(warnings.length, 1);
});

test("stopChrome escalates to SIGKILL when Chrome ignores SIGTERM", async () => {
  const proc = new EventEmitter();
  proc.exitCode = null;
  const sent = [];
  const killGroup = (sig) => { sent.push(sig); if (sig === "SIGKILL") queueMicrotask(() => proc.emit("exit", null)); };
  const w = await stopChrome({ proc, dir: "/tmp/astro-chrome-z" }, { rm: () => {}, attempts: 1, pauseMs: 0, graceMs: 20, warn: () => {}, killGroup });
  assert.deepEqual(sent, ["SIGTERM", "SIGKILL"]);
  assert.equal(w, null);
});
