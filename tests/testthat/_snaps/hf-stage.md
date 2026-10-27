# scan_parquet_private finds a planted string inside a compressed column

    Code
      names(hit)
    Output
      [1] "where" "n"    

# stage_hf writes the agreed files, sorted, with the row-group size

    Code
      sort(files, method = "radix")
    Output
       [1] "MANIFEST.csv"           "README.md"              "cadences.parquet"      
       [4] "cadences_10min.parquet" "calibration.parquet"    "events.parquet"        
       [7] "manifest.parquet"       "quality_bits.parquet"   "signals.parquet"       
      [10] "stars.parquet"          "threshold.parquet"     

# the staged manifest matches the files: sha256, rows, and it detects a change

    Code
      names(m)
    Output
      [1] "file"       "bytes"      "rows"       "row_groups" "sha256"    
      [6] "col_sums"  

# stage_hf refuses a missing input and re-staging replaces old files

    Code
      stage_hf("nope", "o", "a/b", 98L)
    Condition
      Error in `stage_hf()`:
      x Missing input parquet in 'nope'.
      i Missing: stars.parquet, signals.parquet, events.parquet, manifest.parquet, calibration.parquet, threshold.parquet, quality_bits.parquet, and cadences.parquet

