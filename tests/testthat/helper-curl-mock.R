# Replace curl::curl_fetch_disk for the calling test: `statuses` is a list, one element per call (the last repeats);
# an integer is the HTTP status (200 writes 10 bytes to `path`), a string is an error message the call raises.
# Returns an environment whose `n` counts the calls. (Moved here from test-ccd-search.R: plan 0034, finding 9.)
mock_curl_sequence <- function(statuses, env = parent.frame()) {
  calls <- new.env()
  calls$n <- 0L
  testthat::local_mocked_bindings(
    curl_fetch_disk = function(url, path, handle) {
      calls$n <- calls$n + 1L
      s <- statuses[[min(calls$n, length(statuses))]]
      if (is.character(s)) stop(s)
      if (s == 200L) writeBin(as.raw(1:10), path)
      list(status_code = s, url = url)
    },
    .package = "curl", .env = env
  )
  calls
}
