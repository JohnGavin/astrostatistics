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
       [4] "cadences_10min.parquet" "cadences_by_star.bin"   "calibration.parquet"   
       [7] "events.parquet"         "manifest.parquet"       "quality_bits.parquet"  
      [10] "signals.parquet"        "stars.parquet"          "threshold.parquet"     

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

# stage_hf stages the per-star file and gives the stars table its byte ranges

    Code
      names(stars)
    Output
      [1] "tic_id"        "status"        "tessmag"       "search_status"
      [5] "best_snr"      "n_signals"     "cad_offset"    "cad_bytes"    
      [9] "cad_rows"     

