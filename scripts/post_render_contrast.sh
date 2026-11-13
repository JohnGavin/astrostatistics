#!/usr/bin/env bash
# Quarto post-render step for dashboard/_quarto.yml: the dark-mode contrast audit.
#
# The audit itself lives outside this repository. This wrapper finds it, runs it
# with Quarto's environment (QUARTO_PROJECT_DIR, QUARTO_PROJECT_OUTPUT_FILES, ...)
# and arguments, and exits with its exit code. Where to look:
#   1. the file named by the environment variable CONTRAST_CHECK_SCRIPT, else
#   2. $HOME/docs_gh/llm/.claude/scripts/quarto_post_render_contrast.sh
# If the checker is not there, say so on stderr and let the render finish: the
# audit did not run, and nothing here says it passed.

checker="${CONTRAST_CHECK_SCRIPT:-${HOME}/docs_gh/llm/.claude/scripts/quarto_post_render_contrast.sh}"

if [ -f "$checker" ] && [ -x "$checker" ]; then
  exec "$checker" "$@"
fi

echo "contrast check SKIPPED: checker not found (set CONTRAST_CHECK_SCRIPT)" >&2
exit 0
