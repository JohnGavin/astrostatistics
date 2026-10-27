# usage errors exit 2

    Code
      cat(run_upload(character(), fake)$stderr)
    Output
      usage: bash scripts/upload_hf.sh <staging-dir> [commit-message]
        dry run by default; APPLY=1 uploads

# no hf CLI is exit 3 (never 0)

    Code
      cat(r$stderr)
    Output
      upload_hf.sh: INDETERMINATE: the hf CLI is not on PATH (pip install --upgrade huggingface_hub)

# a staged file that no longer matches MANIFEST.csv is refused (1), without an upload

    Code
      cat(r$stderr)
    Output
      upload_hf.sh: sha256 of stars.parquet does not match MANIFEST.csv (file changed after staging)

# a missing manifest, a missing file and an unlisted file are all refused (1)

    Code
      cat(r$stderr, r2$stderr)
    Output
      upload_hf.sh: manifest lists threshold.parquet but it is not staged
       upload_hf.sh: notes.txt is staged but not listed in MANIFEST.csv

