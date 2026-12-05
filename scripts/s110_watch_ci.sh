#!/usr/bin/env bash
# The two steps of .github/workflows/s110-watch.yml (plans/0037-s110-scoring.md, "Release watch"; GitHub #11):
#
#   s110_watch_ci.sh probe   runs the release probe (scripts/s110_watch.R, the same R code a session runs). It has NO token and
#                            calls no `gh`. It writes `result=present|absent|indeterminate` to $GITHUB_OUTPUT and, when present,
#                            the issue title and body to $RUNNER_TEMP (s110_title.txt, s110_body.md).
#   s110_watch_ci.sh issue   runs only when the probe said present, and is the only step that gets GH_TOKEN. It opens ONE issue,
#                            found by its exact title among ALL issues (open and closed).
#
# Exit status (the step's colour):
#   0  green: probe: absent (nothing to report) or present; issue: the issue exists or was just opened
#   3  red: probe: INDETERMINATE (exit 3), or ended any other way (an error is never "absent"), or the issue text could not be
#      written; issue: files missing or empty, the issue list could not be read or is as long as the limit (the title cannot be
#      shown absent), or the issue could not be opened
#   2  usage: no mode, or an unknown one
# The probe appends its row to plans/s110_watch_log.csv in this checkout only: nothing is committed or pushed (no push to
# main). A "present" result becomes the committed row the fetch gate reads when a session runs scripts/s110_watch.R and opens a
# pull request with that row.
# Needs on PATH: Rscript (both modes), gh (issue mode, with GH_TOKEN and GH_REPO set; permission issues: write).
# RUNNER_TEMP and GITHUB_OUTPUT are used when set.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="${RUNNER_TEMP:-$(mktemp -d)}"
out="${GITHUB_OUTPUT:-/dev/stdout}"
title_file="$tmp/s110_title.txt"
body_file="$tmp/s110_body.md"
# `gh issue list` returns at most this many issues; a list that is this long may be missing the issue we look for
limit=1000

probe() {
  local status=0
  Rscript --vanilla "$root/scripts/s110_watch.R" || status=$?
  case "$status" in
    0) ;;
    1)
      echo "absent: no QLP light curve of the star in the sector on MAST yet; nothing to report"
      echo "result=absent" >>"$out"
      return 0
      ;;
    *)
      echo "::error::INDETERMINATE: the probe ended with status $status (3 means INDETERMINATE; any other status is an error, never absent)"
      echo "result=indeterminate" >>"$out"
      return 3
      ;;
  esac
  Rscript --vanilla "$root/scripts/s110_watch_issue.R" "$title_file" "$body_file" || {
    echo "::error::INDETERMINATE: the probe said present but the issue text could not be written"
    echo "result=indeterminate" >>"$out"
    return 3
  }
  echo "present: the issue text is in $tmp"
  echo "result=present" >>"$out"
}

issue() {
  if [ ! -s "$title_file" ] || [ ! -s "$body_file" ]; then
    echo "::error::INDETERMINATE: the title or body file of the issue is missing or empty (the probe step writes them)"
    return 3
  fi
  local title
  title="$(cat "$title_file")"
  if [ -z "$title" ]; then
    echo "::error::INDETERMINATE: the issue title is empty"
    return 3
  fi
  # every issue, open and closed, with its title (no --search: a search index can miss a title or answer a different one)
  local titles
  titles="$(gh issue list --state all --limit "$limit" --json title --jq '.[].title')" || {
    echo "::error::INDETERMINATE: the issue list could not be read"
    return 3
  }
  local returned=0
  if [ -n "$titles" ]; then
    returned="$(printf '%s\n' "$titles" | wc -l | tr -d ' ')"
  fi
  if [ "$returned" -ge "$limit" ]; then
    echo "::error::INDETERMINATE: the issue list has $returned issues, as many as the limit ($limit): the title cannot be shown absent"
    return 3
  fi
  local rc=0
  grep -Fxq -- "$title" <<<"$titles" || rc=$?
  case "$rc" in
    0)
      echo "present: the issue \"$title\" already exists; no second issue is opened"
      ;;
    1)
      gh issue create --title "$title" --body-file "$body_file" || {
        echo "::error::could not open the issue"
        return 3
      }
      ;;
    *)
      echo "::error::INDETERMINATE: searching the issue titles ended with status $rc"
      return 3
      ;;
  esac
}

case "${1:-}" in
  probe) probe ;;
  issue) issue ;;
  *)
    echo "usage: s110_watch_ci.sh probe|issue" >&2
    exit 2
    ;;
esac
