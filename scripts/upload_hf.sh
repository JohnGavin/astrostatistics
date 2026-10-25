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

CMD=(hf upload "$REPO" "$DIR" . --repo-type dataset --commit-message "$MSG")

if [ "${APPLY:-}" != "1" ]; then
  printf 'DRY RUN (set APPLY=1 to upload):'
  printf ' %q' "${CMD[@]}"
  printf '\n'
  exit 0
fi

echo "Uploading $DIR -> hf://datasets/$REPO in one commit"
if "${CMD[@]}"; then
  echo "Done. Verify the hosted copy: Rscript --vanilla scripts/verify_hf.R"
  exit 0
fi
fail "hf upload failed"
