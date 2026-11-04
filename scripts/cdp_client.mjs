// A small Chrome DevTools Protocol client: launch a headless Chrome, connect to
// its first page, send commands, listen for events. Needs node 22+ (built-in
// WebSocket) and Chrome; no npm packages. Used by scripts/check_artifact_browser.mjs.
import { spawn } from "node:child_process";
import { existsSync, mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { stopChrome } from "./dashboard_timing_chrome.mjs";

export const CHROME = [process.env.CHROME, "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
  "/usr/bin/google-chrome", "/usr/bin/chromium"].filter(Boolean).find((c) => existsSync(c));
export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

export class Cdp {
  constructor(ws) {
    this.ws = ws; this.id = 0; this.wait = new Map(); this.handlers = [];
    ws.addEventListener("message", (ev) => {
      const m = JSON.parse(ev.data);
      if (m.id !== undefined && this.wait.has(m.id)) {
        const { ok, no } = this.wait.get(m.id); this.wait.delete(m.id);
        if (m.error) no(new Error(m.error.message)); else ok(m.result);
      } else if (m.method) {
        for (const h of this.handlers) h(m.method, m.params);
      }
    });
  }
  static open(url) {
    return new Promise((ok, no) => {
      const ws = new WebSocket(url);
      ws.addEventListener("open", () => ok(new Cdp(ws)));
      ws.addEventListener("error", () => no(new Error(`cannot connect to ${url}`)));
    });
  }
  onEvent(fn) { this.handlers.push(fn); }
  send(method, params = {}) {
    const id = ++this.id;
    return new Promise((ok, no) => { this.wait.set(id, { ok, no }); this.ws.send(JSON.stringify({ id, method, params })); });
  }
  async eval(expr) {
    const r = await this.send("Runtime.evaluate", { expression: expr, returnByValue: true, awaitPromise: true });
    if (r.exceptionDetails) throw new Error(`eval failed: ${r.exceptionDetails.text} ${(r.exceptionDetails.exception || {}).description || ""}`);
    return r.result.value;
  }
  close() { try { this.ws.close(); } catch (_) { /* closed */ } }
}

// Start Chrome; returns {proc, dir, ws} (pass it to stopChrome when done).
export async function launch(extraArgs = []) {
  const dir = mkdtempSync(path.join(tmpdir(), "astro-cdp-"));
  const proc = spawn(CHROME, ["--headless=new", "--remote-debugging-port=0", `--user-data-dir=${dir}`, "--no-first-run",
    "--no-default-browser-check", "--disable-extensions", "--window-size=1280,1400", ...extraArgs, "about:blank"], { stdio: "ignore", detached: true });
  const portFile = path.join(dir, "DevToolsActivePort");
  const deadline = Date.now() + 15000;
  while (!existsSync(portFile)) {
    if (Date.now() > deadline) { await stopChrome({ proc, dir }); throw new Error("Chrome did not open its debugging port"); }
    await sleep(50);
  }
  const port = readFileSync(portFile, "utf8").split("\n")[0].trim();
  let target = null;
  while (!target && Date.now() < deadline) {
    try { target = (await (await fetch(`http://127.0.0.1:${port}/json/list`)).json()).find((t) => t.type === "page"); } catch (_) { /* not up yet */ }
    if (!target) await sleep(50);
  }
  if (!target) { await stopChrome({ proc, dir }); throw new Error("Chrome has no page"); }
  return { proc, dir, ws: target.webSocketDebuggerUrl };
}

export { stopChrome };
