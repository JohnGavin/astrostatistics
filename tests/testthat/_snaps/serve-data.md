# /data/ answers byte ranges, HEAD and errors, and logs each request

    Code
      cat(vapply(cols[c(1, 3, 6, 9, 11)], paste, character(1), collapse = " | "),
      sep = "\n")
    Output
      GET | /data/blob.bin | bytes=100-199 | 206 | 100
      GET | /data/blob.bin | bytes=-4 | 206 | 4
      GET | /data/blob.bin | - | 200 | 768
      HEAD | /data/blob.bin | - | 200 | 0
      GET | /data/nope.bin | - | 404 | 0

# /data/ does not change the other routes

    Code
      cat(page$status, fetch_path(port, "/data/x")$status, "\n")
    Output
      200 404 

