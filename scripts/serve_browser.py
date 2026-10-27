#!/usr/bin/env python3
"""Serve browser/ on 127.0.0.1 and accept sanitised timing results on POST /results.

Usage: serve_browser.py [port] [--results-dir DIR]     (port default 8765)

- Static files come from browser/ (GET and HEAD only).
- POST /results is the only write. The body must be JSON, at most 1 MB, sent
  same-origin (Origin and Host must name this server on 127.0.0.1 or localhost).
  It is written to <results-dir>/<UTC>-<8 random hex>.json (default
  browser/results/, gitignored; the file is created, never overwritten).
- Defence in depth: a body is refused if it contains "X-Amz", "Signature" or
  "Expires=" (any case), if any string holds a URL with a query string, or if any
  field whose name contains "url" holds a "?". The page already strips these;
  this stops a bug in the page from putting a signed URL on disk.
- Anything else (other paths, other methods) gets 404 or 405.
- Binds 127.0.0.1 only. Uses the Python standard library only. No credentials.
"""
import argparse
import datetime
import http.server
import json
import os
import re
import secrets
import sys

MAX_BODY = 1024 * 1024
HERE = os.path.dirname(os.path.abspath(__file__))
BROWSER_DIR = os.path.normpath(os.path.join(HERE, "..", "browser"))
FORBIDDEN = re.compile(r"X-Amz|Signature|Expires=", re.IGNORECASE)
URL_WITH_QUERY = re.compile(r"[a-z][a-z0-9+.-]*://[^\s\"'<>]*\?", re.IGNORECASE)
LOCAL_HOST = re.compile(r"^(127\.0\.0\.1|localhost):[0-9]+$")


def refusal(body_text, parsed):
    """Return a short reason the body must not be stored, or None if it is fine."""
    if FORBIDDEN.search(body_text):
        return "body contains a signature or expiry marker"
    problems = []

    def walk(node, key=""):
        if isinstance(node, dict):
            for k, v in node.items():
                walk(v, k)
        elif isinstance(node, list):
            for v in node:
                walk(v, key)
        elif isinstance(node, str):
            if URL_WITH_QUERY.search(node):
                problems.append("a string holds a URL with a query string")
            elif "url" in key.lower() and "?" in node:
                problems.append("a url field contains '?'")

    walk(parsed)
    return problems[0] if problems else None


def make_handler(results_dir):
    class Handler(http.server.SimpleHTTPRequestHandler):
        def __init__(self, *a, **kw):
            super().__init__(*a, directory=BROWSER_DIR, **kw)

        def _json(self, code, obj):
            data = json.dumps(obj).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(data)

        def _same_origin(self):
            host = self.headers.get("Host", "")
            if not LOCAL_HOST.match(host):
                return False
            origin = self.headers.get("Origin")
            return origin is None or origin == "http://" + host

        def do_POST(self):
            if self.path != "/results":
                return self._json(404, {"error": "not found"})
            if not self._same_origin():
                return self._json(403, {"error": "cross-origin or unexpected host"})
            length = self.headers.get("Content-Length")
            if length is None or not length.isdigit():
                return self._json(411, {"error": "Content-Length required"})
            if int(length) > MAX_BODY:
                # read and discard (up to 8 MB) so the client sees the answer, not a reset
                left = min(int(length), 8 * MAX_BODY)
                while left > 0:
                    chunk = self.rfile.read(min(65536, left))
                    if not chunk:
                        break
                    left -= len(chunk)
                self.close_connection = True
                return self._json(413, {"error": "body larger than 1 MB"})
            raw = self.rfile.read(int(length))
            try:
                text = raw.decode("utf-8")
                parsed = json.loads(text)
            except (UnicodeDecodeError, ValueError):
                return self._json(400, {"error": "body is not UTF-8 JSON"})
            if not isinstance(parsed, dict) or parsed.get("schema") != 1:
                return self._json(400, {"error": "expected a JSON object with schema 1"})
            why = refusal(text, parsed)
            if why is not None:
                return self._json(422, {"error": "refused: " + why})
            os.makedirs(results_dir, exist_ok=True)
            stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
            name = "%s-%s.json" % (stamp, secrets.token_hex(4))
            path = os.path.join(results_dir, name)
            fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            with os.fdopen(fd, "wb") as fh:
                fh.write(raw)
            return self._json(200, {"saved": name})

        def _no_write(self):
            self._json(405, {"error": "method not allowed"})

        do_PUT = do_DELETE = do_PATCH = _no_write

        def log_message(self, fmt, *args):
            sys.stderr.write("%s - %s\n" % (self.address_string(), fmt % args))

    return Handler


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("port", nargs="?", type=int, default=8765)
    ap.add_argument("--results-dir", default=os.path.join(BROWSER_DIR, "results"))
    args = ap.parse_args(argv)
    server = http.server.ThreadingHTTPServer(("127.0.0.1", args.port), make_handler(args.results_dir))
    print("Serving %s on 127.0.0.1:%d; results go to %s" % (BROWSER_DIR, server.server_address[1], args.results_dir),
          flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
