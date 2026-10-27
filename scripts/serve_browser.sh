#!/bin/bash
# Serve browser/ on localhost for the read-timing page.
# Usage: scripts/serve_browser.sh [port]      (default 8765)
# Prints the page URL, then runs python3 -m http.server until interrupted.
# Binds to 127.0.0.1 only; nothing is uploaded and no credentials are used.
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
echo "Serving $DIR"
echo "Open: http://localhost:$PORT/read_timing.html   (add ?tic=<TIC id> to change the star)"
exec python3 -m http.server "$PORT" --bind 127.0.0.1 --directory "$DIR"
