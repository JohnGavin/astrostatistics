#!/usr/bin/env python3
"""Serve browser/ on 127.0.0.1 and accept sanitised timing results on POST /results.

Usage: serve_browser.py [port] [--results-dir DIR] [--data-dir DIR] [--request-log FILE]
                        [--static-dir DIR]
       (port default 8765)

- Static files come from browser/ (GET and HEAD only), or from --static-dir.
  To check the dashboard against a staged copy of the data before upload:
    serve_browser.py 8766 --static-dir dashboard/_site --data-dir data/hf_stage
  then open http://127.0.0.1:8766/control.html?data=local (dashboard/lib/astro.js
  dataBase: only a 127.0.0.1/localhost page with ?data=local reads /data/).
- GET and HEAD /data/<path> serve files from --data-dir (default data/hf_stage,
  gitignored) WITH byte ranges (Range: bytes=a-b, a-, -n; 206 and Content-Range,
  416 when the start is past the end), so the page can read a local copy of the
  dataset the way it reads Hugging Face. Only regular files inside --data-dir;
  anything else is 404. Responses are Cache-Control: no-store, so every read is
  cold. --request-log appends one line per /data/ request (method, path, Range,
  status, bytes sent) for counting requests independently of the browser.
  A local server has no network latency: it measures request counts and bytes,
  not time.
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
import urllib.parse

MAX_BODY = 1024 * 1024
HERE = os.path.dirname(os.path.abspath(__file__))
BROWSER_DIR = os.path.normpath(os.path.join(HERE, "..", "browser"))
FORBIDDEN = re.compile(r"X-Amz|Signature|Expires=", re.IGNORECASE)
URL_WITH_QUERY = re.compile(r"[a-z][a-z0-9+.-]*://[^\s\"'<>]*\?", re.IGNORECASE)
LOCAL_HOST = re.compile(r"^(127\.0\.0\.1|localhost):[0-9]+$")
RANGE_HEADER = re.compile(r"^bytes=([0-9]*)-([0-9]*)$")
DATA_PREFIX = "/data/"
DEFAULT_DATA_DIR = os.path.normpath(os.path.join(HERE, "..", "data", "hf_stage"))


def parse_range(header, size):
    """Return ("full", 0, size - 1), ("part", start, end) or ("bad", None, None).

    Malformed or multi-range headers are ignored (the whole file is served), as
    RFC 9110 allows. A start past the end of the file is "bad" (416).
    """
    m = RANGE_HEADER.match(header or "")
    if not m or (m.group(1) == "" and m.group(2) == ""):
        return "full", 0, size - 1
    first, last = m.group(1), m.group(2)
    if first == "":                      # suffix range: the last n bytes
        n = int(last)
        if n == 0 or size == 0:
            return "bad", None, None
        return "part", max(0, size - n), size - 1
    start = int(first)
    end = min(int(last), size - 1) if last != "" else size - 1
    if start >= size or end < start:
        return "bad", None, None
    return "part", start, end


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


def make_handler(results_dir, data_dir=DEFAULT_DATA_DIR, request_log=None, static_dir=BROWSER_DIR):
    data_root = os.path.realpath(data_dir)

    class Handler(http.server.SimpleHTTPRequestHandler):
        def __init__(self, *a, **kw):
            super().__init__(*a, directory=static_dir, **kw)

        def _json(self, code, obj):
            data = json.dumps(obj).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(data)

        def _log_data(self, status, sent):
            if request_log:
                with open(request_log, "a") as fh:
                    fh.write("%s\t%s\t%s\t%d\t%d\n" % (
                        self.command, self.path, self.headers.get("Range", "-"), status, sent))

        def _serve_data(self, head):
            rel = urllib.parse.unquote(self.path.split("?", 1)[0][len(DATA_PREFIX):])
            full = os.path.realpath(os.path.join(data_root, rel)) if rel and "\0" not in rel else None
            if full is None or not full.startswith(data_root + os.sep) or not os.path.isfile(full):
                self._log_data(404, 0)
                return self._json(404, {"error": "not found"})
            size = os.path.getsize(full)
            kind, start, end = parse_range(self.headers.get("Range"), size)
            if kind == "bad":
                self.send_response(416)
                self.send_header("Content-Range", "bytes */%d" % size)
                self.send_header("Content-Length", "0")
                self.send_header("Cache-Control", "no-store")
                self.end_headers()
                return self._log_data(416, 0)
            length = end - start + 1
            self.send_response(206 if kind == "part" else 200)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Accept-Ranges", "bytes")
            self.send_header("Content-Length", str(length))
            if kind == "part":
                self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end, size))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            sent = 0
            if not head:
                with open(full, "rb") as fh:
                    fh.seek(start)
                    left = length
                    while left > 0:
                        chunk = fh.read(min(1 << 20, left))
                        if not chunk:
                            break
                        self.wfile.write(chunk)
                        left -= len(chunk)
                        sent += len(chunk)
            self._log_data(206 if kind == "part" else 200, sent)

        def do_GET(self):
            if self.path.startswith(DATA_PREFIX):
                return self._serve_data(False)
            return super().do_GET()

        def do_HEAD(self):
            if self.path.startswith(DATA_PREFIX):
                return self._serve_data(True)
            return super().do_HEAD()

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
    ap.add_argument("--data-dir", default=DEFAULT_DATA_DIR)
    ap.add_argument("--request-log", default=None)
    ap.add_argument("--static-dir", default=BROWSER_DIR)
    args = ap.parse_args(argv)
    static_dir = os.path.abspath(args.static_dir)
    server = http.server.ThreadingHTTPServer(
        ("127.0.0.1", args.port),
        make_handler(args.results_dir, args.data_dir, args.request_log, static_dir))
    print("Serving %s on 127.0.0.1:%d; results go to %s; /data/ from %s" % (
        static_dir, server.server_address[1], args.results_dir, args.data_dir), flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
