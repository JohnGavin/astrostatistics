#!/usr/bin/env bash
# The job of .github/workflows/s110-watch.yml (plans/0037-s110-scoring.md, "Release watch"; GitHub #11): run the release probe
# (scripts/s110_watch.R, the same R code a session runs) and, when it says present, open ONE issue.
#
# Exit status (the run's colour):
#   0  green: the probe said absent (nothing to report), or present and the issue exists or was just opened
#   3  red: the probe said INDETERMINATE (exit 3), or ended any other way (an error is never "absent"), or the issue could
#      not be written, searched or opened
# The probe appends its row to plans/s110_watch_log.csv in this checkout only: nothing is committed or pushed (no push to
# main). A "present" result becomes the committed row the fetch gate reads when a session runs scripts/s110_watch.R and opens a
# pull request with that row.
# Needs on PATH: Rscript, gh (with GH_TOKEN and GH_REPO set; permission issues: write). RUNNER_TEMP is used when set.
set -u
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="${RUNNER_TEMP:-$(mktemp -d)}"

status=0
Rscript --vanilla "$root/scripts/s110_watch.R" || status=$?
case "$status" in
  0) ;;
  1)
    echo "absent: no QLP light curve of the star in the sector on MAST yet; nothing to report"
    exit 0
    ;;
  *)
    echo "::error::INDETERMINATE: the probe ended with status $status (3 means INDETERMINATE; any other status is an error, never absent)"
    exit 3
    ;;
esac

Rscript --vanilla "$root/scripts/s110_watch_issue.R" "$tmp/title.txt" "$tmp/body.md" || {
  echo "::error::INDETERMINATE: the probe said present but the issue text could not be written"
  exit 3
}
title="$(cat "$tmp/title.txt")"
export TITLE="$title"
found="$(gh issue list --state all --limit 100 --search "$title in:title" --json title --jq 'map(select(.title == env.TITLE)) | length')" || {
  echo "::error::INDETERMINATE: the issue list could not be read"
  exit 3
}
case "$found" in
  0)
    gh issue create --title "$title" --body-file "$tmp/body.md"
    ;;
  [1-9] | [1-9][0-9]*)
    echo "present: the issue \"$title\" already exists; no second issue is opened"
    ;;
  *)
    echo "::error::INDETERMINATE: the issue list gave '$found', not a count"
    exit 3
    ;;
esac
