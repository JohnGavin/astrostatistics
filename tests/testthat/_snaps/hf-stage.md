# scan_parquet_private finds a planted string inside a compressed column

    Code
      names(hit)
    Output
      [1] "where" "n"    

# stage_hf writes the agreed files, sorted, with the row-group size

    Code
      sort(files, method = "radix")
    Output
       [1] "MANIFEST.csv"             "README.md"               
       [3] "cadences.parquet"         "cadences_10min.parquet"  
       [5] "cadences_by_star.bin"     "calibration.parquet"     
       [7] "control_cadences.parquet" "control_events.parquet"  
       [9] "control_signals.parquet"  "controls.parquet"        
      [11] "events.parquet"           "manifest.parquet"        
      [13] "quality_bits.parquet"     "signals.parquet"         
      [15] "stars.parquet"            "threshold.parquet"       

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
      i Missing: stars.parquet, signals.parquet, events.parquet, manifest.parquet, calibration.parquet, threshold.parquet, quality_bits.parquet, controls.parquet, control_signals.parquet, control_events.parquet, control_cadences.parquet, and cadences.parquet

# stage_hf stages the per-star file and gives the stars table its byte ranges

    Code
      names(stars)
    Output
       [1] "tic_id"           "status"           "tessmag"          "radius"          
       [5] "teff"             "camera"           "ccd"              "ra"              
       [9] "dec"              "search_status"    "n_binned"         "noise_ppm"       
      [13] "flipped_best_snr" "best_snr"         "n_signals"        "cad_offset"      
      [17] "cad_bytes"        "cad_rows"        

# every hosted column has one meaning and no meaning lacks a column

    Code
      print(g, row.names = FALSE)
    Output
           table      column problem
           stars          ra missing
       threshold nonexistent   extra

# the card's Schema section lists every table with types read from the files

    Code
      cat(shown, sep = "\n")
    Output
      ## Schema
      
      Column types are read from the files in this repository, not typed by hand. Times are BTJD (BJD - 2457000, days). "Empty" means a missing value.
      
      ### `threshold.parquet`
      
      | Column | Type | Meaning |
      |---|---|---|
      | `metric` | VARCHAR | name of the summary statistic (counts, quantiles and maxima of best SNR) |
      | `value` | HUGEINT | value of the statistic |
      

