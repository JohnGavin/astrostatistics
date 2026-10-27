#!/bin/bash
# Serve browser/ on localhost for the read-timing page, and accept its results.
# Usage: scripts/serve_browser.sh [port]      (default 8765)
# Prints the page URLs, then runs scripts/serve_browser.py until interrupted.
# Binds to 127.0.0.1 only; nothing is uploaded and no credentials are used.
# POST /results (only with the page's ?save=1) writes sanitised JSON to
# browser/results/ (gitignored); see scripts/serve_browser.py for the checks.
set -u
PORT="${1:-8765}"
case "$PORT" in
  ''|*[!0-9]*) echo "usage: serve_browser.sh [port]" >&2; exit 2 ;;
esac
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DIR="$HERE/../browser"
if [ ! -f "$DIR/read_timing.html" ]; then
  echo "serve_browser.sh: $DIR/read_timing.html not found" >&2
  exit 2
fi
echo "Open: http://127.0.0.1:$PORT/read_timing.html   (add ?tic=<TIC id> to change the star)"
echo "Save: http://127.0.0.1:$PORT/read_timing.html?save=1   (posts sanitised results to browser/results/)"
exec python3 "$HERE/serve_browser.py" "$PORT"
