// Stopping the Chrome that time_dashboard.mjs started, and removing its
// throw-away profile. Housekeeping after a measurement: nothing in here may throw
// away a timing that was already taken. A profile that cannot be removed is a
// warning that names the directory.
import { rmSync } from "node:fs";

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// Remove `dir`, retrying while Chrome's helper processes are still writing into
// it. Returns null when removed, otherwise the warning text. Never throws.
export async function removeProfile(dir, { rm = rmSync, attempts = 25, pauseMs = 200 } = {}) {
  let last = null;
  for (let i = 0; i < attempts; i++) {
    try { rm(dir, { recursive: true, force: true }); return null; }
    catch (err) { last = err; if (i < attempts - 1 && pauseMs > 0) await sleep(pauseMs); }
  }
  return `could not remove the temporary Chrome profile ${dir}: ${last.code || ""} ${last.message}`.replace(/\s+/g, " ");
}

// Ask Chrome (the whole process group: its helpers keep writing to the profile
// after the main process is gone) to stop; after `graceMs` insist; wait for the
// exit; then remove the profile. Returns null or the warning text. Never throws.
export async function stopChrome(b, { rm, attempts, pauseMs, graceMs = 3000, warn = console.error, killGroup } = {}) {
  const send = killGroup || ((sig) => { try { process.kill(-b.proc.pid, sig); } catch (_) { try { b.proc.kill(sig); } catch (__) { /* already gone */ } } });
  let exited = b.proc.exitCode !== null;
  const gone = new Promise((resolve) => { if (exited) resolve(); else b.proc.once("exit", () => { exited = true; resolve(); }); });
  try {
    send("SIGTERM");
    await Promise.race([gone, sleep(graceMs)]);
    if (!exited) { send("SIGKILL"); await Promise.race([gone, sleep(graceMs)]); }
  } catch (_) { /* a process that cannot be signalled is already gone */ }
  const w = await removeProfile(b.dir, { rm, attempts, pauseMs });
  if (w) warn(`warning: ${w}`);
  return w;
}
