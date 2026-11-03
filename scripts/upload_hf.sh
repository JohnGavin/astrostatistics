#!/usr/bin/env bash
# Upload the staged dataset directory to Hugging Face (HF) in ONE commit.
# Modelled on the owner's historical upload_hf.sh, with these differences:
#   * DRY RUN by default; a real upload needs APPLY=1.
#   * `hf auth whoami` always runs, even when HF_TOKEN is set (an expired token
#     is found before the upload, not in the middle of it).
#   * Exit codes: 0 done, or dry run printed; 1 failure; 2 usage;
#     3 INDETERMINATE (no hf CLI, or credentials absent/invalid, or no sha256
#     tool): it could not publish, so it never exits 0.
#   * Refuses (1) when a staged file does not match MANIFEST.csv, when a file is
#     missing from the manifest, or when a staged file holds a local path, user
#     name or email string.
#   * The token is never read, printed or passed in argv: `hf` reads it itself.
#
# Usage:
#   bash scripts/upload_hf.sh <staging-dir> [commit-message]
#   APPLY=1 bash scripts/upload_hf.sh <staging-dir> [commit-message]   # real upload
#   ASTRO_HF_REPO=owner/name ...    # default JohnGavin/tess-qlp-s0098-prototype
#   ASTRO_HF_PREFIX=ccd/s0098-cam1-ccd3-5k ...   # upload into that NEW folder of the
#       repo, not the root. The dry run lists every path ("would write: <prefix>/<file>");
#       a prefix that already exists on the Hub is refused (1), and one that cannot be
#       checked is INDETERMINATE (3) on APPLY=1. ASTRO_HF_API overrides the Hub API base
#       (tests).
#
# The local checks run first and need no network: a tampered or private
# staging directory is reported as a failure (1) even when credentials are also
# bad, because that answer does not depend on them.
set -uo pipefail

DEFAULT_REPO="JohnGavin/tess-qlp-s0098-prototype" # config.R hf_repo; a test keeps them equal
REPO="${ASTRO_HF_REPO:-$DEFAULT_REPO}"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ] || [ -z "${1:-}" ]; then
  echo "usage: bash scripts/upload_hf.sh <staging-dir> [commit-message]" >&2
  echo "  dry run by default; APPLY=1 uploads" >&2
  exit 2
fi
DIR="${1%/}"
MSG="${2:-Add dataset files ($(date -u +%Y-%m-%d))}"
# ASTRO_HF_PREFIX=<folder/in/repo>: upload into that NEW folder instead of the
# repo root (plans/0019-ccd-slice.md). Letters, digits, . _ - and / between
# parts; no empty part, no "." or ".." part, no leading or trailing slash.
PREFIX="${ASTRO_HF_PREFIX:-}"
if [ -n "$PREFIX" ]; then
  case "$PREFIX" in
    /* | */ | *//* | . | .. | ./* | ../* | */./* | */../* | */. | */.. | *[!A-Za-z0-9._/-]*)
      echo "upload_hf.sh: ASTRO_HF_PREFIX must be a relative folder path of letters, digits, . _ - and /" >&2
      exit 2 ;;
  esac
fi

fail() { echo "upload_hf.sh: $*" >&2; exit 1; }
indeterminate() { echo "upload_hf.sh: INDETERMINATE: $*" >&2; exit 3; }

# Strings that must never be published. Built from pieces so this file does not
# itself contain them (the repo's private-data scan would flag it).
P1="/Use""rs/"
P2="john""gavin"
P3="john"".b.""gavin"

[ -d "$DIR" ] || fail "$DIR is not a directory"
[ -f "$DIR/MANIFEST.csv" ] || fail "$DIR/MANIFEST.csv not found; run scripts/stage_hf.R first"

sha256_of() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | cut -d' ' -f1
  elif command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    return 9
  fi
}
command -v shasum >/dev/null 2>&1 || command -v sha256sum >/dev/null 2>&1 \
  || indeterminate "neither shasum nor sha256sum is available; cannot check the manifest"

# Check 1: every manifest row matches its file, and no staged file is unlisted.
LISTED="$(awk -F, 'NR==1 { for (i = 1; i <= NF; i++) { if ($i == "file") f = i; if ($i == "sha256") s = i }
                          if (!f || !s) exit 9; next }
                   NF { print $f "\t" $s }' "$DIR/MANIFEST.csv")"
