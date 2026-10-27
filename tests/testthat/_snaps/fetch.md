# FITS header cards parse to stellar values; absent cards give NA

    Code
      print(s)
    Output
      $tessmag
      [1] 13.1518
      
      $radius
      [1] 1.33856
      
      $teff
      [1] NA
      
      $camera
      [1] NA
      
      $ccd
      [1] NA
      

# a failed download is recorded, not skipped

    Code
      names(r$manifest)
    Output
       [1] "tic_id"           "status"           "bytes"            "rows_total"      
       [5] "rows_kept"        "seconds"          "download_seconds" "reduce_seconds"  
       [9] "tessmag"          "radius"           "teff"             "camera"          
      [13] "ccd"              "message"         

