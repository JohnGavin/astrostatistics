# every star's byte range decodes to exactly its source rows, first and last included

    Code
      print(names(b$index))
    Output
      [1] "tic_id"     "cad_offset" "cad_bytes"  "cad_rows"  

---

    Code
      print(STAR_BLOB_COLUMNS)
    Output
      [1] "time"     "flux"     "flux_err"

# the verifier fails when an offset, a length, a count or a byte is wrong

    Code
      print(sort(unique(r$bad$tic_id)))
    Output
      [1] 2002 3003

# scripts/verify_star_blob.R exits 0 pass, 1 fail, 2 usage, 3 indeterminate

    Code
      cat(sub("[0-9]+", "N", strsplit(fail$stdout, "\n")[[1]][1]))
    Output
      FAIL: N problem(s)

---

    Code
      cat(sub("[0-9,]+ rows", "N rows", sub("[0-9]+ stars", "N stars", ok$stdout)))
    Output
      PASS: N stars, N rows read back from their byte ranges and equal to the source