[ "$?" -eq 0 ] || fail "MANIFEST.csv has no file/sha256 columns"
[ -n "$LISTED" ] || fail "MANIFEST.csv lists no file"
while IFS=$'\t' read -r name want; do
  [ -f "$DIR/$name" ] || fail "manifest lists $name but it is not staged"
  got="$(sha256_of "$DIR/$name")"
  [ "$got" = "$want" ] || fail "sha256 of $name does not match MANIFEST.csv (file changed after staging)"
done <<EOF
$LISTED
EOF
NAMES="$(printf '%s\n' "$LISTED" | cut -f1)"
while IFS= read -r p; do
  rel="${p#"$DIR"/}"
  [ "$rel" = "MANIFEST.csv" ] && continue
  printf '%s\n' "$NAMES" | grep -qxF -- "$rel" || fail "$rel is staged but not listed in MANIFEST.csv"
done <<EOF
$(find "$DIR" -type f)
EOF

# Check 2: no staged file (parquet bytes, README, manifest) holds a private
# string. Compressed parquet values cannot be grepped; scripts/stage_hf.R scans
# the decoded values, this catches footers, metadata and the text files.
while IFS= read -r p; do
  for s in "$P1" "$P2" "$P3"; do
    if grep -aqF -- "$s" "$p"; then
      fail "${p#"$DIR"/} contains a forbidden string (local path, user name or email); not uploading"
    fi
  done
done <<EOF
$(find "$DIR" -type f)
EOF

# Check 3: tooling and credentials. whoami always runs; its output is discarded
# so nothing about the account or token can reach a log.
command -v hf >/dev/null 2>&1 \
  || indeterminate "the hf CLI is not on PATH (pip install --upgrade huggingface_hub)"
hf auth whoami >/dev/null 2>&1 \
  || indeterminate "hf auth whoami failed: credentials absent or invalid (hf auth login, or set a valid HF_TOKEN)"

DEST="."
if [ -n "$PREFIX" ]; then
  DEST="$PREFIX"
fi
CMD=(hf upload "$REPO" "$DIR" "$DEST" --repo-type dataset --commit-message "$MSG")

# With a prefix: list every path the commit would write (each is under the prefix
# by construction: hf upload puts the directory's files below the path given),
# and ask the Hub whether the prefix already exists. An existing prefix is
# refused (never overwrite); a status that is neither 200 nor 404 is
# INDETERMINATE on APPLY (it could not be decided), and only a note on a dry run.
REMOTE="not asked (no prefix)"
if [ -n "$PREFIX" ]; then
  API="${ASTRO_HF_API:-https://huggingface.co/api/datasets}"
  CODE="$(curl -s -o /dev/null -m 60 -w '%{http_code}' "$API/$REPO/tree/main/$PREFIX" 2>/dev/null)"
  case "$CODE" in
    404) REMOTE="prefix is new (HTTP 404)" ;;
    200) fail "the prefix $PREFIX already exists in $REPO (HTTP 200); not uploading over it" ;;
    *) REMOTE="could not tell (HTTP ${CODE:-none})"
       if [ "${APPLY:-}" = "1" ]; then
         indeterminate "could not tell whether $PREFIX exists in $REPO (HTTP ${CODE:-none}); not uploading"
       fi ;;
  esac
fi

if [ "${APPLY:-}" != "1" ]; then
  printf 'DRY RUN (set APPLY=1 to upload):'
  printf ' %q' "${CMD[@]}"
  printf '\n'
  if [ -n "$PREFIX" ]; then
    echo "remote check: $REMOTE"
    N=0
    while IFS= read -r p; do
      rel="${p#"$DIR"/}"
      echo "would write: $PREFIX/$rel"
      N=$((N + 1))
    done <<EOF
$(find "$DIR" -type f | sort)
EOF
    echo "$N paths, all under $PREFIX/"
  fi
  exit 0
fi

echo "Uploading $DIR -> hf://datasets/$REPO in one commit"
if "${CMD[@]}"; then
  echo "Done. Verify the hosted copy: Rscript --vanilla scripts/verify_hf.R"
  exit 0
fi
fail "hf upload failed"
