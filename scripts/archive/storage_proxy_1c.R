# LOCAL PROXY for the browser measurement (plan 0007 step 7d). Serves data/
# on 127.0.0.1 with HTTP Range support and runs duckdb's httpfs from R against
# it, counting the server's requests and bytes. NOT the Hugging Face / browser
# measurement: no network latency, no CORS, no duckdb-wasm.
# Usage (project root, after storage_1c.R): Rscript --vanilla scripts/archive/storage_proxy_1c.R
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
if (length(this_file) == 1L) setwd(dirname(dirname(dirname(normalizePath(this_file)))))
source("R/duckdb_remote.R") # duckdb_enable_httpfs(): INSTALL + LOAD httpfs, an error if it fails
PORT <- 18098L
log <- "data/storage/range_requests.log"
unlink(log)
srv <- system2("python3", c("-I", "scripts/range_server.py", "data", PORT, log),
               wait = FALSE, stdout = FALSE, stderr = FALSE)
Sys.sleep(2)
base <- sprintf("http://127.0.0.1:%d/", PORT)
star <- as.numeric(read.csv("plans/storage_1c.csv")$value[
  with(read.csv("plans/storage_1c.csv"), item == "setup" & metric == "star_tic_id")])

run <- function(label, sql) {
  unlink(log); file.create(log)
  con <- DBI::dbConnect(duckdb::duckdb())
  duckdb_enable_httpfs(con)
  t0 <- proc.time()[["elapsed"]]
  res <- DBI::dbGetQuery(con, sql)
  secs <- proc.time()[["elapsed"]] - t0
  DBI::dbDisconnect(con, shutdown = TRUE)
  l <- if (file.size(log) > 0) {
    utils::read.delim(log, header = FALSE,
                      col.names = c("method", "path", "range", "status", "sent"))
  } else {
    data.frame(method = character(), range = character(), status = integer(),
               sent = numeric())
  }
  data.frame(section = "proxy", item = label,
    metric = c("rows_returned", "http_requests", "get_requests_with_range",
               "bytes_sent", "seconds_local_no_latency"),
    value = c(nrow(res), nrow(l), sum(l$method == "GET" & l$range != "-"),
              sum(l$sent), secs),
    note = "LOCAL PROXY (127.0.0.1), not HF or a browser", stringsAsFactors = FALSE)
}
u <- function(f) paste0(base, "storage/", f)
sel <- function(f) sprintf("SELECT * FROM read_parquet('%s') WHERE tic_id = %.0f", u(f), star)
out <- rbind(
  run("stars_read_all", sprintf("SELECT * FROM read_parquet('%sstars.parquet')", base)),
  run("cadences_full_one_star_sorted", sel("cadences_full_zstd.parquet")),
  run("cadences_full_one_star_shuffled", sel("cadences_full_zstd_shuffled.parquet")),
  run("cadences_10min_one_star_sorted", sel("cadences_10min_zstd.parquet")),
  run("cadences_30min_one_star_sorted", sel("cadences_30min_zstd.parquet"))
)
sizes <- c(stars = file.size("data/stars.parquet"),
           full = file.size("data/storage/cadences_full_zstd.parquet"),
           shuffled = file.size("data/storage/cadences_full_zstd_shuffled.parquet"),
           m10 = file.size("data/storage/cadences_10min_zstd.parquet"),
           m30 = file.size("data/storage/cadences_30min_zstd.parquet"))
out$file_bytes <- sizes[c(rep("stars", 5), rep("full", 5), rep("shuffled", 5),
                          rep("m10", 5), rep("m30", 5))]
system2("pkill", c("-f", "scripts/range_server.py"))
old <- read.csv("plans/storage_1c.csv", stringsAsFactors = FALSE)
old <- old[old$section != "proxy", ]
out$file_bytes <- NULL
write.csv(rbind(old, out), "plans/storage_1c.csv", row.names = FALSE)
print(out, row.names = FALSE)
